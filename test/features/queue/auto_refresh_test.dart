import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/features/queue/models/ticket_model.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/features/queue/queue_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_support.dart';

const _interval = Duration(seconds: 5);

/// Backend falso cujo ticket e filas podem ser trocados durante o teste.
class _FakeBackend {
  Map<String, dynamic> ticket = ticketJson();
  List<Map<String, dynamic>> queues = [queueJson()];
  Completer<http.Response>? heldTicketResponse;
  final requests = <String>[];

  late final client = MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    if (request.url.path == '/queues') {
      return http.Response(jsonEncode(queues), 200);
    }
    if (request.url.path == '/tickets/me/cancel') {
      return http.Response(jsonEncode(ticketJson(status: 'CANCELLED')), 200);
    }
    if (request.url.path == '/tickets/me') {
      final held = heldTicketResponse;
      if (held != null) {
        heldTicketResponse = null;
        return held.future;
      }
      return http.Response(jsonEncode(ticket), 200);
    }
    return http.Response('{}', 404);
  });

  int count(String request) => requests.where((r) => r == request).length;
}

Future<QueueController> _restoredController(_FakeBackend backend) async {
  final controller = controllerFor(
    client: backend.client,
    tokenStorage: MemoryClientTokenStorage()..token = testAccessToken,
  );
  await controller.initialize();
  return controller;
}

Widget _page(QueueController controller, {Duration? interval = _interval}) {
  return MaterialApp(
    home: QueuePage(
      controller: controller,
      meetingLinkLauncher: RecordingMeetingLinkLauncher(),
      autoRefreshInterval: interval,
    ),
  );
}

void main() {
  group('QueueController', () {
    test('consulta silenciosa não mostra carregamento', () async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);
      final response = Completer<http.Response>();
      backend.heldTicketResponse = response;

      final refresh = controller.refreshTicket(silent: true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.isLoadingTicket.value, isFalse);
      expect(controller.ticket.value?.status, TicketStatus.waiting);

      response.complete(
        http.Response(
          jsonEncode(ticketJson(status: 'CALLED', position: null)),
          200,
        ),
      );
      await refresh;

      expect(controller.ticket.value?.status, TicketStatus.called);
      expect(controller.isLoadingTicket.value, isFalse);
    });

    test('resposta antiga não traz de volta o ticket cancelado', () async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);
      final staleResponse = Completer<http.Response>();
      backend.heldTicketResponse = staleResponse;

      final refresh = controller.refreshTicket(silent: true);
      await controller.cancelTicket();
      expect(controller.ticket.value, isNull);
      expect(controller.sessionState.value, ClientSessionState.noCredential);

      staleResponse.complete(http.Response(jsonEncode(ticketJson()), 200));
      await refresh;

      expect(controller.ticket.value, isNull);
      expect(controller.sessionState.value, ClientSessionState.noCredential);
    });

    test('falha silenciosa mantém o ticket e o erro some depois', () async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);
      final failed = Completer<http.Response>()
        ..complete(http.Response('{}', 500));
      backend.heldTicketResponse = failed;

      await controller.refreshTicket(silent: true);
      expect(controller.ticket.value?.ticketNumber, 14);
      expect(controller.ticketError.value, isNotNull);

      await controller.refreshTicket(silent: true);
      expect(controller.ticketError.value, isNull);
    });

    test('ticket encerrado não é considerado em andamento', () async {
      final backend = _FakeBackend()
        ..ticket = ticketJson(status: 'COMPLETED', position: null);
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);

      expect(controller.hasTicketInProgress, isFalse);
    });
  });

  group('QueuePage', () {
    testWidgets('atualiza o ticket sozinho e mostra o link da reunião',
        (tester) async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);

      await tester.pumpWidget(_page(controller));
      await tester.pump();
      expect(find.text('Status: Aguardando'), findsOneWidget);
      expect(
        find.byKey(const Key('ticket-auto-refresh-notice')),
        findsOneWidget,
      );

      backend.ticket = ticketJson(
        status: 'CALLED',
        position: null,
        meetingUrl: 'https://meet.google.com/abc-defg-hij',
        meetingUrlUpdatedAt: '2026-12-01T10:05:00.000Z',
      );
      await tester.pump(_interval);
      await tester.pump();

      expect(find.text('Status: Chamado'), findsOneWidget);
      expect(find.byKey(const Key('meeting-link-card')), findsOneWidget);
      // A atualização automática não troca o ícone do botão por carregamento.
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('para de consultar quando o atendimento termina',
        (tester) async {
      final backend = _FakeBackend()
        ..ticket = ticketJson(status: 'COMPLETED', position: null);
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);
      final before = backend.count('GET /tickets/me');

      await tester.pumpWidget(_page(controller));
      await tester.pump(_interval * 3);

      expect(backend.count('GET /tickets/me'), before);
      expect(find.byKey(const Key('ticket-auto-refresh-notice')), findsNothing);
    });

    testWidgets('sem ticket, mantém a lista de filas atualizada',
        (tester) async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = controllerFor(
        client: backend.client,
        tokenStorage: MemoryClientTokenStorage(),
      );
      await controller.initialize();

      await tester.pumpWidget(_page(controller));
      await tester.pump();
      expect(find.text('Caixa'), findsNothing);

      backend.queues = [
        queueJson(),
        {
          ...queueJson(id: '33333333-3333-4333-8333-333333333333'),
          'name': 'Caixa'
        },
      ];
      await tester.pump(_interval);
      await tester.pump();

      expect(find.text('Caixa'), findsOneWidget);
    });

    testWidgets('pausa com o app em segundo plano e atualiza ao voltar',
        (tester) async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);

      await tester.pumpWidget(_page(controller));
      await tester.pump();
      final before = backend.count('GET /tickets/me');

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump(_interval * 3);
      expect(backend.count('GET /tickets/me'), before);

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(backend.count('GET /tickets/me'), before + 1);

      await tester.pump(_interval);
      expect(backend.count('GET /tickets/me'), before + 2);
    });

    testWidgets('intervalo nulo desativa a atualização automática',
        (tester) async {
      final backend = _FakeBackend();
      addTearDown(backend.client.close);
      final controller = await _restoredController(backend);
      final before = backend.count('GET /tickets/me');

      await tester.pumpWidget(_page(controller, interval: null));
      await tester.pump(const Duration(minutes: 1));

      expect(backend.count('GET /tickets/me'), before);
      expect(find.byKey(const Key('ticket-auto-refresh-notice')), findsNothing);
    });
  });
}
