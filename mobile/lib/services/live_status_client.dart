import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:web_socket_channel/io.dart';

import '../config.dart';
import '../models/live_update.dart';

/// Envoltorio mínimo sobre el canal para poder inyectar un socket falso en
/// pruebas sin abrir red.
class LiveSocket {
  const LiveSocket({
    required this.messages,
    required this.close,
    required this.send,
  });

  final Stream<dynamic> messages;
  final Future<void> Function() close;
  final void Function(String message) send;
}

typedef LiveSocketConnector = Future<LiveSocket> Function(Uri uri);
typedef RetryDelay = Duration Function(int attempt);

class ReconnectBackoff {
  const ReconnectBackoff({
    this.base = const Duration(seconds: 1),
    this.max = const Duration(seconds: 30),
  });

  final Duration base;
  final Duration max;

  Duration delay(int attempt) {
    final exponent = math.min(5, math.max(0, attempt));
    final milliseconds = base.inMilliseconds * (1 << exponent);
    return Duration(milliseconds: math.min(milliseconds, max.inMilliseconds));
  }
}

Future<LiveSocket> defaultLiveSocketConnector(Uri uri) async {
  final channel = IOWebSocketChannel.connect(
    uri,
    pingInterval: const Duration(seconds: 20),
    connectTimeout: AppConfig.liveStatusTimeout,
  );
  await channel.ready;
  return LiveSocket(
    messages: channel.stream,
    close: () async => channel.sink.close(),
    send: (message) => channel.sink.add(message),
  );
}

/// WebSocket de primer plano. Solo transporta el estado público mínimo; si
/// falla o se cierra, reintenta con backoff y el sondeo de la API continúa.
class LiveStatusClient {
  LiveStatusClient({
    required Uri? Function() uriProvider,
    required void Function(LiveUpdate) onUpdate,
    required void Function(bool connected) onStateChanged,
    LiveSocketConnector? connector,
    RetryDelay? retryDelay,
  })  : _uriProvider = uriProvider,
        _onUpdate = onUpdate,
        _onStateChanged = onStateChanged,
        _connector = connector ?? defaultLiveSocketConnector,
        _retryDelay = retryDelay ?? const ReconnectBackoff().delay;

  final Uri? Function() _uriProvider;
  final void Function(LiveUpdate) _onUpdate;
  final void Function(bool connected) _onStateChanged;
  final LiveSocketConnector _connector;
  final RetryDelay _retryDelay;

  LiveSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retryTimer;
  bool _enabled = false;
  bool _connecting = false;
  bool _connected = false;
  int _attempt = 0;

  bool get connected => _connected;

  void start() {
    if (_enabled) return;
    _enabled = true;
    _attempt = 0;
    unawaited(_connect());
  }

  void stop() {
    _enabled = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close().catchError((_) {}));
    _setConnected(false);
  }

  Future<void> _connect() async {
    if (!_enabled || _connecting) return;
    final uri = _uriProvider();
    if (uri == null) {
      _setConnected(false);
      return;
    }
    _connecting = true;
    var failed = false;
    try {
      final socket = await _connector(uri);
      if (!_enabled) {
        await socket.close();
        return;
      }
      _socket = socket;
      _attempt = 0;
      _setConnected(true);
      _subscription = socket.messages.listen(
        _handleMessage,
        onError: (_) => _retry(),
        onDone: _retry,
        cancelOnError: true,
      );
    } catch (_) {
      failed = true;
    } finally {
      _connecting = false;
    }
    if (failed) _scheduleRetry();
  }

  void _handleMessage(dynamic raw) {
    String? text;
    if (raw is String) {
      text = raw;
    } else if (raw is List<int>) {
      text = utf8.decode(raw, allowMalformed: true);
    }
    if (text == null || text.isEmpty) return;
    try {
      final decoded = json.decode(text);
      if (decoded is Map<String, dynamic>) {
        final update = LiveUpdate.fromJson(decoded);
        if (update != null) _onUpdate(update);
      }
    } catch (_) {
      // Un mensaje inválido no debe tumbar el sondeo ni la conexión.
    }
  }

  void _retry() {
    if (!_enabled) return;
    unawaited(_subscription?.cancel());
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close().catchError((_) {}));
    _setConnected(false);
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_enabled) return;
    _retryTimer?.cancel();
    final delay = _retryDelay(_attempt);
    _attempt = math.min(5, _attempt + 1);
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(_connect());
    });
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    _onStateChanged(value);
  }

  Future<void> dispose() async {
    stop();
  }
}
