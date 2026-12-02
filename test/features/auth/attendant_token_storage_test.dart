import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const _attendantToken = 'token-atendente-falso';
const _sensitiveFailureDetail = 'detalhe-sensivel-falso';

void main() {
  group('FlutterSecureAttendantTokenStorage', () {
    test('lê ausência e presença da credencial pela chave do atendente',
        () async {
      final nativeStorage = _MemoryFlutterSecureStorage();
      final storage = FlutterSecureAttendantTokenStorage(
        storage: nativeStorage,
      );

      expect(await storage.readToken(), isNull);
      nativeStorage.values['attendant_session_token'] = _attendantToken;
      expect(await storage.readToken(), _attendantToken);
      expect(nativeStorage.readKeys, [
        'attendant_session_token',
        'attendant_session_token',
      ]);
    });

    test('grava e remove somente a chave do atendente', () async {
      final nativeStorage = _MemoryFlutterSecureStorage()
        ..values['client_ticket_access_token'] = 'token-cliente-falso';
      final storage = FlutterSecureAttendantTokenStorage(
        storage: nativeStorage,
      );

      await storage.saveToken(_attendantToken);

      expect(
        nativeStorage.values['attendant_session_token'],
        _attendantToken,
      );
      expect(
        nativeStorage.values['client_ticket_access_token'],
        'token-cliente-falso',
      );

      await storage.deleteToken();

      expect(
          nativeStorage.values.containsKey('attendant_session_token'), isFalse);
      expect(
        nativeStorage.values['client_ticket_access_token'],
        'token-cliente-falso',
      );
      expect(nativeStorage.writeKeys, ['attendant_session_token']);
      expect(nativeStorage.deleteKeys, ['attendant_session_token']);
    });

    test('rejeita token vazio ou composto somente por espaços', () {
      final nativeStorage = _MemoryFlutterSecureStorage();
      final storage = FlutterSecureAttendantTokenStorage(
        storage: nativeStorage,
      );

      for (final token in ['', '   ']) {
        expect(
          () => storage.saveToken(token),
          throwsArgumentError,
        );
      }
      expect(nativeStorage.writeKeys, isEmpty);
    });

    test('converte PlatformException sem expor detalhes sensíveis', () async {
      for (final operation in AttendantTokenStorageOperation.values) {
        final nativeStorage = _MemoryFlutterSecureStorage();
        nativeStorage.setFailure(
          operation,
          PlatformException(
            code: 'secure_storage_failure',
            message: _sensitiveFailureDetail,
            details: _sensitiveFailureDetail,
          ),
        );
        final storage = FlutterSecureAttendantTokenStorage(
          storage: nativeStorage,
        );

        await _expectStorageException(storage, operation);
      }
    });

    test('converte MissingPluginException sem expor detalhes sensíveis',
        () async {
      for (final operation in AttendantTokenStorageOperation.values) {
        final nativeStorage = _MemoryFlutterSecureStorage();
        nativeStorage.setFailure(
          operation,
          MissingPluginException(_sensitiveFailureDetail),
        );
        final storage = FlutterSecureAttendantTokenStorage(
          storage: nativeStorage,
        );

        await _expectStorageException(storage, operation);
      }
    });
  });
}

Future<void> _expectStorageException(
  AttendantTokenStorage storage,
  AttendantTokenStorageOperation operation,
) async {
  final Future<void> operationFuture = switch (operation) {
    AttendantTokenStorageOperation.read => _read(storage),
    AttendantTokenStorageOperation.save => storage.saveToken(_attendantToken),
    AttendantTokenStorageOperation.delete => storage.deleteToken(),
  };

  await expectLater(
    operationFuture,
    throwsA(
      isA<AttendantTokenStorageException>()
          .having((error) => error.operation, 'operation', operation)
          .having(
            (error) => error.toString(),
            'message',
            isNot(contains(_sensitiveFailureDetail)),
          ),
    ),
  );
}

Future<void> _read(AttendantTokenStorage storage) async {
  await storage.readToken();
}

class _MemoryFlutterSecureStorage extends FlutterSecureStorage {
  final values = <String, String>{};
  final readKeys = <String>[];
  final writeKeys = <String>[];
  final deleteKeys = <String>[];
  final failures = <AttendantTokenStorageOperation, Object>{};

  void setFailure(AttendantTokenStorageOperation operation, Object error) {
    failures[operation] = error;
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readKeys.add(key);
    _throwFailure(AttendantTokenStorageOperation.read);
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeKeys.add(key);
    _throwFailure(AttendantTokenStorageOperation.save);
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteKeys.add(key);
    _throwFailure(AttendantTokenStorageOperation.delete);
    values.remove(key);
  }

  void _throwFailure(AttendantTokenStorageOperation operation) {
    final failure = failures[operation];
    if (failure != null) {
      throw failure;
    }
  }
}
