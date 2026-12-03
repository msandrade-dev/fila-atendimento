import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:signals/signals.dart';

enum OperationalAction { callNext, start, complete, noShow, meetingLink }

class OperationsController {
  OperationsController({
    required QueueRepository queueRepository,
    required OperationalTicketRepository ticketRepository,
  })  : _queueRepository = queueRepository,
        _ticketRepository = ticketRepository;

  final QueueRepository _queueRepository;
  final OperationalTicketRepository _ticketRepository;

  final queues = signal<List<QueueModel>>([]);
  final selectedQueue = signal<QueueModel?>(null);
  final tickets = signal<List<OperationalTicketModel>>([]);
  final isLoadingQueues = signal(false);
  final isLoadingTickets = signal(false);
  final queueError = signal<String?>(null);
  final ticketError = signal<String?>(null);
  final pendingAction = signal<OperationalAction?>(null);
  final actionError = signal<String?>(null);
  final actionMessage = signal<String?>(null);

  /// Links salvos nesta sessão, por id do ticket. A consulta operacional do
  /// backend ainda não devolve o link cadastrado.
  final savedMeetingLinks = signal<Map<String, String>>({});

  Future<void>? _queueLoad;
  Future<void>? _ticketLoad;
  String? _ticketLoadQueueId;
  int _queueGeneration = 0;
  int _ticketGeneration = 0;
  int _actionGeneration = 0;

  /// Muda sempre que uma ação do atendente altera um ticket localmente. Uma
  /// consulta iniciada antes da ação é descartada, para não desfazer na tela o
  /// resultado da ação com dados antigos.
  int _ticketMutation = 0;

  /// Ticket chamado ou em atendimento na fila selecionada. O backend permite
  /// no máximo um por fila e data.
  OperationalTicketModel? get currentTicket => tickets.value
      .where(
        (ticket) =>
            ticket.status == OperationalTicketStatus.called ||
            ticket.status == OperationalTicketStatus.inService,
      )
      .firstOrNull;

  /// Link conhecido do ticket: o salvo nesta sessão ou o enviado pela API.
  String? meetingUrlFor(OperationalTicketModel ticket) =>
      savedMeetingLinks.value[ticket.id] ?? ticket.meetingUrl;

  int get waitingCount => tickets.value
      .where((ticket) => ticket.status == OperationalTicketStatus.waiting)
      .length;

  Future<void> loadQueues() {
    final pending = _queueLoad;
    if (pending != null) {
      return pending;
    }

    final generation = ++_queueGeneration;
    late final Future<void> operation;
    operation = _loadQueues(generation).whenComplete(() {
      if (identical(_queueLoad, operation)) {
        _queueLoad = null;
      }
    });
    _queueLoad = operation;
    return operation;
  }

  Future<void> _loadQueues(int generation) async {
    isLoadingQueues.value = true;
    queueError.value = null;
    try {
      final result = await _queueRepository.findQueues();
      if (!_isCurrentQueueLoad(generation)) {
        return;
      }

      queues.value = result;
      final previousSelectionId = selectedQueue.value?.id;
      final nextSelection = result
              .where((queue) => queue.id == previousSelectionId)
              .firstOrNull ??
          result
              .where((queue) => queue.status == QueueStatus.active)
              .firstOrNull ??
          result.firstOrNull;
      selectedQueue.value = nextSelection;
      isLoadingQueues.value = false;

      if (nextSelection == null || nextSelection.status != QueueStatus.active) {
        _clearTickets();
      } else {
        await _loadTickets(nextSelection);
      }
    } on ApiException catch (error) {
      if (_isCurrentQueueLoad(generation)) {
        queueError.value = _safeErrorMessage(error, resource: 'queues');
      }
    } on FormatException {
      if (_isCurrentQueueLoad(generation)) {
        queueError.value = 'Não foi possível interpretar as filas retornadas.';
      }
    } catch (_) {
      if (_isCurrentQueueLoad(generation)) {
        queueError.value =
            'Não foi possível carregar as filas. Tente novamente.';
      }
    } finally {
      if (_isCurrentQueueLoad(generation)) {
        isLoadingQueues.value = false;
      }
    }
  }

  Future<void> selectQueue(QueueModel queue) {
    final availableQueue =
        queues.value.where((item) => item.id == queue.id).firstOrNull;
    if (availableQueue == null) {
      return Future<void>.value();
    }

    final sameSelection = selectedQueue.value?.id == availableQueue.id;
    if (!sameSelection) {
      _clearAction();
    }
    selectedQueue.value = availableQueue;
    if (availableQueue.status != QueueStatus.active) {
      _clearTickets();
      return Future<void>.value();
    }
    if (!sameSelection) {
      tickets.value = [];
      ticketError.value = null;
    }
    return refreshTickets();
  }

  /// Recarrega os tickets da fila selecionada. Com [silent], usado na
  /// atualização automática, não exibe o indicador de carregamento nem apaga o
  /// erro antes da resposta, e não consulta durante uma ação em andamento.
  Future<void> refreshTickets({bool silent = false}) {
    final queue = selectedQueue.value;
    if (queue == null || queue.status != QueueStatus.active) {
      return Future<void>.value();
    }
    if (silent && pendingAction.value != null) {
      return Future<void>.value();
    }
    return _loadTickets(queue, silent: silent);
  }

  Future<void> _loadTickets(QueueModel queue, {bool silent = false}) {
    final pending = _ticketLoad;
    if (pending != null && _ticketLoadQueueId == queue.id) {
      return pending;
    }

    final generation = ++_ticketGeneration;
    _ticketLoadQueueId = queue.id;
    if (!silent) {
      isLoadingTickets.value = true;
      ticketError.value = null;
    }

    late final Future<void> operation;
    operation = _fetchTickets(queue, generation).whenComplete(() {
      if (identical(_ticketLoad, operation)) {
        _ticketLoad = null;
        _ticketLoadQueueId = null;
      }
    });
    _ticketLoad = operation;
    return operation;
  }

  Future<void> _fetchTickets(QueueModel queue, int generation) async {
    final mutation = _ticketMutation;
    try {
      final result = await _ticketRepository.findQueueTickets(queue.id);
      if (_isCurrentTicketLoad(generation, queue.id)) {
        ticketError.value = null;
        // Uma ação concluída durante a consulta já atualizou a lista; o
        // resultado antigo é ignorado e a próxima consulta traz o estado atual.
        if (mutation == _ticketMutation) {
          tickets.value = result;
        }
      }
    } on ApiException catch (error) {
      if (!_isCurrentTicketLoad(generation, queue.id)) {
        return;
      }
      if (error.kind == ApiErrorKind.authentication) {
        tickets.value = [];
        ticketError.value = null;
      } else {
        ticketError.value = _safeErrorMessage(error, resource: 'tickets');
      }
    } on AuthSessionUnavailableException {
      if (_isCurrentTicketLoad(generation, queue.id)) {
        tickets.value = [];
        ticketError.value = null;
      }
    } on FormatException {
      if (_isCurrentTicketLoad(generation, queue.id)) {
        ticketError.value = 'A API retornou dados inválidos para os tickets.';
      }
    } catch (_) {
      if (_isCurrentTicketLoad(generation, queue.id)) {
        ticketError.value =
            'Não foi possível carregar os tickets. Tente novamente.';
      }
    } finally {
      if (_isCurrentTicketLoad(generation, queue.id)) {
        isLoadingTickets.value = false;
      }
    }
  }

  Future<void> callNext() {
    final queue = selectedQueue.value;
    if (queue == null || queue.status != QueueStatus.active) {
      return Future<void>.value();
    }
    return _runAction(
      action: OperationalAction.callNext,
      queueId: queue.id,
      request: () => _ticketRepository.callNext(queue.id),
      onSuccess: (ticket) {
        if (ticket == null) {
          return 'Não há clientes aguardando nesta fila.';
        }
        _replaceTicket(ticket);
        return 'Senha ${ticket.ticketNumber} chamada: ${ticket.customerName}.';
      },
    );
  }

  Future<void> startService(OperationalTicketModel ticket) {
    return _runTicketAction(
      action: OperationalAction.start,
      ticket: ticket,
      request: () => _ticketRepository.startService(ticket.id),
      success: 'Atendimento da senha ${ticket.ticketNumber} iniciado.',
    );
  }

  Future<void> completeService(OperationalTicketModel ticket) {
    return _runTicketAction(
      action: OperationalAction.complete,
      ticket: ticket,
      request: () => _ticketRepository.completeService(ticket.id),
      success: 'Atendimento da senha ${ticket.ticketNumber} finalizado.',
    );
  }

  Future<void> registerNoShow(OperationalTicketModel ticket) {
    return _runTicketAction(
      action: OperationalAction.noShow,
      ticket: ticket,
      request: () => _ticketRepository.registerNoShow(ticket.id),
      success: 'Ausência da senha ${ticket.ticketNumber} registrada.',
    );
  }

  Future<void> saveMeetingLink(
    OperationalTicketModel ticket,
    String meetingUrl,
  ) {
    if (!_belongsToSelectedActiveQueue(ticket)) {
      return Future<void>.value();
    }
    final hadLink = meetingUrlFor(ticket) != null;
    return _runAction(
      action: OperationalAction.meetingLink,
      queueId: ticket.queueId,
      request: () => _ticketRepository.updateMeetingLink(ticket.id, meetingUrl),
      onSuccess: (MeetingLinkModel link) {
        savedMeetingLinks.value = {
          ...savedMeetingLinks.value,
          link.ticketId: link.meetingUrl,
        };
        return hadLink
            ? 'Link da reunião da senha ${ticket.ticketNumber} substituído.'
            : 'Link da reunião da senha ${ticket.ticketNumber} cadastrado.';
      },
    );
  }

  Future<void> _runTicketAction({
    required OperationalAction action,
    required OperationalTicketModel ticket,
    required Future<OperationalTicketModel> Function() request,
    required String success,
  }) {
    if (!_belongsToSelectedActiveQueue(ticket)) {
      return Future<void>.value();
    }
    return _runAction(
      action: action,
      queueId: ticket.queueId,
      request: request,
      onSuccess: (OperationalTicketModel updated) {
        _replaceTicket(updated);
        return success;
      },
    );
  }

  bool _belongsToSelectedActiveQueue(OperationalTicketModel ticket) {
    final queue = selectedQueue.value;
    return queue != null &&
        queue.status == QueueStatus.active &&
        queue.id == ticket.queueId;
  }

  /// Executa uma ação de atendimento. [onSuccess] aplica o resultado ao estado
  /// e devolve a mensagem exibida ao atendente.
  Future<void> _runAction<T>({
    required OperationalAction action,
    required String queueId,
    required Future<T> Function() request,
    required String Function(T result) onSuccess,
  }) async {
    if (pendingAction.value != null) {
      return;
    }

    final generation = ++_actionGeneration;
    pendingAction.value = action;
    actionError.value = null;
    actionMessage.value = null;
    var shouldRefresh = false;

    try {
      final result = await request();
      if (!_isCurrentAction(generation, queueId)) {
        return;
      }
      actionMessage.value = onSuccess(result);
    } on ApiException catch (error) {
      if (!_isCurrentAction(generation, queueId) ||
          error.kind == ApiErrorKind.authentication) {
        // A sessão inválida é tratada pelo AuthController, que retorna ao
        // formulário de acesso.
        return;
      }
      actionError.value = _actionErrorMessage(error);
      // O estado da fila mudou no servidor (por exemplo, outro atendente agiu):
      // a lista é recarregada para refletir a situação atual.
      shouldRefresh = error.kind == ApiErrorKind.conflict ||
          error.kind == ApiErrorKind.notFound;
    } on AuthSessionUnavailableException {
      return;
    } on FormatException {
      if (_isCurrentAction(generation, queueId)) {
        actionError.value = 'A API retornou dados inválidos para a operação.';
      }
    } catch (_) {
      if (_isCurrentAction(generation, queueId)) {
        actionError.value =
            'Não foi possível concluir a operação. Tente novamente.';
      }
    } finally {
      if (generation == _actionGeneration) {
        pendingAction.value = null;
      }
    }

    if (shouldRefresh) {
      await refreshTickets();
    }
  }

  void _replaceTicket(OperationalTicketModel updated) {
    _ticketMutation++;
    final current = tickets.value;
    final exists = current.any((ticket) => ticket.id == updated.id);
    final next = exists
        ? [
            for (final ticket in current)
              ticket.id == updated.id ? updated : ticket,
          ]
        : ([...current, updated]
          ..sort((a, b) => a.ticketNumber.compareTo(b.ticketNumber)));
    tickets.value = List.unmodifiable(next);
  }

  void clearSessionData() {
    _queueGeneration++;
    _queueLoad = null;
    isLoadingQueues.value = false;
    queues.value = [];
    selectedQueue.value = null;
    queueError.value = null;

    _clearTickets();
    _clearAction();
    savedMeetingLinks.value = {};
  }

  void _clearAction() {
    _actionGeneration++;
    pendingAction.value = null;
    actionError.value = null;
    actionMessage.value = null;
  }

  bool _isCurrentAction(int generation, String queueId) =>
      generation == _actionGeneration && selectedQueue.value?.id == queueId;

  String _actionErrorMessage(ApiException error) {
    return switch (error.kind) {
      ApiErrorKind.connection =>
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      ApiErrorKind.timeout =>
        'A conexão excedeu o tempo limite. Tente novamente.',
      ApiErrorKind.server => 'O servidor está temporariamente indisponível.',
      ApiErrorKind.invalidResponse =>
        'A API retornou uma resposta inválida. Tente novamente.',
      // Conflitos, validação e permissão trazem mensagens do backend em
      // português, como "Já existe um ticket chamado ou em atendimento".
      _ => error.message,
    };
  }

  void _clearTickets() {
    _ticketGeneration++;
    _ticketLoad = null;
    _ticketLoadQueueId = null;
    isLoadingTickets.value = false;
    tickets.value = [];
    ticketError.value = null;
  }

  bool _isCurrentQueueLoad(int generation) => generation == _queueGeneration;

  bool _isCurrentTicketLoad(int generation, String queueId) =>
      generation == _ticketGeneration &&
      selectedQueue.value?.id == queueId &&
      selectedQueue.value?.status == QueueStatus.active;

  String _safeErrorMessage(ApiException error, {required String resource}) {
    return switch (error.kind) {
      ApiErrorKind.connection =>
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      ApiErrorKind.timeout =>
        'A conexão excedeu o tempo limite. Tente novamente.',
      ApiErrorKind.server => 'O servidor está temporariamente indisponível.',
      ApiErrorKind.notFound => resource == 'queues'
          ? 'Não foi possível localizar as filas.'
          : 'A fila selecionada não foi encontrada.',
      ApiErrorKind.invalidResponse =>
        'A API retornou uma resposta inválida. Tente novamente.',
      _ => resource == 'queues'
          ? 'Não foi possível carregar as filas. Tente novamente.'
          : 'Não foi possível carregar os tickets. Tente novamente.',
    };
  }
}
