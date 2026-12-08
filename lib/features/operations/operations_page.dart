import 'package:fila_atendimento/core/refresh/periodic_refresh.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/theme/atendimento_smart_theme.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

class OperationsPage extends StatefulWidget {
  const OperationsPage({
    required this.controller,
    required this.authController,
    this.autoRefreshInterval = const Duration(seconds: 10),
    super.key,
  });

  final OperationsController controller;
  final AuthController authController;

  /// Intervalo da atualização automática dos tickets da fila selecionada.
  /// `null` desativa a atualização automática.
  final Duration? autoRefreshInterval;

  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  bool _returnScheduled = false;
  PeriodicRefresh? _autoRefresh;

  @override
  void initState() {
    super.initState();
    if (widget.authController.state.value is AuthAuthenticated) {
      widget.controller.loadQueues();
    } else {
      _scheduleReturnToAccess();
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

  Future<void> _refreshAutomatically() {
    if (widget.authController.state.value is! AuthAuthenticated) {
      return Future<void>.value();
    }
    return widget.controller.refreshTickets(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) {
        if (widget.authController.state.value is! AuthAuthenticated) {
          _scheduleReturnToAccess();
          return Scaffold(
            appBar: AppBar(title: const Text('Consulta operacional')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Consulta operacional'),
            actions: [
              IconButton(
                key: const Key('refresh-operational-tickets-button'),
                tooltip: 'Atualizar tickets',
                onPressed: widget.controller.isLoadingTickets.value ||
                        widget.controller.selectedQueue.value?.status !=
                            QueueStatus.active
                    ? null
                    : widget.controller.refreshTickets,
                icon: widget.controller.isLoadingTickets.value
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(
            child: SignalBuilder(
              builder: (context) => _buildContent(context),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final queues = widget.controller.queues.value;
    final selectedQueue = widget.controller.selectedQueue.value;
    final queueError = widget.controller.queueError.value;
    final ticketError = widget.controller.ticketError.value;
    final tickets = widget.controller.tickets.value;

    return ListView(
      key: const Key('operations-content'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Text(
          'Filas',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        const Text('Selecione uma fila para consultar os tickets do dia.'),
        if (queueError != null) ...[
          const SizedBox(height: 12),
          _ErrorNotice(
            message: queueError,
            retryLabel: 'Tentar carregar filas novamente',
            onRetry: widget.controller.loadQueues,
            key: const Key('operational-queues-error'),
          ),
        ],
        if (widget.controller.isLoadingQueues.value && queues.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (queueError == null && queues.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nenhuma fila cadastrada.',
              key: Key('operational-empty-queues'),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          const SizedBox(height: 12),
          for (final queue in queues)
            _QueueItem(
              queue: queue,
              isSelected: selectedQueue?.id == queue.id,
              onSelected: () => widget.controller.selectQueue(queue),
            ),
        ],
        if (queues.isNotEmpty &&
            !queues.any((queue) => queue.status == QueueStatus.active)) ...[
          const SizedBox(height: 8),
          const _InformationNotice(
            message:
                'Não há filas ativas. As filas inativas podem ser consultadas, mas não possuem consulta de tickets.',
            key: Key('operational-no-active-queues'),
          ),
        ],
        if (selectedQueue != null) ...[
          const Divider(height: 32),
          Text(
            selectedQueue.status == QueueStatus.active
                ? 'Tickets de ${selectedQueue.name}'
                : 'Fila inativa: ${selectedQueue.name}',
            key: const Key('operational-selected-queue-title'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (_autoRefresh != null &&
              selectedQueue.status == QueueStatus.active) ...[
            const SizedBox(height: 4),
            Text(
              'A lista é atualizada automaticamente.',
              key: const Key('operational-auto-refresh-notice'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
          if (selectedQueue.status != QueueStatus.active)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: _InformationNotice(
                message: 'Ative esta fila para consultar tickets.',
                key: Key('operational-inactive-queue-notice'),
              ),
            )
          else ...[
            if (!(widget.controller.isLoadingTickets.value && tickets.isEmpty))
              _ServicePanel(
                controller: widget.controller,
                onCompleteService: _confirmCompleteService,
                onRegisterNoShow: _confirmNoShow,
                onEditMeetingLink: _editMeetingLink,
              ),
            if (widget.controller.actionMessage.value != null) ...[
              const SizedBox(height: 12),
              _ActionMessage(
                message: widget.controller.actionMessage.value!,
                isSuccess: true,
                key: const Key('operations-action-message'),
              ),
            ],
            if (widget.controller.actionError.value != null) ...[
              const SizedBox(height: 12),
              _ActionMessage(
                message: widget.controller.actionError.value!,
                key: const Key('operations-action-error'),
              ),
            ],
            if (widget.controller.isLoadingTickets.value && tickets.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Carregando tickets...'),
                    ],
                  ),
                ),
              ),
            if (widget.controller.isLoadingTickets.value && tickets.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (ticketError != null) ...[
              const SizedBox(height: 12),
              _ErrorNotice(
                message: ticketError,
                retryLabel: 'Tentar carregar tickets novamente',
                onRetry: widget.controller.refreshTickets,
                key: const Key('operational-tickets-error'),
              ),
            ],
            if (!widget.controller.isLoadingTickets.value &&
                ticketError == null &&
                tickets.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Não há tickets para esta fila hoje.',
                  key: Key('operational-empty-tickets'),
                  textAlign: TextAlign.center,
                ),
              ),
            for (final ticket in tickets) _TicketItem(ticket: ticket),
          ],
        ],
      ],
    );
  }

  Future<void> _confirmCompleteService(OperationalTicketModel ticket) async {
    final confirmed = await _confirmIrreversibleAction(
      title: 'Finalizar atendimento?',
      message:
          'A senha ${ticket.ticketNumber} (${ticket.customerName}) será marcada como concluída. Esta ação não pode ser desfeita.',
      confirmLabel: 'Finalizar',
      confirmKey: const Key('confirm-complete-service-button'),
    );
    if (confirmed) {
      await widget.controller.completeService(ticket);
    }
  }

  Future<void> _confirmNoShow(OperationalTicketModel ticket) async {
    final confirmed = await _confirmIrreversibleAction(
      title: 'Registrar ausência?',
      message:
          'A senha ${ticket.ticketNumber} (${ticket.customerName}) será marcada como "Não compareceu". Esta ação não pode ser desfeita.',
      confirmLabel: 'Registrar ausência',
      confirmKey: const Key('confirm-no-show-button'),
    );
    if (confirmed) {
      await widget.controller.registerNoShow(ticket);
    }
  }

  Future<void> _editMeetingLink(OperationalTicketModel ticket) async {
    final meetingUrl = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _MeetingLinkDialog(
        ticket: ticket,
        initialUrl: widget.controller.meetingUrlFor(ticket),
      ),
    );
    if (meetingUrl != null) {
      await widget.controller.saveMeetingLink(ticket, meetingUrl);
    }
  }

  Future<bool> _confirmIrreversibleAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Key confirmKey,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  void _scheduleReturnToAccess() {
    if (_returnScheduled) {
      return;
    }
    _returnScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (widget.authController.state.value is! AuthAuthenticated) {
        widget.controller.clearSessionData();
        Navigator.of(context).pop();
        return;
      }
      _returnScheduled = false;
    });
  }
}

class _QueueItem extends StatelessWidget {
  const _QueueItem({
    required this.queue,
    required this.isSelected,
    required this.onSelected,
  });

  final QueueModel queue;
  final bool isSelected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isActive = queue.status == QueueStatus.active;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: isSelected ? colors.secondary : Colors.transparent,
          width: isSelected ? 2 : 0,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListTile(
        key: Key('operational-queue-${queue.id}'),
        onTap: onSelected,
        leading: Icon(
          isSelected
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked,
          color:
              isSelected ? colors.secondary : AtendimentoSmartColors.blueGray,
        ),
        title: Text(queue.name),
        subtitle: queue.description == null || queue.description!.isEmpty
            ? null
            : Text(queue.description!),
        trailing: _QueueStatusLabel(isActive: isActive),
      ),
    );
  }
}

class _QueueStatusLabel extends StatelessWidget {
  const _QueueStatusLabel({required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      key: Key(isActive ? 'queue-status-active' : 'queue-status-inactive'),
      avatar: Icon(
        isActive ? Icons.check_circle_outline : Icons.pause_circle_outline,
        size: 18,
      ),
      label: Text(isActive ? 'Ativa' : 'Inativa'),
      backgroundColor:
          isActive ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ServicePanel extends StatelessWidget {
  const _ServicePanel({
    required this.controller,
    required this.onCompleteService,
    required this.onRegisterNoShow,
    required this.onEditMeetingLink,
  });

  final OperationsController controller;
  final ValueChanged<OperationalTicketModel> onCompleteService;
  final ValueChanged<OperationalTicketModel> onRegisterNoShow;
  final ValueChanged<OperationalTicketModel> onEditMeetingLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = controller.currentTicket;
    final pending = controller.pendingAction.value;
    final isBusy = pending != null;
    final secondaryText = TextStyle(color: colors.onSurfaceVariant);

    return Card(
      key: const Key('service-panel'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.support_agent, color: colors.secondary),
                const SizedBox(width: 8),
                Text('Atendimento atual', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            if (current == null) ...[
              const Text('Nenhum cliente chamado no momento.'),
              const SizedBox(height: 4),
              Text(
                _waitingLabel(controller.waitingCount),
                key: const Key('waiting-count'),
                style: secondaryText,
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  key: const Key('call-next-button'),
                  onPressed: isBusy ? null : controller.callNext,
                  icon: _actionIcon(
                    isLoading: pending == OperationalAction.callNext,
                    icon: Icons.campaign_outlined,
                  ),
                  label: const Text('Chamar próximo'),
                ),
              ),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Senha ${current.ticketNumber}',
                          key: const Key('current-ticket-number'),
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          current.customerName,
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  _TicketStatusLabel(
                    status: current.status,
                    foreground: colors.onSurface,
                  ),
                ],
              ),
              if (_eventDescription(current) case final description?) ...[
                const SizedBox(height: 8),
                Text(description, style: secondaryText),
              ],
              if (controller.meetingUrlFor(current) case final meetingUrl?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ListTile(
                    key: const Key('current-meeting-link'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.video_call_outlined),
                    title: const Text('Reunião online'),
                    subtitle: Text(
                      meetingUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  if (current.status == OperationalTicketStatus.called) ...[
                    FilledButton.icon(
                      key: const Key('start-service-button'),
                      onPressed: isBusy
                          ? null
                          : () => controller.startService(current),
                      icon: _actionIcon(
                        isLoading: pending == OperationalAction.start,
                        icon: Icons.play_arrow,
                      ),
                      label: const Text('Iniciar atendimento'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('register-no-show-button'),
                      onPressed:
                          isBusy ? null : () => onRegisterNoShow(current),
                      icon: _actionIcon(
                        isLoading: pending == OperationalAction.noShow,
                        icon: Icons.person_off_outlined,
                      ),
                      label: const Text('Registrar ausência'),
                    ),
                  ],
                  if (current.status == OperationalTicketStatus.inService)
                    FilledButton.icon(
                      key: const Key('complete-service-button'),
                      onPressed:
                          isBusy ? null : () => onCompleteService(current),
                      icon: _actionIcon(
                        isLoading: pending == OperationalAction.complete,
                        icon: Icons.task_alt,
                      ),
                      label: const Text('Finalizar atendimento'),
                    ),
                  OutlinedButton.icon(
                    key: const Key('edit-meeting-link-button'),
                    onPressed: isBusy ? null : () => onEditMeetingLink(current),
                    icon: _actionIcon(
                      isLoading: pending == OperationalAction.meetingLink,
                      icon: controller.meetingUrlFor(current) == null
                          ? Icons.add_link
                          : Icons.edit_outlined,
                    ),
                    label: Text(
                      controller.meetingUrlFor(current) == null
                          ? 'Cadastrar link'
                          : 'Substituir link',
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionIcon({required bool isLoading, required IconData icon}) {
    if (!isLoading) {
      return Icon(icon);
    }
    return const SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  String? _eventDescription(OperationalTicketModel ticket) {
    return switch (ticket.status) {
      OperationalTicketStatus.called when ticket.calledAt != null =>
        'Chamado às ${_formatTime(ticket.calledAt!)}',
      OperationalTicketStatus.inService when ticket.startedAt != null =>
        'Em atendimento desde ${_formatTime(ticket.startedAt!)}',
      _ => null,
    };
  }

  String _waitingLabel(int count) {
    return switch (count) {
      0 => 'Nenhum cliente aguardando.',
      1 => '1 cliente aguardando.',
      _ => '$count clientes aguardando.',
    };
  }
}

class _MeetingLinkDialog extends StatefulWidget {
  const _MeetingLinkDialog({required this.ticket, this.initialUrl});

  final OperationalTicketModel ticket;
  final String? initialUrl;

  @override
  State<_MeetingLinkDialog> createState() => _MeetingLinkDialogState();
}

class _MeetingLinkDialogState extends State<_MeetingLinkDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _urlController = TextEditingController(text: widget.initialUrl);

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ticket = widget.ticket;
    return AlertDialog(
      title: const Text('Link da reunião'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Senha ${ticket.ticketNumber} · ${ticket.customerName}'),
            const SizedBox(height: 8),
            Text(
              'Crie a reunião no Google Meet e cole o link aqui.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('meeting-url-field'),
              controller: _urlController,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Link do Google Meet',
                hintText: 'https://meet.google.com/abc-defg-hij',
                border: OutlineInputBorder(),
              ),
              validator: _validate,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Voltar'),
        ),
        FilledButton(
          key: const Key('confirm-meeting-link-button'),
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(_urlController.text.trim());
            }
          },
          child: const Text('Salvar link'),
        ),
      ],
    );
  }

  String? _validate(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Informe o link da reunião.';
    }
    final uri = Uri.tryParse(trimmed);
    final hasMeetingCode =
        uri?.pathSegments.any((segment) => segment.isNotEmpty) ?? false;
    if (!isGoogleMeetUrl(trimmed) || !hasMeetingCode) {
      return 'Use um link do Google Meet, como https://meet.google.com/abc-defg-hij.';
    }
    return null;
  }
}

class _ActionMessage extends StatelessWidget {
  const _ActionMessage({
    required this.message,
    this.isSuccess = false,
    super.key,
  });

  final String message;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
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

class _TicketItem extends StatelessWidget {
  const _TicketItem({required this.ticket});

  final OperationalTicketModel ticket;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        key: Key('operational-ticket-${ticket.ticketNumber}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Text(
          'Senha ${ticket.ticketNumber}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ticket.customerName),
              const SizedBox(height: 6),
              Text('Criado às ${_formatTime(ticket.createdAt)}'),
            ],
          ),
        ),
        trailing: _TicketStatusLabel(
          status: ticket.status,
          foreground: colors.onSurface,
        ),
      ),
    );
  }
}

class _TicketStatusLabel extends StatelessWidget {
  const _TicketStatusLabel({
    required this.status,
    required this.foreground,
  });

  final OperationalTicketStatus status;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final (label, background) = switch (status) {
      OperationalTicketStatus.waiting => (
          'Aguardando',
          AtendimentoSmartColors.blueGray.withOpacity(0.16)
        ),
      OperationalTicketStatus.called => (
          'Chamado',
          AtendimentoSmartColors.turquoise.withOpacity(0.2)
        ),
      OperationalTicketStatus.inService => (
          'Em atendimento',
          AtendimentoSmartColors.petroleum.withOpacity(0.14)
        ),
      OperationalTicketStatus.completed => (
          'Concluído',
          Colors.green.withOpacity(0.16)
        ),
      OperationalTicketStatus.cancelled => (
          'Cancelado',
          Theme.of(context).colorScheme.errorContainer
        ),
      OperationalTicketStatus.noShow => (
          'Não compareceu',
          Colors.orange.withOpacity(0.2)
        ),
    };

    return Chip(
      key: Key('ticket-status-${status.name}'),
      label: Text(label),
      backgroundColor: background,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      labelStyle: TextStyle(color: foreground, fontWeight: FontWeight.w600),
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    super.key,
  });

  final String message;
  final String retryLabel;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, key: const Key('operations-error-message')),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: Text(retryLabel),
        ),
      ],
    );
  }
}

class _InformationNotice extends StatelessWidget {
  const _InformationNotice({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

String _formatTime(DateTime timestamp) {
  final local = timestamp.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year} $hour:$minute';
}
