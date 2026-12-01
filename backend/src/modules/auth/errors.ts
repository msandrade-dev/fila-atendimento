export class AuthenticationError extends Error {
  readonly statusCode = 401;
  readonly code = 'UNAUTHORIZED';

  constructor(message = 'Autenticação inválida') {
    super(message);
    this.name = 'AuthenticationError';
  }
}

export class AuthorizationError extends Error {
  readonly statusCode = 403;
  readonly code = 'FORBIDDEN';

  constructor() {
    super('Permissão insuficiente');
    this.name = 'AuthorizationError';
  }
}
