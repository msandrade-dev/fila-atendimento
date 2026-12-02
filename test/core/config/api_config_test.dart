import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiConfig', () {
    test('uses the compile-time API_BASE_URL by default', () {
      const configuredUrl = String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://localhost:3000',
      );

      expect(ApiConfig().baseUrl, configuredUrl);
    });

    test('accepts a test URL and normalizes trailing slashes', () {
      final config = ApiConfig(baseUrl: ' https://api.example.test/v1/// ');

      expect(config.baseUrl, 'https://api.example.test/v1');
      expect(
        config.buildUri('/queues').toString(),
        'https://api.example.test/v1/queues',
      );
    });

    test('builds a URI with query parameters', () {
      final config = ApiConfig(baseUrl: 'http://localhost:3000');

      expect(
        config.buildUri('queues', queryParameters: {'status': 'ACTIVE'}).query,
        'status=ACTIVE',
      );
    });

    test('rejects invalid URLs, non-HTTP schemes, credentials and query data',
        () {
      for (final url in [
        '',
        'localhost:3000',
        'ftp://api.example.test',
        'http:///missing-host',
        'https://user:password@api.example.test',
        'https://api.example.test?token=secret',
        'https://api.example.test#fragment',
      ]) {
        expect(
          () => ApiConfig(baseUrl: url),
          throwsFormatException,
          reason: 'URL inválida: $url',
        );
      }
    });
  });
}
