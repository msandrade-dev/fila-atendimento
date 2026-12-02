import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/admin/data/queue_management_repository.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:signals/signals.dart';

class QueueManagementController {
  QueueManagementController({
    required QueueRepository queueRepository,
    required QueueManagementRepository managementRepository,
  })  : _queueRepository = queueRepository,
        _managementRepository = managementRepository;

  final QueueRepository _queueRepository;
  final QueueManagementRepository _managementRepository;

  final queues = signal<List<QueueModel>>([]);
  final isLoading = signal(false);
  final loadError = signal<String?>(null);

  /// Indica uma gravação em andamento; as demais ações ficam bloqueadas.
  final isSaving = signal(false);

  /// Fila cuja situação (ativa/inativa) está sendo alterada.
  final togglingQueueId = signal<String?>(null);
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
      final result = await _queueRepository.findQueues();
      if (generation == _generation) {
        queues.value = result;
      }
    } on ApiException catch (error) {
      if (generation == _generation) {
        loadError.value = _errorMessage(
          error,
          fallback: 'Não foi possível carregar as filas. Tente novamente.',
        );
      }
    } on FormatException {
      if (generation == _generation) {
        loadError.value = 'A API retornou dados inválidos para as filas.';
      }
    } catch (_) {
      if (generation == _generation) {
        loadError.value =
            'Não foi possível carregar as filas. Tente novamente.';
      }
    } finally {
      if (generation == _generation) {
        isLoading.value = false;
      }
    }
  }

  /// Cria uma fila ativa. Retorna a mensagem de erro, ou `null` em caso de
  /// sucesso.
  Future<String?> create({required String name, String? description}) {
    return _save(
      request: () => _managementRepository.create(
        name: name,
        description: description,
      ),
      onSuccess: (created) {
        queues.value = List.unmodifiable([...queues.value, created]);
        return 'Fila ${created.name} criada e ativa para os clientes.';
      },
    );
  }

  /// Atualiza nome e descrição, enviando somente o que mudou. Retorna a
  /// mensagem de erro, ou `null` em caso de sucesso.
  Future<String?> updateDetails(
    QueueModel queue, {
    required String name,
    required String description,
  }) {
    final trimmedName = name.trim();
    final trimmedDescription = description.trim();
    final currentDescription = queue.description?.trim() ?? '';
    final nameChanged = trimmedName != queue.name;
    final descriptionChanged = trimmedDescription != currentDescription;
    if (!nameChanged && !descriptionChanged) {
      return Future<String?>.value();
    }

    return _save(
      request: () => _managementRepository.update(
        queue.id,
        name: nameChanged ? trimmedName : null,
        description: descriptionChanged && trimmedDescription.isNotEmpty
            ? trimmedDescription
            : null,
        clearDescription: descriptionChanged && trimmedDescription.isEmpty,
      ),
      onSuccess: (updated) {
        _replace(updated);
        return 'Fila ${updated.name} atualizada.';
      },
    );
  }

  /// Ativa ou desativa a fila. Erros são exibidos em [actionError].
  Future<void> setActive(QueueModel queue, bool isActive) async {
    final status = isActive ? QueueStatus.active : QueueStatus.inactive;
    if (queue.status == status) {
      return;
    }
    togglingQueueId.value = queue.id;
    final error = await _save(
      request: () => _managementRepository.update(queue.id, status: status),
      onSuccess: (updated) {
        _replace(updated);
        return updated.status == QueueStatus.active
            ? 'Fila ${updated.name} ativada: os clientes já podem entrar.'
            : 'Fila ${updated.name} desativada: novos clientes não podem entrar.';
      },
    );
    if (togglingQueueId.value == queue.id) {
      togglingQueueId.value = null;
    }
    if (error != null) {
      actionError.value = error;
    }
  }

  /// Exclui a fila. Retorna a mensagem de erro, ou `null` em caso de sucesso.
  Future<String?> delete(QueueModel queue) {
    return _save(
      request: () async {
        await _managementRepository.delete(queue.id);
        return queue;
      },
      onSuccess: (deleted) {
        queues.value = List.unmodifiable(
          queues.value.where((item) => item.id != deleted.id),
        );
        return 'Fila ${deleted.name} excluída.';
      },
    );
  }

  Future<String?> _save({
    required Future<QueueModel> Function() request,
    required String Function(QueueModel result) onSuccess,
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
      if (error.kind == ApiErrorKind.notFound && generation == _generation) {
        // A fila foi removida por outra pessoa: a lista é recarregada.
        _load = null;
        await load();
      }
      return _errorMessage(
        error,
        fallback: 'Não foi possível salvar as alterações. Tente novamente.',
      );
    } on AuthSessionUnavailableException {
      return null;
    } on FormatException {
      return 'A API retornou dados inválidos para a fila.';
    } catch (_) {
      return 'Não foi possível salvar as alterações. Tente novamente.';
    } finally {
      if (generation == _generation) {
        isSaving.value = false;
      }
    }
  }

  void _replace(QueueModel updated) {
    queues.value = List.unmodifiable([
      for (final queue in queues.value)
        queue.id == updated.id ? updated : queue,
    ]);
  }

  void clearSessionData() {
    _generation++;
    _load = null;
    queues.value = [];
    isLoading.value = false;
    loadError.value = null;
    isSaving.value = false;
    togglingQueueId.value = null;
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
        'Somente administradores podem gerenciar filas.',
      ApiErrorKind.conflict =>
        '${error.message}. Para encerrar a fila sem perder o histórico, desative-a.',
      // Validação e "não encontrado" trazem mensagens do backend em português.
      ApiErrorKind.validation || ApiErrorKind.notFound => error.message,
      _ => fallback,
    };
  }
}
