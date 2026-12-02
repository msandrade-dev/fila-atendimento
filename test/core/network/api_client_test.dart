import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiClient', () {
    test('sends GET with the normalized URL and common/custom headers',
        () async {
      late http.Request capturedRequest;
      final transport = MockClient((request) async {
        capturedRequest = request;
        return http.Response('{"status":"ok"}', 200);
      });
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'https://api.example.test/v1/'),
        client: transport,
      );

      final result = await api.get(
        '/queues',
        headers: {'Authorization': 'Bearer test-token'},
        queryParameters: {'status': 'ACTIVE'},
      );

      expect(capturedRequest.method, 'GET');
      expect(
        capturedRequest.url.toString(),
        'https://api.example.test/v1/queues?status=ACTIVE',
      );
      expect(capturedRequest.headers['accept'], 'application/json');
      expect(capturedRequest.headers['authorization'], 'Bearer test-token');
      expect(result, {'status': 'ok'});
      transport.close();
    });

    test('sends JSON in POST and decodes the JSON response', () async {
      late http.Request capturedRequest;
      final transport = MockClient((request) async {
        capturedRequest = request;
        return http.Response('{"id":"ticket-1"}', 201);
      });
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      final result = await api.post(
        'queues/id/tickets',
        body: {'customerName': 'Maria'},
      );

      expect(capturedRequest.method, 'POST');
      expect(capturedRequest.headers['content-type'], 'application/json');
      expect(jsonDecode(capturedRequest.body), {'customerName': 'Maria'});
      expect(result, {'id': 'ticket-1'});
      transport.close();
    });

    test('accepts object and list JSON roots for endpoint-specific parsing',
        () async {
      for (final body in ['{"unexpected":true}', '[{"id":"queue-1"}]']) {
        final transport = MockClient(
          (_) async => http.Response(body, 200),
        );
        final api = ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: transport,
        );

        expect(await api.get('resource'), jsonDecode(body));
        transport.close();
      }
    });

    test('supports PUT, PATCH and DELETE methods', () async {
      final methods = ['PUT', 'PATCH', 'DELETE'];
      final transport = MockClient((request) async {
        expect(request.method, methods.removeAt(0));
        return http.Response('{"ok":true}', 200);
      });
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      await api.put('resource/1', body: {'value': 1});
      await api.patch('resource/1', body: {'value': 2});
      await api.delete('resource/1');

      expect(methods, isEmpty);
      transport.close();
    });

    test('returns null for HTTP 204 without a body', () async {
      final transport = MockClient(
        (_) async => http.Response('', 204),
      );
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      expect(await api.delete('queues/id'), isNull);
      transport.close();
    });

    test('maps backend error payload and classifies HTTP status', () async {
      final transport = MockClient(
        (_) async => http.Response(
          '{"error":{"code":"TICKET_CONFLICT","message":"Estado inválido",'
          '"details":{"status":"CALLED"}}}',
          409,
        ),
      );
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      await expectLater(
        api.get('tickets/me'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.kind, 'kind', ApiErrorKind.conflict)
              .having((error) => error.statusCode, 'statusCode', 409)
              .having((error) => error.code, 'code', 'TICKET_CONFLICT')
              .having((error) => error.message, 'message', 'Estado inválido')
              .having(
                (error) => error.details,
                'details',
                {'status': 'CALLED'},
              ),
        ),
      );
      transport.close();
    });

    test('classifies known and unexpected HTTP errors', () async {
      final expectedKinds = {
        400: ApiErrorKind.validation,
        401: ApiErrorKind.authentication,
        403: ApiErrorKind.authorization,
        404: ApiErrorKind.notFound,
        409: ApiErrorKind.conflict,
        500: ApiErrorKind.server,
        418: ApiErrorKind.http,
      };

      for (final entry in expectedKinds.entries) {
        final transport = MockClient(
          (_) async => http.Response(
            '{"error":{"code":"BACKEND_ERROR","message":"Falha"}}',
            entry.key,
          ),
        );
        final api = ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: transport,
        );

        await expectLater(
          api.get('resource'),
          throwsA(
            isA<ApiException>()
                .having((error) => error.kind, 'kind', entry.value)
                .having((error) => error.statusCode, 'statusCode', entry.key),
          ),
        );
        transport.close();
      }
    });

    test('rejects empty, invalid JSON and incompatible JSON scalar roots',
        () async {
      for (final body in [
        '',
        '<html>invalid</html>',
        'true',
        '42',
        '"text"',
        'null',
      ]) {
        final transport = MockClient(
          (_) async => http.Response(body, 200),
        );
        final api = ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: transport,
        );

        await expectLater(
          api.get('resource'),
          throwsA(
            isA<ApiException>().having(
              (error) => error.kind,
              'kind',
              ApiErrorKind.invalidResponse,
            ),
          ),
        );
        transport.close();
      }
    });

    test('preserves HTTP classification when an error body is invalid JSON',
        () async {
      final transport = MockClient(
        (_) async => http.Response('<html>error</html>', 500),
      );
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      await expectLater(
        api.get('resource'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.kind, 'kind', ApiErrorKind.server)
              .having((error) => error.statusCode, 'statusCode', 500)
              .having((error) => error.code, 'code', isNull),
        ),
      );
      transport.close();
    });

    test('converts an HTTP client failure into a connection error', () async {
      final transport = MockClient(
        (_) async => throw http.ClientException('internal transport detail'),
      );
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
      );

      await expectLater(
        api.get('resource'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.kind, 'kind', ApiErrorKind.connection)
              .having(
                (error) => error.message,
                'message',
                'Não foi possível conectar à API.',
              ),
        ),
      );
      transport.close();
    });

    test('converts a request timeout into a timeout error', () async {
      final pendingResponse = Completer<http.Response>();
      final transport = MockClient((_) => pendingResponse.future);
      final api = ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: transport,
        timeout: const Duration(milliseconds: 10),
      );

      await expectLater(
        api.get('resource'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.kind,
            'kind',
            ApiErrorKind.timeout,
          ),
        ),
      );
      transport.close();
    });

    test('rejects non-positive timeout values', () {
      final transport = MockClient((_) async => http.Response('{}', 200));

      expect(
        () => ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: transport,
          timeout: Duration.zero,
        ),
        throwsArgumentError,
      );
      transport.close();
    });
  });
}
