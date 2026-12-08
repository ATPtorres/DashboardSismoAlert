import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';

import '../models/push_update.dart';
import 'alert_reinforcement.dart';
import 'local_store.dart';
import 'push_gateway.dart';

const String _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const String _appId = String.fromEnvironment('FIREBASE_APP_ID');
const String _messagingSenderId =
    String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
const String _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const String _storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

/// Inicializa Firebase con opciones de compilación (sin google-services.json)
/// o con la configuración por defecto de Android si el archivo existe.
Future<void> initializeFirebaseIfConfigured() async {
  if (Firebase.apps.isNotEmpty) return;
  final hasExplicit = _apiKey.isNotEmpty &&
      _appId.isNotEmpty &&
      _messagingSenderId.isNotEmpty &&
      _projectId.isNotEmpty;
  if (hasExplicit) {
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: _apiKey,
        appId: _appId,
        messagingSenderId: _messagingSenderId,
        projectId: _projectId,
        storageBucket: _storageBucket.isEmpty ? null : _storageBucket,
      ),
    );
  } else {
    // Requiere android/app/google-services.json (no se versiona).
    await Firebase.initializeApp();
  }
}

/// Debe registrarse antes de runApp. El mensaje en segundo plano ya lo muestra
/// Android con el bloque `notification`; aquí se guarda una pista para la
/// reconciliación al abrir la app y se programa el refuerzo crítico.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initializeFirebaseIfConfigured();
  } catch (_) {
    // Sin configuración Firebase la app sigue usando sondeo/WebSocket.
  }
  try {
    await LocalStore().saveBackgroundPush(message.data);
  } catch (_) {}
  final update = PushUpdate.fromData(
    message.data,
    title: message.notification?.title,
    body: message.notification?.body,
  );
  if (update == null || update.testId != null) return;
  try {
    final reinforcement = AlertReinforcement();
    if (update.isAlert) {
      await reinforcement.schedule(eventId: update.eventId);
    } else {
      // El estado volvió a NORMAL (o dejó de ser alerta) antes del refuerzo.
      await reinforcement.cancel();
    }
  } catch (_) {
    // Un fallo al programar el refuerzo no debe impedir la notificación
    // inicial que Android ya mostró ni la reconciliación al abrir.
  }
}

void configureFirebaseBackgroundHandler() {
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
}

class FirebasePushGateway implements PushGateway {
  FirebaseMessaging? _messaging;

  FirebaseMessaging get _m {
    final messaging = _messaging;
    if (messaging == null) throw StateError('Firebase no inicializado.');
    return messaging;
  }

  @override
  Future<void> initialize() async {
    await initializeFirebaseIfConfigured();
    _messaging = FirebaseMessaging.instance;
  }

  @override
  Future<PushPermission> requestPermission() async {
    final settings =
        await _m.requestPermission(alert: true, badge: true, sound: true);
    return switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized => PushPermission.authorized,
      AuthorizationStatus.provisional => PushPermission.authorized,
      AuthorizationStatus.denied => PushPermission.denied,
      AuthorizationStatus.notDetermined => PushPermission.unknown,
    };
  }

  @override
  Future<String?> getToken() => _m.getToken();

  @override
  Stream<String> get onTokenRefresh => _m.onTokenRefresh;

  @override
  Stream<PushMessage> get onForeground =>
      FirebaseMessaging.onMessage.map(_toMessage);

  @override
  Stream<PushMessage> get onOpened =>
      FirebaseMessaging.onMessageOpenedApp.map(_toMessage);

  @override
  Future<PushMessage?> getInitialMessage() async {
    final message = await _m.getInitialMessage();
    return message == null ? null : _toMessage(message);
  }

  @override
  Future<void> deleteToken() => _m.deleteToken();

  PushMessage _toMessage(RemoteMessage message) {
    return PushMessage(
      data: Map<String, dynamic>.from(message.data),
      title: message.notification?.title,
      body: message.notification?.body,
    );
  }
}
