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
    expect(controller.initializeCalls, 0);
    expect(controller.restoreCalls, 0);

    controller.emit(const AuthRestoring());
    await tester.pump();

    expect(find.byKey(const Key('attendant-access-loading')), findsOneWidget);
    expect(controller.restoreCalls, 0);
  });

  testWidgets('orienta pessoa não autenticada sem antecipar o formulário',
      (tester) async {
    final controller = _createController();
    addTearDown(controller.closeTestClient);
    controller.emit(const AuthUnauthenticated());

    await tester.pumpWidget(_page(controller));

    expect(
      find.text('É necessário autenticar para acessar a área do atendente.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('E-mail'), findsNothing);
    expect(find.text('Senha'), findsNothing);

    controller.emit(const AuthAuthenticating());
    await tester.pump();

    expect(find.text('Autenticando...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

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
    expect(find.byKey(const Key('logout-button')), findsNothing);
    expect(find.text('Chamar próximo'), findsNothing);

    controller
        .emit(AuthAuthenticated(_attendantWithRole(AttendantRole.attendant)));
    await tester.pump();
    expect(find.text('Papel: ATTENDANT'), findsOneWidget);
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
  });
}

Widget _page(AuthController controller) {
  return MaterialApp(
    home: AttendantAccessPage(controller: controller),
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
}

class _MemoryAttendantTokenStorage implements AttendantTokenStorage {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> saveToken(String token) async {}

  @override
  Future<void> deleteToken() async {}
}
