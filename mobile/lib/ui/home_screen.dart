import 'package:flutter/material.dart';

import '../controller/status_controller.dart';
import '../theme.dart';
import 'alarm_overlay.dart';
import 'evacuation_view.dart';
import 'info_view.dart';
import 'status_view.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final StatusController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
                  InfoView(controller: controller),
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
                  onEvacuate: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const EvacuationScreen()),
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
