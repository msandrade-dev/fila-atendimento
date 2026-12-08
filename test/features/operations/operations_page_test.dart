import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/attendant_access_page.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/operations/operations_page.dart';
import 'package:fila_atendimento/features/queue/data/client_token_storage.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _attendantToken = 'token-atendente-widget-falso';
const _queueId = '11111111-1111-4111-8111-111111111111';
const _inactiveQueueId = '22222222-2222-4222-8222-222222222222';

Map<String, dynamic> _attendantJson() => {
      'id': '33333333-3333-4333-8333-333333333333',
      'name': 'Ana Atendente',
      'email': 'ana@example.com',
      'role': 'ATTENDANT',
      'isActive': true,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

Map<String, dynamic> _queueJson({
  String id = _queueId,
  String name = 'Recepção',
  String status = 'ACTIVE',
  String? description = 'Atendimento geral',
}) =>
    {
      'id': id,
      'name': name,
      'description': description,
      'status': status,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

Map<String, dynamic> _ticketJson(int number, String status) => {
      'id': 'ticket-$number',
      'queueId': _queueId,
      'customerName': 'Cliente $number',
      'ticketNumber': number,
      'serviceDate': '2026-12-01',
      'status': status,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'calledAt': null,
      'startedAt': null,
      'completedAt': null,
      'noShowAt': null,
      'calledByAttendantId': null,
      'startedByAttendantId': null,
      'completedByAttendantId': null,
      'noShowByAttendantId': null,
    };

class _MemoryAttendantTokenStorage implements AttendantTokenStorage {
  _MemoryAttendantTokenStorage({this.token});

  String? token;
  int deletes = 0;
  int deleteFailuresRemaining = 0;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async {
    deletes++;
    if (deleteFailuresRemaining > 0) {
      deleteFailuresRemaining--;
      throw const AttendantTokenStorageException(
        AttendantTokenStorageOperation.delete,
      );
    }
    token = null;
  }
}

class _OperationsHarness {
  _OperationsHarness(this.client, this.storage, this.requests)
      : apiClient = ApiClient(
          config: ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client,
        ) {
    authController = AuthController(
      authRepository: AuthRepository(apiClient),
      tokenStorage: storage,
    );
    operationsController = OperationsController(
      queueRepository: QueueRepository(apiClient),
      ticketRepository: OperationalTicketRepository(
        apiClient: apiClient,
        authController: authController,
      ),
    );
    queueController = QueueController(
      queueRepository: QueueRepository(apiClient),
      ticketRepository: TicketRepository(apiClient),
      tokenStorage: _EmptyClientTokenStorage(),
    );
  }

  final MockClient client;
  final _MemoryAttendantTokenStorage storage;
  final List<http.Request> requests;
  final ApiClient apiClient;
  late final AuthController authController;
  late final OperationsController operationsController;
  late final QueueController queueController;

  Widget app() => FilaAtendimentoApp(
        controller: queueController,
        authController: authController,
        operationsController: operationsController,
      );
}

class _EmptyClientTokenStorage implements ClientTokenStorage {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> saveToken(String value) async {}

  @override
  Future<void> deleteToken() async {}
}

_OperationsHarness _harness(
  Future<http.Response> Function(http.Request request) responder, {
  String? token = _attendantToken,
  Future<http.Response> Function(http.Request request)? sessionResponder,
}) {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    if (request.url.path == '/auth/me') {
      return sessionResponder?.call(request) ??
          http.Response(jsonEncode(_attendantJson()), 200);
    }
    return responder(request);
  });
  return _OperationsHarness(
    client,
    _MemoryAttendantTokenStorage(token: token),
    requests,
  );
}

Future<void> _openOperations(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('open-attendant-area-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open-operations-page-button')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('navega da sessão autenticada e apresenta filas e seis estados',
      (tester) async {
    final statuses = [
      'WAITING',
      'CALLED',
      'IN_SERVICE',
      'COMPLETED',
      'CANCELLED',
      'NO_SHOW',
    ];
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(
          jsonEncode([
            _queueJson(),
            _queueJson(
              id: _inactiveQueueId,
              name: 'Arquivo',
              status: 'INACTIVE',
              description: null,
            ),
          ]),
          200,
        );
      }
      if (request.url.path == '/queues/$_queueId/tickets') {
        return http.Response(
          jsonEncode([
            for (var index = 0; index < statuses.length; index++)
              _ticketJson(index + 1, statuses[index]),
          ]),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.text('Consulta operacional'), findsOneWidget);
    expect(find.text('Recepção'), findsOneWidget);
    expect(find.text('Arquivo'), findsOneWidget);
    expect(find.text('Atendimento geral'), findsOneWidget);
    expect(find.byKey(const Key('queue-status-active')), findsOneWidget);
    expect(find.byKey(const Key('queue-status-inactive')), findsOneWidget);
    expect(find.text('Tickets de Recepção'), findsOneWidget);
    expect(find.text('Senha 1'), findsOneWidget);
    expect(find.text('Cliente 1'), findsOneWidget);
    expect(find.text('Aguardando'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('operational-ticket-2')),
        matching: find.text('Chamado'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('service-panel')),
        matching: find.text('Chamado'),
      ),
      findsOneWidget,
    );
    expect(find.text('Em atendimento'), findsOneWidget);
    expect(find.text('Concluído'), findsOneWidget);
    expect(find.text('Cancelado'), findsOneWidget);
    expect(find.text('Não compareceu'), findsOneWidget);
    expect(find.textContaining('Posição'), findsNothing);
    expect(
      harness.requests.map((request) => request.url.path),
      containsAllInOrder(['/auth/me', '/queues', '/queues/$_queueId/tickets']),
    );

    await tester.tap(
      find.byKey(const Key('operational-queue-$_inactiveQueueId')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fila inativa: Arquivo'), findsOneWidget);
    expect(
        find.text('Ative esta fila para consultar tickets.'), findsOneWidget);
    expect(
      harness.requests
          .where((request) => request.url.path.endsWith('/tickets'))
          .length,
      1,
    );
  });

  testWidgets('apresenta fila vazia e tickets vazios sem dados fictícios',
      (tester) async {
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([_queueJson()]), 200);
      }
      return http.Response('[]', 200);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.byKey(const Key('operational-empty-tickets')), findsOneWidget);
    expect(find.text('Senha 1'), findsNothing);
  });

  testWidgets('apresenta estado vazio quando não há filas cadastradas',
      (tester) async {
    final harness = _harness(
      (_) async => http.Response('[]', 200),
    );
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.byKey(const Key('operational-empty-queues')), findsOneWidget);
    expect(find.byKey(const Key('operational-empty-tickets')), findsNothing);
  });

  testWidgets('mostra carregamento inicial das filas e dos tickets',
      (tester) async {
    final queuesResponse = Completer<http.Response>();
    final ticketsResponse = Completer<http.Response>();
    final harness = _harness((request) {
      if (request.url.path == '/queues') {
        return queuesResponse.future;
      }
      if (request.url.path == '/queues/$_queueId/tickets') {
        return ticketsResponse.future;
      }
      return Future.value(http.Response('{}', 404));
    });
    addTearDown(harness.client.close);

    await harness.authController.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: OperationsPage(
          controller: harness.operationsController,
          authController: harness.authController,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    queuesResponse.complete(
      http.Response(jsonEncode([_queueJson()]), 200),
    );
    await tester.pump();
    expect(find.text('Recepção'), findsOneWidget);
    expect(find.text('Carregando tickets...'), findsOneWidget);

    ticketsResponse.complete(http.Response('[]', 200));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('operational-empty-tickets')), findsOneWidget);
  });

  testWidgets('lista vazia e somente filas inativas são apresentadas',
      (tester) async {
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(
          jsonEncode([
            _queueJson(
              id: _inactiveQueueId,
              name: 'Arquivo',
              status: 'INACTIVE',
            ),
          ]),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.text('Arquivo'), findsOneWidget);
    expect(
        find.byKey(const Key('operational-no-active-queues')), findsOneWidget);
    expect(find.byKey(const Key('operational-inactive-queue-notice')),
        findsOneWidget);
    expect(
      harness.requests.any((request) => request.url.path.endsWith('/tickets')),
      isFalse,
    );
  });

  testWidgets('erro de fila permite tentar novamente', (tester) async {
    var queueRequests = 0;
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        queueRequests++;
        if (queueRequests == 1) {
          return http.Response(
            '{"error":{"code":"SERVER_ERROR","message":"erro privado"}}',
            503,
          );
        }
        return http.Response(jsonEncode([_queueJson()]), 200);
      }
      return http.Response('[]', 200);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.byKey(const Key('operational-queues-error')), findsOneWidget);
    expect(find.text('erro privado'), findsNothing);
    await tester.tap(find.text('Tentar carregar filas novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Recepção'), findsOneWidget);
    expect(queueRequests, 2);
  });

  testWidgets(
      'refresh mostra carregamento, mantém dados no erro e permite retry',
      (tester) async {
    var ticketRequests = 0;
    final nextTicketResponse = Completer<http.Response>();
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([_queueJson()]), 200);
      }
      if (request.url.path == '/queues/$_queueId/tickets') {
        ticketRequests++;
        if (ticketRequests == 1) {
          return http.Response(jsonEncode([_ticketJson(7, 'WAITING')]), 200);
        }
        if (ticketRequests == 2) {
          return nextTicketResponse.future;
        }
        return http.Response('[]', 200);
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);
    expect(find.text('Senha 7'), findsOneWidget);

    await tester
        .tap(find.byKey(const Key('refresh-operational-tickets-button')));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Senha 7'), findsOneWidget);
    nextTicketResponse.complete(
      http.Response(
        '{"error":{"code":"SERVER_ERROR","message":"detalhe interno"}}',
        503,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Senha 7'), findsOneWidget);
    expect(find.text('detalhe interno'), findsNothing);
    expect(find.byKey(const Key('operational-tickets-error')), findsOneWidget);
    await tester.tap(find.text('Tentar carregar tickets novamente'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('operational-empty-tickets')), findsOneWidget);
    expect(ticketRequests, 3);
  });

  testWidgets('401 remove a sessão e retorna ao formulário sem logout HTTP',
      (tester) async {
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([_queueJson()]), 200);
      }
      if (request.url.path == '/queues/$_queueId/tickets') {
        return http.Response(
          '{"error":{"code":"UNAUTHORIZED","message":"sessão expirada"}}',
          401,
        );
      }
      if (request.url.path == '/auth/logout') {
        fail('Não deve enviar logout HTTP depois de 401.');
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);
    expect(find.byKey(const Key('operations-content')), findsNothing);
    expect(harness.storage.token, isNull);
    expect(harness.storage.deletes, 1);
    expect(
      harness.requests.any((request) => request.url.path == '/auth/logout'),
      isFalse,
    );
  });

  testWidgets(
      'logout durante consulta de filas descarta a resposta e não consulta tickets',
      (tester) async {
    final pendingQueuesResponse = Completer<http.Response>();
    var ticketRequests = 0;
    var logoutRequests = 0;
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return pendingQueuesResponse.future;
      }
      if (request.url.path == '/auth/logout') {
        logoutRequests++;
        return http.Response('', 204);
      }
      if (request.url.path.endsWith('/tickets')) {
        ticketRequests++;
        return http.Response(jsonEncode([_ticketJson(1, 'WAITING')]), 200);
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-attendant-area-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-operations-page-button')));
    await tester.pump();
    expect(harness.operationsController.isLoadingQueues.value, isTrue);
    expect(ticketRequests, 0);

    await harness.authController.logout();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);
    expect(find.byKey(const Key('operations-content')), findsNothing);
    expect(harness.operationsController.isLoadingQueues.value, isFalse);
    expect(logoutRequests, 1);

    pendingQueuesResponse.complete(
      http.Response(jsonEncode([_queueJson()]), 200),
    );
    await tester.pumpAndSettle();

    expect(harness.operationsController.queues.value, isEmpty);
    expect(harness.operationsController.selectedQueue.value, isNull);
    expect(harness.operationsController.isLoadingQueues.value, isFalse);
    expect(ticketRequests, 0);
  });

  testWidgets('falha na limpeza após 401 retorna ao retry existente',
      (tester) async {
    final harness = _harness(
      (request) async {
        if (request.url.path == '/queues') {
          return http.Response(jsonEncode([_queueJson()]), 200);
        }
        if (request.url.path == '/queues/$_queueId/tickets') {
          return http.Response(
            '{"error":{"code":"UNAUTHORIZED","message":"sessão expirada"}}',
            401,
          );
        }
        return http.Response('{}', 404);
      },
    );
    harness.storage.deleteFailuresRemaining = 1;
    addTearDown(harness.client.close);

    await tester.pumpWidget(harness.app());
    await tester.pumpAndSettle();
    await _openOperations(tester);

    expect(find.byKey(const Key('retry-auth-cleanup-button')), findsOneWidget);
    expect(find.byKey(const Key('operations-content')), findsNothing);
    expect(harness.storage.token, _attendantToken);

    await tester.tap(find.byKey(const Key('retry-auth-cleanup-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);
    expect(harness.storage.token, isNull);
    expect(harness.storage.deletes, 2);
  });

  testWidgets('restauração pendente não abre a área operacional',
      (tester) async {
    final sessionResponse = Completer<http.Response>();
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 404);
    }, sessionResponder: (_) => sessionResponse.future);
    addTearDown(harness.client.close);

    final restoration = harness.authController.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: AttendantAccessPage(
          controller: harness.authController,
          operationsController: harness.operationsController,
        ),
      ),
    );
    await tester.pump();
    expect(harness.authController.state.value, isA<AuthRestoring>());
    expect(find.text('Área do atendente'), findsOneWidget);
    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    expect(find.byKey(const Key('open-operations-page-button')), findsNothing);

    sessionResponse.complete(http.Response(jsonEncode(_attendantJson()), 200));
    await restoration;
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('open-operations-page-button')), findsOneWidget);
  });

  group('ações de atendimento', () {
    Future<_FakeOperationsBackend> openWithBackend(
      WidgetTester tester,
      Map<int, String> statuses,
    ) async {
      final backend = _FakeOperationsBackend(statuses);
      final harness = _harness(backend.respond);
      addTearDown(harness.client.close);
      tester.view.physicalSize = const Size(400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();
      await _openOperations(tester);
      return backend;
    }

    Finder inPanel(Finder finder) => find.descendant(
          of: find.byKey(const Key('service-panel')),
          matching: finder,
        );

    testWidgets('chama, inicia e finaliza um atendimento com confirmação',
        (tester) async {
      final backend = await openWithBackend(tester, {
        1: 'WAITING',
        2: 'WAITING',
      });

      expect(inPanel(find.text('Atendimento atual')), findsOneWidget);
      expect(find.text('2 clientes aguardando.'), findsOneWidget);
      expect(find.byKey(const Key('start-service-button')), findsNothing);

      await tester.tap(find.byKey(const Key('call-next-button')));
      await tester.pumpAndSettle();

      expect(backend.statuses[1], 'CALLED');
      expect(find.byKey(const Key('current-ticket-number')), findsOneWidget);
      expect(inPanel(find.text('Senha 1')), findsOneWidget);
      expect(inPanel(find.text('Cliente 1')), findsOneWidget);
      expect(inPanel(find.text('Chamado')), findsOneWidget);
      expect(find.text('Senha 1 chamada: Cliente 1.'), findsOneWidget);
      expect(find.byKey(const Key('call-next-button')), findsNothing);
      expect(find.byKey(const Key('register-no-show-button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('start-service-button')));
      await tester.pumpAndSettle();

      expect(backend.statuses[1], 'IN_SERVICE');
      expect(inPanel(find.text('Em atendimento')), findsOneWidget);
      expect(find.text('Atendimento da senha 1 iniciado.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('complete-service-button')));
      await tester.pumpAndSettle();
      expect(find.text('Finalizar atendimento?'), findsOneWidget);

      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(backend.statuses[1], 'IN_SERVICE');
      expect(backend.actions, ['call-next', 'start:1']);

      await tester.tap(find.byKey(const Key('complete-service-button')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const Key('confirm-complete-service-button')));
      await tester.pumpAndSettle();

      expect(backend.statuses[1], 'COMPLETED');
      expect(find.text('Atendimento da senha 1 finalizado.'), findsOneWidget);
      expect(find.byKey(const Key('call-next-button')), findsOneWidget);
      expect(find.text('1 cliente aguardando.'), findsOneWidget);
      expect(backend.actions, ['call-next', 'start:1', 'complete:1']);
    });

    testWidgets('registra ausência somente após confirmação', (tester) async {
      final backend = await openWithBackend(tester, {1: 'CALLED'});

      expect(inPanel(find.text('Senha 1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('register-no-show-button')));
      await tester.pumpAndSettle();
      expect(find.text('Registrar ausência?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-no-show-button')));
      await tester.pumpAndSettle();

      expect(backend.statuses[1], 'NO_SHOW');
      expect(backend.actions, ['no-show:1']);
      expect(find.text('Ausência da senha 1 registrada.'), findsOneWidget);
      expect(find.text('Nenhum cliente aguardando.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('operational-ticket-1')),
          matching: find.text('Não compareceu'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('informa quando não há clientes aguardando', (tester) async {
      final backend = await openWithBackend(tester, {});

      expect(find.text('Nenhum cliente aguardando.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('call-next-button')));
      await tester.pumpAndSettle();

      expect(backend.actions, ['call-next']);
      expect(
          find.byKey(const Key('operations-action-message')), findsOneWidget);
      expect(
        find.text('Não há clientes aguardando nesta fila.'),
        findsOneWidget,
      );
    });

    testWidgets('conflito mostra o erro do backend e atualiza a lista',
        (tester) async {
      final backend = await openWithBackend(tester, {1: 'WAITING'});
      // Outro atendente chama o cliente depois que a lista foi carregada.
      backend.statuses[1] = 'CALLED';
      backend.forceCallNextConflict = true;

      await tester.tap(find.byKey(const Key('call-next-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('operations-action-error')), findsOneWidget);
      expect(
        find.text('Já existe um ticket chamado ou em atendimento nesta fila'),
        findsOneWidget,
      );
      expect(inPanel(find.text('Senha 1')), findsOneWidget);
      expect(find.byKey(const Key('start-service-button')), findsOneWidget);
    });

    testWidgets('cadastra e substitui o link da reunião com validação',
        (tester) async {
      final backend = await openWithBackend(tester, {1: 'CALLED'});

      expect(find.byKey(const Key('current-meeting-link')), findsNothing);
      expect(inPanel(find.text('Cadastrar link')), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit-meeting-link-button')));
      await tester.pumpAndSettle();
      expect(find.text('Link da reunião'), findsOneWidget);
      expect(find.text('Senha 1 · Cliente 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm-meeting-link-button')));
      await tester.pumpAndSettle();
      expect(find.text('Informe o link da reunião.'), findsOneWidget);

      for (final invalid in [
        'https://zoom.us/j/123',
        'http://meet.google.com/abc-defg-hij',
        'https://meet.google.com/',
      ]) {
        await tester.enterText(
          find.byKey(const Key('meeting-url-field')),
          invalid,
        );
        await tester.tap(find.byKey(const Key('confirm-meeting-link-button')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Use um link do Google Meet, como https://meet.google.com/abc-defg-hij.',
          ),
          findsOneWidget,
          reason: invalid,
        );
      }
      expect(backend.actions, isEmpty);

      await tester.enterText(
        find.byKey(const Key('meeting-url-field')),
        '  https://meet.google.com/abc-defg-hij ',
      );
      await tester.tap(find.byKey(const Key('confirm-meeting-link-button')));
      await tester.pumpAndSettle();

      expect(backend.actions, ['meeting-link:1']);
      expect(backend.meetingLinks[1], 'https://meet.google.com/abc-defg-hij');
      expect(find.byKey(const Key('current-meeting-link')), findsOneWidget);
      expect(
        inPanel(find.text('https://meet.google.com/abc-defg-hij')),
        findsOneWidget,
      );
      expect(
        find.text('Link da reunião da senha 1 cadastrado.'),
        findsOneWidget,
      );
      expect(inPanel(find.text('Substituir link')), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit-meeting-link-button')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('meeting-url-field')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller?.text, 'https://meet.google.com/abc-defg-hij');
      await tester.enterText(
        find.byKey(const Key('meeting-url-field')),
        'https://meet.google.com/xyz-wxyz-xyz',
      );
      await tester.tap(find.byKey(const Key('confirm-meeting-link-button')));
      await tester.pumpAndSettle();

      expect(backend.meetingLinks[1], 'https://meet.google.com/xyz-wxyz-xyz');
      expect(
        find.text('Link da reunião da senha 1 substituído.'),
        findsOneWidget,
      );

      // O link continua disponível depois de iniciar o atendimento.
      await tester.tap(find.byKey(const Key('start-service-button')));
      await tester.pumpAndSettle();
      expect(
        inPanel(find.text('https://meet.google.com/xyz-wxyz-xyz')),
        findsOneWidget,
      );
    });

    testWidgets('voltar no diálogo do link não envia nada', (tester) async {
      final backend = await openWithBackend(tester, {1: 'IN_SERVICE'});

      await tester.tap(find.byKey(const Key('edit-meeting-link-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meeting-url-field')),
        'https://meet.google.com/abc-defg-hij',
      );
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();

      expect(backend.actions, isEmpty);
      expect(find.byKey(const Key('current-meeting-link')), findsNothing);
    });
  });
  testWidgets('lista de tickets é atualizada sozinha, sem indicador',
      (tester) async {
    var tickets = [_ticketJson(1, 'WAITING')];
    final harness = _harness((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([_queueJson()]), 200);
      }
      if (request.url.path == '/queues/$_queueId/tickets') {
        return http.Response(jsonEncode(tickets), 200);
      }
      return http.Response('{}', 404);
    });
    addTearDown(harness.client.close);
    await harness.authController.initialize();

    await tester.pumpWidget(
      MaterialApp(
        home: OperationsPage(
          controller: harness.operationsController,
          authController: harness.authController,
          autoRefreshInterval: const Duration(seconds: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 cliente aguardando.'), findsOneWidget);
    expect(
      find.byKey(const Key('operational-auto-refresh-notice')),
      findsOneWidget,
    );

    tickets = [_ticketJson(1, 'WAITING'), _ticketJson(2, 'WAITING')];
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pump();

    expect(find.text('2 clientes aguardando.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}

/// Simula as regras do backend para as operações de atendimento.
class _FakeOperationsBackend {
  _FakeOperationsBackend(Map<int, String> statuses)
      : statuses = Map.of(statuses);

  final Map<int, String> statuses;
  final actions = <String>[];
  final meetingLinks = <int, String>{};
  bool forceCallNextConflict = false;

  /// Como o backend real, envia o link só com o ticket chamado ou em
  /// atendimento.
  Map<String, dynamic> _ticket(int number, String status) => {
        ..._ticketJson(number, status),
        'meetingUrl': status == 'CALLED' || status == 'IN_SERVICE'
            ? meetingLinks[number]
            : null,
      };

  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/queues') {
      return http.Response(jsonEncode([_queueJson()]), 200);
    }
    if (request.method == 'GET' && path == '/queues/$_queueId/tickets') {
      return http.Response(
        jsonEncode([
          for (final entry in statuses.entries) _ticket(entry.key, entry.value),
        ]),
        200,
      );
    }
    if (request.method == 'POST' && path == '/queues/$_queueId/call-next') {
      actions.add('call-next');
      final hasActive = statuses.values
          .any((status) => status == 'CALLED' || status == 'IN_SERVICE');
      if (hasActive || forceCallNextConflict) {
        return _conflict(
          'Já existe um ticket chamado ou em atendimento nesta fila',
        );
      }
      final waiting = (statuses.entries
              .where((entry) => entry.value == 'WAITING')
              .map((entry) => entry.key)
              .toList()
            ..sort())
          .firstOrNull;
      if (waiting == null) {
        return http.Response('{"ticket":null}', 200);
      }
      statuses[waiting] = 'CALLED';
      return http.Response(
        jsonEncode({'ticket': _ticket(waiting, 'CALLED')}),
        200,
      );
    }

    final match = RegExp(r'^/tickets/ticket-(\d+)/(start|complete|no-show)$')
        .firstMatch(path);
    if (request.method == 'POST' && match != null) {
      final number = int.parse(match.group(1)!);
      final operation = match.group(2)!;
      actions.add('$operation:$number');
      final (expected, next) = switch (operation) {
        'start' => ('CALLED', 'IN_SERVICE'),
        'complete' => ('IN_SERVICE', 'COMPLETED'),
        _ => ('CALLED', 'NO_SHOW'),
      };
      if (statuses[number] != expected) {
        return _conflict(
          'O ticket não pode realizar esta operação no estado atual',
        );
      }
      statuses[number] = next;
      return http.Response(jsonEncode(_ticket(number, next)), 200);
    }

    final linkMatch =
        RegExp(r'^/tickets/ticket-(\d+)/meeting-link$').firstMatch(path);
    if (request.method == 'PUT' && linkMatch != null) {
      final number = int.parse(linkMatch.group(1)!);
      final meetingUrl = (jsonDecode(request.body) as Map)['meetingUrl'];
      actions.add('meeting-link:$number');
      if (statuses[number] != 'CALLED' && statuses[number] != 'IN_SERVICE') {
        return _conflict('O link só pode ser atualizado durante o atendimento');
      }
      meetingLinks[number] = meetingUrl as String;
      return http.Response(
        jsonEncode({
          'ticketId': 'ticket-$number',
          'meetingUrl': meetingUrl,
          'meetingUrlUpdatedAt': '2026-12-01T10:30:00.000Z',
          'meetingUrlUpdatedBy': '33333333-3333-4333-8333-333333333333',
        }),
        200,
      );
    }
    return http.Response('{}', 404);
  }

  http.Response _conflict(String message) => http.Response(
        jsonEncode({
          'error': {'code': 'OPERATION_CONFLICT', 'message': message},
        }),
        409,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
}
