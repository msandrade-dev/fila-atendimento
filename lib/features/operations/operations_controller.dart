import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:signals/signals.dart';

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

  Future<void>? _queueLoad;
  Future<void>? _ticketLoad;
  String? _ticketLoadQueueId;
  int _queueGeneration = 0;
  int _ticketGeneration = 0;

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

  Future<void> refreshTickets() {
    final queue = selectedQueue.value;
    if (queue == null || queue.status != QueueStatus.active) {
      return Future<void>.value();
    }
    return _loadTickets(queue);
  }

  Future<void> _loadTickets(QueueModel queue) {
    final pending = _ticketLoad;
    if (pending != null && _ticketLoadQueueId == queue.id) {
      return pending;
    }

    final generation = ++_ticketGeneration;
    _ticketLoadQueueId = queue.id;
    isLoadingTickets.value = true;
    ticketError.value = null;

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
    try {
      final result = await _ticketRepository.findQueueTickets(queue.id);
      if (_isCurrentTicketLoad(generation, queue.id)) {
        tickets.value = result;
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

  void clearSessionData() {
    _queueGeneration++;
    _queueLoad = null;
    isLoadingQueues.value = false;
    queues.value = [];
    selectedQueue.value = null;
    queueError.value = null;

    _clearTickets();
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
