import 'package:fila_atendimento/features/auth/auth_controller.dart';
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
    super.key,
  });

  final OperationsController controller;
  final AuthController authController;

  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  bool _returnScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.authController.state.value is AuthAuthenticated) {
      widget.controller.loadQueues();
    } else {
      _scheduleReturnToAccess();
    }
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
          if (selectedQueue.status != QueueStatus.active)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: _InformationNotice(
                message: 'Ative esta fila para consultar tickets.',
                key: Key('operational-inactive-queue-notice'),
              ),
            )
          else ...[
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
