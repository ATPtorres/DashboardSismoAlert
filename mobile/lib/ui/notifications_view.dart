import 'package:flutter/material.dart';

import '../controller/status_controller.dart';
import '../models/alert_history_entry.dart';
import '../theme.dart';
import 'format.dart';

/// Pestaña "Notificaciones": historial local de alertas recibidas.
///
/// Muestra tipo de alerta, fecha y hora de cada evento recibido. Todo se
/// guarda en el dispositivo (SharedPreferences), sin base de datos remota, y
/// se limita a los últimos 100 eventos.
class NotificationsView extends StatelessWidget {
  const NotificationsView({super.key, required this.controller});

  final StatusController controller;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: controller.refresh,
      color: kNavy,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final history = controller.alertHistory;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              const Text(
                'NOTIFICACIONES',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                  color: kGrayText,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Alertas recibidas',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.4,
                  color: kNavy,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Historial guardado en este dispositivo con el tipo de alerta, la fecha y la hora en que se recibió.',
                style: TextStyle(fontSize: 14, height: 1.35, color: kGrayText),
              ),
              const SizedBox(height: 18),
              Container(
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
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: kYellow,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.notifications,
                            color: kNavy,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'HISTORIAL LOCAL',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: kGrayText,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: kSurfaceMuted,
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: kLine),
                          ),
                          child: Text(
                            '${history.length} de 100',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: kGrayText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Alertas recibidas: ${history.length}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: kNavy,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    if (history.isEmpty)
                      const _EmptyHistory()
                    else
                      for (final entry in history) _HistoryEntryTile(entry: entry),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Icon(Icons.notifications_none, size: 44, color: kGrayText),
        SizedBox(height: 10),
        Text(
          'Aún no se han recibido alertas.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: kNavy,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'Cuando la app reciba una alerta, quedará registrada aquí con su fecha, hora y tipo.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, height: 1.4, color: kGrayText),
        ),
      ],
    );
  }
}

class _HistoryEntryTile extends StatelessWidget {
  const _HistoryEntryTile({required this.entry});

  final AlertHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: kLine),
            ),
            child: Icon(entry.state.icon, color: entry.state.color, size: 20),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tipo de alerta',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: kGrayText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.state.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: kNavy,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today,
                      size: 14,
                      color: kGrayText,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'Fecha: ${formatDate(entry.createdAt)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kDarkText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.schedule, size: 14, color: kGrayText),
                    const SizedBox(width: 7),
                    Text(
                      'Hora: ${formatTime(entry.createdAt)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kDarkText,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
