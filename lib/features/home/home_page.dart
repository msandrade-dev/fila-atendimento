import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/auth/attendant_access_page.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/queue/data/meeting_link_launcher.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:fila_atendimento/features/queue/queue_page.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.controller,
    required this.authController,
    required this.operationsController,
    required this.meetingLinkLauncher,
    this.attendantManagementController,
    this.queueManagementController,
    super.key,
  });

  final QueueController controller;
  final AuthController authController;
  final OperationsController operationsController;
  final MeetingLinkLauncher meetingLinkLauncher;
  final AttendantManagementController? attendantManagementController;
  final QueueManagementController? queueManagementController;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    super.initState();
    widget.controller.initialize();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fila de Atendimento'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Atendimento Smart',
                    key: const Key('app-name'),
                    style: Theme.of(context).textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Filas organizadas. Atendimento eficiente.',
                    key: Key('app-slogan'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Entre em uma fila e acompanhe seu atendimento sem criar uma conta.',
                    key: Key('app-description'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SignalBuilder(
                    builder: (context) {
                      final ticket = widget.controller.ticket.value;
                      final isRestoring =
                          widget.controller.isRestoringSession.value;
                      final sessionState = widget.controller.sessionState.value;
                      final sessionMessage =
                          widget.controller.sessionMessage.value;
                      return Column(
                        children: [
                          if (isRestoring) ...[
                            const CircularProgressIndicator(),
                            const SizedBox(height: 12),
                            const Text('Verificando seu ticket salvo...'),
                          ],
                          if (sessionMessage != null) ...[
                            Text(
                              sessionMessage,
                              key: const Key('session-error'),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            if (sessionState ==
                                    ClientSessionState.restoreFailed ||
                                sessionState ==
                                    ClientSessionState.storageReadFailed)
                              TextButton.icon(
                                key: const Key('retry-session-button'),
                                onPressed: isRestoring
                                    ? null
                                    : widget.controller.restoreSession,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Tentar restaurar sessão'),
                              )
                            else if (sessionState ==
                                ClientSessionState.credentialPersistencePending)
                              TextButton.icon(
                                key: const Key(
                                    'retry-persist-credential-button'),
                                onPressed: widget
                                        .controller.isPersistingCredential.value
                                    ? null
                                    : widget.controller.retryPersistCredential,
                                icon: const Icon(Icons.save_outlined),
                                label:
                                    const Text('Salvar credencial novamente'),
                              )
                            else if (sessionState ==
                                    ClientSessionState
                                        .rejectedCredentialCleanupPending ||
                                sessionState ==
                                    ClientSessionState
                                        .cancellationCleanupPending)
                              TextButton.icon(
                                key: const Key(
                                    'retry-cleanup-credential-button'),
                                onPressed: widget
                                        .controller.isCleaningCredential.value
                                    ? null
                                    : widget.controller.retryCredentialCleanup,
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('Limpar credencial'),
                              ),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              key: const Key('open-queue-button'),
                              onPressed: isRestoring
                                  ? null
                                  : () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (context) => QueuePage(
                                            controller: widget.controller,
                                            meetingLinkLauncher:
                                                widget.meetingLinkLauncher,
                                          ),
                                        ),
                                      );
                                    },
                              icon: Icon(
                                ticket == null
                                    ? Icons.queue_outlined
                                    : Icons.confirmation_number_outlined,
                              ),
                              label: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('Sou cliente'),
                                  Text(
                                    ticket == null
                                        ? sessionState ==
                                                ClientSessionState.noCredential
                                            ? 'Consultar filas disponíveis'
                                            : 'Ver estado da sessão'
                                        : 'Acompanhar senha ${ticket.ticketNumber}',
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const Key('open-attendant-area-button'),
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) => AttendantAccessPage(
                                      controller: widget.authController,
                                      operationsController:
                                          widget.operationsController,
                                      attendantManagementController:
                                          widget.attendantManagementController,
                                      queueManagementController:
                                          widget.queueManagementController,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.support_agent_outlined),
                              label: const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Sou atendente'),
                                  Text('Acessar área do atendente'),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
