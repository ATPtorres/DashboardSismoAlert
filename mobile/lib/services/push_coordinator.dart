import 'dart:async';

import '../models/push_update.dart';
import 'api_client.dart';
import 'local_store.dart';
import 'push_gateway.dart';

/// Coordina permiso Android 13+, registro/renovación/revocación del token FCM
/// y el enrutamiento foreground/background/apertura. No muestra notificaciones
/// locales en foreground: eso lo decide la alarma o la UI.
class PushCoordinator {
  PushCoordinator({
    required ApiClient api,
    required LocalStore store,
    required PushGateway gateway,
    required void Function(PushUpdate) onForeground,
    required Future<void> Function(PushUpdate) onOpened,
    required void Function() onChanged,
    Future<String> Function()? appVersion,
  })  : _api = api,
        _store = store,
        _gateway = gateway,
        _onForeground = onForeground,
        _onOpened = onOpened,
        _onChanged = onChanged,
        _appVersion = appVersion ?? (() async => '');

  final ApiClient _api;
  final LocalStore _store;
  final PushGateway _gateway;
  final void Function(PushUpdate) _onForeground;
  final Future<void> Function(PushUpdate) _onOpened;
  final void Function() _onChanged;
  final Future<String> Function() _appVersion;

  StreamSubscription<String>? _tokenSub;
  StreamSubscription<PushMessage>? _foregroundSub;
  StreamSubscription<PushMessage>? _openedSub;

  PushPermission permission = PushPermission.unknown;
  bool enabled = true;
  bool registered = false;
  String? lastError;
  bool _started = false;
  bool _registering = false;
  String? _lastRegisteredToken;

  String get statusLabel {
    if (!enabled) return 'Desactivadas';
    return switch (permission) {
      PushPermission.denied => 'Permiso denegado',
      PushPermission.unavailable => 'No configuradas',
      PushPermission.unknown => 'Pendiente de permiso',
      PushPermission.authorized =>
        registered ? 'Activas' : (lastError == null ? 'Registrando…' : 'No registradas'),
    };
  }

  bool get permissionDenied => permission == PushPermission.denied;

  Future<void> start({bool force = false}) async {
    if (_started && !force) return;
    _started = true;
    enabled = await _store.loadPushEnabled();
    if (!enabled) {
      _notify();
      return;
    }
    try {
      await _gateway.initialize();
      permission = await _gateway.requestPermission();
    } catch (_) {
      permission = PushPermission.unavailable;
      lastError = 'Firebase no está configurado en esta compilación.';
      _notify();
      return;
    }
    if (permission != PushPermission.authorized) {
      if (registered) await unregister();
      _notify();
      return;
    }

    _tokenSub ??= _gateway.onTokenRefresh.listen((token) {
      unawaited(_register(token));
    });
    _foregroundSub ??= _gateway.onForeground.listen(_handleForeground);
    _openedSub ??= _gateway.onOpened.listen((message) {
      unawaited(_handleOpened(message));
    });

    final initial = await _gateway.getInitialMessage();
    if (initial != null) await _handleOpened(initial);
    final token = await _gateway.getToken();
    if (token != null) await _register(token);
    _notify();
  }

  Future<void> _register(String token) async {
    if (!enabled || _registering) return;
    if (registered && token == _lastRegisteredToken) return;
    _registering = true;
    try {
      final installationId = await _store.loadOrCreateInstallationId();
      var version = '';
      try {
        version = await _appVersion();
      } catch (_) {}
      await _api.registerPushToken(
        installationId: installationId,
        token: token,
        appVersion: version,
      );
      _lastRegisteredToken = token;
      registered = true;
      lastError = null;
    } catch (error) {
      registered = false;
      lastError = error.toString();
    } finally {
      _registering = false;
      _notify();
    }
  }

  Future<void> unregister() async {
    try {
      final token = await _gateway.getToken();
      if (token != null) {
        final installationId = await _store.loadOrCreateInstallationId();
        await _api.revokePushToken(installationId: installationId, token: token);
      }
      await _gateway.deleteToken();
    } catch (error) {
      lastError = error.toString();
    } finally {
      registered = false;
      _lastRegisteredToken = null;
      _notify();
    }
  }

  Future<void> setEnabled(bool value) async {
    if (!value) {
      enabled = false;
      await _store.savePushEnabled(false);
      await unregister();
      _cancelSubscriptions();
      _started = false;
      _notify();
      return;
    }
    enabled = true;
    await _store.savePushEnabled(true);
    _started = false;
    await start(force: true);
  }

  /// Se invoca al cambiar de servidor: revoca el token del servidor anterior y
  /// lo registra en el nuevo sin detener el sondeo.
  Future<void> restartForServerChange() async {
    await unregister();
    _cancelSubscriptions();
    _started = false;
    enabled = await _store.loadPushEnabled();
    if (enabled) await start(force: true);
  }

  void _handleForeground(PushMessage message) {
    final update = PushUpdate.fromData(message.data, title: message.title, body: message.body);
    if (update != null) _onForeground(update);
  }

  Future<void> _handleOpened(PushMessage message) async {
    final update = PushUpdate.fromData(message.data, title: message.title, body: message.body);
    if (update != null) await _onOpened(update);
  }

  void _cancelSubscriptions() {
    _tokenSub?.cancel();
    _foregroundSub?.cancel();
    _openedSub?.cancel();
    _tokenSub = null;
    _foregroundSub = null;
    _openedSub = null;
  }

  void _notify() => _onChanged();

  Future<void> dispose() async {
    _cancelSubscriptions();
  }
}
