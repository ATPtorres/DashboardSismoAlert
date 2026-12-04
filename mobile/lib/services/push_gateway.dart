/// Interfaz mínima de mensajería para poder probar permisos, tokens y
/// enrutamiento sin inicializar Firebase en las pruebas unitarias.
enum PushPermission { authorized, denied, unavailable, unknown }

class PushMessage {
  const PushMessage({required this.data, this.title, this.body});

  final Map<String, dynamic> data;
  final String? title;
  final String? body;
}

abstract class PushGateway {
  Future<void> initialize();
  Future<PushPermission> requestPermission();
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Stream<PushMessage> get onForeground;
  Stream<PushMessage> get onOpened;
  Future<PushMessage?> getInitialMessage();
  Future<void> deleteToken();
}
