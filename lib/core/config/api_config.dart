const _defaultApiBaseUrl = 'http://localhost:3000';
const _configuredApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: _defaultApiBaseUrl,
);

class ApiConfig {
  ApiConfig({String? baseUrl})
      : baseUri = _normalizeBaseUri(baseUrl ?? _configuredApiBaseUrl);

  final Uri baseUri;

  String get baseUrl => baseUri.toString().replaceFirst(RegExp(r'/$'), '');

  Uri buildUri(
    String path, {
    Map<String, String>? queryParameters,
  }) {
    final basePath = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
    final endpointPath = path.replaceFirst(RegExp(r'^/+'), '');
    final resolvedPath = '$basePath/$endpointPath';

    return baseUri.replace(
      path: resolvedPath,
      queryParameters: queryParameters,
    );
  }
}

Uri _normalizeBaseUri(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !uri.hasScheme ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException(
      'API_BASE_URL deve ser uma URL HTTP(S) absoluta, sem credenciais, query ou fragmento.',
    );
  }

  final normalizedPath = uri.path.replaceFirst(RegExp(r'/+$'), '');
  return uri.replace(path: normalizedPath);
}
