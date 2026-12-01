export class AttendantValidationError extends Error {
  readonly statusCode = 400;
  readonly code = 'VALIDATION_ERROR';

  constructor(message: string) {
    super(message);
    this.name = 'AttendantValidationError';
  }
}

export class AttendantNotFoundError extends Error {
  readonly statusCode = 404;
  readonly code = 'ATTENDANT_NOT_FOUND';

  constructor() {
    super('Funcionário não encontrado');
    this.name = 'AttendantNotFoundError';
  }
}

export class AttendantConflictError extends Error {
  readonly statusCode = 409;
  readonly code = 'ATTENDANT_CONFLICT';

  constructor(message: string) {
    super(message);
    this.name = 'AttendantConflictError';
  }
}
