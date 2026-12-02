import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/admin/data/attendant_management_repository.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _adminToken = 'token-admin-falso';
const _attendantId = '44444444-4444-4444-8444-444444444444';

Map<String, dynamic> _attendantJson({
  String id = _attendantId,
  String name = 'Bruno Atendente',
  String email = 'bruno@example.com',
  String role = 'ATTENDANT',
  bool isActive = true,
}) =>
    {
      'id': id,
      'name': name,
      'email': email,
      'role': role,
      'isActive': isActive,
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };

class _MemoryTokenStorage implements AttendantTokenStorage {
  _MemoryTokenStorage(this.token);

  String? token;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

class _Fixture {
  _Fixture(this.client, this.requests, this.authController, this.repository);

  final MockClient client;
  final List<http.Request> requests;
  final AuthController authController;
  final AttendantManagementRepository repository;
}

Future<_Fixture> _fixture(
  Future<http.Response> Function(http.Request request) responder,
) async {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    if (request.url.path == '/auth/me') {
      return http.Response(
        jsonEncode(_attendantJson(
          id: '11111111-1111-4111-8111-111111111111',
          role: 'ADMIN',
        )),
        200,
      );
    }
    return responder(request);
  });
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000'),
    client: client,
  );
  final authController = AuthController(
    authRepository: AuthRepository(apiClient),
    tokenStorage: _MemoryTokenStorage(_adminToken),
  );
  await authController.initialize();
  return _Fixture(
    client,
    requests,
    authController,
    AttendantManagementRepository(
      apiClient: apiClient,
      authController: authController,
    ),
  );
}

void main() {
  test('lista atendentes com GET autenticado', () async {
    final fixture = await _fixture(
      (_) async => http.Response(jsonEncode([_attendantJson()]), 200),
    );
    addTearDown(fixture.client.close);

    final attendants = await fixture.repository.findAll();

    final request = fixture.requests.last;
    expect(request.method, 'GET');
    expect(request.url.path, '/attendants');
    expect(request.headers['authorization'], 'Bearer $_adminToken');
    expect(attendants.single.name, 'Bruno Atendente');
    expect(attendants.single.role, AttendantRole.attendant);
  });

  test('cadastra sempre com papel ATTENDANT e dados aparados', () async {
    final fixture = await _fixture(
      (_) async => http.Response(jsonEncode(_attendantJson()), 201),
    );
    addTearDown(fixture.client.close);

    final created = await fixture.repository.create(
      name: '  Bruno Atendente ',
      email: ' bruno@example.com ',
      password: 'senha-de-teste-longa',
    );

    final request = fixture.requests.last;
    expect(request.method, 'POST');
    expect(request.url.path, '/attendants');
    expect(request.headers['authorization'], 'Bearer $_adminToken');
    expect(jsonDecode(request.body), {
      'name': 'Bruno Atendente',
      'email': 'bruno@example.com',
      'password': 'senha-de-teste-longa',
      'role': 'ATTENDANT',
    });
    expect(created.id, _attendantId);
  });

  test('atualiza somente os campos informados', () async {
    final fixture = await _fixture(
      (_) async =>
          http.Response(jsonEncode(_attendantJson(isActive: false)), 200),
    );
    addTearDown(fixture.client.close);

    await fixture.repository.update(_attendantId, isActive: false);
    expect(fixture.requests.last.method, 'PATCH');
    expect(fixture.requests.last.url.path, '/attendants/$_attendantId');
    expect(jsonDecode(fixture.requests.last.body), {'isActive': false});

    await fixture.repository.update(_attendantId, name: ' Bruno ');
    expect(jsonDecode(fixture.requests.last.body), {'name': 'Bruno'});

    expect(
      () => fixture.repository.update(_attendantId),
      throwsArgumentError,
    );
    expect(
      () => fixture.repository.update(' ', name: 'Bruno'),
      throwsArgumentError,
    );
  });

  test('propaga conflito do backend e rejeita respostas inválidas', () async {
    final conflict = await _fixture(
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'code': 'ATTENDANT_CONFLICT',
            'message': 'Já existe funcionário com este e-mail',
          },
        }),
        409,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    addTearDown(conflict.client.close);

    await expectLater(
      conflict.repository.create(
        name: 'Bruno',
        email: 'bruno@example.com',
        password: 'senha-de-teste-longa',
      ),
      throwsA(
        isA<ApiException>()
            .having((error) => error.kind, 'kind', ApiErrorKind.conflict)
            .having(
              (error) => error.message,
              'message',
              'Já existe funcionário com este e-mail',
            ),
      ),
    );

    final malformed = await _fixture(
      (_) async => http.Response('{"attendants":[]}', 200),
    );
    addTearDown(malformed.client.close);
    await expectLater(malformed.repository.findAll(), throwsFormatException);
  });
}
