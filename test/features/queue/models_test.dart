import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/features/queue/models/ticket_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  group('QueueModel', () {
    test('converte os campos do contrato JSON da fila', () {
      final queue = QueueModel.fromJson(queueJson());

      expect(queue.name, 'Recepção');
      expect(queue.status, QueueStatus.active);
      expect(queue.description, 'Atendimento geral');
      expect(queue.createdAt, DateTime.utc(2026, 12, 1, 10));
      expect(queue.updatedAt, DateTime.utc(2026, 12, 1, 10));
    });

    test('aceita descrição nula e fila inativa', () {
      final queue = QueueModel.fromJson({
        ...queueJson(status: 'INACTIVE'),
        'description': null,
      });

      expect(queue.description, isNull);
      expect(queue.status, QueueStatus.inactive);
    });

    test('rejeita status ou campos obrigatórios inválidos', () {
      expect(
        () => QueueModel.fromJson({...queueJson(), 'status': 'OPEN'}),
        throwsFormatException,
      );
      expect(
        () => QueueModel.fromJson({...queueJson()..remove('id')}),
        throwsFormatException,
      );
      expect(
        () => QueueModel.fromJson({...queueJson(), 'createdAt': 'amanhã'}),
        throwsFormatException,
      );
    });
  });

  group('TicketModel', () {
    test('converte ticket sem posição e sem link', () {
      final ticket = TicketModel.fromJson(ticketJson(position: null));

      expect(ticket.ticketNumber, 14);
      expect(ticket.status, TicketStatus.waiting);
      expect(ticket.position, isNull);
      expect(ticket.meetingUrl, isNull);
      expect(ticket.meetingUrlUpdatedAt, isNull);
    });

    test('lê link e horário sem expor campos internos de auditoria', () {
      final ticket = TicketModel.fromJson({
        ...ticketJson(
          status: 'CALLED',
          position: null,
          meetingUrl: 'https://meet.google.com/abc-defg-hij',
          meetingUrlUpdatedAt: '2026-12-01T12:30:00.000Z',
        ),
        'meetingUrlUpdatedBy': 'attendant-private-id',
      });

      expect(ticket.meetingUrl, 'https://meet.google.com/abc-defg-hij');
      expect(ticket.meetingUrlUpdatedAt, '2026-12-01T12:30:00.000Z');
      expect(ticket.toString(), isNot(contains('attendant-private-id')));
    });

    test('rejeita formatos incompatíveis e URL que não é Meet HTTPS', () {
      expect(
        () => TicketModel.fromJson({...ticketJson(), 'position': '1'}),
        throwsFormatException,
      );
      expect(
        () => TicketModel.fromJson({
          ...ticketJson(),
          'meetingUrl': 'http://meet.google.com/abc',
        }),
        throwsFormatException,
      );
    });

    test('converte a resposta de criação com credencial privada', () {
      final result = TicketCreationResult.fromJson(ticketCreationJson());

      expect(result.ticket.ticketNumber, 14);
      expect(result.accessToken, testAccessToken);
    });

    test('rejeita resposta de criação sem token ou ticket', () {
      expect(
        () => TicketCreationResult.fromJson({'ticket': ticketJson()}),
        throwsFormatException,
      );
      expect(
        () => TicketCreationResult.fromJson({
          'ticket': 'inválido',
          'accessToken': testAccessToken,
        }),
        throwsFormatException,
      );
    });
  });
}
