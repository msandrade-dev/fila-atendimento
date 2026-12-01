import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import {
  createAuthenticationPreHandler,
  createLogoutPreHandler,
} from './prehandlers.js';
import type { AuthService } from './service.js';

const loginSchema = z
  .object({
    email: z.string().email().max(254),
    password: z.string().min(1).max(1024),
  })
  .strict();

export function registerAuthRoutes(
  app: FastifyInstance,
  service: AuthService,
): void {
  const authenticate = createAuthenticationPreHandler(service);
  const authenticateForLogout = createLogoutPreHandler(service);

  app.post('/auth/login', async (request) => {
    const input = loginSchema.parse(request.body);
    return service.login(input.email, input.password);
  });

  app.post(
    '/auth/logout',
    { preHandler: authenticateForLogout },
    async (request, reply) => {
      const sessionId = request.attendantSessionId;
      if (sessionId) {
        await service.logout(sessionId);
      }
      return reply.code(204).send();
    },
  );

  app.get('/auth/me', { preHandler: authenticate }, async (request) => {
    return request.authenticatedAttendant;
  });
}
