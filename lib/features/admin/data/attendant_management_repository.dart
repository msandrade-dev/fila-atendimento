import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';

/// Acesso às rotas de gestão de funcionários, exclusivas do papel ADMIN.
class AttendantManagementRepository {
  const AttendantManagementRepository({
    required ApiClient apiClient,
    required AuthController authController,
  })  : _apiClient = apiClient,
        _authController = authController;

  final ApiClient _apiClient;
  final AuthController _authController;

  Future<List<AttendantModel>> findAll() {
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.get(
        'attendants',
        headers: _authorization(attendantToken),
      );
      if (response is! List<dynamic>) {
        throw const FormatException(
          'A lista de atendentes retornada é inválida.',
        );
      }
      return response.map(_parseAttendant).toList(growable: false);
    });
  }

  /// Cadastra um funcionário. O backend aceita somente o papel ATTENDANT.
  Future<AttendantModel> create({
    required String name,
    required String email,
    required String password,
  }) {
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.post(
        'attendants',
        body: {
          'name': name.trim(),
          'email': email.trim(),
          'password': password,
          'role': 'ATTENDANT',
        },
        headers: _authorization(attendantToken),
      );
      return _parseAttendant(response);
    });
  }

  /// Atualiza somente os campos informados. Papéis não podem ser alterados.
  Future<AttendantModel> update(
    String id, {
    String? name,
    String? email,
    bool? isActive,
  }) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id');
    }
    final body = <String, Object>{
      if (name != null) 'name': name.trim(),
      if (email != null) 'email': email.trim(),
      if (isActive != null) 'isActive': isActive,
    };
    if (body.isEmpty) {
      throw ArgumentError('Informe ao menos um campo para atualizar.');
    }

    final encodedId = Uri.encodeComponent(id);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.patch(
        'attendants/$encodedId',
        body: body,
        headers: _authorization(attendantToken),
      );
      return _parseAttendant(response);
    });
  }

  /// Define uma senha provisória para outro funcionário. O backend encerra
  /// todas as sessões dele.
  Future<void> resetPassword(String id, String newPassword) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id');
    }
    final encodedId = Uri.encodeComponent(id);
    return _authController.withAuthenticatedRequest((attendantToken) async {
      final response = await _apiClient.put(
        'attendants/$encodedId/password',
        body: {'newPassword': newPassword},
        headers: _authorization(attendantToken),
      );
      if (response != null) {
        throw const FormatException(
          'A resposta da redefinição de senha deve ser HTTP 204.',
        );
      }
    });
  }

  Map<String, String> _authorization(String attendantToken) =>
      {'Authorization': 'Bearer $attendantToken'};

  AttendantModel _parseAttendant(Object? item) {
    if (item is! Map<String, dynamic>) {
      throw const FormatException(
        'Um atendente retornado possui formato inválido.',
      );
    }
    return AttendantModel.fromJson(item);
  }
}
