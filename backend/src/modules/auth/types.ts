import type { FastifyRequest } from 'fastify';
import type { Attendant } from '../attendants/types.js';

export interface AuthenticatedSession {
  sessionId: string;
  attendant: Attendant;
}

declare module 'fastify' {
  interface FastifyRequest {
    authenticatedAttendant: Attendant | null;
    attendantSessionId: string | null;
  }
}

export type AttendantRequest = FastifyRequest;
