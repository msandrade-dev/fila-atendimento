import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'features/queue/test_support.dart';

const _attendantToken = 'token-atendente-falso';

void main() {
  testWidgets('exibe a tela inicial e orienta o cliente às filas',
      (tester) async {
    final client = MockClient((_) async => http.Response('[]', 200));
    final storage = MemoryClientTokenStorage();
    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(client: client, tokenStorage: storage),
        authController: _authControllerFor(client),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(find.byKey(const Key('open-queue-button')), findsOneWidget);
    expect(find.text('Sou cliente'), findsOneWidget);
    expect(find.text('Consultar filas disponíveis'), findsOneWidget);
    expect(find.byKey(const Key('open-attendant-area-button')), findsOneWidget);
    expect(find.text('Sou atendente'), findsOneWidget);
    expect(find.text('Acessar área do atendente'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    client.close();
  });

  testWidgets('acessa a página do atendente e apresenta o formulário de login',
      (tester) async {
    final client = MockClient((_) async => http.Response('{}', 404));
    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: MemoryClientTokenStorage(),
        ),
        authController: _authControllerFor(client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-attendant-area-button')));
    await tester.pumpAndSettle();

    expect(find.text('Área do atendente'), findsOneWidget);
    expect(
        find.text('É necessário autenticar para acessar a área do atendente.'),
        findsOneWidget);
    expect(find.byKey(const Key('attendant-email-field')), findsOneWidget);
    expect(find.byKey(const Key('attendant-password-field')), findsOneWidget);
    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-name')), findsOneWidget);
    client.close();
  });

  testWidgets('entra em fila, consulta ticket e abre o link fornecido pela API',
      (tester) async {
    final storage = MemoryClientTokenStorage();
    final launcher = RecordingMeetingLinkLauncher();
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/queues/$testQueueId/tickets') {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      if (request.url.path == '/tickets/me') {
        return http.Response(
          jsonEncode(
            ticketJson(
              status: 'CALLED',
              position: null,
              meetingUrl: 'https://meet.google.com/abc-defg-hij',
              meetingUrlUpdatedAt: '2026-12-01T12:30:00.000Z',
            ),
          ),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controller,
        authController: _authControllerFor(client),
        meetingLinkLauncher: launcher,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();

    expect(find.text('Recepção'), findsOneWidget);
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      '  Maria Silva  ',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(find.text('Posição: 1'), findsOneWidget);
    expect(find.byKey(const Key('open-meeting-link-button')), findsNothing);
    expect(storage.token, testAccessToken);

    await tester.tap(find.byKey(const Key('refresh-ticket-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-meeting-link-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-meeting-link-button')));
    await tester.pumpAndSettle();
    expect(
      launcher.lastOpenedUri.toString(),
      'https://meet.google.com/abc-defg-hij',
    );
    client.close();
  });

  testWidgets(
      'bloqueia nova entrada durante restauração e permite tentar de novo',
      (tester) async {
    final restorationResponse = Completer<http.Response>();
    var restorationRequests = 0;
    final storage = MemoryClientTokenStorage()..token = testAccessToken;
    final client = MockClient((request) async {
      if (request.url.path == '/tickets/me') {
        restorationRequests++;
        if (restorationRequests == 1) {
          return restorationResponse.future;
        }
        return http.Response(jsonEncode(ticketJson()), 200);
      }
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.url.path.endsWith('/tickets')) {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(client: client, tokenStorage: storage),
        authController: _authControllerFor(client),
      ),
    );
    await tester.pump();
    expect(find.text('Verificando seu ticket salvo...'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('open-queue-button')))
          .onPressed,
      isNull,
    );

    restorationResponse.complete(
      http.Response(
        '{"error":{"code":"INTERNAL_ERROR","message":"Servidor indisponível"}}',
        503,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    final joinButton = tester.widget<FilledButton>(
      find.byKey(const Key('join-queue-$testQueueId')),
    );
    expect(joinButton.onPressed, isNull);
    expect(find.byKey(const Key('retry-session-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('retry-session-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(restorationRequests, 2);
    expect(storage.token, testAccessToken);
    client.close();
  });

  testWidgets('permite persistir novamente token sem repetir criação',
      (tester) async {
    final storage = MemoryClientTokenStorage()..saveFailuresRemaining = 1;
    var createRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/queues/$testQueueId/tickets') {
        createRequests++;
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      return http.Response('{}', 404);
    });
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controller,
        authController: _authControllerFor(client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      'Maria',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(find.byKey(const Key('session-error')), findsOneWidget);
    expect(
      controller.sessionState.value,
      ClientSessionState.credentialPersistencePending,
    );
    expect(find.byKey(const Key('retry-persist-credential-button')),
        findsOneWidget);
    expect(storage.token, isNull);
    expect(createRequests, 1);

    await tester.tap(find.byKey(const Key('retry-persist-credential-button')));
    await tester.pumpAndSettle();

    expect(controller.sessionState.value, ClientSessionState.restored);
    expect(storage.token, testAccessToken);
    expect(createRequests, 1);
    client.close();
  });

  testWidgets('confirma cancelamento e volta à lista sem manter credencial',
      (tester) async {
    final storage = MemoryClientTokenStorage()..deleteFailuresRemaining = 1;
    var cancellationRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.url.path == '/queues/$testQueueId/tickets') {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      if (request.url.path == '/tickets/me/cancel') {
        cancellationRequests++;
        return http.Response(
          jsonEncode(ticketJson(status: 'CANCELLED', position: null)),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controller,
        authController: _authControllerFor(client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      'Ana',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cancel-ticket-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-cancel-ticket-button')));
    await tester.pumpAndSettle();

    expect(find.text('Status: Cancelado'), findsOneWidget);
    expect(find.text('Sua senha foi cancelada.'), findsOneWidget);
    expect(find.byKey(const Key('retry-cleanup-credential-button')),
        findsOneWidget);
    expect(storage.token, testAccessToken);
    expect(cancellationRequests, 1);

    await tester.tap(find.byKey(const Key('retry-cleanup-credential-button')));
    await tester.pumpAndSettle();

    expect(storage.token, isNull);
    expect(find.text('Recepção'), findsOneWidget);
    expect(find.text('Sua senha foi cancelada e a credencial foi removida.'),
        findsOneWidget);
    expect(cancellationRequests, 1);
    client.close();
  });

  testWidgets('apresenta a Home pública enquanto a restauração aguarda',
      (tester) async {
    final client = MockClient((_) async => http.Response('[]', 200));
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..readGate = Completer<String?>();
    final authController = _authControllerFor(
      client,
      storage: attendantStorage,
    );

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: MemoryClientTokenStorage(),
        ),
        authController: authController,
      ),
    );
    await tester.pumpAndSettle();

    expect(attendantStorage.reads, 1);
    expect(attendantStorage.readGate!.isCompleted, isFalse);
    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(find.byKey(const Key('open-queue-button')), findsOneWidget);
    expect(find.byKey(const Key('open-attendant-area-button')), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets(
      'restauração do atendente não impede inicialização nem acesso do cliente',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 404);
    });
    final clientStorage = MemoryClientTokenStorage();
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..readGate = Completer<String?>();
    final authController = _authControllerFor(
      client,
      storage: attendantStorage,
    );

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: clientStorage,
        ),
        authController: authController,
      ),
    );
    await tester.pumpAndSettle();

    expect(attendantStorage.reads, 1);
    expect(attendantStorage.readGate!.isCompleted, isFalse);
    expect(clientStorage.reads, 1);
    expect(find.byKey(const Key('open-queue-button')), findsOneWidget);
    expect(find.byKey(const Key('open-attendant-area-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('empty-queues')), findsOneWidget);
    expect(attendantStorage.readGate!.isCompleted, isFalse);
    client.close();
  });

  testWidgets('mantém a instância injetada e inicia restore uma única vez',
      (tester) async {
    final client = MockClient((_) async => http.Response('[]', 200));
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..readGate = Completer<String?>();
    final authController = _CountingAuthController(
      authRepository: AuthRepository(
        ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client,
        ),
      ),
      tokenStorage: attendantStorage,
    );
    final queueController = controllerFor(
      client: client,
      tokenStorage: MemoryClientTokenStorage(),
    );

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: queueController,
        authController: authController,
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: queueController,
        authController: authController,
      ),
    );
    await tester.pumpAndSettle();

    expect(authController.initializeCalls, 1);
    expect(attendantStorage.reads, 1);
    expect(find.byKey(const Key('app-name')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-attendant-area-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(attendantStorage.readGate!.isCompleted, isFalse);

    await tester.tap(find.byKey(const Key('open-attendant-area-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    attendantStorage.readGate!.complete(null);
    await tester.pumpAndSettle();
    expect(
      find.text('É necessário autenticar para acessar a área do atendente.'),
      findsOneWidget,
    );
    expect(authController.initializeCalls, 1);
    expect(attendantStorage.reads, 1);
    client.close();
  });

  testWidgets('reporta falha inesperada sem expor detalhes à interface',
      (tester) async {
    final previousErrorHandler = FlutterError.onError;
    final reportedErrors = <FlutterErrorDetails>[];
    FlutterError.onError = reportedErrors.add;
    addTearDown(() => FlutterError.onError = previousErrorHandler);

    final client = MockClient((_) async => http.Response('[]', 200));
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..readFailure = StateError('detalhe-sensivel-falso');
    final authController = _authControllerFor(
      client,
      storage: attendantStorage,
    );

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: MemoryClientTokenStorage(),
        ),
        authController: authController,
      ),
    );
    await tester.pumpAndSettle();

    expect(authController.state.value, isA<AuthStorageReadFailed>());
    expect(reportedErrors, hasLength(1));
    expect(
      reportedErrors.single.exception.toString(),
      contains('Falha inesperada ao inicializar'),
    );
    expect(
      reportedErrors.single.exception.toString(),
      isNot(contains('detalhe-sensivel-falso')),
    );
    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('mantém independentes as credenciais de cliente e atendente',
      (tester) async {
    final authorizationByPath = <String, String?>{};
    final client = MockClient((request) async {
      authorizationByPath[request.url.path] = request.headers['authorization'];
      if (request.url.path == '/tickets/me') {
        return http.Response(jsonEncode(ticketJson()), 200);
      }
      if (request.url.path == '/auth/me') {
        return http.Response(jsonEncode(_attendantJson()), 200);
      }
      return http.Response('{}', 404);
    });
    final clientStorage = MemoryClientTokenStorage()..token = testAccessToken;
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..token = _attendantToken;

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: clientStorage,
        ),
        authController: _authControllerFor(
          client,
          storage: attendantStorage,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      authorizationByPath['/tickets/me'],
      'Bearer $testAccessToken',
    );
    expect(
      authorizationByPath['/auth/me'],
      'Bearer $_attendantToken',
    );
    expect(clientStorage.token, testAccessToken);
    expect(attendantStorage.token, _attendantToken);
    client.close();
  });

  testWidgets('sessão de atendente restaurada não altera a entrada pública',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/auth/me') {
        return http.Response(jsonEncode(_attendantJson()), 200);
      }
      return http.Response('{}', 404);
    });
    final attendantStorage = _MemoryAttendantTokenStorage()
      ..token = _attendantToken;

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(
          client: client,
          tokenStorage: MemoryClientTokenStorage(),
        ),
        authController: _authControllerFor(
          client,
          storage: attendantStorage,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(find.byKey(const Key('open-queue-button')), findsOneWidget);
    expect(find.byKey(const Key('open-attendant-area-button')), findsOneWidget);
    expect(find.text('Sessão autenticada'), findsNothing);

    await tester.tap(find.byKey(const Key('open-attendant-area-button')));
    await tester.pumpAndSettle();

    expect(find.text('Sessão autenticada'), findsOneWidget);
    expect(find.text('Nome: Atendente Exemplo'), findsOneWidget);
    expect(find.text('E-mail: atendente@example.com'), findsOneWidget);
    expect(find.text('Papel: ADMIN'), findsOneWidget);
    client.close();
  });
}

AuthController _authControllerFor(
  http.Client client, {
  _MemoryAttendantTokenStorage? storage,
}) {
  return AuthController(
    authRepository: AuthRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    ),
    tokenStorage: storage ?? _MemoryAttendantTokenStorage(),
  );
}

Map<String, dynamic> _attendantJson() {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'name': 'Atendente Exemplo',
    'email': 'atendente@example.com',
    'role': 'ADMIN',
    'isActive': true,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:30:00.000Z',
  };
}

class _MemoryAttendantTokenStorage implements AttendantTokenStorage {
  String? token;
  int reads = 0;
  Completer<String?>? readGate;
  Object? readFailure;

  @override
  Future<String?> readToken() async {
    reads++;
    final failure = readFailure;
    if (failure != null) {
      throw failure;
    }
    final gate = readGate;
    if (gate != null) {
      return gate.future;
    }
    return token;
  }

  @override
  Future<void> saveToken(String value) async {
    token = value;
  }

  @override
  Future<void> deleteToken() async {
    token = null;
  }
}

class _CountingAuthController extends AuthController {
  _CountingAuthController({
    required super.authRepository,
    required super.tokenStorage,
  });

  int initializeCalls = 0;

  @override
  Future<void> initialize() {
    initializeCalls++;
    return super.initialize();
  }
}
