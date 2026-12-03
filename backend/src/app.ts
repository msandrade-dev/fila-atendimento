import Fastify, { type FastifyInstance } from 'fastify';
import cors from '@fastify/cors';
import { ZodError } from 'zod';
import {
  createCorsOptions,
  loadCorsConfig,
  type CorsConfig,
} from './config/cors.js';
import {
  AuthenticationError,
  AuthorizationError,
} from './modules/auth/errors.js';
import { registerAuthRoutes } from './modules/auth/routes.js';
import type { AuthService } from './modules/auth/service.js';
import {
  AttendantConflictError,
  AttendantNotFoundError,
  AttendantValidationError,
} from './modules/attendants/errors.js';
import { registerAttendantRoutes } from './modules/attendants/routes.js';
import type { AttendantService } from './modules/attendants/service.js';
import {
  QueueConflictError,
  QueueNotFoundError,
  QueueValidationError,
} from './modules/queues/errors.js';
import { registerQueueRoutes } from './modules/queues/routes.js';
import type { QueueService } from './modules/queues/service.js';
import {
  TicketConflictError,
  TicketQueueInactiveError,
  TicketQueueNotFoundError,
  TicketUnauthorizedError,
  TicketValidationError,
} from './modules/tickets/errors.js';
import { registerTicketRoutes } from './modules/tickets/routes.js';
import type { TicketService } from './modules/tickets/service.js';
import {
  OperationConflictError,
  OperationQueueInactiveError,
  OperationQueueNotFoundError,
  OperationTicketNotFoundError,
  OperationValidationError,
} from './modules/operations/errors.js';
import { registerQueueOperationsRoutes } from './modules/operations/routes.js';
import type { QueueOperationsService } from './modules/operations/service.js';

export interface AppDependencies {
  checkDatabase: () => Promise<void>;
  closeDatabase?: () => Promise<void>;
  queueService?: QueueService;
  ticketService?: TicketService;
  authService?: AuthService;
  attendantService?: AttendantService;
  queueOperationsService?: QueueOperationsService;
  corsConfig?: CorsConfig;
}

export function buildApp(dependencies: AppDependencies): FastifyInstance {
  const app = Fastify({ logger: false });
  app.register(
    cors,
    createCorsOptions(dependencies.corsConfig ?? loadCorsConfig()),
  );
  app.decorateRequest('authenticatedAttendant', null);
  app.decorateRequest('attendantSessionId', null);

  if (dependencies.queueService) {
    registerQueueRoutes(
      app,
      dependencies.queueService,
      dependencies.authService,
    );
  }

  if (dependencies.ticketService) {
    registerTicketRoutes(app, dependencies.ticketService);
  }

  if (dependencies.authService) {
    registerAuthRoutes(app, dependencies.authService);
    if (dependencies.attendantService) {
      registerAttendantRoutes(
        app,
        dependencies.authService,
        dependencies.attendantService,
      );
    }
    if (dependencies.queueOperationsService) {
      registerQueueOperationsRoutes(
        app,
        dependencies.authService,
        dependencies.queueOperationsService,
      );
    }
  }

  app.get('/', async () => ({
    name: 'fila-atendimento-api',
    version: '0.1.0',
    status: 'ok',
  }));

  app.get('/health', async () => ({ status: 'ok' }));

  app.get('/health/ready', async (_request, reply) => {
    try {
      await dependencies.checkDatabase();
      return reply.code(200).send({ status: 'ready' });
    } catch {
      return reply.code(503).send({ status: 'not_ready' });
    }
  });

  if (dependencies.closeDatabase) {
    app.addHook('onClose', async () => {
      await dependencies.closeDatabase?.();
    });
  }

  app.setErrorHandler((error, _request, reply) => {
    if (error instanceof ZodError) {
      return reply.code(400).send({
        error: {
          code: 'VALIDATION_ERROR',
          message: 'Entrada inválida',
          details: error.issues,
        },
      });
    }

    if (
      error instanceof QueueValidationError ||
      error instanceof QueueNotFoundError ||
      error instanceof QueueConflictError
    ) {
      return reply.code(error.statusCode).send({
        error: { code: error.code, message: error.message },
      });
    }

    if (
      error instanceof TicketValidationError ||
      error instanceof TicketUnauthorizedError ||
      error instanceof TicketQueueNotFoundError ||
      error instanceof TicketQueueInactiveError ||
      error instanceof TicketConflictError
    ) {
      return reply.code(error.statusCode).send({
        error: { code: error.code, message: error.message },
      });
    }

    if (
      error instanceof AuthenticationError ||
      error instanceof AuthorizationError ||
      error instanceof AttendantValidationError ||
      error instanceof AttendantNotFoundError ||
      error instanceof AttendantConflictError ||
      error instanceof OperationQueueNotFoundError ||
      error instanceof OperationTicketNotFoundError ||
      error instanceof OperationQueueInactiveError ||
      error instanceof OperationConflictError ||
      error instanceof OperationValidationError
    ) {
      return reply.code(error.statusCode).send({
        error: { code: error.code, message: error.message },
      });
    }

    const statusCode =
      typeof error === 'object' &&
      error !== null &&
      'statusCode' in error &&
      typeof error.statusCode === 'number'
        ? error.statusCode
        : undefined;

    if (statusCode === 400) {
      return reply.code(400).send({
        error: {
          code: 'BAD_REQUEST',
          message: 'Requisição inválida',
        },
      });
    }

    return reply.code(500).send({
      error: { code: 'INTERNAL_ERROR', message: 'Erro interno inesperado' },
    });
  });

  return app;
}
