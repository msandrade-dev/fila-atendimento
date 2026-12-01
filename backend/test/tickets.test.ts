import assert from 'node:assert/strict';
import test from 'node:test';
import type { Pool, PoolClient, QueryResult } from 'pg';
import { buildApp } from '../src/app.js';
import {
  TicketConflictError,
  TicketQueueInactiveError,
  TicketQueueNotFoundError,
  TicketUnauthorizedError,
} from '../src/modules/tickets/errors.js';
import {
  generateAccessToken,
  hashAccessToken,
  TicketService,
  getBrasiliaServiceDate,
} from '../src/modules/tickets/service.js';
import type {
  Ticket,
  TicketRepositoryPort,
  TicketStatus,
} from '../src/modules/tickets/types.js';

interface StoredTicket extends Ticket {
  tokenHash: string;
  meetingUrlUpdatedBy: string | null;
}

class InMemoryTicketRepository implements TicketRepositoryPort {
  tickets: StoredTicket[] = [];
  nextNumber = 1;
  queues = new Map([
    [
      '11111111-1111-4111-8111-111111111111',
      { name: 'Recepção', status: 'ACTIVE' as const },
    ],
    [
      '22222222-2222-4222-8222-222222222222',
      { name: 'Financeiro', status: 'INACTIVE' as const },
    ],
  ]);

  async create(
    queueId: string,
    customerName: string,
    serviceDate: string,
    tokenHash: string,
  ): Promise<Ticket> {
    const queue = this.queues.get(queueId);
    if (!queue) throw new TicketQueueNotFoundError();
    if (queue.status !== 'ACTIVE') throw new TicketQueueInactiveError();

    const ticket: StoredTicket = {
      id: `33333333-3333-4333-8333-${String(this.nextNumber).padStart(12, '0')}`,
      queueId,
      queueName: queue.name,
      customerName,
      ticketNumber: this.nextNumber++,
      serviceDate,
      status: 'WAITING',
      position: 1,
      createdAt: '2026-12-01T12:00:00.000Z',
      meetingUrl: null,
      meetingUrlUpdatedAt: null,
      meetingUrlUpdatedBy: null,
      tokenHash,
    };
    this.tickets.push(ticket);
    return this.publicTicket(ticket);
  }

  async findByTokenHash(tokenHash: string): Promise<Ticket | null> {
    const found = this.tickets.find((ticket) => ticket.tokenHash === tokenHash);
    return found ? this.publicTicket(found) : null;
  }

  async cancelByTokenHash(tokenHash: string): Promise<Ticket | null> {
    const found = this.tickets.find((ticket) => ticket.tokenHash === tokenHash);
    if (!found) throw new TicketUnauthorizedError();
    if (found.status !== 'WAITING') throw new TicketConflictError();
    found.status = 'CANCELLED';
    found.position = null;
    return this.publicTicket(found);
  }

  setStatus(ticket: Ticket, status: TicketStatus): void {
    const found = this.tickets.find((current) => current.id === ticket.id);
    if (found) found.status = status;
  }

  setMeetingLink(
    ticketId: string,
    meetingUrl: string,
    updatedAt: string,
    updatedBy: string,
  ): void {
    const found = this.tickets.find((current) => current.id === ticketId);
    if (!found) return;
    found.meetingUrl = meetingUrl;
    found.meetingUrlUpdatedAt = updatedAt;
    found.meetingUrlUpdatedBy = updatedBy;
  }

  private publicTicket(ticket: StoredTicket): Ticket {
    const waiting = this.tickets.filter(
      (current) =>
        current.queueId === ticket.queueId &&
        current.serviceDate === ticket.serviceDate &&
        current.status === 'WAITING',
    );
    const position =
      ticket.status === 'WAITING'
        ? waiting.filter(
            (current) => current.ticketNumber <= ticket.ticketNumber,
          ).length
        : null;
    return {
      id: ticket.id,
      queueId: ticket.queueId,
      queueName: ticket.queueName,
      customerName: ticket.customerName,
      ticketNumber: ticket.ticketNumber,
      serviceDate: ticket.serviceDate,
      status: ticket.status,
      position,
      createdAt: ticket.createdAt,
      meetingUrl:
        ticket.status === 'CALLED' || ticket.status === 'IN_SERVICE'
          ? ticket.meetingUrl
          : null,
      meetingUrlUpdatedAt:
        ticket.status === 'CALLED' || ticket.status === 'IN_SERVICE'
          ? ticket.meetingUrlUpdatedAt
          : null,
    };
  }
}

function createTicketApp(repository = new InMemoryTicketRepository()) {
  const app = buildApp({
    checkDatabase: async () => undefined,
    ticketService: new TicketService(
      repository,
      () => new Date('2026-12-01T15:30:00.000Z'),
    ),
  });
  return { app, repository };
}

test('gera token seguro e persiste apenas o hash', async () => {
  const token = generateAccessToken();
  assert.equal(token.length >= 43, true);
  assert.notEqual(hashAccessToken(token), token);
  assert.equal(hashAccessToken(token).length, 64);
});

test('determina a data de atendimento pelo fuso de Brasília', () => {
  assert.equal(
    getBrasiliaServiceDate(new Date('2026-12-02T02:30:00.000Z')),
    '2026-12-01',
  );
  assert.equal(
    getBrasiliaServiceDate(new Date('2026-12-01T12:30:00.000Z')),
    '2026-12-01',
  );
});

test('cria ticket válido e normaliza o nome do cliente', async () => {
  const { app } = createTicketApp();
  const response = await app.inject({
    method: 'POST',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    payload: { customerName: '  Maria Silva  ' },
  });

  assert.equal(response.statusCode, 201);
  const body = response.json<{ ticket: Ticket; accessToken: string }>();
  assert.equal(body.ticket.customerName, 'Maria Silva');
  assert.equal(body.ticket.ticketNumber, 1);
  assert.equal(body.ticket.position, 1);
  assert.equal(body.ticket.serviceDate, '2026-12-01');
  assert.equal(typeof body.accessToken, 'string');
  assert.equal('tokenHash' in body.ticket, false);
  await app.close();
});

test('rejeita nome ausente, nulo, vazio e composto por espaços', async () => {
  const { app } = createTicketApp();
  const cases = [
    { payload: {}, code: 'VALIDATION_ERROR' },
    { payload: { customerName: null }, code: 'VALIDATION_ERROR' },
    { payload: { customerName: '' }, code: 'VALIDATION_ERROR' },
    { payload: { customerName: '   ' }, code: 'VALIDATION_ERROR' },
    { payload: { customerName: 123 }, code: 'VALIDATION_ERROR' },
  ];

  for (const currentCase of cases) {
    const response = await app.inject({
      method: 'POST',
      url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
      payload: currentCase.payload,
    });
    assert.equal(response.statusCode, 400);
    assert.equal(response.json().error.code, currentCase.code);
  }
  await app.close();
});

test('rejeita UUID inválido, fila inexistente e fila inativa', async () => {
  const { app } = createTicketApp();

  let response = await app.inject({
    method: 'POST',
    url: '/queues/not-a-uuid/tickets',
    payload: { customerName: 'Maria' },
  });
  assert.equal(response.statusCode, 400);

  response = await app.inject({
    method: 'POST',
    url: '/queues/33333333-3333-4333-8333-333333333333/tickets',
    payload: { customerName: 'Maria' },
  });
  assert.equal(response.statusCode, 404);

  response = await app.inject({
    method: 'POST',
    url: '/queues/22222222-2222-4222-8222-222222222222/tickets',
    payload: { customerName: 'Maria' },
  });
  assert.equal(response.statusCode, 409);
  await app.close();
});

test('consulta privadamente pelo token e rejeita token ausente ou incorreto', async () => {
  const { app, repository } = createTicketApp();
  const createResponse = await app.inject({
    method: 'POST',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    payload: { customerName: 'Maria' },
  });
  const { ticket, accessToken } = createResponse.json<{
    ticket: Ticket;
    accessToken: string;
  }>();

  let response = await app.inject({ method: 'GET', url: '/tickets/me' });
  assert.equal(response.statusCode, 401);

  response = await app.inject({
    method: 'GET',
    url: '/tickets/me',
    headers: { authorization: 'Bearer token-incorreto' },
  });
  assert.equal(response.statusCode, 401);

  response = await app.inject({
    method: 'GET',
    url: '/tickets/me',
    headers: { authorization: `Bearer ${accessToken}` },
  });
  assert.equal(response.statusCode, 200);
  assert.equal(response.json().id, ticket.id);
  assert.equal(response.json().meetingUrl, null);
  assert.equal(response.json().meetingUrlUpdatedAt, null);

  repository.setMeetingLink(
    ticket.id,
    'https://meet.google.com/abc-defg-hij',
    '2026-12-01T12:30:00.000Z',
    'attendant-1',
  );
  repository.setStatus(ticket, 'CALLED');
  response = await app.inject({
    method: 'GET',
    url: '/tickets/me',
    headers: { authorization: `Bearer ${accessToken}` },
  });
  assert.equal(
    response.json().meetingUrl,
    'https://meet.google.com/abc-defg-hij',
  );
  assert.equal(response.json().meetingUrlUpdatedAt, '2026-12-01T12:30:00.000Z');
  assert.equal('meetingUrlUpdatedBy' in response.json(), false);

  repository.setStatus(ticket, 'IN_SERVICE');
  response = await app.inject({
    method: 'GET',
    url: '/tickets/me',
    headers: { authorization: `Bearer ${accessToken}` },
  });
  assert.equal(
    response.json().meetingUrl,
    'https://meet.google.com/abc-defg-hij',
  );

  for (const status of [
    'WAITING',
    'COMPLETED',
    'CANCELLED',
    'NO_SHOW',
  ] as const) {
    repository.setStatus(ticket, status);
    response = await app.inject({
      method: 'GET',
      url: '/tickets/me',
      headers: { authorization: `Bearer ${accessToken}` },
    });
    assert.equal(response.json().meetingUrl, null);
    assert.equal(response.json().meetingUrlUpdatedAt, null);
  }
  await app.close();
});

test('calcula posição dinâmica e retorna null fora de WAITING', async () => {
  const { app, repository } = createTicketApp();
  const first = await repository.create(
    '11111111-1111-4111-8111-111111111111',
    'Ana',
    '2026-12-01',
    'hash-1',
  );
  const second = await repository.create(
    '11111111-1111-4111-8111-111111111111',
    'Bruno',
    '2026-12-01',
    'hash-2',
  );
  assert.equal(first.position, 1);
  assert.equal(second.position, 2);

  const third = await repository.create(
    '11111111-1111-4111-8111-111111111111',
    'Carla',
    '2026-12-01',
    'hash-3',
  );
  assert.equal(third.position, 3);

  repository.setStatus(second, 'COMPLETED');
  const completed = await repository.findByTokenHash('hash-2');
  const thirdAfterCompletion = await repository.findByTokenHash('hash-3');
  assert.equal(completed?.position, null);
  assert.equal(thirdAfterCompletion?.position, 2);
  assert.equal(first.position, 1);
  await app.close();
});

test('permite cancelar WAITING e impede novo cancelamento', async () => {
  const { app } = createTicketApp();
  const createResponse = await app.inject({
    method: 'POST',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    payload: { customerName: 'Maria' },
  });
  const { accessToken } = createResponse.json<{ accessToken: string }>();

  let response = await app.inject({
    method: 'POST',
    url: '/tickets/me/cancel',
    headers: { authorization: `Bearer ${accessToken}` },
  });
  assert.equal(response.statusCode, 200);
  assert.equal(response.json().status, 'CANCELLED');
  assert.equal(response.json().position, null);

  response = await app.inject({
    method: 'POST',
    url: '/tickets/me/cancel',
    headers: { authorization: `Bearer ${accessToken}` },
  });
  assert.equal(response.statusCode, 409);
  await app.close();
});

class FakeTransactionClient {
  releaseCalls = 0;
  releaseErrors: (Error | undefined)[] = [];
  failRollback = false;
  queueStatus: 'ACTIVE' | 'INACTIVE' = 'ACTIVE';

  async query(query: string): Promise<QueryResult<Record<string, unknown>>> {
    if (query.includes('ROLLBACK') && this.failRollback) {
      throw new Error('falha no rollback');
    }
    if (query.includes('FROM queues') && query.includes('FOR UPDATE')) {
      return this.result([
        {
          id: '11111111-1111-4111-8111-111111111111',
          name: 'Recepção',
          status: this.queueStatus,
        },
      ]);
    }
    if (query.includes('FROM tickets t') && query.includes('FOR UPDATE OF t')) {
      return this.result([]);
    }
    return this.result([]);
  }

  release(error?: Error): void {
    this.releaseCalls += 1;
    this.releaseErrors.push(error);
  }

  private result(
    rows: Record<string, unknown>[],
  ): QueryResult<Record<string, unknown>> {
    return {
      command: 'SELECT',
      rowCount: rows.length,
      oid: 0,
      rows,
      fields: [],
    };
  }
}

function fakeTicketPool(client: FakeTransactionClient): Pool {
  return {
    connect: async () => client as unknown as PoolClient,
  } as unknown as Pool;
}

test('preserva o erro original da criação quando o rollback funciona', async () => {
  const client = new FakeTransactionClient();
  client.queueStatus = 'INACTIVE';
  const repository = await import('../src/modules/tickets/repository.js');
  const ticketRepository = new repository.TicketRepository(
    fakeTicketPool(client),
  );

  await assert.rejects(
    ticketRepository.create(
      '11111111-1111-4111-8111-111111111111',
      'Maria',
      '2026-12-01',
      'hash',
    ),
    TicketQueueInactiveError,
  );
  assert.equal(client.releaseCalls, 1);
  assert.equal(client.releaseErrors[0], undefined);
});

test('descarta a conexão e agrega os erros quando o rollback da criação falha', async () => {
  const client = new FakeTransactionClient();
  client.queueStatus = 'INACTIVE';
  client.failRollback = true;
  const repository = await import('../src/modules/tickets/repository.js');
  const ticketRepository = new repository.TicketRepository(
    fakeTicketPool(client),
  );

  await assert.rejects(
    ticketRepository.create(
      '11111111-1111-4111-8111-111111111111',
      'Maria',
      '2026-12-01',
      'hash',
    ),
    (error: unknown) => {
      assert.equal(error instanceof AggregateError, true);
      assert.equal((error as AggregateError).errors.length, 2);
      return true;
    },
  );
  assert.equal(client.releaseCalls, 1);
  assert.equal(client.releaseErrors[0]?.message, 'falha no rollback');
});

test('preserva o erro original do cancelamento quando o rollback funciona', async () => {
  const client = new FakeTransactionClient();
  const repository = await import('../src/modules/tickets/repository.js');
  const ticketRepository = new repository.TicketRepository(
    fakeTicketPool(client),
  );

  await assert.rejects(
    ticketRepository.cancelByTokenHash('hash'),
    TicketUnauthorizedError,
  );
  assert.equal(client.releaseCalls, 1);
  assert.equal(client.releaseErrors[0], undefined);
});

test('descarta a conexão e agrega os erros quando o rollback do cancelamento falha', async () => {
  const client = new FakeTransactionClient();
  client.failRollback = true;
  const repository = await import('../src/modules/tickets/repository.js');
  const ticketRepository = new repository.TicketRepository(
    fakeTicketPool(client),
  );

  await assert.rejects(
    ticketRepository.cancelByTokenHash('hash'),
    (error: unknown) => {
      assert.equal(error instanceof AggregateError, true);
      assert.equal((error as AggregateError).errors.length, 2);
      return true;
    },
  );
  assert.equal(client.releaseCalls, 1);
  assert.equal(client.releaseErrors[0]?.message, 'falha no rollback');
});

test('diferencia VALIDATION_ERROR de BAD_REQUEST', async () => {
  const { app } = createTicketApp();

  const invalidJson = await app.inject({
    method: 'POST',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    headers: { 'content-type': 'application/json' },
    payload: '{"customerName":',
  });
  assert.equal(invalidJson.statusCode, 400);
  assert.equal(invalidJson.json().error.code, 'BAD_REQUEST');

  const invalidBody = await app.inject({
    method: 'POST',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    payload: { customerName: '' },
  });
  assert.equal(invalidBody.statusCode, 400);
  assert.equal(invalidBody.json().error.code, 'VALIDATION_ERROR');

  await app.close();
});
