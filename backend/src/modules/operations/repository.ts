import type { Pool, PoolClient, QueryResultRow } from 'pg';
import {
  OperationConflictError,
  OperationQueueInactiveError,
  OperationQueueNotFoundError,
  OperationTicketNotFoundError,
} from './errors.js';
import type {
  OperationalTicket,
  QueueOperationsRepositoryPort,
} from './types.js';
import type { TicketStatus } from '../tickets/types.js';

interface OperationalTicketRow extends QueryResultRow {
  id: string;
  queue_id: string;
  customer_name: string;
  ticket_number: number;
  service_date: string | Date;
  status: TicketStatus;
  created_at: Date;
  called_at: Date | null;
  started_at: Date | null;
  completed_at: Date | null;
  no_show_at: Date | null;
  called_by_attendant_id: string | null;
  started_by_attendant_id: string | null;
  completed_by_attendant_id: string | null;
  no_show_by_attendant_id: string | null;
}

function isoOrNull(value: Date | null): string | null {
  return value?.toISOString() ?? null;
}

function mapOperationalTicket(row: OperationalTicketRow): OperationalTicket {
  return {
    id: row.id,
    queueId: row.queue_id,
    customerName: row.customer_name,
    ticketNumber: row.ticket_number,
    serviceDate:
      typeof row.service_date === 'string'
        ? row.service_date.slice(0, 10)
        : row.service_date.toISOString().slice(0, 10),
    status: row.status,
    createdAt: row.created_at.toISOString(),
    calledAt: isoOrNull(row.called_at),
    startedAt: isoOrNull(row.started_at),
    completedAt: isoOrNull(row.completed_at),
    noShowAt: isoOrNull(row.no_show_at),
    calledByAttendantId: row.called_by_attendant_id,
    startedByAttendantId: row.started_by_attendant_id,
    completedByAttendantId: row.completed_by_attendant_id,
    noShowByAttendantId: row.no_show_by_attendant_id,
  };
}

const ticketReturning = `
  id, queue_id, customer_name, ticket_number, service_date, status, created_at,
  called_at, started_at, completed_at, no_show_at,
  called_by_attendant_id, started_by_attendant_id,
  completed_by_attendant_id, no_show_by_attendant_id
`;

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

function isUniqueViolation(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    error.code === '23505'
  );
}

export class QueueOperationsRepository implements QueueOperationsRepositoryPort {
  constructor(private readonly pool: Pool) {}

  async findQueueTickets(
    queueId: string,
    serviceDate: string,
  ): Promise<OperationalTicket[]> {
    const queueResult = await this.pool.query<{ id: string }>(
      'SELECT id FROM queues WHERE id = $1',
      [queueId],
    );
    if (!queueResult.rows[0]) {
      throw new OperationQueueNotFoundError();
    }
    const result = await this.pool.query<OperationalTicketRow>(
      `
        SELECT ${ticketReturning}
        FROM tickets
        WHERE queue_id = $1 AND service_date = $2::date
        ORDER BY ticket_number, id
      `,
      [queueId, serviceDate],
    );
    return result.rows.map(mapOperationalTicket);
  }

  async callNext(
    queueId: string,
    serviceDate: string,
    attendantId: string,
  ): Promise<OperationalTicket | null> {
    try {
      return await inTransaction(this.pool, async (client) => {
        const queueResult = await client.query<{
          id: string;
          status: 'ACTIVE' | 'INACTIVE';
        }>('SELECT id, status FROM queues WHERE id = $1 FOR UPDATE', [queueId]);
        const queue = queueResult.rows[0];
        if (!queue) {
          throw new OperationQueueNotFoundError();
        }
        if (queue.status !== 'ACTIVE') {
          throw new OperationQueueInactiveError();
        }

        const activeResult = await client.query<{ id: string }>(
          `
            SELECT id FROM tickets
            WHERE queue_id = $1 AND service_date = $2::date
              AND status IN ('CALLED', 'IN_SERVICE')
            LIMIT 1
          `,
          [queueId, serviceDate],
        );
        if (activeResult.rows[0]) {
          throw new OperationConflictError(
            'Já existe um ticket chamado ou em atendimento nesta fila',
          );
        }

        const waitingResult = await client.query<{ id: string }>(
          `
            SELECT id FROM tickets
            WHERE queue_id = $1 AND service_date = $2::date
              AND status = 'WAITING'
            ORDER BY ticket_number, id
            LIMIT 1
            FOR UPDATE
          `,
          [queueId, serviceDate],
        );
        const waiting = waitingResult.rows[0];
        if (!waiting) {
          return null;
        }

        const result = await client.query<OperationalTicketRow>(
          `
            UPDATE tickets
            SET status = 'CALLED',
                called_by_attendant_id = $2,
                called_at = NOW(),
                updated_at = NOW()
            WHERE id = $1 AND status = 'WAITING'
            RETURNING ${ticketReturning}
          `,
          [waiting.id, attendantId],
        );
        const ticket = result.rows[0];
        if (!ticket) {
          throw new OperationConflictError();
        }
        return mapOperationalTicket(ticket);
      });
    } catch (error) {
      if (isUniqueViolation(error)) {
        throw new OperationConflictError(
          'Já existe um ticket chamado ou em atendimento nesta fila',
        );
      }
      throw error;
    }
  }

  start(ticketId: string, attendantId: string): Promise<OperationalTicket> {
    return this.transition(
      ticketId,
      attendantId,
      'CALLED',
      `status = 'IN_SERVICE', started_by_attendant_id = $2,
       started_at = NOW(), updated_at = NOW()`,
    );
  }

  complete(ticketId: string, attendantId: string): Promise<OperationalTicket> {
    return this.transition(
      ticketId,
      attendantId,
      'IN_SERVICE',
      `status = 'COMPLETED', completed_by_attendant_id = $2,
       completed_at = NOW(), updated_at = NOW()`,
    );
  }

  noShow(ticketId: string, attendantId: string): Promise<OperationalTicket> {
    return this.transition(
      ticketId,
      attendantId,
      'CALLED',
      `status = 'NO_SHOW', no_show_by_attendant_id = $2,
       no_show_at = NOW(), updated_at = NOW()`,
    );
  }

  private async transition(
    ticketId: string,
    attendantId: string,
    expectedStatus: 'CALLED' | 'IN_SERVICE',
    assignments: string,
  ): Promise<OperationalTicket> {
    return inTransaction(this.pool, async (client) => {
      const currentResult = await client.query<{ status: TicketStatus }>(
        'SELECT status FROM tickets WHERE id = $1 FOR UPDATE',
        [ticketId],
      );
      const current = currentResult.rows[0];
      if (!current) {
        throw new OperationTicketNotFoundError();
      }
      if (current.status !== expectedStatus) {
        throw new OperationConflictError();
      }

      const result = await client.query<OperationalTicketRow>(
        `
          UPDATE tickets
          SET ${assignments}
          WHERE id = $1 AND status = $3
          RETURNING ${ticketReturning}
        `,
        [ticketId, attendantId, expectedStatus],
      );
      const ticket = result.rows[0];
      if (!ticket) {
        throw new OperationConflictError();
      }
      return mapOperationalTicket(ticket);
    });
  }
}
