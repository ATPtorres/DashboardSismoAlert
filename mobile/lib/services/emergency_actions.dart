import 'package:flutter/services.dart';

class EmergencyActions {
  static const MethodChannel _channel =
      MethodChannel('com.sismoalert/mobile/emergency');

  Future<void> openDialer(String phone) =>
      _channel.invokeMethod<void>('openDialer', {'phone': phone});

  Future<void> draftMessage({
    required String phone,
    required String message,
  }) =>
      _channel.invokeMethod<void>(
        'draftMessage',
        {'phone': phone, 'message': message},
      );
}
