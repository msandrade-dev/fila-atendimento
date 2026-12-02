import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/models/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _attendantToken = 'token-atendente-falso';
const _clientToken = 'token-cliente-falso';
const _password = '  senha sem alterações  ';

Map<String, dynamic> _attendantJson({String role = 'ADMIN'}) {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'name': 'Atendente Exemplo',
    'email': 'atendente@example.com',
    'role': role,
    'isActive': true,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:30:00.000Z',
  };
}

Map<String, dynamic> _authSessionJson({String role = 'ADMIN'}) {
  return {
    'token': _attendantToken,
    'expiresAt': '2026-12-01T20:00:00.000Z',
    'attendant': _attendantJson(role: role),
  };
}

AuthRepository _repository(
  http.Client client, {
  Duration timeout = const Duration(seconds: 15),
}) {
  return AuthRepository(
    ApiClient(
      config: ApiConfig(baseUrl: 'http://localhost:3000'),
      client: client,
      timeout: timeout,
    ),
  );
}

typedef _Operation = Future<Object?> Function(AuthRepository repository);

final _authenticatedOperations = <String, _Operation>{
  'login': (repository) => repository.login(
        email: 'atendente@example.com',
        password: _password,
      ),
  'findMe': (repository) => repository.findMe(_attendantToken),
  'logout': (repository) async {
    await repository.logout(_attendantToken);
    return null;
  },
};

void main() {
  group('AuthRepository.login', () {
    test('envia POST com e-mail aparado e senha intacta', () async {
      late http.Request request;
      final client = MockClient((capturedRequest) async {
        request = capturedRequest;
        return http.Response(jsonEncode(_authSessionJson()), 200);
      });
      final repository = _repository(client);

      final session = await repository.login(
        email: '  atendente@example.com \n',
        password: _password,
      );

      expect(request.method, 'POST');
      expect(request.url.path, '/auth/login');
      expect(request.headers['content-type'], 'application/json');
      expect(
        jsonDecode(request.body),
        {'email': 'atendente@example.com', 'password': _password},
      );
      expect(request.headers['authorization'], isNull);
      expect(request.body, isNot(contains(_clientToken)));
      expect(session, isA<AuthSession>());
      expect(session.token, _attendantToken);
      expect(session.attendant.role, AttendantRole.admin);
      client.close();
    });

    test('interpreta os papéis ADMIN e ATTENDANT da resposta', () async {
      for (final entry in {
        'ADMIN': AttendantRole.admin,
        'ATTENDANT': AttendantRole.attendant,
      }.entries) {
        final client = MockClient(
          (_) async => http.Response(
            jsonEncode(_authSessionJson(role: entry.key)),
            200,
          ),
        );
        final repository = _repository(client);

        final session = await repository.login(
          email: 'atendente@example.com',
          password: _password,
        );

        expect(session.attendant.role, entry.value);
        client.close();
      }
    });

    test('propaga HTTP 401 sem substituir a exceção da API', () async {
      final client = MockClient(
        (_) async => http.Response(
          '{"error":{"code":"INVALID_CREDENTIALS","message":"Credenciais inválidas"}}',
          401,
        ),
      );
      final repository = _repository(client);

      await expectLater(
        repository.login(email: 'a@example.com', password: _password),
        throwsA(
          isA<ApiException>()
              .having(
                  (error) => error.kind, 'kind', ApiErrorKind.authentication)
              .having((error) => error.statusCode, 'statusCode', 401)
              .having((error) => error.code, 'code', 'INVALID_CREDENTIALS'),
        ),
      );
      client.close();
    });

    test('rejeita JSON inválido e resposta incompatível com AuthSession',
        () async {
      for (final responseBody in ['<html>inválido</html>', '{"token":"x"}']) {
        final client = MockClient(
          (_) async => http.Response(responseBody, 200),
        );
        final repository = _repository(client);

        await expectLater(
          repository.login(email: 'a@example.com', password: _password),
          throwsA(anyOf(isA<ApiException>(), isA<FormatException>())),
        );
        client.close();
      }
    });
  });

  group('AuthRepository.findMe', () {
    test('consulta /auth/me com o Bearer e interpreta o atendente direto',
        () async {
      late http.Request request;
      final client = MockClient((capturedRequest) async {
        request = capturedRequest;
        return http.Response(
            jsonEncode(_attendantJson(role: 'ATTENDANT')), 200);
      });
      final repository = _repository(client);

      final attendant = await repository.findMe(_attendantToken);

      expect(request.method, 'GET');
      expect(request.url.path, '/auth/me');
      expect(request.headers['authorization'], 'Bearer $_attendantToken');
      expect(request.body, isEmpty);
      expect(attendant, isA<AttendantModel>());
      expect(attendant.role, AttendantRole.attendant);
      expect(attendant.email, 'atendente@example.com');
      expect(request.headers.values.join(' '), isNot(contains(_clientToken)));
      client.close();
    });

    test('propaga HTTP 401 sem substituir a exceção da API', () async {
      final client = MockClient(
        (_) async => http.Response(
          '{"error":{"code":"AUTHENTICATION_REQUIRED","message":"Não autenticado"}}',
          401,
        ),
      );
      final repository = _repository(client);

      await expectLater(
        repository.findMe(_attendantToken),
        throwsA(
          isA<ApiException>()
              .having(
                  (error) => error.kind, 'kind', ApiErrorKind.authentication)
              .having((error) => error.statusCode, 'statusCode', 401),
        ),
      );
      client.close();
    });

    test('rejeita resposta incompatível com AttendantModel', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'attendant': _attendantJson()}),
          200,
        ),
      );
      final repository = _repository(client);

      await expectLater(
        repository.findMe(_attendantToken),
        throwsFormatException,
      );
      client.close();
    });
  });

  group('AuthRepository.logout', () {
    test('envia POST autenticado sem body e aceita HTTP 204', () async {
      late http.Request request;
      final client = MockClient((capturedRequest) async {
        request = capturedRequest;
        return http.Response('', 204);
      });
      final repository = _repository(client);

      await expectLater(repository.logout(_attendantToken), completes);

      expect(request.method, 'POST');
      expect(request.url.path, '/auth/logout');
      expect(request.headers['authorization'], 'Bearer $_attendantToken');
      expect(request.body, isEmpty);
      expect(request.headers['content-type'], isNull);
      client.close();
    });

    test('rejeita uma resposta diferente de HTTP 204', () async {
      final client = MockClient(
        (_) async => http.Response('{"ok":true}', 200),
      );
      final repository = _repository(client);

      await expectLater(
        repository.logout(_attendantToken),
        throwsFormatException,
      );
      client.close();
    });

    test('propaga HTTP 401 sem substituir a exceção da API', () async {
      final client = MockClient(
        (_) async => http.Response(
          '{"error":{"code":"AUTHENTICATION_REQUIRED","message":"Não autenticado"}}',
          401,
        ),
      );
      final repository = _repository(client);

      await expectLater(
        repository.logout(_attendantToken),
        throwsA(
          isA<ApiException>()
              .having(
                  (error) => error.kind, 'kind', ApiErrorKind.authentication)
              .having((error) => error.statusCode, 'statusCode', 401),
        ),
      );
      client.close();
    });
  });

  group('AuthRepository erros de transporte', () {
    test('propaga falhas de conexão nos três métodos', () async {
      for (final operation in _authenticatedOperations.entries) {
        final client = MockClient(
          (_) async => throw http.ClientException('detalhe interno'),
        );
        final repository = _repository(client);

        await expectLater(
          operation.value(repository),
          throwsA(
            isA<ApiException>().having(
              (error) => error.kind,
              'kind',
              ApiErrorKind.connection,
            ),
          ),
          reason: operation.key,
        );
        client.close();
      }
    });

    test('propaga timeouts nos três métodos', () async {
      for (final operation in _authenticatedOperations.entries) {
        final pendingResponse = Completer<http.Response>();
        final client = MockClient((_) => pendingResponse.future);
        final repository = _repository(
          client,
          timeout: const Duration(milliseconds: 10),
        );

        await expectLater(
          operation.value(repository),
          throwsA(
            isA<ApiException>().having(
              (error) => error.kind,
              'kind',
              ApiErrorKind.timeout,
            ),
          ),
          reason: operation.key,
        );
        client.close();
      }
    });
  });

  test('o token autenticado não vaza para requisições posteriores', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/auth/me') {
        return http.Response(jsonEncode(_attendantJson()), 200);
      }
      return http.Response(jsonEncode(_authSessionJson()), 200);
    });
    final repository = _repository(client);

    await repository.findMe(_attendantToken);
    await repository.login(
      email: 'atendente@example.com',
      password: _password,
    );

    expect(requests, hasLength(2));
    expect(
      requests[0].headers['authorization'],
      'Bearer $_attendantToken',
    );
    expect(requests[1].headers['authorization'], isNull);
    expect(requests[1].body, isNot(contains(_attendantToken)));
    expect(requests[1].body, isNot(contains(_clientToken)));
    client.close();
  });

  test('rejeita token vazio sem incluí-lo em mensagens de erro', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode(_attendantJson()), 200),
    );
    final repository = _repository(client);
    const blankToken = '   ';

    await expectLater(
      repository.findMe(blankToken),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.toString(),
          'mensagem',
          isNot(contains(blankToken)),
        ),
      ),
    );
    client.close();
  });
}
