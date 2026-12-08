import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../config.dart';
import '../models/status_snapshot.dart';
import '../models/system_state.dart';

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Cliente de la API pública del Dashboard.
///
/// Consume `GET /api/public/status` y los endpoints anónimos de registro de
/// token FCM; nunca se conecta al ESP32.
class ApiClient {
  ApiClient({String? defaultBaseUrl})
      : _defaultBaseUrl = defaultBaseUrl ?? AppConfig.defaultBaseUrl {
    _client = _createClient();
  }

  final String _defaultBaseUrl;
  late final http.Client _client;
  String _baseUrl = '';

  String get defaultBaseUrl => _defaultBaseUrl;
  String get baseUrl => _baseUrl;

  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return '';
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  void configureBaseUrl(String input) {
    _baseUrl = normalizeBaseUrl(input);
  }

  Future<SystemState> fetchStatus() async {
    return (await fetchStatusSnapshot()).state;
  }

  Future<StatusSnapshot> fetchStatusSnapshot() async {
    if (_baseUrl.isEmpty) {
      throw ApiException('Sin dirección de servidor configurada.');
    }
    final uri = Uri.parse('$_baseUrl/api/public/status');
    final response = await _client.get(
      uri,
      headers: const {
        'Accept': 'application/json',
        // Evita la página de advertencia del navegador en túneles ngrok
        // gratuitos; los servidores que no son ngrok la ignoran.
        'ngrok-skip-browser-warning': 'true',
      },
    ).timeout(AppConfig.requestTimeout);
    if (response.statusCode != 200) {
      throw ApiException('El servidor respondió HTTP ${response.statusCode}.');
    }
    final dynamic decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is Map && decoded['estado'] is String) {
      return StatusSnapshot.fromJson(decoded);
    }
    throw ApiException('Respuesta inesperada del servidor.');
  }

  /// Registro anónimo del token FCM. El token nunca se guarda en preferencias
  /// locales; solo se envía por HTTPS al backend.
  Future<void> registerPushToken({
    required String installationId,
    required String token,
    String platform = 'android',
    String appVersion = '',
  }) {
    return _postJson('/api/public/push/token', {
      'installationId': installationId,
      'token': token,
      'platform': platform,
      'appVersion': appVersion,
    });
  }

  Future<void> revokePushToken({
    required String installationId,
    required String token,
  }) {
    return _postJson('/api/public/push/token/revoke', {
      'installationId': installationId,
      'token': token,
    });
  }

  Future<String> requestPushTest({required String installationId}) async {
    if (_baseUrl.isEmpty) {
      throw ApiException('Sin dirección de servidor configurada.');
    }
    final origin = Uri.tryParse(_baseUrl)?.origin ?? '';
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/public/push/test'),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': origin,
            'ngrok-skip-browser-warning': 'true',
          },
          body: json.encode({'installationId': installationId}),
        )
        .timeout(AppConfig.requestTimeout);
    if (response.statusCode != 202) {
      throw ApiException('El servidor respondió HTTP ${response.statusCode}.');
    }
    final dynamic decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is Map && decoded['testId'] is String) {
      return decoded['testId'] as String;
    }
    throw ApiException('Respuesta inesperada al solicitar la prueba push.');
  }

  Future<void> _postJson(String path, Map<String, dynamic> body) async {
    if (_baseUrl.isEmpty) {
      throw ApiException('Sin dirección de servidor configurada.');
    }
    final origin = Uri.tryParse(_baseUrl)?.origin ?? '';
    final response = await _client
        .post(
          Uri.parse('$_baseUrl$path'),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': origin,
            'ngrok-skip-browser-warning': 'true',
          },
          body: json.encode(body),
        )
        .timeout(AppConfig.requestTimeout);
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw ApiException('El servidor respondió HTTP ${response.statusCode}.');
    }
  }

  /// URL del WebSocket de primer plano. Se puede fijar con WS_URL; si no, se
  /// deduce del host de la API y WS_PORT. No se usa en segundo plano.
  Uri? liveStatusUri() {
    if (!AppConfig.wsEnabled || _baseUrl.isEmpty) return null;
    if (AppConfig.wsUrl.trim().isNotEmpty) {
      return Uri.tryParse(AppConfig.wsUrl.trim());
    }
    final base = Uri.tryParse(_baseUrl);
    if (base == null || base.host.isEmpty) return null;
    // En ngrok solo se publica la API HTTP. El WebSocket interno (8444) no
    // está expuesto en el túnel de XAMPP; el sondeo sigue siendo el respaldo.
    if (_isNgrokHost(base.host)) return null;
    return Uri(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      host: base.host,
      port: AppConfig.wsPort,
      path: AppConfig.wsPath,
    );
  }

  static bool _isNgrokHost(String host) {
    final value = host.toLowerCase();
    return const <String>[
      '.ngrok-free.dev',
      '.ngrok-free.app',
      '.ngrok-free.host',
      '.ngrok.app',
      '.ngrok.io',
    ].any(value.endsWith);
  }

  http.Client _createClient() {
    const allowBadCerts =
        bool.fromEnvironment('ALLOW_BAD_CERTS', defaultValue: false);
    if (allowBadCerts && kDebugMode) {
      final httpClient = HttpClient()
        ..badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
      return IOClient(httpClient);
    }
    return http.Client();
  }

  void dispose() {
    _client.close();
  }
}
