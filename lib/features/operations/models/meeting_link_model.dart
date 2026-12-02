import 'package:fila_atendimento/core/serialization/iso8601_timestamp.dart';

/// Mesma regra do backend: HTTPS, host exato `meet.google.com` e sem
/// credenciais na URL.
bool isGoogleMeetUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'meet.google.com' &&
      uri.userInfo.isEmpty;
}

/// Link de reunião registrado pelo atendente para um ticket.
class MeetingLinkModel {
  const MeetingLinkModel({
    required this.ticketId,
    required this.meetingUrl,
    required this.updatedAt,
  });

  final String ticketId;
  final String meetingUrl;
  final DateTime updatedAt;

  factory MeetingLinkModel.fromJson(Map<String, dynamic> json) {
    final ticketId = json['ticketId'];
    if (ticketId is! String || ticketId.trim().isEmpty) {
      throw const FormatException(
        'ticketId do link da reunião deve ser texto não vazio.',
      );
    }

    final meetingUrl = json['meetingUrl'];
    if (meetingUrl is! String || !isGoogleMeetUrl(meetingUrl)) {
      throw const FormatException('meetingUrl do link da reunião é inválido.');
    }

    if (!json.containsKey('meetingUrlUpdatedAt')) {
      throw const FormatException(
        'meetingUrlUpdatedAt do link da reunião é obrigatório.',
      );
    }

    return MeetingLinkModel(
      ticketId: ticketId,
      meetingUrl: meetingUrl,
      updatedAt: parseIso8601Timestamp(
        json['meetingUrlUpdatedAt'],
        'meetingUrlUpdatedAt do link da reunião',
      ),
    );
  }
}
