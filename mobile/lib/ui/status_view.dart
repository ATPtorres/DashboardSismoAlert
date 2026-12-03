import 'package:flutter/material.dart';

import '../controller/status_controller.dart';
import '../models/system_state.dart';
import '../theme.dart';
import 'format.dart';

class StatusView extends StatelessWidget {
  const StatusView({super.key, required this.controller});

  final StatusController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.displayState;

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          if (!controller.online) _OfflineBanner(lastUpdate: controller.lastUpdate),
          if (!controller.online) const SizedBox(height: 16),
          _StatusCard(state: state, online: controller.online),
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
            server: controller.baseUrl,
          ),
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar ahora'),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state, required this.online});

  final SystemState state;
  final bool online;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: state.color,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: state.color.withOpacity(0.35),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(state.icon, size: 96, color: Colors.white),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              state.label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 52,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: 1.5,
                height: 1.0,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            state.message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              height: 1.25,
            ),
          ),
          if (!online) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Text(
                'Último estado conocido',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.lastUpdate});

  final DateTime? lastUpdate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, color: Color(0xFFB45309), size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sin conexión con el servidor',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Mostrando el último estado guardado · ${formatDateTime(lastUpdate)}',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF92400E)),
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kGray.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                silenced ? Icons.volume_off : Icons.history,
                color: kGray,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  silenced
                      ? 'Alarma silenciada en este dispositivo.'
                      : 'Este es el último estado conocido. Sin conexión, no se activa la sirena.',
                  style: const TextStyle(fontSize: 15, color: Color(0xFF374151)),
                ),
              ),
            ],
          ),
          if (canRearm) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: onRearm,
                icon: const Icon(Icons.notifications_active),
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
    required this.server,
  });

  final bool online;
  final DateTime? lastUpdate;
  final String server;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: online ? kGreen : kRed,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                online ? 'Conectado al servidor' : 'Sin conexión',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Row(label: 'Última actualización', value: formatDateTime(lastUpdate)),
          const SizedBox(height: 8),
          _Row(label: 'Servidor', value: server.isEmpty ? '—' : server),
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, color: kGray, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 14, color: Color(0xFF1F2937)),
          ),
        ),
      ],
    );
  }
}
