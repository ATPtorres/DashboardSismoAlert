import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../config.dart';
import '../models/system_state.dart';

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Cliente de la API pública del Dashboard.
///
/// Solo consume `GET /api/public/status`; nunca se conecta al ESP32.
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
    if (_baseUrl.isEmpty) {
      throw ApiException('Sin dirección de servidor configurada.');
    }
    final uri = Uri.parse('$_baseUrl/api/public/status');
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(AppConfig.requestTimeout);
    if (response.statusCode != 200) {
      throw ApiException('El servidor respondió HTTP ${response.statusCode}.');
    }
    final dynamic decoded = json.decode(utf8.decode(response.bodyBytes));
    if (decoded is Map && decoded['estado'] is String) {
      return SystemState.fromRaw(decoded['estado'] as String);
    }
    throw ApiException('Respuesta inesperada del servidor.');
  }

  http.Client _createClient() {
    const allowBadCerts = bool.fromEnvironment('ALLOW_BAD_CERTS', defaultValue: false);
    if (allowBadCerts && kDebugMode) {
      final httpClient = HttpClient()
        ..badCertificateCallback = (X509Certificate cert, String host, int port) => true;
      return IOClient(httpClient);
    }
    return http.Client();
  }

  void dispose() {
    _client.close();
  }
}
