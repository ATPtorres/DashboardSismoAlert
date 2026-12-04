import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sismoalert_mobile/models/live_update.dart';
import 'package:sismoalert_mobile/services/live_status_client.dart';

void main() {
  test('reconnect backoff grows and is capped', () {
    const backoff = ReconnectBackoff();
    expect(backoff.delay(0), const Duration(seconds: 1));
    expect(backoff.delay(1), const Duration(seconds: 2));
    expect(backoff.delay(5), const Duration(seconds: 30));
    expect(backoff.delay(99), const Duration(seconds: 30));
  });

  test('WebSocket reconnects after a failed connection and receives a status', () async {
    var calls = 0;
    final sockets = <StreamController<dynamic>>[];
    Future<LiveSocket> connector(Uri uri) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      final controller = StreamController<dynamic>.broadcast();
      sockets.add(controller);
      return LiveSocket(
        messages: controller.stream,
        close: () async {
          if (!controller.isClosed) await controller.close();
        },
        send: (_) {},
      );
    }

    final updates = <LiveUpdate>[];
    final states = <bool>[];
    final client = LiveStatusClient(
      uriProvider: () => Uri.parse('wss://example.test/ws'),
      onUpdate: updates.add,
      onStateChanged: states.add,
      connector: connector,
      retryDelay: (_) => Duration.zero,
    );

    client.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, greaterThanOrEqualTo(2));
    expect(client.connected, isTrue);

    sockets.last.add('{"type":"status","estado":"ALERTA","receivedAt":"2026-12-04T10:00:00Z"}');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(updates.single.state.raw, 'ALERTA');
    expect(states.last, isTrue);

    await client.dispose();
    expect(client.connected, isFalse);
  });

  test('a closed socket schedules another connection', () async {
    var calls = 0;
    final sockets = <StreamController<dynamic>>[];
    Future<LiveSocket> connector(Uri uri) async {
      calls++;
      final controller = StreamController<dynamic>.broadcast();
      sockets.add(controller);
      return LiveSocket(
        messages: controller.stream,
        close: () async {
          if (!controller.isClosed) await controller.close();
        },
        send: (_) {},
      );
    }

    final client = LiveStatusClient(
      uriProvider: () => Uri.parse('wss://example.test/ws'),
      onUpdate: (_) {},
      onStateChanged: (_) {},
      connector: connector,
      retryDelay: (_) => Duration.zero,
    );
    client.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 1);
    await sockets.first.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, greaterThanOrEqualTo(2));
    await client.dispose();
  });
}
