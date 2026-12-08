import assert from 'node:assert/strict';
import test from 'node:test';
import type { FastifyInstance } from 'fastify';
import type { Pool } from 'pg';
import { buildApp } from '../src/app.js';
import { runMigrations } from '../src/database/migrations.js';
import { createDatabasePool } from '../src/database/pool.js';
import { QueueRepository } from '../src/modules/queues/repository.js';
import { QueueService } from '../src/modules/queues/service.js';
import { TicketRepository } from '../src/modules/tickets/repository.js';
import { TicketService } from '../src/modules/tickets/service.js';
import { createMemoryAdminAuth } from './staff-test-helpers.js';

const testDatabaseUrl = process.env.TEST_DATABASE_URL;

function assertIsTestDatabase(databaseUrl: string): void {
  const databaseName = decodeURIComponent(
    new URL(databaseUrl).pathname.slice(1),
  );
  if (!databaseName.endsWith('_test')) {
    throw new Error(
      'TEST_DATABASE_URL deve apontar para um banco com sufixo _test',
    );
  }
}

interface CreatedTicket {
  id: string;
  ticketNumber: number;
  status: string;
  position: number | null;
  customerName: string;
}

test(
  'integra tickets reais com PostgreSQL, concorrência e tokens privados',
  { skip: !testDatabaseUrl ? 'TEST_DATABASE_URL não configurada' : false },
  async () => {
    assertIsTestDatabase(testDatabaseUrl!);

    let pool: Pool | undefined;
    let app: FastifyInstance | undefined;
    let queueApp: FastifyInstance | undefined;
    let executionError: unknown;
    let executionFailed = false;
    const queueIds: string[] = [];
    const { authService, adminHeaders } = await createMemoryAdminAuth();

    try {
      pool = createDatabasePool(testDatabaseUrl!, 8);
      await runMigrations(pool);

      const suffix = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
      queueApp = buildApp({
        checkDatabase: async () => undefined,
        closeDatabase: async () => undefined,
        queueService: new QueueService(new QueueRepository(pool)),
        authService,
      });

      const activeResponse = await queueApp.inject({
        method: 'POST',
        url: '/queues',
        headers: adminHeaders,
        payload: { name: `Ticket ativa ${suffix}` },
      });
      assert.equal(activeResponse.statusCode, 201);
      const activeQueue = activeResponse.json<{ id: string }>();
      queueIds.push(activeQueue.id);

      const otherResponse = await queueApp.inject({
        method: 'POST',
        url: '/queues',
        headers: adminHeaders,
        payload: { name: `Ticket outra ${suffix}` },
      });
      assert.equal(otherResponse.statusCode, 201);
      const otherQueue = otherResponse.json<{ id: string }>();
      queueIds.push(otherQueue.id);

      const inactiveResponse = await queueApp.inject({
        method: 'POST',
        url: '/queues',
        headers: adminHeaders,
        payload: { name: `Ticket inativa ${suffix}`, status: 'INACTIVE' },
      });
      assert.equal(inactiveResponse.statusCode, 201);
      const inactiveQueue = inactiveResponse.json<{ id: string }>();
      queueIds.push(inactiveQueue.id);

      app = buildApp({
        checkDatabase: async () => undefined,
        closeDatabase: () => pool!.end().then(() => undefined),
        queueService: new QueueService(new QueueRepository(pool)),
        authService,
        ticketService: new TicketService(
          new TicketRepository(pool),
          () => new Date('2026-12-01T15:30:00.000Z'),
        ),
      });

      const testApp = app;
      if (!testApp) {
        throw new Error('Aplicação de teste não inicializada');
      }

      for (const payload of [
        {},
        { customerName: null },
        { customerName: '' },
        { customerName: '   ' },
      ]) {
        const statusCode = (
          await testApp.inject({
            method: 'POST',
            url: `/queues/${activeQueue.id}/tickets`,
            payload,
          })
        ).statusCode;
        assert.equal(statusCode, 400);
      }

      const validResponse = await testApp.inject({
        method: 'POST',
        url: `/queues/${activeQueue.id}/tickets`,
        payload: { customerName: '  Maria Silva  ' },
      });
      assert.equal(validResponse.statusCode, 201);
      const validBody = validResponse.json<{
        ticket: CreatedTicket;
        accessToken: string;
      }>();
      assert.equal(validBody.ticket.customerName, 'Maria Silva');
      assert.equal(validBody.ticket.ticketNumber, 1);

      const privateResponse = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: `Bearer ${validBody.accessToken}` },
      });
      assert.equal(privateResponse.statusCode, 200);
      assert.equal(privateResponse.json().id, validBody.ticket.id);

      const invalidPrivate = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: 'Bearer token-invalido' },
      });
      assert.equal(invalidPrivate.statusCode, 401);

      const inactiveResponseTicket = await testApp.inject({
        method: 'POST',
        url: `/queues/${inactiveQueue.id}/tickets`,
        payload: { customerName: 'Cliente' },
      });
      assert.equal(inactiveResponseTicket.statusCode, 409);

      const missingResponse = await testApp.inject({
        method: 'POST',
        url: '/queues/33333333-3333-4333-8333-333333333333/tickets',
        payload: { customerName: 'Cliente' },
      });
      assert.equal(missingResponse.statusCode, 404);

      const concurrent = await Promise.all(
        Array.from({ length: 12 }, (_, index) =>
          testApp.inject({
            method: 'POST',
            url: `/queues/${activeQueue.id}/tickets`,
            payload: { customerName: `Concorrente ${index + 1}` },
          }),
        ),
      );

      const concurrentTickets = concurrent.map((response) => {
        assert.equal(response.statusCode, 201);
        return response.json<{ ticket: CreatedTicket }>().ticket;
      });
      const concurrentNumbers = concurrentTickets.map(
        (ticket) => ticket.ticketNumber,
      );
      assert.equal(new Set(concurrentNumbers).size, concurrentNumbers.length);
      assert.equal(Math.min(...concurrentNumbers), 2);
      assert.equal(Math.max(...concurrentNumbers), 13);

      const nextDayApp = buildApp({
        checkDatabase: async () => undefined,
        closeDatabase: async () => undefined,
        ticketService: new TicketService(
          new TicketRepository(pool),
          () => new Date('2026-12-02T15:30:00.000Z'),
        ),
      });
      let nextDayExecutionError: unknown;
      let nextDayExecutionFailed = false;
      let nextDayCloseError: unknown;
      let nextDayCloseFailed = false;
      try {
        const nextDayResponse = await nextDayApp.inject({
          method: 'POST',
          url: `/queues/${activeQueue.id}/tickets`,
          payload: { customerName: 'Dia seguinte' },
        });
        assert.equal(nextDayResponse.statusCode, 201);
        assert.equal(
          nextDayResponse.json<{ ticket: CreatedTicket }>().ticket.ticketNumber,
          1,
        );
      } catch (error) {
        nextDayExecutionError = error;
        nextDayExecutionFailed = true;
      } finally {
        try {
          await nextDayApp.close();
        } catch (error) {
          nextDayCloseError = error;
          nextDayCloseFailed = true;
        }
      }
      if (nextDayExecutionFailed && nextDayCloseFailed) {
        throw new AggregateError(
          [nextDayExecutionError, nextDayCloseError],
          'A requisição do próximo dia e o fechamento da aplicação falharam',
          { cause: nextDayExecutionError },
        );
      }
      if (nextDayExecutionFailed) {
        throw nextDayExecutionError;
      }
      if (nextDayCloseFailed) {
        throw nextDayCloseError;
      }

      const otherQueueResponse = await testApp.inject({
        method: 'POST',
        url: `/queues/${otherQueue.id}/tickets`,
        payload: { customerName: 'Outra fila' },
      });
      assert.equal(otherQueueResponse.statusCode, 201);
      assert.equal(
        otherQueueResponse.json<{ ticket: CreatedTicket }>().ticket
          .ticketNumber,
        1,
      );

      const stored = await pool.query<{
        token_hash: string;
      }>('SELECT token_hash FROM tickets WHERE id = $1', [validBody.ticket.id]);
      assert.equal(stored.rows[0]?.token_hash !== validBody.accessToken, true);

      await assert.rejects(
        pool.query('UPDATE tickets SET token_hash = $1 WHERE id = $2', [
          stored.rows[0]?.token_hash,
          concurrentTickets[0]?.id,
        ]),
        (error: unknown) => {
          return (
            typeof error === 'object' &&
            error !== null &&
            'code' in error &&
            error.code === '23505'
          );
        },
      );

      const cancellation = await testApp.inject({
        method: 'POST',
        url: '/tickets/me/cancel',
        headers: { authorization: `Bearer ${validBody.accessToken}` },
      });
      assert.equal(cancellation.statusCode, 200);
      assert.equal(cancellation.json().status, 'CANCELLED');

      const repeatedCancellation = await testApp.inject({
        method: 'POST',
        url: '/tickets/me/cancel',
        headers: { authorization: `Bearer ${validBody.accessToken}` },
      });
      assert.equal(repeatedCancellation.statusCode, 409);

      await pool.query(
        `UPDATE tickets SET status = 'COMPLETED', updated_at = NOW()
         WHERE id = $1`,
        [concurrentTickets[0]?.id],
      );
      const firstConcurrentToken = concurrent[0]?.json<{
        accessToken: string;
      }>().accessToken;
      if (firstConcurrentToken) {
        const completedPrivate = await testApp.inject({
          method: 'GET',
          url: '/tickets/me',
          headers: { authorization: `Bearer ${firstConcurrentToken}` },
        });
        assert.equal(completedPrivate.statusCode, 200);
        assert.equal(completedPrivate.json().position, null);
      }

      const deleteResponse = await testApp.inject({
        method: 'DELETE',
        url: `/queues/${activeQueue.id}`,
        headers: adminHeaders,
      });
      assert.equal(deleteResponse.statusCode, 409);
    } catch (error) {
      executionError = error;
      executionFailed = true;
    }

    const cleanupErrors: unknown[] = [];
    const attemptCleanup = async (
      cleanup: () => Promise<unknown>,
    ): Promise<void> => {
      try {
        await cleanup();
      } catch (error) {
        cleanupErrors.push(error);
      }
    };

    if (queueApp) {
      await attemptCleanup(() => queueApp!.close());
    }
    if (pool && queueIds.length > 0) {
      await attemptCleanup(() =>
        pool!.query('DELETE FROM tickets WHERE queue_id = ANY($1::uuid[])', [
          queueIds,
        ]),
      );
      await attemptCleanup(() =>
        pool!.query('DELETE FROM queues WHERE id = ANY($1::uuid[])', [
          queueIds,
        ]),
      );
    }
    if (app) {
      let appCloseFailed = false;
      try {
        await app.close();
      } catch (error) {
        cleanupErrors.push(error);
        appCloseFailed = true;
      }
      if (appCloseFailed && pool) {
        await attemptCleanup(() => pool!.end());
      }
    } else if (pool) {
      await attemptCleanup(() => pool!.end());
    }

    if (executionFailed && cleanupErrors.length > 0) {
      throw new AggregateError(
        [executionError, ...cleanupErrors],
        'A execução do teste e a limpeza falharam',
        { cause: executionError },
      );
    }
    if (executionFailed) {
      throw executionError;
    }
    if (cleanupErrors.length === 1) {
      throw cleanupErrors[0];
    }
    if (cleanupErrors.length > 1) {
      throw new AggregateError(cleanupErrors, 'Falhas durante a limpeza');
    }
  },
);
