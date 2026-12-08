import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/alert_history_entry.dart';
import '../models/live_update.dart';
import '../models/push_update.dart';
import '../models/stored_status.dart';
import '../models/system_state.dart';
import '../services/alarm_service.dart';
import '../services/alert_reinforcement.dart';
import '../services/api_client.dart';
import '../services/live_status_client.dart';
import '../services/local_store.dart';
import '../services/push_coordinator.dart';
import '../services/push_event_gate.dart';

/// Estado central de la app: consulta periódica, estado mostrado, conectividad,
/// alarma, WebSocket de primer plano y eventos push. El sondeo HTTP sigue
/// siendo el respaldo y la reconciliación autoritativa.
class StatusController extends ChangeNotifier {
  StatusController({
    required ApiClient api,
    required LocalStore store,
    required AlarmRunner alarm,
    LiveStatusClient? live,
    ReinforcementScheduler? reinforcement,
  })  : _api = api,
        _store = store,
        _alarm = alarm,
        _live = live,
        _reinforcement = reinforcement;

  final ApiClient _api;
  final LocalStore _store;
  final AlarmRunner _alarm;
  final ReinforcementScheduler? _reinforcement;
  LiveStatusClient? _live;
  PushCoordinator? _push;

  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;
  bool _foreground = true;

  SystemState? _serverState;
  DateTime? _lastUpdate;
  DateTime? _statusResponseAt;
  DateTime? _sensorReceivedAt;
  int? _sensorAgeAtResponseMs;
  int _staleAfterMs = 2500;
  String? _statusSource;
  DateTime? _lastAttempt;
  bool _online = false;
  SystemState? _lastAlertState;
  DateTime? _lastAlertTime;

  SystemState? _activeAlarmState;
  bool _alarmSilenced = false;

  String _baseUrl = '';
  bool _liveConnected = false;
  List<AlertHistoryEntry> _alertHistory = const <AlertHistoryEntry>[];
  PushEventGate _pushGate = PushEventGate();
  final LiveUpdateGate _liveGate = LiveUpdateGate();
  String? _pendingPushTestId;
  String? _earlyPushTestId;
  DateTime? _pendingPushTestAt;
  DateTime? _lastPushTestAt;
  String? _pushTestReceiptSaveError;

  // --- Consultas de solo lectura -------------------------------------------

  SystemState get displayState =>
      _serverState ?? _storedStatus.state ?? SystemState.noLink;
  bool get online => _online;
  DateTime? get lastUpdate => _lastUpdate;
  DateTime? get sensorReceivedAt => _sensorReceivedAt;
  String? get statusSource => _statusSource;
  int? get sensorAgeMs {
    final age = _sensorAgeAtResponseMs;
    final received = _statusResponseAt;
    if (age == null || received == null) return null;
    return age +
        DateTime.now()
            .difference(received)
            .inMilliseconds
            .clamp(0, 1 << 31)
            .toInt();
  }

  String get statusFreshnessLabel {
    if (!_online) {
      if (_lastUpdate == null)
        return 'Sin conexión; no hay estado reciente guardado.';
      return 'Sin conexión al servidor. Último estado consultado hace '
          '${_formatAge(DateTime.now().difference(_lastUpdate!))}; no confirma la situación actual.';
    }
    if (_statusSource == 'MANUAL') {
      final manualAge = _sensorReceivedAt == null
          ? 'hora no informada'
          : 'registrada hace ${_formatAge(DateTime.now().difference(_sensorReceivedAt!))}';
      return 'Alerta manual $manualAge; no es una medición actual del sensor.';
    }
    if (_statusSource == 'TELEMETRY') {
      final age = sensorAgeMs;
      final stale = age == null || age >= _staleAfterMs;
      return stale
          ? 'La muestra del sensor no está vigente · ${_sensorAgeLabel()}'
          : 'Muestra del sensor reciente · ${_sensorAgeLabel()}';
    }
    if (_statusSource == 'WEBSOCKET') {
      return 'Lectura en directo; esperando confirmación.';
    }
    if (_statusSource == 'PUSH') {
      return 'Notificación recibida; esperando confirmación del servidor.';
    }
    return 'Servidor accesible; vigencia de la muestra no informada.';
  }

  DateTime? get lastAttempt => _lastAttempt;
  String get baseUrl => _baseUrl;
  SystemState? get lastAlertState => _lastAlertState;
  DateTime? get lastAlertTime => _lastAlertTime;
  SystemState? get alarmState => _activeAlarmState;
  bool get alarmSilenced => _alarmSilenced;
  bool get alarmActive => _activeAlarmState != null && !_alarmSilenced;
  bool get liveConnected => _liveConnected;
  bool get pushEnabled => _push?.enabled ?? false;
  bool get pushPermissionDenied => _push?.permissionDenied ?? false;
  String get pushStatusLabel => _push?.statusLabel ?? 'No configuradas';
  bool get pushRegistered => _push?.registered ?? false;
  String? get pendingPushTestId => _pendingPushTestId;
  DateTime? get pendingPushTestAt => _pendingPushTestAt;
  DateTime? get lastPushTestAt => _lastPushTestAt;
  String? get pushTestReceiptSaveError => _pushTestReceiptSaveError;

  /// Historial local de alertas recibidas, del más reciente al más antiguo
  /// (máximo [LocalStore.maxAlertHistoryEntries] entradas).
  List<AlertHistoryEntry> get alertHistory => _alertHistory;

  StoredStatus _storedStatus = StoredStatus.empty;

  // --- Ciclo de vida --------------------------------------------------------

  Future<void> loadPersisted() async {
    final savedUrl = await _store.loadServerUrl();
    final url = (savedUrl != null && savedUrl.trim().isNotEmpty)
        ? savedUrl
        : _api.defaultBaseUrl;
    _api.configureBaseUrl(url);
    _baseUrl = _api.baseUrl;

    final stored = await _store.loadStatus();
    _storedStatus = stored;
    _lastUpdate = stored.lastUpdate;
    _lastAlertState = stored.lastAlertState;
    _lastAlertTime = stored.lastAlertTime;
    // No se cancela aquí un refuerzo pendiente: el estado guardado puede ser
    // anterior a una alerta recibida con la app cerrada. El primer sondeo
    // autoritativo lo conserva o lo cancela según el estado real.
    final lastEvent = await _store.loadLastPushEventId();
    final lastSequence = await _store.loadLastPushSequence();
    final background = await _store.loadBackgroundPush();
    final backgroundEvent = background?['eventId'];
    _pushGate = PushEventGate(
      lastEventId:
          lastEvent ?? (backgroundEvent is String ? backgroundEvent : null),
      lastSequence: lastSequence,
    );
    final testRequest = await _store.loadPushTestRequest();
    _pendingPushTestId = testRequest?['id'] as String?;
    _pendingPushTestAt = testRequest?['at'] as DateTime?;
    final testReceipt = await _store.loadPushTestReceipt();
    _lastPushTestAt = testReceipt?['at'] as DateTime?;
    try {
      _alertHistory = await _store.loadAlertHistory();
    } catch (_) {
      _alertHistory = const <AlertHistoryEntry>[];
    }
    _notify();
  }

  void attachPush(PushCoordinator push) {
    _push = push;
  }

  void start() {
    _timer?.cancel();
    unawaited(refresh());
    if (_foreground) _startLive();
    unawaited(_push?.start());
    _timer =
        Timer.periodic(AppConfig.pollInterval, (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    if (_polling || _disposed) return;
    _polling = true;
    _lastAttempt = DateTime.now();
    try {
      final snapshot = await _api.fetchStatusSnapshot();
      if (_disposed) return;
      final state =
          snapshot.source == 'MANUAL' && snapshot.state == SystemState.alert
              ? SystemState.manualAlert
              : snapshot.state;
      _serverState = state;
      _online = true;
      _statusSource = snapshot.source;
      _sensorReceivedAt = snapshot.receivedAtUtc;
      _sensorAgeAtResponseMs = snapshot.ageMs;
      _staleAfterMs = snapshot.staleAfterMs ?? 2500;
      _statusResponseAt = DateTime.now();
      await _persistState(state, DateTime.now());
      _applyAlarm(state, fresh: true);
    } catch (_) {
      if (_disposed) return;
      _online = false;
      _applyAlarm(null, fresh: false);
    } finally {
      _polling = false;
      _notify();
    }
  }

  /// Mensaje FCM en primer plano: actualiza la UI de inmediato y luego
  /// reconcilia con la API. Un duplicado solo provoca reconciliación.
  void applyPushUpdate(PushUpdate update) {
    if (_disposed) return;
    if (update.testId != null) {
      unawaited(_recordPushTestReceipt(update.testId!));
      return;
    }
    if (!_pushGate.accept(update, lastAuthoritativeUpdate: _lastUpdate)) {
      unawaited(refresh());
      return;
    }
    final state = update.manual && update.state == SystemState.alert
        ? SystemState.manualAlert
        : update.state;
    _serverState = state;
    _online = true;
    _statusSource = 'PUSH';
    _applyAlarm(state, fresh: true, pushEventId: update.eventId);
    unawaited(_persistState(state, DateTime.now()));
    unawaited(_store.savePushCursor(update.eventId, update.sequence));
    _notify();
    unawaited(refresh());
  }

  /// Apertura desde una notificación: nunca se aplica como estado nuevo; se
  /// consulta la fuente autoritativa. Si no hay red, se conserva lo guardado.
  Future<void> handlePushOpened(PushUpdate update) async {
    if (_disposed) return;
    if (update.testId != null) {
      await _recordPushTestReceipt(update.testId!);
      return;
    }
    _pushGate.markSeen(update);
    unawaited(_store.savePushCursor(update.eventId, update.sequence));
    await refresh();
  }

  /// Estado recibido por WebSocket de primer plano. Es el mismo `estado`
  /// público del backend, sin datos privados. El sondeo sigue reconciliando.
  void applyLiveUpdate(LiveUpdate update) {
    if (_disposed || !_liveGate.accept(update)) return;
    final state = update.state;
    _serverState = state;
    _online = true;
    _statusSource = 'WEBSOCKET';
    _applyAlarm(state, fresh: true);
    unawaited(_persistState(state, DateTime.now()));
    _notify();
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (foreground) {
      _startLive();
      unawaited(refresh());
    } else {
      _live?.stop();
    }
    _notify();
  }

  void _startLive() {
    if (!AppConfig.wsEnabled || _disposed) return;
    final live = _live ??= LiveStatusClient(
      uriProvider: _api.liveStatusUri,
      onUpdate: applyLiveUpdate,
      onStateChanged: _onLiveState,
    );
    live.start();
  }

  void _onLiveState(bool connected) {
    _liveConnected = connected;
    _notify();
  }

  Future<void> _persistState(SystemState state, DateTime when) async {
    _lastUpdate = when;
    if (state.triggersAlarm) {
      _lastAlertState = state;
      _lastAlertTime = when;
    }
    _storedStatus = StoredStatus(
      state: state,
      lastUpdate: when,
      lastAlertState: _lastAlertState,
      lastAlertTime: _lastAlertTime,
    );
    try {
      await _store.saveStatus(state, when);
    } catch (_) {
      // Si falla el guardado local, se mantiene el estado en memoria.
    }
  }

  void silenceAlarm() {
    if (_activeAlarmState == null) return;
    _alarmSilenced = true;
    unawaited(_alarm.stop());
    _notify();
  }

  void rearmAlarm() {
    final state = _activeAlarmState;
    if (state == null) return;
    _alarmSilenced = false;
    unawaited(_alarm.start(state));
    _notify();
  }

  Future<void> updateServerUrl(String url) async {
    final push = _push;
    if (push != null) await push.unregister();
    _live?.stop();
    _liveConnected = false;
    _api.configureBaseUrl(url);
    _baseUrl = _api.baseUrl;
    _pushGate = PushEventGate();
    _liveGate.reset();
    unawaited(_reinforcement?.cancel());
    _serverState = null;
    _statusSource = null;
    _sensorReceivedAt = null;
    _sensorAgeAtResponseMs = null;
    _staleAfterMs = 2500;
    _statusResponseAt = null;
    _lastUpdate = null;
    _online = false;
    try {
      await _store.saveServerUrl(_baseUrl);
    } catch (_) {}
    if (push != null) await push.start(force: true);
    if (_foreground) _startLive();
    _notify();
    await refresh();
  }

  Future<void> setPushEnabled(bool value) async {
    await _push?.setEnabled(value);
    _notify();
  }

  Future<String> requestPushTest() async {
    if (!pushEnabled || !pushRegistered) {
      throw StateError(
          'Activa y registra las notificaciones antes de probar FCM.');
    }
    final installationId = await _store.loadOrCreateInstallationId();
    final testId = await _api.requestPushTest(installationId: installationId);
    final requestedAt = DateTime.now();
    await _store.savePushTestRequest(testId, requestedAt);
    _pendingPushTestId = testId;
    _pendingPushTestAt = requestedAt;
    _pushTestReceiptSaveError = null;
    _notify();
    if (_earlyPushTestId == testId) {
      _earlyPushTestId = null;
      await _recordPushTestReceipt(testId);
    } else {
      _earlyPushTestId = null;
    }
    return testId;
  }

  Future<void> runLocalAlarmTest() async {
    if (_activeAlarmState != null || _alarm.isRunning) {
      throw StateError(
          'No se puede probar el teléfono durante una alerta activa.');
    }
    await _alarm.runSelfTest();
  }

  Future<void> _recordPushTestReceipt(String testId) async {
    if (testId != _pendingPushTestId) {
      _earlyPushTestId = testId;
      return;
    }
    final receivedAt = DateTime.now();
    try {
      await _store.savePushTestReceipt(testId, receivedAt);
      _pushTestReceiptSaveError = null;
    } catch (error) {
      _pushTestReceiptSaveError = error.toString();
    }
    _lastPushTestAt = receivedAt;
    _pendingPushTestId = null;
    _pendingPushTestAt = null;
    _notify();
  }

  void notifyExternalChange() => _notify();

  void _applyAlarm(
    SystemState? state, {
    required bool fresh,
    String? pushEventId,
  }) {
    // Sin datos nuevos (sin conexión) se conserva la alarma vigente: no se
    // silencia una alerta real por un corte de red.
    if (!fresh || state == null) return;
    if (state.triggersAlarm) {
      if (_activeAlarmState != state) {
        _activeAlarmState = state;
        _alarmSilenced = false;
        unawaited(_alarm.start(state));
        unawaited(_recordAlertHistory(state));
        // Solo el push real programa el refuerzo. El sondeo confirma el
        // estado, pero no debe reiniciar ni duplicar la cuenta atrás.
        if (pushEventId != null) {
          unawaited(_reinforcement?.schedule(eventId: pushEventId));
        }
      }
    } else {
      // Cualquier confirmación de estado no-alerta (push, sondeo o
      // WebSocket) cancela el refuerzo pendiente.
      unawaited(_reinforcement?.cancel());
      if (_activeAlarmState != null) {
        _activeAlarmState = null;
        _alarmSilenced = false;
        unawaited(_alarm.stop());
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Registra una alerta recibida en el historial local.
  ///
  /// Solo se llama al entrar o cambiar de tipo de alerta (no en cada sondeo),
  /// se mantiene en memoria y se persiste en SharedPreferences limitado a los
  /// últimos [LocalStore.maxAlertHistoryEntries] eventos. No usa red.
  Future<void> _recordAlertHistory(SystemState state) async {
    final entry = AlertHistoryEntry(state: state, createdAt: DateTime.now());
    final updated = <AlertHistoryEntry>[entry, ..._alertHistory];
    _alertHistory = updated.length > LocalStore.maxAlertHistoryEntries
        ? updated.sublist(0, LocalStore.maxAlertHistoryEntries)
        : updated;
    _notify();
    try {
      await _store.appendAlertHistory(entry);
    } catch (_) {
      // Si falla el guardado, el historial en memoria sigue disponible.
    }
  }

  String _sensorAgeLabel() {
    final age = sensorAgeMs;
    if (age == null) return 'antigüedad no informada';
    return 'última muestra hace ${_formatAge(Duration(milliseconds: age))}';
  }

  String _formatAge(Duration age) {
    final seconds = age.inSeconds < 0 ? 0 : age.inSeconds;
    if (seconds < 60) return '${seconds}s';
    final minutes = seconds ~/ 60;
    final remaining = seconds % 60;
    if (minutes < 60) return '${minutes}m ${remaining}s';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_live?.dispose());
    unawaited(_push?.dispose());
    super.dispose();
  }
}
