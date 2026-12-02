import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _attendantToken = 'token-atendente-operacional-falso';
const _queueId = '11111111-1111-4111-8111-111111111111';

Map<String, dynamic> _attendantJson() => {
      'id': '22222222-2222-4222-8222-222222222222',
      'name': 'Atendente',
      'email': 'atendente@example.com',
      'role': 'ATTENDANT',
      'isActive': true,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

Map<String, dynamic> _ticketJson() => {
      'id': '33333333-3333-4333-8333-333333333333',
      'queueId': _queueId,
      'customerName': 'Maria Silva',
      'ticketNumber': 14,
      'serviceDate': '2026-12-01',
      'status': 'WAITING',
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
  _MemoryAttendantTokenStorage(this.token);

  String? token;
  int reads = 0;
  int writes = 0;
  int deletes = 0;

  @override
  Future<String?> readToken() async {
    reads++;
    return token;
  }

  @override
  Future<void> saveToken(String value) async {
    writes++;
    token = value;
  }

  @override
  Future<void> deleteToken() async {
    deletes++;
    token = null;
  }
}

class _RepositoryFixture {
  _RepositoryFixture({
    required this.client,
    required this.storage,
    required this.authController,
    required this.repository,
    required this.requests,
  });

  final MockClient client;
  final _MemoryAttendantTokenStorage storage;
  final AuthController authController;
  final OperationalTicketRepository repository;
  final List<http.Request> requests;
}

_RepositoryFixture _fixture({
  required Future<http.Response> Function(http.Request request) responder,
  String? token = _attendantToken,
}) {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    if (request.url.path == '/api/v1/auth/me') {
      return http.Response(jsonEncode(_attendantJson()), 200);
    }
    return responder(request);
  });
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000/api/v1/'),
    client: client,
  );
  final storage = _MemoryAttendantTokenStorage(token);
  final authController = AuthController(
    authRepository: AuthRepository(apiClient),
    tokenStorage: storage,
  );

  return _RepositoryFixture(
    client: client,
    storage: storage,
    authController: authController,
    repository: OperationalTicketRepository(
      apiClient: apiClient,
      authController: authController,
    ),
    requests: requests,
  );
}

void main() {
  test('consulta tickets no caminho da fila com Bearer e sem token no modelo',
      () async {
    final fixture = _fixture(
      responder: (_) async => http.Response(jsonEncode([_ticketJson()]), 200),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    final tickets = await fixture.repository.findQueueTickets(_queueId);

    final request = fixture.requests.last;
    expect(request.method, 'GET');
    expect(request.url.path, '/api/v1/queues/$_queueId/tickets');
    expect(request.url.queryParameters, isEmpty);
    expect(request.headers['authorization'], 'Bearer $_attendantToken');
    expect(tickets, hasLength(1));
    expect(tickets.single, isA<OperationalTicketModel>());
    expect(tickets.single.customerName, 'Maria Silva');
    expect(tickets.single.toString(), isNot(contains(_attendantToken)));
    expect(fixture.storage.token, _attendantToken);
    expect(fixture.storage.writes, 0);
    expect(fixture.storage.deletes, 0);
  });

  test('rejeita consulta sem sessão antes de executar a requisição operacional',
      () async {
    final fixture = _fixture(
      token: null,
      responder: (_) async => http.Response('[]', 200),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    await expectLater(
      fixture.repository.findQueueTickets(_queueId),
      throwsA(isA<AuthSessionUnavailableException>()),
    );

    expect(fixture.requests, isEmpty);
    expect(fixture.storage.token, isNull);
  });

  test('401 invalida a sessão pelo AuthController sem chamar logout HTTP',
      () async {
    final fixture = _fixture(
      responder: (_) async => http.Response(
        '{"error":{"code":"UNAUTHORIZED","message":"Sessão inválida"}}',
        401,
      ),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    await expectLater(
      fixture.repository.findQueueTickets(_queueId),
      throwsA(
        isA<ApiException>().having(
          (error) => error.kind,
          'kind',
          ApiErrorKind.authentication,
        ),
      ),
    );

    expect(fixture.authController.state.value, isA<AuthUnauthenticated>());
    expect(fixture.storage.token, isNull);
    expect(fixture.storage.deletes, 1);
    expect(
      fixture.requests.map((request) => request.url.path),
      ['/api/v1/auth/me', '/api/v1/queues/$_queueId/tickets'],
    );
  });

  test('propaga erros HTTP tipados sem limpar a sessão', () async {
    for (final statusCode in [404, 409, 503]) {
      final fixture = _fixture(
        responder: (_) async => http.Response(
          '{"error":{"code":"BACKEND_ERROR","message":"Falha"}}',
          statusCode,
        ),
      );
      addTearDown(fixture.client.close);
      await fixture.authController.initialize();

      await expectLater(
        fixture.repository.findQueueTickets(_queueId),
        throwsA(
          isA<ApiException>().having(
            (error) => error.kind,
            'kind',
            switch (statusCode) {
              404 => ApiErrorKind.notFound,
              409 => ApiErrorKind.conflict,
              _ => ApiErrorKind.server,
            },
          ),
        ),
      );
      expect(fixture.authController.state.value, isA<AuthAuthenticated>());
      expect(fixture.storage.token, _attendantToken);
      expect(fixture.storage.deletes, 0);
    }
  });

  test('rejeita fila vazia e respostas incompatíveis com o contrato', () async {
    final fixture = _fixture(
      responder: (_) async => http.Response('{"tickets":[]}', 200),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    expect(
      () => fixture.repository.findQueueTickets(' '),
      throwsArgumentError,
    );
    await expectLater(
      fixture.repository.findQueueTickets(_queueId),
      throwsFormatException,
    );
    expect(fixture.requests.last.url.path, '/api/v1/queues/$_queueId/tickets');
  });

  test('chama o próximo com POST autenticado e sem corpo', () async {
    final fixture = _fixture(
      responder: (_) async => http.Response(
        jsonEncode({
          'ticket': {..._ticketJson(), 'status': 'CALLED'},
        }),
        200,
      ),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    final ticket = await fixture.repository.callNext(_queueId);

    final request = fixture.requests.last;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/v1/queues/$_queueId/call-next');
    expect(request.headers['authorization'], 'Bearer $_attendantToken');
    expect(request.body, isEmpty);
    expect(ticket?.status, OperationalTicketStatus.called);
  });

  test('chamar próximo retorna null quando não há clientes aguardando',
      () async {
    final fixture = _fixture(
      responder: (_) async => http.Response('{"ticket":null}', 200),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    expect(await fixture.repository.callNext(_queueId), isNull);
  });

  test('chamar próximo rejeita respostas incompatíveis com o contrato',
      () async {
    for (final body in ['{}', '[]', '{"ticket":"1"}']) {
      final fixture = _fixture(
        responder: (_) async => http.Response(body, 200),
      );
      addTearDown(fixture.client.close);
      await fixture.authController.initialize();

      await expectLater(
        fixture.repository.callNext(_queueId),
        throwsFormatException,
      );
    }
  });

  test('iniciar, finalizar e registrar ausência usam o caminho do ticket',
      () async {
    const ticketId = '33333333-3333-4333-8333-333333333333';
    final cases = {
      'start': (
        (OperationalTicketRepository repository) =>
            repository.startService(ticketId),
        'IN_SERVICE',
        OperationalTicketStatus.inService,
      ),
      'complete': (
        (OperationalTicketRepository repository) =>
            repository.completeService(ticketId),
        'COMPLETED',
        OperationalTicketStatus.completed,
      ),
      'no-show': (
        (OperationalTicketRepository repository) =>
            repository.registerNoShow(ticketId),
        'NO_SHOW',
        OperationalTicketStatus.noShow,
      ),
    };

    for (final entry in cases.entries) {
      final (operation, backendStatus, expectedStatus) = entry.value;
      final fixture = _fixture(
        responder: (_) async => http.Response(
          jsonEncode({..._ticketJson(), 'status': backendStatus}),
          200,
        ),
      );
      addTearDown(fixture.client.close);
      await fixture.authController.initialize();

      final ticket = await operation(fixture.repository);

      final request = fixture.requests.last;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/tickets/$ticketId/${entry.key}');
      expect(request.headers['authorization'], 'Bearer $_attendantToken');
      expect(ticket.status, expectedStatus);
    }
  });

  test('ações propagam conflito sem limpar a sessão e exigem identificadores',
      () async {
    final fixture = _fixture(
      responder: (_) async => http.Response(
        '{"error":{"code":"OPERATION_CONFLICT","message":"O ticket não pode realizar esta operação no estado atual"}}',
        409,
      ),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    await expectLater(
      fixture.repository.completeService('ticket-1'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.kind, 'kind', ApiErrorKind.conflict)
            .having(
              (error) => error.message,
              'message',
              'O ticket não pode realizar esta operação no estado atual',
            ),
      ),
    );
    expect(fixture.authController.state.value, isA<AuthAuthenticated>());
    expect(() => fixture.repository.callNext(' '), throwsArgumentError);
    expect(() => fixture.repository.startService(''), throwsArgumentError);
  });

  test('salva o link da reunião com PUT autenticado e corpo JSON', () async {
    const ticketId = '33333333-3333-4333-8333-333333333333';
    final fixture = _fixture(
      responder: (_) async => http.Response(
        jsonEncode({
          'ticketId': ticketId,
          'meetingUrl': 'https://meet.google.com/abc-defg-hij',
          'meetingUrlUpdatedAt': '2026-12-01T10:30:00.000Z',
          'meetingUrlUpdatedBy': '22222222-2222-4222-8222-222222222222',
        }),
        200,
      ),
    );
    addTearDown(fixture.client.close);
    await fixture.authController.initialize();

    final link = await fixture.repository.updateMeetingLink(
      ticketId,
      '  https://meet.google.com/abc-defg-hij  ',
    );

    final request = fixture.requests.last;
    expect(request.method, 'PUT');
    expect(request.url.path, '/api/v1/tickets/$ticketId/meeting-link');
    expect(request.headers['authorization'], 'Bearer $_attendantToken');
    expect(request.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(request.body), {
      'meetingUrl': 'https://meet.google.com/abc-defg-hij',
    });
    expect(link.meetingUrl, 'https://meet.google.com/abc-defg-hij');
  });

  test('link da reunião propaga validação e rejeita resposta inválida',
      () async {
    final invalidFixture = _fixture(
      responder: (_) async => http.Response(
        '{"error":{"code":"VALIDATION_ERROR","message":"Informe uma URL do Google Meet válida"}}',
        400,
      ),
    );
    addTearDown(invalidFixture.client.close);
    await invalidFixture.authController.initialize();

    await expectLater(
      invalidFixture.repository.updateMeetingLink(
        'ticket-1',
        'https://meet.google.com/abc',
      ),
      throwsA(
        isA<ApiException>()
            .having((error) => error.kind, 'kind', ApiErrorKind.validation)
            .having(
              (error) => error.message,
              'message',
              'Informe uma URL do Google Meet válida',
            ),
      ),
    );

    final malformedFixture = _fixture(
      responder: (_) async => http.Response('[]', 200),
    );
    addTearDown(malformedFixture.client.close);
    await malformedFixture.authController.initialize();

    await expectLater(
      malformedFixture.repository.updateMeetingLink(
        'ticket-1',
        'https://meet.google.com/abc',
      ),
      throwsFormatException,
    );
    expect(
      () => malformedFixture.repository.updateMeetingLink(
        ' ',
        'https://meet.google.com/abc',
      ),
      throwsArgumentError,
    );
  });
}
