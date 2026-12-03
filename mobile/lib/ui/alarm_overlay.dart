import 'package:flutter/material.dart';

import '../models/system_state.dart';
import 'format.dart';

/// Pantalla completa de alarma: fondo del color del estado (rojo o naranja),
/// texto grande, icono pulsante y accesos a evacuación / silencio.
class AlarmOverlay extends StatefulWidget {
  const AlarmOverlay({
    super.key,
    required this.state,
    required this.lastUpdate,
    required this.onEvacuate,
    required this.onSilence,
  });

  final SystemState state;
  final DateTime? lastUpdate;
  final VoidCallback onEvacuate;
  final VoidCallback onSilence;

  @override
  State<AlarmOverlay> createState() => _AlarmOverlayState();
}

class _AlarmOverlayState extends State<AlarmOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.state.color;
    final pulse = Tween<double>(begin: 0.86, end: 1.12).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );

    return PopScope(
      canPop: false,
      child: Material(
        color: color,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ScaleTransition(
                          scale: pulse,
                          child: Icon(widget.state.icon, size: 120, color: Colors.white),
                        ),
                        const SizedBox(height: 16),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.state.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 64,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: 2,
                              height: 1.0,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          widget.state.message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Última actualización: ${formatTime(widget.lastUpdate)}',
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.white.withOpacity(0.92),
                          ),
                        ),
                        const SizedBox(height: 30),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: color,
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              textStyle: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            onPressed: widget.onEvacuate,
                            icon: const Icon(Icons.directions_run, size: 28),
                            label: const Text('Cómo evacuar'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white, width: 2),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              textStyle: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: widget.onSilence,
                            icon: const Icon(Icons.volume_off),
                            label: const Text('Silenciar en este dispositivo'),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Mantén la calma. No uses elevadores.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.white.withOpacity(0.92),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
