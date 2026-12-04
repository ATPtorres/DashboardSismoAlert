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
          'EVACUACIÓN',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.3,
            color: kGrayText,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Cómo evacuar',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
            color: kNavy,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Sigue la ruta señalada hasta la salida más cercana.',
          style: TextStyle(fontSize: 14, height: 1.35, color: kGrayText),
        ),
        const SizedBox(height: 18),
        Container(
          decoration: BoxDecoration(
            color: kSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: kLine),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: kSurfaceMuted,
                  border: Border(bottom: BorderSide(color: kLine)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: kYellow,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(Icons.map, color: kNavy, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Plano de evacuación',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kNavy,
                      ),
                    ),
                  ],
                ),
              ),
              AspectRatio(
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
                          style: TextStyle(color: kGrayText),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Plano de referencia. Puede reemplazarse por el plano real del edificio.',
          style: TextStyle(fontSize: 12, height: 1.35, color: kGrayText),
        ),
        const SizedBox(height: 22),
        const Text(
          'INDICACIONES',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.3,
            color: kGrayText,
          ),
        ),
        const SizedBox(height: 10),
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
          text: 'Dirígete a la ruta señalada y síguela hasta la salida.',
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
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: kNavy,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: kYellow, size: 20),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: kDarkText,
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
