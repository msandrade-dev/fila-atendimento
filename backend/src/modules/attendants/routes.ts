import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import {
  createAuthenticationPreHandler,
  requireAdmin,
} from '../auth/prehandlers.js';
import type { AuthService } from '../auth/service.js';
import type { AttendantService } from './service.js';

const idSchema = z.object({ id: z.string().uuid() });
const createSchema = z
  .object({
    name: z.string().trim().min(1).max(120),
    email: z.string().trim().email().max(254),
    password: z.string().min(12).max(128),
    role: z.literal('ATTENDANT'),
  })
  .strict();
const ownPasswordSchema = z
  .object({
    currentPassword: z.string().max(1024),
    newPassword: z.string().max(1024),
  })
  .strict();
const resetPasswordSchema = z
  .object({ newPassword: z.string().max(1024) })
  .strict();
const updateSchema = z
  .object({
    name: z.string().trim().min(1).max(120).optional(),
    email: z.string().trim().email().max(254).optional(),
    isActive: z.boolean().optional(),
  })
  .strict()
  .refine((value) => Object.keys(value).length > 0, {
    message: 'Informe ao menos um campo para atualizar',
  });

export function registerAttendantRoutes(
  app: FastifyInstance,
  authService: AuthService,
  service: AttendantService,
): void {
  const authenticate = createAuthenticationPreHandler(authService);
  const adminOnly = { preHandler: [authenticate, requireAdmin] };

  app.post('/attendants', adminOnly, async (request, reply) => {
    const input = createSchema.parse(request.body);
    const attendant = await service.create(input);
    return reply.code(201).send(attendant);
  });

  app.get('/attendants', adminOnly, async () => service.findAll());

  app.patch('/attendants/:id', adminOnly, async (request) => {
    const { id } = idSchema.parse(request.params);
    const input = updateSchema.parse(request.body);
    return service.update(id, input);
  });

  app.put('/attendants/:id/password', adminOnly, async (request, reply) => {
    const { id } = idSchema.parse(request.params);
    const { newPassword } = resetPasswordSchema.parse(request.body);
    await service.resetPassword({
      actorId: request.authenticatedAttendant!.id,
      attendantId: id,
      newPassword,
    });
    return reply.code(204).send();
  });

  app.post(
    '/auth/password',
    { preHandler: authenticate },
    async (request, reply) => {
      const input = ownPasswordSchema.parse(request.body);
      await service.changeOwnPassword({
        attendantId: request.authenticatedAttendant!.id,
        sessionId: request.attendantSessionId!,
        currentPassword: input.currentPassword,
        newPassword: input.newPassword,
      });
      return reply.code(204).send();
    },
  );
}
