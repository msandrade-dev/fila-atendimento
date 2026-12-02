import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _attendantToken = 'token-atendente-falso';
const _newAttendantToken = 'token-atendente-novo-falso';
const _clientToken = 'token-cliente-falso';
const _password = 'senha-falsa-que-nao-deve-vazar';

Map<String, dynamic> _attendantJson({
  String role = 'ADMIN',
  bool isActive = true,
}) {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'name': 'Atendente Exemplo',
    'email': 'atendente@example.com',
    'role': role,
    'isActive': isActive,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:30:00.000Z',
  };
}

Map<String, dynamic> _sessionJson({
  String token = _attendantToken,
  String role = 'ADMIN',
  bool isActive = true,
}) {
  return {
    'token': token,
    'expiresAt': '2026-12-02T10:00:00.000Z',
    'attendant': _attendantJson(role: role, isActive: isActive),
  };
}

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(jsonEncode(body), statusCode);
}

http.Response _apiError(
  int statusCode, {
  String code = 'AUTH_ERROR',
  String message = 'Falha de autenticação.',
}) {
  return http.Response(
    jsonEncode({
      'error': {
        'code': code,
        'message': message,
      },
    }),
    statusCode,
  );
}

AuthController _controller({
  required http.Client client,
  required _MemoryAttendantTokenStorage storage,
  Duration timeout = const Duration(seconds: 15),
}) {
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000'),
    client: client,
    timeout: timeout,
  );
  return AuthController(
    authRepository: AuthRepository(apiClient),
    tokenStorage: storage,
  );
}

typedef _ResponseHandler = Future<http.Response> Function(
  http.Request request,
);

class _AuthenticatedControllerFixture {
  const _AuthenticatedControllerFixture({
    required this.client,
    required this.controller,
    required this.storage,
    required this.requestPaths,
  });

  final MockClient client;
  final AuthController controller;
  final _MemoryAttendantTokenStorage storage;
  final List<String> requestPaths;

  int get logoutRequests =>
      requestPaths.where((path) => path == '/auth/logout').length;
}

_AuthenticatedControllerFixture _authenticatedControllerFixture({
  _MemoryAttendantTokenStorage? storage,
  _ResponseHandler? onLogout,
  _ResponseHandler? onLogin,
}) {
  final tokenStorage = storage ??
      (_MemoryAttendantTokenStorage()..attendantToken = _attendantToken);
  final requestPaths = <String>[];
  final client = MockClient((request) async {
    requestPaths.add(request.url.path);
    if (request.url.path == '/auth/me') {
      return _jsonResponse(_attendantJson());
    }
    if (request.url.path == '/auth/logout') {
      return onLogout?.call(request) ?? http.Response('', 204);
    }
    if (request.url.path == '/auth/login') {
      return onLogin?.call(request) ??
          _jsonResponse(_sessionJson(token: _newAttendantToken));
    }
    return _apiError(404, code: 'NOT_FOUND');
  });

  return _AuthenticatedControllerFixture(
    client: client,
    controller: _controller(client: client, storage: tokenStorage),
    storage: tokenStorage,
    requestPaths: requestPaths,
  );
}

const _unauthorizedException = ApiException(
  kind: ApiErrorKind.authentication,
  message: 'A sessão não foi aceita.',
);

void main() {
  group('AuthController restauração', () {
    test('sem token conclui como não autenticado sem chamar a API', () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return _jsonResponse(_sessionJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.reads, 1);
      expect(requests, 0);
    });

    test('token válido restaura atendente ativo', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/auth/me');
        expect(request.headers['authorization'], 'Bearer $_attendantToken');
        return _jsonResponse(_attendantJson(role: 'ATTENDANT'));
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      final state = controller.state.value;
      expect(state, isA<AuthAuthenticated>());
      expect(
          (state as AuthAuthenticated).attendant.role, AttendantRole.attendant);
      expect(storage.attendantToken, _attendantToken);
      expect(storage.writes, 0);
    });

    test('401 remove credencial inválida sem autenticar', () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        return _apiError(401, code: 'UNAUTHORIZED');
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 1);
      expect(lookups, 1);
    });

    test('atendente inativo nunca é publicado como autenticado', () async {
      final client = MockClient(
        (_) async => _jsonResponse(_attendantJson(isActive: false)),
      );
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 1);
    });

    test('falha de rede, 5xx e resposta inválida preservam o token', () async {
      final failures = <String, http.Client Function()>{
        'rede': () => MockClient(
              (_) async => throw http.ClientException('detalhe privado'),
            ),
        'servidor': () => MockClient(
              (_) async => _apiError(503, message: 'mensagem privada'),
            ),
        'resposta inválida': () => MockClient(
              (_) async => http.Response('[]', 200),
            ),
      };

      for (final entry in failures.entries) {
        final client = entry.value();
        final storage = _MemoryAttendantTokenStorage()
          ..attendantToken = _attendantToken;
        final controller = _controller(client: client, storage: storage);
        addTearDown(client.close);

        await controller.initialize();

        expect(
          controller.state.value,
          isA<AuthRestoreFailed>(),
          reason: entry.key,
        );
        expect(storage.attendantToken, _attendantToken, reason: entry.key);
        expect(storage.deletes, 0, reason: entry.key);
        expect(
          controller.state.value.toString(),
          isNot(contains(_attendantToken)),
          reason: entry.key,
        );
      }
    });

    test('timeout durante restauração preserva token para nova tentativa',
        () async {
      final pendingResponse = Completer<http.Response>();
      var requests = 0;
      final client = MockClient((_) {
        requests++;
        return pendingResponse.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(
        client: client,
        storage: storage,
        timeout: const Duration(milliseconds: 10),
      );

      await controller.initialize();

      expect(controller.state.value, isA<AuthRestoreFailed>());
      expect(storage.attendantToken, _attendantToken);
      expect(storage.deletes, 0);

      pendingResponse.complete(_jsonResponse(_attendantJson()));
      await controller.restoreSession();

      expect(requests, 2);
      expect(controller.state.value, isA<AuthAuthenticated>());
    });

    test('retry de restauração consulta novamente após falha temporária',
        () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        if (requests == 1) {
          throw http.ClientException('detalhe privado');
        }
        return _jsonResponse(_attendantJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();
      expect(controller.state.value, isA<AuthRestoreFailed>());
      await controller.restoreSession();

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(storage.attendantToken, _attendantToken);
      expect(requests, 2);
    });

    test('falha de leitura bloqueia login até a leitura ser resolvida',
        () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return _jsonResponse(_sessionJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()..readFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      expect(controller.state.value, isA<AuthStorageReadFailed>());
      await controller.login(email: 'a@example.com', password: _password);
      expect(requests, 0);

      await controller.restoreSession();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.reads, 2);
    });

    test('retry de limpeza após 401 não repete findMe', () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        return _apiError(401, code: 'UNAUTHORIZED');
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);

      await controller.initialize();

      expect(controller.state.value, isA<AuthCredentialCleanupPending>());
      expect(storage.attendantToken, _attendantToken);
      expect(lookups, 1);

      await controller.retryCredentialCleanup();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 2);
      expect(lookups, 1);
    });
  });

  group('AuthController login', () {
    test('login válido persiste antes de publicar ADMIN e ATTENDANT', () async {
      for (final entry in {
        'ADMIN': AttendantRole.admin,
        'ATTENDANT': AttendantRole.attendant,
      }.entries) {
        late http.Request loginRequest;
        final client = MockClient((request) async {
          loginRequest = request;
          return _jsonResponse(_sessionJson(role: entry.key));
        });
        addTearDown(client.close);
        final storage = _MemoryAttendantTokenStorage();
        final controller = _controller(client: client, storage: storage);
        await controller.initialize();

        await controller.login(
          email: '  atendente@example.com ',
          password: _password,
        );

        expect(loginRequest.method, 'POST');
        expect(loginRequest.url.path, '/auth/login');
        expect(
          jsonDecode(loginRequest.body),
          {'email': 'atendente@example.com', 'password': _password},
        );
        expect(loginRequest.headers['authorization'], isNull);
        expect(storage.attendantToken, _attendantToken);
        expect(storage.writes, 1);
        final state = controller.state.value as AuthAuthenticated;
        expect(state.attendant.role, entry.value);
      }
    });

    test('não autentica antes de a gravação segura terminar', () async {
      var loginRequests = 0;
      final client = MockClient((_) async {
        loginRequests++;
        return _jsonResponse(_sessionJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..saveGate = Completer<void>()
        ..saveStarted = Completer<void>();
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final login = controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      await storage.saveStarted!.future;

      expect(
        controller.state.value,
        isA<AuthCredentialPersistencePending>()
            .having((state) => state.isSaving, 'isSaving', isTrue),
      );
      expect(controller.state.value, isNot(isA<AuthAuthenticated>()));

      final duplicateLogin = controller.login(
        email: 'outro@example.com',
        password: 'outra senha',
      );
      expect(identical(login, duplicateLogin), isTrue);
      expect(loginRequests, 1);
      expect(storage.writes, 1);

      storage.saveGate!.complete();
      await login;

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(storage.attendantToken, _attendantToken);
      expect(loginRequests, 1);
    });

    test('retry de persistência não repete POST e libera login após salvar',
        () async {
      var loginRequests = 0;
      final client = MockClient((_) async {
        loginRequests++;
        return _jsonResponse(_sessionJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()..saveFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(
        controller.state.value,
        isA<AuthCredentialPersistencePending>(),
      );
      expect(storage.attendantToken, isNull);
      expect(loginRequests, 1);

      await controller.login(
        email: 'outra@example.com',
        password: 'outra senha',
      );
      await controller.retryCredentialPersistence();

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(storage.attendantToken, _attendantToken);
      expect(storage.writes, 2);
      expect(loginRequests, 1);
    });

    test('login 401 retorna a não autenticado com mensagem sanitizada',
        () async {
      final client = MockClient(
        (_) async => _apiError(
          401,
          code: 'INVALID_CREDENTIALS',
          message: '$_password $_attendantToken',
        ),
      );
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      final state = controller.state.value as AuthUnauthenticated;
      expect(state.message, 'E-mail ou senha inválidos.');
      expect(state.message, isNot(contains(_password)));
      expect(state.message, isNot(contains(_attendantToken)));
      expect(storage.writes, 0);
    });

    test('rede, 5xx e resposta inválida não persistem token', () async {
      final clients = <http.Client Function()>[
        () => MockClient(
              (_) async => throw http.ClientException('detalhe privado'),
            ),
        () => MockClient(
              (_) async => _apiError(503, message: 'mensagem privada'),
            ),
        () => MockClient(
              (_) async => http.Response('[]', 200),
            ),
      ];

      for (final createClient in clients) {
        final client = createClient();
        addTearDown(client.close);
        final storage = _MemoryAttendantTokenStorage();
        final controller = _controller(client: client, storage: storage);
        await controller.initialize();

        await controller.login(
          email: 'atendente@example.com',
          password: _password,
        );

        expect(controller.state.value, isA<AuthUnauthenticated>());
        expect(storage.attendantToken, isNull);
        expect(storage.writes, 0);
        final stateMessage =
            (controller.state.value as AuthUnauthenticated).message ?? '';
        expect(stateMessage, isNot(contains(_password)));
        expect(stateMessage, isNot(contains(_attendantToken)));
      }
    });

    test('timeout de login retorna a não autenticado e permite retry',
        () async {
      final pendingResponse = Completer<http.Response>();
      var loginRequests = 0;
      final client = MockClient((_) {
        loginRequests++;
        return pendingResponse.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(
        client: client,
        storage: storage,
        timeout: const Duration(milliseconds: 10),
      );
      await controller.initialize();

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.writes, 0);
      pendingResponse.complete(_jsonResponse(_sessionJson()));
      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(loginRequests, 2);
    });

    test('atendente inativo no login não é persistido nem autenticado',
        () async {
      final client = MockClient(
        (_) async => _jsonResponse(_sessionJson(isActive: false)),
      );
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.writes, 0);
      expect(storage.attendantToken, isNull);
    });
  });

  group('AuthController logout', () {
    test('204 seguido de limpeza local conclui o logout', () async {
      var logoutRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        logoutRequests++;
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/logout');
        expect(request.headers['authorization'], 'Bearer $_attendantToken');
        expect(request.body, isEmpty);
        return http.Response('', 204);
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.logout();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 1);
      expect(logoutRequests, 1);
    });

    test('limpeza pendente após 204 é repetida sem novo logout', () async {
      var logoutRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        logoutRequests++;
        return http.Response('', 204);
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.logout();

      expect(
        controller.state.value,
        isA<AuthCredentialCleanupPending>().having(
          (state) => state.reason,
          'reason',
          AuthCleanupReason.completedLogout,
        ),
      );
      expect(storage.attendantToken, _attendantToken);
      expect(logoutRequests, 1);

      await controller.retryCredentialCleanup();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 2);
      expect(logoutRequests, 1);
    });

    test('401 no logout limpa localmente sem retry remoto', () async {
      var logoutRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        logoutRequests++;
        return _apiError(401, code: 'UNAUTHORIZED');
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.logout();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.deletes, 1);
      expect(logoutRequests, 1);
    });

    test('limpeza após 401 pode ser repetida somente localmente', () async {
      var logoutRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        logoutRequests++;
        return _apiError(401, code: 'UNAUTHORIZED');
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.logout();
      expect(controller.state.value, isA<AuthCredentialCleanupPending>());

      await controller.retryCredentialCleanup();

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.deletes, 2);
      expect(logoutRequests, 1);
    });

    test('falha de rede, timeout e 5xx preservam sessão e permitem retry',
        () async {
      for (final failure in ['network', 'timeout', 'server']) {
        var logoutRequests = 0;
        final pendingResponse = Completer<http.Response>();
        final client = MockClient((request) async {
          if (request.url.path == '/auth/me') {
            return _jsonResponse(_attendantJson());
          }
          logoutRequests++;
          if (logoutRequests == 1) {
            if (failure == 'network') {
              throw http.ClientException('detalhe privado');
            }
            if (failure == 'timeout') {
              return pendingResponse.future;
            }
            return _apiError(503, message: 'mensagem privada');
          }
          return http.Response('', 204);
        });
        addTearDown(client.close);
        final storage = _MemoryAttendantTokenStorage()
          ..attendantToken = _attendantToken;
        final controller = _controller(
          client: client,
          storage: storage,
          timeout: failure == 'timeout'
              ? const Duration(milliseconds: 10)
              : const Duration(seconds: 15),
        );
        await controller.initialize();

        await controller.logout();

        final failedState = controller.state.value as AuthAuthenticated;
        expect(failedState.message, isNotNull, reason: failure);
        expect(failedState.message, isNot(contains(_attendantToken)));
        expect(storage.attendantToken, _attendantToken);
        expect(storage.deletes, 0);

        if (failure == 'timeout') {
          pendingResponse.complete(http.Response('', 204));
        }
        await controller.logout();

        expect(controller.state.value, isA<AuthUnauthenticated>());
        expect(storage.attendantToken, isNull);
        expect(logoutRequests, 2);
      }
    });

    test('outros erros HTTP não removem a credencial', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        return _apiError(403, code: 'FORBIDDEN');
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      await controller.logout();

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(storage.attendantToken, _attendantToken);
      expect(storage.deletes, 0);
    });
  });

  group('AuthController concorrência e privacidade', () {
    test('rejeita execução sem sessão sem chamar o callback', () async {
      final client = MockClient((_) async => _jsonResponse(_sessionJson()));
      addTearDown(client.close);
      final controller = _controller(
        client: client,
        storage: _MemoryAttendantTokenStorage(),
      );
      await controller.initialize();

      var callbackCalls = 0;
      await expectLater(
        controller.withAuthenticatedRequest<String>((_) async {
          callbackCalls++;
          return 'resultado';
        }),
        throwsA(isA<AuthSessionUnavailableException>()),
      );

      expect(callbackCalls, 0);
      expect(controller.state.value, isA<AuthUnauthenticated>());
    });

    test('duas respostas 401 simultâneas invalidam e limpam uma vez', () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      final deleteStarted = Completer<void>();
      final deleteGate = Completer<void>();
      fixture.storage
        ..deleteStarted = deleteStarted
        ..deleteGate = deleteGate;
      await fixture.controller.initialize();

      var callbackCalls = 0;
      Future<String> unauthorized(String token) {
        expect(token, _attendantToken);
        callbackCalls++;
        return Future<String>.error(_unauthorizedException);
      }

      final first = fixture.controller.withAuthenticatedRequest(unauthorized);
      final second = fixture.controller.withAuthenticatedRequest(unauthorized);
      final firstExpectation = expectLater(first, throwsA(isA<ApiException>()));
      final secondExpectation =
          expectLater(second, throwsA(isA<ApiException>()));
      await deleteStarted.future;

      expect(callbackCalls, 2);
      expect(fixture.storage.deletes, 1);
      expect(
          fixture.controller.state.value, isA<AuthCredentialCleanupPending>());
      expect(fixture.logoutRequests, 0);

      deleteGate.complete();
      await Future.wait([firstExpectation, secondExpectation]);

      expect(fixture.storage.deletes, 1);
      expect(fixture.storage.attendantToken, isNull);
      expect(fixture.controller.state.value, isA<AuthUnauthenticated>());
    });

    test('401 recebido durante logout não interfere na operação de logout',
        () async {
      final logoutResponse = Completer<http.Response>();
      final logoutStarted = Completer<void>();
      final fixture = _authenticatedControllerFixture(
        onLogout: (_) {
          logoutStarted.complete();
          return logoutResponse.future;
        },
      );
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final operationResponse = Completer<String>();
      final operation = fixture.controller.withAuthenticatedRequest(
        (_) => operationResponse.future,
      );
      final operationExpectation =
          expectLater(operation, throwsA(isA<ApiException>()));

      final logout = fixture.controller.logout();
      await logoutStarted.future;
      expect(fixture.controller.state.value, isA<AuthLoggingOut>());

      operationResponse.completeError(_unauthorizedException);
      await operationExpectation;
      expect(fixture.controller.state.value, isA<AuthLoggingOut>());
      expect(fixture.storage.deletes, 0);

      logoutResponse.complete(http.Response('', 204));
      await logout;
      expect(fixture.controller.state.value, isA<AuthUnauthenticated>());
      expect(fixture.storage.deletes, 1);
      expect(fixture.logoutRequests, 1);
    });

    test('401 tardio da sessão A não invalida a sessão B', () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final operationResponse = Completer<String>();
      final operation = fixture.controller.withAuthenticatedRequest(
        (_) => operationResponse.future,
      );
      final operationExpectation =
          expectLater(operation, throwsA(isA<ApiException>()));

      await fixture.controller.logout();
      await fixture.controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _newAttendantToken);
      final deletesAfterLogin = fixture.storage.deletes;

      operationResponse.completeError(_unauthorizedException);
      await operationExpectation;

      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _newAttendantToken);
      expect(fixture.storage.deletes, deletesAfterLogin);
      expect(fixture.storage.operationLog, [
        'delete:start',
        'delete:complete',
        'save:start',
        'save:complete',
      ]);
      expect(fixture.logoutRequests, 1);
    });

    test('descarta sucesso da requisição após logout', () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final operationResponse = Completer<String>();
      final operation = fixture.controller.withAuthenticatedRequest(
        (_) => operationResponse.future,
      );
      final operationExpectation = expectLater(
        operation,
        throwsA(isA<AuthSessionUnavailableException>()),
      );

      await fixture.controller.logout();
      operationResponse.complete('resultado antigo');
      await operationExpectation;

      expect(fixture.controller.state.value, isA<AuthUnauthenticated>());
      expect(fixture.storage.attendantToken, isNull);
      expect(fixture.storage.deletes, 1);
    });

    test('descarta sucesso antigo sem apagar a credencial da nova sessão',
        () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final operationResponse = Completer<String>();
      final operation = fixture.controller.withAuthenticatedRequest(
        (_) => operationResponse.future,
      );
      final operationExpectation = expectLater(
        operation,
        throwsA(isA<AuthSessionUnavailableException>()),
      );

      await fixture.controller.logout();
      await fixture.controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(fixture.storage.operationLog, [
        'delete:start',
        'delete:complete',
        'save:start',
        'save:complete',
      ]);

      operationResponse.complete('resultado antigo');
      await operationExpectation;

      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _newAttendantToken);
      expect(fixture.storage.deletes, 1);
      expect(fixture.storage.operationLog.last, 'save:complete');
    });

    test('401 com falha de limpeza fica pendente e retry é somente local',
        () async {
      final fixture = _authenticatedControllerFixture(
        storage: _MemoryAttendantTokenStorage()
          ..attendantToken = _attendantToken
          ..deleteFailuresRemaining = 1,
      );
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      var callbackCalls = 0;

      await expectLater(
        fixture.controller.withAuthenticatedRequest<String>((_) {
          callbackCalls++;
          return Future<String>.error(_unauthorizedException);
        }),
        throwsA(isA<ApiException>()),
      );

      expect(
        fixture.controller.state.value,
        isA<AuthCredentialCleanupPending>().having(
          (state) => state.reason,
          'reason',
          AuthCleanupReason.invalidSession,
        ),
      );
      expect(fixture.storage.attendantToken, _attendantToken);
      expect(fixture.storage.deletes, 1);
      expect(fixture.logoutRequests, 0);

      await fixture.controller.retryCredentialCleanup();

      expect(fixture.controller.state.value, isA<AuthUnauthenticated>());
      expect(fixture.storage.attendantToken, isNull);
      expect(fixture.storage.deletes, 2);
      expect(callbackCalls, 1);
      expect(fixture.logoutRequests, 0);
    });

    test('login permanece bloqueado enquanto a limpeza por 401 está pendente',
        () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      final deleteStarted = Completer<void>();
      final deleteGate = Completer<void>();
      fixture.storage
        ..deleteStarted = deleteStarted
        ..deleteGate = deleteGate;
      await fixture.controller.initialize();
      final request = fixture.controller.withAuthenticatedRequest<String>(
        (_) => Future<String>.error(_unauthorizedException),
      );
      final requestExpectation =
          expectLater(request, throwsA(isA<ApiException>()));
      await deleteStarted.future;

      await fixture.controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(fixture.requestPaths, ['/auth/me']);
      expect(
          fixture.controller.state.value, isA<AuthCredentialCleanupPending>());

      deleteGate.complete();
      await requestExpectation;
      await fixture.controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(fixture.requestPaths, ['/auth/me', '/auth/login']);
      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _newAttendantToken);
    });

    test('sucesso operacional concorrente com logout falho não regride sessão',
        () async {
      final logoutResponse = Completer<http.Response>();
      final logoutStarted = Completer<void>();
      final fixture = _authenticatedControllerFixture(
        onLogout: (_) {
          logoutStarted.complete();
          return logoutResponse.future;
        },
      );
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final operationResponse = Completer<String>();
      final operation = fixture.controller.withAuthenticatedRequest(
        (_) => operationResponse.future,
      );
      final operationExpectation = expectLater(
        operation,
        throwsA(isA<AuthSessionUnavailableException>()),
      );

      final logout = fixture.controller.logout();
      await logoutStarted.future;
      operationResponse.complete('sucesso tardio');
      await operationExpectation;
      expect(fixture.storage.deletes, 0);

      logoutResponse.complete(_apiError(503, code: 'SERVER_ERROR'));
      await logout;

      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _attendantToken);
      expect(fixture.storage.deletes, 0);
      expect(fixture.logoutRequests, 1);
    });

    test('operação iniciada durante restauração não executa callback',
        () async {
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..readGate = Completer<String?>();
      final fixture = _authenticatedControllerFixture(storage: storage);
      addTearDown(fixture.client.close);
      final restoration = fixture.controller.initialize();
      var callbackCalls = 0;

      await expectLater(
        fixture.controller.withAuthenticatedRequest<String>((_) async {
          callbackCalls++;
          return 'resultado';
        }),
        throwsA(isA<AuthSessionUnavailableException>()),
      );
      expect(callbackCalls, 0);
      expect(fixture.requestPaths, isEmpty);

      storage.readGate!.complete(_attendantToken);
      await restoration;
      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.requestPaths, ['/auth/me']);
    });

    test('erros diferentes de 401 são propagados sem invalidar a sessão',
        () async {
      final fixture = _authenticatedControllerFixture();
      addTearDown(fixture.client.close);
      await fixture.controller.initialize();
      final errors = [
        const ApiException(
          kind: ApiErrorKind.connection,
          message: 'Falha de conexão.',
        ),
        const ApiException(
          kind: ApiErrorKind.timeout,
          message: 'Tempo limite.',
        ),
        const ApiException(
          kind: ApiErrorKind.notFound,
          message: 'Não encontrado.',
        ),
        const ApiException(
          kind: ApiErrorKind.conflict,
          message: 'Conflito.',
        ),
        const ApiException(
          kind: ApiErrorKind.server,
          message: 'Servidor indisponível.',
        ),
      ];

      for (final error in errors) {
        await expectLater(
          fixture.controller.withAuthenticatedRequest<String>(
            (_) => Future<String>.error(error),
          ),
          throwsA(same(error)),
        );
      }

      expect(fixture.controller.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.attendantToken, _attendantToken);
      expect(fixture.storage.deletes, 0);
    });

    test('login simultâneo compartilha uma única requisição HTTP', () async {
      final response = Completer<http.Response>();
      final loginStarted = Completer<void>();
      var loginRequests = 0;
      final client = MockClient((request) {
        expect(request.url.path, '/auth/login');
        loginRequests++;
        loginStarted.complete();
        return response.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final first = controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      final second = controller.login(
        email: 'outro@example.com',
        password: 'outra senha',
      );
      await loginStarted.future;

      expect(identical(first, second), isTrue);
      expect(loginRequests, 1);

      response.complete(
        _jsonResponse(_sessionJson(token: _newAttendantToken)),
      );
      await first;

      expect(loginRequests, 1);
      expect(storage.writes, 1);
      expect(storage.attendantToken, _newAttendantToken);
      expect(controller.state.value, isA<AuthAuthenticated>());
    });

    test('logout simultâneo compartilha uma única requisição HTTP', () async {
      final response = Completer<http.Response>();
      final logoutStarted = Completer<void>();
      var logoutRequests = 0;
      final client = MockClient((request) {
        if (request.url.path == '/auth/me') {
          return Future.value(_jsonResponse(_attendantJson()));
        }
        expect(request.url.path, '/auth/logout');
        logoutRequests++;
        logoutStarted.complete();
        return response.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final first = controller.logout();
      final second = controller.logout();
      await logoutStarted.future;

      expect(identical(first, second), isTrue);
      expect(logoutRequests, 1);
      expect(storage.deletes, 0);

      response.complete(http.Response('', 204));
      await first;

      expect(logoutRequests, 1);
      expect(storage.deletes, 1);
      expect(storage.attendantToken, isNull);
      expect(controller.state.value, isA<AuthUnauthenticated>());
    });

    test('restoreSession simultâneo compartilha uma única consulta', () async {
      final response = Completer<http.Response>();
      final lookupStarted = Completer<void>();
      var lookups = 0;
      final client = MockClient((request) {
        expect(request.url.path, '/auth/me');
        lookups++;
        lookupStarted.complete();
        return response.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      final first = controller.restoreSession();
      final second = controller.restoreSession();
      await lookupStarted.future;

      expect(identical(first, second), isTrue);
      expect(storage.reads, 1);
      expect(lookups, 1);

      response.complete(_jsonResponse(_attendantJson()));
      await first;

      expect(lookups, 1);
      expect(storage.reads, 1);
      expect(storage.attendantToken, _attendantToken);
      expect(controller.state.value, isA<AuthAuthenticated>());
    });

    test('initialize simultâneo compartilha a restauração em andamento',
        () async {
      final response = Completer<http.Response>();
      final requestStarted = Completer<void>();
      var lookups = 0;
      final client = MockClient((_) {
        lookups++;
        requestStarted.complete();
        return response.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      final first = controller.initialize();
      final second = controller.initialize();
      await requestStarted.future;

      expect(identical(first, second), isTrue);
      expect(lookups, 1);
      expect(controller.state.value, isA<AuthRestoring>());

      response.complete(_jsonResponse(_attendantJson()));
      await first;

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(lookups, 1);
    });

    test('login e logout durante restauração não iniciam requisições',
        () async {
      final response = Completer<http.Response>();
      final requestStarted = Completer<void>();
      final paths = <String>[];
      final client = MockClient((request) {
        paths.add(request.url.path);
        requestStarted.complete();
        return response.future;
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken;
      final controller = _controller(client: client, storage: storage);

      final restore = controller.initialize();
      await requestStarted.future;
      await controller.login(email: 'a@example.com', password: _password);
      await controller.logout();

      expect(paths, ['/auth/me']);
      expect(controller.state.value, isA<AuthRestoring>());

      response.complete(_jsonResponse(_attendantJson()));
      await restore;

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(paths, ['/auth/me']);
    });

    test('logout durante login não inicia operação remota incompatível',
        () async {
      final loginResponse = Completer<http.Response>();
      final loginStarted = Completer<void>();
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/auth/login') {
          loginStarted.complete();
          return await loginResponse.future;
        }
        return _jsonResponse(_attendantJson());
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage();
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final login = controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      await loginStarted.future;
      await controller.logout();

      expect(paths, ['/auth/login']);
      expect(controller.state.value, isA<AuthAuthenticating>());

      loginResponse.complete(_jsonResponse(_sessionJson()));
      await login;

      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(paths, ['/auth/login']);
    });

    test('login durante deleteToken não inicia requisição HTTP', () async {
      final deleteStarted = Completer<void>();
      final deleteGate = Completer<void>();
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        if (request.url.path == '/auth/logout') {
          return _apiError(401, code: 'UNAUTHORIZED');
        }
        return _jsonResponse(_sessionJson(token: _newAttendantToken));
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteStarted = deleteStarted
        ..deleteGate = deleteGate;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final logout = controller.logout();
      await deleteStarted.future;
      expect(storage.attendantToken, _attendantToken);
      expect(storage.deletes, 1);

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(paths, ['/auth/me', '/auth/logout']);
      expect(storage.writes, 0);

      deleteGate.complete();
      await logout;

      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(paths, ['/auth/me', '/auth/logout']);
    });

    test('exclusão antiga termina antes de salvar a nova credencial', () async {
      final deleteStarted = Completer<void>();
      final deleteGate = Completer<void>();
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/auth/me') {
          return _jsonResponse(_attendantJson());
        }
        if (request.url.path == '/auth/logout') {
          return _apiError(401, code: 'UNAUTHORIZED');
        }
        return _jsonResponse(_sessionJson(token: _newAttendantToken));
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteStarted = deleteStarted
        ..deleteGate = deleteGate;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      final logout = controller.logout();
      await deleteStarted.future;
      expect(storage.attendantToken, _attendantToken);
      expect(storage.operationLog, ['delete:start']);

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(paths, ['/auth/me', '/auth/logout']);
      expect(storage.operationLog, ['delete:start']);

      deleteGate.complete();
      await logout;
      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(storage.attendantToken, isNull);
      expect(storage.operationLog, ['delete:start', 'delete:complete']);

      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(paths, ['/auth/me', '/auth/logout', '/auth/login']);
      expect(
        storage.operationLog,
        [
          'delete:start',
          'delete:complete',
          'save:start',
          'save:complete',
        ],
      );
      expect(storage.attendantToken, _newAttendantToken);
      expect(controller.state.value, isA<AuthAuthenticated>());
    });

    test('retry simultâneo de persistência compartilha a gravação', () async {
      final client = MockClient((_) async => _jsonResponse(_sessionJson()));
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()..saveFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();
      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      storage
        ..saveGate = Completer<void>()
        ..saveStarted = Completer<void>();

      final first = controller.retryCredentialPersistence();
      final second = controller.retryCredentialPersistence();
      await storage.saveStarted!.future;

      expect(identical(first, second), isTrue);
      expect(storage.writes, 2);
      expect(storage.operationLog, ['save:start', 'save:failed', 'save:start']);
      storage.saveGate!.complete();
      await first;
      expect(controller.state.value, isA<AuthAuthenticated>());
      expect(
        storage.operationLog,
        [
          'save:start',
          'save:failed',
          'save:start',
          'save:complete',
        ],
      );
    });

    test('retry simultâneo de limpeza compartilha deleteToken', () async {
      final client = MockClient((_) async => _apiError(401));
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();
      storage
        ..deleteGate = Completer<void>()
        ..deleteStarted = Completer<void>();

      final first = controller.retryCredentialCleanup();
      final second = controller.retryCredentialCleanup();
      await storage.deleteStarted!.future;

      expect(identical(first, second), isTrue);
      expect(storage.deletes, 2);
      expect(
        storage.operationLog,
        ['delete:start', 'delete:failed', 'delete:start'],
      );
      storage.deleteGate!.complete();
      await first;
      expect(controller.state.value, isA<AuthUnauthenticated>());
      expect(
        storage.operationLog,
        [
          'delete:start',
          'delete:failed',
          'delete:start',
          'delete:complete',
        ],
      );
    });

    test('limpeza pendente bloqueia novo login até terminar a exclusão',
        () async {
      var loginRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/me') {
          return _apiError(401);
        }
        loginRequests++;
        return _jsonResponse(
          _sessionJson(token: _newAttendantToken),
        );
      });
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..attendantToken = _attendantToken
        ..deleteFailuresRemaining = 1;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();

      expect(controller.state.value, isA<AuthCredentialCleanupPending>());
      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );
      expect(loginRequests, 0);

      await controller.retryCredentialCleanup();
      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      expect(storage.attendantToken, _newAttendantToken);
      expect(storage.deletes, 2);
      expect(storage.writes, 1);
      expect(loginRequests, 1);
    });

    test('estado e mensagens nunca publicam token ou senha', () async {
      final client = MockClient(
        (_) async => _apiError(
          401,
          message: '$_attendantToken $_password',
        ),
      );
      addTearDown(client.close);
      final storage = _MemoryAttendantTokenStorage()
        ..clientToken = _clientToken;
      final controller = _controller(client: client, storage: storage);
      await controller.initialize();
      await controller.login(
        email: 'atendente@example.com',
        password: _password,
      );

      final state = controller.state.value as AuthUnauthenticated;
      expect(state.toString(), isNot(contains(_attendantToken)));
      expect(state.toString(), isNot(contains(_password)));
      expect(state.message, isNot(contains(_attendantToken)));
      expect(state.message, isNot(contains(_password)));
      expect(storage.clientToken, _clientToken);
      expect(storage.attendantToken, isNull);
    });
  });
}

class _MemoryAttendantTokenStorage implements AttendantTokenStorage {
  String? attendantToken;
  String? clientToken;
  int reads = 0;
  int writes = 0;
  int deletes = 0;
  int readFailuresRemaining = 0;
  int saveFailuresRemaining = 0;
  int deleteFailuresRemaining = 0;
  final operationLog = <String>[];
  Completer<String?>? readGate;
  Completer<void>? readStarted;
  Completer<void>? saveGate;
  Completer<void>? saveStarted;
  Completer<void>? deleteGate;
  Completer<void>? deleteStarted;

  @override
  Future<String?> readToken() async {
    reads++;
    if (readStarted != null && !readStarted!.isCompleted) {
      readStarted!.complete();
    }
    final gate = readGate;
    if (gate != null) {
      return gate.future;
    }
    if (readFailuresRemaining > 0) {
      readFailuresRemaining--;
      throw const AttendantTokenStorageException(
        AttendantTokenStorageOperation.read,
      );
    }
    return attendantToken;
  }

  @override
  Future<void> saveToken(String token) async {
    writes++;
    operationLog.add('save:start');
    if (saveStarted != null && !saveStarted!.isCompleted) {
      saveStarted!.complete();
    }
    final gate = saveGate;
    if (gate != null) {
      await gate.future;
    }
    if (saveFailuresRemaining > 0) {
      saveFailuresRemaining--;
      operationLog.add('save:failed');
      throw const AttendantTokenStorageException(
        AttendantTokenStorageOperation.save,
      );
    }
    attendantToken = token;
    operationLog.add('save:complete');
  }

  @override
  Future<void> deleteToken() async {
    deletes++;
    operationLog.add('delete:start');
    if (deleteStarted != null && !deleteStarted!.isCompleted) {
      deleteStarted!.complete();
    }
    final gate = deleteGate;
    if (gate != null) {
      await gate.future;
    }
    if (deleteFailuresRemaining > 0) {
      deleteFailuresRemaining--;
      operationLog.add('delete:failed');
      throw const AttendantTokenStorageException(
        AttendantTokenStorageOperation.delete,
      );
    }
    attendantToken = null;
    operationLog.add('delete:complete');
  }
}
