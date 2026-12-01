import type { Pool, PoolClient, QueryResultRow } from 'pg';
import {
  TicketConflictError,
  TicketQueueInactiveError,
  TicketQueueNotFoundError,
  TicketUnauthorizedError,
} from './errors.js';
import type { Ticket, TicketRepositoryPort, TicketStatus } from './types.js';

interface TicketRow extends QueryResultRow {
  id: string;
  queue_id: string;
  queue_name: string;
  customer_name: string;
  ticket_number: number;
  service_date: string;
  status: TicketStatus;
  created_at: Date;
  position?: number | string | null;
  meeting_url?: string | null;
  meeting_url_updated_at?: Date | null;
}

function mapTicket(row: TicketRow): Ticket {
  const rawPosition = row.position;
  const position =
    rawPosition === null || rawPosition === undefined
      ? null
      : typeof rawPosition === 'number'
        ? rawPosition
        : Number(rawPosition);

  return {
    id: row.id,
    queueId: row.queue_id,
    queueName: row.queue_name,
    customerName: row.customer_name,
    ticketNumber: row.ticket_number,
    serviceDate:
      typeof row.service_date === 'string'
        ? row.service_date.slice(0, 10)
        : row.service_date,
    status: row.status,
    position,
    createdAt: row.created_at.toISOString(),
    meetingUrl: row.meeting_url ?? null,
    meetingUrlUpdatedAt: row.meeting_url_updated_at?.toISOString() ?? null,
  };
}

async function rollbackAfterFailure(
  client: PoolClient,
  operationError: unknown,
  markReleased: () => void,
): Promise<never> {
  try {
    await client.query('ROLLBACK');
  } catch (rollbackError) {
    const normalizedRollbackError =
      rollbackError instanceof Error
        ? rollbackError
        : new Error(String(rollbackError));
    markReleased();
    client.release(normalizedRollbackError);
    throw new AggregateError(
      [operationError, normalizedRollbackError],
      'Falha na operação e no rollback da transação',
    );
  }

  throw operationError;
}

export class TicketRepository implements TicketRepositoryPort {
  constructor(private readonly pool: Pool) {}

  async create(
    queueId: string,
    customerName: string,
    serviceDate: string,
    tokenHash: string,
  ): Promise<Ticket> {
    const client = await this.pool.connect();
    let clientReleased = false;

    try {
      await client.query('BEGIN');

      // Bloqueia a linha da fila durante toda a geração e inserção do ticket.
      // Isso serializa concorrentes da mesma fila e, junto da unicidade
      // (queue_id, service_date, ticket_number), impede números repetidos.
      const queueResult = await client.query<{
        id: string;
        name: string;
        status: 'ACTIVE' | 'INACTIVE';
      }>(
        `
          SELECT id, name, status
          FROM queues
          WHERE id = $1
          FOR UPDATE
        `,
        [queueId],
      );
      const queue = queueResult.rows[0];

      if (!queue) {
        throw new TicketQueueNotFoundError();
      }
      if (queue.status !== 'ACTIVE') {
        throw new TicketQueueInactiveError();
      }

      const numberResult = await client.query<{ next_number: number }>(
        `
          SELECT COALESCE(MAX(ticket_number), 0) + 1 AS next_number
          FROM tickets
          WHERE queue_id = $1 AND service_date = $2::date
        `,
        [queueId, serviceDate],
      );
      const ticketNumber = numberResult.rows[0]?.next_number ?? 1;

      const insertResult = await client.query<TicketRow>(
        `
          INSERT INTO tickets (
            queue_id,
            customer_name,
            service_date,
            ticket_number,
            status,
            token_hash
          )
          VALUES ($1, $2, $3::date, $4, 'WAITING', $5)
          RETURNING
            id,
            queue_id,
            $6::text AS queue_name,
            customer_name,
            ticket_number,
            service_date,
            status,
            created_at,
            1::integer AS position
        `,
        [
          queueId,
          customerName,
          serviceDate,
          ticketNumber,
          tokenHash,
          queue.name,
        ],
      );

      const ticket = insertResult.rows[0];
      if (!ticket) {
        throw new Error('A criação do ticket não retornou uma linha');
      }

      const positionResult = await client.query<{ position: number }>(
        `
          SELECT COUNT(*)::integer AS position
          FROM tickets
          WHERE queue_id = $1
            AND service_date = $2::date
            AND status = 'WAITING'
            AND ticket_number <= (SELECT ticket_number FROM tickets WHERE id = $3)
        `,
        [queueId, serviceDate, ticket.id],
      );
      ticket.position = positionResult.rows[0]?.position ?? 1;

      await client.query('COMMIT');
      return mapTicket(ticket);
    } catch (error) {
      await rollbackAfterFailure(client, error, () => {
        clientReleased = true;
      });
      throw error;
    } finally {
      if (!clientReleased) {
        clientReleased = true;
        client.release();
      }
    }
  }

  async findByTokenHash(tokenHash: string): Promise<Ticket | null> {
    const result = await this.pool.query<TicketRow>(
      `
        SELECT
          t.id,
          t.queue_id,
          q.name AS queue_name,
          t.customer_name,
          t.ticket_number,
          t.service_date,
          t.status,
          t.created_at,
          CASE
            WHEN t.status IN ('CALLED', 'IN_SERVICE') THEN t.meeting_url
            ELSE NULL
          END AS meeting_url,
          CASE
            WHEN t.status IN ('CALLED', 'IN_SERVICE')
              THEN t.meeting_url_updated_at
            ELSE NULL
          END AS meeting_url_updated_at,
          CASE
            WHEN t.status = 'WAITING' THEN (
              SELECT COUNT(*)::integer
              FROM tickets waiting
              WHERE waiting.queue_id = t.queue_id
                AND waiting.service_date = t.service_date
                AND waiting.status = 'WAITING'
                AND waiting.ticket_number <= t.ticket_number
            )
            ELSE NULL
          END AS position
        FROM tickets t
        JOIN queues q ON q.id = t.queue_id
        WHERE t.token_hash = $1
      `,
      [tokenHash],
    );

    return result.rows[0] ? mapTicket(result.rows[0]) : null;
  }

  async cancelByTokenHash(tokenHash: string): Promise<Ticket | null> {
    const client = await this.pool.connect();
    let clientReleased = false;

    try {
      await client.query('BEGIN');

      const result = await client.query<TicketRow>(
        `
          SELECT
            t.id,
            t.queue_id,
            q.name AS queue_name,
            t.customer_name,
            t.ticket_number,
            t.service_date,
            t.status,
            t.created_at,
            NULL::integer AS position
          FROM tickets t
          JOIN queues q ON q.id = t.queue_id
          WHERE t.token_hash = $1
          FOR UPDATE OF t
        `,
        [tokenHash],
      );
      const ticket = result.rows[0];

      if (!ticket) {
        throw new TicketUnauthorizedError();
      }
      if (ticket.status !== 'WAITING') {
        throw new TicketConflictError();
      }

      await client.query(
        `
          UPDATE tickets
          SET status = 'CANCELLED',
              updated_at = NOW(),
              cancelled_at = NOW()
          WHERE id = $1 AND status = 'WAITING'
        `,
        [ticket.id],
      );

      ticket.status = 'CANCELLED';
      ticket.position = null;
      await client.query('COMMIT');
      return mapTicket(ticket);
    } catch (error) {
      await rollbackAfterFailure(client, error, () => {
        clientReleased = true;
      });
      throw error;
    } finally {
      if (!clientReleased) {
        clientReleased = true;
        client.release();
      }
    }
  }
}
