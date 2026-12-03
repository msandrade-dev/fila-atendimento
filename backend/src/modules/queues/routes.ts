import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { AuthenticationError } from '../auth/errors.js';
import {
  createAuthenticationPreHandler,
  requireAdmin,
} from '../auth/prehandlers.js';
import type { AuthService } from '../auth/service.js';
import { QueueService } from './service.js';
import { queueStatuses } from './types.js';

const queueStatusSchema = z.enum(queueStatuses);
const queueIdSchema = z.object({ id: z.string().uuid() });
const createQueueSchema = z
  .object({
    name: z.string().min(1),
    description: z.string().nullable().optional(),
    status: queueStatusSchema.optional(),
  })
  .strict();
const updateQueueSchema = z
  .object({
    name: z.string().min(1).optional(),
    description: z.string().nullable().optional(),
    status: queueStatusSchema.optional(),
  })
  .strict()
  .refine((value) => Object.keys(value).length > 0, {
    message: 'O corpo da atualização não pode ser vazio',
  });

/**
 * Consultas de filas são públicas, porque o cliente escolhe a fila sem login.
 * Criar, editar e excluir exigem sessão de ADMIN. Sem `authService`, as rotas
 * de escrita recusam todas as requisições em vez de ficarem abertas.
 */
export function registerQueueRoutes(
  app: FastifyInstance,
  service: QueueService,
  authService?: AuthService,
): void {
  const adminOnly = {
    preHandler: authService
      ? [createAuthenticationPreHandler(authService), requireAdmin]
      : [
          async () => {
            throw new AuthenticationError();
          },
        ],
  };

  app.post('/queues', adminOnly, async (request, reply) => {
    const input = createQueueSchema.parse(request.body);
    const queue = await service.create(input);
    return reply.code(201).send(queue);
  });

  app.get('/queues', async () => service.findAll());

  app.get('/queues/:id', async (request) => {
    const { id } = queueIdSchema.parse(request.params);
    return service.findById(id);
  });

  app.patch('/queues/:id', adminOnly, async (request) => {
    const { id } = queueIdSchema.parse(request.params);
    const input = updateQueueSchema.parse(request.body);
    return service.update(id, input);
  });

  app.delete('/queues/:id', adminOnly, async (request, reply) => {
    const { id } = queueIdSchema.parse(request.params);
    await service.delete(id);
    return reply.code(204).send();
  });
}
