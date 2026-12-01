import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { TicketService } from './service.js';

const queueParamsSchema = z.object({
  queueId: z.string().uuid(),
});

const createTicketSchema = z
  .object({
    customerName: z.string(),
  })
  .strict();

export function registerTicketRoutes(
  app: FastifyInstance,
  service: TicketService,
): void {
  app.post('/queues/:queueId/tickets', async (request, reply) => {
    const { queueId } = queueParamsSchema.parse(request.params);
    const { customerName } = createTicketSchema.parse(request.body);
    const result = await service.create(queueId, customerName);
    return reply.code(201).send(result);
  });

  app.get('/tickets/me', async (request) => {
    const authorization =
      typeof request.headers.authorization === 'string'
        ? request.headers.authorization
        : undefined;
    return service.findByAuthorization(authorization);
  });

  app.post('/tickets/me/cancel', async (request) => {
    const authorization =
      typeof request.headers.authorization === 'string'
        ? request.headers.authorization
        : undefined;
    return service.cancelByAuthorization(authorization);
  });
}
