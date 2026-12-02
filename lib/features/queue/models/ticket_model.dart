enum TicketStatus {
  waiting,
  called,
  inService,
  completed,
  cancelled,
  noShow,
}

class TicketModel {
  const TicketModel({
    required this.id,
    required this.queueId,
    required this.queueName,
    required this.customerName,
    required this.ticketNumber,
    required this.serviceDate,
    required this.status,
    required this.position,
    required this.createdAt,
    required this.meetingUrl,
    required this.meetingUrlUpdatedAt,
  });

  final String id;
  final String queueId;
  final String queueName;
  final String customerName;
  final int ticketNumber;
  final String serviceDate;
  final TicketStatus status;
  final int? position;
  final String createdAt;
  final String? meetingUrl;
  final String? meetingUrlUpdatedAt;

  factory TicketModel.fromJson(Map<String, dynamic> json) {
    final rawPosition = json['position'];
    final position = _optionalInteger(rawPosition, 'position');
    final rawMeetingUrl = json['meetingUrl'];
    final rawMeetingUrlUpdatedAt = json['meetingUrlUpdatedAt'];
    final meetingUrl = _optionalString(rawMeetingUrl, 'meetingUrl');
    final meetingUrlUpdatedAt =
        _optionalString(rawMeetingUrlUpdatedAt, 'meetingUrlUpdatedAt');

    if (meetingUrl != null) {
      final uri = Uri.tryParse(meetingUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'meet.google.com' ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('meetingUrl da resposta é inválido.');
      }
    }

    return TicketModel(
      id: _requiredString(json, 'id'),
      queueId: _requiredString(json, 'queueId'),
      queueName: _requiredString(json, 'queueName'),
      customerName: _requiredString(json, 'customerName'),
      ticketNumber: _requiredInteger(json, 'ticketNumber'),
      serviceDate: _requiredString(json, 'serviceDate'),
      status: switch (_requiredString(json, 'status')) {
        'WAITING' => TicketStatus.waiting,
        'CALLED' => TicketStatus.called,
        'IN_SERVICE' => TicketStatus.inService,
        'COMPLETED' => TicketStatus.completed,
        'CANCELLED' => TicketStatus.cancelled,
        'NO_SHOW' => TicketStatus.noShow,
        _ => throw const FormatException('status do ticket inválido.'),
      },
      position: position,
      createdAt: _requiredString(json, 'createdAt'),
      meetingUrl: meetingUrl,
      meetingUrlUpdatedAt: meetingUrlUpdatedAt,
    );
  }
}

class TicketCreationResult {
  const TicketCreationResult({
    required this.ticket,
    required this.accessToken,
  });

  final TicketModel ticket;
  final String accessToken;

  factory TicketCreationResult.fromJson(Map<String, dynamic> json) {
    final rawTicket = json['ticket'];
    final accessToken = json['accessToken'];
    if (rawTicket is! Map<String, dynamic> ||
        accessToken is! String ||
        accessToken.isEmpty) {
      throw const FormatException('Resposta de criação do ticket inválida.');
    }

    return TicketCreationResult(
      ticket: TicketModel.fromJson(rawTicket),
      accessToken: accessToken,
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('$key do ticket deve ser texto.');
  }
  return value;
}

int _requiredInteger(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('$key do ticket deve ser inteiro.');
  }
  return value;
}

int? _optionalInteger(Object? value, String key) {
  if (value == null || value is int) {
    return value as int?;
  }
  throw FormatException('$key do ticket deve ser inteiro ou null.');
}

String? _optionalString(Object? value, String key) {
  if (value == null || value is String) {
    return value as String?;
  }
  throw FormatException('$key do ticket deve ser texto ou null.');
}
