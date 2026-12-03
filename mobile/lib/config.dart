/// Configuración global de la aplicación.
class AppConfig {
  AppConfig._();

  /// URL base por defecto del Dashboard. Se puede fijar al compilar con:
  /// --dart-define=API_BASE_URL=https://192.168.1.50:8443
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://sismoalert.local',
  );

  static const String appName = 'SismoAlert';
  static const Duration pollInterval = Duration(seconds: 5);
  static const Duration requestTimeout = Duration(seconds: 4);
}
