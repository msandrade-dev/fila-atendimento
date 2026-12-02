import 'package:fila_atendimento/features/admin/attendant_management_controller.dart';
import 'package:fila_atendimento/features/admin/attendants_page.dart';
import 'package:fila_atendimento/features/admin/queue_management_controller.dart';
import 'package:fila_atendimento/features/admin/queues_management_page.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/theme/atendimento_smart_theme.dart';
import 'package:flutter/material.dart';
import 'package:signals_flutter/signals_flutter.dart';

/// Menu das funções exclusivas do administrador.
class AdminPage extends StatefulWidget {
  const AdminPage({
    required this.authController,
    required this.attendantManagementController,
    this.queueManagementController,
    super.key,
  });

  final AuthController authController;
  final AttendantManagementController attendantManagementController;
  final QueueManagementController? queueManagementController;

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  bool _returnScheduled = false;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) {
        final state = widget.authController.state.value;
        if (state is! AuthAuthenticated) {
          _scheduleReturnToAccess();
          return Scaffold(
            appBar: AppBar(title: const Text('Área do administrador')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Área do administrador')),
          body: SafeArea(
            child: ListView(
              key: const Key('admin-content'),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
              children: [
                Text(
                  'Administração',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                const Text('Gerencie a equipe e as filas do estabelecimento.'),
                const SizedBox(height: 12),
                if (state.attendant.role != AttendantRole.admin)
                  Text(
                    'Somente administradores podem acessar esta área.',
                    key: const Key('admin-forbidden-notice'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  )
                else ...[
                  _AdminEntry(
                    key: const Key('open-attendants-management-button'),
                    icon: Icons.group_outlined,
                    title: 'Atendentes',
                    description: 'Cadastrar, editar e desativar funcionários',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => AttendantsPage(
                          authController: widget.authController,
                          controller: widget.attendantManagementController,
                        ),
                      ),
                    ),
                  ),
                  _AdminEntry(
                    key: const Key('admin-queues-entry'),
                    icon: Icons.view_list_outlined,
                    title: 'Filas',
                    description: 'Criar, editar, ativar e excluir filas',
                    onTap: widget.queueManagementController == null
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (context) => QueuesManagementPage(
                                  authController: widget.authController,
                                  controller: widget.queueManagementController!,
                                ),
                              ),
                            ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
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
        widget.attendantManagementController.clearSessionData();
        widget.queueManagementController?.clearSessionData();
        // Remove esta rota mesmo que outra tela administrativa esteja acima.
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

class _AdminEntry extends StatelessWidget {
  const _AdminEntry({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String description;

  /// Sem ação, a entrada aparece desabilitada e marcada como "Em breve".
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isAvailable = onTap != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        enabled: isAvailable,
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Icon(
          icon,
          color: isAvailable
              ? Theme.of(context).colorScheme.secondary
              : AtendimentoSmartColors.blueGray,
        ),
        title: Text(title),
        subtitle: Text(description),
        trailing: isAvailable
            ? const Icon(Icons.chevron_right)
            : Chip(
                label: const Text('Em breve'),
                backgroundColor:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
      ),
    );
  }
}
