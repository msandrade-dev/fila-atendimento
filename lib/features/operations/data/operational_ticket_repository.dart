import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/models/operational_ticket_model.dart';

class OperationalTicketRepository {
  const OperationalTicketRepository({
    required ApiClient apiClient,
    required AuthController authController,
  })  : _apiClient = apiClient,
        _authController = authController;

  final ApiClient _apiClient;
  final AuthController _authController;

  Future<List<OperationalTicketModel>> findQueueTickets(String queueId) {
    if (queueId.trim().isEmpty) {
      throw ArgumentError.value(queueId, 'queueId');
    }

    final encodedQueueId = Uri.encodeComponent(queueId);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.get(
        'queues/$encodedQueueId/tickets',
        headers: {'Authorization': 'Bearer $attendantToken'},
      );
      if (response is! List<dynamic>) {
        throw const FormatException(
          'A lista de tickets operacionais retornada é inválida.',
        );
      }

      return response.map((item) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException(
            'Um ticket operacional retornado possui formato inválido.',
          );
        }
        return OperationalTicketModel.fromJson(item);
      }).toList(growable: false);
    });
  }
}
