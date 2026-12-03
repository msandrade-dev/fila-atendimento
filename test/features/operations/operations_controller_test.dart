import 'dart:async';

import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/data/operational_ticket_repository.dart';
import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';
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
  final actionCalls = <String>[];
  Future<OperationalTicketModel?> Function(String queueId)? callNextResult;
  Future<OperationalTicketModel> Function(String action, String ticketId)?
      transitionResult;
  Future<MeetingLinkModel> Function(String ticketId, String meetingUrl)?
      meetingLinkResult;

  @override
  Future<List<OperationalTicketModel>> findQueueTickets(String queueId) {
    calls.add(queueId);
    return result(queueId);
  }

  @override
  Future<OperationalTicketModel?> callNext(String queueId) {
    actionCalls.add('call-next:$queueId');
    return callNextResult!(queueId);
  }

  @override
  Future<OperationalTicketModel> startService(String ticketId) =>
      _transition('start', ticketId);

  @override
  Future<OperationalTicketModel> completeService(String ticketId) =>
      _transition('complete', ticketId);

  @override
  Future<OperationalTicketModel> registerNoShow(String ticketId) =>
      _transition('no-show', ticketId);

  @override
  Future<MeetingLinkModel> updateMeetingLink(
    String ticketId,
    String meetingUrl,
  ) {
    actionCalls.add('meeting-link:$ticketId');
    return meetingLinkResult!(ticketId, meetingUrl);
  }

  Future<OperationalTicketModel> _transition(String action, String ticketId) {
    actionCalls.add('$action:$ticketId');
    return transitionResult!(action, ticketId);
  }
}

OperationalTicketModel _ticketWithStatus(
  int number,
  OperationalTicketStatus status,
) =>
    OperationalTicketModel(
      id: '$number',
      queueId: _activeQueueId,
      customerName: 'Cliente $number',
      ticketNumber: number,
      serviceDate: '2026-12-01',
      status: status,
      createdAt: DateTime.utc(2026, 12, 1, 10),
      calledAt: status == OperationalTicketStatus.waiting
          ? null
          : DateTime.utc(2026, 12, 1, 10, 5),
      startedAt: status == OperationalTicketStatus.inService ||
              status == OperationalTicketStatus.completed
          ? DateTime.utc(2026, 12, 1, 10, 6)
          : null,
      completedAt: status == OperationalTicketStatus.completed
          ? DateTime.utc(2026, 12, 1, 10, 20)
          : null,
      noShowAt: status == OperationalTicketStatus.noShow
          ? DateTime.utc(2026, 12, 1, 10, 10)
          : null,
      calledByAttendantId: null,
      startedByAttendantId: null,
      completedByAttendantId: null,
      noShowByAttendantId: null,
    );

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

  group('ações de atendimento', () {
    Future<(OperationsController, _FakeOperationalTicketRepository)> loaded(
      List<OperationalTicketModel> initialTickets,
    ) async {
      final ticketRepository = _FakeOperationalTicketRepository(
        (_) async => initialTickets,
      );
      final controller = _controller(
        queues: _FakeQueueRepository(
          () async => [
            _queue(_activeQueueId, QueueStatus.active),
            _queue(_secondActiveQueueId, QueueStatus.active),
          ],
        ),
        tickets: ticketRepository,
      );
      await controller.loadQueues();
      return (controller, ticketRepository);
    }

    test('chamar próximo atualiza o ticket e identifica o atendimento atual',
        () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.waiting),
        _ticketWithStatus(2, OperationalTicketStatus.waiting),
      ]);
      expect(controller.currentTicket, isNull);
      expect(controller.waitingCount, 2);
      repository.callNextResult =
          (_) async => _ticketWithStatus(1, OperationalTicketStatus.called);

      await controller.callNext();

      expect(repository.actionCalls, ['call-next:$_activeQueueId']);
      expect(controller.currentTicket?.ticketNumber, 1);
      expect(controller.currentTicket?.status, OperationalTicketStatus.called);
      expect(controller.waitingCount, 1);
      expect(controller.actionMessage.value, 'Senha 1 chamada: Cliente 1.');
      expect(controller.actionError.value, isNull);
      expect(controller.pendingAction.value, isNull);
    });

    test('chamar próximo sem clientes aguardando informa sem alterar a lista',
        () async {
      final (controller, repository) = await loaded([]);
      repository.callNextResult = (_) async => null;

      await controller.callNext();

      expect(controller.tickets.value, isEmpty);
      expect(
        controller.actionMessage.value,
        'Não há clientes aguardando nesta fila.',
      );
    });

    test('iniciar, finalizar e registrar ausência usam o ticket correto',
        () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.called),
        _ticketWithStatus(2, OperationalTicketStatus.waiting),
      ]);
      repository.transitionResult =
          (action, ticketId) async => _ticketWithStatus(
                int.parse(ticketId),
                switch (action) {
                  'start' => OperationalTicketStatus.inService,
                  'complete' => OperationalTicketStatus.completed,
                  _ => OperationalTicketStatus.noShow,
                },
              );

      await controller.startService(controller.currentTicket!);
      expect(
          controller.currentTicket?.status, OperationalTicketStatus.inService);
      expect(
        controller.actionMessage.value,
        'Atendimento da senha 1 iniciado.',
      );

      await controller.completeService(controller.currentTicket!);
      expect(controller.currentTicket, isNull);
      expect(
        controller.tickets.value.first.status,
        OperationalTicketStatus.completed,
      );
      expect(
        controller.actionMessage.value,
        'Atendimento da senha 1 finalizado.',
      );

      await controller.registerNoShow(controller.tickets.value[1]);
      expect(
        controller.tickets.value[1].status,
        OperationalTicketStatus.noShow,
      );
      expect(
        controller.actionMessage.value,
        'Ausência da senha 2 registrada.',
      );
      expect(repository.actionCalls, ['start:1', 'complete:1', 'no-show:2']);
    });

    test('conflito apresenta a mensagem do backend e recarrega os tickets',
        () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.waiting),
      ]);
      repository.callNextResult = (_) async => throw const ApiException(
            kind: ApiErrorKind.conflict,
            statusCode: 409,
            code: 'OPERATION_CONFLICT',
            message: 'Já existe um ticket chamado ou em atendimento nesta fila',
          );
      repository.result = (_) async => [
            _ticketWithStatus(1, OperationalTicketStatus.waiting),
            _ticketWithStatus(2, OperationalTicketStatus.called),
          ];

      await controller.callNext();

      expect(
        controller.actionError.value,
        'Já existe um ticket chamado ou em atendimento nesta fila',
      );
      expect(controller.actionMessage.value, isNull);
      expect(repository.calls, [_activeQueueId, _activeQueueId]);
      expect(controller.currentTicket?.ticketNumber, 2);
    });

    test('falha de conexão usa mensagem segura sem recarregar', () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.called),
      ]);
      repository.transitionResult = (_, __) async => throw const ApiException(
            kind: ApiErrorKind.connection,
            message: 'detalhe técnico',
          );

      await controller.startService(controller.currentTicket!);

      expect(
        controller.actionError.value,
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      );
      expect(repository.calls, [_activeQueueId]);
      expect(controller.currentTicket?.status, OperationalTicketStatus.called);
    });

    test('sessão rejeitada não apresenta erro de ação', () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.waiting),
      ]);
      repository.callNextResult = (_) async => throw const ApiException(
            kind: ApiErrorKind.authentication,
            statusCode: 401,
            message: 'Sessão inválida',
          );

      await controller.callNext();

      expect(controller.actionError.value, isNull);
      expect(controller.pendingAction.value, isNull);
    });

    test('ignora nova ação enquanto outra está em andamento', () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.waiting),
      ]);
      final response = Completer<OperationalTicketModel?>();
      repository.callNextResult = (_) => response.future;

      final first = controller.callNext();
      expect(controller.pendingAction.value, OperationalAction.callNext);
      await controller.callNext();
      expect(repository.actionCalls, hasLength(1));

      response.complete(_ticketWithStatus(1, OperationalTicketStatus.called));
      await first;
      expect(controller.pendingAction.value, isNull);
    });

    test('trocar de fila descarta o resultado da ação anterior', () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.waiting),
      ]);
      final response = Completer<OperationalTicketModel?>();
      repository.callNextResult = (_) => response.future;

      final action = controller.callNext();
      await controller.selectQueue(
        _queue(_secondActiveQueueId, QueueStatus.active),
      );
      response.complete(_ticketWithStatus(1, OperationalTicketStatus.called));
      await action;

      expect(controller.selectedQueue.value?.id, _secondActiveQueueId);
      expect(controller.actionMessage.value, isNull);
      expect(controller.pendingAction.value, isNull);
      expect(controller.currentTicket, isNull);
    });

    test('salva o link da reunião e diferencia cadastro de substituição',
        () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.inService),
      ]);
      repository.meetingLinkResult =
          (ticketId, meetingUrl) async => MeetingLinkModel(
                ticketId: ticketId,
                meetingUrl: meetingUrl,
                updatedAt: DateTime.utc(2026, 12, 1, 10, 30),
              );
      final ticket = controller.currentTicket!;
      expect(controller.meetingUrlFor(ticket), isNull);

      await controller.saveMeetingLink(
        ticket,
        'https://meet.google.com/abc-defg-hij',
      );

      expect(
        controller.meetingUrlFor(ticket),
        'https://meet.google.com/abc-defg-hij',
      );
      expect(
        controller.actionMessage.value,
        'Link da reunião da senha 1 cadastrado.',
      );

      await controller.saveMeetingLink(
        ticket,
        'https://meet.google.com/xyz-wxyz-xyz',
      );

      expect(
        controller.meetingUrlFor(ticket),
        'https://meet.google.com/xyz-wxyz-xyz',
      );
      expect(
        controller.actionMessage.value,
        'Link da reunião da senha 1 substituído.',
      );
      expect(repository.actionCalls, ['meeting-link:1', 'meeting-link:1']);
      expect(controller.pendingAction.value, isNull);

      expect(
        controller.currentTicket?.meetingUrl,
        'https://meet.google.com/xyz-wxyz-xyz',
      );

      controller.clearSessionData();
      expect(controller.meetingUrlFor(ticket), isNull);
    });

    test('link recusado pelo backend apresenta a mensagem e recarrega',
        () async {
      final (controller, repository) = await loaded([
        _ticketWithStatus(1, OperationalTicketStatus.called),
      ]);
      repository.meetingLinkResult = (_, __) async => throw const ApiException(
            kind: ApiErrorKind.conflict,
            statusCode: 409,
            code: 'OPERATION_CONFLICT',
            message: 'O link só pode ser atualizado durante o atendimento',
          );

      await controller.saveMeetingLink(
        controller.currentTicket!,
        'https://meet.google.com/abc-defg-hij',
      );

      expect(
        controller.actionError.value,
        'O link só pode ser atualizado durante o atendimento',
      );
      expect(controller.meetingUrlFor(controller.currentTicket!), isNull);
      expect(repository.calls, [_activeQueueId, _activeQueueId]);
    });

    test('usa o link enviado pela API', () async {
      final ticket = OperationalTicketModel.fromJson({
        'id': '1',
        'queueId': _activeQueueId,
        'customerName': 'Cliente 1',
        'ticketNumber': 1,
        'serviceDate': '2026-12-01',
        'status': 'CALLED',
        'createdAt': '2026-12-01T10:00:00.000Z',
        'calledAt': '2026-12-01T10:05:00.000Z',
        'startedAt': null,
        'completedAt': null,
        'noShowAt': null,
        'calledByAttendantId': null,
        'startedByAttendantId': null,
        'completedByAttendantId': null,
        'noShowByAttendantId': null,
        'meetingUrl': 'https://meet.google.com/abc-defg-hij',
      });
      final (controller, _) = await loaded([ticket]);

      expect(
        controller.meetingUrlFor(controller.currentTicket!),
        'https://meet.google.com/abc-defg-hij',
      );
    });
  });

  group('atualização automática', () {
    Future<(OperationsController, _FakeOperationalTicketRepository)>
        loaded() async {
      final repository = _FakeOperationalTicketRepository(
        (_) async => [_ticket(1)],
      );
      final controller = _controller(
        queues: _FakeQueueRepository(
          () async => [_queue(_activeQueueId, QueueStatus.active)],
        ),
        tickets: repository,
      );
      await controller.loadQueues();
      return (controller, repository);
    }

    test('não mostra carregamento e aplica a lista nova', () async {
      final (controller, repository) = await loaded();
      final response = Completer<List<OperationalTicketModel>>();
      repository.result = (_) => response.future;

      final refresh = controller.refreshTickets(silent: true);
      expect(controller.isLoadingTickets.value, isFalse);
      response.complete([_ticket(1), _ticket(2)]);
      await refresh;

      expect(controller.tickets.value.map((t) => t.ticketNumber), [1, 2]);
      expect(controller.isLoadingTickets.value, isFalse);
    });

    test('não consulta enquanto uma ação está em andamento', () async {
      final (controller, repository) = await loaded();
      final action = Completer<OperationalTicketModel?>();
      repository.callNextResult = (_) => action.future;

      final callNext = controller.callNext();
      await controller.refreshTickets(silent: true);
      expect(repository.calls, hasLength(1));

      action.complete(
        _ticketWithStatus(1, OperationalTicketStatus.called),
      );
      await callNext;
    });

    test('resposta antiga não desfaz a ação concluída durante a consulta',
        () async {
      final (controller, repository) = await loaded();
      final staleResponse = Completer<List<OperationalTicketModel>>();
      repository.result = (_) => staleResponse.future;
      repository.callNextResult =
          (_) async => _ticketWithStatus(1, OperationalTicketStatus.called);

      final refresh = controller.refreshTickets(silent: true);
      await controller.callNext();
      staleResponse.complete([_ticket(1)]);
      await refresh;

      expect(
        controller.tickets.value.single.status,
        OperationalTicketStatus.called,
      );
      expect(controller.currentTicket?.ticketNumber, 1);
    });

    test('falha mantém a lista e o erro some na próxima consulta', () async {
      final (controller, repository) = await loaded();
      repository.result = (_) async => throw const ApiException(
            kind: ApiErrorKind.connection,
            message: 'sem rede',
          );

      await controller.refreshTickets(silent: true);
      expect(controller.tickets.value.single.ticketNumber, 1);
      expect(
        controller.ticketError.value,
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      );

      repository.result = (_) async => [_ticket(1)];
      await controller.refreshTickets(silent: true);
      expect(controller.ticketError.value, isNull);
    });

    test('link cadastrado por outro atendente chega pela atualização',
        () async {
      final (controller, repository) = await loaded();
      const url = 'https://meet.google.com/abc-defg-hij';
      repository.result = (_) async => [
            _ticketWithStatus(1, OperationalTicketStatus.called)
                .withMeetingUrl(url),
          ];

      await controller.refreshTickets(silent: true);

      expect(controller.meetingUrlFor(controller.currentTicket!), url);
    });

    test('resposta antiga não apaga o link recém-cadastrado', () async {
      final called = _ticketWithStatus(1, OperationalTicketStatus.called);
      final (controller, repository) = await loaded();
      repository.result = (_) async => [called];
      await controller.refreshTickets();
      const url = 'https://meet.google.com/abc-defg-hij';
      final staleResponse = Completer<List<OperationalTicketModel>>();
      repository.result = (_) => staleResponse.future;
      repository.meetingLinkResult =
          (ticketId, meetingUrl) async => MeetingLinkModel(
                ticketId: ticketId,
                meetingUrl: meetingUrl,
                updatedAt: DateTime.utc(2026, 12, 1, 10, 30),
              );

      final refresh = controller.refreshTickets(silent: true);
      await controller.saveMeetingLink(called, url);
      staleResponse.complete([called]);
      await refresh;

      expect(controller.meetingUrlFor(called), url);
    });
  });
}
