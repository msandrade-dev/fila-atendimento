import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/queue/models/ticket_model.dart';

class TicketRepository {
  const TicketRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<TicketCreationResult> create({
    required String queueId,
    required String customerName,
  }) async {
    final response = await _apiClient.post(
      'queues/$queueId/tickets',
      body: {'customerName': customerName.trim()},
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException(
          'A resposta de criação do ticket é inválida.');
    }
    return TicketCreationResult.fromJson(response);
  }

  Future<TicketModel> findMine(String accessToken) async {
    final response = await _apiClient.get(
      'tickets/me',
      headers: _authorizationHeader(accessToken),
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('A resposta do ticket é inválida.');
    }
    return TicketModel.fromJson(response);
  }

  Future<TicketModel> cancelMine(String accessToken) async {
    final response = await _apiClient.post(
      'tickets/me/cancel',
      headers: _authorizationHeader(accessToken),
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('A resposta do cancelamento é inválida.');
    }
    return TicketModel.fromJson(response);
  }
}

Map<String, String> _authorizationHeader(String accessToken) {
  if (accessToken.isEmpty) {
    throw ArgumentError.value(accessToken, 'accessToken');
  }
  return {'Authorization': 'Bearer $accessToken'};
}
