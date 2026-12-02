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
    expect(find.text('Chamado'), findsOneWidget);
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
}
