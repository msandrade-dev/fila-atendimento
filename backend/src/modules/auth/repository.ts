import type { Pool, QueryResultRow } from 'pg';
import type { Attendant } from '../attendants/types.js';
import type { AuthenticatedSession } from './types.js';

interface SessionRow extends QueryResultRow {
  session_id: string;
  attendant_id: string;
  name: string;
  email: string;
  role: Attendant['role'];
  is_active: boolean;
  created_at: Date;
  updated_at: Date;
}

function mapSession(row: SessionRow): AuthenticatedSession {
  return {
    sessionId: row.session_id,
    attendant: {
      id: row.attendant_id,
      name: row.name,
      email: row.email,
      role: row.role,
      isActive: row.is_active,
      createdAt: row.created_at.toISOString(),
      updatedAt: row.updated_at.toISOString(),
    },
  };
}

export class AuthRepository {
  constructor(private readonly pool: Pool) {}

  async createSession(
    attendantId: string,
    tokenHash: string,
    expiresAt: Date,
  ): Promise<string> {
    const result = await this.pool.query<{ id: string }>(
      `
        INSERT INTO attendant_sessions (attendant_id, token_hash, expires_at)
        VALUES ($1, $2, $3)
        RETURNING id
      `,
      [attendantId, tokenHash, expiresAt],
    );
    const sessionId = result.rows[0]?.id;
    if (!sessionId) {
      throw new Error('A criação da sessão não retornou um identificador');
    }
    return sessionId;
  }

  async findActiveSession(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null> {
    return this.findSession(tokenHash, now, false);
  }

  async findSessionForLogout(
    tokenHash: string,
    now: Date,
  ): Promise<AuthenticatedSession | null> {
    return this.findSession(tokenHash, now, true);
  }

  private async findSession(
    tokenHash: string,
    now: Date,
    allowRevoked: boolean,
  ): Promise<AuthenticatedSession | null> {
    const result = await this.pool.query<SessionRow>(
      `
        SELECT
          sessions.id AS session_id,
          attendants.id AS attendant_id,
          attendants.name,
          attendants.email,
          attendants.role,
          attendants.is_active,
          attendants.created_at,
          attendants.updated_at
        FROM attendant_sessions sessions
        JOIN attendants ON attendants.id = sessions.attendant_id
        WHERE sessions.token_hash = $1
          AND sessions.expires_at > $2
          AND ($3::boolean OR sessions.revoked_at IS NULL)
          AND attendants.is_active = TRUE
      `,
      [tokenHash, now, allowRevoked],
    );
    const row = result.rows[0];
    return row ? mapSession(row) : null;
  }

  async revokeSession(sessionId: string, revokedAt: Date): Promise<void> {
    await this.pool.query(
      `
        UPDATE attendant_sessions
        SET revoked_at = COALESCE(revoked_at, $2)
        WHERE id = $1
      `,
      [sessionId, revokedAt],
    );
  }
}
