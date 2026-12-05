import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/live_update.dart';
import '../models/push_update.dart';
import '../models/stored_status.dart';
import '../models/system_state.dart';
import '../services/alarm_service.dart';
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
  })  : _api = api,
        _store = store,
        _alarm = alarm,
        _live = live;

  final ApiClient _api;
  final LocalStore _store;
  final AlarmRunner _alarm;
  LiveStatusClient? _live;
  PushCoordinator? _push;

  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;
  bool _foreground = true;

  SystemState? _serverState;
  DateTime? _lastUpdate;
  DateTime? _lastAttempt;
  bool _online = false;
  SystemState? _lastAlertState;
  DateTime? _lastAlertTime;

  SystemState? _activeAlarmState;
  bool _alarmSilenced = false;

  String _baseUrl = '';
  bool _liveConnected = false;
  PushEventGate _pushGate = PushEventGate();
  final LiveUpdateGate _liveGate = LiveUpdateGate();

  // --- Consultas de solo lectura -------------------------------------------

  SystemState get displayState => _serverState ?? _storedStatus.state ?? SystemState.noLink;
  bool get online => _online;
  DateTime? get lastUpdate => _lastUpdate;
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

  StoredStatus _storedStatus = StoredStatus.empty;

  // --- Ciclo de vida --------------------------------------------------------

  Future<void> loadPersisted() async {
    final savedUrl = await _store.loadServerUrl();
    final url = (savedUrl != null && savedUrl.trim().isNotEmpty) ? savedUrl : _api.defaultBaseUrl;
    _api.configureBaseUrl(url);
    _baseUrl = _api.baseUrl;

    final stored = await _store.loadStatus();
    _storedStatus = stored;
    _lastUpdate = stored.lastUpdate;
    _lastAlertState = stored.lastAlertState;
    _lastAlertTime = stored.lastAlertTime;
    final lastEvent = await _store.loadLastPushEventId();
    final lastSequence = await _store.loadLastPushSequence();
    final background = await _store.loadBackgroundPush();
    final backgroundEvent = background?['eventId'];
    _pushGate = PushEventGate(
      lastEventId: lastEvent ?? (backgroundEvent is String ? backgroundEvent : null),
      lastSequence: lastSequence,
    );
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
    _timer = Timer.periodic(AppConfig.pollInterval, (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    if (_polling || _disposed) return;
    _polling = true;
    _lastAttempt = DateTime.now();
    try {
      final state = await _api.fetchStatus();
      if (_disposed) return;
      _serverState = state;
      _online = true;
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
    if (!_pushGate.accept(update, lastAuthoritativeUpdate: _lastUpdate)) {
      unawaited(refresh());
      return;
    }
    final state = update.manual && update.state == SystemState.alert
        ? SystemState.manualAlert
        : update.state;
    _serverState = state;
    _online = true;
    _applyAlarm(state, fresh: true);
    unawaited(_persistState(state, DateTime.now()));
    unawaited(_store.savePushCursor(update.eventId, update.sequence));
    _notify();
    unawaited(refresh());
  }

  /// Apertura desde una notificación: nunca se aplica como estado nuevo; se
  /// consulta la fuente autoritativa. Si no hay red, se conserva lo guardado.
  Future<void> handlePushOpened(PushUpdate update) async {
    if (_disposed) return;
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
    _serverState = null;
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

  void notifyExternalChange() => _notify();

  void _applyAlarm(SystemState? state, {required bool fresh}) {
    // Sin datos nuevos (sin conexión) se conserva la alarma vigente: no se
    // silencia una alerta real por un corte de red.
    if (!fresh || state == null) return;
    if (state.triggersAlarm) {
      if (_activeAlarmState != state) {
        _activeAlarmState = state;
        _alarmSilenced = false;
        unawaited(_alarm.start(state));
      }
    } else if (_activeAlarmState != null) {
      _activeAlarmState = null;
      _alarmSilenced = false;
      unawaited(_alarm.stop());
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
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
