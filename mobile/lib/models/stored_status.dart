import 'system_state.dart';

/// Datos persistidos localmente para mostrarse sin conexión.
class StoredStatus {
  const StoredStatus({
    this.state,
    this.lastUpdate,
    this.lastAlertState,
    this.lastAlertTime,
  });

  final SystemState? state;
  final DateTime? lastUpdate;
  final SystemState? lastAlertState;
  final DateTime? lastAlertTime;

  static const StoredStatus empty = StoredStatus();
}
