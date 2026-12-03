import 'package:fila_atendimento/features/admin/admin_page.dart';
import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/password_form_dialog.dart';
import 'package:fila_atendimento/features/operations/operations_controller.dart';
import 'package:fila_atendimento/features/operations/operations_page.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

class AttendantAccessPage extends StatefulWidget {
  const AttendantAccessPage({
    required this.controller,
    this.operationsController,
    this.attendantManagementController,
    this.queueManagementController,
    super.key,
  });

  final AuthController controller;
  final OperationsController? operationsController;
  final AttendantManagementController? attendantManagementController;
  final QueueManagementController? queueManagementController;

  @override
  State<AttendantAccessPage> createState() => _AttendantAccessPageState();
}

class _AttendantAccessPageState extends State<AttendantAccessPage> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Área do atendente'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SignalBuilder(
                builder: (_) => _buildState(widget.controller.state.value),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildState(AuthState state) {
    return switch (state) {
      AuthUnresolved() ||
      AuthRestoring() =>
        _loadingPanel('Verificando sua sessão de atendente...'),
      AuthUnauthenticated(:final message) => _loginForm(message: message),
      AuthAuthenticating() => _loginForm(isAuthenticating: true),
      AuthCredentialPersistencePending(
        :final isSaving,
        :final message,
      ) =>
        _messagePanel(
          message,
          key: const Key('attendant-access-persistence-pending'),
          action: FilledButton.icon(
            key: const Key('retry-auth-persistence-button'),
            onPressed: isSaving
                ? null
                : () => _runControllerAction(
                      widget.controller.retryCredentialPersistence,
                      diagnosticMessage:
                          'Falha inesperada ao repetir o salvamento da credencial.',
                      contextDescription:
                          'ao repetir o salvamento seguro da credencial do atendente',
                    ),
            icon: isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(isSaving ? 'Salvando...' : 'Tentar salvar novamente'),
          ),
        ),
      AuthAuthenticated(:final attendant, :final message) =>
        _authenticatedPanel(attendant, message),
      AuthLoggingOut() => _loadingPanel('Encerrando sessão...'),
      AuthRestoreFailed(:final message) ||
      AuthStorageReadFailed(:final message) =>
        _messagePanel(
          message,
          key: const Key('attendant-access-error'),
          action: FilledButton.icon(
            key: const Key('retry-auth-restore-button'),
            onPressed: () => _runControllerAction(
              widget.controller.restoreSession,
              diagnosticMessage:
                  'Falha inesperada ao tentar restaurar a sessão do atendente.',
              contextDescription:
                  'ao repetir a restauração da sessão do atendente',
            ),
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar verificar novamente'),
          ),
        ),
      AuthCredentialCleanupPending(
        :final isCleaning,
        :final message,
      ) =>
        _messagePanel(
          message,
          key: const Key('attendant-access-cleanup-pending'),
          action: FilledButton.icon(
            key: const Key('retry-auth-cleanup-button'),
            onPressed: isCleaning
                ? null
                : () => _runControllerAction(
                      widget.controller.retryCredentialCleanup,
                      diagnosticMessage:
                          'Falha inesperada ao repetir a limpeza da credencial.',
                      contextDescription:
                          'ao repetir a limpeza segura da credencial do atendente',
                    ),
            icon: isCleaning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline),
            label: Text(isCleaning ? 'Limpando...' : 'Tentar limpar novamente'),
          ),
        ),
    };
  }

  Widget _loginForm({
    String? message,
    bool isAuthenticating = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isAuthenticating || message != null)
          Text(
            message ??
                'É necessário autenticar para acessar a área do atendente.',
            key: const Key('attendant-access-unauthenticated'),
            textAlign: TextAlign.center,
          ),
        if (isAuthenticating) ...[
          const SizedBox(height: 16),
          Semantics(
            label: 'Autenticando...',
            child: const LinearProgressIndicator(),
          ),
          const SizedBox(height: 8),
          const Text(
            'Autenticando...',
            key: Key('attendant-access-authenticating'),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 20),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('attendant-email-field'),
                controller: _emailController,
                enabled: !isAuthenticating,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'E-mail',
                  border: OutlineInputBorder(),
                ),
                validator: _validateEmail,
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('attendant-password-field'),
                controller: _passwordController,
                enabled: !isAuthenticating,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Senha',
                  border: OutlineInputBorder(),
                ),
                validator: _validatePassword,
                onFieldSubmitted: (_) {
                  if (!isAuthenticating) {
                    _submitLogin();
                  }
                },
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('attendant-login-button'),
                onPressed: isAuthenticating ? null : _submitLogin,
                icon: isAuthenticating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: Text(isAuthenticating ? 'Entrando...' : 'Entrar'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) {
      return 'Informe seu e-mail.';
    }
    if (!_emailPattern.hasMatch(email)) {
      return 'Informe um e-mail válido.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Informe sua senha.';
    }
    return null;
  }

  Future<void> _submitLogin() async {
    if (widget.controller.state.value is! AuthUnauthenticated) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    try {
      await _runControllerAction(
        () => widget.controller.login(email: email, password: password),
        diagnosticMessage: 'Falha inesperada ao autenticar o atendente.',
        contextDescription: 'ao realizar login do atendente',
      );
    } finally {
      if (mounted) {
        _passwordController.clear();
      }
    }
  }

  Widget _loadingPanel(String message) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: message,
          child: const CircularProgressIndicator(),
        ),
        const SizedBox(height: 16),
        Text(
          message,
          key: const Key('attendant-access-loading'),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _messagePanel(
    String message, {
    Key? key,
    Widget? action,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          message,
          key: key,
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[
          const SizedBox(height: 16),
          action,
        ],
      ],
    );
  }

  Widget _authenticatedPanel(AttendantModel attendant, String? message) {
    final role = switch (attendant.role) {
      AttendantRole.admin => 'ADMIN',
      AttendantRole.attendant => 'ATTENDANT',
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sessão autenticada',
          key: Key('attendant-access-authenticated'),
          style: TextStyle(fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        Text('Nome: ${attendant.name}'),
        const SizedBox(height: 8),
        Text('E-mail: ${attendant.email}'),
        const SizedBox(height: 8),
        Text('Papel: $role'),
        if (message != null) ...[
          const SizedBox(height: 16),
          Text(
            message,
            key: const Key('attendant-access-message'),
            textAlign: TextAlign.center,
          ),
        ],
        if (widget.operationsController != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('open-operations-page-button'),
            onPressed: widget.controller.state.value is AuthAuthenticated
                ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => OperationsPage(
                          controller: widget.operationsController!,
                          authController: widget.controller,
                        ),
                      ),
                    )
                : null,
            icon: const Icon(Icons.view_list_outlined),
            label: const Text('Consultar filas e tickets'),
          ),
        ],
        if (attendant.role == AttendantRole.admin &&
            widget.attendantManagementController != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('open-admin-area-button'),
            onPressed: widget.controller.state.value is AuthAuthenticated
                ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => AdminPage(
                          authController: widget.controller,
                          attendantManagementController:
                              widget.attendantManagementController!,
                          queueManagementController:
                              widget.queueManagementController,
                        ),
                      ),
                    )
                : null,
            icon: const Icon(Icons.admin_panel_settings_outlined),
            label: const Text('Área do administrador'),
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('open-change-password-button'),
          onPressed: widget.controller.state.value is AuthAuthenticated
              ? _openChangePasswordDialog
              : null,
          icon: const Icon(Icons.password),
          label: const Text('Alterar minha senha'),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          key: const Key('attendant-logout-button'),
          onPressed: () => _runControllerAction(
            widget.controller.logout,
            diagnosticMessage: 'Falha inesperada ao encerrar a sessão.',
            contextDescription: 'ao realizar logout do atendente',
          ),
          icon: const Icon(Icons.logout),
          label: const Text('Sair'),
        ),
      ],
    );
  }

  Future<void> _openChangePasswordDialog() async {
    var changed = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => PasswordFormDialog(
        title: 'Alterar minha senha',
        description:
            'Você continuará conectado neste aparelho. Os outros aparelhos precisarão entrar novamente.',
        submitLabel: 'Alterar senha',
        askCurrentPassword: true,
        onSubmit: (data) async {
          final error = await widget.controller.changeOwnPassword(
            currentPassword: data.currentPassword!,
            newPassword: data.newPassword,
          );
          changed = error == null &&
              widget.controller.state.value is AuthAuthenticated;
          return error;
        },
      ),
    );
    if (changed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: Key('change-password-success'),
          content: Text(
            'Senha alterada. Os outros aparelhos precisarão entrar novamente.',
          ),
        ),
      );
    }
  }

  Future<void> _runControllerAction(
    Future<void> Function() action, {
    required String diagnosticMessage,
    required String contextDescription,
  }) async {
    try {
      await action();
    } catch (_, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError(diagnosticMessage),
          stack: stackTrace,
          library: 'fila-atendimento',
          context: ErrorDescription(contextDescription),
        ),
      );
    }
  }
}
