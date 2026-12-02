import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/home/home_page.dart';
import 'package:fila_atendimento/features/queue/data/client_token_storage.dart';
import 'package:fila_atendimento/features/queue/data/meeting_link_launcher.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/theme/atendimento_smart_theme.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const FilaAtendimentoApp());
}

class FilaAtendimentoApp extends StatefulWidget {
  const FilaAtendimentoApp({
    super.key,
    this.controller,
    this.meetingLinkLauncher,
  });

  final QueueController? controller;
  final MeetingLinkLauncher? meetingLinkLauncher;

  @override
  State<FilaAtendimentoApp> createState() => _FilaAtendimentoAppState();
}

class _FilaAtendimentoAppState extends State<FilaAtendimentoApp> {
  late final QueueController _controller;
  late final MeetingLinkLauncher _meetingLinkLauncher;
  ApiClient? _ownedApiClient;

  @override
  void initState() {
    super.initState();
    _meetingLinkLauncher =
        widget.meetingLinkLauncher ?? UrlLauncherMeetingLinkLauncher();
    final suppliedController = widget.controller;
    if (suppliedController != null) {
      _controller = suppliedController;
      return;
    }

    final apiClient = ApiClient(config: ApiConfig());
    _ownedApiClient = apiClient;
    _controller = QueueController(
      queueRepository: QueueRepository(apiClient),
      ticketRepository: TicketRepository(apiClient),
      tokenStorage: FlutterSecureClientTokenStorage(),
    );
  }

  @override
  void dispose() {
    _ownedApiClient?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fila de Atendimento',
      theme: AtendimentoSmartTheme.light(),
      home: HomePage(
        controller: _controller,
        meetingLinkLauncher: _meetingLinkLauncher,
      ),
    );
  }
}
