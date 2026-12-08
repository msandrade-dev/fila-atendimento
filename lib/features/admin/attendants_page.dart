import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/password_form_dialog.dart';
import 'package:fila_atendimento/theme/atendimento_smart_theme.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

/// Gestão da equipe: listar, cadastrar, editar e ativar/desativar.
class AttendantsPage extends StatefulWidget {
  const AttendantsPage({
    required this.authController,
    required this.controller,
    super.key,
  });

  final AuthController authController;
  final AttendantManagementController controller;

  @override
  State<AttendantsPage> createState() => _AttendantsPageState();
}

class _AttendantsPageState extends State<AttendantsPage> {
  bool _returnScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.authController.state.value is AuthAuthenticated) {
      // Descarta dados de uma sessão anterior antes de consultar a equipe.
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
        final state = widget.authController.state.value;
        if (state is! AuthAuthenticated) {
          _scheduleReturnToAccess();
          return Scaffold(
            appBar: AppBar(title: const Text('Atendentes')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final isLoading = widget.controller.isLoading.value;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Atendentes'),
            actions: [
              IconButton(
                key: const Key('refresh-attendants-button'),
                tooltip: 'Atualizar atendentes',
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
          body: SafeArea(child: _buildContent(context, state.attendant)),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, AttendantModel currentUser) {
    final controller = widget.controller;
    final attendants = controller.attendants.value;
    final loadError = controller.loadError.value;
    final actionMessage = controller.actionMessage.value;
    final actionError = controller.actionError.value;
    final isSaving = controller.isSaving.value;

    return ListView(
      key: const Key('attendants-content'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Text('Equipe', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        const Text(
          'Atendentes operam as filas. Funcionários inativos não conseguem entrar no aplicativo.',
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('new-attendant-button'),
            onPressed: isSaving ? null : _openCreateDialog,
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Novo atendente'),
          ),
        ),
        if (actionMessage != null) ...[
          const SizedBox(height: 12),
          _MessageCard(
            message: actionMessage,
            isSuccess: true,
            key: const Key('attendants-action-message'),
          ),
        ],
        if (actionError != null) ...[
          const SizedBox(height: 12),
          _MessageCard(
            message: actionError,
            key: const Key('attendants-action-error'),
          ),
        ],
        if (loadError != null) ...[
          const SizedBox(height: 12),
          Text(loadError, key: const Key('attendants-load-error')),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('retry-attendants-button'),
              onPressed: controller.load,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar carregar atendentes novamente'),
            ),
          ),
        ],
        if (controller.isLoading.value && attendants.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (loadError == null && attendants.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Nenhum funcionário cadastrado.',
              key: Key('attendants-empty'),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          const SizedBox(height: 4),
          for (final attendant in attendants)
            _AttendantItem(
              attendant: attendant,
              isCurrentUser: attendant.id == currentUser.id,
              isBusy: isSaving,
              isToggling: controller.togglingAttendantId.value == attendant.id,
              onEdit: () => _openEditDialog(attendant),
              onResetPassword: () => _openResetPasswordDialog(attendant),
              onActiveChanged: (isActive) => _changeActive(attendant, isActive),
            ),
        ],
      ],
    );
  }

  Future<void> _openCreateDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _AttendantFormDialog(
        title: 'Novo atendente',
        submitLabel: 'Cadastrar',
        includePassword: true,
        onSubmit: (data) => widget.controller.create(
          name: data.name,
          email: data.email,
          password: data.password!,
        ),
      ),
    );
  }

  Future<void> _openEditDialog(AttendantModel attendant) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _AttendantFormDialog(
        title: 'Editar dados',
        submitLabel: 'Salvar',
        initialName: attendant.name,
        initialEmail: attendant.email,
        onSubmit: (data) => widget.controller.updateDetails(
          attendant,
          name: data.name,
          email: data.email,
        ),
      ),
    );
  }

  Future<void> _openResetPasswordDialog(AttendantModel attendant) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => PasswordFormDialog(
        title: 'Redefinir senha',
        description:
            'Defina uma senha provisória para ${attendant.name} e informe-a pessoalmente. As sessões abertas de ${attendant.name} serão encerradas.',
        submitLabel: 'Redefinir',
        onSubmit: (data) =>
            widget.controller.resetPassword(attendant, data.newPassword),
      ),
    );
  }

  Future<void> _changeActive(AttendantModel attendant, bool isActive) async {
    if (!isActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Desativar atendente?'),
          content: Text(
            '${attendant.name} perderá o acesso ao aplicativo até ser reativado.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              key: const Key('confirm-deactivate-attendant-button'),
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
    await widget.controller.setActive(attendant, isActive);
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

class _AttendantItem extends StatelessWidget {
  const _AttendantItem({
    required this.attendant,
    required this.isCurrentUser,
    required this.isBusy,
    required this.isToggling,
    required this.onEdit,
    required this.onResetPassword,
    required this.onActiveChanged,
  });

  final AttendantModel attendant;
  final bool isCurrentUser;
  final bool isBusy;
  final bool isToggling;
  final VoidCallback onEdit;
  final VoidCallback onResetPassword;
  final ValueChanged<bool> onActiveChanged;

  @override
  Widget build(BuildContext context) {
    final isAdmin = attendant.role == AttendantRole.admin;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListTile(
        key: Key('attendant-${attendant.id}'),
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        leading: Icon(
          isAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline,
          color: attendant.isActive
              ? Theme.of(context).colorScheme.secondary
              : AtendimentoSmartColors.blueGray,
        ),
        title: Text(
          isCurrentUser ? '${attendant.name} (você)' : attendant.name,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(attendant.email),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _RoleLabel(isAdmin: isAdmin),
                  _ActiveLabel(isActive: attendant.isActive),
                ],
              ),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('edit-attendant-${attendant.id}'),
              tooltip: 'Editar dados',
              onPressed: isBusy ? null : onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
            // A própria senha é trocada em "Alterar minha senha".
            if (!isCurrentUser)
              IconButton(
                key: Key('reset-password-${attendant.id}'),
                tooltip: 'Redefinir senha',
                onPressed: isBusy ? null : onResetPassword,
                icon: const Icon(Icons.lock_reset),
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
                message: isCurrentUser
                    ? 'Você não pode desativar a própria conta'
                    : attendant.isActive
                        ? 'Desativar'
                        : 'Reativar',
                child: Switch(
                  key: Key('toggle-attendant-${attendant.id}'),
                  value: attendant.isActive,
                  onChanged: isBusy || isCurrentUser ? null : onActiveChanged,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RoleLabel extends StatelessWidget {
  const _RoleLabel({required this.isAdmin});

  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(isAdmin ? 'Administrador' : 'Atendente'),
      backgroundColor: isAdmin
          ? AtendimentoSmartColors.petroleum.withOpacity(0.14)
          : AtendimentoSmartColors.blueGray.withOpacity(0.16),
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      labelStyle: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _ActiveLabel extends StatelessWidget {
  const _ActiveLabel({required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      key: Key(
          isActive ? 'attendant-status-active' : 'attendant-status-inactive'),
      avatar: Icon(
        isActive ? Icons.check_circle_outline : Icons.pause_circle_outline,
        size: 18,
      ),
      label: Text(isActive ? 'Ativo' : 'Inativo'),
      backgroundColor:
          isActive ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _AttendantFormData {
  const _AttendantFormData({
    required this.name,
    required this.email,
    this.password,
  });

  final String name;
  final String email;
  final String? password;
}

/// Formulário de cadastro ou edição. Erros do backend aparecem no próprio
/// diálogo, sem perder o que foi digitado.
class _AttendantFormDialog extends StatefulWidget {
  const _AttendantFormDialog({
    required this.title,
    required this.submitLabel,
    required this.onSubmit,
    this.initialName,
    this.initialEmail,
    this.includePassword = false,
  });

  final String title;
  final String submitLabel;
  final String? initialName;
  final String? initialEmail;
  final bool includePassword;

  /// Retorna a mensagem de erro, ou `null` em caso de sucesso.
  final Future<String?> Function(_AttendantFormData data) onSubmit;

  @override
  State<_AttendantFormDialog> createState() => _AttendantFormDialogState();
}

class _AttendantFormDialogState extends State<_AttendantFormDialog> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.initialName);
  late final _emailController =
      TextEditingController(text: widget.initialEmail);
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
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
              if (widget.includePassword) ...[
                Text(
                  'O cadastro cria um funcionário com papel Atendente.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const Key('attendant-name-field'),
                controller: _nameController,
                enabled: !_isSubmitting,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nome',
                  border: OutlineInputBorder(),
                ),
                validator: _validateName,
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('attendant-form-email-field'),
                controller: _emailController,
                enabled: !_isSubmitting,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: widget.includePassword
                    ? TextInputAction.next
                    : TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'E-mail',
                  border: OutlineInputBorder(),
                ),
                validator: _validateEmail,
              ),
              if (widget.includePassword) ...[
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('attendant-form-password-field'),
                  controller: _passwordController,
                  enabled: !_isSubmitting,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Senha',
                    helperText: 'Entre 12 e 128 caracteres.',
                    border: OutlineInputBorder(),
                  ),
                  validator: _validatePassword,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('attendant-form-confirmation-field'),
                  controller: _confirmationController,
                  enabled: !_isSubmitting,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Confirmar senha',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == _passwordController.text
                      ? null
                      : 'As senhas não conferem.',
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                _MessageCard(
                  message: _error!,
                  key: const Key('attendant-form-error'),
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
          key: const Key('confirm-attendant-form-button'),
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
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(
      _AttendantFormData(
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
        password: widget.includePassword ? _passwordController.text : null,
      ),
    );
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

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) {
      return 'Informe o nome.';
    }
    if (name.length > 120) {
      return 'O nome deve ter no máximo 120 caracteres.';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) {
      return 'Informe o e-mail.';
    }
    if (email.length > 254 || !_emailPattern.hasMatch(email)) {
      return 'Informe um e-mail válido.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final password = value ?? '';
    if (password.length < 12 || password.length > 128) {
      return 'A senha deve ter entre 12 e 128 caracteres.';
    }
    if (password.trim().isEmpty) {
      return 'A senha não pode conter somente espaços.';
    }
    return null;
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
