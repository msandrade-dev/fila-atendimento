export class OperationQueueNotFoundError extends Error {
  readonly statusCode = 404;
  readonly code = 'QUEUE_NOT_FOUND';

  constructor() {
    super('Fila não encontrada');
    this.name = 'OperationQueueNotFoundError';
  }
}

export class OperationTicketNotFoundError extends Error {
  readonly statusCode = 404;
  readonly code = 'TICKET_NOT_FOUND';

  constructor() {
    super('Ticket não encontrado');
    this.name = 'OperationTicketNotFoundError';
  }
}

export class OperationQueueInactiveError extends Error {
  readonly statusCode = 409;
  readonly code = 'QUEUE_INACTIVE';

  constructor() {
    super('A fila não está ativa');
    this.name = 'OperationQueueInactiveError';
  }
}

export class OperationConflictError extends Error {
  readonly statusCode = 409;
  readonly code = 'OPERATION_CONFLICT';

  constructor(
    message = 'O ticket não pode realizar esta operação no estado atual',
  ) {
    super(message);
    this.name = 'OperationConflictError';
  }
}

export class OperationValidationError extends Error {
  readonly statusCode = 400;
  readonly code = 'VALIDATION_ERROR';

  constructor(message: string) {
    super(message);
    this.name = 'OperationValidationError';
  }
}
