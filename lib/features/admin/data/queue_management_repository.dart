import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';

/// Criação, edição e exclusão de filas pela área do administrador.
///
/// As requisições enviam a sessão do administrador. O backend ainda não exige
/// autenticação nessas rotas; o envio prepara o aplicativo para quando exigir.
class QueueManagementRepository {
  const QueueManagementRepository({
    required ApiClient apiClient,
    required AuthController authController,
  })  : _apiClient = apiClient,
        _authController = authController;

  final ApiClient _apiClient;
  final AuthController _authController;

  /// Cria uma fila ativa.
  Future<QueueModel> create({required String name, String? description}) {
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.post(
        'queues',
        body: {
          'name': name.trim(),
          'description': _normalizeDescription(description),
        },
        headers: _authorization(attendantToken),
      );
      return _parseQueue(response);
    });
  }

  /// Atualiza somente os campos informados. Para remover a descrição, use
  /// [clearDescription].
  Future<QueueModel> update(
    String id, {
    String? name,
    String? description,
    bool clearDescription = false,
    QueueStatus? status,
  }) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id');
    }
    final body = <String, Object?>{
      if (name != null) 'name': name.trim(),
      if (clearDescription)
        'description': null
      else if (description != null)
        'description': _normalizeDescription(description),
      if (status != null)
        'status': status == QueueStatus.active ? 'ACTIVE' : 'INACTIVE',
    };
    if (body.isEmpty) {
      throw ArgumentError('Informe ao menos um campo para atualizar.');
    }

    final encodedId = Uri.encodeComponent(id);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.patch(
        'queues/$encodedId',
        body: body,
        headers: _authorization(attendantToken),
      );
      return _parseQueue(response);
    });
  }

  /// Exclui a fila. O backend recusa filas que já possuem tickets.
  Future<void> delete(String id) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id');
    }
    final encodedId = Uri.encodeComponent(id);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      await _apiClient.delete(
        'queues/$encodedId',
        headers: _authorization(attendantToken),
      );
    });
  }

  Map<String, String> _authorization(String attendantToken) =>
      {'Authorization': 'Bearer $attendantToken'};

  String? _normalizeDescription(String? description) {
    final trimmed = description?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  QueueModel _parseQueue(Object? response) {
    if (response is! Map<String, dynamic>) {
      throw const FormatException('A fila retornada possui formato inválido.');
    }
    return QueueModel.fromJson(response);
  }
}
