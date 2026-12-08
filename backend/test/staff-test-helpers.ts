import type {
  Attendant,
  AttendantCredentials,
  AttendantRepositoryPort,
  CreateAttendantRecord,
  UpdateAttendantRecord,
} from '../src/modules/attendants/types.js';
import { AttendantConflictError } from '../src/modules/attendants/errors.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import {
  AuthService,
  type AuthSessionRepositoryPort,
} from '../src/modules/auth/service.js';
import type { AuthenticatedSession } from '../src/modules/auth/types.js';

const FIXED_TIME = new Date('2026-12-01T12:00:00.000Z');

export class MemoryAttendantRepository implements AttendantRepositoryPort {
  readonly records: AttendantCredentials[] = [];
  private nextId = 1;

  /** Ligado pelo MemoryAuthSessionRepository para encerrar sessões. */
  revokeSessions?: (attendantId: string, keepSessionId: string | null) => void;

  async findCredentialsById(id: string): Promise<AttendantCredentials | null> {
    return this.records.find((record) => record.id === id) ?? null;
  }

  async updatePassword(
    id: string,
    passwordHash: string,
    keepSessionId: string | null,
  ): Promise<Attendant | null> {
    const record = this.records.find((candidate) => candidate.id === id);
    if (!record) return null;
    record.passwordHash = passwordHash;
    record.updatedAt = new Date().toISOString();
    this.revokeSessions?.(id, keepSessionId);
    return publicAttendant(record);
  }

  async findCredentialsByEmail(
    email: string,
  ): Promise<AttendantCredentials | null> {
    return this.records.find((record) => record.email === email) ?? null;
  }

  async create(input: CreateAttendantRecord): Promise<Attendant> {
    if (this.records.some((record) => record.email === input.email)) {
      throw new AttendantConflictError('Já existe funcionário com este e-mail');
    }
    const record = this.makeRecord(input);
    this.records.push(record);
    return publicAttendant(record);
  }

  async createInitialAdmin(input: CreateAttendantRecord): Promise<Attendant> {
    if (this.records.some((record) => record.role === 'ADMIN')) {
      throw new AttendantConflictError('Já existe um administrador cadastrado');
    }
    const record = this.makeRecord({ ...input, role: 'ADMIN' });
    this.records.push(record);
    return publicAttendant(record);
  }

  async findAll(): Promise<Attendant[]> {
    return this.records.map(publicAttendant);
  }

  async update(
    id: string,
    input: UpdateAttendantRecord,
  ): Promise<Attendant | null> {
    const record = this.records.find((candidate) => candidate.id === id);
    if (!record) return null;
    if (
      input.isActive === false &&
      record.role === 'ADMIN' &&
      record.isActive &&
      !this.records.some(
        (candidate) =>
          candidate.id !== id &&
          candidate.role === 'ADMIN' &&
          candidate.isActive,
      )
    ) {
      throw new AttendantConflictError(
        'Não é possível desativar o último administrador ativo',
      );
    }
    if (
      input.email &&
      this.records.some(
        (candidate) => candidate.id !== id && candidate.email === input.email,
      )
    ) {
      throw new AttendantConflictError('Já existe funcionário com este e-mail');
    }
    Object.assign(record, input, { updatedAt: new Date().toISOString() });
    return publicAttendant(record);
  }

  private makeRecord(input: CreateAttendantRecord): AttendantCredentials {
    const id = `00000000-0000-4000-8000-${String(this.nextId++).padStart(12, '0')}`;
    return {
      id,
      name: input.name,
      email: input.email,
      passwordHash: input.passwordHash,
      role: input.role,
      isActive: true,
      createdAt: FIXED_TIME.toISOString(),
      updatedAt: FIXED_TIME.toISOString(),
    };
  }
}

export class MemoryAuthSessionRepository implements AuthSessionRepositoryPort {
  readonly sessions: Array<{
    id: string;
    attendantId: string;
    tokenHash: string;
    expiresAt: Date;
    revokedAt: Date | null;
  }> = [];
  private nextId = 1;

  constructor(private readonly attendants: MemoryAttendantRepository) {
    attendants.revokeSessions = (attendantId, keepSessionId) => {
      for (const session of this.sessions) {
        if (
          session.attendantId === attendantId &&
          session.id !== keepSessionId
        ) {
          session.revokedAt ??= new Date();
        }
      }
    };
  }

  async createSession(
    attendantId: string,
    tokenHash: string,
    expiresAt: Date,
  ): Promise<string> {
    const id = `session-${this.nextId++}`;
    this.sessions.push({
      id,
      attendantId,
      tokenHash,
      expiresAt,
      revokedAt: null,
    });
    return id;
  }

  async findActiveSession(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null> {
    const session = this.sessions.find(
      (candidate) =>
        candidate.tokenHash === tokenHash &&
        candidate.expiresAt > now &&
        candidate.revokedAt === null,
    );
    const attendant = this.attendants.records.find(
      (candidate) => candidate.id === session?.attendantId,
    );
    if (!session || !attendant?.isActive) return null;
    return { sessionId: session.id, attendant: publicAttendant(attendant) };
  }

  async findSessionForLogout(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null> {
    const session = this.sessions.find(
      (candidate) =>
        candidate.tokenHash === tokenHash && candidate.expiresAt > now,
    );
    const attendant = this.attendants.records.find(
      (candidate) => candidate.id === session?.attendantId,
    );
    if (!session || !attendant?.isActive) return null;
    return { sessionId: session.id, attendant: publicAttendant(attendant) };
  }

  async revokeSession(sessionId: string, revokedAt: Date): Promise<void> {
    const session = this.sessions.find(
      (candidate) => candidate.id === sessionId,
    );
    if (session) session.revokedAt ??= revokedAt;
  }
}

export function publicAttendant(attendant: AttendantCredentials): Attendant {
  return {
    id: attendant.id,
    name: attendant.name,
    email: attendant.email,
    role: attendant.role,
    isActive: attendant.isActive,
    createdAt: attendant.createdAt,
    updatedAt: attendant.updatedAt,
  };
}

/**
 * Cria um AuthService em memória com um ADMIN autenticado, para testes que
 * precisam chamar as rotas protegidas de filas sem gravar funcionários no banco.
 */
export async function createMemoryAdminAuth(): Promise<{
  authService: AuthService;
  adminHeaders: { authorization: string };
}> {
  const password = 'senha forte de teste 2026';
  const attendants = new MemoryAttendantRepository();
  const authService = new AuthService(
    attendants,
    new MemoryAuthSessionRepository(attendants),
  );
  await new AttendantService(attendants).provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password,
  });
  const session = await authService.login('admin@example.com', password);
  return {
    authService,
    adminHeaders: { authorization: `Bearer ${session.token}` },
  };
}
