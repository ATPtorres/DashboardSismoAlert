import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../controller/status_controller.dart';
import '../services/accessibility_settings.dart';
import '../services/backup_access.dart';
import '../theme.dart';
import 'alarm_overlay.dart';
import 'evacuation_view.dart';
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
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _maybeShowOfflineDialog());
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
      showDialog<void>(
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
                onPressed: () =>
                    _runBackupAction(_backupAccess.openWifiSettings),
                icon: const Icon(Icons.settings, size: 18),
                label: const Text('Abrir Wi-Fi'),
              ),
              FilledButton.icon(
                onPressed: () => _runBackupAction(_backupAccess.openPanel),
                icon: const Icon(Icons.open_in_browser, size: 18),
                label: const Text('Abrir panel'),
              ),
            ],
          );
        },
      ).whenComplete(() {
        _offlineDialogContext = null;
      });
    });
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
                  StatusView(controller: controller),
                  const EvacuationView(),
                  NotificationsView(controller: controller),
                  InfoView(controller: controller, accessibility: widget.accessibility),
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
