import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/models/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';

const _testToken = 'token-opaco-falso';

Map<String, dynamic> _attendantJson({
  String role = 'ADMIN',
  Object isActive = true,
}) {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'name': 'Atendente Exemplo',
    'email': 'atendente@example.com',
    'role': role,
    'isActive': isActive,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:30:00.000Z',
  };
}

Map<String, dynamic> _authSessionJson({
  Object token = _testToken,
  Object expiresAt = '2026-12-01T20:00:00.000Z',
  Object? attendant,
}) {
  return {
    'token': token,
    'expiresAt': expiresAt,
    'attendant': attendant ?? _attendantJson(),
  };
}

void main() {
  group('AttendantModel', () {
    test('converte atendente ADMIN e datas ISO-8601', () {
      final attendant = AttendantModel.fromJson(_attendantJson());

      expect(attendant.role, AttendantRole.admin);
      expect(attendant.isActive, isTrue);
      expect(attendant.createdAt, DateTime.utc(2026, 12, 1, 10));
      expect(attendant.updatedAt, DateTime.utc(2026, 12, 1, 10, 30));
    });

    test('converte atendente ATTENDANT', () {
      final attendant = AttendantModel.fromJson(
        _attendantJson(role: 'ATTENDANT'),
      );

      expect(attendant.role, AttendantRole.attendant);
    });

    test('rejeita campos obrigatórios ausentes ou com tipos inválidos', () {
      for (final key in [
        'id',
        'name',
        'email',
        'role',
        'isActive',
        'createdAt',
        'updatedAt',
      ]) {
        final missing = _attendantJson()..remove(key);
        expect(
          () => AttendantModel.fromJson(missing),
          throwsFormatException,
          reason: 'Deve exigir $key.',
        );
      }

      final invalidValues = {
        'id': 42,
        'name': true,
        'email': null,
        'role': 1,
        'isActive': 'true',
        'createdAt': 20261201,
        'updatedAt': false,
      };
      for (final entry in invalidValues.entries) {
        expect(
          () => AttendantModel.fromJson({
            ..._attendantJson(),
            entry.key: entry.value,
          }),
          throwsFormatException,
          reason: 'Deve rejeitar tipo inválido em ${entry.key}.',
        );
      }
    });

    test('rejeita papel desconhecido e datas inválidas', () {
      expect(
        () => AttendantModel.fromJson(_attendantJson(role: 'SUPERVISOR')),
        throwsFormatException,
      );
      for (final timestamp in [
        'data-inválida',
        '2026-12-32T10:00:00.000Z',
        '2026-02-30T10:00:00.000Z',
        '2026-12-01T24:00:00.000Z',
        '2026-12-01T10:60:00.000Z',
        '2026-12-01T10:00:60.000Z',
        '2026-12-01',
        '2026-12-01T10:00:00',
      ]) {
        expect(
          () => AttendantModel.fromJson({
            ..._attendantJson(),
            'createdAt': timestamp,
          }),
          throwsFormatException,
          reason: 'Deve rejeitar $timestamp.',
        );
      }
    });

    test('aceita timestamp com timezone ISO-8601', () {
      final attendant = AttendantModel.fromJson({
        ..._attendantJson(),
        'createdAt': '2026-12-01T12:00:00+02:00',
        'updatedAt': '2026-12-01T04:30:00-0530',
      });

      expect(attendant.createdAt, DateTime.utc(2026, 12, 1, 10));
      expect(attendant.updatedAt, DateTime.utc(2026, 12, 1, 10));
    });

    test('rejeita isActive que não seja booleano', () {
      expect(
        () => AttendantModel.fromJson(_attendantJson(isActive: 1)),
        throwsFormatException,
      );
    });
  });

  group('AuthSession', () {
    test('converte resposta de login conforme o contrato', () {
      final session = AuthSession.fromJson(
        _authSessionJson(attendant: _attendantJson()),
      );

      expect(session.token, _testToken);
      expect(session.expiresAt, DateTime.utc(2026, 12, 1, 20));
      expect(session.attendant.role, AttendantRole.admin);
    });

    test('rejeita token vazio, em branco ou de tipo inválido', () {
      for (final token in ['', '   ', 42]) {
        expect(
          () => AuthSession.fromJson(
            _authSessionJson(token: token),
          ),
          throwsFormatException,
        );
      }
    });

    test('rejeita expiresAt inválido ou de tipo incompatível', () {
      for (final expiresAt in [
        'data-inválida',
        '2026-12-32T20:00:00.000Z',
        '2026-02-30T20:00:00.000Z',
        '2026-12-01T20:00:00',
        42,
      ]) {
        expect(
          () => AuthSession.fromJson(
            _authSessionJson(expiresAt: expiresAt),
          ),
          throwsFormatException,
        );
      }
    });

    test('converte expiresAt com offset de timezone', () {
      final session = AuthSession.fromJson(
        _authSessionJson(expiresAt: '2026-12-01T15:00:00-05:00'),
      );

      expect(session.expiresAt, DateTime.utc(2026, 12, 1, 20));
    });

    test('rejeita attendant inválido ou ausente', () {
      for (final attendant in ['não é objeto', <String, dynamic>{}]) {
        expect(
          () => AuthSession.fromJson(
            _authSessionJson(attendant: attendant),
          ),
          throwsFormatException,
        );
      }

      final invalidAttendant = _attendantJson(role: 'UNKNOWN');
      expect(
        () => AuthSession.fromJson(
          _authSessionJson(attendant: invalidAttendant),
        ),
        throwsFormatException,
      );
    });

    test('não expõe token em toString', () {
      final session = AuthSession.fromJson(
        _authSessionJson(attendant: _attendantJson()),
      );

      expect(session.toString(), isNot(contains(_testToken)));
    });
  });
}
