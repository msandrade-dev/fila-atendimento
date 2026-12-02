import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _ticketJson({
  String status = 'WAITING',
  String? calledAt,
  String? startedAt,
  String? completedAt,
  String? noShowAt,
  String? calledByAttendantId,
  String? startedByAttendantId,
  String? completedByAttendantId,
  String? noShowByAttendantId,
}) {
  return {
    'id': '33333333-3333-4333-8333-333333333333',
    'queueId': '11111111-1111-4111-8111-111111111111',
    'customerName': 'Maria Silva',
    'ticketNumber': 14,
    'serviceDate': '2026-12-01',
    'status': status,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'calledAt': calledAt,
    'startedAt': startedAt,
    'completedAt': completedAt,
    'noShowAt': noShowAt,
    'calledByAttendantId': calledByAttendantId,
    'startedByAttendantId': startedByAttendantId,
    'completedByAttendantId': completedByAttendantId,
    'noShowByAttendantId': noShowByAttendantId,
  };
}

void main() {
  test('converte os campos operacionais e preserva o instante dos timestamps',
      () {
    final ticket = OperationalTicketModel.fromJson({
      ..._ticketJson(
        status: 'IN_SERVICE',
        calledAt: '2026-12-01T07:01:00-03:00',
        startedAt: '2026-12-01T10:02:00Z',
        calledByAttendantId: 'attendant-called',
        startedByAttendantId: 'attendant-started',
      ),
    });

    expect(ticket.id, '33333333-3333-4333-8333-333333333333');
    expect(ticket.queueId, '11111111-1111-4111-8111-111111111111');
    expect(ticket.customerName, 'Maria Silva');
    expect(ticket.ticketNumber, 14);
    expect(ticket.serviceDate, '2026-12-01');
    expect(ticket.status, OperationalTicketStatus.inService);
    expect(ticket.createdAt, DateTime.utc(2026, 12, 1, 10));
    expect(ticket.calledAt, DateTime.utc(2026, 12, 1, 10, 1));
    expect(ticket.startedAt, DateTime.utc(2026, 12, 1, 10, 2));
    expect(ticket.calledByAttendantId, 'attendant-called');
    expect(ticket.startedByAttendantId, 'attendant-started');
    expect(ticket.completedAt, isNull);
    expect(ticket.noShowAt, isNull);
    expect(ticket.completedByAttendantId, isNull);
    expect(ticket.noShowByAttendantId, isNull);
  });

  test('aceita todos os estados definidos pelo backend', () {
    const statuses = {
      'WAITING': OperationalTicketStatus.waiting,
      'CALLED': OperationalTicketStatus.called,
      'IN_SERVICE': OperationalTicketStatus.inService,
      'COMPLETED': OperationalTicketStatus.completed,
      'CANCELLED': OperationalTicketStatus.cancelled,
      'NO_SHOW': OperationalTicketStatus.noShow,
    };

    for (final entry in statuses.entries) {
      expect(
        OperationalTicketModel.fromJson(_ticketJson(status: entry.key)).status,
        entry.value,
      );
    }
  });

  test('rejeita status, campos obrigatórios e tipos incompatíveis', () {
    expect(
      () => OperationalTicketModel.fromJson(
        _ticketJson(status: 'UNKNOWN'),
      ),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson({..._ticketJson()..remove('id')}),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'ticketNumber': '14',
      }),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'calledAt': 123,
      }),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'calledByAttendantId': 123,
      }),
      throwsFormatException,
    );
  });

  test('rejeita data civil ou timestamp inválido e campo de evento ausente',
      () {
    expect(
      () => OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'serviceDate': '2026-02-30',
      }),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'createdAt': '2026-12-01T10:00:00',
      }),
      throwsFormatException,
    );
    expect(
      () => OperationalTicketModel.fromJson(
        _ticketJson()..remove('noShowAt'),
      ),
      throwsFormatException,
    );
  });
}
