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
      widget.controller.refresh();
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
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.verified_user, color: kGreen),
                    SizedBox(width: 8),
                    Text('SismoAlert'),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: controller.online ? kGreen : kRed,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ],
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
                  : NavigationBar(
                      selectedIndex: _index,
                      onDestinationSelected: (value) => setState(() => _index = value),
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.verified_user),
                          selectedIcon: Icon(Icons.verified_user),
                          label: 'Estado',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.map),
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
