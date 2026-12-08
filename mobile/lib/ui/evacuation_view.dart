import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/emergency_plan.dart';
import '../services/emergency_actions.dart';
import '../services/local_store.dart';
import '../theme.dart';

class EvacuationView extends StatefulWidget {
  const EvacuationView({super.key});

  @override
  State<EvacuationView> createState() => _EvacuationViewState();
}

class _EvacuationViewState extends State<EvacuationView> {
  final LocalStore _store = LocalStore();
  final EmergencyActions _actions = EmergencyActions();
  final TextEditingController _emergencyNumber = TextEditingController();
  final TextEditingController _contactName = TextEditingController();
  final TextEditingController _contactPhone = TextEditingController();
  final TextEditingController _location = TextEditingController();
  final TextEditingController _meetingPoint = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadPlan();
  }

  @override
  void dispose() {
    _emergencyNumber.dispose();
    _contactName.dispose();
    _contactPhone.dispose();
    _location.dispose();
    _meetingPoint.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    try {
      final plan = await _store.loadEmergencyPlan();
      if (!mounted) return;
      _emergencyNumber.text = plan.emergencyNumber;
      _contactName.text = plan.contactName;
      _contactPhone.text = plan.contactPhone;
      _location.text = plan.locationDescription;
      _meetingPoint.text = plan.meetingPoint;
      setState(() {
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'No se pudo leer el plan local: $error';
      });
    }
  }

  Future<void> _savePlan() async {
    final emergency = _emergencyNumber.text.trim();
    final contact = _contactPhone.text.trim();
    if ((emergency.isNotEmpty && !_validPhone(emergency)) ||
        (contact.isNotEmpty && !_validPhone(contact))) {
      _feedback('Revisa los números; puedes usar dígitos, espacios, +, - y paréntesis.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _store.saveEmergencyPlan(EmergencyPlan(
        emergencyNumber: emergency,
        contactName: _contactName.text.trim(),
        contactPhone: contact,
        locationDescription: _location.text.trim(),
        meetingPoint: _meetingPoint.text.trim(),
      ));
      if (mounted) _feedback('Plan guardado en este dispositivo.', success: true);
    } catch (error) {
      if (mounted) _feedback('No se pudo guardar el plan: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _validPhone(String value) =>
      RegExp(r'^[+0-9 ()-]{3,30}$').hasMatch(value);

  Future<void> _dial(String value) async {
    final phone = value.trim();
    if (!_validPhone(phone)) {
      _feedback('Configura primero un número válido.');
      return;
    }
    try {
      await _actions.openDialer(phone);
    } on PlatformException catch (error) {
      if (mounted) _feedback(error.message ?? 'No se pudo abrir el marcador.');
    } on MissingPluginException {
      if (mounted) _feedback('El marcador no está disponible en este dispositivo.');
    }
  }

  Future<void> _prepareHelpMessage() async {
    final phone = _contactPhone.text.trim();
    if (!_validPhone(phone)) {
      _feedback('Configura primero el teléfono del contacto de confianza.');
      return;
    }
    final location = _location.text.trim();
    final meeting = _meetingPoint.text.trim();
    final message = [
      'Necesito ayuda. Mensaje preparado desde SismoAlert.',
      if (location.isNotEmpty) 'Ubicación indicada: $location.',
      if (meeting.isNotEmpty) 'Punto de encuentro: $meeting.',
      'La app no confirma la entrega de este mensaje.',
    ].join('\n');
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revisa antes de compartir'),
        content: SelectableText(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Abrir mensaje'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await _actions.draftMessage(phone: phone, message: message);
    } on PlatformException catch (error) {
      if (mounted) _feedback(error.message ?? 'No se pudo abrir Mensajes.');
    } on MissingPluginException {
      if (mounted) _feedback('La función de mensajes no está disponible.');
    }
  }

  void _feedback(String message, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: success ? kNavy : kRed,
      ),
    );
  }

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
        // 1. Plano de evacuación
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
                aspectRatio: 1152 / 863,
                child: InteractiveViewer(
                  maxScale: 6,
                  minScale: 1,
                  child: Image.asset(
                    'assets/images/plano_evacuacion_ulat.jpg',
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
          'Plano real de la ULAT. Pellizca o desliza para ampliar y recorrerlo.',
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
        const SizedBox(height: 22),
        // 3. Plan personal sin conexión
        _emergencyPlanCard(),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DrillScreen()),
            ),
            icon: const Icon(Icons.school_outlined),
            label: const Text('Practicar un simulacro'),
          ),
        ),
      ],
    );
  }

  Widget _emergencyPlanCard() {
    if (_loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_loadError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_loadError!),
              TextButton.icon(
                onPressed: _loadPlan,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Plan personal sin conexión',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: kNavy,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Se guarda en este dispositivo, no en el servidor. La ubicación es texto escrito por ti (no GPS) y solo se comparte después de revisarla y confirmarla.',
              style: TextStyle(fontSize: 13, height: 1.4, color: kGrayText),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _emergencyNumber,
              keyboardType: TextInputType.phone,
              maxLength: 30,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Número local de emergencias',
                helperText: 'Configúralo según tu localidad; no hay uno predefinido.',
              ),
            ),
            TextField(
              controller: _contactName,
              maxLength: 80,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Contacto de confianza'),
            ),
            TextField(
              controller: _contactPhone,
              keyboardType: TextInputType.phone,
              maxLength: 30,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Teléfono del contacto'),
            ),
            TextField(
              controller: _location,
              maxLength: 160,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Mi ubicación habitual (texto manual)',
                hintText: 'Edificio, piso, departamento o zona',
              ),
            ),
            TextField(
              controller: _meetingPoint,
              maxLength: 160,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Punto de encuentro'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _savePlan,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Guardando…' : 'Guardar plan local'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _emergencyNumber.text.trim().isEmpty
                    ? null
                    : () => _dial(_emergencyNumber.text),
                icon: const Icon(Icons.call),
                label: const Text('Abrir marcador de emergencias'),
              ),
            ),
            if (_contactPhone.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _dial(_contactPhone.text),
                  icon: const Icon(Icons.phone_in_talk_outlined),
                  label: Text('Llamar a ${_contactName.text.trim().isEmpty ? 'mi contacto' : _contactName.text.trim()}'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _prepareHelpMessage,
                  icon: const Icon(Icons.sms_outlined),
                  label: const Text('Preparar mensaje para pedir ayuda'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'Llamar solo abre el marcador. El mensaje queda en borrador y no se envía hasta que tú lo confirmes. La disponibilidad de red/telefonía no está garantizada.',
              style: TextStyle(fontSize: 12, height: 1.4, color: kGrayText),
            ),
          ],
        ),
      ),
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

class DrillScreen extends StatefulWidget {
  const DrillScreen({super.key});

  @override
  State<DrillScreen> createState() => _DrillScreenState();
}

class _DrillScreenState extends State<DrillScreen> {
  static const _steps = <(String, String, IconData)>[
    (
      'Protégete durante el movimiento',
      'Practica agacharte, cubrir cabeza y cuello y sujetarte de una protección resistente. Aléjate de ventanas si puedes hacerlo sin exponerte.',
      Icons.shield_outlined,
    ),
    (
      'Espera a que termine',
      'Mantén la calma, evita correr y sigue las instrucciones de las autoridades o del personal responsable del edificio.',
      Icons.pause_circle_outline,
    ),
    (
      'Evacúa por la ruta verificada',
      'Cuando corresponda evacuar, usa la ruta aprobada del edificio. No uses elevadores y no regreses hasta recibir autorización.',
      Icons.directions_walk,
    ),
    (
      'Reúnete y confirma tu situación',
      'Dirígete al punto de encuentro configurado. Si necesitas ayuda, usa el contacto y el mensaje que preparaste en tu plan local.',
      Icons.groups_outlined,
    ),
  ];

  int _index = 0;
  bool _complete = false;

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    return Scaffold(
      appBar: AppBar(title: const Text('Práctica de simulacro')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kYellowSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kYellowDark),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SIMULACRO · NO ES UNA ALERTA',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: kNavy,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Esta práctica no activa sonido, vibración, push ni llamadas. Sigue siempre el plan validado de tu edificio.',
                    style: TextStyle(height: 1.4, color: kNavy),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Semantics(
              liveRegion: true,
              label: _complete
                  ? 'Simulacro completado.'
                  : 'Paso ${_index + 1} de ${_steps.length}: ${step.$1}. ${step.$2}',
              child: _complete
                  ? const _DrillComplete()
                  : Card(
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PASO ${_index + 1} DE ${_steps.length}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: kGrayText,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Icon(step.$3, size: 46, color: kNavy),
                            const SizedBox(height: 14),
                            Text(
                              step.$1,
                              style: const TextStyle(
                                fontSize: 24,
                                height: 1.2,
                                fontWeight: FontWeight.w900,
                                color: kNavy,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              step.$2,
                              style: const TextStyle(
                                fontSize: 17,
                                height: 1.5,
                                color: kDarkText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _complete
                    ? () => Navigator.of(context).pop()
                    : () => setState(() {
                          if (_index == _steps.length - 1) {
                            _complete = true;
                          } else {
                            _index++;
                          }
                        }),
                icon: Icon(_complete ? Icons.check : Icons.arrow_forward),
                label: Text(_complete
                    ? 'Finalizar simulacro'
                    : _index == _steps.length - 1
                        ? 'Completar'
                        : 'Siguiente paso'),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'La práctica es orientativa; valida el procedimiento con protección civil y con la administración del sitio.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.4, color: kGrayText),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrillComplete extends StatelessWidget {
  const _DrillComplete();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.check_circle_outline, size: 52, color: kGreen),
            SizedBox(height: 12),
            Text(
              'Práctica completada',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: kNavy,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Revisa periódicamente tu ruta, punto de encuentro y contactos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.45, color: kDarkText),
            ),
          ],
        ),
      ),
    );
  }
}
