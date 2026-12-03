import 'package:flutter/material.dart';

import '../theme.dart';

/// Contenido reutilizable del plano de evacuación.
class EvacuationView extends StatelessWidget {
  const EvacuationView({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        const Text(
          'Cómo evacuar',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Sigue la ruta verde hasta la salida más cercana.',
          style: TextStyle(fontSize: 15, color: kGray),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 1,
            child: InteractiveViewer(
              maxScale: 6,
              minScale: 1,
              child: Image.asset(
                'assets/images/evacuation_map.png',
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No se encontró la imagen del plano.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kGray),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Plano de referencia. Puede reemplazarse por el plano real del edificio.',
          style: TextStyle(fontSize: 12, color: kGray),
        ),
        const SizedBox(height: 20),
        const _Instruction(
          icon: Icons.spa,
          text: 'Mantén la calma y escucha las indicaciones.',
        ),
        const _Instruction(
          icon: Icons.block,
          text: 'No uses elevadores. Usa escaleras.',
        ),
        const _Instruction(
          icon: Icons.directions_walk,
          text: 'Dirígete a la ruta verde y síguela hasta la salida.',
        ),
        const _Instruction(
          icon: Icons.group,
          text: 'No corras ni empujes. Ayuda a quien lo necesite.',
        ),
        const _Instruction(
          icon: Icons.undo,
          text: 'No regreses hasta que la autoridad lo indique.',
        ),
      ],
    );
  }
}

class _Instruction extends StatelessWidget {
  const _Instruction({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: kGreen.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: kGreen, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                text,
                style: const TextStyle(fontSize: 16, height: 1.35),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pantalla independiente (se abre durante una alarma sobre la pantalla roja).
class EvacuationScreen extends StatelessWidget {
  const EvacuationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ruta de evacuación')),
      body: const SafeArea(child: EvacuationView()),
    );
  }
}
