import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'features/queue/test_support.dart';

void main() {
  testWidgets('exibe a tela inicial e orienta o cliente às filas',
      (tester) async {
    final client = MockClient((_) async => http.Response('[]', 200));
    final storage = MemoryClientTokenStorage();
    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(client: client, tokenStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('app-name')), findsOneWidget);
    expect(find.byKey(const Key('open-queue-button')), findsOneWidget);
    expect(find.text('Consultar filas disponíveis'), findsOneWidget);
    client.close();
  });

  testWidgets('entra em fila, consulta ticket e abre o link fornecido pela API',
      (tester) async {
    final storage = MemoryClientTokenStorage();
    final launcher = RecordingMeetingLinkLauncher();
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/queues/$testQueueId/tickets') {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      if (request.url.path == '/tickets/me') {
        return http.Response(
          jsonEncode(
            ticketJson(
              status: 'CALLED',
              position: null,
              meetingUrl: 'https://meet.google.com/abc-defg-hij',
              meetingUrlUpdatedAt: '2026-12-01T12:30:00.000Z',
            ),
          ),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controller,
        meetingLinkLauncher: launcher,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();

    expect(find.text('Recepção'), findsOneWidget);
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      '  Maria Silva  ',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(find.text('Posição: 1'), findsOneWidget);
    expect(find.byKey(const Key('open-meeting-link-button')), findsNothing);
    expect(storage.token, testAccessToken);

    await tester.tap(find.byKey(const Key('refresh-ticket-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-meeting-link-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-meeting-link-button')));
    await tester.pumpAndSettle();
    expect(
      launcher.lastOpenedUri.toString(),
      'https://meet.google.com/abc-defg-hij',
    );
    client.close();
  });

  testWidgets(
      'bloqueia nova entrada durante restauração e permite tentar de novo',
      (tester) async {
    final restorationResponse = Completer<http.Response>();
    var restorationRequests = 0;
    final storage = MemoryClientTokenStorage()..token = testAccessToken;
    final client = MockClient((request) async {
      if (request.url.path == '/tickets/me') {
        restorationRequests++;
        if (restorationRequests == 1) {
          return restorationResponse.future;
        }
        return http.Response(jsonEncode(ticketJson()), 200);
      }
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.url.path.endsWith('/tickets')) {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(
      FilaAtendimentoApp(
        controller: controllerFor(client: client, tokenStorage: storage),
      ),
    );
    await tester.pump();
    expect(find.text('Verificando seu ticket salvo...'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('open-queue-button')))
          .onPressed,
      isNull,
    );

    restorationResponse.complete(
      http.Response(
        '{"error":{"code":"INTERNAL_ERROR","message":"Servidor indisponível"}}',
        503,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    final joinButton = tester.widget<FilledButton>(
      find.byKey(const Key('join-queue-$testQueueId')),
    );
    expect(joinButton.onPressed, isNull);
    expect(find.byKey(const Key('retry-session-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('retry-session-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(restorationRequests, 2);
    expect(storage.token, testAccessToken);
    client.close();
  });

  testWidgets('permite persistir novamente token sem repetir criação',
      (tester) async {
    final storage = MemoryClientTokenStorage()..saveFailuresRemaining = 1;
    var createRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/queues/$testQueueId/tickets') {
        createRequests++;
        return http.Response(jsonEncode(ticketCreationJson()), 201);
      }
      return http.Response('{}', 404);
    });
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(FilaAtendimentoApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      'Maria',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    expect(find.text('Senha 14'), findsOneWidget);
    expect(find.byKey(const Key('session-error')), findsOneWidget);
    expect(
      controller.sessionState.value,
      ClientSessionState.credentialPersistencePending,
    );
    expect(find.byKey(const Key('retry-persist-credential-button')),
        findsOneWidget);
    expect(storage.token, isNull);
    expect(createRequests, 1);

    await tester.tap(find.byKey(const Key('retry-persist-credential-button')));
    await tester.pumpAndSettle();

    expect(controller.sessionState.value, ClientSessionState.restored);
    expect(storage.token, testAccessToken);
    expect(createRequests, 1);
    client.close();
  });

  testWidgets('confirma cancelamento e volta à lista sem manter credencial',
      (tester) async {
    final storage = MemoryClientTokenStorage()..deleteFailuresRemaining = 1;
    var cancellationRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/queues') {
        return http.Response(jsonEncode([queueJson()]), 200);
      }
      if (request.url.path == '/queues/$testQueueId/tickets') {
        return http.Response(jsonEncode(ticketCreationJson()), 201);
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
    final controller = controllerFor(client: client, tokenStorage: storage);

    await tester.pumpWidget(FilaAtendimentoApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-queue-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('join-queue-$testQueueId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('customer-name-field')),
      'Ana',
    );
    await tester.tap(find.byKey(const Key('confirm-join-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cancel-ticket-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-cancel-ticket-button')));
    await tester.pumpAndSettle();

    expect(find.text('Status: Cancelado'), findsOneWidget);
    expect(find.text('Sua senha foi cancelada.'), findsOneWidget);
    expect(find.byKey(const Key('retry-cleanup-credential-button')),
        findsOneWidget);
    expect(storage.token, testAccessToken);
    expect(cancellationRequests, 1);

    await tester.tap(find.byKey(const Key('retry-cleanup-credential-button')));
    await tester.pumpAndSettle();

    expect(storage.token, isNull);
    expect(find.text('Recepção'), findsOneWidget);
    expect(find.text('Sua senha foi cancelada e a credencial foi removida.'),
        findsOneWidget);
    expect(cancellationRequests, 1);
    client.close();
  });
}
