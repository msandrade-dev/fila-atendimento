import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';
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

  /// Chama o próximo ticket aguardando da fila. Retorna `null` quando não há
  /// clientes aguardando.
  Future<OperationalTicketModel?> callNext(String queueId) {
    if (queueId.trim().isEmpty) {
      throw ArgumentError.value(queueId, 'queueId');
    }

    final encodedQueueId = Uri.encodeComponent(queueId);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.post(
        'queues/$encodedQueueId/call-next',
        headers: {'Authorization': 'Bearer $attendantToken'},
      );
      if (response is! Map<String, dynamic> ||
          !response.containsKey('ticket')) {
        throw const FormatException(
          'A resposta ao chamar o próximo cliente é inválida.',
        );
      }

      final ticket = response['ticket'];
      if (ticket == null) {
        return null;
      }
      if (ticket is! Map<String, dynamic>) {
        throw const FormatException(
          'O ticket chamado possui formato inválido.',
        );
      }
      return OperationalTicketModel.fromJson(ticket);
    });
  }

  Future<OperationalTicketModel> startService(String ticketId) =>
      _transitionTicket(ticketId, 'start');

  Future<OperationalTicketModel> completeService(String ticketId) =>
      _transitionTicket(ticketId, 'complete');

  Future<OperationalTicketModel> registerNoShow(String ticketId) =>
      _transitionTicket(ticketId, 'no-show');

  /// Cadastra ou substitui o link do Google Meet de um ticket chamado ou em
  /// atendimento.
  Future<MeetingLinkModel> updateMeetingLink(
    String ticketId,
    String meetingUrl,
  ) {
    if (ticketId.trim().isEmpty) {
      throw ArgumentError.value(ticketId, 'ticketId');
    }

    final encodedTicketId = Uri.encodeComponent(ticketId);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.put(
        'tickets/$encodedTicketId/meeting-link',
        body: {'meetingUrl': meetingUrl.trim()},
        headers: {'Authorization': 'Bearer $attendantToken'},
      );
      if (response is! Map<String, dynamic>) {
        throw const FormatException(
          'O link da reunião retornado possui formato inválido.',
        );
      }
      return MeetingLinkModel.fromJson(response);
    });
  }

  Future<OperationalTicketModel> _transitionTicket(
    String ticketId,
    String operation,
  ) {
    if (ticketId.trim().isEmpty) {
      throw ArgumentError.value(ticketId, 'ticketId');
    }

    final encodedTicketId = Uri.encodeComponent(ticketId);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.post(
        'tickets/$encodedTicketId/$operation',
        headers: {'Authorization': 'Bearer $attendantToken'},
      );
      if (response is! Map<String, dynamic>) {
        throw const FormatException(
          'O ticket operacional retornado possui formato inválido.',
        );
      }
      return OperationalTicketModel.fromJson(response);
    });
  }
}
