import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sismoalert_mobile/models/emergency_plan.dart';
import 'package:sismoalert_mobile/services/accessibility_settings.dart';
import 'package:sismoalert_mobile/services/local_store.dart';
import 'package:sismoalert_mobile/ui/evacuation_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('emergency details and accessibility preference persist locally', () async {
    final store = LocalStore();
    const plan = EmergencyPlan(
      emergencyNumber: '+591 12345678',
      contactName: 'Contacto',
      contactPhone: '+591 76543210',
      locationDescription: 'Edificio, piso 2',
      meetingPoint: 'Plaza principal',
    );
    await store.saveEmergencyPlan(plan);
    final saved = await store.loadEmergencyPlan();
    expect(saved.emergencyNumber, plan.emergencyNumber);
    expect(saved.contactName, plan.contactName);
    expect(saved.contactPhone, plan.contactPhone);
    expect(saved.locationDescription, plan.locationDescription);
    expect(saved.meetingPoint, plan.meetingPoint);

    final accessibility = AccessibilitySettings(store);
    await accessibility.setLargeText(true);
    final restored = AccessibilitySettings(store);
    await restored.load();
    expect(restored.largeText, isTrue);
    accessibility.dispose();
    restored.dispose();
  });

  testWidgets('the drill is clearly marked and advances without issuing alerts',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DrillScreen()),
    );
    expect(find.text('SIMULACRO · NO ES UNA ALERTA'), findsOneWidget);
    expect(find.textContaining('no activa sonido, vibración, push ni llamadas'), findsOneWidget);

    await tester.tap(find.text('Siguiente paso'));
    await tester.pumpAndSettle();
    expect(find.text('Espera a que termine'), findsOneWidget);

    await tester.tap(find.text('Siguiente paso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Siguiente paso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    expect(find.text('Práctica completada'), findsOneWidget);
  });
}
