import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';

class QueueRepository {
  const QueueRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<List<QueueModel>> findActiveQueues() async {
    final response = await _apiClient.get('queues');
    if (response is! List<dynamic>) {
      throw const FormatException('A lista de filas retornada é inválida.');
    }

    return response
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException(
                'Uma fila retornada possui formato inválido.');
          }
          return QueueModel.fromJson(item);
        })
        .where((queue) => queue.status == QueueStatus.active)
        .toList(
          growable: false,
        );
  }
}
