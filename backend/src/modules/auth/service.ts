import { AuthenticationError } from './errors.js';
import {
  generateSessionToken,
  hashSessionToken,
  verifyPassword,
  verifyUnknownAccountPassword,
} from './crypto.js';
import type {
  Attendant,
  AttendantRepositoryPort,
} from '../attendants/types.js';
import type { AuthenticatedSession } from './types.js';

const SESSION_DURATION_MS = 12 * 60 * 60 * 1000;

export interface AuthSessionRepositoryPort {
  createSession(
    attendantId: string,
    tokenHash: string,
    expiresAt: Date,
  ): Promise<string>;
  findActiveSession(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null>;
  findSessionForLogout(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null>;
  revokeSession(sessionId: string, revokedAt: Date): Promise<void>;
}

export class AuthService {
  constructor(
    private readonly attendants: Pick<
      AttendantRepositoryPort,
      'findCredentialsByEmail'
    >,
    private readonly sessions: AuthSessionRepositoryPort,
    private readonly now: () => Date = () => new Date(),
  ) {}

  async login(
    email: unknown,
    password: unknown,
  ): Promise<{ token: string; expiresAt: string; attendant: Attendant }> {
    if (typeof email !== 'string' || typeof password !== 'string') {
      throw new AuthenticationError('E-mail ou senha inválidos');
    }

    const normalizedEmail = email.trim().toLowerCase();
    const credentials = normalizedEmail.includes('@')
      ? await this.attendants.findCredentialsByEmail(normalizedEmail)
      : null;
    const passwordMatches = credentials
      ? await verifyPassword(password, credentials.passwordHash)
      : (await verifyUnknownAccountPassword(password), false);

    if (!credentials || !passwordMatches || !credentials.isActive) {
      throw new AuthenticationError('E-mail ou senha inválidos');
    }

    const token = generateSessionToken();
    const expiresAt = new Date(this.now().getTime() + SESSION_DURATION_MS);
    await this.sessions.createSession(
      credentials.id,
      hashSessionToken(token),
      expiresAt,
    );

    const attendant: Attendant = {
      id: credentials.id,
      name: credentials.name,
      email: credentials.email,
      role: credentials.role,
      isActive: credentials.isActive,
      createdAt: credentials.createdAt,
      updatedAt: credentials.updatedAt,
    };
    return { token, expiresAt: expiresAt.toISOString(), attendant };
  }

  async authenticate(
    authorization: string | undefined,
  ): Promise<AuthenticatedSession> {
    const token = extractSessionBearerToken(authorization);
    const session = await this.sessions.findActiveSession(
      hashSessionToken(token),
      this.now(),
    );
    if (!session) {
      throw new AuthenticationError();
    }
    return session;
  }

  async authenticateForLogout(
    authorization: string | undefined,
  ): Promise<AuthenticatedSession> {
    const token = extractSessionBearerToken(authorization);
    const session = await this.sessions.findSessionForLogout(
      hashSessionToken(token),
      this.now(),
    );
    if (!session) {
      throw new AuthenticationError();
    }
    return session;
  }

  async logout(sessionId: string): Promise<void> {
    await this.sessions.revokeSession(sessionId, this.now());
  }
}

export function extractSessionBearerToken(
  authorization: string | undefined,
): string {
  const match = authorization ? /^Bearer ([^\s]+)$/.exec(authorization) : null;
  if (!match?.[1]) {
    throw new AuthenticationError();
  }
  return match[1];
}
