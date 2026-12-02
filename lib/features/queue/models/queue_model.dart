import 'package:fila_atendimento/core/serialization/iso8601_timestamp.dart';

enum QueueStatus {
  active,
  inactive,
}

class QueueModel {
  const QueueModel({
    required this.id,
    required this.name,
    required this.description,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final QueueStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory QueueModel.fromJson(Map<String, dynamic> json) {
    final description = json['description'];
    if (description != null && description is! String) {
      throw const FormatException(
          'description da fila deve ser texto ou null.');
    }

    return QueueModel(
      id: _requiredString(json, 'id'),
      name: _requiredString(json, 'name'),
      description: description as String?,
      status: switch (_requiredString(json, 'status')) {
        'ACTIVE' => QueueStatus.active,
        'INACTIVE' => QueueStatus.inactive,
        _ => throw const FormatException('status da fila inválido.'),
      },
      createdAt: parseIso8601Timestamp(json['createdAt'], 'createdAt da fila'),
      updatedAt: parseIso8601Timestamp(json['updatedAt'], 'updatedAt da fila'),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('$key da fila deve ser texto.');
  }
  return value;
}
