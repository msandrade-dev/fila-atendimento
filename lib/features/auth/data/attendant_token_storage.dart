import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum AttendantTokenStorageOperation {
  read,
  save,
  delete,
}

class AttendantTokenStorageException implements Exception {
  const AttendantTokenStorageException(this.operation);

  final AttendantTokenStorageOperation operation;

  @override
  String toString() => 'AttendantTokenStorageException(${operation.name})';
}

abstract interface class AttendantTokenStorage {
  Future<String?> readToken();
  Future<void> saveToken(String token);
  Future<void> deleteToken();
}

class FlutterSecureAttendantTokenStorage implements AttendantTokenStorage {
  FlutterSecureAttendantTokenStorage({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  static const _tokenKey = 'attendant_session_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken() {
    return _runStorageOperation(
      AttendantTokenStorageOperation.read,
      () => _storage.read(key: _tokenKey),
    );
  }

  @override
  Future<void> saveToken(String token) {
    if (token.trim().isEmpty) {
      throw ArgumentError('O token do atendente não pode ser vazio.');
    }
    return _runStorageOperation(
      AttendantTokenStorageOperation.save,
      () => _storage.write(key: _tokenKey, value: token),
    );
  }

  @override
  Future<void> deleteToken() {
    return _runStorageOperation(
      AttendantTokenStorageOperation.delete,
      () => _storage.delete(key: _tokenKey),
    );
  }
}

Future<T> _runStorageOperation<T>(
  AttendantTokenStorageOperation operation,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } on PlatformException {
    throw AttendantTokenStorageException(operation);
  } on MissingPluginException {
    throw AttendantTokenStorageException(operation);
  }
}
