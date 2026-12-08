/// Configuración global de la aplicación.
class AppConfig {
  AppConfig._();

  /// URL base por defecto del Dashboard. Se puede fijar al compilar con:
  /// --dart-define=API_BASE_URL=https://192.168.1.50:8443
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue:
        'https://stubble-earflap-upside.ngrok-free.dev/DashboardSismoAlert',
  );

  static const String backupWifiSsid = 'SismoAlert_Offline';
  static const String backupWifiPassword = 'SismoAlert2026';
  static const String backupPanelUrl = 'http://192.168.4.1/?v=3';

  /// WSS independiente para actualizaciones en primer plano. Si se deja vacío
  /// se deduce del host de la API y del puerto WS_PORT. El sondeo sigue activo
  /// como respaldo aunque el WebSocket esté deshabilitado o caído.
  static const String wsUrl = String.fromEnvironment(
    'WS_URL',
    defaultValue: '',
  );
  static const int wsPort = int.fromEnvironment('WS_PORT', defaultValue: 8444);
  static const String wsPath = String.fromEnvironment(
    'WS_PATH',
    defaultValue: '/ws',
  );
  static const bool wsEnabled = bool.fromEnvironment(
    'WS_ENABLED',
    defaultValue: true,
  );

  static const String appName = 'SismoAlert';
  static const Duration pollInterval = Duration(seconds: 5);
  static const Duration requestTimeout = Duration(seconds: 4);
  static const Duration liveStatusTimeout = Duration(seconds: 4);
}
