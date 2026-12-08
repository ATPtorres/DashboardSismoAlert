import 'package:flutter_test/flutter_test.dart';
import 'package:sismoalert_mobile/models/notification_details.dart';
import 'package:sismoalert_mobile/models/push_update.dart';

void main() {
  test('encodes and restores local notification details payload', () {
    final details = NotificationDetails(
      title: 'ALERTA SÍSMICA',
      body: 'Evacúa con calma.',
      stateRaw: 'ALERTA',
      occurredAt: DateTime.utc(2026, 12, 8, 3, 10, 30),
      eventId: 'evt-1',
      sequence: 7,
      source: 'Notificación push',
      manual: true,
    );

    final restored = NotificationDetails.fromPayload(details.encodePayload());

    expect(restored.title, 'ALERTA SÍSMICA');
    expect(restored.body, 'Evacúa con calma.');
    expect(restored.stateRaw, 'ALERTA');
    expect(restored.eventId, 'evt-1');
    expect(restored.sequence, 7);
    expect(restored.manual, isTrue);
    expect(restored.source, 'Notificación push');
    expect(restored.occurredAt?.toUtc(), DateTime.utc(2026, 12, 8, 3, 10, 30));
  });

  test('keeps compatibility with legacy reinforcement payload', () {
    final restored = NotificationDetails.fromPayload('alert-reinforcement');

    expect(restored.title, contains('REFUERZO'));
    expect(restored.stateRaw, 'ALERTA');
    expect(restored.source, 'Refuerzo de alerta');
  });

  test('builds details from a push update', () {
    final update = PushUpdate.fromData(const <String, dynamic>{
      'estado': 'ALERTA_MANUAL',
      'transitionId': 't-99',
      'sequence': '12',
      'sentAt': '2026-12-08T03:10:30Z',
      'manual': '1',
    }, title: 'Titulo', body: 'Cuerpo');

    final details = NotificationDetails.fromPush(update!);

    expect(details.title, 'Titulo');
    expect(details.body, 'Cuerpo');
    expect(details.stateRaw, 'ALERTA_MANUAL');
    expect(details.eventId, 't-99');
    expect(details.sequence, 12);
    expect(details.manual, isTrue);
  });
}
