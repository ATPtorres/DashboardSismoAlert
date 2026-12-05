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
}
