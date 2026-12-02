import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_support.dart';

void main() {
  test('envia nome aparado e interpreta ticket e token criados', () async {
    late http.Request request;
    final client = MockClient((captured) async {
      request = captured;
      return http.Response(jsonEncode(ticketCreationJson()), 201);
    });
    final repository = TicketRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    );

    final result = await repository.create(
      queueId: testQueueId,
      customerName: '  Maria Silva  ',
    );

    expect(request.method, 'POST');
    expect(request.url.path, '/queues/$testQueueId/tickets');
    expect(jsonDecode(request.body), {'customerName': 'Maria Silva'});
    expect(result.ticket.ticketNumber, 14);
    expect(result.accessToken, testAccessToken);
    client.close();
  });

  test('consulta e cancela o próprio ticket usando Bearer', () async {
    final methods = <String>[];
    final paths = <String>[];
    final client = MockClient((request) async {
      methods.add(request.method);
      paths.add(request.url.path);
      expect(request.headers['authorization'], 'Bearer $testAccessToken');
      return http.Response(jsonEncode(ticketJson()), 200);
    });
    final repository = TicketRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    );

    await repository.findMine(testAccessToken);
    await repository.cancelMine(testAccessToken);

    expect(methods, ['GET', 'POST']);
    expect(paths, ['/tickets/me', '/tickets/me/cancel']);
    client.close();
  });

  test('preserva erro HTTP do backend ao cancelar estado incompatível',
      () async {
    final client = MockClient(
      (_) async => http.Response(
        '{"error":{"code":"TICKET_CONFLICT",'
        '"message":"O ticket não pode ser cancelado neste estado"}}',
        409,
      ),
    );
    final repository = TicketRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    );

    await expectLater(
      repository.cancelMine(testAccessToken),
      throwsA(
        isA<ApiException>()
            .having((error) => error.kind, 'kind', ApiErrorKind.conflict)
            .having((error) => error.code, 'code', 'TICKET_CONFLICT'),
      ),
    );
    client.close();
  });
}
