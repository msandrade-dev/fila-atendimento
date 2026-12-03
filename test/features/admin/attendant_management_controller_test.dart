import 'dart:async';

import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/admin/data/attendant_management_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:flutter_test/flutter_test.dart';

AttendantModel _attendant(
  String id, {
  String name = 'Bruno',
  String email = 'bruno@example.com',
  bool isActive = true,
  AttendantRole role = AttendantRole.attendant,
}) =>
    AttendantModel(
      id: id,
      name: name,
      email: email,
      role: role,
      isActive: isActive,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

class _FakeRepository implements AttendantManagementRepository {
  Future<List<AttendantModel>> Function() findAllResult =
      () async => <AttendantModel>[];
  Future<AttendantModel> Function(String name, String email, String password)?
      createResult;
  Future<AttendantModel> Function(
    String id,
    String? name,
    String? email,
    bool? isActive,
  )? updateResult;
  final updates = <Map<String, Object?>>[];
  Future<void> Function(String id, String newPassword)? resetPasswordResult;
  final passwordResets = <String>[];

  @override
  Future<void> resetPassword(String id, String newPassword) {
    passwordResets.add(id);
    return resetPasswordResult!(id, newPassword);
  }

  @override
  Future<List<AttendantModel>> findAll() => findAllResult();

  @override
  Future<AttendantModel> create({
    required String name,
    required String email,
    required String password,
  }) =>
      createResult!(name, email, password);

  @override
  Future<AttendantModel> update(
    String id, {
    String? name,
    String? email,
    bool? isActive,
  }) {
    updates.add({
      'id': id,
      if (name != null) 'name': name,
      if (email != null) 'email': email,
      if (isActive != null) 'isActive': isActive,
    });
    return updateResult!(id, name, email, isActive);
  }
}

const _conflict = ApiException(
  kind: ApiErrorKind.conflict,
  statusCode: 409,
  message: 'Já existe funcionário com este e-mail',
);

void main() {
  test('carrega a equipe e apresenta erro seguro quando a API falha', () async {
    final repository = _FakeRepository()
      ..findAllResult = () async => [_attendant('1'), _attendant('2')];
    final controller = AttendantManagementController(repository: repository);

    await controller.load();
    expect(controller.attendants.value, hasLength(2));
    expect(controller.isLoading.value, isFalse);

    repository.findAllResult = () async => throw const ApiException(
          kind: ApiErrorKind.connection,
          message: 'detalhe técnico',
        );
    await controller.load();
    expect(
      controller.loadError.value,
      'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
    );
    expect(controller.attendants.value, hasLength(2));
  });

  test('cadastro com sucesso entra na lista e gera mensagem', () async {
    final repository = _FakeRepository()
      ..createResult = (name, email, password) async =>
          _attendant('2', name: name, email: email);
    final controller = AttendantManagementController(repository: repository);

    final error = await controller.create(
      name: 'Carla',
      email: 'carla@example.com',
      password: 'senha-de-teste-longa',
    );

    expect(error, isNull);
    expect(controller.attendants.value.single.name, 'Carla');
    expect(controller.actionMessage.value, 'Atendente Carla cadastrado.');
    expect(controller.isSaving.value, isFalse);
  });

  test('cadastro recusado devolve a mensagem do backend sem alterar a lista',
      () async {
    final repository = _FakeRepository()
      ..createResult = (_, __, ___) async => throw _conflict;
    final controller = AttendantManagementController(repository: repository);

    final error = await controller.create(
      name: 'Carla',
      email: 'carla@example.com',
      password: 'senha-de-teste-longa',
    );

    expect(error, 'Já existe funcionário com este e-mail');
    expect(controller.attendants.value, isEmpty);
    expect(controller.actionMessage.value, isNull);
    expect(controller.isSaving.value, isFalse);
  });

  test('edição envia somente o que mudou e ignora formulário inalterado',
      () async {
    final original = _attendant('1', name: 'Bruno', email: 'bruno@example.com');
    final repository = _FakeRepository()
      ..findAllResult = (() async => [original])
      ..updateResult = (id, name, email, isActive) async => _attendant(
            id,
            name: name ?? original.name,
            email: email ?? original.email,
          );
    final controller = AttendantManagementController(repository: repository);
    await controller.load();

    expect(
      await controller.updateDetails(
        original,
        name: ' Bruno ',
        email: 'BRUNO@example.com',
      ),
      isNull,
    );
    expect(repository.updates, isEmpty);

    await controller.updateDetails(
      original,
      name: 'Bruno Souza',
      email: 'bruno@example.com',
    );
    expect(repository.updates.single, {'id': '1', 'name': 'Bruno Souza'});
    expect(controller.attendants.value.single.name, 'Bruno Souza');
    expect(
      controller.actionMessage.value,
      'Dados de Bruno Souza atualizados.',
    );
  });

  test('desativar e reativar atualizam a situação e informam o resultado',
      () async {
    final original = _attendant('1');
    final repository = _FakeRepository()
      ..findAllResult = (() async => [original])
      ..updateResult =
          (id, _, __, isActive) async => _attendant(id, isActive: isActive!);
    final controller = AttendantManagementController(repository: repository);
    await controller.load();

    await controller.setActive(original, false);
    expect(controller.attendants.value.single.isActive, isFalse);
    expect(
      controller.actionMessage.value,
      'Bruno foi desativado e perdeu o acesso ao aplicativo.',
    );
    expect(controller.togglingAttendantId.value, isNull);

    await controller.setActive(controller.attendants.value.single, true);
    expect(controller.attendants.value.single.isActive, isTrue);
    expect(
      controller.actionMessage.value,
      'Bruno foi reativado e já pode entrar no aplicativo.',
    );
    expect(repository.updates, [
      {'id': '1', 'isActive': false},
      {'id': '1', 'isActive': true},
    ]);
  });

  test('falha ao desativar aparece em actionError', () async {
    final original = _attendant(
      '1',
      role: AttendantRole.admin,
    );
    final repository = _FakeRepository()
      ..findAllResult = (() async => [original])
      ..updateResult = (_, __, ___, ____) async => throw const ApiException(
            kind: ApiErrorKind.conflict,
            statusCode: 409,
            message: 'Não é possível desativar o último administrador ativo',
          );
    final controller = AttendantManagementController(repository: repository);
    await controller.load();

    await controller.setActive(original, false);

    expect(
      controller.actionError.value,
      'Não é possível desativar o último administrador ativo',
    );
    expect(controller.attendants.value.single.isActive, isTrue);
    expect(controller.togglingAttendantId.value, isNull);
  });

  test('permissão negada e sessão rejeitada não expõem detalhes', () async {
    final repository = _FakeRepository()
      ..createResult = (_, __, ___) async => throw const ApiException(
            kind: ApiErrorKind.authorization,
            statusCode: 403,
            message: 'Permissão insuficiente',
          );
    final controller = AttendantManagementController(repository: repository);

    expect(
      await controller.create(
        name: 'Carla',
        email: 'carla@example.com',
        password: 'senha-de-teste-longa',
      ),
      'Somente administradores podem gerenciar atendentes.',
    );

    repository.createResult = (_, __, ___) async => throw const ApiException(
          kind: ApiErrorKind.authentication,
          statusCode: 401,
          message: 'Autenticação inválida',
        );
    expect(
      await controller.create(
        name: 'Carla',
        email: 'carla@example.com',
        password: 'senha-de-teste-longa',
      ),
      isNull,
    );
    expect(controller.actionMessage.value, isNull);
  });

  test('bloqueia nova gravação durante outra e limpa dados da sessão',
      () async {
    final response = Completer<AttendantModel>();
    final repository = _FakeRepository()
      ..createResult = (_, __, ___) => response.future;
    final controller = AttendantManagementController(repository: repository);

    final first = controller.create(
      name: 'Carla',
      email: 'carla@example.com',
      password: 'senha-de-teste-longa',
    );
    expect(controller.isSaving.value, isTrue);
    expect(
      await controller.create(
        name: 'Davi',
        email: 'davi@example.com',
        password: 'senha-de-teste-longa',
      ),
      'Aguarde a conclusão da operação em andamento.',
    );

    controller.clearSessionData();
    response.complete(_attendant('2', name: 'Carla'));
    await first;

    expect(controller.attendants.value, isEmpty);
    expect(controller.actionMessage.value, isNull);
    expect(controller.isSaving.value, isFalse);
  });

  group('redefinição de senha', () {
    test('redefine e orienta o administrador', () async {
      final repository = _FakeRepository()
        ..resetPasswordResult = (_, __) async {};
      final controller = AttendantManagementController(repository: repository);

      final error = await controller.resetPassword(
        _attendant('2'),
        'senha provisória 2026',
      );

      expect(error, isNull);
      expect(repository.passwordResets, ['2']);
      expect(
        controller.actionMessage.value,
        'Senha de Bruno redefinida. Informe a nova senha pessoalmente '
        'e recomende que Bruno a troque em "Alterar minha senha".',
      );
      expect(controller.isSaving.value, isFalse);
    });

    test('erro do backend volta para o diálogo', () async {
      final repository = _FakeRepository()
        ..resetPasswordResult = (_, __) async => throw const ApiException(
              kind: ApiErrorKind.validation,
              statusCode: 400,
              message: 'A senha deve ter entre 12 e 128 caracteres',
            );
      final controller = AttendantManagementController(repository: repository);

      final error = await controller.resetPassword(
        _attendant('2'),
        'senha provisória 2026',
      );

      expect(error, 'A senha deve ter entre 12 e 128 caracteres');
      expect(controller.actionMessage.value, isNull);
      expect(controller.isSaving.value, isFalse);
    });
  });
}
