import 'package:shared_preferences/shared_preferences.dart';

import '../models/stored_status.dart';
import '../models/system_state.dart';

/// Persistencia local mínima: último estado, última actualización y última
/// alerta, además de la dirección del servidor.
class LocalStore {
  static const String _keyServerUrl = 'server_url';
  static const String _keyState = 'last_state';
  static const String _keyUpdate = 'last_update_ms';
  static const String _keyAlertState = 'last_alert_state';
  static const String _keyAlertTime = 'last_alert_ms';

  Future<String?> loadServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyServerUrl);
  }

  Future<void> saveServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyServerUrl, url);
  }

  Future<StoredStatus> loadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final stateRaw = prefs.getString(_keyState);
    final updateMs = prefs.getInt(_keyUpdate);
    final alertRaw = prefs.getString(_keyAlertState);
    final alertMs = prefs.getInt(_keyAlertTime);
    return StoredStatus(
      state: stateRaw == null ? null : SystemState.fromRaw(stateRaw),
      lastUpdate: updateMs == null ? null : DateTime.fromMillisecondsSinceEpoch(updateMs),
      lastAlertState: alertRaw == null ? null : SystemState.fromRaw(alertRaw),
      lastAlertTime: alertMs == null ? null : DateTime.fromMillisecondsSinceEpoch(alertMs),
    );
  }

  Future<void> saveStatus(SystemState state, DateTime when) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyState, state.raw);
    await prefs.setInt(_keyUpdate, when.millisecondsSinceEpoch);
    if (state.triggersAlarm) {
      await prefs.setString(_keyAlertState, state.raw);
      await prefs.setInt(_keyAlertTime, when.millisecondsSinceEpoch);
    }
  }
}
