import 'package:fila_atendimento/core/errors/api_exception.dart';
import 'package:fila_atendimento/features/queue/data/client_token_storage.dart';
import 'package:fila_atendimento/features/queue/data/queue_repository.dart';
import 'package:fila_atendimento/features/queue/data/ticket_repository.dart';
import 'package:fila_atendimento/features/queue/models/queue_model.dart';
import 'package:fila_atendimento/features/queue/models/ticket_model.dart';
import 'package:signals/signals.dart';

enum ClientSessionState {
  unresolved,
  restoring,
  noCredential,
  restored,
  restoreFailed,
  storageReadFailed,
  rejectedCredentialCleanupPending,
  credentialPersistencePending,
  cancellationCleanupPending,
}

class QueueController {
  QueueController({
    required QueueRepository queueRepository,
    required TicketRepository ticketRepository,
    required ClientTokenStorage tokenStorage,
  })  : _queueRepository = queueRepository,
        _ticketRepository = ticketRepository,
        _tokenStorage = tokenStorage;

  final QueueRepository _queueRepository;
  final TicketRepository _ticketRepository;
  final ClientTokenStorage _tokenStorage;

  final queues = signal<List<QueueModel>>([]);
  final ticket = signal<TicketModel?>(null);
  final sessionState = signal(ClientSessionState.unresolved);
  final isLoadingQueues = signal(false);
  final isRestoringSession = signal(false);
  final isJoiningQueue = signal(false);
  final isLoadingTicket = signal(false);
  final isCancellingTicket = signal(false);
  final isPersistingCredential = signal(false);
  final isCleaningCredential = signal(false);
  final queueError = signal<String?>(null);
  final ticketError = signal<String?>(null);
  final sessionMessage = signal<String?>(null);
  final actionError = signal<String?>(null);
  final successMessage = signal<String?>(null);

  Future<void>? _initialization;
  Future<void>? _queueLoad;
  Future<void>? _sessionRestore;
  Future<void>? _ticketRefresh;
  Future<void>? _credentialPersistence;
  Future<void>? _credentialCleanup;
  String? _pendingAccessToken;

  /// Muda sempre que o ticket é alterado por algo que não seja a consulta
  /// periódica (entrada, cancelamento, limpeza da credencial). Uma consulta
  /// iniciada antes dessa mudança é descartada, para não exibir dados antigos.
  int _ticketVersion = 0;

  void _setTicket(TicketModel? value) {
    _ticketVersion++;
    ticket.value = value;
  }

  /// O atendimento do ticket foi encerrado (concluído, cancelado ou ausência)
  /// e o cliente pode liberar a credencial para pegar uma nova senha.
  bool get hasFinishedTicket {
    final current = ticket.value;
    return sessionState.value == ClientSessionState.restored &&
        current != null &&
        (current.status == TicketStatus.completed ||
            current.status == TicketStatus.cancelled ||
            current.status == TicketStatus.noShow);
  }

  /// O ticket ainda pode mudar no servidor (aguardando, chamado ou em
  /// atendimento) e vale consultá-lo periodicamente.
  bool get hasTicketInProgress {
    final current = ticket.value;
    return sessionState.value == ClientSessionState.restored &&
        current != null &&
        (current.status == TicketStatus.waiting ||
            current.status == TicketStatus.called ||
            current.status == TicketStatus.inService);
  }

  bool get canJoinQueue =>
      sessionState.value == ClientSessionState.noCredential &&
      !isJoiningQueue.value;

  Future<void> initialize() => _initialization ??= restoreSession();

  Future<void> restoreSession() {
    final pending = _sessionRestore;
    if (pending != null) {
      return pending;
    }

    switch (sessionState.value) {
      case ClientSessionState.noCredential:
      case ClientSessionState.restored:
      case ClientSessionState.credentialPersistencePending:
        return Future<void>.value();
      case ClientSessionState.rejectedCredentialCleanupPending:
      case ClientSessionState.cancellationCleanupPending:
        return retryCredentialCleanup();
      case ClientSessionState.unresolved:
      case ClientSessionState.restoring:
      case ClientSessionState.restoreFailed:
      case ClientSessionState.storageReadFailed:
        break;
    }

    late final Future<void> operation;
    operation = _restoreSavedTicket().whenComplete(() {
      if (identical(_sessionRestore, operation)) {
        _sessionRestore = null;
      }
    });
    _sessionRestore = operation;
    return operation;
  }

  Future<void> _restoreSavedTicket() async {
    sessionState.value = ClientSessionState.restoring;
    isRestoringSession.value = true;
    sessionMessage.value = null;
    try {
      final String? savedToken;
      try {
        savedToken = await _tokenStorage.readToken();
      } on ClientTokenStorageException {
        sessionState.value = ClientSessionState.storageReadFailed;
        sessionMessage.value =
            'Não foi possível verificar a credencial no armazenamento seguro. Tente novamente antes de entrar em uma fila.';
        return;
      }

      if (savedToken == null) {
        _setTicket(null);
        sessionState.value = ClientSessionState.noCredential;
        return;
      }

      try {
        _setTicket(await _ticketRepository.findMine(savedToken));
        sessionState.value = ClientSessionState.restored;
      } on ApiException catch (error) {
        if (error.kind == ApiErrorKind.authentication) {
          await _handleRejectedCredential();
        } else {
          sessionState.value = ClientSessionState.restoreFailed;
          sessionMessage.value = error.message;
        }
      } on FormatException {
        sessionState.value = ClientSessionState.restoreFailed;
        sessionMessage.value =
            'A API retornou dados inválidos. A credencial foi preservada; tente restaurar novamente.';
      }
    } finally {
      isRestoringSession.value = false;
    }
  }

  Future<void> _handleRejectedCredential() async {
    sessionState.value = ClientSessionState.rejectedCredentialCleanupPending;
    sessionMessage.value =
        'A API rejeitou a credencial salva. É necessário removê-la com segurança antes de continuar.';
    await retryCredentialCleanup();
  }

  Future<void> retryCredentialCleanup() {
    final pending = _credentialCleanup;
    if (pending != null) {
      return pending;
    }
    if (sessionState.value !=
            ClientSessionState.rejectedCredentialCleanupPending &&
        sessionState.value != ClientSessionState.cancellationCleanupPending) {
      return Future<void>.value();
    }

    late final Future<void> operation;
    operation = _cleanCredential().whenComplete(() {
      if (identical(_credentialCleanup, operation)) {
        _credentialCleanup = null;
      }
    });
    _credentialCleanup = operation;
    return operation;
  }

  Future<void> _cleanCredential() async {
    final cleaningCancelledTicket =
        sessionState.value == ClientSessionState.cancellationCleanupPending;
    isCleaningCredential.value = true;
    try {
      await _tokenStorage.deleteToken();
      sessionState.value = ClientSessionState.noCredential;
      _setTicket(null);
      actionError.value = null;
      if (cleaningCancelledTicket) {
        sessionMessage.value = null;
        successMessage.value =
            'Sua senha foi cancelada e a credencial foi removida.';
      } else {
        sessionMessage.value =
            'A credencial rejeitada foi removida do armazenamento seguro.';
      }
    } on ClientTokenStorageException {
      if (cleaningCancelledTicket) {
        sessionMessage.value =
            'A senha foi cancelada, mas a limpeza da credencial está pendente. Tente removê-la novamente.';
      } else {
        sessionMessage.value =
            'A credencial foi rejeitada, mas sua remoção está pendente. Tente limpá-la novamente.';
      }
    } finally {
      isCleaningCredential.value = false;
    }
  }

  /// Carrega as filas ativas. Com [silent], usado na atualização automática,
  /// não exibe o indicador de carregamento nem apaga o erro antes da resposta.
  Future<void> loadQueues({bool silent = false}) {
    final pending = _queueLoad;
    if (pending != null) {
      return pending;
    }

    late final Future<void> operation;
    operation = _loadQueues(silent: silent).whenComplete(() {
      if (identical(_queueLoad, operation)) {
        _queueLoad = null;
      }
    });
    _queueLoad = operation;
    return operation;
  }

  Future<void> _loadQueues({required bool silent}) async {
    if (!silent) {
      isLoadingQueues.value = true;
      queueError.value = null;
    }
    try {
      queues.value = await _queueRepository.findActiveQueues();
      queueError.value = null;
    } on ApiException catch (error) {
      queueError.value = error.message;
    } on FormatException {
      queueError.value = 'Não foi possível carregar as filas disponíveis.';
    } finally {
      if (!silent) {
        isLoadingQueues.value = false;
      }
    }
  }

  Future<void> joinQueue(QueueModel queue, String customerName) async {
    if (!canJoinQueue) {
      actionError.value = _entryBlockedMessage();
      return;
    }
    if (isJoiningQueue.value) {
      return;
    }

    final normalizedName = customerName.trim();
    if (normalizedName.isEmpty) {
      actionError.value = 'Informe seu nome para entrar na fila.';
      return;
    }

    isJoiningQueue.value = true;
    actionError.value = null;
    successMessage.value = null;
    try {
      final result = await _ticketRepository.create(
        queueId: queue.id,
        customerName: normalizedName,
      );
      _setTicket(result.ticket);
      _pendingAccessToken = result.accessToken;
      sessionState.value = ClientSessionState.credentialPersistencePending;
      sessionMessage.value =
          'A senha foi criada, mas a credencial ainda não foi salva com segurança. Não feche o aplicativo; tente salvar novamente.';
      await retryPersistCredential();
    } on ApiException catch (error) {
      actionError.value = error.message;
    } on FormatException {
      actionError.value =
          'A API retornou uma resposta inválida ao criar a senha.';
    } finally {
      isJoiningQueue.value = false;
    }
  }

  Future<void> retryPersistCredential() {
    final pending = _credentialPersistence;
    if (pending != null) {
      return pending;
    }
    if (sessionState.value != ClientSessionState.credentialPersistencePending ||
        _pendingAccessToken == null) {
      return Future<void>.value();
    }

    late final Future<void> operation;
    operation = _persistCredential().whenComplete(() {
      if (identical(_credentialPersistence, operation)) {
        _credentialPersistence = null;
      }
    });
    _credentialPersistence = operation;
    return operation;
  }

  Future<void> _persistCredential() async {
    final accessToken = _pendingAccessToken;
    if (accessToken == null) {
      return;
    }

    isPersistingCredential.value = true;
    try {
      await _tokenStorage.saveToken(accessToken);
      _pendingAccessToken = null;
      sessionState.value = ClientSessionState.restored;
      sessionMessage.value = null;
      actionError.value = null;
      successMessage.value = 'Credencial do ticket salva com segurança.';
    } on ClientTokenStorageException {
      sessionMessage.value =
          'A senha foi criada, mas a credencial ainda não foi salva com segurança. Não feche o aplicativo; tente salvar novamente antes de continuar.';
    } finally {
      isPersistingCredential.value = false;
    }
  }

  /// Consulta o ticket no backend. Com [silent], usado na atualização
  /// automática, não exibe o indicador de carregamento nem apaga o erro antes
  /// da resposta.
  Future<void> refreshTicket({bool silent = false}) {
    if (sessionState.value != ClientSessionState.restored) {
      return Future<void>.value();
    }
    final pending = _ticketRefresh;
    if (pending != null) {
      return pending;
    }
    if (isCancellingTicket.value) {
      return Future<void>.value();
    }

    late final Future<void> operation;
    operation = _refreshTicket(silent: silent).whenComplete(() {
      if (identical(_ticketRefresh, operation)) {
        _ticketRefresh = null;
      }
    });
    _ticketRefresh = operation;
    return operation;
  }

  Future<void> _refreshTicket({required bool silent}) async {
    final version = _ticketVersion;
    bool isStale() =>
        version != _ticketVersion ||
        sessionState.value != ClientSessionState.restored;

    if (!silent) {
      isLoadingTicket.value = true;
      ticketError.value = null;
    }
    try {
      final token = await _requiredStoredToken();
      final result = await _ticketRepository.findMine(token);
      if (isStale()) {
        return;
      }
      ticket.value = result;
      ticketError.value = null;
    } on ApiException catch (error) {
      if (isStale()) {
        return;
      }
      if (error.kind == ApiErrorKind.authentication) {
        await _handleRejectedCredential();
      } else {
        ticketError.value = error.message;
      }
    } on ClientTokenStorageException {
      if (!isStale()) {
        ticketError.value =
            'Não foi possível acessar a credencial no armazenamento seguro.';
      }
    } on StateError {
      if (!isStale()) {
        ticketError.value =
            'Não há credencial segura disponível para o ticket.';
      }
    } on FormatException {
      if (!isStale()) {
        ticketError.value = 'A API retornou dados inválidos para o ticket.';
      }
    } finally {
      if (!silent) {
        isLoadingTicket.value = false;
      }
    }
  }

  Future<void> cancelTicket() async {
    if (isLoadingTicket.value) {
      return;
    }

    final currentTicket = ticket.value;
    if (sessionState.value != ClientSessionState.restored ||
        currentTicket == null ||
        currentTicket.status != TicketStatus.waiting ||
        isCancellingTicket.value) {
      actionError.value = _entryBlockedMessage();
      return;
    }

    isCancellingTicket.value = true;
    actionError.value = null;
    successMessage.value = null;
    // Uma atualização automática em andamento não deve sobrescrever o
    // resultado do cancelamento.
    _ticketVersion++;
    try {
      final token = await _requiredStoredToken();
      final cancelledTicket = await _ticketRepository.cancelMine(token);
      _setTicket(cancelledTicket);
      sessionState.value = ClientSessionState.cancellationCleanupPending;
      successMessage.value = 'Sua senha foi cancelada.';
      await retryCredentialCleanup();
    } on ApiException catch (error) {
      if (error.kind == ApiErrorKind.authentication) {
        await _handleRejectedCredential();
      } else {
        actionError.value = error.message;
      }
    } on ClientTokenStorageException {
      actionError.value =
          'Não foi possível acessar a credencial no armazenamento seguro.';
    } on StateError {
      actionError.value = 'Não há credencial segura disponível para o ticket.';
    } on FormatException {
      actionError.value = 'A API retornou dados inválidos ao cancelar a senha.';
    } finally {
      isCancellingTicket.value = false;
    }
  }

  /// Remove a credencial de um ticket encerrado e volta à lista de filas, para
  /// que o cliente possa entrar novamente em uma fila. Se a remoção falhar, o
  /// ticket continua exibido e a operação pode ser repetida.
  Future<void> releaseFinishedTicket() async {
    if (!hasFinishedTicket || isCleaningCredential.value) {
      return;
    }

    isCleaningCredential.value = true;
    actionError.value = null;
    successMessage.value = null;
    try {
      await _tokenStorage.deleteToken();
      _setTicket(null);
      sessionState.value = ClientSessionState.noCredential;
      sessionMessage.value = null;
      ticketError.value = null;
    } on ClientTokenStorageException {
      actionError.value =
          'Não foi possível liberar a senha encerrada. Tente novamente.';
      return;
    } finally {
      isCleaningCredential.value = false;
    }
    await loadQueues();
  }

  Future<String> _requiredStoredToken() async {
    final token = await _tokenStorage.readToken();
    if (token == null || token.isEmpty) {
      throw StateError('Credencial privada indisponível.');
    }
    return token;
  }

  String _entryBlockedMessage() {
    return switch (sessionState.value) {
      ClientSessionState.restored =>
        'Você já possui um ticket ativo. Acompanhe-o antes de entrar em outra fila.',
      ClientSessionState.credentialPersistencePending =>
        'Salve a credencial do ticket criado antes de continuar.',
      ClientSessionState.cancellationCleanupPending ||
      ClientSessionState.rejectedCredentialCleanupPending =>
        'Conclua a limpeza da credencial anterior antes de entrar em outra fila.',
      ClientSessionState.restoreFailed ||
      ClientSessionState.storageReadFailed ||
      ClientSessionState.unresolved ||
      ClientSessionState.restoring =>
        'Resolva a sessão salva antes de entrar em uma fila.',
      ClientSessionState.noCredential => 'Aguarde a operação atual terminar.',
    };
  }
}
