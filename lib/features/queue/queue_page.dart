import 'package:fila_atendimento/core/refresh/periodic_refresh.dart';
import 'package:fila_atendimento/features/queue/data/meeting_link_launcher.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/features/queue/models/ticket_model.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals_flutter/signals_flutter.dart';

class QueuePage extends StatefulWidget {
  const QueuePage({
    required this.controller,
    required this.meetingLinkLauncher,
    this.autoRefreshInterval = const Duration(seconds: 10),
    super.key,
  });

  final QueueController controller;
  final MeetingLinkLauncher meetingLinkLauncher;

  /// Intervalo da atualização automática do ticket e da lista de filas.
  /// `null` desativa a atualização automática.
  final Duration? autoRefreshInterval;

  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  PeriodicRefresh? _autoRefresh;

  @override
  void initState() {
    super.initState();
    if (widget.controller.ticket.value == null) {
      widget.controller.loadQueues();
    }
    final interval = widget.autoRefreshInterval;
    if (interval != null) {
      _autoRefresh = PeriodicRefresh(
        interval: interval,
        onTick: _refreshAutomatically,
      )..start();
    }
  }

  @override
  void dispose() {
    _autoRefresh?.dispose();
    super.dispose();
  }

  /// Com um ticket em andamento, acompanha sua situação; sem ticket, mantém a
  /// lista de filas atualizada.
  Future<void> _refreshAutomatically() {
    final controller = widget.controller;
    if (controller.hasTicketInProgress) {
      return controller.refreshTicket(silent: true);
    }
    if (controller.ticket.value == null &&
        controller.sessionState.value == ClientSessionState.noCredential) {
      return controller.loadQueues(silent: true);
    }
    return Future<void>.value();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meu atendimento'),
      ),
      body: SafeArea(
        child: SignalBuilder(
          builder: (context) {
            final ticket = widget.controller.ticket.value;
            if (widget.controller.isRestoringSession.value && ticket == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (ticket != null) {
              return _TicketView(
                controller: widget.controller,
                ticket: ticket,
                meetingLinkLauncher: widget.meetingLinkLauncher,
                isAutoRefreshEnabled: _autoRefresh != null,
              );
            }
            return _QueueList(
              controller: widget.controller,
              onJoinQueue: _joinQueue,
            );
          },
        ),
      ),
    );
  }

  Future<void> _joinQueue(QueueModel queue) async {
    final customerName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _JoinQueueDialog(queueName: queue.name),
    );
    if (customerName != null) {
      await widget.controller.joinQueue(queue, customerName);
    }
  }
}

class _JoinQueueDialog extends StatefulWidget {
  const _JoinQueueDialog({required this.queueName});

  final String queueName;

  @override
  State<_JoinQueueDialog> createState() => _JoinQueueDialogState();
}

class _JoinQueueDialogState extends State<_JoinQueueDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Entrar em ${widget.queueName}'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          key: const Key('customer-name-field'),
          controller: _nameController,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Seu nome',
            border: OutlineInputBorder(),
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Informe seu nome.'
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Voltar'),
        ),
        FilledButton(
          key: const Key('confirm-join-button'),
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(_nameController.text);
            }
          },
          child: const Text('Entrar na fila'),
        ),
      ],
    );
  }
}

class _QueueList extends StatelessWidget {
  const _QueueList({
    required this.controller,
    required this.onJoinQueue,
  });

  final QueueController controller;
  final ValueChanged<QueueModel> onJoinQueue;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) => _buildQueueList(context),
    );
  }

  Widget _buildQueueList(BuildContext context) {
    final sessionState = controller.sessionState.value;
    final queueError = controller.queueError.value;
    final actionError = controller.actionError.value;
    final successMessage = controller.successMessage.value;
    final queues = controller.queues.value;
    final sessionMessage = controller.sessionMessage.value;

    return RefreshIndicator(
      onRefresh: controller.loadQueues,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Filas disponíveis',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text('Escolha uma fila ativa para receber sua senha.'),
          if (sessionMessage != null) ...[
            const SizedBox(height: 16),
            _MessageCard(
              message: sessionMessage,
              key: const Key('session-error'),
            ),
          ],
          if (sessionState == ClientSessionState.restoreFailed ||
              sessionState == ClientSessionState.storageReadFailed) ...[
            TextButton.icon(
              key: const Key('retry-session-button'),
              onPressed: controller.isRestoringSession.value
                  ? null
                  : controller.restoreSession,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar restaurar sessão'),
            ),
          ],
          if (sessionState ==
                  ClientSessionState.rejectedCredentialCleanupPending ||
              sessionState ==
                  ClientSessionState.cancellationCleanupPending) ...[
            TextButton.icon(
              key: const Key('retry-cleanup-credential-button'),
              onPressed: controller.isCleaningCredential.value
                  ? null
                  : controller.retryCredentialCleanup,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Limpar credencial'),
            ),
          ],
          if (actionError != null) ...[
            const SizedBox(height: 16),
            _MessageCard(message: actionError, key: const Key('action-error')),
          ],
          if (successMessage != null) ...[
            const SizedBox(height: 16),
            _MessageCard(
              message: successMessage,
              isSuccess: true,
              key: const Key('success-message'),
            ),
          ],
          if (queueError != null) ...[
            const SizedBox(height: 16),
            _MessageCard(message: queueError, key: const Key('queue-error')),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('retry-queues-button'),
                onPressed: controller.loadQueues,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ),
          ],
          if (controller.isLoadingQueues.value && queues.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (queueError == null && queues.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Text(
                'Não há filas ativas disponíveis no momento.',
                key: Key('empty-queues'),
                textAlign: TextAlign.center,
              ),
            )
          else
            ...queues.map(
              (queue) => Card(
                child: ListTile(
                  title: Text(queue.name),
                  subtitle: queue.description == null
                      ? null
                      : Text(queue.description!),
                  trailing: controller.isJoiningQueue.value
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : FilledButton(
                          key: Key('join-queue-${queue.id}'),
                          onPressed: controller.canJoinQueue
                              ? () => onJoinQueue(queue)
                              : null,
                          child: const Text('Entrar'),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TicketView extends StatelessWidget {
  const _TicketView({
    required this.controller,
    required this.ticket,
    required this.meetingLinkLauncher,
    required this.isAutoRefreshEnabled,
  });

  final QueueController controller;
  final TicketModel ticket;
  final MeetingLinkLauncher meetingLinkLauncher;
  final bool isAutoRefreshEnabled;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) => _buildTicketView(context),
    );
  }

  Widget _buildTicketView(BuildContext context) {
    final sessionState = controller.sessionState.value;
    final actionError = controller.actionError.value;
    final ticketError = controller.ticketError.value;
    final sessionMessage = controller.sessionMessage.value;
    final successMessage = controller.successMessage.value;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Acompanhamento do ticket',
          key: const Key('queue-title'),
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  'Senha ${ticket.ticketNumber}',
                  key: const Key('ticket-number'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(ticket.queueName),
                const SizedBox(height: 16),
                Text(
                  'Status: ${_statusLabel(ticket.status)}',
                  key: const Key('ticket-status'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (ticket.position != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Posição: ${ticket.position}',
                    key: const Key('ticket-position'),
                  ),
                ],
                if (ticket.status == TicketStatus.called) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'É a sua vez',
                    key: Key('ticket-turn'),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (sessionMessage != null) ...[
          const SizedBox(height: 16),
          _MessageCard(
            message: sessionMessage,
            key: const Key('session-error'),
          ),
        ],
        if (successMessage != null) ...[
          const SizedBox(height: 16),
          _MessageCard(
            message: successMessage,
            isSuccess: true,
            key: const Key('success-message'),
          ),
        ],
        if (sessionState == ClientSessionState.credentialPersistencePending)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.icon(
              key: const Key('retry-persist-credential-button'),
              onPressed: controller.isPersistingCredential.value
                  ? null
                  : controller.retryPersistCredential,
              icon: controller.isPersistingCredential.value
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: const Text('Salvar credencial novamente'),
            ),
          ),
        if (sessionState == ClientSessionState.cancellationCleanupPending)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.icon(
              key: const Key('retry-cleanup-credential-button'),
              onPressed: controller.isCleaningCredential.value
                  ? null
                  : controller.retryCredentialCleanup,
              icon: controller.isCleaningCredential.value
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline),
              label: const Text('Limpar credencial'),
            ),
          ),
        if (ticketError != null) ...[
          const SizedBox(height: 16),
          _MessageCard(message: ticketError, key: const Key('ticket-error')),
        ],
        if (actionError != null) ...[
          const SizedBox(height: 16),
          _MessageCard(message: actionError, key: const Key('action-error')),
        ],
        if (ticket.meetingUrl != null) ...[
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              key: const Key('meeting-link-card'),
              leading: const Icon(Icons.video_call_outlined),
              title: const Text('Reunião online'),
              subtitle: const Text('O atendente disponibilizou um link.'),
              trailing: FilledButton.tonalIcon(
                key: const Key('open-meeting-link-button'),
                onPressed: () => _openMeetingLink(context, ticket.meetingUrl!),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir'),
              ),
            ),
          ),
        ],
        if (controller.hasFinishedTicket) ...[
          const SizedBox(height: 20),
          const Text(
            'Este atendimento foi encerrado. Para entrar em uma fila novamente, pegue uma nova senha.',
            key: Key('ticket-finished-notice'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Center(
            child: FilledButton.icon(
              key: const Key('new-ticket-button'),
              onPressed: controller.isCleaningCredential.value
                  ? null
                  : controller.releaseFinishedTicket,
              icon: controller.isCleaningCredential.value
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.confirmation_number_outlined),
              label: const Text('Pegar nova senha'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('refresh-ticket-button'),
              onPressed: sessionState != ClientSessionState.restored ||
                      controller.isLoadingTicket.value ||
                      controller.isCancellingTicket.value
                  ? null
                  : controller.refreshTicket,
              icon: controller.isLoadingTicket.value
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              label: const Text('Atualizar'),
            ),
            if (ticket.status == TicketStatus.waiting &&
                sessionState == ClientSessionState.restored)
              TextButton.icon(
                key: const Key('cancel-ticket-button'),
                onPressed: controller.isCancellingTicket.value ||
                        controller.isLoadingTicket.value
                    ? null
                    : () => _confirmCancellation(context),
                icon: const Icon(Icons.close),
                label: const Text('Cancelar senha'),
              ),
          ],
        ),
        if (isAutoRefreshEnabled && controller.hasTicketInProgress) ...[
          const SizedBox(height: 12),
          Text(
            'A situação da sua senha é atualizada automaticamente.',
            key: const Key('ticket-auto-refresh-notice'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ],
    );
  }

  Future<void> _confirmCancellation(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar senha?'),
        content: const Text('Esta ação não pode ser desfeita.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Manter senha'),
          ),
          FilledButton(
            key: const Key('confirm-cancel-ticket-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancelar senha'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.cancelTicket();
    }
  }

  Future<void> _openMeetingLink(BuildContext context, String value) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final opened = await meetingLinkLauncher.open(Uri.parse(value));
      if (!opened) {
        messenger.showSnackBar(
          const SnackBar(
              content: Text('Não foi possível abrir o link da reunião.')),
        );
      }
    } on PlatformException {
      messenger.showSnackBar(
        const SnackBar(
            content: Text('Não foi possível abrir o link da reunião.')),
      );
    } on MissingPluginException {
      messenger.showSnackBar(
        const SnackBar(
            content: Text('Não foi possível abrir o link da reunião.')),
      );
    }
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.message,
    this.isSuccess = false,
    super.key,
  });

  final String message;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: isSuccess
          ? Theme.of(context).colorScheme.secondaryContainer
          : Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(message),
      ),
    );
  }
}

String _statusLabel(TicketStatus status) {
  return switch (status) {
    TicketStatus.waiting => 'Aguardando',
    TicketStatus.called => 'Chamado',
    TicketStatus.inService => 'Em atendimento',
    TicketStatus.completed => 'Concluído',
    TicketStatus.cancelled => 'Cancelado',
    TicketStatus.noShow => 'Não compareceu',
  };
}
