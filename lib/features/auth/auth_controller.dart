import 'dart:async';

import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/models/auth_session.dart';
import 'package:signals/signals.dart';

enum AuthCleanupReason {
  invalidSession,
  completedLogout,
}

sealed class AuthState {
  const AuthState();
}

final class AuthUnresolved extends AuthState {
  const AuthUnresolved();
}

final class AuthRestoring extends AuthState {
  const AuthRestoring();
}

final class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated({this.message});

  final String? message;
}

final class AuthAuthenticating extends AuthState {
  const AuthAuthenticating();
}

final class AuthAuthenticated extends AuthState {
  const AuthAuthenticated(this.attendant, {this.message});

  final AttendantModel attendant;
  final String? message;
}

final class AuthRestoreFailed extends AuthState {
  const AuthRestoreFailed(this.message);

  final String message;
}

final class AuthStorageReadFailed extends AuthState {
  const AuthStorageReadFailed(this.message);

  final String message;
}

final class AuthCredentialPersistencePending extends AuthState {
  const AuthCredentialPersistencePending({
    required this.isSaving,
    required this.message,
  });

  final bool isSaving;
  final String message;
}

final class AuthLoggingOut extends AuthState {
  const AuthLoggingOut(this.attendant);

  final AttendantModel attendant;
}

final class AuthCredentialCleanupPending extends AuthState {
  const AuthCredentialCleanupPending({
    required this.reason,
    required this.isCleaning,
    required this.message,
  });

  final AuthCleanupReason reason;
  final bool isCleaning;
  final String message;
}

final class AuthSessionUnavailableException implements Exception {
  const AuthSessionUnavailableException();

  @override
  String toString() => 'AuthSessionUnavailableException';
}

class AuthController {
  AuthController({
    required AuthRepository authRepository,
    required AttendantTokenStorage tokenStorage,
  })  : _authRepository = authRepository,
        _tokenStorage = tokenStorage;

  final AuthRepository _authRepository;
  final AttendantTokenStorage _tokenStorage;

  final state = signal<AuthState>(const AuthUnresolved());

  String? _attendantToken;
  AttendantModel? _pendingAttendant;
  int _generation = 0;

  Future<void>? _initialization;
  Future<void>? _restoreOperation;
  Future<void>? _loginOperation;
  Future<void>? _persistenceOperation;
  Future<void>? _logoutOperation;
  Future<void>? _cleanupOperation;
  Future<void> _storageMutationQueue = Future<void>.value();

  /// Executa uma chamada de dados com a credencial da sessão autenticada.
  ///
  /// O callback deve permanecer na camada de dados e usar o token apenas para
  /// montar o cabeçalho de autorização. A credencial nunca é publicada em um
  /// Signal ou devolvida pela operação.
  Future<T> withAuthenticatedRequest<T>(
    Future<T> Function(String attendantToken) request,
  ) async {
    final currentState = state.value;
    final token = _attendantToken;
    final generation = _generation;
    if (currentState is! AuthAuthenticated || token == null) {
      throw const AuthSessionUnavailableException();
    }

    final T result;
    try {
      result = await request(token);
    } on ApiException catch (error) {
      if (error.kind == ApiErrorKind.authentication) {
        await _invalidateSessionForRequest(generation, token);
      }
      rethrow;
    }

    if (!_isAuthenticatedSession(generation, token)) {
      throw const AuthSessionUnavailableException();
    }
    return result;
  }

  Future<void> initialize() {
    final pending = _initialization;
    if (pending != null) {
      return pending;
    }

    final operation = restoreSession();
    _initialization = operation;
    return operation;
  }

  Future<void> restoreSession() {
    final pending = _restoreOperation;
    if (pending != null) {
      return pending;
    }
    if (state.value is! AuthUnresolved &&
        state.value is! AuthRestoreFailed &&
        state.value is! AuthStorageReadFailed) {
      return Future<void>.value();
    }

    final generation = ++_generation;
    state.value = const AuthRestoring();

    late final Future<void> operation;
    operation = _restore(generation).whenComplete(() {
      if (identical(_restoreOperation, operation)) {
        _restoreOperation = null;
      }
    });
    _restoreOperation = operation;
    return operation;
  }

  Future<void> _restore(int generation) async {
    final String? token;
    try {
      token = await _tokenStorage.readToken();
    } on AttendantTokenStorageException {
      if (_isCurrent(generation)) {
        state.value = const AuthStorageReadFailed(
          'Não foi possível verificar a credencial segura. Tente novamente.',
        );
      }
      return;
    } catch (_) {
      if (_isCurrent(generation)) {
        state.value = const AuthStorageReadFailed(
          'Não foi possível verificar a credencial segura. Tente novamente.',
        );
      }
      rethrow;
    }

    if (!_isCurrent(generation)) {
      return;
    }
    if (token == null) {
      _attendantToken = null;
      state.value = const AuthUnauthenticated();
      return;
    }

    _attendantToken = token;
    final AttendantModel attendant;
    try {
      attendant = await _authRepository.findMe(token);
    } on ApiException catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }
      if (error.kind == ApiErrorKind.authentication) {
        await _beginCredentialCleanup(
          AuthCleanupReason.invalidSession,
          generation,
        );
      } else {
        state.value = AuthRestoreFailed(_safeApiMessage(error));
      }
      return;
    } on FormatException {
      if (_isCurrent(generation)) {
        state.value = const AuthRestoreFailed(
          'A API retornou dados inválidos. A credencial foi preservada; tente novamente.',
        );
      }
      return;
    } on ArgumentError {
      if (_isCurrent(generation)) {
        state.value = const AuthRestoreFailed(
          'A credencial salva não é válida. Tente restaurar novamente.',
        );
      }
      return;
    } catch (_) {
      if (_isCurrent(generation)) {
        state.value = const AuthRestoreFailed(
          'Não foi possível restaurar a sessão. Tente novamente.',
        );
      }
      rethrow;
    }

    if (!_isCurrent(generation)) {
      return;
    }
    if (!attendant.isActive) {
      await _beginCredentialCleanup(
        AuthCleanupReason.invalidSession,
        generation,
      );
      return;
    }
    state.value = AuthAuthenticated(attendant);
  }

  Future<void> login({
    required String email,
    required String password,
  }) {
    final pending = _loginOperation;
    if (pending != null) {
      return pending;
    }
    if (state.value is! AuthUnauthenticated) {
      return Future<void>.value();
    }

    final generation = ++_generation;
    state.value = const AuthAuthenticating();

    late final Future<void> operation;
    operation = _login(email, password, generation).whenComplete(() {
      if (identical(_loginOperation, operation)) {
        _loginOperation = null;
      }
    });
    _loginOperation = operation;
    return operation;
  }

  Future<void> _login(
    String email,
    String password,
    int generation,
  ) async {
    final AuthSession session;
    try {
      session = await _authRepository.login(
        email: email,
        password: password,
      );
    } on ApiException catch (error) {
      if (_isCurrent(generation)) {
        _attendantToken = null;
        _pendingAttendant = null;
        state.value = AuthUnauthenticated(
          message: _safeApiMessage(error, isLogin: true),
        );
      }
      return;
    } on FormatException {
      if (_isCurrent(generation)) {
        _attendantToken = null;
        _pendingAttendant = null;
        state.value = const AuthUnauthenticated(
          message: 'A API retornou uma resposta de login inválida.',
        );
      }
      return;
    } catch (_) {
      if (_isCurrent(generation)) {
        _attendantToken = null;
        _pendingAttendant = null;
        state.value = const AuthUnauthenticated(
          message: 'Não foi possível concluir o login. Tente novamente.',
        );
      }
      rethrow;
    }

    if (!_isCurrent(generation)) {
      return;
    }
    if (!session.attendant.isActive) {
      _attendantToken = null;
      _pendingAttendant = null;
      state.value = const AuthUnauthenticated(
        message: 'Esta conta de atendente está desativada.',
      );
      return;
    }

    _attendantToken = session.token;
    _pendingAttendant = session.attendant;
    state.value = const AuthCredentialPersistencePending(
      isSaving: false,
      message:
          'Login concluído, mas a credencial ainda não foi salva com segurança.',
    );
    await retryCredentialPersistence();
  }

  Future<void> retryCredentialPersistence() {
    final pending = _persistenceOperation;
    if (pending != null) {
      return pending;
    }
    if (state.value is! AuthCredentialPersistencePending ||
        _attendantToken == null ||
        _pendingAttendant == null) {
      return Future<void>.value();
    }

    final generation = _generation;
    final attendant = _pendingAttendant!;
    final token = _attendantToken!;
    state.value = const AuthCredentialPersistencePending(
      isSaving: true,
      message: 'Salvando a credencial com segurança...',
    );

    late final Future<void> operation;
    operation = _persistCredential(generation, token, attendant).whenComplete(
      () {
        if (identical(_persistenceOperation, operation)) {
          _persistenceOperation = null;
        }
      },
    );
    _persistenceOperation = operation;
    return operation;
  }

  Future<void> _persistCredential(
    int generation,
    String token,
    AttendantModel attendant,
  ) async {
    var saved = false;
    try {
      saved = await _withStorageMutation(() async {
        if (!_isCurrent(generation)) {
          return false;
        }
        await _tokenStorage.saveToken(token);
        return true;
      });
      if (!saved || !_isCurrent(generation)) {
        return;
      }

      _pendingAttendant = null;
      state.value = AuthAuthenticated(attendant);
    } on AttendantTokenStorageException {
      if (_isCurrent(generation)) {
        state.value = const AuthCredentialPersistencePending(
          isSaving: false,
          message:
              'O login foi concluído, mas a credencial não pôde ser salva. Tente novamente.',
        );
      }
    } finally {
      if (!saved &&
          _isCurrent(generation) &&
          state.value is AuthCredentialPersistencePending &&
          (state.value as AuthCredentialPersistencePending).isSaving) {
        state.value = const AuthCredentialPersistencePending(
          isSaving: false,
          message:
              'A credencial ainda não foi salva com segurança. Tente novamente.',
        );
      }
    }
  }

  /// Troca a senha do funcionário autenticado. Retorna a mensagem de erro, ou
  /// `null` em caso de sucesso. Se a sessão deixar de ser válida, também
  /// retorna `null`: o estado deixa de ser [AuthAuthenticated] e a interface
  /// volta ao formulário de acesso.
  Future<String?> changeOwnPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await withAuthenticatedRequest(
        (attendantToken) => _authRepository.changePassword(
          attendantToken,
          currentPassword: currentPassword,
          newPassword: newPassword,
        ),
      );
      return null;
    } on AuthSessionUnavailableException {
      return null;
    } on ApiException catch (error) {
      return switch (error.kind) {
        ApiErrorKind.authentication => null,
        // Senha atual incorreta, senha fraca ou igual à atual: mensagens do
        // backend em português.
        ApiErrorKind.validation => error.message,
        ApiErrorKind.connection =>
          'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
        ApiErrorKind.timeout =>
          'A conexão excedeu o tempo limite. Tente novamente.',
        _ => 'Não foi possível alterar a senha. Tente novamente.',
      };
    } on FormatException {
      return 'A API retornou uma resposta inválida. Tente novamente.';
    }
  }

  Future<void> logout() {
    final pending = _logoutOperation;
    if (pending != null) {
      return pending;
    }
    if (state.value is AuthCredentialCleanupPending) {
      return retryCredentialCleanup();
    }
    final currentState = state.value;
    final token = _attendantToken;
    if (currentState is! AuthAuthenticated || token == null) {
      return Future<void>.value();
    }

    final generation = ++_generation;
    state.value = AuthLoggingOut(currentState.attendant);

    late final Future<void> operation;
    operation =
        _logout(token, currentState.attendant, generation).whenComplete(() {
      if (identical(_logoutOperation, operation)) {
        _logoutOperation = null;
      }
    });
    _logoutOperation = operation;
    return operation;
  }

  Future<void> _logout(
    String token,
    AttendantModel attendant,
    int generation,
  ) async {
    try {
      await _authRepository.logout(token);
    } on ApiException catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }
      if (error.kind == ApiErrorKind.authentication) {
        await _beginCredentialCleanup(
          AuthCleanupReason.invalidSession,
          generation,
        );
      } else {
        state.value = AuthAuthenticated(
          attendant,
          message: _safeApiMessage(error),
        );
      }
      return;
    } on FormatException {
      if (_isCurrent(generation)) {
        state.value = AuthAuthenticated(
          attendant,
          message:
              'A API retornou uma resposta inesperada ao encerrar a sessão.',
        );
      }
      return;
    } catch (_) {
      if (_isCurrent(generation)) {
        state.value = AuthAuthenticated(
          attendant,
          message: 'Não foi possível encerrar a sessão. Tente novamente.',
        );
      }
      rethrow;
    }

    if (_isCurrent(generation)) {
      await _beginCredentialCleanup(
        AuthCleanupReason.completedLogout,
        generation,
      );
    }
  }

  Future<void> _beginCredentialCleanup(
    AuthCleanupReason reason,
    int generation,
  ) async {
    if (!_isCurrent(generation)) {
      return;
    }
    state.value = AuthCredentialCleanupPending(
      reason: reason,
      isCleaning: false,
      message: _cleanupMessage(reason),
    );
    await retryCredentialCleanup();
  }

  Future<void> retryCredentialCleanup() {
    final pending = _cleanupOperation;
    if (pending != null) {
      return pending;
    }
    final currentState = state.value;
    if (currentState is! AuthCredentialCleanupPending) {
      return Future<void>.value();
    }

    final generation = _generation;
    final reason = currentState.reason;
    state.value = AuthCredentialCleanupPending(
      reason: reason,
      isCleaning: true,
      message: _cleanupMessage(reason),
    );

    late final Future<void> operation;
    operation = _cleanCredential(generation, reason).whenComplete(() {
      if (identical(_cleanupOperation, operation)) {
        _cleanupOperation = null;
      }
    });
    _cleanupOperation = operation;
    return operation;
  }

  Future<void> _cleanCredential(
    int generation,
    AuthCleanupReason reason,
  ) async {
    var deleted = false;
    try {
      deleted = await _withStorageMutation(() async {
        if (!_isCurrent(generation)) {
          return false;
        }
        await _tokenStorage.deleteToken();
        return true;
      });
      if (!deleted || !_isCurrent(generation)) {
        return;
      }

      _attendantToken = null;
      _pendingAttendant = null;
      state.value = AuthUnauthenticated(
        message: reason == AuthCleanupReason.completedLogout
            ? 'A sessão foi encerrada e a credencial removida.'
            : 'A credencial inválida foi removida com segurança.',
      );
    } on AttendantTokenStorageException {
      if (_isCurrent(generation)) {
        state.value = AuthCredentialCleanupPending(
          reason: reason,
          isCleaning: false,
          message: _cleanupMessage(reason),
        );
      }
    } finally {
      if (!deleted &&
          _isCurrent(generation) &&
          state.value is AuthCredentialCleanupPending &&
          (state.value as AuthCredentialCleanupPending).isCleaning) {
        state.value = AuthCredentialCleanupPending(
          reason: reason,
          isCleaning: false,
          message: _cleanupMessage(reason),
        );
      }
    }
  }

  Future<T> _withStorageMutation<T>(Future<T> Function() action) {
    final previous = _storageMutationQueue;
    final release = Completer<void>();
    _storageMutationQueue = release.future;

    return () async {
      await previous;
      try {
        return await action();
      } finally {
        release.complete();
      }
    }();
  }

  bool _isCurrent(int generation) => generation == _generation;

  bool _isAuthenticatedSession(int generation, String token) =>
      _isCurrent(generation) &&
      _attendantToken == token &&
      state.value is AuthAuthenticated;

  Future<void> _invalidateSessionForRequest(
    int generation,
    String token,
  ) async {
    if (!_isAuthenticatedSession(generation, token)) {
      return;
    }

    final invalidationGeneration = ++_generation;
    await _beginCredentialCleanup(
      AuthCleanupReason.invalidSession,
      invalidationGeneration,
    );
  }

  String _cleanupMessage(AuthCleanupReason reason) {
    return switch (reason) {
      AuthCleanupReason.invalidSession =>
        'A credencial não é mais válida e sua remoção está pendente. Tente limpar novamente.',
      AuthCleanupReason.completedLogout =>
        'O logout foi confirmado, mas a remoção da credencial está pendente. Tente limpar novamente.',
    };
  }

  String _safeApiMessage(ApiException error, {bool isLogin = false}) {
    return switch (error.kind) {
      ApiErrorKind.authentication =>
        isLogin ? 'E-mail ou senha inválidos.' : 'A sessão não foi aceita.',
      ApiErrorKind.connection =>
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      ApiErrorKind.timeout =>
        'A conexão excedeu o tempo limite. Tente novamente.',
      ApiErrorKind.server =>
        'O servidor está temporariamente indisponível. Tente novamente.',
      ApiErrorKind.invalidResponse =>
        'A API retornou uma resposta inválida. Tente novamente.',
      _ => 'A operação de autenticação não foi concluída. Tente novamente.',
    };
  }
}
