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
}
