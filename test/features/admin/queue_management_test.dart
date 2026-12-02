import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/admin/data/queue_management_repository.dart';
import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _token = 'token-admin-filas-falso';
const _queueId = '66666666-6666-4666-8666-666666666666';

Map<String, dynamic> _queueJson({
  String id = _queueId,
  String name = 'Recepção',
  String? description = 'Atendimento geral',
  String status = 'ACTIVE',
}) =>
    {
      'id': id,
      'name': name,
      'description': description,
      'status': status,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

class _MemoryTokenStorage implements AttendantTokenStorage {
  String? token = _token;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

class _Fixture {
  _Fixture(this.client, this.requests, this.controller, this.repository);

  final MockClient client;
  final List<http.Request> requests;
  final QueueManagementController controller;
  final QueueManagementRepository repository;
}

Future<_Fixture> _fixture(
  Future<http.Response> Function(http.Request request) responder,
) async {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    if (request.url.path == '/auth/me') {
      return http.Response(
        jsonEncode({
          'id': '11111111-1111-4111-8111-111111111111',
          'name': 'Ana Admin',
          'email': 'ana@example.com',
          'role': 'ADMIN',
          'isActive': true,
          'createdAt': '2026-12-01T10:00:00.000Z',
          'updatedAt': '2026-12-01T10:00:00.000Z',
        }),
        200,
      );
    }
    requests.add(request);
    return responder(request);
  });
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000'),
    client: client,
  );
  final authController = AuthController(
    authRepository: AuthRepository(apiClient),
    tokenStorage: _MemoryTokenStorage(),
  );
  await authController.initialize();
  final repository = QueueManagementRepository(
    apiClient: apiClient,
    authController: authController,
  );
  return _Fixture(
    client,
    requests,
    QueueManagementController(
      queueRepository: QueueRepository(apiClient),
      managementRepository: repository,
    ),
    repository,
  );
}

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('repositório', () {
    test('cria fila com sessão do administrador e descrição opcional',
        () async {
      final fixture = await _fixture((_) async => _json(_queueJson(), 201));
      addTearDown(fixture.client.close);

      await fixture.repository.create(name: ' Recepção ', description: '  ');

      final request = fixture.requests.last;
      expect(request.method, 'POST');
      expect(request.url.path, '/queues');
      expect(request.headers['authorization'], 'Bearer $_token');
      expect(
          jsonDecode(request.body), {'name': 'Recepção', 'description': null});
    });

    test('atualiza somente campos informados e exclui pelo id', () async {
      final fixture = await _fixture((request) async {
        if (request.method == 'DELETE') {
          return http.Response('', 204);
        }
        return _json(_queueJson(status: 'INACTIVE'));
      });
      addTearDown(fixture.client.close);

      await fixture.repository.update(_queueId, status: QueueStatus.inactive);
      expect(fixture.requests.last.method, 'PATCH');
      expect(fixture.requests.last.url.path, '/queues/$_queueId');
      expect(jsonDecode(fixture.requests.last.body), {'status': 'INACTIVE'});

      await fixture.repository.update(_queueId, clearDescription: true);
      expect(jsonDecode(fixture.requests.last.body), {'description': null});

      await fixture.repository.update(_queueId, name: ' Caixa ');
      expect(jsonDecode(fixture.requests.last.body), {'name': 'Caixa'});

      await fixture.repository.delete(_queueId);
      expect(fixture.requests.last.method, 'DELETE');
      expect(fixture.requests.last.url.path, '/queues/$_queueId');
      expect(fixture.requests.last.headers['authorization'], 'Bearer $_token');

      expect(() => fixture.repository.update(_queueId), throwsArgumentError);
      expect(() => fixture.repository.delete(' '), throwsArgumentError);
    });
  });

  group('controller', () {
    test('carrega todas as filas, inclusive inativas', () async {
      final fixture = await _fixture(
        (_) async => _json([
          _queueJson(),
          _queueJson(id: '2', name: 'Arquivo', status: 'INACTIVE'),
        ]),
      );
      addTearDown(fixture.client.close);

      await fixture.controller.load();

      expect(fixture.controller.queues.value, hasLength(2));
      expect(
        fixture.controller.queues.value.last.status,
        QueueStatus.inactive,
      );
    });

    test('edição sem mudanças não envia requisição', () async {
      final fixture = await _fixture((_) async => _json([_queueJson()]));
      addTearDown(fixture.client.close);
      await fixture.controller.load();
      final queue = fixture.controller.queues.value.single;

      final error = await fixture.controller.updateDetails(
        queue,
        name: ' Recepção ',
        description: 'Atendimento geral ',
      );

      expect(error, isNull);
      expect(fixture.requests.map((r) => r.method), ['GET']);
    });

    test('conflito na exclusão sugere desativar e mantém a fila', () async {
      final fixture = await _fixture((request) async {
        if (request.method == 'DELETE') {
          return _json({
            'error': {
              'code': 'QUEUE_CONFLICT',
              'message': 'A fila não pode ser excluída porque possui tickets',
            },
          }, 409);
        }
        return _json([_queueJson()]);
      });
      addTearDown(fixture.client.close);
      await fixture.controller.load();

      final error = await fixture.controller.delete(
        fixture.controller.queues.value.single,
      );

      expect(
        error,
        'A fila não pode ser excluída porque possui tickets. Para encerrar a fila sem perder o histórico, desative-a.',
      );
      expect(fixture.controller.queues.value, hasLength(1));
      expect(fixture.controller.isSaving.value, isFalse);
    });

    test('fila removida por outra pessoa recarrega a lista', () async {
      var listCalls = 0;
      final fixture = await _fixture((request) async {
        if (request.method == 'GET') {
          listCalls++;
          return _json(listCalls == 1 ? [_queueJson()] : <Object>[]);
        }
        return _json({
          'error': {
            'code': 'QUEUE_NOT_FOUND',
            'message': 'Fila não encontrada'
          },
        }, 404);
      });
      addTearDown(fixture.client.close);
      await fixture.controller.load();

      await fixture.controller.setActive(
        fixture.controller.queues.value.single,
        false,
      );

      expect(fixture.controller.actionError.value, 'Fila não encontrada');
      expect(fixture.controller.queues.value, isEmpty);
      expect(fixture.controller.togglingQueueId.value, isNull);
    });

    test('falha de conexão ao carregar usa mensagem segura', () async {
      final fixture = await _fixture(
        (_) async => throw http.ClientException('sem rede'),
      );
      addTearDown(fixture.client.close);

      await fixture.controller.load();

      expect(
        fixture.controller.loadError.value,
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      );
    });

    test('permissão negada no futuro backend protegido tem mensagem clara',
        () async {
      final fixture = await _fixture((request) async {
        if (request.method == 'POST') {
          return _json({
            'error': {'code': 'FORBIDDEN', 'message': 'Permissão insuficiente'},
          }, 403);
        }
        return _json(<Object>[]);
      });
      addTearDown(fixture.client.close);

      final error = await fixture.controller.create(name: 'Caixa');

      expect(error, 'Somente administradores podem gerenciar filas.');
    });
  });
}
