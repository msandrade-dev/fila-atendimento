export class TicketValidationError extends Error {
  readonly statusCode = 400;
  readonly code = 'VALIDATION_ERROR';

  constructor(message: string) {
    super(message);
    this.name = 'TicketValidationError';
  }
}

export class TicketUnauthorizedError extends Error {
  readonly statusCode = 401;
  readonly code = 'UNAUTHORIZED';

  constructor() {
    super('Token de acesso inválido');
    this.name = 'TicketUnauthorizedError';
  }
}

export class TicketQueueNotFoundError extends Error {
  readonly statusCode = 404;
  readonly code = 'QUEUE_NOT_FOUND';

  constructor() {
    super('Fila não encontrada');
    this.name = 'TicketQueueNotFoundError';
  }
}

export class TicketQueueInactiveError extends Error {
  readonly statusCode = 409;
  readonly code = 'QUEUE_INACTIVE';

  constructor() {
    super('A fila não está ativa');
    this.name = 'TicketQueueInactiveError';
  }
}

export class TicketConflictError extends Error {
  readonly statusCode = 409;
  readonly code = 'TICKET_CONFLICT';

  constructor(message = 'O ticket não pode ser cancelado neste estado') {
    super(message);
    this.name = 'TicketConflictError';
  }
}
