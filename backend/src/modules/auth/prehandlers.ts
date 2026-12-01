import type { FastifyRequest } from 'fastify';
import { AuthenticationError, AuthorizationError } from './errors.js';
import type { AuthService } from './service.js';

export function createAuthenticationPreHandler(service: AuthService) {
  return async (request: FastifyRequest): Promise<void> => {
    const authorization = request.headers.authorization;
    const session = await service.authenticate(
      typeof authorization === 'string' ? authorization : undefined,
    );
    request.authenticatedAttendant = session.attendant;
    request.attendantSessionId = session.sessionId;
  };
}

export function createLogoutPreHandler(service: AuthService) {
  return async (request: FastifyRequest): Promise<void> => {
    const authorization = request.headers.authorization;
    const session = await service.authenticateForLogout(
      typeof authorization === 'string' ? authorization : undefined,
    );
    request.authenticatedAttendant = session.attendant;
    request.attendantSessionId = session.sessionId;
  };
}

export async function requireAuthenticatedAttendant(
  request: FastifyRequest,
): Promise<void> {
  if (!request.authenticatedAttendant || !request.attendantSessionId) {
    throw new AuthenticationError();
  }
}

export async function requireAdmin(request: FastifyRequest): Promise<void> {
  if (request.authenticatedAttendant?.role !== 'ADMIN') {
    throw new AuthorizationError();
  }
}
