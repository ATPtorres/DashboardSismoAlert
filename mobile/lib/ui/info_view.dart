import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config.dart';
import '../controller/status_controller.dart';
import '../models/system_state.dart';
import '../theme.dart';
import 'format.dart';

class InfoView extends StatefulWidget {
  const InfoView({super.key, required this.controller});

  final StatusController controller;

  @override
  State<InfoView> createState() => _InfoViewState();
}

class _InfoViewState extends State<InfoView> {
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Center(
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: kNavy,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Icon(Icons.verified_user, color: kYellow, size: 38),
              ),
              const SizedBox(height: 14),
              const Text(
                AppConfig.appName,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.4,
                  color: kNavy,
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<PackageInfo>(
                future: _packageInfo,
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  final version = info == null
                      ? '—'
                      : 'Versión ${info.version} (${info.buildNumber})';
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: kSurfaceMuted,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: kLine),
                    ),
                    child: Text(
                      version,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: kGrayText,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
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
                      color: controller.online ? kGreen : kRed,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    controller.online ? 'Conectado al servidor' : 'Sin conexión',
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
              _InfoRow(
                label: 'Servidor',
                value: controller.baseUrl.isEmpty ? '—' : controller.baseUrl,
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Última actualización',
                value: formatDateTime(controller.lastUpdate),
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Última alerta',
                value: controller.lastAlertState == null
                    ? '—'
                    : '${controller.lastAlertState!.label} · ${formatDateTime(controller.lastAlertTime)}',
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Actualización en vivo',
                value: controller.liveConnected
                    ? 'WebSocket conectado'
                    : 'Sondeo cada 5 s',
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Notificaciones push',
                value: controller.pushStatusLabel,
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Recibir avisos en segundo plano',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kNavy),
                ),
                subtitle: Text(
                  controller.pushPermissionDenied
                      ? 'Permiso denegado. Actívalo en los ajustes de Android.'
                      : 'Alertas y regreso a normal enviadas por el servidor.',
                  style: const TextStyle(fontSize: 12, color: kGrayText),
                ),
                value: controller.pushEnabled,
                onChanged: (value) {
                  controller.setPushEnabled(value);
                },
              ),
              if (controller.displayState == SystemState.unknown) ...[
                const SizedBox(height: 12),
                _InfoRow(
                  label: 'Estado recibido',
                  value: 'No reconocido por la app',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: controller.refresh,
            icon: const Icon(Icons.refresh, size: 20),
            label: const Text('Actualizar ahora'),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _editServer(context, controller),
            icon: const Icon(Icons.dns, size: 20),
            label: const Text('Cambiar servidor'),
          ),
        ),
        const SizedBox(height: 26),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kYellowSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kYellow),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: kNavy, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Monitor experimental de vibraciones. No predice terremotos ni sustituye las alertas oficiales.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: kNavy.withOpacity(0.82),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editServer(BuildContext context, StatusController controller) async {
    final textController = TextEditingController(text: controller.baseUrl);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dirección del servidor'),
        content: TextField(
          controller: textController,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'URL base',
            hintText: 'https://192.168.1.50:8443',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textController.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    textController.dispose();

    if (!mounted || result == null || result.isEmpty) return;

    final candidate = result.startsWith('http') ? result : 'https://$result';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dirección inválida. Ejemplo: https://192.168.1.50:8443')),
      );
      return;
    }
    await controller.updateServerUrl(result);
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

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
