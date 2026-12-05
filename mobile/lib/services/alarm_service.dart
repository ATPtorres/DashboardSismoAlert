import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/system_state.dart';
import 'notification_service.dart';
import 'vibration_channel.dart';

/// Interfaz de alarma para desacoplar el controlador de audio/vibración y
/// permitir pruebas sin canales de plataforma.
abstract class AlarmRunner {
  bool get isRunning;
  Future<void> start(SystemState state);
  Future<void> stop();
  Future<void> runSelfTest();
}

/// Coordina sonido local en bucle, vibración intensa, pantalla encendida y la
/// notificación prioritaria mientras hay una alerta activa.
class AlarmService implements AlarmRunner {
  AlarmService(this._notifications);

  final NotificationService _notifications;
  final AudioPlayer _player = AudioPlayer();
  final VibrationChannel _vibration = VibrationChannel();

  bool _running = false;
  bool _selfTest = false;
  Timer? _testTimer;
  @override
  bool get isRunning => _running;

  @override
  Future<void> start(SystemState state) async {
    if (_selfTest) {
      _testTimer?.cancel();
      _testTimer = null;
      _selfTest = false;
      _running = false;
    }
    if (_running) {
      await _safe(() => _notifications.showAlarm(title: _title(state), body: state.message));
      return;
    }
    _running = true;
    await _safe(() async {
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(1.0);
      await _player.play(AssetSource('audio/alarm.wav'));
    });
    await _safe(_vibration.start);
    await _safe(WakelockPlus.enable);
    await _safe(() => _notifications.showAlarm(title: _title(state), body: state.message));
  }

  @override
  Future<void> stop() async {
    _testTimer?.cancel();
    _testTimer = null;
    _selfTest = false;
    _running = false;
    await _safe(_player.stop);
    await _safe(_vibration.stop);
    await _safe(WakelockPlus.disable);
    await _safe(_notifications.cancelAlarm);
  }

  Future<void> runSelfTest() async {
    if (_running) throw StateError('La alarma ya está en ejecución.');
    _running = true;
    _selfTest = true;
    try {
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(1.0);
      await _player.play(AssetSource('audio/alarm.wav'));
      await _vibration.start();
      await WakelockPlus.enable();
      await _notifications.showAlarmTest();
      _testTimer = Timer(const Duration(seconds: 5), () {
        unawaited(stop());
      });
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> dispose() async {
    await stop();
    await _safe(_player.dispose);
  }

  String _title(SystemState state) =>
      state == SystemState.manualAlert ? 'ALERTA MANUAL' : 'VIBRACIÓN ANÓMALA';

  Future<void> _safe(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Un fallo puntual (permiso, audio, etc.) no debe romper el bucle de estado.
    }
  }
}
