import 'package:flutter/material.dart';

import '../controller/status_controller.dart';
import '../models/system_state.dart';
import '../theme.dart';
import 'format.dart';

class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.controller,
    required this.onOpenBackupPanel,
  });

  final StatusController controller;
  final VoidCallback onOpenBackupPanel;

  @override
  Widget build(BuildContext context) {
    final state = controller.displayState;

    return RefreshIndicator(
      onRefresh: controller.refresh,
      color: kNavy,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          if (!controller.online)
            _OfflineBanner(
              lastUpdate: controller.lastUpdate,
              onOpenBackupPanel: onOpenBackupPanel,
            ),
          if (!controller.online) const SizedBox(height: 16),
          _StatusCard(
            state: state,
            online: controller.online,
            lastUpdate: controller.lastUpdate,
            freshnessLabel: controller.statusFreshnessLabel,
          ),
          if (state.triggersAlarm && !controller.alarmActive) ...[
            const SizedBox(height: 16),
            _AlarmPausedCard(
              silenced: controller.alarmSilenced,
              canRearm: controller.alarmState != null,
              onRearm: controller.rearmAlarm,
            ),
          ],
          const SizedBox(height: 20),
          _ConnectionTile(
            online: controller.online,
            lastUpdate: controller.lastUpdate,
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh, size: 20),
              label: const Text('Actualizar ahora'),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Desliza hacia abajo para actualizar el estado.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: kGrayText),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.state,
    required this.online,
    required this.lastUpdate,
    required this.freshnessLabel,
  });

  final SystemState state;
  final bool online;
  final DateTime? lastUpdate;
  final String freshnessLabel;

  static Color _background(SystemState state) {
    switch (state) {
      case SystemState.normal:
        return kNavy;
      case SystemState.alert:
        return kRed;
      case SystemState.manualAlert:
        return kOrange;
      case SystemState.reference:
        return kNavyLight;
      case SystemState.sensorError:
        return kYellow;
      case SystemState.noLink:
      case SystemState.unknown:
        return const Color(0xFF4B5563);
    }
  }

  static bool _darkText(SystemState state) => state == SystemState.sensorError;

  @override
  Widget build(BuildContext context) {
    final background = _background(state);
    final onColor = _darkText(state) ? kNavy : Colors.white;
    final secondary = onColor.withOpacity(0.82);
    final faint = onColor.withOpacity(0.16);

    return Semantics(
      liveRegion: true,
      label: 'Estado ${state.label}. ${state.message} $freshnessLabel',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: online ? kYellow : onColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'ESTADO ACTUAL',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: secondary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: faint,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      online ? 'EN LÍNEA' : 'SIN CONEXIÓN',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: onColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Icon(state.icon, size: 52, color: onColor),
              const SizedBox(height: 14),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  state.label,
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    height: 1.02,
                    color: onColor,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                state.message,
                textAlign: TextAlign.left,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                  color: secondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: secondary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      freshnessLabel,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: secondary,
                      ),
                    ),
                  ),
                ],
              ),
              if (!online) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: onColor == kNavy ? kNavy : kYellow,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    'Último estado conocido',
                    style: TextStyle(
                      color: onColor == kNavy ? kYellow : kNavy,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Container(height: 1, color: onColor.withOpacity(0.18)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.schedule, size: 15, color: secondary),
                  const SizedBox(width: 7),
                  Text(
                    lastUpdate == null
                        ? 'Sin datos recibidos aún'
                        : 'Actualizado ${formatTime(lastUpdate)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: secondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({
    required this.lastUpdate,
    required this.onOpenBackupPanel,
  });

  final DateTime? lastUpdate;
  final VoidCallback onOpenBackupPanel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kYellow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kYellowDark),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            label: 'Abrir opciones del SoftAp',
            child: Material(
              color: kNavy.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: onOpenBackupPanel,
                borderRadius: BorderRadius.circular(12),
                child: const SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(Icons.cloud_off, color: kNavy, size: 24),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sin conexión con el servidor',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: kNavy,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Sin conexión. Último estado consultado ${formatAge(lastUpdate == null ? null : DateTime.now().difference(lastUpdate!))} · ${formatDateTime(lastUpdate)}. No confirma el estado actual.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    color: kNavy.withOpacity(0.78),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlarmPausedCard extends StatelessWidget {
  const _AlarmPausedCard({
    required this.silenced,
    required this.canRearm,
    required this.onRearm,
  });

  final bool silenced;
  final bool canRearm;
  final VoidCallback onRearm;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: kYellowSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  silenced ? Icons.volume_off : Icons.history,
                  color: kNavy,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Alarma en pausa',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: kNavy,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      silenced
                          ? 'La sirena está silenciada en este dispositivo.'
                          : 'Este es el último estado conocido. Sin conexión, no se activa la sirena.',
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        color: kGrayText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (canRearm) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onRearm,
                icon: const Icon(Icons.notifications_active, size: 20),
                label: const Text('Volver a activar alarma'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectionTile extends StatelessWidget {
  const _ConnectionTile({
    required this.online,
    required this.lastUpdate,
  });

  final bool online;
  final DateTime? lastUpdate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CONEXIÓN',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: kGrayText,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: online ? kGreen : kRed,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                online ? 'Conectado al servidor' : 'Sin conexión',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: kNavy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 14),
          _Row(
              label: 'Última actualización', value: formatDateTime(lastUpdate)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: kGrayText,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            height: 1.35,
            color: kDarkText,
          ),
        ),
      ],
    );
  }
}
