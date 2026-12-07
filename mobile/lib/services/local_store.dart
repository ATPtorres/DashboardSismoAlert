import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/alert_history_entry.dart';
import '../models/emergency_plan.dart';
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
  static const String _keyPushTestPendingId = 'push_test_pending_id';
  static const String _keyPushTestRequestedAt = 'push_test_requested_at_ms';
  static const String _keyPushTestReceivedId = 'push_test_received_id';
  static const String _keyPushTestReceivedAt = 'push_test_received_at_ms';
  static const String _keyEmergencyPlan = 'emergency_plan_local';
  static const String _keyLargeText = 'accessibility_large_text';
  static const String _keyAlertHistory = 'alert_history_local';

  /// Límite del historial local de alertas: solo se conservan los últimos
  /// eventos (requisito: máximo 100).
  static const int maxAlertHistoryEntries = 100;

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

  Future<void> savePushTestRequest(String testId, DateTime requestedAt) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPushTestPendingId, testId);
    await prefs.setInt(_keyPushTestRequestedAt, requestedAt.millisecondsSinceEpoch);
  }

  Future<Map<String, dynamic>?> loadPushTestRequest() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_keyPushTestPendingId);
    final at = prefs.getInt(_keyPushTestRequestedAt);
    if (id == null || at == null) return null;
    return {'id': id, 'at': DateTime.fromMillisecondsSinceEpoch(at)};
  }

  Future<void> savePushTestReceipt(String testId, DateTime receivedAt) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPushTestReceivedId, testId);
    await prefs.setInt(_keyPushTestReceivedAt, receivedAt.millisecondsSinceEpoch);
    await prefs.remove(_keyPushTestPendingId);
    await prefs.remove(_keyPushTestRequestedAt);
  }

  Future<Map<String, dynamic>?> loadPushTestReceipt() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_keyPushTestReceivedId);
    final at = prefs.getInt(_keyPushTestReceivedAt);
    if (id == null || at == null) return null;
    return {'id': id, 'at': DateTime.fromMillisecondsSinceEpoch(at)};
  }

  Future<EmergencyPlan> loadEmergencyPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyEmergencyPlan);
    if (raw == null) return const EmergencyPlan();
    final decoded = json.decode(raw);
    if (decoded is Map) return EmergencyPlan.fromJson(decoded);
    throw const FormatException('El plan de emergencia local no es válido.');
  }

  Future<void> saveEmergencyPlan(EmergencyPlan plan) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyEmergencyPlan, json.encode(plan.toJson()));
  }

  Future<bool> loadLargeTextEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyLargeText) ?? false;
  }

  Future<void> saveLargeTextEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLargeText, enabled);
  }

  /// Historial local de alertas recibidas, del más reciente al más antiguo.
  /// Nunca supera [maxAlertHistoryEntries] y no usa red.
  Future<List<AlertHistoryEntry>> loadAlertHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyAlertHistory);
    if (raw == null || raw.isEmpty) return const <AlertHistoryEntry>[];
    final decoded = json.decode(raw);
    if (decoded is! List) return const <AlertHistoryEntry>[];
    final entries = <AlertHistoryEntry>[];
    for (final item in decoded) {
      if (item is Map) {
        try {
          entries.add(
            AlertHistoryEntry.fromJson(Map<String, dynamic>.from(item)),
          );
        } catch (_) {
          // Entrada corrupta: se descarta sin perder el resto del historial.
        }
      }
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (entries.length > maxAlertHistoryEntries) {
      return entries.sublist(0, maxAlertHistoryEntries);
    }
    return entries;
  }

  Future<void> saveAlertHistory(List<AlertHistoryEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    final sorted = [...entries]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final trimmed = sorted.length > maxAlertHistoryEntries
        ? sorted.sublist(0, maxAlertHistoryEntries)
        : sorted;
    await prefs.setString(
      _keyAlertHistory,
      json.encode(trimmed.map((entry) => entry.toJson()).toList()),
    );
  }

  /// Agrega una alerta al inicio del historial y descarta la más antigua si
  /// se supera el límite.
  Future<void> appendAlertHistory(AlertHistoryEntry entry) async {
    final current = await loadAlertHistory();
    await saveAlertHistory(<AlertHistoryEntry>[entry, ...current]);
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
