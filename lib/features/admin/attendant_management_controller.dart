import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/admin/data/attendant_management_repository.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:signals/signals.dart';

class AttendantManagementController {
  AttendantManagementController({
    required AttendantManagementRepository repository,
  }) : _repository = repository;

  final AttendantManagementRepository _repository;

  final attendants = signal<List<AttendantModel>>([]);
  final isLoading = signal(false);
  final loadError = signal<String?>(null);

  /// Indica uma gravação em andamento; as demais ações ficam bloqueadas.
  final isSaving = signal(false);

  /// Funcionário cuja situação (ativo/inativo) está sendo alterada.
  final togglingAttendantId = signal<String?>(null);
  final actionMessage = signal<String?>(null);
  final actionError = signal<String?>(null);

  Future<void>? _load;
  int _generation = 0;

  Future<void> load() {
    final pending = _load;
    if (pending != null) {
      return pending;
    }

    final generation = _generation;
    late final Future<void> operation;
    operation = _fetch(generation).whenComplete(() {
      if (identical(_load, operation)) {
        _load = null;
      }
    });
    _load = operation;
    return operation;
  }

  Future<void> _fetch(int generation) async {
    isLoading.value = true;
    loadError.value = null;
    try {
      final result = await _repository.findAll();
      if (generation == _generation) {
        attendants.value = result;
      }
    } on ApiException catch (error) {
      if (generation == _generation &&
          error.kind != ApiErrorKind.authentication) {
        loadError.value = _errorMessage(
          error,
          fallback: 'Não foi possível carregar os atendentes. Tente novamente.',
        );
      }
    } on AuthSessionUnavailableException {
      // A página retorna ao formulário de acesso.
    } on FormatException {
      if (generation == _generation) {
        loadError.value = 'A API retornou dados inválidos para os atendentes.';
      }
    } catch (_) {
      if (generation == _generation) {
        loadError.value =
            'Não foi possível carregar os atendentes. Tente novamente.';
      }
    } finally {
      if (generation == _generation) {
        isLoading.value = false;
      }
    }
  }

  /// Cadastra um atendente. Retorna a mensagem de erro, ou `null` em caso de
  /// sucesso.
  Future<String?> create({
    required String name,
    required String email,
    required String password,
  }) {
    return _save(
      request: () => _repository.create(
        name: name,
        email: email,
        password: password,
      ),
      onSuccess: (created) {
        attendants.value = List.unmodifiable([...attendants.value, created]);
        return 'Atendente ${created.name} cadastrado.';
      },
    );
  }

  /// Atualiza nome e e-mail, enviando somente o que mudou. Retorna a mensagem
  /// de erro, ou `null` em caso de sucesso.
  Future<String?> updateDetails(
    AttendantModel attendant, {
    required String name,
    required String email,
  }) {
    final trimmedName = name.trim();
    final normalizedEmail = email.trim().toLowerCase();
    final nameChanged = trimmedName != attendant.name;
    final emailChanged = normalizedEmail != attendant.email.toLowerCase();
    if (!nameChanged && !emailChanged) {
      return Future<String?>.value();
    }

    return _save(
      request: () => _repository.update(
        attendant.id,
        name: nameChanged ? trimmedName : null,
        email: emailChanged ? normalizedEmail : null,
      ),
      onSuccess: (updated) {
        _replace(updated);
        return 'Dados de ${updated.name} atualizados.';
      },
    );
  }

  /// Ativa ou desativa um funcionário. Erros são exibidos em [actionError].
  Future<void> setActive(AttendantModel attendant, bool isActive) async {
    if (attendant.isActive == isActive) {
      return;
    }
    togglingAttendantId.value = attendant.id;
    final error = await _save(
      request: () => _repository.update(attendant.id, isActive: isActive),
      onSuccess: (updated) {
        _replace(updated);
        return updated.isActive
            ? '${updated.name} foi reativado e já pode entrar no aplicativo.'
            : '${updated.name} foi desativado e perdeu o acesso ao aplicativo.';
      },
    );
    if (togglingAttendantId.value == attendant.id) {
      togglingAttendantId.value = null;
    }
    if (error != null) {
      actionError.value = error;
    }
  }

  /// Define uma senha provisória para outro funcionário. Retorna a mensagem
  /// de erro, ou `null` em caso de sucesso.
  Future<String?> resetPassword(AttendantModel attendant, String newPassword) {
    return _save(
      request: () async {
        await _repository.resetPassword(attendant.id, newPassword);
        return attendant;
      },
      onSuccess: (updated) =>
          'Senha de ${updated.name} redefinida. Informe a nova senha pessoalmente '
          'e recomende que ${updated.name} a troque em "Alterar minha senha".',
    );
  }

  Future<String?> _save({
    required Future<AttendantModel> Function() request,
    required String Function(AttendantModel result) onSuccess,
  }) async {
    if (isSaving.value) {
      return 'Aguarde a conclusão da operação em andamento.';
    }

    final generation = _generation;
    isSaving.value = true;
    actionMessage.value = null;
    actionError.value = null;
    try {
      final result = await request();
      if (generation != _generation) {
        return null;
      }
      actionMessage.value = onSuccess(result);
      return null;
    } on ApiException catch (error) {
      if (error.kind == ApiErrorKind.authentication) {
        // A sessão inválida é tratada pelo AuthController.
        return null;
      }
      return _errorMessage(
        error,
        fallback: 'Não foi possível salvar as alterações. Tente novamente.',
      );
    } on AuthSessionUnavailableException {
      return null;
    } on FormatException {
      return 'A API retornou dados inválidos para o atendente.';
    } catch (_) {
      return 'Não foi possível salvar as alterações. Tente novamente.';
    } finally {
      if (generation == _generation) {
        isSaving.value = false;
      }
    }
  }

  void _replace(AttendantModel updated) {
    attendants.value = List.unmodifiable([
      for (final attendant in attendants.value)
        attendant.id == updated.id ? updated : attendant,
    ]);
  }

  void clearSessionData() {
    _generation++;
    _load = null;
    attendants.value = [];
    isLoading.value = false;
    loadError.value = null;
    isSaving.value = false;
    togglingAttendantId.value = null;
    actionMessage.value = null;
    actionError.value = null;
  }

  String _errorMessage(ApiException error, {required String fallback}) {
    return switch (error.kind) {
      ApiErrorKind.connection =>
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      ApiErrorKind.timeout =>
        'A conexão excedeu o tempo limite. Tente novamente.',
      ApiErrorKind.server => 'O servidor está temporariamente indisponível.',
      ApiErrorKind.invalidResponse =>
        'A API retornou uma resposta inválida. Tente novamente.',
      ApiErrorKind.authorization =>
        'Somente administradores podem gerenciar atendentes.',
      // Validação, conflito (como e-mail já cadastrado) e "não encontrado"
      // trazem mensagens do backend em português.
      ApiErrorKind.validation ||
      ApiErrorKind.conflict ||
      ApiErrorKind.notFound =>
        error.message,
      _ => fallback,
    };
  }
}
