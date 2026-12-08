import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../controller/status_controller.dart';
import '../models/notification_details.dart';
import '../services/accessibility_settings.dart';
import '../services/backup_access.dart';
import '../services/notification_tap_center.dart';
import '../theme.dart';
import 'alarm_overlay.dart';
import 'evacuation_view.dart';
import 'format.dart';
import 'info_view.dart';
import 'notifications_view.dart';
import 'status_view.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.accessibility,
  });

  final StatusController controller;
  final AccessibilitySettings accessibility;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;
  final BackupAccess _backupAccess = BackupAccess();
  bool _offlineDialogShownForOutage = false;
  BuildContext? _offlineDialogContext;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_handleConnectionChange);
    NotificationTapCenter.instance.addListener(_handleNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowOfflineDialog();
      _handleNotificationTap();
    });
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_handleConnectionChange);
    widget.controller.addListener(_handleConnectionChange);
    _offlineDialogShownForOutage = false;
    _maybeShowOfflineDialog();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleConnectionChange);
    NotificationTapCenter.instance.removeListener(_handleNotificationTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleConnectionChange() {
    if (widget.controller.online) {
      _offlineDialogShownForOutage = false;
      final dialogContext = _offlineDialogContext;
      _offlineDialogContext = null;
      if (dialogContext != null && dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      return;
    }
    _maybeShowOfflineDialog();
  }

  void _maybeShowOfflineDialog() {
    final controller = widget.controller;
    if (!mounted ||
        controller.online ||
        controller.lastAttempt == null ||
        _offlineDialogShownForOutage) {
      return;
    }
    _offlineDialogShownForOutage = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || controller.online) {
        _offlineDialogShownForOutage = false;
        return;
      }
      unawaited(_showOfflinePanel());
    });
  }

  Future<void> _showOfflinePanel() {
    if (!mounted) return Future<void>.value();
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        _offlineDialogContext = dialogContext;
        return AlertDialog(
          icon: const Icon(Icons.wifi_off, color: kOrange, size: 32),
          title: const Text('¿Sin internet?'),
          content: const Text(
            'Usa el sistema de respaldo Softapp.\n\n'
            '1. Conéctate al Wi-Fi ${AppConfig.backupWifiSsid} '
            '(clave: ${AppConfig.backupWifiPassword}).\n'
            '2. Desactiva los datos móviles y mantén el Wi-Fi encendido. '
            'Si Android avisa que la red no tiene internet, elige permanecer conectado.\n'
            '3. Vuelve aquí y abre el panel del receptor.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
            OutlinedButton.icon(
              onPressed: () => _runBackupAction(_backupAccess.openWifiSettings),
              icon: const Icon(Icons.settings, size: 18),
              label: const Text('Abrir Wi-Fi'),
            ),
            FilledButton.icon(
              onPressed: _requestOpenBackupPanel,
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: const Text('Abrir panel'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      _offlineDialogContext = null;
    });
  }

  /// El icono de la tarjeta sin conexión reabre el panel del SoftAp. Si el
  /// teléfono está en otra Wi-Fi o solo con datos móviles, se avisa antes.
  Future<void> _handleBackupPanelRequest() async {
    if (!await _isOnBackupNetwork()) {
      await _showSoftApWarning();
      return;
    }
    await _showOfflinePanel();
  }

  /// Abre el panel del receptor solo si la red actual es la del SoftAp.
  Future<void> _requestOpenBackupPanel() async {
    if (!await _isOnBackupNetwork()) {
      await _showSoftApWarning();
      return;
    }
    await _runBackupAction(_backupAccess.openPanel);
  }

  Future<bool> _isOnBackupNetwork() async {
    try {
      return await _backupAccess.isBackupNetworkConnected();
    } catch (_) {
      // Si el canal nativo no está disponible, no se bloquea el panel.
      return true;
    }
  }

  Future<void> _showSoftApWarning() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.wifi_off, color: kOrange, size: 32),
        title: const Text('Conéctate al SoftAp'),
        content: const Text(
          'Para poder acceder al panel tienes que apagar los datos móviles '
          'y estar conectado al servidor del SoftAp.\n\n'
          'Wi-Fi: ${AppConfig.backupWifiSsid}\n'
          'Clave: ${AppConfig.backupWifiPassword}\n\n'
          'Si Android avisa que la red no tiene internet, elige permanecer conectado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
          FilledButton.icon(
            onPressed: () => _runBackupAction(_backupAccess.openWifiSettings),
            icon: const Icon(Icons.settings, size: 18),
            label: const Text('Abrir Wi-Fi'),
          ),
        ],
      ),
    );
  }

  void _handleNotificationTap() {
    final details = NotificationTapCenter.instance.takePending();
    if (details == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_showNotificationDetails(details));
    });
  }

  Future<void> _showNotificationDetails(NotificationDetails details) async {
    if (!mounted) return;
    final state = details.state;
    final rows = <_DetailRow>[
      if (state != null) _DetailRow('Estado', state.label),
      if (details.occurredAt != null)
        _DetailRow('Hora', formatDateTime(details.occurredAt)),
      _DetailRow('Origen', details.source),
      if (details.manual) const _DetailRow('Tipo', 'Alerta manual'),
      if (details.test) const _DetailRow('Tipo', 'Prueba'),
      if (details.eventId != null && details.eventId!.isNotEmpty)
        _DetailRow('Evento', details.eventId!),
      if (details.sequence != null)
        _DetailRow('Secuencia', details.sequence.toString()),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          details.test
              ? Icons.notifications_active_outlined
              : (state?.triggersAlarm ?? false)
                  ? Icons.warning_amber_rounded
                  : Icons.notifications_outlined,
          color: (state?.triggersAlarm ?? false) ? kRed : kNavy,
          size: 32,
        ),
        title: Text(details.title.isEmpty ? 'Notificación' : details.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (details.body.trim().isNotEmpty)
                Text(
                  details.body,
                  style: const TextStyle(height: 1.35),
                ),
              if (details.body.trim().isNotEmpty && rows.isNotEmpty)
                const SizedBox(height: 14),
              for (final row in rows) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          row.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: kNavy,
                          ),
                        ),
                      ),
                      Expanded(child: Text(row.value)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _runBackupAction(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException catch (error) {
      await _showBackupActionError(
        error.message ?? 'No se pudo abrir la opción solicitada.',
      );
    } on MissingPluginException {
      await _showBackupActionError(
        'La acción de respaldo no está disponible en este dispositivo.',
      );
    }
  }

  Future<void> _showBackupActionError(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('No se pudo abrir'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.setForeground(true);
      widget.controller.refresh();
    } else {
      widget.controller.setForeground(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final showAlarm = controller.alarmActive;
        final alarmState = controller.alarmState;
        return Stack(
          children: [
            Scaffold(
              appBar: AppBar(
                title: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: kNavy,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.verified_user,
                        color: kYellow,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('SismoAlert'),
                        Text(
                          'Monitor sísmico',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                            color: kGrayText.withOpacity(0.9),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Center(
                      child: _ConnectionChip(online: controller.online),
                    ),
                  ),
                ],
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(1),
                  child: Container(height: 1, color: kLine),
                ),
              ),
              body: IndexedStack(
                index: _index,
                children: [
                  StatusView(
                    controller: controller,
                    onOpenBackupPanel: _handleBackupPanelRequest,
                  ),
                  const EvacuationView(),
                  NotificationsView(controller: controller),
                  InfoView(
                      controller: controller,
                      accessibility: widget.accessibility),
                ],
              ),
              bottomNavigationBar: showAlarm
                  ? null
                  : Container(
                      decoration: const BoxDecoration(
                        color: kSurface,
                        border: Border(top: BorderSide(color: kLine)),
                      ),
                      child: SafeArea(
                        top: false,
                        child: NavigationBar(
                          selectedIndex: _index,
                          onDestinationSelected: (value) =>
                              setState(() => _index = value),
                          destinations: const [
                            NavigationDestination(
                              icon: Icon(Icons.shield_outlined),
                              selectedIcon: Icon(Icons.shield),
                              label: 'Estado',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.map_outlined),
                              selectedIcon: Icon(Icons.map),
                              label: 'Evacuar',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.notifications_outlined),
                              selectedIcon: Icon(Icons.notifications),
                              label: 'Notificaciones',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.info_outline),
                              selectedIcon: Icon(Icons.info),
                              label: 'Info',
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            if (showAlarm && alarmState != null)
              Positioned.fill(
                child: AlarmOverlay(
                  state: alarmState,
                  lastUpdate: controller.lastUpdate,
                  online: controller.online,
                  freshnessLabel: controller.statusFreshnessLabel,
                  onEvacuate: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const EvacuationScreen()),
                    );
                  },
                  onSilence: controller.silenceAlarm,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DetailRow {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: kSurfaceMuted,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: kLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: online ? kGreen : kRed,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            online ? 'En línea' : 'Sin conexión',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kNavy,
            ),
          ),
        ],
      ),
    );
  }
}
