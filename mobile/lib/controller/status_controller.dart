import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/stored_status.dart';
import '../models/system_state.dart';
import '../services/alarm_service.dart';
import '../services/api_client.dart';
import '../services/local_store.dart';

/// Estado central de la app: consulta periódica, estado mostrado, conectividad
/// y control de la alarma.
class StatusController extends ChangeNotifier {
  StatusController({
    required ApiClient api,
    required LocalStore store,
    required AlarmService alarm,
  })  : _api = api,
        _store = store,
        _alarm = alarm;

  final ApiClient _api;
  final LocalStore _store;
  final AlarmService _alarm;

  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;

  SystemState? _serverState;
  DateTime? _lastUpdate;
  DateTime? _lastAttempt;
  bool _online = false;
  SystemState? _lastAlertState;
  DateTime? _lastAlertTime;

  SystemState? _activeAlarmState;
  bool _alarmSilenced = false;

  String _baseUrl = '';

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
    _notify();
  }

  void start() {
    _timer?.cancel();
    unawaited(refresh());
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
      _lastUpdate = DateTime.now();
      try {
        await _store.saveStatus(state, _lastUpdate!);
        _storedStatus = StoredStatus(
          state: state,
          lastUpdate: _lastUpdate,
          lastAlertState: state.triggersAlarm ? state : _lastAlertState,
          lastAlertTime: state.triggersAlarm ? _lastUpdate : _lastAlertTime,
        );
        if (state.triggersAlarm) {
          _lastAlertState = state;
          _lastAlertTime = _lastUpdate;
        }
      } catch (_) {
        // Si falla el guardado local, se mantiene el estado en memoria.
      }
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
    _api.configureBaseUrl(url);
    _baseUrl = _api.baseUrl;
    try {
      await _store.saveServerUrl(_baseUrl);
    } catch (_) {}
    _serverState = null;
    _online = false;
    _notify();
    await refresh();
  }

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
    super.dispose();
  }
}
