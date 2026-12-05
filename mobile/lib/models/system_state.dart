import 'package:flutter/material.dart';

/// Estados posibles reportados por `GET /api/public/status`.
///
/// El backend actual devuelve: NORMAL, ALERTA, REFERENCIA, ERROR_SENSOR y
/// SIN_ENLACE. ALERTA_MANUAL se contempla por compatibilidad y se trata con el
/// mismo comportamiento de alarma que ALERTA.
enum SystemState {
  normal(
    raw: 'NORMAL',
    label: 'NORMAL',
    message: 'El sistema reporta estado normal; no certifica condiciones del edificio.',
    color: Color(0xFF22C55E),
    icon: Icons.check_circle,
    triggersAlarm: false,
  ),
  alert(
    raw: 'ALERTA',
    label: 'ALERTA',
    message: 'Vibración sobre el criterio configurado. No es predicción sísmica ni aviso oficial.',
    color: Color(0xFFEF4444),
    icon: Icons.warning,
    triggersAlarm: true,
  ),
  manualAlert(
    raw: 'ALERTA_MANUAL',
    label: 'ALERTA MANUAL',
    message: 'Alerta emitida por administración.',
    color: Color(0xFFF97316),
    icon: Icons.notifications_active,
    triggersAlarm: true,
  ),
  noLink(
    raw: 'SIN_ENLACE',
    label: 'SIN ENLACE',
    message: 'Sin comunicación con el sistema.',
    color: Color(0xFF6B7280),
    icon: Icons.wifi_off,
    triggersAlarm: false,
  ),
  reference(
    raw: 'REFERENCIA',
    label: 'CALIBRANDO',
    message: 'El sensor se está calibrando.',
    color: Color(0xFF3B82F6),
    icon: Icons.tune,
    triggersAlarm: false,
  ),
  sensorError(
    raw: 'ERROR_SENSOR',
    label: 'SENSOR NO DISPONIBLE',
    message: 'El sensor de movimiento no responde.',
    color: Color(0xFFF59E0B),
    icon: Icons.error_outline,
    triggersAlarm: false,
  ),
  unknown(
    raw: 'DESCONOCIDO',
    label: 'DESCONOCIDO',
    message: 'Estado no reconocido.',
    color: Color(0xFF6B7280),
    icon: Icons.help_outline,
    triggersAlarm: false,
  );

  const SystemState({
    required this.raw,
    required this.label,
    required this.message,
    required this.color,
    required this.icon,
    required this.triggersAlarm,
  });

  /// Valor de `estado` tal como lo reporta la API (o se guarda localmente).
  final String raw;
  final String label;
  final String message;
  final Color color;
  final IconData icon;
  final bool triggersAlarm;

  static SystemState fromRaw(String? rawValue) {
    switch ((rawValue ?? '').trim().toUpperCase()) {
      case 'NORMAL':
        return SystemState.normal;
      case 'ALERTA':
        return SystemState.alert;
      case 'ALERTA_MANUAL':
        return SystemState.manualAlert;
      case 'SIN_ENLACE':
        return SystemState.noLink;
      case 'REFERENCIA':
        return SystemState.reference;
      case 'ERROR_SENSOR':
        return SystemState.sensorError;
      default:
        return SystemState.unknown;
    }
  }
}
