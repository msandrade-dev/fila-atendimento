import type { Pool, PoolClient, QueryResultRow } from 'pg';
import { AttendantConflictError } from './errors.js';
import type {
  Attendant,
  AttendantCredentials,
  AttendantRepositoryPort,
  CreateAttendantRecord,
  UpdateAttendantRecord,
} from './types.js';

const ADMINISTRATION_LOCK_KEY = 719_384_272;

interface AttendantRow extends QueryResultRow {
  id: string;
  name: string;
  email: string;
  password_hash: string;
  role: Attendant['role'];
  is_active: boolean;
  created_at: Date;
  updated_at: Date;
}

function mapAttendant(row: AttendantRow): Attendant {
  return {
    id: row.id,
    name: row.name,
    email: row.email,
    role: row.role,
    isActive: row.is_active,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

function isUniqueViolation(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    error.code === '23505'
  );
}

async function inTransaction<T>(
  pool: Pool,
  operation: (client: PoolClient) => Promise<T>,
): Promise<T> {
  const client = await pool.connect();
  let clientReleased = false;
  try {
    await client.query('BEGIN');
    const result = await operation(client);
    await client.query('COMMIT');
    return result;
  } catch (error) {
    try {
      await client.query('ROLLBACK');
    } catch (rollbackError) {
      const releaseError =
        rollbackError instanceof Error
          ? rollbackError
          : new Error(String(rollbackError));
      client.release(releaseError);
      clientReleased = true;
      throw new AggregateError(
        [error, rollbackError],
        'Falha na operação e no rollback da transação',
      );
    }
    throw error;
  } finally {
    if (!clientReleased) {
      client.release();
    }
  }
}

export class AttendantRepository implements AttendantRepositoryPort {
  constructor(private readonly pool: Pool) {}

  async findCredentialsById(id: string): Promise<AttendantCredentials | null> {
    const result = await this.pool.query<AttendantRow>(
      `
        SELECT id, name, email, password_hash, role, is_active,
               created_at, updated_at
        FROM attendants
        WHERE id = $1
      `,
      [id],
    );
    const row = result.rows[0];
    return row
      ? { ...mapAttendant(row), passwordHash: row.password_hash }
      : null;
  }

  async updatePassword(
    id: string,
    passwordHash: string,
    keepSessionId: string | null,
  ): Promise<Attendant | null> {
    return inTransaction(this.pool, async (client) => {
      const result = await client.query<AttendantRow>(
        `
          UPDATE attendants
          SET password_hash = $2, updated_at = NOW()
          WHERE id = $1
          RETURNING id, name, email, password_hash, role, is_active,
                    created_at, updated_at
        `,
        [id, passwordHash],
      );
      const updated = result.rows[0];
      if (!updated) {
        return null;
      }
      await client.query(
        `
          UPDATE attendant_sessions
          SET revoked_at = COALESCE(revoked_at, NOW())
          WHERE attendant_id = $1
            AND revoked_at IS NULL
            AND ($2::uuid IS NULL OR id <> $2::uuid)
        `,
        [id, keepSessionId],
      );
      return mapAttendant(updated);
    });
  }

  async findCredentialsByEmail(
    email: string,
  ): Promise<AttendantCredentials | null> {
    const result = await this.pool.query<AttendantRow>(
      `
        SELECT id, name, email, password_hash, role, is_active,
               created_at, updated_at
        FROM attendants
        WHERE email = $1
      `,
      [email],
    );
    const row = result.rows[0];
    return row
      ? { ...mapAttendant(row), passwordHash: row.password_hash }
      : null;
  }

  async create(input: CreateAttendantRecord): Promise<Attendant> {
    try {
      const result = await this.pool.query<AttendantRow>(
        `
          INSERT INTO attendants (name, email, password_hash, role)
          VALUES ($1, $2, $3, $4)
          RETURNING id, name, email, password_hash, role, is_active,
                    created_at, updated_at
        `,
        [input.name, input.email, input.passwordHash, input.role],
      );
      const row = result.rows[0];
      if (!row) {
        throw new Error('A criação do funcionário não retornou uma linha');
      }
      return mapAttendant(row);
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new AttendantConflictError(
          'Já existe funcionário com este e-mail',
        );
      }
      throw error;
    }
  }

  async createInitialAdmin(input: CreateAttendantRecord): Promise<Attendant> {
    try {
      return await inTransaction(this.pool, async (client) => {
        await client.query('SELECT pg_advisory_xact_lock($1)', [
          ADMINISTRATION_LOCK_KEY,
        ]);
        const existingAdmin = await client.query<{ exists: boolean }>(
          "SELECT EXISTS (SELECT 1 FROM attendants WHERE role = 'ADMIN') AS exists",
        );
        if (existingAdmin.rows[0]?.exists) {
          throw new AttendantConflictError(
            'Já existe um administrador cadastrado',
          );
        }
        const result = await client.query<AttendantRow>(
          `
            INSERT INTO attendants (name, email, password_hash, role)
            VALUES ($1, $2, $3, 'ADMIN')
            RETURNING id, name, email, password_hash, role, is_active,
                      created_at, updated_at
          `,
          [input.name, input.email, input.passwordHash],
        );
        const row = result.rows[0];
        if (!row) {
          throw new Error('A criação do administrador não retornou uma linha');
        }
        return mapAttendant(row);
      });
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new AttendantConflictError(
          'Já existe funcionário com este e-mail',
        );
      }
      throw error;
    }
  }

  async findAll(): Promise<Attendant[]> {
    const result = await this.pool.query<AttendantRow>(
      `
        SELECT id, name, email, password_hash, role, is_active,
               created_at, updated_at
        FROM attendants
        ORDER BY created_at, id
      `,
    );
    return result.rows.map(mapAttendant);
  }

  async update(
    id: string,
    input: UpdateAttendantRecord,
  ): Promise<Attendant | null> {
    try {
      return await inTransaction(this.pool, async (client) => {
        if (input.isActive === false) {
          await client.query('SELECT pg_advisory_xact_lock($1)', [
            ADMINISTRATION_LOCK_KEY,
          ]);
        }

        const currentResult = await client.query<AttendantRow>(
          `
            SELECT id, name, email, password_hash, role, is_active,
                   created_at, updated_at
            FROM attendants
            WHERE id = $1
            FOR UPDATE
          `,
          [id],
        );
        const current = currentResult.rows[0];
        if (!current) {
          return null;
        }

        if (
          input.isActive === false &&
          current.role === 'ADMIN' &&
          current.is_active
        ) {
          const otherAdmins = await client.query<{ count: string }>(
            `
              SELECT COUNT(*)::text AS count
              FROM attendants
              WHERE role = 'ADMIN' AND is_active = TRUE AND id <> $1
            `,
            [id],
          );
          if (Number(otherAdmins.rows[0]?.count ?? 0) === 0) {
            throw new AttendantConflictError(
              'Não é possível desativar o último administrador ativo',
            );
          }
        }

        const assignments: string[] = [];
        const values: unknown[] = [];
        if (input.name !== undefined) {
          values.push(input.name);
          assignments.push(`name = $${values.length}`);
        }
        if (input.email !== undefined) {
          values.push(input.email);
          assignments.push(`email = $${values.length}`);
        }
        if (input.isActive !== undefined) {
          values.push(input.isActive);
          assignments.push(`is_active = $${values.length}`);
        }
        values.push(id);

        const result = await client.query<AttendantRow>(
          `
            UPDATE attendants
            SET ${assignments.join(', ')}, updated_at = NOW()
            WHERE id = $${values.length}
            RETURNING id, name, email, password_hash, role, is_active,
                      created_at, updated_at
          `,
          values,
        );

        if (input.isActive === false) {
          await client.query(
            `
              UPDATE attendant_sessions
              SET revoked_at = COALESCE(revoked_at, NOW())
              WHERE attendant_id = $1 AND revoked_at IS NULL
            `,
            [id],
          );
        }

        const updated = result.rows[0];
        return updated ? mapAttendant(updated) : null;
      });
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new AttendantConflictError(
          'Já existe funcionário com este e-mail',
        );
      }
      throw error;
    }
  }
}
