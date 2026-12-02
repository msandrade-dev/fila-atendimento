import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/theme/atendimento_smart_theme.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

/// Gestão das filas: criar, editar, ativar/desativar e excluir.
class QueuesManagementPage extends StatefulWidget {
  const QueuesManagementPage({
    required this.authController,
    required this.controller,
    super.key,
  });

  final AuthController authController;
  final QueueManagementController controller;

  @override
  State<QueuesManagementPage> createState() => _QueuesManagementPageState();
}

class _QueuesManagementPageState extends State<QueuesManagementPage> {
  bool _returnScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.authController.state.value is AuthAuthenticated) {
      // Descarta dados de uma sessão anterior antes de consultar as filas.
      widget.controller.clearSessionData();
      widget.controller.load();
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
            appBar: AppBar(title: const Text('Filas')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final isLoading = widget.controller.isLoading.value;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Filas'),
            actions: [
              IconButton(
                key: const Key('refresh-managed-queues-button'),
                tooltip: 'Atualizar filas',
                onPressed: isLoading ? null : widget.controller.load,
                icon: isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SafeArea(child: _buildContent(context)),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final controller = widget.controller;
    final queues = controller.queues.value;
    final loadError = controller.loadError.value;
    final actionMessage = controller.actionMessage.value;
    final actionError = controller.actionError.value;
    final isSaving = controller.isSaving.value;

    return ListView(
      key: const Key('managed-queues-content'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Text('Filas', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        const Text(
          'Somente filas ativas aparecem para os clientes e podem ser atendidas.',
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('new-queue-button'),
            onPressed: isSaving ? null : _openCreateDialog,
            icon: const Icon(Icons.add),
            label: const Text('Nova fila'),
          ),
        ),
        if (actionMessage != null) ...[
          const SizedBox(height: 12),
          _MessageCard(
            message: actionMessage,
            isSuccess: true,
            key: const Key('managed-queues-action-message'),
          ),
        ],
        if (actionError != null) ...[
          const SizedBox(height: 12),
          _MessageCard(
            message: actionError,
            key: const Key('managed-queues-action-error'),
          ),
        ],
        if (loadError != null) ...[
          const SizedBox(height: 12),
          Text(loadError, key: const Key('managed-queues-load-error')),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('retry-managed-queues-button'),
              onPressed: controller.load,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar carregar filas novamente'),
            ),
          ),
        ],
        if (controller.isLoading.value && queues.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (loadError == null && queues.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nenhuma fila cadastrada. Crie a primeira fila para receber clientes.',
              key: Key('managed-queues-empty'),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          const SizedBox(height: 4),
          for (final queue in queues)
            _QueueItem(
              queue: queue,
              isBusy: isSaving,
              isToggling: controller.togglingQueueId.value == queue.id,
              onEdit: () => _openEditDialog(queue),
              onActiveChanged: (isActive) => _changeActive(queue, isActive),
            ),
        ],
      ],
    );
  }

  Future<void> _openCreateDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _QueueFormDialog(
        title: 'Nova fila',
        submitLabel: 'Criar fila',
        onSubmit: (name, description) => widget.controller.create(
          name: name,
          description: description,
        ),
      ),
    );
  }

  Future<void> _openEditDialog(QueueModel queue) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _QueueFormDialog(
        title: 'Editar fila',
        submitLabel: 'Salvar',
        initialName: queue.name,
        initialDescription: queue.description,
        onSubmit: (name, description) => widget.controller.updateDetails(
          queue,
          name: name,
          description: description,
        ),
        onDelete: () => widget.controller.delete(queue),
      ),
    );
  }

  Future<void> _changeActive(QueueModel queue, bool isActive) async {
    if (!isActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Desativar fila?'),
          content: Text(
            'Novos clientes não poderão entrar em ${queue.name} e os atendentes não poderão chamar clientes até a fila ser reativada.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              key: const Key('confirm-deactivate-queue-button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Desativar'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }
    await widget.controller.setActive(queue, isActive);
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
        // Remove esta rota mesmo que ela não esteja no topo da navegação.
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
        return;
      }
      _returnScheduled = false;
    });
  }
}

class _QueueItem extends StatelessWidget {
  const _QueueItem({
    required this.queue,
    required this.isBusy,
    required this.isToggling,
    required this.onEdit,
    required this.onActiveChanged,
  });

  final QueueModel queue;
  final bool isBusy;
  final bool isToggling;
  final VoidCallback onEdit;
  final ValueChanged<bool> onActiveChanged;

  @override
  Widget build(BuildContext context) {
    final isActive = queue.status == QueueStatus.active;
    final description = queue.description;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        key: Key('managed-queue-${queue.id}'),
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        leading: Icon(
          Icons.view_list_outlined,
          color: isActive
              ? Theme.of(context).colorScheme.secondary
              : AtendimentoSmartColors.blueGray,
        ),
        title: Text(
          queue.name,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description != null && description.isNotEmpty) ...[
                Text(description),
                const SizedBox(height: 6),
              ],
              _QueueStatusLabel(isActive: isActive),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('edit-queue-${queue.id}'),
              tooltip: 'Editar fila',
              onPressed: isBusy ? null : onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
            if (isToggling)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              Tooltip(
                message: isActive ? 'Desativar' : 'Ativar',
                child: Switch(
                  key: Key('toggle-queue-${queue.id}'),
                  value: isActive,
                  onChanged: isBusy ? null : onActiveChanged,
                ),
              ),
          ],
        ),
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
      key: Key(
        isActive
            ? 'managed-queue-status-active'
            : 'managed-queue-status-inactive',
      ),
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

/// Formulário de criação ou edição. Erros do backend aparecem no próprio
/// diálogo, sem perder o que foi digitado.
class _QueueFormDialog extends StatefulWidget {
  const _QueueFormDialog({
    required this.title,
    required this.submitLabel,
    required this.onSubmit,
    this.initialName,
    this.initialDescription,
    this.onDelete,
  });

  final String title;
  final String submitLabel;
  final String? initialName;
  final String? initialDescription;

  /// Retorna a mensagem de erro, ou `null` em caso de sucesso.
  final Future<String?> Function(String name, String description) onSubmit;

  /// Disponível somente na edição. Retorna a mensagem de erro, ou `null`.
  final Future<String?> Function()? onDelete;

  @override
  State<_QueueFormDialog> createState() => _QueueFormDialogState();
}

class _QueueFormDialogState extends State<_QueueFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.initialName);
  late final _descriptionController =
      TextEditingController(text: widget.initialDescription);
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('queue-name-field'),
                controller: _nameController,
                enabled: !_isSubmitting,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nome',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final name = value?.trim() ?? '';
                  if (name.isEmpty) {
                    return 'Informe o nome da fila.';
                  }
                  if (name.length > 120) {
                    return 'O nome deve ter no máximo 120 caracteres.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('queue-description-field'),
                controller: _descriptionController,
                enabled: !_isSubmitting,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Descrição (opcional)',
                  helperText: 'Aparece para os clientes na lista de filas.',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                _MessageCard(
                  message: _error!,
                  key: const Key('queue-form-error'),
                ),
              ],
              if (widget.onDelete != null) ...[
                const Divider(height: 32),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('delete-queue-button'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _isSubmitting ? null : _confirmDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Excluir fila'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Voltar'),
        ),
        FilledButton.icon(
          key: const Key('confirm-queue-form-button'),
          onPressed: _isSubmitting ? null : _submit,
          icon: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: Text(widget.submitLabel),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    await _run(
      () => widget.onSubmit(
        _nameController.text.trim(),
        _descriptionController.text.trim(),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir fila?'),
        content: Text(
          'A fila ${widget.initialName} será excluída definitivamente. Filas que já receberam clientes não podem ser excluídas; nesse caso, desative a fila.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            key: const Key('confirm-delete-queue-button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _run(widget.onDelete!);
    }
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSubmitting = false;
      _error = error;
    });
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
