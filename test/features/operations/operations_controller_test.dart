import 'dart:async';

import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:flutter_test/flutter_test.dart';

const _activeQueueId = '11111111-1111-4111-8111-111111111111';
const _secondActiveQueueId = '22222222-2222-4222-8222-222222222222';
const _inactiveQueueId = '33333333-3333-4333-8333-333333333333';

QueueModel _queue(String id, QueueStatus status) => QueueModel(
      id: id,
      name: id == _activeQueueId ? 'Recepção' : 'Atendimento',
      description: null,
      status: status,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

OperationalTicketModel _ticket(int number) => OperationalTicketModel(
      id: '$number',
      queueId: _activeQueueId,
      customerName: 'Cliente $number',
      ticketNumber: number,
      serviceDate: '2026-12-01',
      status: OperationalTicketStatus.waiting,
      createdAt: DateTime.utc(2026, 12, 1, 10),
      calledAt: null,
      startedAt: null,
      completedAt: null,
      noShowAt: null,
      calledByAttendantId: null,
      startedByAttendantId: null,
      completedByAttendantId: null,
      noShowByAttendantId: null,
    );

class _FakeQueueRepository implements QueueRepository {
  _FakeQueueRepository(this.result);

  Future<List<QueueModel>> Function() result;
  int calls = 0;

  @override
  Future<List<QueueModel>> findQueues() {
    calls++;
    return result();
  }

  @override
  Future<List<QueueModel>> findActiveQueues() async => (await findQueues())
      .where((queue) => queue.status == QueueStatus.active)
      .toList();
}

class _FakeOperationalTicketRepository implements OperationalTicketRepository {
  _FakeOperationalTicketRepository(this.result);

  Future<List<OperationalTicketModel>> Function(String queueId) result;
  final calls = <String>[];

  @override
  Future<List<OperationalTicketModel>> findQueueTickets(String queueId) {
    calls.add(queueId);
    return result(queueId);
  }
}

OperationsController _controller({
  required _FakeQueueRepository queues,
  required _FakeOperationalTicketRepository tickets,
}) {
  return OperationsController(
    queueRepository: queues,
    ticketRepository: tickets,
  );
}

void main() {
  test('carrega filas, seleciona a primeira ACTIVE e consulta seus tickets',
      () async {
    final queueRepository = _FakeQueueRepository(
      () async => [
        _queue(_inactiveQueueId, QueueStatus.inactive),
        _queue(_activeQueueId, QueueStatus.active),
        _queue(_secondActiveQueueId, QueueStatus.active),
      ],
    );
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => [_ticket(1)],
    );
    final controller = _controller(
      queues: queueRepository,
      tickets: ticketRepository,
    );

    await controller.loadQueues();

    expect(controller.queues.value, hasLength(3));
    expect(controller.selectedQueue.value?.id, _activeQueueId);
    expect(ticketRepository.calls, [_activeQueueId]);
    expect(controller.tickets.value.single.ticketNumber, 1);
    expect(controller.isLoadingQueues.value, isFalse);
    expect(controller.isLoadingTickets.value, isFalse);
  });

  test('lista vazia não seleciona fila nem consulta tickets', () async {
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => <OperationalTicketModel>[],
    );
    final controller = _controller(
      queues: _FakeQueueRepository(() async => []),
      tickets: ticketRepository,
    );

    await controller.loadQueues();

    expect(controller.queues.value, isEmpty);
    expect(controller.selectedQueue.value, isNull);
    expect(ticketRepository.calls, isEmpty);
  });

  test('sem filas ACTIVE permite selecionar inativa sem consultar tickets',
      () async {
    final inactive = _queue(_inactiveQueueId, QueueStatus.inactive);
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => <OperationalTicketModel>[],
    );
    final controller = _controller(
      queues: _FakeQueueRepository(() async => [inactive]),
      tickets: ticketRepository,
    );

    await controller.loadQueues();
    await controller.selectQueue(inactive);

    expect(controller.queues.value, [inactive]);
    expect(controller.selectedQueue.value?.status, QueueStatus.inactive);
    expect(ticketRepository.calls, isEmpty);
    expect(controller.isLoadingTickets.value, isFalse);
  });

  test('trocar de fila descarta a resposta antiga', () async {
    final firstResponse = Completer<List<OperationalTicketModel>>();
    final firstRequestStarted = Completer<void>();
    final ticketRepository = _FakeOperationalTicketRepository((queueId) {
      if (queueId == _activeQueueId) {
        firstRequestStarted.complete();
        return firstResponse.future;
      }
      return Future.value([_ticket(2)]);
    });
    final controller = _controller(
      queues: _FakeQueueRepository(() async => [
            _queue(_activeQueueId, QueueStatus.active),
            _queue(_secondActiveQueueId, QueueStatus.active),
          ]),
      tickets: ticketRepository,
    );

    final initialLoad = controller.loadQueues();
    await firstRequestStarted.future;
    expect(controller.isLoadingTickets.value, isTrue);

    await controller.selectQueue(
      _queue(_secondActiveQueueId, QueueStatus.active),
    );
    expect(controller.tickets.value.single.ticketNumber, 2);

    firstResponse.complete([_ticket(1)]);
    await initialLoad;

    expect(controller.selectedQueue.value?.id, _secondActiveQueueId);
    expect(controller.tickets.value.single.ticketNumber, 2);
    expect(ticketRepository.calls, [_activeQueueId, _secondActiveQueueId]);
  });

  test('refresh preserva tickets após falha e permite tentar novamente',
      () async {
    var ticketCall = 0;
    final ticketRepository = _FakeOperationalTicketRepository((_) async {
      ticketCall++;
      if (ticketCall == 2) {
        throw const ApiException(
          kind: ApiErrorKind.connection,
          message: 'detalhe interno não exibido',
        );
      }
      return [_ticket(ticketCall)];
    });
    final controller = _controller(
      queues: _FakeQueueRepository(
        () async => [_queue(_activeQueueId, QueueStatus.active)],
      ),
      tickets: ticketRepository,
    );

    await controller.loadQueues();
    expect(controller.tickets.value.single.ticketNumber, 1);

    await controller.refreshTickets();
    expect(controller.tickets.value.single.ticketNumber, 1);
    expect(controller.ticketError.value, contains('conectar à API'));
    expect(controller.ticketError.value, isNot(contains('detalhe interno')));

    await controller.refreshTickets();
    expect(controller.tickets.value.single.ticketNumber, 3);
    expect(controller.ticketError.value, isNull);
    expect(ticketCall, 3);
  });

  test('falha ao carregar filas preserva listas e retry recupera estado',
      () async {
    var queueCall = 0;
    final queueRepository = _FakeQueueRepository(() async {
      queueCall++;
      if (queueCall == 1) {
        return [_queue(_activeQueueId, QueueStatus.active)];
      }
      if (queueCall == 2) {
        throw const ApiException(
          kind: ApiErrorKind.server,
          message: 'detalhe do servidor',
        );
      }
      return [
        _queue(_activeQueueId, QueueStatus.active),
        _queue(_inactiveQueueId, QueueStatus.inactive),
      ];
    });
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => [_ticket(1)],
    );
    final controller = _controller(
      queues: queueRepository,
      tickets: ticketRepository,
    );

    await controller.loadQueues();
    await controller.loadQueues();

    expect(controller.queues.value, hasLength(1));
    expect(
        controller.queueError.value, contains('temporariamente indisponível'));
    expect(controller.queueError.value, isNot(contains('detalhe do servidor')));

    await controller.loadQueues();
    expect(controller.queues.value, hasLength(2));
    expect(controller.queueError.value, isNull);
    expect(queueCall, 3);
  });

  test('sessão indisponível não apresenta erro de tickets ao usuário',
      () async {
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) => Future.error(const AuthSessionUnavailableException()),
    );
    final controller = _controller(
      queues: _FakeQueueRepository(
        () async => [_queue(_activeQueueId, QueueStatus.active)],
      ),
      tickets: ticketRepository,
    );

    await controller.loadQueues();

    expect(controller.tickets.value, isEmpty);
    expect(controller.ticketError.value, isNull);
    expect(controller.isLoadingTickets.value, isFalse);
  });

  test('refresh concorrente reutiliza a consulta em andamento', () async {
    final response = Completer<List<OperationalTicketModel>>();
    final requestStarted = Completer<void>();
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) {
        requestStarted.complete();
        return response.future;
      },
    );
    final controller = _controller(
      queues: _FakeQueueRepository(
        () async => [_queue(_activeQueueId, QueueStatus.active)],
      ),
      tickets: ticketRepository,
    );
    final load = controller.loadQueues();
    await requestStarted.future;
    final firstRefresh = controller.refreshTickets();
    final secondRefresh = controller.refreshTickets();

    expect(identical(firstRefresh, secondRefresh), isTrue);
    expect(ticketRepository.calls, [_activeQueueId]);
    response.complete([_ticket(1)]);
    await Future.wait([load, firstRefresh]);
  });

  test('clearSessionData invalida resposta de filas em carregamento', () async {
    final queueResponse = Completer<List<QueueModel>>();
    final requestStarted = Completer<void>();
    final queueRepository = _FakeQueueRepository(() {
      requestStarted.complete();
      return queueResponse.future;
    });
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => [_ticket(1)],
    );
    final controller = _controller(
      queues: queueRepository,
      tickets: ticketRepository,
    );

    final pendingLoad = controller.loadQueues();
    await requestStarted.future;
    expect(controller.isLoadingQueues.value, isTrue);

    controller.clearSessionData();
    expect(controller.isLoadingQueues.value, isFalse);

    queueResponse.complete([_queue(_activeQueueId, QueueStatus.active)]);
    await pendingLoad;

    expect(controller.queues.value, isEmpty);
    expect(controller.selectedQueue.value, isNull);
    expect(controller.queueError.value, isNull);
    expect(controller.isLoadingQueues.value, isFalse);
    expect(ticketRepository.calls, isEmpty);
  });

  test('novo carregamento após invalidação não é afetado pela resposta antiga',
      () async {
    final oldQueueResponse = Completer<List<QueueModel>>();
    final newQueueResponse = Completer<List<QueueModel>>();
    final oldRequestStarted = Completer<void>();
    final newRequestStarted = Completer<void>();
    var queueCalls = 0;
    final queueRepository = _FakeQueueRepository(() {
      queueCalls++;
      if (queueCalls == 1) {
        oldRequestStarted.complete();
        return oldQueueResponse.future;
      }
      newRequestStarted.complete();
      return newQueueResponse.future;
    });
    final ticketRepository = _FakeOperationalTicketRepository(
      (_) async => <OperationalTicketModel>[],
    );
    final controller = _controller(
      queues: queueRepository,
      tickets: ticketRepository,
    );

    final oldLoad = controller.loadQueues();
    await oldRequestStarted.future;
    controller.clearSessionData();

    final newLoad = controller.loadQueues();
    await newRequestStarted.future;
    expect(queueCalls, 2);

    oldQueueResponse.complete([_queue(_activeQueueId, QueueStatus.active)]);
    await oldLoad;
    expect(controller.queues.value, isEmpty);
    expect(controller.isLoadingQueues.value, isTrue);
    expect(ticketRepository.calls, isEmpty);

    newQueueResponse.complete([
      _queue(_secondActiveQueueId, QueueStatus.active),
    ]);
    await newLoad;

    expect(controller.queues.value.map((queue) => queue.id), [
      _secondActiveQueueId,
    ]);
    expect(controller.selectedQueue.value?.id, _secondActiveQueueId);
    expect(controller.isLoadingQueues.value, isFalse);
    expect(ticketRepository.calls, [_secondActiveQueueId]);
  });
}
