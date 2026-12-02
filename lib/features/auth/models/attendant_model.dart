enum AttendantRole {
  admin,
  attendant,
}

final _iso8601TimestampPattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?([Zz]|([+-])(\d{2}):?(\d{2}))$',
);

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

/// Parses a complete ISO-8601 timestamp with an explicit timezone.
DateTime parseIso8601Timestamp(Object? value, String fieldName) {
  final errorMessage = '$fieldName deve ser um timestamp ISO-8601 válido.';
  if (value is! String) {
    throw FormatException(errorMessage);
  }

  final match = _iso8601TimestampPattern.firstMatch(value);
  if (match == null) {
    throw FormatException(errorMessage);
  }

  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  final fraction = match.group(7);
  final timezone = match.group(8)!;
  final timezoneHour = match.group(10);
  final timezoneMinute = match.group(11);

  if (month < 1 ||
      month > 12 ||
      day < 1 ||
      day > _daysInMonth(year, month) ||
      hour > 23 ||
      minute > 59 ||
      second > 59 ||
      (timezoneHour != null && int.parse(timezoneHour) > 23) ||
      (timezoneMinute != null && int.parse(timezoneMinute) > 59)) {
    throw FormatException(errorMessage);
  }

  final normalizedFraction =
      fraction == null ? '' : '.${fraction.padRight(6, '0').substring(0, 6)}';
  final normalizedTimezone = switch (timezone.toUpperCase()) {
    'Z' => 'Z',
    _ when timezone.contains(':') => timezone,
    _ => '${timezone.substring(0, 3)}:${timezone.substring(3)}',
  };
  final normalizedTimestamp =
      '${match.group(1)}-${match.group(2)}-${match.group(3)}'
      'T${match.group(4)}:${match.group(5)}:${match.group(6)}'
      '$normalizedFraction$normalizedTimezone';
  final dateTime = DateTime.tryParse(normalizedTimestamp);
  if (dateTime == null) {
    throw FormatException(errorMessage);
  }

  return dateTime;
}

int _daysInMonth(int year, int month) {
  if (month == 2) {
    final isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    return isLeapYear ? 29 : 28;
  }
  return switch (month) {
    4 || 6 || 9 || 11 => 30,
    _ => 31,
  };
}
