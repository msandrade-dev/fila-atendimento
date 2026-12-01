import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { createAuthenticationPreHandler } from '../auth/prehandlers.js';
import type { AuthService } from '../auth/service.js';
import type { QueueOperationsService } from './service.js';

const queueParamsSchema = z.object({ queueId: z.string().uuid() });
const ticketParamsSchema = z.object({ ticketId: z.string().uuid() });
const meetingLinkSchema = z.object({ meetingUrl: z.string() }).strict();

export function registerQueueOperationsRoutes(
  app: FastifyInstance,
  authService: AuthService,
  service: QueueOperationsService,
): void {
  const authenticate = createAuthenticationPreHandler(authService);

  app.get(
    '/queues/:queueId/tickets',
    { preHandler: authenticate },
    async (request) => {
      const { queueId } = queueParamsSchema.parse(request.params);
      return service.findQueueTickets(queueId);
    },
  );

  app.post(
    '/queues/:queueId/call-next',
    { preHandler: authenticate },
    async (request) => {
      const { queueId } = queueParamsSchema.parse(request.params);
      const attendantId = request.authenticatedAttendant?.id;
      if (!attendantId) {
        throw new Error('Funcionário autenticado não encontrado na requisição');
      }
      const ticket = await service.callNext(queueId, attendantId);
      return { ticket };
    },
  );

  app.post(
    '/tickets/:ticketId/start',
    { preHandler: authenticate },
    async (request) => {
      const { ticketId } = ticketParamsSchema.parse(request.params);
      const attendantId = request.authenticatedAttendant?.id;
      if (!attendantId) {
        throw new Error('Funcionário autenticado não encontrado na requisição');
      }
      return service.start(ticketId, attendantId);
    },
  );

  app.post(
    '/tickets/:ticketId/complete',
    { preHandler: authenticate },
    async (request) => {
      const { ticketId } = ticketParamsSchema.parse(request.params);
      const attendantId = request.authenticatedAttendant?.id;
      if (!attendantId) {
        throw new Error('Funcionário autenticado não encontrado na requisição');
      }
      return service.complete(ticketId, attendantId);
    },
  );

  app.post(
    '/tickets/:ticketId/no-show',
    { preHandler: authenticate },
    async (request) => {
      const { ticketId } = ticketParamsSchema.parse(request.params);
      const attendantId = request.authenticatedAttendant?.id;
      if (!attendantId) {
        throw new Error('Funcionário autenticado não encontrado na requisição');
      }
      return service.noShow(ticketId, attendantId);
    },
  );

  app.put(
    '/tickets/:ticketId/meeting-link',
    { preHandler: authenticate },
    async (request) => {
      const { ticketId } = ticketParamsSchema.parse(request.params);
      const { meetingUrl } = meetingLinkSchema.parse(request.body);
      const attendantId = request.authenticatedAttendant?.id;
      if (!attendantId) {
        throw new Error('Funcionário autenticado não encontrado na requisição');
      }
      return service.updateMeetingLink(ticketId, meetingUrl, attendantId);
    },
  );
}
