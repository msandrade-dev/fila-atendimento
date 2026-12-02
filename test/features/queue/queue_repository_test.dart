import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_support.dart';

void main() {
  test('consulta filas e retorna ACTIVE e INACTIVE', () async {
    late Uri requestedUri;
    late String requestedMethod;
    final client = MockClient((request) async {
      requestedUri = request.url;
      requestedMethod = request.method;
      return http.Response(
        jsonEncode([
          queueJson(),
          queueJson(
            id: '33333333-3333-4333-8333-333333333333',
            status: 'INACTIVE',
          ),
        ]),
        200,
      );
    });
    final repository = QueueRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000/v1'),
        client: client,
      ),
    );

    final queues = await repository.findQueues();

    expect(requestedMethod, 'GET');
    expect(requestedUri.path, '/v1/queues');
    expect(queues, hasLength(2));
    expect(queues.map((queue) => queue.status), [
      QueueStatus.active,
      QueueStatus.inactive,
    ]);
    client.close();
  });

  test('findActiveQueues continua retornando somente filas ACTIVE', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode([
          queueJson(),
          queueJson(
            id: '33333333-3333-4333-8333-333333333333',
            status: 'INACTIVE',
          ),
        ]),
        200,
      ),
    );
    final repository = QueueRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    );

    final queues = await repository.findActiveQueues();

    expect(queues, hasLength(1));
    expect(queues.single.status, QueueStatus.active);
    client.close();
  });

  test('rejeita resposta de filas que não é uma lista', () async {
    final client = MockClient(
      (_) async => http.Response('{"queues":[]}', 200),
    );
    final repository = QueueRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    );

    await expectLater(repository.findQueues(), throwsFormatException);
    client.close();
  });
}
