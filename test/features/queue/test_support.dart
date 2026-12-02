import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/queue/data/client_token_storage.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:fila_atendimento/features/queue/data/meeting_link_launcher.dart';
import 'package:fila_atendimento/features/queue/queue_controller.dart';
import 'package:http/http.dart' as http;

const testQueueId = '11111111-1111-4111-8111-111111111111';
const testAccessToken = 'token-falso-de-teste';

Map<String, dynamic> queueJson({
  String id = testQueueId,
  String status = 'ACTIVE',
}) {
  return {
    'id': id,
    'name': 'Recepção',
    'description': 'Atendimento geral',
    'status': status,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:00:00.000Z',
  };
}

Map<String, dynamic> ticketJson({
  String status = 'WAITING',
  int? position = 1,
  String? meetingUrl,
  String? meetingUrlUpdatedAt,
}) {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'queueId': testQueueId,
    'queueName': 'Recepção',
    'customerName': 'Maria Silva',
    'ticketNumber': 14,
    'serviceDate': '2026-12-01',
    'status': status,
    'position': position,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'meetingUrl': meetingUrl,
    'meetingUrlUpdatedAt': meetingUrlUpdatedAt,
  };
}

Map<String, dynamic> ticketCreationJson() {
  return {
    'ticket': ticketJson(),
    'accessToken': testAccessToken,
  };
}

class MemoryClientTokenStorage implements ClientTokenStorage {
  String? token;
  int reads = 0;
  int writes = 0;
  int deletes = 0;
  int readFailuresRemaining = 0;
  int saveFailuresRemaining = 0;
  int deleteFailuresRemaining = 0;

  @override
  Future<String?> readToken() async {
    reads++;
    if (readFailuresRemaining > 0) {
      readFailuresRemaining--;
      throw const ClientTokenStorageException(
        ClientTokenStorageOperation.read,
      );
    }
    return token;
  }

  @override
  Future<void> saveToken(String value) async {
    writes++;
    if (saveFailuresRemaining > 0) {
      saveFailuresRemaining--;
      throw const ClientTokenStorageException(
        ClientTokenStorageOperation.save,
      );
    }
    token = value;
  }

  @override
  Future<void> deleteToken() async {
    deletes++;
    if (deleteFailuresRemaining > 0) {
      deleteFailuresRemaining--;
      throw const ClientTokenStorageException(
        ClientTokenStorageOperation.delete,
      );
    }
    token = null;
  }
}

class RecordingMeetingLinkLauncher implements MeetingLinkLauncher {
  Uri? lastOpenedUri;

  @override
  Future<bool> open(Uri uri) async {
    lastOpenedUri = uri;
    return true;
  }
}

QueueController controllerFor({
  required http.Client client,
  required ClientTokenStorage tokenStorage,
}) {
  final apiClient = ApiClient(
    config: ApiConfig(baseUrl: 'http://localhost:3000'),
    client: client,
  );
  return QueueController(
    queueRepository: QueueRepository(apiClient),
    ticketRepository: TicketRepository(apiClient),
    tokenStorage: tokenStorage,
  );
}
