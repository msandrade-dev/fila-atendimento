import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:http/http.dart' as http;

class ApiClient {
  ApiClient({
    required this.config,
    http.Client? client,
    Duration timeout = const Duration(seconds: 15),
  })  : _client = _validatedClient(timeout, client),
        _ownsClient = client == null,
        _timeout = timeout;

  final ApiConfig config;
  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  Future<Object?> get(
    String path, {
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) {
    return request(
      method: 'GET',
      path: path,
      headers: headers,
      queryParameters: queryParameters,
    );
  }

  Future<Object?> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) {
    return request(
      method: 'POST',
      path: path,
      body: body,
      headers: headers,
      queryParameters: queryParameters,
    );
  }

  Future<Object?> put(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) {
    return request(
      method: 'PUT',
      path: path,
      body: body,
      headers: headers,
      queryParameters: queryParameters,
    );
  }

  Future<Object?> patch(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) {
    return request(
      method: 'PATCH',
      path: path,
      body: body,
      headers: headers,
      queryParameters: queryParameters,
    );
  }

  Future<Object?> delete(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) {
    return request(
      method: 'DELETE',
      path: path,
      body: body,
      headers: headers,
      queryParameters: queryParameters,
    );
  }

  Future<Object?> request({
    required String method,
    required String path,
    Object? body,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
  }) async {
    final uri = config.buildUri(path, queryParameters: queryParameters);
    final request = http.Request(method, uri);
    _setHeader(request.headers, 'Accept', 'application/json');

    if (body != null) {
      _setHeader(request.headers, 'Content-Type', 'application/json');
      request.body = jsonEncode(body);
    }
    for (final entry in (headers ?? const <String, String>{}).entries) {
      _setHeader(request.headers, entry.key, entry.value);
    }

    late final http.Response response;
    try {
      response = await _send(request).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(
        kind: ApiErrorKind.timeout,
        message: 'A conexão com a API excedeu o tempo limite.',
      );
    } on http.ClientException {
      throw const ApiException(
        kind: ApiErrorKind.connection,
        message: 'Não foi possível conectar à API.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException.fromResponse(
        statusCode: response.statusCode,
        body: response.body,
      );
    }

    if (response.statusCode == 204) {
      return null;
    }
    if (response.body.isEmpty) {
      throw ApiException(
        kind: ApiErrorKind.invalidResponse,
        statusCode: response.statusCode,
        message: 'A API retornou uma resposta vazia inesperada.',
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> || decoded is List<dynamic>) {
        return decoded;
      }
    } on FormatException {
      throw ApiException(
        kind: ApiErrorKind.invalidResponse,
        statusCode: response.statusCode,
        message: 'A API retornou uma resposta que não contém JSON válido.',
      );
    }

    throw ApiException(
      kind: ApiErrorKind.invalidResponse,
      statusCode: response.statusCode,
      message: 'A API retornou um tipo de JSON incompatível com o contrato.',
    );
  }

  Future<http.Response> _send(http.Request request) async {
    final streamedResponse = await _client.send(request);
    return http.Response.fromStream(streamedResponse);
  }

  /// Fecha o transporte criado internamente; clientes injetados pertencem ao
  /// chamador.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

void _setHeader(Map<String, String> headers, String name, String value) {
  final normalizedName = name.toLowerCase();
  headers.removeWhere((key, _) => key.toLowerCase() == normalizedName);
  headers[normalizedName] = value;
}

http.Client _validatedClient(Duration timeout, http.Client? client) {
  if (timeout <= Duration.zero) {
    throw ArgumentError.value(timeout, 'timeout', 'Deve ser maior que zero');
  }
  return client ?? http.Client();
}
