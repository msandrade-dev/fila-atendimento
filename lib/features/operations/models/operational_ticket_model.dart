import 'package:fila_atendimento/core/serialization/iso8601_timestamp.dart';
import 'package:fila_atendimento/features/operations/models/meeting_link_model.dart';

enum OperationalTicketStatus {
  waiting,
  called,
  inService,
  completed,
  cancelled,
  noShow,
}

class OperationalTicketModel {
  const OperationalTicketModel({
    required this.id,
    required this.queueId,
    required this.customerName,
    required this.ticketNumber,
    required this.serviceDate,
    required this.status,
    required this.createdAt,
    required this.calledAt,
    required this.startedAt,
    required this.completedAt,
    required this.noShowAt,
    required this.calledByAttendantId,
    required this.startedByAttendantId,
    required this.completedByAttendantId,
    required this.noShowByAttendantId,
    this.meetingUrl,
  });

  final String id;
  final String queueId;
  final String customerName;
  final int ticketNumber;
  final String serviceDate;
  final OperationalTicketStatus status;
  final DateTime createdAt;
  final DateTime? calledAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? noShowAt;
  final String? calledByAttendantId;
  final String? startedByAttendantId;
  final String? completedByAttendantId;
  final String? noShowByAttendantId;

  /// Link de reunião do ticket. O backend só o envia enquanto o ticket está
  /// chamado ou em atendimento; nos demais casos, o valor é `null`.
  final String? meetingUrl;

  /// Cópia do ticket com outro link de reunião.
  OperationalTicketModel withMeetingUrl(String? value) {
    return OperationalTicketModel(
      id: id,
      queueId: queueId,
      customerName: customerName,
      ticketNumber: ticketNumber,
      serviceDate: serviceDate,
      status: status,
      createdAt: createdAt,
      calledAt: calledAt,
      startedAt: startedAt,
      completedAt: completedAt,
      noShowAt: noShowAt,
      calledByAttendantId: calledByAttendantId,
      startedByAttendantId: startedByAttendantId,
      completedByAttendantId: completedByAttendantId,
      noShowByAttendantId: noShowByAttendantId,
      meetingUrl: value,
    );
  }

  factory OperationalTicketModel.fromJson(Map<String, dynamic> json) {
    return OperationalTicketModel(
      id: _requiredString(json, 'id'),
      queueId: _requiredString(json, 'queueId'),
      customerName: _requiredString(json, 'customerName'),
      ticketNumber: _requiredInteger(json, 'ticketNumber'),
      serviceDate: _requiredServiceDate(json, 'serviceDate'),
      status: switch (_requiredString(json, 'status')) {
        'WAITING' => OperationalTicketStatus.waiting,
        'CALLED' => OperationalTicketStatus.called,
        'IN_SERVICE' => OperationalTicketStatus.inService,
        'COMPLETED' => OperationalTicketStatus.completed,
        'CANCELLED' => OperationalTicketStatus.cancelled,
        'NO_SHOW' => OperationalTicketStatus.noShow,
        _ =>
          throw const FormatException('status do ticket operacional inválido.'),
      },
      createdAt: _requiredTimestamp(json, 'createdAt'),
      calledAt: _optionalTimestamp(json, 'calledAt'),
      startedAt: _optionalTimestamp(json, 'startedAt'),
      completedAt: _optionalTimestamp(json, 'completedAt'),
      noShowAt: _optionalTimestamp(json, 'noShowAt'),
      calledByAttendantId: _optionalString(json, 'calledByAttendantId'),
      startedByAttendantId: _optionalString(json, 'startedByAttendantId'),
      completedByAttendantId: _optionalString(json, 'completedByAttendantId'),
      noShowByAttendantId: _optionalString(json, 'noShowByAttendantId'),
      meetingUrl: _optionalMeetingUrl(json),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException(
        '$key do ticket operacional deve ser texto não vazio.');
  }
  return value;
}

int _requiredInteger(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('$key do ticket operacional deve ser inteiro.');
  }
  return value;
}

String _requiredServiceDate(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  final parsed = DateTime.tryParse(value);
  if (match == null ||
      parsed == null ||
      parsed.year != int.parse(match.group(1)!) ||
      parsed.month != int.parse(match.group(2)!) ||
      parsed.day != int.parse(match.group(3)!)) {
    throw FormatException(
        '$key do ticket operacional deve ser uma data válida.');
  }
  return value;
}

DateTime _requiredTimestamp(Map<String, dynamic> json, String key) {
  if (!json.containsKey(key)) {
    throw FormatException('$key do ticket operacional é obrigatório.');
  }
  return parseIso8601Timestamp(json[key], '$key do ticket operacional');
}

DateTime? _optionalTimestamp(Map<String, dynamic> json, String key) {
  if (!json.containsKey(key)) {
    throw FormatException('$key do ticket operacional é obrigatório.');
  }
  final value = json[key];
  if (value == null) {
    return null;
  }
  return parseIso8601Timestamp(value, '$key do ticket operacional');
}

String? _optionalString(Map<String, dynamic> json, String key) {
  if (!json.containsKey(key)) {
    throw FormatException('$key do ticket operacional é obrigatório.');
  }
  final value = json[key];
  if (value == null || value is String) {
    return value as String?;
  }
  throw FormatException('$key do ticket operacional deve ser texto ou null.');
}

String? _optionalMeetingUrl(Map<String, dynamic> json) {
  final value = json['meetingUrl'];
  if (value == null) {
    return null;
  }
  if (value is! String || !isGoogleMeetUrl(value)) {
    throw const FormatException(
      'meetingUrl do ticket operacional é inválido.',
    );
  }
  return value;
}
