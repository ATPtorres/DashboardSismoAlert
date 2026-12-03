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
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Center(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: kGreen.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.verified_user, color: kGreen, size: 48),
              ),
              const SizedBox(height: 10),
              const Text(
                AppConfig.appName,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
              FutureBuilder<PackageInfo>(
                future: _packageInfo,
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  final version = info == null
                      ? '—'
                      : 'Versión ${info.version} (${info.buildNumber})';
                  return Text(
                    version,
                    style: const TextStyle(fontSize: 14, color: kGray),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Container(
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
                      color: controller.online ? kGreen : kRed,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    controller.online ? 'Conectado al servidor' : 'Sin conexión',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const Divider(height: 24),
              _InfoRow(label: 'Servidor', value: controller.baseUrl.isEmpty ? '—' : controller.baseUrl),
              const SizedBox(height: 10),
              _InfoRow(label: 'Última actualización', value: formatDateTime(controller.lastUpdate)),
              const SizedBox(height: 10),
              _InfoRow(
                label: 'Última alerta',
                value: controller.lastAlertState == null
                    ? '—'
                    : '${controller.lastAlertState!.label} · ${formatDateTime(controller.lastAlertTime)}',
              ),
              if (controller.displayState == SystemState.unknown) ...[
                const SizedBox(height: 10),
                _InfoRow(label: 'Estado recibido', value: 'No reconocido por la app'),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          onPressed: controller.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualizar ahora'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          onPressed: () => _editServer(context, controller),
          icon: const Icon(Icons.dns),
          label: const Text('Cambiar servidor'),
        ),
        const SizedBox(height: 24),
        const Text(
          'Monitor experimental de vibraciones. No predice terremotos ni sustituye las alertas oficiales.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: kGray, height: 1.4),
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
