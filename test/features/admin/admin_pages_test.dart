import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/admin/data/attendant_management_repository.dart';
import 'package:fila_atendimento/features/admin/data/queue_management_repository.dart';
import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/queue/data/client_token_storage.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _token = 'token-admin-widget-falso';
const _adminId = '11111111-1111-4111-8111-111111111111';
const _attendantId = '22222222-2222-4222-8222-222222222222';
const _queueId = '66666666-6666-4666-8666-666666666666';
const _emptyQueueId = '77777777-7777-4777-8777-777777777777';

class _StoredQueue {
  _StoredQueue(
    this.id,
    this.name,
    this.description,
    this.status, {
    this.hasTickets = false,
  });

  final String id;
  String name;
  String? description;
  String status;
  final bool hasTickets;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'status': status,
        'createdAt': '2026-12-01T10:00:00.000Z',
        'updatedAt': '2026-12-01T10:00:00.000Z',
      };
}

Map<String, dynamic> _json(_StoredAttendant attendant) => {
      'id': attendant.id,
      'name': attendant.name,
      'email': attendant.email,
      'role': attendant.role,
      'isActive': attendant.isActive,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

class _StoredAttendant {
  _StoredAttendant(this.id, this.name, this.email, this.role, this.isActive);

  final String id;
  String name;
  String email;
  final String role;
  bool isActive;
}

/// Simula as regras do backend para a gestão de funcionários.
class _FakeAdminBackend {
  _FakeAdminBackend({String sessionRole = 'ADMIN'})
      : attendants = [
          _StoredAttendant(
              _adminId, 'Ana Admin', 'ana@example.com', sessionRole, true),
          _StoredAttendant(
              _attendantId, 'Bruno', 'bruno@example.com', 'ATTENDANT', true),
        ];

  final List<_StoredAttendant> attendants;
  final requests = <String>[];
  final passwordBodies = <Map<String, dynamic>>[];
  bool rejectSession = false;
  final queues = <_StoredQueue>[
    _StoredQueue(_queueId, 'Recepção', 'Atendimento geral', 'ACTIVE',
        hasTickets: true),
    _StoredQueue(_emptyQueueId, 'Triagem', null, 'ACTIVE'),
  ];

  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    if (path == '/auth/me') {
      return http.Response(jsonEncode(_json(attendants.first)), 200);
    }
    requests.add('${request.method} $path');
    if (rejectSession) {
      return _error(401, 'UNAUTHORIZED', 'Autenticação inválida');
    }
    if (request.method == 'POST' && path == '/auth/password') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      passwordBodies.add(body);
      if (body['currentPassword'] != 'senha atual correta') {
        return _error(400, 'VALIDATION_ERROR', 'Senha atual incorreta');
      }
      return http.Response('', 204);
    }
    final passwordMatch =
        RegExp(r'^/attendants/([^/]+)/password$').firstMatch(path);
    if (request.method == 'PUT' && passwordMatch != null) {
      passwordBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (passwordMatch[1] == _adminId) {
        return _error(
          400,
          'VALIDATION_ERROR',
          'Para trocar a sua própria senha, use "Alterar minha senha"',
        );
      }
      return http.Response('', 204);
    }
    if (request.method == 'GET' && path == '/attendants') {
      return _ok(attendants.map(_json).toList());
    }
    if (request.method == 'POST' && path == '/attendants') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (attendants.any((item) => item.email == body['email'])) {
        return _error(
          409,
          'ATTENDANT_CONFLICT',
          'Já existe funcionário com este e-mail',
        );
      }
      final created = _StoredAttendant(
        '33333333-3333-4333-8333-33333333333${attendants.length}',
        body['name'] as String,
        body['email'] as String,
        body['role'] as String,
        true,
      );
      attendants.add(created);
      return _ok(_json(created), 201);
    }
    final match = RegExp(r'^/attendants/(.+)$').firstMatch(path);
    if (request.method == 'PATCH' && match != null) {
      final target = attendants.firstWhere((item) => item.id == match[1]);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['isActive'] == false && target.role == 'ADMIN') {
        return _error(
          409,
          'ATTENDANT_CONFLICT',
          'Não é possível desativar o último administrador ativo',
        );
      }
      target
        ..name = body['name'] as String? ?? target.name
        ..email = body['email'] as String? ?? target.email
        ..isActive = body['isActive'] as bool? ?? target.isActive;
      return _ok(_json(target));
    }
    if (request.method == 'GET' && path == '/queues') {
      return _ok(queues.map((queue) => queue.toJson()).toList());
    }
    if (request.method == 'POST' && path == '/queues') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final created = _StoredQueue(
        '55555555-5555-4555-8555-55555555555${queues.length}',
        body['name'] as String,
        body['description'] as String?,
        'ACTIVE',
      );
      queues.add(created);
      return _ok(created.toJson(), 201);
    }
    final queueMatch = RegExp(r'^/queues/([^/]+)$').firstMatch(path);
    if (queueMatch != null) {
      final target =
          queues.where((queue) => queue.id == queueMatch[1]).firstOrNull;
      if (target == null) {
        return _error(404, 'QUEUE_NOT_FOUND', 'Fila não encontrada');
      }
      if (request.method == 'DELETE') {
        if (target.hasTickets) {
          return _error(
            409,
            'QUEUE_CONFLICT',
            'A fila não pode ser excluída porque possui tickets',
          );
        }
        queues.remove(target);
        return http.Response('', 204);
      }
      if (request.method == 'PATCH') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        target
          ..name = body['name'] as String? ?? target.name
          ..status = body['status'] as String? ?? target.status;
        if (body.containsKey('description')) {
          target.description = body['description'] as String?;
        }
        return _ok(target.toJson());
      }
    }
    return http.Response('{}', 404);
  }

  http.Response _ok(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  http.Response _error(int status, String code, String message) =>
      http.Response(
        jsonEncode({
          'error': {'code': code, 'message': message},
        }),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
}

class _MemoryTokenStorage implements AttendantTokenStorage {
  String? token = _token;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

class _EmptyClientTokenStorage implements ClientTokenStorage {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> saveToken(String value) async {}

  @override
  Future<void> deleteToken() async {}
}

Widget _app(_FakeAdminBackend backend, MockClient client) {
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000'),
    client: client,
  );
  final authController = AuthController(
    authRepository: AuthRepository(apiClient),
    tokenStorage: _MemoryTokenStorage(),
  );
  return FilaAtendimentoApp(
    controller: QueueController(
      queueRepository: QueueRepository(apiClient),
      ticketRepository: TicketRepository(apiClient),
      tokenStorage: _EmptyClientTokenStorage(),
    ),
    authController: authController,
    operationsController: OperationsController(
      queueRepository: QueueRepository(apiClient),
      ticketRepository: OperationalTicketRepository(
        apiClient: apiClient,
        authController: authController,
      ),
    ),
    attendantManagementController: AttendantManagementController(
      repository: AttendantManagementRepository(
        apiClient: apiClient,
        authController: authController,
      ),
    ),
    queueManagementController: QueueManagementController(
      queueRepository: QueueRepository(apiClient),
      managementRepository: QueueManagementRepository(
        apiClient: apiClient,
        authController: authController,
      ),
    ),
  );
}

Future<_FakeAdminBackend> _openAttendantArea(
  WidgetTester tester, {
  String sessionRole = 'ADMIN',
}) async {
  final backend = _FakeAdminBackend(sessionRole: sessionRole);
  final client = MockClient(backend.respond);
  addTearDown(client.close);
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_app(backend, client));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open-attendant-area-button')));
  await tester.pumpAndSettle();
  return backend;
}

Future<_FakeAdminBackend> _openAttendants(WidgetTester tester) async {
  final backend = await _openAttendantArea(tester);
  await tester.tap(find.byKey(const Key('open-admin-area-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open-attendants-management-button')));
  await tester.pumpAndSettle();
  return backend;
}

Future<void> _fillForm(
  WidgetTester tester, {
  String? name,
  String? email,
  String? password,
  String? confirmation,
}) async {
  if (name != null) {
    await tester.enterText(find.byKey(const Key('attendant-name-field')), name);
  }
  if (email != null) {
    await tester.enterText(
      find.byKey(const Key('attendant-form-email-field')),
      email,
    );
  }
  if (password != null) {
    await tester.enterText(
      find.byKey(const Key('attendant-form-password-field')),
      password,
    );
  }
  if (confirmation != null) {
    await tester.enterText(
      find.byKey(const Key('attendant-form-confirmation-field')),
      confirmation,
    );
  }
}

Future<void> _submitForm(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('confirm-attendant-form-button')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('somente ADMIN vê a área do administrador', (tester) async {
    await _openAttendantArea(tester, sessionRole: 'ATTENDANT');

    expect(
        find.byKey(const Key('open-operations-page-button')), findsOneWidget);
    expect(find.byKey(const Key('open-admin-area-button')), findsNothing);
  });

  testWidgets('menu do administrador mostra Atendentes e Filas',
      (tester) async {
    await _openAttendantArea(tester);

    await tester.tap(find.byKey(const Key('open-admin-area-button')));
    await tester.pumpAndSettle();

    expect(find.text('Área do administrador'), findsOneWidget);
    expect(find.text('Atendentes'), findsOneWidget);
    expect(find.text('Filas'), findsOneWidget);
    expect(find.text('Em breve'), findsNothing);
    final queuesEntry = tester.widget<ListTile>(
      find.descendant(
        of: find.byKey(const Key('admin-queues-entry')),
        matching: find.byType(ListTile),
      ),
    );
    expect(queuesEntry.enabled, isTrue);
  });

  testWidgets('lista a equipe com papel, situação e a própria conta protegida',
      (tester) async {
    final backend = await _openAttendants(tester);

    expect(backend.requests, ['GET /attendants']);
    expect(find.text('Ana Admin (você)'), findsOneWidget);
    expect(find.text('Bruno'), findsOneWidget);
    expect(find.text('Administrador'), findsOneWidget);
    expect(find.text('Atendente'), findsOneWidget);
    expect(find.byKey(const Key('attendant-status-active')), findsNWidgets(2));

    final ownSwitch = tester.widget<Switch>(
      find.byKey(const Key('toggle-attendant-$_adminId')),
    );
    final otherSwitch = tester.widget<Switch>(
      find.byKey(const Key('toggle-attendant-$_attendantId')),
    );
    expect(ownSwitch.onChanged, isNull);
    expect(otherSwitch.onChanged, isNotNull);
  });

  testWidgets('cadastro valida campos e mantém o diálogo aberto em conflito',
      (tester) async {
    final backend = await _openAttendants(tester);

    await tester.tap(find.byKey(const Key('new-attendant-button')));
    await tester.pumpAndSettle();
    expect(find.text('Novo atendente'), findsWidgets);

    await _submitForm(tester);
    expect(find.text('Informe o nome.'), findsOneWidget);
    expect(find.text('Informe o e-mail.'), findsOneWidget);
    expect(
      find.text('A senha deve ter entre 12 e 128 caracteres.'),
      findsOneWidget,
    );

    await _fillForm(
      tester,
      name: 'Carla',
      email: 'bruno@example.com',
      password: 'senha-de-teste-longa',
      confirmation: 'outra-senha-diferente',
    );
    await _submitForm(tester);
    expect(find.text('As senhas não conferem.'), findsOneWidget);
    expect(backend.requests, ['GET /attendants']);

    await _fillForm(tester, confirmation: 'senha-de-teste-longa');
    await _submitForm(tester);

    expect(find.byKey(const Key('attendant-form-error')), findsOneWidget);
    expect(find.text('Já existe funcionário com este e-mail'), findsOneWidget);
    expect(find.byKey(const Key('attendant-name-field')), findsOneWidget);

    await _fillForm(tester, email: 'carla@example.com');
    await _submitForm(tester);

    expect(find.byKey(const Key('attendant-name-field')), findsNothing);
    expect(find.text('Atendente Carla cadastrado.'), findsOneWidget);
    expect(find.text('Carla'), findsOneWidget);
    expect(backend.attendants.last.role, 'ATTENDANT');
    expect(
        backend.requests.where((r) => r == 'POST /attendants'), hasLength(2));
  });

  testWidgets('edita nome e e-mail de um atendente', (tester) async {
    final backend = await _openAttendants(tester);

    await tester.tap(find.byKey(const Key('edit-attendant-$_attendantId')));
    await tester.pumpAndSettle();
    expect(find.text('Editar dados'), findsWidgets);
    expect(
        find.byKey(const Key('attendant-form-password-field')), findsNothing);

    await _fillForm(tester, name: 'Bruno Souza');
    await _submitForm(tester);

    expect(backend.attendants[1].name, 'Bruno Souza');
    expect(backend.attendants[1].email, 'bruno@example.com');
    expect(find.text('Bruno Souza'), findsOneWidget);
    expect(find.text('Dados de Bruno Souza atualizados.'), findsOneWidget);
  });

  testWidgets('desativa com confirmação e reativa sem confirmação',
      (tester) async {
    final backend = await _openAttendants(tester);
    final toggle = find.byKey(const Key('toggle-attendant-$_attendantId'));

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Desativar atendente?'), findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    expect(backend.attendants[1].isActive, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('confirm-deactivate-attendant-button')),
    );
    await tester.pumpAndSettle();

    expect(backend.attendants[1].isActive, isFalse);
    expect(find.byKey(const Key('attendant-status-inactive')), findsOneWidget);
    expect(
      find.text('Bruno foi desativado e perdeu o acesso ao aplicativo.'),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Desativar atendente?'), findsNothing);
    expect(backend.attendants[1].isActive, isTrue);
  });

  testWidgets('sessão rejeitada volta ao formulário de acesso', (tester) async {
    final backend = await _openAttendantArea(tester);
    await tester.tap(find.byKey(const Key('open-admin-area-button')));
    await tester.pumpAndSettle();
    backend.rejectSession = true;

    await tester
        .tap(find.byKey(const Key('open-attendants-management-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attendants-content')), findsNothing);
    expect(find.byKey(const Key('admin-content')), findsNothing);
    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);
  });

  group('gestão de filas', () {
    Future<_FakeAdminBackend> openQueues(WidgetTester tester) async {
      final backend = await _openAttendantArea(tester);
      await tester.tap(find.byKey(const Key('open-admin-area-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-queues-entry')));
      await tester.pumpAndSettle();
      return backend;
    }

    Future<void> submitQueueForm(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('confirm-queue-form-button')));
      await tester.pumpAndSettle();
    }

    testWidgets('lista filas com descrição e situação', (tester) async {
      final backend = await openQueues(tester);

      expect(backend.requests, contains('GET /queues'));
      expect(find.text('Recepção'), findsOneWidget);
      expect(find.text('Atendimento geral'), findsOneWidget);
      expect(find.text('Triagem'), findsOneWidget);
      expect(
        find.byKey(const Key('managed-queue-status-active')),
        findsNWidgets(2),
      );
    });

    testWidgets('cria fila ativa com validação do nome', (tester) async {
      final backend = await openQueues(tester);

      await tester.tap(find.byKey(const Key('new-queue-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('queue-name-field')), '   ');
      await submitQueueForm(tester);
      expect(find.text('Informe o nome da fila.'), findsOneWidget);
      expect(backend.requests.where((r) => r == 'POST /queues'), isEmpty);

      await tester.enterText(
        find.byKey(const Key('queue-name-field')),
        ' Caixa ',
      );
      await tester.enterText(
        find.byKey(const Key('queue-description-field')),
        'Pagamentos',
      );
      await submitQueueForm(tester);

      expect(find.byKey(const Key('queue-name-field')), findsNothing);
      expect(backend.queues.last.name, 'Caixa');
      expect(backend.queues.last.description, 'Pagamentos');
      expect(find.text('Caixa'), findsOneWidget);
      expect(
        find.text('Fila Caixa criada e ativa para os clientes.'),
        findsOneWidget,
      );
    });

    testWidgets('edita nome e remove a descrição', (tester) async {
      final backend = await openQueues(tester);

      await tester.tap(find.byKey(const Key('edit-queue-$_queueId')));
      await tester.pumpAndSettle();
      expect(find.text('Editar fila'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('queue-name-field')),
        'Recepção principal',
      );
      await tester.enterText(
        find.byKey(const Key('queue-description-field')),
        '',
      );
      await submitQueueForm(tester);

      expect(backend.queues.first.name, 'Recepção principal');
      expect(backend.queues.first.description, isNull);
      expect(find.text('Atendimento geral'), findsNothing);
      expect(find.text('Fila Recepção principal atualizada.'), findsOneWidget);
    });

    testWidgets('desativa com confirmação e reativa', (tester) async {
      final backend = await openQueues(tester);
      final toggle = find.byKey(const Key('toggle-queue-$_queueId'));

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Desativar fila?'), findsOneWidget);
      await tester
          .tap(find.byKey(const Key('confirm-deactivate-queue-button')));
      await tester.pumpAndSettle();

      expect(backend.queues.first.status, 'INACTIVE');
      expect(
        find.byKey(const Key('managed-queue-status-inactive')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Fila Recepção desativada: novos clientes não podem entrar.',
        ),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Desativar fila?'), findsNothing);
      expect(backend.queues.first.status, 'ACTIVE');
    });

    testWidgets('exclusão de fila com tickets mostra orientação no diálogo',
        (tester) async {
      final backend = await openQueues(tester);

      await tester.tap(find.byKey(const Key('edit-queue-$_queueId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-queue-button')));
      await tester.pumpAndSettle();
      expect(find.text('Excluir fila?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-delete-queue-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('queue-form-error')), findsOneWidget);
      expect(
        find.text(
          'A fila não pode ser excluída porque possui tickets. Para encerrar a fila sem perder o histórico, desative-a.',
        ),
        findsOneWidget,
      );
      expect(backend.queues, hasLength(2));
    });

    testWidgets('exclui fila sem tickets após confirmação', (tester) async {
      final backend = await openQueues(tester);

      await tester.tap(find.byKey(const Key('edit-queue-$_emptyQueueId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-queue-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Voltar').last);
      await tester.pumpAndSettle();
      expect(backend.queues, hasLength(2));

      await tester.tap(find.byKey(const Key('delete-queue-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-delete-queue-button')));
      await tester.pumpAndSettle();

      expect(backend.queues.map((queue) => queue.id), [_queueId]);
      expect(find.byKey(const Key('queue-name-field')), findsNothing);
      expect(find.text('Triagem'), findsNothing);
      expect(find.text('Fila Triagem excluída.'), findsOneWidget);
    });
  });

  group('senhas', () {
    Future<void> fillPasswordForm(
      WidgetTester tester, {
      String? current,
      String? newPassword,
      String? confirmation,
    }) async {
      if (current != null) {
        await tester.enterText(
          find.byKey(const Key('current-password-field')),
          current,
        );
      }
      if (newPassword != null) {
        await tester.enterText(
          find.byKey(const Key('new-password-field')),
          newPassword,
        );
      }
      if (confirmation != null) {
        await tester.enterText(
          find.byKey(const Key('new-password-confirmation-field')),
          confirmation,
        );
      }
      await tester.tap(find.byKey(const Key('confirm-password-form-button')));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'atendente troca a própria senha com validação e erro no diálogo',
        (tester) async {
      final backend =
          await _openAttendantArea(tester, sessionRole: 'ATTENDANT');

      await tester.tap(find.byKey(const Key('open-change-password-button')));
      await tester.pumpAndSettle();
      expect(find.text('Alterar minha senha'), findsWidgets);

      await fillPasswordForm(tester);
      expect(find.text('Informe a senha atual.'), findsOneWidget);
      expect(
        find.text('A senha deve ter entre 12 e 128 caracteres.'),
        findsOneWidget,
      );

      await fillPasswordForm(
        tester,
        current: 'senha atual correta',
        newPassword: 'senha atual correta',
        confirmation: 'senha atual correta',
      );
      expect(
        find.text('A nova senha deve ser diferente da atual.'),
        findsOneWidget,
      );

      await fillPasswordForm(
        tester,
        current: 'senha atual correta',
        newPassword: 'nova senha bem forte',
        confirmation: 'outra senha qualquer',
      );
      expect(find.text('As senhas não conferem.'), findsOneWidget);
      expect(backend.passwordBodies, isEmpty);

      await fillPasswordForm(
        tester,
        current: 'senha errada qualquer',
        confirmation: 'nova senha bem forte',
      );
      expect(find.byKey(const Key('password-form-error')), findsOneWidget);
      expect(find.text('Senha atual incorreta'), findsOneWidget);
      expect(find.byKey(const Key('new-password-field')), findsOneWidget);

      await fillPasswordForm(tester, current: 'senha atual correta');

      expect(find.byKey(const Key('new-password-field')), findsNothing);
      expect(find.byKey(const Key('change-password-success')), findsOneWidget);
      expect(
        find.byKey(const Key('attendant-access-authenticated')),
        findsOneWidget,
      );
      expect(backend.passwordBodies.last, {
        'currentPassword': 'senha atual correta',
        'newPassword': 'nova senha bem forte',
      });
    });

    testWidgets('admin redefine a senha de outro atendente, não a própria',
        (tester) async {
      final backend = await _openAttendants(tester);

      expect(
        find.byKey(const Key('reset-password-$_adminId')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('reset-password-$_attendantId')));
      await tester.pumpAndSettle();
      expect(find.text('Redefinir senha'), findsOneWidget);
      expect(find.byKey(const Key('current-password-field')), findsNothing);

      await fillPasswordForm(
        tester,
        newPassword: 'senha provisória 2026',
        confirmation: 'senha provisória 2026',
      );

      expect(find.byKey(const Key('new-password-field')), findsNothing);
      expect(backend.requests.last, 'PUT /attendants/$_attendantId/password');
      expect(backend.passwordBodies.last, {
        'newPassword': 'senha provisória 2026',
      });
      expect(
        find.text(
          'Senha de Bruno redefinida. Informe a nova senha pessoalmente '
          'e recomende que Bruno a troque em "Alterar minha senha".',
        ),
        findsOneWidget,
      );
    });

    testWidgets('lista de atendentes cabe em tela de celular estreita',
        (tester) async {
      await _openAttendants(tester);
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('reset-password-$_attendantId')),
        findsOneWidget,
      );
    });
  });
}
