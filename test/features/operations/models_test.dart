import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';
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

  test('meetingUrl é opcional e validado quando presente', () {
    expect(OperationalTicketModel.fromJson(_ticketJson()).meetingUrl, isNull);
    expect(
      OperationalTicketModel.fromJson({..._ticketJson(), 'meetingUrl': null})
          .meetingUrl,
      isNull,
    );
    expect(
      OperationalTicketModel.fromJson({
        ..._ticketJson(),
        'meetingUrl': 'https://meet.google.com/abc-defg-hij',
      }).meetingUrl,
      'https://meet.google.com/abc-defg-hij',
    );
    for (final invalid in [
      'http://meet.google.com/abc-defg-hij',
      'https://zoom.us/j/123',
      'https://user:pass@meet.google.com/abc',
      42,
    ]) {
      expect(
        () => OperationalTicketModel.fromJson({
          ..._ticketJson(),
          'meetingUrl': invalid,
        }),
        throwsFormatException,
        reason: '$invalid',
      );
    }
  });

  test('converte o link da reunião e rejeita respostas inválidas', () {
    final link = MeetingLinkModel.fromJson({
      'ticketId': '33333333-3333-4333-8333-333333333333',
      'meetingUrl': 'https://meet.google.com/abc-defg-hij',
      'meetingUrlUpdatedAt': '2026-12-01T10:30:00.000Z',
      'meetingUrlUpdatedBy': '22222222-2222-4222-8222-222222222222',
    });
    expect(link.ticketId, '33333333-3333-4333-8333-333333333333');
    expect(link.meetingUrl, 'https://meet.google.com/abc-defg-hij');
    expect(link.updatedAt, DateTime.utc(2026, 12, 1, 10, 30));

    final valid = {
      'ticketId': '1',
      'meetingUrl': 'https://meet.google.com/abc-defg-hij',
      'meetingUrlUpdatedAt': '2026-12-01T10:30:00.000Z',
    };
    for (final invalid in [
      {...valid, 'ticketId': ''},
      {...valid, 'meetingUrl': 'https://example.com/abc'},
      {...valid, 'meetingUrlUpdatedAt': 'ontem'},
      Map.of(valid)..remove('meetingUrlUpdatedAt'),
    ]) {
      expect(
        () => MeetingLinkModel.fromJson(invalid),
        throwsFormatException,
      );
    }
  });

  test('isGoogleMeetUrl segue a regra do backend', () {
    expect(isGoogleMeetUrl('https://meet.google.com/abc-defg-hij'), isTrue);
    expect(isGoogleMeetUrl('  https://meet.google.com/abc-defg-hij '), isTrue);
    expect(isGoogleMeetUrl('http://meet.google.com/abc-defg-hij'), isFalse);
    expect(isGoogleMeetUrl('https://meet.google.com.evil.com/abc'), isFalse);
    expect(isGoogleMeetUrl('https://a:b@meet.google.com/abc'), isFalse);
    expect(isGoogleMeetUrl('meet.google.com/abc'), isFalse);
  });
}
