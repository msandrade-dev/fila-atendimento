import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/features/queue/models/ticket_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'features/queue/test_support.dart';

void main() {
  group('QueueController', () {
    test('entra na fila, aparando o nome e salvando a credencial', () async {
      late http.Request request;
      final client = MockClient((captured) async {
        request = captured;
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final storage = MemoryClientTokenStorage();
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.joinQueue(
        QueueModel.fromJson(queueJson()),
        '  Maria Silva  ',
      );

      expect(jsonDecode(request.body), {'customerName': 'Maria Silva'});
      expect(storage.token, testAccessToken);
      expect(controller.ticket.value?.ticketNumber, 14);
      expect(controller.sessionState.value, ClientSessionState.restored);
      client.close();
    });

    test('não entra sem resolver a ausência de credencial', () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final controller = controllerFor(
        client: client,
        tokenStorage: MemoryClientTokenStorage(),
      );

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Maria');

      expect(requests, 0);
      expect(controller.sessionState.value, ClientSessionState.unresolved);
      expect(controller.actionError.value, contains('sessão'));
      client.close();
    });

    test('não envia nome vazio após confirmar ausência de credencial',
        () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      });
      final controller = controllerFor(
        client: client,
        tokenStorage: MemoryClientTokenStorage(),
      );
      await controller.initialize();

      await controller.joinQueue(QueueModel.fromJson(queueJson()), '  ');

      expect(requests, 0);
      expect(controller.actionError.value, contains('nome'));
      client.close();
    });

    test('restaura ticket pela credencial e compartilha consulta simultânea',
        () async {
      final response = Completer<http.Response>();
      var requests = 0;
      late http.Request request;
      final client = MockClient((captured) {
        requests++;
        request = captured;
        return response.future;
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);

      final firstRestore = controller.restoreSession();
      final concurrentRestore = controller.restoreSession();
      await Future<void>.delayed(Duration.zero);

      expect(identical(firstRestore, concurrentRestore), isTrue);
      expect(requests, 1);
      expect(controller.sessionState.value, ClientSessionState.restoring);
      expect(request.headers['authorization'], 'Bearer $testAccessToken');

      response.complete(http.Response(jsonEncode(ticketJson()), 200));
      await firstRestore;
      expect(controller.ticket.value?.customerName, 'Maria Silva');
      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.isRestoringSession.value, isFalse);
      client.close();
    });

    test('restaura ticket automaticamente na inicialização', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.url.path, '/tickets/me');
        return http.Response(jsonEncode(ticketJson()), 200);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);

      await controller.initialize();

      expect(controller.ticket.value?.id, ticketJson()['id']);
      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(requests, 1);
      client.close();
    });

    test('preserva credencial após erro de rede e bloqueia novo ingresso',
        () async {
      var createRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          throw http.ClientException('sem conexão');
        }
        if (request.url.path.endsWith('/tickets')) {
          createRequests++;
        }
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');

      expect(controller.sessionState.value, ClientSessionState.restoreFailed);
      expect(storage.token, testAccessToken);
      expect(storage.deletes, 0);
      expect(controller.canJoinQueue, isFalse);
      expect(createRequests, 0);
      client.close();
    });

    test('preserva credencial após erro 5xx e bloqueia novo ingresso',
        () async {
      var createRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          return http.Response(
            '{"error":{"code":"INTERNAL_ERROR","message":"Falha do servidor"}}',
            500,
          );
        }
        if (request.url.path.endsWith('/tickets')) {
          createRequests++;
        }
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');

      expect(controller.sessionState.value, ClientSessionState.restoreFailed);
      expect(storage.token, testAccessToken);
      expect(storage.deletes, 0);
      expect(controller.canJoinQueue, isFalse);
      expect(createRequests, 0);
      client.close();
    });

    test('falha de leitura segura bloqueia ingresso até nova leitura',
        () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final storage = MemoryClientTokenStorage()..readFailuresRemaining = 1;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      expect(
          controller.sessionState.value, ClientSessionState.storageReadFailed);
      expect(controller.canJoinQueue, isFalse);
      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');
      expect(requests, 0);

      await controller.restoreSession();

      expect(controller.sessionState.value, ClientSessionState.noCredential);
      expect(controller.canJoinQueue, isTrue);
      expect(storage.reads, 2);
      client.close();
    });

    test('nova tentativa restaura após falha temporária sem apagar token',
        () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        if (lookups == 1) {
          return http.Response(
            '{"error":{"code":"INTERNAL_ERROR","message":"Temporário"}}',
            503,
          );
        }
        return http.Response(jsonEncode(ticketJson()), 200);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      expect(controller.sessionState.value, ClientSessionState.restoreFailed);
      expect(storage.token, testAccessToken);

      await controller.restoreSession();

      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.ticket.value?.ticketNumber, 14);
      expect(storage.token, testAccessToken);
      expect(lookups, 2);
      client.close();
    });

    test('credencial rejeitada é removida sem repetir a consulta', () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        return http.Response(
          '{"error":{"code":"UNAUTHORIZED","message":"Token inválido"}}',
          401,
        );
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);

      await controller.initialize();

      expect(controller.sessionState.value, ClientSessionState.noCredential);
      expect(storage.token, isNull);
      expect(storage.deletes, 1);
      expect(controller.sessionMessage.value, contains('removida'));
      expect(lookups, 1);
      client.close();
    });

    test('falha ao limpar credencial rejeitada permite tentar limpeza de novo',
        () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        return http.Response(
          '{"error":{"code":"UNAUTHORIZED","message":"Token inválido"}}',
          401,
        );
      });
      final storage = MemoryClientTokenStorage()
        ..token = testAccessToken
        ..deleteFailuresRemaining = 1;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      expect(
        controller.sessionState.value,
        ClientSessionState.rejectedCredentialCleanupPending,
      );
      expect(controller.canJoinQueue, isFalse);
      expect(storage.token, testAccessToken);

      await controller.retryCredentialCleanup();

      expect(controller.sessionState.value, ClientSessionState.noCredential);
      expect(storage.token, isNull);
      expect(storage.deletes, 2);
      expect(lookups, 1);
      client.close();
    });

    test('falha de rede conserva estado bloqueado até restauração bem-sucedida',
        () async {
      var lookups = 0;
      final client = MockClient((_) async {
        lookups++;
        if (lookups == 1) {
          throw http.ClientException('sem conexão');
        }
        return http.Response(jsonEncode(ticketJson()), 200);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();
      expect(controller.canJoinQueue, isFalse);

      await controller.restoreSession();

      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.canJoinQueue, isFalse);
      expect(lookups, 2);
      client.close();
    });

    test('resposta inválida na restauração não apaga nem libera a credencial',
        () async {
      final client = MockClient(
        (_) async => http.Response('[]', 200),
      );
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);

      await controller.initialize();

      expect(controller.sessionState.value, ClientSessionState.restoreFailed);
      expect(storage.token, testAccessToken);
      expect(storage.deletes, 0);
      expect(controller.canJoinQueue, isFalse);
      client.close();
    });

    test('criação salva em memória e persiste de novo sem repetir POST',
        () async {
      var createRequests = 0;
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path.endsWith('/tickets')) {
          createRequests++;
          return http.Response(jsonEncode(ticketCreationJson()), 201);
        }
        return http.Response('{}', 404);
      });
      final storage = MemoryClientTokenStorage()..saveFailuresRemaining = 1;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Maria');

      expect(controller.ticket.value?.ticketNumber, 14);
      expect(
        controller.sessionState.value,
        ClientSessionState.credentialPersistencePending,
      );
      expect(controller.canJoinQueue, isFalse);
      expect(controller.sessionMessage.value, contains('não foi salva'));
      expect(controller.sessionMessage.value, isNot(contains(testAccessToken)));
      expect(createRequests, 1);

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');
      expect(createRequests, 1);
      await controller.retryPersistCredential();

      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.ticket.value?.ticketNumber, 14);
      expect(storage.token, testAccessToken);
      expect(storage.writes, 2);
      expect(createRequests, 1);
      client.close();
    });

    test('novo ingresso bloqueado enquanto ticket existente está restaurado',
        () async {
      var createRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          return http.Response(jsonEncode(ticketJson()), 200);
        }
        if (request.method == 'POST') {
          createRequests++;
        }
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');

      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.actionError.value, contains('já possui'));
      expect(storage.token, testAccessToken);
      expect(createRequests, 0);
      client.close();
    });

    test(
        'cancelamento confirmado mantém sucesso e limpa token sem repetir POST',
        () async {
      var cancellationRequests = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          return http.Response(jsonEncode(ticketJson()), 200);
        }
        if (request.url.path == '/tickets/me/cancel') {
          cancellationRequests++;
          return http.Response(
            jsonEncode(ticketJson(status: 'CANCELLED', position: null)),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      final storage = MemoryClientTokenStorage()
        ..token = testAccessToken
        ..deleteFailuresRemaining = 1;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.cancelTicket();

      expect(controller.ticket.value?.status, TicketStatus.cancelled);
      expect(
        controller.sessionState.value,
        ClientSessionState.cancellationCleanupPending,
      );
      expect(controller.successMessage.value, contains('cancelada'));
      expect(controller.sessionMessage.value, contains('limpeza'));
      expect(controller.actionError.value, isNull);
      expect(controller.canJoinQueue, isFalse);
      expect(storage.token, testAccessToken);
      expect(cancellationRequests, 1);

      await controller.cancelTicket();
      await controller.joinQueue(QueueModel.fromJson(queueJson()), 'Outra');
      expect(cancellationRequests, 1);

      await controller.retryCredentialCleanup();

      expect(controller.sessionState.value, ClientSessionState.noCredential);
      expect(controller.ticket.value, isNull);
      expect(storage.token, isNull);
      expect(storage.deletes, 2);
      expect(cancellationRequests, 1);
      client.close();
    });

    test('consulta manual usa credencial persistida', () async {
      var lookups = 0;
      final client = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testAccessToken');
        lookups++;
        return http.Response(jsonEncode(ticketJson()), 200);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);

      await controller.initialize();
      await controller.refreshTicket();

      expect(controller.ticket.value?.position, 1);
      expect(lookups, 2);
      client.close();
    });

    test('bloqueia cancelamento durante consulta e permite cancelar depois',
        () async {
      final refreshResponse = Completer<http.Response>();
      final refreshStarted = Completer<void>();
      var lookups = 0;
      var cancellations = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          lookups++;
          if (lookups == 1) {
            return http.Response(jsonEncode(ticketJson()), 200);
          }
          refreshStarted.complete();
          return refreshResponse.future;
        }
        if (request.url.path == '/tickets/me/cancel') {
          cancellations++;
          return http.Response(
            jsonEncode(ticketJson(status: 'CANCELLED', position: null)),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      final storage = MemoryClientTokenStorage()
        ..token = testAccessToken
        ..deleteFailuresRemaining = 1;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      final refresh = controller.refreshTicket();
      await refreshStarted.future;
      final duplicateRefresh = controller.refreshTicket();

      expect(identical(refresh, duplicateRefresh), isTrue);
      expect(controller.isLoadingTicket.value, isTrue);
      await controller.cancelTicket();
      expect(cancellations, 0);
      expect(controller.sessionState.value, ClientSessionState.restored);

      refreshResponse.complete(
        http.Response(jsonEncode(ticketJson(position: 2)), 200),
      );
      await refresh;
      await duplicateRefresh;

      expect(controller.ticket.value?.position, 2);
      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.isLoadingTicket.value, isFalse);

      await controller.cancelTicket();

      expect(cancellations, 1);
      expect(controller.ticket.value?.status, TicketStatus.cancelled);
      expect(
        controller.sessionState.value,
        ClientSessionState.cancellationCleanupPending,
      );
      client.close();
    });

    test('bloqueia atualização durante cancelamento e atualiza depois da falha',
        () async {
      final cancellationResponse = Completer<http.Response>();
      final cancellationStarted = Completer<void>();
      var lookups = 0;
      var cancellations = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          lookups++;
          if (lookups == 1) {
            return http.Response(jsonEncode(ticketJson()), 200);
          }
          return http.Response(
            jsonEncode(ticketJson(status: 'CALLED', position: null)),
            200,
          );
        }
        if (request.url.path == '/tickets/me/cancel') {
          cancellations++;
          cancellationStarted.complete();
          return cancellationResponse.future;
        }
        return http.Response('{}', 404);
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      final cancellation = controller.cancelTicket();
      await cancellationStarted.future;

      expect(controller.isCancellingTicket.value, isTrue);
      await controller.refreshTicket();
      expect(lookups, 1);
      expect(cancellations, 1);
      expect(controller.ticket.value?.status, TicketStatus.waiting);
      expect(controller.sessionState.value, ClientSessionState.restored);

      cancellationResponse.complete(
        http.Response(
          '{"error":{"code":"TICKET_CONFLICT",'
          '"message":"O ticket não pode ser cancelado neste estado"}}',
          409,
        ),
      );
      await cancellation;

      expect(controller.isCancellingTicket.value, isFalse);
      expect(controller.ticket.value?.status, TicketStatus.waiting);
      expect(controller.sessionState.value, ClientSessionState.restored);

      await controller.refreshTicket();

      expect(lookups, 2);
      expect(controller.ticket.value?.status, TicketStatus.called);
      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(controller.isLoadingTicket.value, isFalse);
      client.close();
    });

    test('preserva erro 409 ao tentar cancelar estado incompatível', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/tickets/me') {
          return http.Response(jsonEncode(ticketJson()), 200);
        }
        return http.Response(
          '{"error":{"code":"TICKET_CONFLICT",'
          '"message":"O ticket não pode ser cancelado neste estado"}}',
          409,
        );
      });
      final storage = MemoryClientTokenStorage()..token = testAccessToken;
      final controller = controllerFor(client: client, tokenStorage: storage);
      await controller.initialize();

      await controller.cancelTicket();

      expect(controller.actionError.value, contains('não pode ser cancelado'));
      expect(storage.token, testAccessToken);
      expect(controller.ticket.value?.status, TicketStatus.waiting);
      expect(controller.sessionState.value, ClientSessionState.restored);
      client.close();
    });

    test('informa falha HTTP ao carregar filas', () async {
      final client = MockClient(
        (_) async => http.Response(
          '{"error":{"code":"INTERNAL_ERROR","message":"Falha do servidor"}}',
          500,
        ),
      );
      final controller = controllerFor(
        client: client,
        tokenStorage: MemoryClientTokenStorage(),
      );

      await controller.loadQueues();

      expect(controller.queueError.value, 'Falha do servidor');
      expect(controller.isLoadingQueues.value, isFalse);
      client.close();
    });
  });
}
