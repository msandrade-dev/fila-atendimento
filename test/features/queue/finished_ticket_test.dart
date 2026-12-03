import 'dart:convert';

import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/features/queue/queue_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_support.dart';

MockClient _backend(String ticketStatus, {List<String>? requests}) {
  return MockClient((request) async {
    requests?.add('${request.method} ${request.url.path}');
    if (request.url.path == '/queues') {
      return http.Response(jsonEncode([queueJson()]), 200);
    }
    if (request.url.path == '/tickets/me') {
      return http.Response(
        jsonEncode(ticketJson(status: ticketStatus, position: null)),
        200,
      );
    }
    if (request.method == 'POST' &&
        request.url.path == '/queues/$testQueueId/tickets') {
      return http.Response(jsonEncode(ticketCreationJson()), 201);
    }
    return http.Response('{}', 404);
  });
}

Future<(QueueController, MemoryClientTokenStorage)> _restored(
  MockClient client,
) async {
  final storage = MemoryClientTokenStorage()..token = testAccessToken;
  final controller = controllerFor(client: client, tokenStorage: storage);
  await controller.initialize();
  return (controller, storage);
}

void main() {
  group('QueueController.releaseFinishedTicket', () {
    for (final status in ['COMPLETED', 'NO_SHOW', 'CANCELLED']) {
      test('libera a credencial do ticket $status e carrega as filas',
          () async {
        final client = _backend(status);
        addTearDown(client.close);
        final (controller, storage) = await _restored(client);
        expect(controller.hasFinishedTicket, isTrue);
        expect(controller.canJoinQueue, isFalse);

        await controller.releaseFinishedTicket();

        expect(storage.token, isNull);
        expect(controller.ticket.value, isNull);
        expect(controller.sessionState.value, ClientSessionState.noCredential);
        expect(controller.queues.value, hasLength(1));
        expect(controller.canJoinQueue, isTrue);
      });
    }

    test('não libera ticket em andamento', () async {
      final client = _backend('WAITING');
      addTearDown(client.close);
      final (controller, storage) = await _restored(client);

      await controller.releaseFinishedTicket();

      expect(controller.hasFinishedTicket, isFalse);
      expect(storage.deletes, 0);
      expect(storage.token, testAccessToken);
      expect(controller.ticket.value, isNotNull);
    });

    test('falha ao apagar mantém o ticket e permite tentar de novo', () async {
      final client = _backend('COMPLETED');
      addTearDown(client.close);
      final (controller, storage) = await _restored(client);
      storage.deleteFailuresRemaining = 1;

      await controller.releaseFinishedTicket();

      expect(controller.ticket.value, isNotNull);
      expect(controller.sessionState.value, ClientSessionState.restored);
      expect(
        controller.actionError.value,
        'Não foi possível liberar a senha encerrada. Tente novamente.',
      );
      expect(controller.isCleaningCredential.value, isFalse);

      await controller.releaseFinishedTicket();

      expect(storage.token, isNull);
      expect(controller.ticket.value, isNull);
      expect(controller.actionError.value, isNull);
    });
  });

  group('QueuePage com atendimento encerrado', () {
    Future<void> pump(WidgetTester tester, QueueController controller) async {
      await tester.pumpWidget(
        MaterialApp(
          home: QueuePage(
            controller: controller,
            meetingLinkLauncher: RecordingMeetingLinkLauncher(),
            autoRefreshInterval: null,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('pega nova senha e volta a poder entrar em uma fila',
        (tester) async {
      final requests = <String>[];
      final client = _backend('COMPLETED', requests: requests);
      addTearDown(client.close);
      final (controller, storage) = await _restored(client);
      await pump(tester, controller);

      expect(find.text('Status: Concluído'), findsOneWidget);
      expect(find.byKey(const Key('ticket-finished-notice')), findsOneWidget);
      expect(find.byKey(const Key('cancel-ticket-button')), findsNothing);

      await tester.tap(find.byKey(const Key('new-ticket-button')));
      await tester.pumpAndSettle();

      expect(storage.token, isNull);
      expect(find.text('Filas disponíveis'), findsOneWidget);
      expect(find.text('Recepção'), findsOneWidget);
      final joinButton = tester.widget<FilledButton>(
        find.byKey(const Key('join-queue-$testQueueId')),
      );
      expect(joinButton.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('customer-name-field')),
        'Maria Silva',
      );
      await tester.tap(find.byKey(const Key('confirm-join-button')));
      await tester.pumpAndSettle();

      expect(requests, contains('POST /queues/$testQueueId/tickets'));
      expect(find.text('Status: Aguardando'), findsOneWidget);
      expect(storage.token, testAccessToken);
    });

    testWidgets('ausência também oferece nova senha', (tester) async {
      final client = _backend('NO_SHOW');
      addTearDown(client.close);
      final (controller, _) = await _restored(client);
      await pump(tester, controller);

      expect(find.text('Status: Não compareceu'), findsOneWidget);
      expect(find.byKey(const Key('new-ticket-button')), findsOneWidget);
    });

    testWidgets('ticket em andamento não mostra o botão', (tester) async {
      for (final status in ['WAITING', 'CALLED', 'IN_SERVICE']) {
        final client = _backend(status);
        final (controller, _) = await _restored(client);
        await pump(tester, controller);

        expect(
          find.byKey(const Key('new-ticket-button')),
          findsNothing,
          reason: status,
        );
        expect(
          find.byKey(const Key('ticket-finished-notice')),
          findsNothing,
          reason: status,
        );
        client.close();
      }
    });
  });
}
