import 'package:flutter/material.dart';

class PasswordFormData {
  const PasswordFormData({required this.newPassword, this.currentPassword});

  final String? currentPassword;
  final String newPassword;
}

/// Formulário de senha usado para trocar a própria senha (com a senha atual)
/// e para o administrador redefinir a senha de outro funcionário. Erros do
/// backend aparecem no próprio diálogo, sem perder o que foi digitado.
class PasswordFormDialog extends StatefulWidget {
  const PasswordFormDialog({
    required this.title,
    required this.submitLabel,
    required this.onSubmit,
    this.description,
    this.askCurrentPassword = false,
    super.key,
  });

  final String title;
  final String? description;
  final String submitLabel;
  final bool askCurrentPassword;

  /// Retorna a mensagem de erro, ou `null` para fechar o diálogo.
  final Future<String?> Function(PasswordFormData data) onSubmit;

  @override
  State<PasswordFormDialog> createState() => _PasswordFormDialogState();
}

class _PasswordFormDialogState extends State<PasswordFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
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
              if (widget.description != null) ...[
                Text(
                  widget.description!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (widget.askCurrentPassword) ...[
                _passwordField(
                  key: const Key('current-password-field'),
                  controller: _currentController,
                  label: 'Senha atual',
                  autofocus: true,
                  validator: (value) =>
                      (value ?? '').isEmpty ? 'Informe a senha atual.' : null,
                ),
                const SizedBox(height: 16),
              ],
              _passwordField(
                key: const Key('new-password-field'),
                controller: _newController,
                label: 'Nova senha',
                helperText: 'Entre 12 e 128 caracteres.',
                autofocus: !widget.askCurrentPassword,
                validator: _validateNewPassword,
              ),
              const SizedBox(height: 16),
              _passwordField(
                key: const Key('new-password-confirmation-field'),
                controller: _confirmationController,
                label: 'Confirmar nova senha',
                isLast: true,
                validator: (value) => value == _newController.text
                    ? null
                    : 'As senhas não conferem.',
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Card(
                  key: const Key('password-form-error'),
                  margin: EdgeInsets.zero,
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!),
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
          key: const Key('confirm-password-form-button'),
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

  Widget _passwordField({
    required Key key,
    required TextEditingController controller,
    required String label,
    required FormFieldValidator<String> validator,
    String? helperText,
    bool autofocus = false,
    bool isLast = false,
  }) {
    return TextFormField(
      key: key,
      controller: controller,
      enabled: !_isSubmitting,
      autofocus: autofocus,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: isLast ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: isLast ? (_) => _submit() : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        border: const OutlineInputBorder(),
      ),
      validator: validator,
    );
  }

  String? _validateNewPassword(String? value) {
    final password = value ?? '';
    if (password.length < 12 || password.length > 128) {
      return 'A senha deve ter entre 12 e 128 caracteres.';
    }
    if (password.trim().isEmpty) {
      return 'A senha não pode conter somente espaços.';
    }
    if (widget.askCurrentPassword && password == _currentController.text) {
      return 'A nova senha deve ser diferente da atual.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_isSubmitting || !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(
      PasswordFormData(
        currentPassword:
            widget.askCurrentPassword ? _currentController.text : null,
        newPassword: _newController.text,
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
}
