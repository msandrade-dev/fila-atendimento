export 'package:fila_atendimento/core/serialization/iso8601_timestamp.dart'
    show parseIso8601Timestamp;

import 'package:fila_atendimento/core/serialization/iso8601_timestamp.dart';

enum AttendantRole {
  admin,
  attendant,
}

class AttendantModel {
  const AttendantModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String email;
  final AttendantRole role;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory AttendantModel.fromJson(Map<String, dynamic> json) {
    return AttendantModel(
      id: _requiredString(json, 'id'),
      name: _requiredString(json, 'name'),
      email: _requiredString(json, 'email'),
      role: switch (_requiredString(json, 'role')) {
        'ADMIN' => AttendantRole.admin,
        'ATTENDANT' => AttendantRole.attendant,
        _ => throw const FormatException('role do atendente inválido.'),
      },
      isActive: _requiredBoolean(json, 'isActive'),
      createdAt: _requiredDateTime(json, 'createdAt'),
      updatedAt: _requiredDateTime(json, 'updatedAt'),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$key do atendente deve ser texto não vazio.');
  }
  return value;
}

bool _requiredBoolean(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) {
    throw FormatException('$key do atendente deve ser booleano.');
  }
  return value;
}

DateTime _requiredDateTime(Map<String, dynamic> json, String key) {
  return parseIso8601Timestamp(json[key], '$key do atendente');
}
