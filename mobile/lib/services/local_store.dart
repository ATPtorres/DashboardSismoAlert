import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/stored_status.dart';
import '../models/system_state.dart';

/// Persistencia local mínima: último estado, última actualización y última
/// alerta, además de la dirección del servidor y el identificador anónimo de
/// instalación usado para registrar el token FCM.
class LocalStore {
  static const String _keyServerUrl = 'server_url';
  static const String _keyState = 'last_state';
  static const String _keyUpdate = 'last_update_ms';
  static const String _keyAlertState = 'last_alert_state';
  static const String _keyAlertTime = 'last_alert_ms';
  static const String _keyInstallationId = 'installation_id';
  static const String _keyPushEnabled = 'push_enabled';
  static const String _keyPushEventId = 'push_last_event_id';
  static const String _keyPushSequence = 'push_last_sequence';
  static const String _keyBackgroundEventId = 'push_background_event_id';
  static const String _keyBackgroundState = 'push_background_state';
  static const String _keyBackgroundAt = 'push_background_at_ms';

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

  Future<String> loadOrCreateInstallationId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_keyInstallationId);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = _uuidV4();
    await prefs.setString(_keyInstallationId, created);
    return created;
  }

  Future<bool> loadPushEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyPushEnabled) ?? true;
  }

  Future<void> savePushEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyPushEnabled, enabled);
  }

  Future<String?> loadLastPushEventId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyPushEventId);
  }

  Future<int?> loadLastPushSequence() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyPushSequence);
  }

  Future<void> savePushCursor(String? eventId, int? sequence) async {
    final prefs = await SharedPreferences.getInstance();
    if (eventId != null) await prefs.setString(_keyPushEventId, eventId);
    if (sequence != null) await prefs.setInt(_keyPushSequence, sequence);
  }

  /// Escrito por el isolate de FCM cuando la app está en segundo plano o
  /// terminada. No dispara la alarma por sí solo: al abrir se reconcilia.
  Future<void> saveBackgroundPush(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final eventId = (data['transitionId'] ?? data['eventId'] ?? '').toString();
    final estado = (data['estado'] ?? '').toString();
    if (eventId.isNotEmpty) await prefs.setString(_keyBackgroundEventId, eventId);
    if (estado.isNotEmpty) await prefs.setString(_keyBackgroundState, estado);
    await prefs.setInt(_keyBackgroundAt, DateTime.now().millisecondsSinceEpoch);
  }

  Future<Map<String, dynamic>?> loadBackgroundPush() async {
    final prefs = await SharedPreferences.getInstance();
    final eventId = prefs.getString(_keyBackgroundEventId);
    final estado = prefs.getString(_keyBackgroundState);
    final at = prefs.getInt(_keyBackgroundAt);
    if (eventId == null && estado == null) return null;
    return {'eventId': eventId, 'estado': estado, 'atMs': at};
  }

  String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
