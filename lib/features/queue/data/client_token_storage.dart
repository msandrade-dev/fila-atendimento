import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';

enum ClientTokenStorageOperation {
  read,
  save,
  delete,
}

class ClientTokenStorageException implements Exception {
  const ClientTokenStorageException(this.operation);

  final ClientTokenStorageOperation operation;

  @override
  String toString() => 'ClientTokenStorageException(${operation.name})';
}

abstract interface class ClientTokenStorage {
  Future<String?> readToken();
  Future<void> saveToken(String token);
  Future<void> deleteToken();
}

class FlutterSecureClientTokenStorage implements ClientTokenStorage {
  FlutterSecureClientTokenStorage({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  static const _tokenKey = 'client_ticket_access_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken() {
    return _runStorageOperation(
      ClientTokenStorageOperation.read,
      () => _storage.read(key: _tokenKey),
    );
  }

  @override
  Future<void> saveToken(String token) {
    if (token.isEmpty) {
      throw ArgumentError.value(token, 'token');
    }
    return _runStorageOperation(
      ClientTokenStorageOperation.save,
      () => _storage.write(key: _tokenKey, value: token),
    );
  }

  @override
  Future<void> deleteToken() {
    return _runStorageOperation(
      ClientTokenStorageOperation.delete,
      () => _storage.delete(key: _tokenKey),
    );
  }
}

Future<T> _runStorageOperation<T>(
  ClientTokenStorageOperation operation,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } on PlatformException {
    throw ClientTokenStorageException(operation);
  } on MissingPluginException {
    throw ClientTokenStorageException(operation);
  }
}
