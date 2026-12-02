import 'package:fila_atendimento/features/auth/models/attendant_model.dart';

class AuthSession {
  AuthSession({
    required this.token,
    required this.expiresAt,
    required this.attendant,
  }) {
    if (token.trim().isEmpty) {
      throw ArgumentError('O token da sessão não pode ser vazio.');
    }
  }

  final String token;
  final DateTime expiresAt;
  final AttendantModel attendant;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const FormatException('token da sessão deve ser texto não vazio.');
    }

    final expiresAt = parseIso8601Timestamp(json['expiresAt'], 'expiresAt');

    final attendantValue = json['attendant'];
    if (attendantValue is! Map<String, dynamic>) {
      throw const FormatException('attendant deve ser um objeto JSON.');
    }

    return AuthSession(
      token: token,
      expiresAt: expiresAt,
      attendant: AttendantModel.fromJson(attendantValue),
    );
  }

  @override
  String toString() =>
      'AuthSession(expiresAt: $expiresAt, role: ${attendant.role.name})';
}
