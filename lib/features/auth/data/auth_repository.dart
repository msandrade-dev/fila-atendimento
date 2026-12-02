import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/models/auth_session.dart';

class AuthRepository {
  const AuthRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final response = await _apiClient.post(
      'auth/login',
      body: {
        'email': email.trim(),
        'password': password,
      },
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException('A resposta do login é inválida.');
    }
    return AuthSession.fromJson(response);
  }

  Future<AttendantModel> findMe(String attendantToken) async {
    final response = await _apiClient.get(
      'auth/me',
      headers: _authorizationHeader(attendantToken),
    );
    if (response is! Map<String, dynamic>) {
      throw const FormatException(
        'A resposta do atendente autenticado é inválida.',
      );
    }
    return AttendantModel.fromJson(response);
  }

  Future<void> logout(String attendantToken) async {
    final response = await _apiClient.post(
      'auth/logout',
      headers: _authorizationHeader(attendantToken),
    );
    if (response != null) {
      throw const FormatException('A resposta do logout deve ser HTTP 204.');
    }
  }
}

Map<String, String> _authorizationHeader(String attendantToken) {
  if (attendantToken.trim().isEmpty) {
    throw ArgumentError('O token do atendente não pode ser vazio.');
  }
  return {'Authorization': 'Bearer $attendantToken'};
}
