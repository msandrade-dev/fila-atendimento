import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

class AttendantAccessPage extends StatelessWidget {
  const AttendantAccessPage({
    required this.controller,
    super.key,
  });

  final AuthController controller;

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
                builder: (_) => _buildState(controller.state.value),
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
      AuthUnauthenticated(:final message) => _messagePanel(
          message ??
              'É necessário autenticar para acessar a área do atendente.',
          key: const Key('attendant-access-unauthenticated'),
        ),
      AuthAuthenticating() => _loadingPanel('Autenticando...'),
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
                : () => _runRecovery(
                      controller.retryCredentialPersistence,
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
            onPressed: () => _runRecovery(
              controller.restoreSession,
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
                : () => _runRecovery(
                      controller.retryCredentialCleanup,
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
        Text(
          'Sessão autenticada',
          key: const Key('attendant-access-authenticated'),
          style: const TextStyle(fontWeight: FontWeight.w600),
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
      ],
    );
  }

  Future<void> _runRecovery(
    Future<void> Function() recovery, {
    required String diagnosticMessage,
    required String contextDescription,
  }) async {
    try {
      await recovery();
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
