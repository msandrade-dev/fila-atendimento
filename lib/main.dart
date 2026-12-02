import 'dart:async';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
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
    this.authController,
    this.meetingLinkLauncher,
  });

  final QueueController? controller;
  final AuthController? authController;
  final MeetingLinkLauncher? meetingLinkLauncher;

  @override
  State<FilaAtendimentoApp> createState() => _FilaAtendimentoAppState();
}

class _FilaAtendimentoAppState extends State<FilaAtendimentoApp> {
  late final QueueController _controller;
  late final AuthController _authController;
  late final MeetingLinkLauncher _meetingLinkLauncher;
  ApiClient? _ownedApiClient;

  @override
  void initState() {
    super.initState();
    _meetingLinkLauncher =
        widget.meetingLinkLauncher ?? UrlLauncherMeetingLinkLauncher();
    final suppliedController = widget.controller;
    final suppliedAuthController = widget.authController;
    if (suppliedController != null && suppliedAuthController != null) {
      _controller = suppliedController;
      _authController = suppliedAuthController;
    } else {
      final apiClient = ApiClient(config: ApiConfig());
      _ownedApiClient = apiClient;
      _controller = suppliedController ??
          QueueController(
            queueRepository: QueueRepository(apiClient),
            ticketRepository: TicketRepository(apiClient),
            tokenStorage: FlutterSecureClientTokenStorage(),
          );
      _authController = suppliedAuthController ??
          AuthController(
            authRepository: AuthRepository(apiClient),
            tokenStorage: FlutterSecureAttendantTokenStorage(),
          );
    }

    _startAttendantSessionRestoration();
  }

  void _startAttendantSessionRestoration() {
    unawaited(_initializeAttendantSession());
  }

  Future<void> _initializeAttendantSession() async {
    try {
      await _authController.initialize();
    } catch (_, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError(
            'Falha inesperada ao inicializar a autenticação do atendente.',
          ),
          stack: stackTrace,
          library: 'fila-atendimento',
          context: ErrorDescription(
            'ao restaurar a sessão do atendente em segundo plano',
          ),
        ),
      );
    }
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
        authController: _authController,
        meetingLinkLauncher: _meetingLinkLauncher,
      ),
    );
  }
}
