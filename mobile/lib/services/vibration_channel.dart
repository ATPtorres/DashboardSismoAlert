import 'package:flutter/services.dart';

/// Canal nativo (Android) para vibración fuerte con patrón repetitivo.
///
/// Se implementa en `MainActivity.kt` con `VibrationEffect.createWaveform` para
/// no depender de la vibración suave de Flutter y funcionar en bucle hasta que
/// se detenga explícitamente.
class VibrationChannel {
  static const MethodChannel _channel = MethodChannel('com.sismoalert/mobile/vibration');

  Future<void> start() async {
    await _channel.invokeMethod<void>('start');
  }

  Future<void> stop() async {
    await _channel.invokeMethod<void>('stop');
  }
}
