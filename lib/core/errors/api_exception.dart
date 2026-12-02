import 'dart:convert';

enum ApiErrorKind {
  validation,
  authentication,
  authorization,
  notFound,
  conflict,
  server,
  http,
  connection,
  timeout,
  invalidResponse,
}

class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.code,
    this.details,
  });

  final ApiErrorKind kind;
  final int? statusCode;
  final String? code;
  final String message;
  final Object? details;

  factory ApiException.fromResponse({
    required int statusCode,
    required String body,
  }) {
    String? code;
    String? message;
    Object? details;

    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          final rawCode = error['code'];
          final rawMessage = error['message'];
          code = rawCode is String ? rawCode : null;
          message = rawMessage is String ? rawMessage : null;
          details = error['details'];
        }
      }
    } on FormatException {
      // O status HTTP ainda classifica a falha quando o corpo é inválido.
    }

    return ApiException(
      kind: _kindForStatus(statusCode),
      statusCode: statusCode,
      code: code,
      message: message ?? _fallbackMessage(statusCode),
      details: details,
    );
  }

  @override
  String toString() {
    final status = statusCode == null ? '' : ', statusCode: $statusCode';
    final errorCode = code == null ? '' : ', code: $code';
    return 'ApiException(${kind.name}$status$errorCode)';
  }
}

ApiErrorKind _kindForStatus(int statusCode) {
  return switch (statusCode) {
    400 => ApiErrorKind.validation,
    401 => ApiErrorKind.authentication,
    403 => ApiErrorKind.authorization,
    404 => ApiErrorKind.notFound,
    409 => ApiErrorKind.conflict,
    >= 500 => ApiErrorKind.server,
    _ => ApiErrorKind.http,
  };
}

String _fallbackMessage(int statusCode) {
  return switch (_kindForStatus(statusCode)) {
    ApiErrorKind.validation => 'A requisição não foi aceita.',
    ApiErrorKind.authentication => 'A autenticação não foi aceita.',
    ApiErrorKind.authorization => 'A operação não está autorizada.',
    ApiErrorKind.notFound => 'O recurso solicitado não foi encontrado.',
    ApiErrorKind.conflict => 'A operação conflita com o estado atual.',
    ApiErrorKind.server => 'O servidor não conseguiu concluir a requisição.',
    _ => 'A API retornou um erro HTTP.',
  };
}
