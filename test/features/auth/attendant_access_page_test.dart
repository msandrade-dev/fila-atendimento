import 'dart:async';
import 'dart:convert';

import 'package:fila_atendimento/core/config/api_config.dart';
import 'package:fila_atendimento/core/network/api_client.dart';
import 'package:fila_atendimento/features/auth/auth_controller.dart';
import 'package:fila_atendimento/features/auth/data/attendant_token_storage.dart';
import 'package:fila_atendimento/features/auth/data/auth_repository.dart';
import 'package:fila_atendimento/features/auth/models/attendant_model.dart';
import 'package:fila_atendimento/features/auth/attendant_access_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('exibe carregamento sem iniciar outra restauração',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(const AuthUnresolved());

    await tester.pumpWidget(_page(controller));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.text('Verificando sua sessão de atendente...'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('attendant-email-field')), findsNothing);
    expect(controller.initializeCalls, 0);
    expect(controller.restoreCalls, 0);

    controller.emit(const AuthRestoring());
    await tester.pump();

    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    expect(controller.restoreCalls, 0);
  });

  testWidgets('apresenta formulário quando pessoa não está autenticada',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(const AuthUnauthenticated());

    await tester.pumpWidget(_page(controller));

    expect(find.byKey(const Key('attendant-email-field')), findsOneWidget);
    expect(find.byKey(const Key('attendant-password-field')), findsOneWidget);
    expect(find.byKey(const Key('attendant-login-button')), findsOneWidget);
    expect(
      find.text('É necessário autenticar para acessar a área do atendente.'),
      findsOneWidget,
    );
    final passwordInput = find.descendant(
      of: find.byKey(const Key('attendant-password-field')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(passwordInput).obscureText, isTrue);

    controller.emit(const AuthAuthenticating());
    await tester.pump();

    expect(find.text('Autenticando...'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('attendant-email-field')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(
              find.byKey(const Key('attendant-password-field')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('attendant-login-button')))
          .onPressed,
      isNull,
    );

    controller.emit(AuthLoggingOut(_attendant));
    await tester.pump();
    expect(find.text('Encerrando sessão...'), findsOneWidget);
  });

  testWidgets('permite repetir a persistência apenas quando não está salvando',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(
      const AuthCredentialPersistencePending(
        isSaving: false,
        message: 'A credencial ainda não foi salva com segurança.',
      ),
    );

    await tester.pumpWidget(_page(controller));
    expect(
      find.text('A credencial ainda não foi salva com segurança.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('retry-auth-persistence-button')));
    await tester.pump();
    expect(controller.persistenceRetryCalls, 1);

    controller.emit(
      const AuthCredentialPersistencePending(
        isSaving: true,
        message: 'Salvando a credencial com segurança...',
      ),
    );
    await tester.pump();

    final retryButton = tester.widget<FilledButton>(
      find.byKey(const Key('retry-auth-persistence-button')),
    );
    expect(retryButton.onPressed, isNull);
    expect(controller.persistenceRetryCalls, 1);
  });

  testWidgets('apresenta somente os dados públicos na sessão autenticada',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(AuthAuthenticated(_attendant));

    await tester.pumpWidget(_page(controller));

    expect(find.text('Sessão autenticada'), findsOneWidget);
    expect(find.text('Nome: Ana Atendente'), findsOneWidget);
    expect(find.text('E-mail: ana@example.com'), findsOneWidget);
    expect(find.text('Papel: ADMIN'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const Key('attendant-logout-button')), findsOneWidget);
    expect(find.text('Chamar próximo'), findsNothing);

    controller
        .emit(AuthAuthenticated(_attendantWithRole(AttendantRole.attendant)));
    await tester.pump();
    expect(find.text('Papel: ATTENDANT'), findsOneWidget);

    await tester.tap(find.byKey(const Key('attendant-logout-button')));
    await tester.pump();
    expect(controller.logoutCalls, 1);
  });

  testWidgets('permite repetir a restauração após falhas recuperáveis',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    await tester.pumpWidget(_page(controller));

    controller.emit(const AuthRestoreFailed('Falha segura na restauração.'));
    await tester.pump();
    expect(find.text('Falha segura na restauração.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('retry-auth-restore-button')));
    await tester.pump();

    controller.emit(
      const AuthStorageReadFailed('Falha segura ao ler a credencial.'),
    );
    await tester.pump();
    expect(find.text('Falha segura ao ler a credencial.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('retry-auth-restore-button')));
    await tester.pump();

    expect(controller.restoreCalls, 2);
  });

  testWidgets('reporta falha inesperada do retry sem expor detalhes',
      (tester) async {
    final previousErrorHandler = FlutterError.onError;
    final reportedErrors = <FlutterErrorDetails>[];
    FlutterError.onError = reportedErrors.add;
    addTearDown(() => FlutterError.onError = previousErrorHandler);

    final controller = _createController()
      ..restoreFailure = StateError('detalhe-sensivel-falso')
      ..emit(const AuthRestoreFailed('Não foi possível restaurar.'));
    addTearDown(controller.closeTestClient);
    await tester.pumpWidget(_page(controller));

    await tester.tap(find.byKey(const Key('retry-auth-restore-button')));
    await tester.pump();

    expect(reportedErrors, hasLength(1));
    expect(
      reportedErrors.single.exception.toString(),
      contains('Falha inesperada ao tentar restaurar'),
    );
    expect(
      reportedErrors.single.exception.toString(),
      isNot(contains('detalhe-sensivel-falso')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('permite repetir limpeza local sem duplicar limpeza em andamento',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(
      const AuthCredentialCleanupPending(
        reason: AuthCleanupReason.invalidSession,
        isCleaning: false,
        message: 'A remoção da credencial está pendente.',
      ),
    );

    await tester.pumpWidget(_page(controller));
    expect(
      find.text('A remoção da credencial está pendente.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('retry-auth-cleanup-button')));
    await tester.pump();
    expect(controller.cleanupRetryCalls, 1);

    controller.emit(
      const AuthCredentialCleanupPending(
        reason: AuthCleanupReason.invalidSession,
        isCleaning: true,
        message: 'Limpando a credencial...',
      ),
    );
    await tester.pump();

    final retryButton = tester.widget<FilledButton>(
      find.byKey(const Key('retry-auth-cleanup-button')),
    );
    expect(retryButton.onPressed, isNull);
    expect(controller.cleanupRetryCalls, 1);
    expect(find.byKey(const Key('attendant-email-field')), findsNothing);
  });

  testWidgets('valida e-mail obrigatório, formato e senha obrigatória',
      (tester) async {
    final client = MockClient((_) async => _loginResponse());
    final storage = _MemoryAttendantTokenStorage();
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pump();
    expect(find.text('Informe seu e-mail.'), findsOneWidget);
    expect(find.text('Informe sua senha.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('attendant-email-field')),
      'email-invalido',
    );
    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pump();
    expect(find.text('Informe um e-mail válido.'), findsOneWidget);
    expect(find.text('Informe sua senha.'), findsOneWidget);
    expect(storage.writes, 0);
  });

  testWidgets(
      'login válido mantém os campos durante a requisição e persiste antes de autenticar',
      (tester) async {
    final response = Completer<http.Response>();
    final loginStarted = Completer<void>();
    final saveStarted = Completer<void>();
    final saveGate = Completer<void>();
    http.Request? loginRequest;
    var loginRequests = 0;
    final client = MockClient((request) {
      loginRequests++;
      loginRequest = request;
      loginStarted.complete();
      return response.future;
    });
    final storage = _MemoryAttendantTokenStorage()
      ..saveStarted = saveStarted
      ..saveGate = saveGate;
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    const email = '  atendente@example.com  ';
    const password = '  senha com espaços  ';
    await tester.enterText(
      find.byKey(const Key('attendant-email-field')),
      email,
    );
    await tester.enterText(
      find.byKey(const Key('attendant-password-field')),
      password,
    );

    final submit = tester
        .widget<FilledButton>(find.byKey(const Key('attendant-login-button')))
        .onPressed!;
    submit();
    submit();
    await tester.pump();
    await loginStarted.future;

    expect(loginRequests, 1);
    expect(controller.state.value, isA<AuthAuthenticating>());
    expect(find.text('Autenticando...'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('attendant-email-field')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('attendant-password-field')),
          )
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('attendant-email-field')),
          )
          .controller!
          .text,
      email,
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('attendant-password-field')),
          )
          .controller!
          .text,
      password,
    );

    response.complete(_loginResponse());
    await saveStarted.future;
    await tester.pump();
    expect(
      controller.state.value,
      isA<AuthCredentialPersistencePending>()
          .having((state) => state.isSaving, 'isSaving', isTrue),
    );
    expect(
        find.byKey(const Key('attendant-access-authenticated')), findsNothing);

    saveGate.complete();
    await tester.pumpAndSettle();

    expect(loginRequest!.method, 'POST');
    expect(loginRequest!.url.path, '/auth/login');
    expect(
      jsonDecode(loginRequest!.body),
      {'email': 'atendente@example.com', 'password': password},
    );
    expect(loginRequests, 1);
    expect(storage.token, _attendantToken);
    expect(storage.writes, 1);
    expect(controller.state.value, isA<AuthAuthenticated>());
    expect(find.text('Nome: Ana Atendente'), findsOneWidget);
    expect(find.text('E-mail: ana@example.com'), findsOneWidget);
    expect(find.text(password), findsNothing);
  });

  testWidgets('credenciais inválidas apresentam somente mensagem sanitizada',
      (tester) async {
    final client = MockClient(
      (_) async => _loginApiError(
        401,
        code: 'INVALID_CREDENTIALS',
        message: '$_attendantToken $_loginPassword',
      ),
    );
    final storage = _MemoryAttendantTokenStorage();
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    await tester.enterText(
      find.byKey(const Key('attendant-email-field')),
      'atendente@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('attendant-password-field')),
      _loginPassword,
    );
    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pumpAndSettle();

    expect(find.text('E-mail ou senha inválidos.'), findsOneWidget);
    expect(find.text(_attendantToken), findsNothing);
    expect(find.text(_loginPassword), findsNothing);
    expect(storage.token, isNull);
    expect(storage.writes, 0);
    expect(
      (controller.state.value as AuthUnauthenticated).message,
      'E-mail ou senha inválidos.',
    );
  });

  testWidgets('erros de rede e servidor não exibem detalhes internos',
      (tester) async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      if (requests == 1) {
        throw http.ClientException('detalhe-interno-falso');
      }
      return _loginApiError(
        503,
        code: 'INTERNAL_ERROR',
        message: 'mensagem-interna-falsa',
      );
    });
    final storage = _MemoryAttendantTokenStorage();
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    await tester.enterText(
      find.byKey(const Key('attendant-email-field')),
      'atendente@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('attendant-password-field')),
      _loginPassword,
    );
    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Não foi possível conectar à API. Verifique a conexão e tente novamente.',
      ),
      findsOneWidget,
    );
    expect(find.text('detalhe-interno-falso'), findsNothing);
    expect(find.text(_loginPassword), findsNothing);

    await tester.enterText(
      find.byKey(const Key('attendant-password-field')),
      _loginPassword,
    );
    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pumpAndSettle();

    expect(
      find.text(
          'O servidor está temporariamente indisponível. Tente novamente.'),
      findsOneWidget,
    );
    expect(find.text('mensagem-interna-falsa'), findsNothing);
    expect(requests, 2);
    expect(storage.writes, 0);
  });

  testWidgets('retry da persistência não repete o POST de login',
      (tester) async {
    var loginRequests = 0;
    final client = MockClient((_) async {
      loginRequests++;
      return _loginResponse();
    });
    final storage = _MemoryAttendantTokenStorage()..saveFailuresRemaining = 1;
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    await tester.enterText(
      find.byKey(const Key('attendant-email-field')),
      'atendente@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('attendant-password-field')),
      _loginPassword,
    );
    await tester.tap(find.byKey(const Key('attendant-login-button')));
    await tester.pumpAndSettle();

    expect(controller.state.value, isA<AuthCredentialPersistencePending>());
    expect(storage.token, isNull);
    expect(storage.writes, 1);
    expect(loginRequests, 1);
    expect(find.byKey(const Key('attendant-email-field')), findsNothing);
    expect(
        find.byKey(const Key('retry-auth-persistence-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('retry-auth-persistence-button')));
    await tester.pumpAndSettle();

    expect(controller.state.value, isA<AuthAuthenticated>());
    expect(storage.token, _attendantToken);
    expect(storage.writes, 2);
    expect(loginRequests, 1);
  });

  testWidgets('restauração pendente não apresenta formulário prematuramente',
      (tester) async {
    final readStarted = Completer<void>();
    final readGate = Completer<String?>();
    final client = MockClient((_) async => _loginResponse());
    final storage = _MemoryAttendantTokenStorage()
      ..readStarted = readStarted
      ..readGate = readGate;
    final controller = _createRealController(client, storage);
    addTearDown(client.close);

    final restoration = controller.restoreSession();
    await readStarted.future;
    await tester.pumpWidget(_page(controller));

    expect(controller.state.value, isA<AuthRestoring>());
    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    expect(find.byKey(const Key('attendant-email-field')), findsNothing);

    readGate.complete(null);
    await restoration;
    await tester.pump();

    expect(controller.state.value, isA<AuthUnauthenticated>());
    expect(find.byKey(const Key('attendant-email-field')), findsOneWidget);
    expect(storage.reads, 1);
  });

  testWidgets('logout mostra carregamento e limpa credencial pelo controller',
      (tester) async {
    final logoutResponse = Completer<http.Response>();
    final logoutStarted = Completer<void>();
    var logoutRequests = 0;
    final client = MockClient((request) {
      if (request.url.path == '/auth/me') {
        return Future.value(_attendantResponse());
      }
      if (request.url.path == '/auth/logout') {
        logoutRequests++;
        logoutStarted.complete();
        return logoutResponse.future;
      }
      return Future.value(http.Response('{}', 404));
    });
    final storage = _MemoryAttendantTokenStorage()..token = _attendantToken;
    final controller = _createRealController(client, storage);
    addTearDown(client.close);
    await controller.initialize();
    await tester.pumpWidget(_page(controller));

    await tester.tap(find.byKey(const Key('attendant-logout-button')));
    await tester.pump();
    await logoutStarted.future;

    expect(controller.state.value, isA<AuthLoggingOut>());
    expect(find.text('Encerrando sessão...'), findsOneWidget);
    expect(find.byKey(const Key('attendant-logout-button')), findsNothing);
    expect(storage.token, _attendantToken);
    expect(storage.deletes, 0);
    expect(logoutRequests, 1);

    logoutResponse.complete(http.Response('', 204));
    await tester.pumpAndSettle();

    expect(controller.state.value, isA<AuthUnauthenticated>());
    expect(find.byKey(const Key('attendant-email-field')), findsOneWidget);
    expect(storage.token, isNull);
    expect(storage.deletes, 1);
    expect(logoutRequests, 1);
  });
}

const _attendantToken = 'token-atendente-falso';
const _loginPassword = '  senha com espaços  ';

Widget _page(AuthController controller) {
  return MaterialApp(
    home: AttendantAccessPage(controller: controller),
  );
}

AuthController _createRealController(
  http.Client client,
  _MemoryAttendantTokenStorage storage,
) {
  return AuthController(
    authRepository: AuthRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    ),
    tokenStorage: storage,
  );
}

http.Response _loginResponse() {
  return http.Response(
    jsonEncode({
      'token': _attendantToken,
      'expiresAt': '2026-12-02T10:00:00.000Z',
      'attendant': _attendantJson(),
    }),
    200,
  );
}

http.Response _attendantResponse() {
  return http.Response(jsonEncode(_attendantJson()), 200);
}

Map<String, dynamic> _attendantJson() {
  return {
    'id': '22222222-2222-4222-8222-222222222222',
    'name': 'Ana Atendente',
    'email': 'ana@example.com',
    'role': 'ADMIN',
    'isActive': true,
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:30:00.000Z',
  };
}

http.Response _loginApiError(
  int statusCode, {
  required String code,
  required String message,
}) {
  return http.Response(
    jsonEncode({
      'error': {
        'code': code,
        'message': message,
      },
    }),
    statusCode,
  );
}

_RecordingAuthController _createController() {
  final client = MockClient((_) async => http.Response('{}', 404));
  return _RecordingAuthController(
    authRepository: AuthRepository(
      ApiClient(
        config: ApiConfig(baseUrl: 'http://localhost:3000'),
        client: client,
      ),
    ),
    tokenStorage: _MemoryAttendantTokenStorage(),
    testClient: client,
  );
}

final _attendant = _attendantWithRole(AttendantRole.admin);

AttendantModel _attendantWithRole(AttendantRole role) {
  return AttendantModel(
    id: '22222222-2222-4222-8222-222222222222',
    name: 'Ana Atendente',
    email: 'ana@example.com',
    role: role,
    isActive: true,
    createdAt: DateTime.utc(2026, 12, 1, 10),
    updatedAt: DateTime.utc(2026, 12, 1, 10, 30),
  );
}

class _RecordingAuthController extends AuthController {
  _RecordingAuthController({
    required super.authRepository,
    required super.tokenStorage,
    required this.testClient,
  });

  final http.Client testClient;
  int initializeCalls = 0;
  int restoreCalls = 0;
  int persistenceRetryCalls = 0;
  int logoutCalls = 0;
  int cleanupRetryCalls = 0;
  Object? restoreFailure;

  void emit(AuthState value) {
    state.value = value;
  }

  void closeTestClient() {
    testClient.close();
  }

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<void> restoreSession() async {
    restoreCalls++;
    final failure = restoreFailure;
    if (failure != null) {
      throw failure;
    }
  }

  @override
  Future<void> retryCredentialPersistence() async {
    persistenceRetryCalls++;
  }

  @override
  Future<void> retryCredentialCleanup() async {
    cleanupRetryCalls++;
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

class _MemoryAttendantTokenStorage implements AttendantTokenStorage {
  String? token;
  int reads = 0;
  int writes = 0;
  int deletes = 0;
  int saveFailuresRemaining = 0;
  Completer<String?>? readGate;
  Completer<void>? readStarted;
  Completer<void>? saveGate;
  Completer<void>? saveStarted;
  Completer<void>? deleteGate;
  Completer<void>? deleteStarted;

  @override
  Future<String?> readToken() async {
    reads++;
    final started = readStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final gate = readGate;
    if (gate != null) {
      return gate.future;
    }
    return token;
  }

  @override
  Future<void> saveToken(String value) async {
    writes++;
    final started = saveStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final gate = saveGate;
    if (gate != null) {
      await gate.future;
    }
    if (saveFailuresRemaining > 0) {
      saveFailuresRemaining--;
      throw const AttendantTokenStorageException(
        AttendantTokenStorageOperation.save,
      );
    }
    token = value;
  }

  @override
  Future<void> deleteToken() async {
    deletes++;
    final started = deleteStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final gate = deleteGate;
    if (gate != null) {
      await gate.future;
    }
    token = null;
  }
}
