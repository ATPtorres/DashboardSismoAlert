import 'dart:convert';

import 'push_update.dart';
import 'system_state.dart';

/// Información que se muestra en el pop-up al tocar una notificación.
///
/// Se construye a partir de un mensaje FCM abierto o del `payload` de una
/// notificación local. Los campos son opcionales porque no todas las
/// notificaciones (por ejemplo, las de prueba) traen la misma información.
class NotificationDetails {
  const NotificationDetails({
    required this.title,
    required this.body,
    this.stateRaw,
    this.occurredAt,
    this.eventId,
    this.sequence,
    this.manual = false,
    this.source = 'Notificación',
    this.test = false,
  });

  final String title;
  final String body;
  final String? stateRaw;
  final DateTime? occurredAt;
  final String? eventId;
  final int? sequence;
  final bool manual;
  final String source;
  final bool test;

  SystemState? get state =>
      stateRaw == null ? null : SystemState.fromRaw(stateRaw);

  /// Detalles de una notificación push (FCM) que el usuario abrió.
  factory NotificationDetails.fromPush(PushUpdate update) {
    final state = update.state;
    final isTest = update.testId != null;
    final title = update.title?.trim();
    final body = update.body?.trim();
    return NotificationDetails(
      title: (title == null || title.isEmpty)
          ? (isTest ? 'PRUEBA DE NOTIFICACIÓN' : 'SISMOALERT · ${state.label}')
          : title,
      body: (body == null || body.isEmpty) ? state.message : body,
      stateRaw: isTest ? null : state.raw,
      occurredAt: update.sentAt,
      eventId: update.eventId,
      sequence: update.sequence,
      manual: update.manual,
      source: isTest ? 'Push de prueba' : 'Notificación push',
      test: isTest,
    );
  }

  /// Reconstruye los detalles desde el `payload` de una notificación local.
  ///
  /// Acepta el valor antiguo `alert-reinforcement` para no perder las
  /// notificaciones que ya estaban programadas antes de este cambio.
  factory NotificationDetails.fromPayload(String? payload) {
    final raw = payload?.trim() ?? '';
    if (raw.isEmpty) {
      return const NotificationDetails(
        title: 'Notificación',
        body: '',
        source: 'Notificación',
      );
    }
    if (raw == 'alert-reinforcement') {
      return const NotificationDetails(
        title: 'ALERTA SÍSMICA · REFUERZO',
        body:
            'La alerta continúa activa. Evacúa ahora siguiendo el plan de evacuación.',
        stateRaw: 'ALERTA',
        source: 'Refuerzo de alerta',
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final sequenceRaw = map['sequence'];
        final atRaw = map['at']?.toString();
        return NotificationDetails(
          title: (map['title'] ?? '').toString(),
          body: (map['body'] ?? '').toString(),
          stateRaw: map['state']?.toString(),
          occurredAt: atRaw == null ? null : DateTime.tryParse(atRaw),
          eventId: map['eventId']?.toString(),
          sequence: sequenceRaw is int
              ? sequenceRaw
              : int.tryParse(sequenceRaw?.toString() ?? ''),
          manual: _asBool(map['manual']),
          source: (map['source'] ?? 'Notificación').toString(),
          test: _asBool(map['test']),
        );
      }
    } catch (_) {
      // Un payload no JSON (versiones anteriores) se muestra como texto.
    }
    return NotificationDetails(
      title: 'Notificación',
      body: raw,
      source: 'Notificación',
    );
  }

  String encodePayload() => jsonEncode(<String, dynamic>{
        'v': 1,
        'title': title,
        'body': body,
        if (stateRaw != null) 'state': stateRaw,
        if (occurredAt != null) 'at': occurredAt!.toUtc().toIso8601String(),
        if (eventId != null) 'eventId': eventId,
        if (sequence != null) 'sequence': sequence,
        if (manual) 'manual': true,
        'source': source,
        if (test) 'test': true,
      });

  static bool _asBool(Object? value) {
    final text = (value ?? '').toString().toLowerCase();
    return text == '1' || text == 'true';
  }
}
