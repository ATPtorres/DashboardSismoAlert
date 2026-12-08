import 'package:flutter/services.dart';

import '../config.dart';

class BackupAccess {
  static const MethodChannel _channel =
      MethodChannel('com.sismoalert/mobile/backup');

  Future<void> openWifiSettings() =>
      _channel.invokeMethod<void>('openWifiSettings');

  Future<void> openPanel() => _channel.invokeMethod<void>(
        'openBackupPanel',
        {'url': AppConfig.backupPanelUrl},
      );

  /// Indica si el teléfono está conectado a la red del SoftAp del receptor
  /// (subred 192.168.4.0/24). No distingue el SSID, así que no requiere permiso
  /// de ubicación.
  Future<bool> isBackupNetworkConnected() async {
    final connected =
        await _channel.invokeMethod<bool>('isBackupNetworkConnected');
    return connected ?? false;
  }
}
