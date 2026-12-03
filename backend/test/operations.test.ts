import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../src/app.js';
import { AuthService } from '../src/modules/auth/service.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import {
  OperationConflictError,
  OperationQueueInactiveError,
  OperationQueueNotFoundError,
  OperationTicketNotFoundError,
} from '../src/modules/operations/errors.js';
import { QueueOperationsService } from '../src/modules/operations/service.js';
import type {
  MeetingLinkAudit,
  OperationalTicket,
  QueueOperationsRepositoryPort,
} from '../src/modules/operations/types.js';
import type { TicketStatus } from '../src/modules/tickets/types.js';
import {
  MemoryAttendantRepository,
  MemoryAuthSessionRepository,
} from './staff-test-helpers.js';

const queueId = '11111111-1111-4111-8111-111111111111';
const missingQueueId = '22222222-2222-4222-8222-222222222222';
const firstTicketId = '33333333-3333-4333-8333-333333333333';
const secondTicketId = '44444444-4444-4444-8444-444444444444';
const attendantPassword = 'senha forte de teste 2026';

function makeTicket(id: string, ticketNumber: number): OperationalTicket {
  return {
    id,
    queueId,
    customerName: `Cliente ${ticketNumber}`,
    ticketNumber,
    serviceDate: '2026-12-01',
    status: 'WAITING',
    createdAt: `2026-12-01T10:0${ticketNumber}:00.000Z`,
    calledAt: null,
    startedAt: null,
    completedAt: null,
    noShowAt: null,
    calledByAttendantId: null,
    startedByAttendantId: null,
    completedByAttendantId: null,
    noShowByAttendantId: null,
    meetingUrl: null,
    meetingUrlUpdatedAt: null,
  };
}

class MemoryOperationsRepository implements QueueOperationsRepositoryPort {
  readonly queues = new Map([
    [queueId, 'ACTIVE' as const],
    [missingQueueId, 'INACTIVE' as const],
  ]);
  readonly tickets = [
    makeTicket(firstTicketId, 1),
    makeTicket(secondTicketId, 2),
  ];
  readonly meetingLinks = new Map<string, MeetingLinkAudit>();
  private meetingLinkUpdateCount = 0;

  async findQueueTickets(
    requestedQueueId: string,
    serviceDate: string,
  ): Promise<OperationalTicket[]> {
    if (!this.queues.has(requestedQueueId)) {
      throw new OperationQueueNotFoundError();
    }
    return this.tickets
      .filter(
        (ticket) =>
          ticket.queueId === requestedQueueId &&
          ticket.serviceDate === serviceDate,
      )
      .sort((first, second) => first.ticketNumber - second.ticketNumber);
  }

  async callNext(
    requestedQueueId: string,
    serviceDate: string,
    attendantId: string,
  ): Promise<OperationalTicket | null> {
    const status = this.queues.get(requestedQueueId);
    if (status === undefined) throw new OperationQueueNotFoundError();
    if (status !== 'ACTIVE') throw new OperationQueueInactiveError();
    if (
      this.tickets.some(
        (ticket) =>
          ticket.queueId === requestedQueueId &&
          ticket.serviceDate === serviceDate &&
          ['CALLED', 'IN_SERVICE'].includes(ticket.status),
      )
    ) {
      throw new OperationConflictError('Fila já possui atendimento ativo');
    }
    const next = this.tickets
      .filter(
        (ticket) =>
          ticket.queueId === requestedQueueId &&
          ticket.serviceDate === serviceDate &&
          ticket.status === 'WAITING',
      )
      .sort((first, second) => first.ticketNumber - second.ticketNumber)[0];
    if (!next) return null;
    next.status = 'CALLED';
    next.calledByAttendantId = attendantId;
    next.calledAt = new Date('2026-12-01T12:00:00.000Z').toISOString();
    return next;
  }

  async start(ticketId: string, attendantId: string) {
    return this.transition(ticketId, 'CALLED', 'IN_SERVICE', (ticket) => {
      ticket.startedByAttendantId = attendantId;
      ticket.startedAt = new Date('2026-12-01T12:01:00.000Z').toISOString();
    });
  }

  async complete(ticketId: string, attendantId: string) {
    return this.transition(ticketId, 'IN_SERVICE', 'COMPLETED', (ticket) => {
      ticket.completedByAttendantId = attendantId;
      ticket.completedAt = new Date('2026-12-01T12:02:00.000Z').toISOString();
    });
  }

  async noShow(ticketId: string, attendantId: string) {
    return this.transition(ticketId, 'CALLED', 'NO_SHOW', (ticket) => {
      ticket.noShowByAttendantId = attendantId;
      ticket.noShowAt = new Date('2026-12-01T12:02:00.000Z').toISOString();
    });
  }

  async updateMeetingLink(
    ticketId: string,
    meetingUrl: string,
    attendantId: string,
  ): Promise<MeetingLinkAudit> {
    const ticket = this.tickets.find((candidate) => candidate.id === ticketId);
    if (!ticket) throw new OperationTicketNotFoundError();
    if (ticket.status !== 'CALLED' && ticket.status !== 'IN_SERVICE') {
      throw new OperationConflictError();
    }
    const audit: MeetingLinkAudit = {
      ticketId,
      meetingUrl,
      meetingUrlUpdatedAt: new Date(
        Date.parse('2026-12-01T12:30:00.000Z') + this.meetingLinkUpdateCount++,
      ).toISOString(),
      meetingUrlUpdatedBy: attendantId,
    };
    this.meetingLinks.set(ticketId, audit);
    return audit;
  }

  setTicketStatus(ticketId: string, status: TicketStatus): void {
    const ticket = this.tickets.find((candidate) => candidate.id === ticketId);
    if (ticket) ticket.status = status;
  }

  private transition(
    ticketId: string,
    expected: TicketStatus,
    next: TicketStatus,
    record: (ticket: OperationalTicket) => void,
  ): OperationalTicket {
    const ticket = this.tickets.find((candidate) => candidate.id === ticketId);
    if (!ticket) throw new OperationTicketNotFoundError();
    if (ticket.status !== expected) throw new OperationConflictError();
    ticket.status = next;
    record(ticket);
    return ticket;
  }
}

test('atendente consulta FIFO, chama, inicia, conclui e registra ausência', async () => {
  const attendants = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(attendants);
  const authService = new AuthService(attendants, sessions);
  const attendantService = new AttendantService(attendants);
  const attendant = await attendantService.create({
    name: 'Atendente',
    email: 'attendant@example.com',
    password: attendantPassword,
    role: 'ATTENDANT',
  });
  const login = await authService.login(
    'attendant@example.com',
    attendantPassword,
  );
  const repository = new MemoryOperationsRepository();
  const operations = new QueueOperationsService(
    repository,
    () => new Date('2026-12-01T15:00:00.000Z'),
  );
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService,
    queueOperationsService: operations,
  });
  const headers = { authorization: `Bearer ${login.token}` };

  const anonymous = await app.inject({
    method: 'POST',
    url: `/queues/${queueId}/call-next`,
  });
  assert.equal(anonymous.statusCode, 401);

  const clientToken = await app.inject({
    method: 'GET',
    url: `/queues/${queueId}/tickets`,
    headers: { authorization: 'Bearer token-de-cliente' },
  });
  assert.equal(clientToken.statusCode, 401);
  const clientTokenMeetingLink = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers: { authorization: 'Bearer token-de-cliente' },
    payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
  });
  assert.equal(clientTokenMeetingLink.statusCode, 401);

  const listed = await app.inject({
    method: 'GET',
    url: `/queues/${queueId}/tickets`,
    headers,
  });
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(
    listed.json<Array<{ id: string }>>().map((ticket) => ticket.id),
    [firstTicketId, secondTicketId],
  );
  assert.equal(JSON.stringify(listed.json()).includes('token'), false);

  const called = await app.inject({
    method: 'POST',
    url: `/queues/${queueId}/call-next`,
    headers,
    payload: { attendantId: '00000000-0000-4000-8000-999999999999' },
  });
  assert.equal(called.statusCode, 200);
  const firstTicket = called.json<{ ticket: OperationalTicket }>().ticket;
  assert.equal(firstTicket.id, firstTicketId);
  assert.equal(firstTicket.calledByAttendantId, attendant.id);

  const invalidUrls: unknown[] = [
    'http://meet.google.com/abc-defg-hij',
    'https://google.com/',
    'https://meet.google.com.example.com/abc-defg-hij',
    'https://meet-google.com/abc-defg-hij',
    'https://user:pass@meet.google.com/abc-defg-hij',
    'https://meet.google.com:invalid/abc-defg-hij',
    'not a URL',
    '',
    null,
    42,
    undefined,
  ];
  for (const meetingUrl of invalidUrls) {
    const invalidLink = await app.inject({
      method: 'PUT',
      url: `/tickets/${firstTicketId}/meeting-link`,
      headers,
      payload: meetingUrl === undefined ? {} : { meetingUrl },
    });
    assert.equal(invalidLink.statusCode, 400);
  }

  const firstMeetingUrl = 'https://meet.google.com/abc-defg-hij?authuser=0';
  const firstMeetingLink = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers,
    payload: { meetingUrl: firstMeetingUrl },
  });
  assert.equal(firstMeetingLink.statusCode, 200);
  assert.equal(firstMeetingLink.json().meetingUrl, firstMeetingUrl);
  assert.equal(firstMeetingLink.json().meetingUrlUpdatedBy, attendant.id);
  assert.equal(typeof firstMeetingLink.json().meetingUrlUpdatedAt, 'string');

  const spoofedAuthor = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers,
    payload: {
      meetingUrl: 'https://meet.google.com/abc-defg-hij',
      attendantId: '00000000-0000-4000-8000-999999999999',
    },
  });
  assert.equal(spoofedAuthor.statusCode, 400);

  const completeBeforeStart = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/complete`,
    headers,
  });
  assert.equal(completeBeforeStart.statusCode, 409);

  const secondCall = await app.inject({
    method: 'POST',
    url: `/queues/${queueId}/call-next`,
    headers,
  });
  assert.equal(secondCall.statusCode, 409);

  const started = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/start`,
    headers,
  });
  assert.equal(started.statusCode, 200);
  assert.equal(started.json().status, 'IN_SERVICE');
  assert.equal(started.json().startedByAttendantId, attendant.id);

  const replacementUrl = 'https://meet.google.com/new-room';
  const replacement = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers,
    payload: { meetingUrl: replacementUrl },
  });
  assert.equal(replacement.statusCode, 200);
  assert.equal(replacement.json().meetingUrl, replacementUrl);
  assert.equal(replacement.json().meetingUrlUpdatedBy, attendant.id);
  assert.notEqual(
    replacement.json().meetingUrlUpdatedAt,
    firstMeetingLink.json().meetingUrlUpdatedAt,
  );
  const rootMeetingUrl = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers,
    payload: { meetingUrl: 'https://meet.google.com' },
  });
  assert.equal(rootMeetingUrl.statusCode, 200);
  assert.equal(rootMeetingUrl.json().meetingUrl, 'https://meet.google.com/');

  const noShowDuringService = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/no-show`,
    headers,
  });
  assert.equal(noShowDuringService.statusCode, 409);

  const repeatedStart = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/start`,
    headers,
  });
  assert.equal(repeatedStart.statusCode, 409);

  const completed = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/complete`,
    headers,
  });
  assert.equal(completed.statusCode, 200);
  assert.equal(completed.json().status, 'COMPLETED');
  assert.equal(completed.json().completedByAttendantId, attendant.id);

  const repeatedComplete = await app.inject({
    method: 'POST',
    url: `/tickets/${firstTicketId}/complete`,
    headers,
  });
  assert.equal(repeatedComplete.statusCode, 409);

  const calledSecond = await app.inject({
    method: 'POST',
    url: `/queues/${queueId}/call-next`,
    headers,
  });
  assert.equal(calledSecond.json().ticket.id, secondTicketId);
  const noShow = await app.inject({
    method: 'POST',
    url: `/tickets/${secondTicketId}/no-show`,
    headers,
  });
  assert.equal(noShow.statusCode, 200);
  assert.equal(noShow.json().status, 'NO_SHOW');
  assert.equal(noShow.json().noShowByAttendantId, attendant.id);
  const repeatedNoShow = await app.inject({
    method: 'POST',
    url: `/tickets/${secondTicketId}/no-show`,
    headers,
  });
  assert.equal(repeatedNoShow.statusCode, 409);

  const empty = await app.inject({
    method: 'POST',
    url: `/queues/${queueId}/call-next`,
    headers,
  });
  assert.equal(empty.statusCode, 200);
  assert.deepEqual(empty.json(), { ticket: null });

  const absentLink = await app.inject({
    method: 'PUT',
    url: '/tickets/55555555-5555-4555-8555-555555555555/meeting-link',
    headers,
    payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
  });
  assert.equal(absentLink.statusCode, 404);
  await app.close();
});

test('link só pode ser atualizado em CALLED ou IN_SERVICE', async () => {
  const repository = new MemoryOperationsRepository();
  const service = new QueueOperationsService(repository);
  const meetingUrl = 'https://meet.google.com/abc-defg-hij';

  for (const status of [
    'WAITING',
    'COMPLETED',
    'CANCELLED',
    'NO_SHOW',
  ] as const) {
    repository.setTicketStatus(firstTicketId, status);
    await assert.rejects(
      service.updateMeetingLink(firstTicketId, meetingUrl, 'attendant-id'),
      OperationConflictError,
    );
  }

  repository.setTicketStatus(firstTicketId, 'CALLED');
  assert.equal(
    (await service.updateMeetingLink(firstTicketId, meetingUrl, 'attendant-id'))
      .meetingUrl,
    meetingUrl,
  );
  repository.setTicketStatus(firstTicketId, 'IN_SERVICE');
  assert.equal(
    (await service.updateMeetingLink(firstTicketId, meetingUrl, 'attendant-id'))
      .meetingUrl,
    meetingUrl,
  );
});

test('ADMIN autenticado também pode atualizar link e recebe autoria própria', async () => {
  const attendants = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(attendants);
  const authService = new AuthService(attendants, sessions);
  const attendantService = new AttendantService(attendants);
  const admin = await attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: attendantPassword,
  });
  const login = await authService.login('admin@example.com', attendantPassword);
  const repository = new MemoryOperationsRepository();
  repository.setTicketStatus(firstTicketId, 'CALLED');
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService,
    queueOperationsService: new QueueOperationsService(repository),
  });

  const response = await app.inject({
    method: 'PUT',
    url: `/tickets/${firstTicketId}/meeting-link`,
    headers: { authorization: `Bearer ${login.token}` },
    payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
  });
  assert.equal(response.statusCode, 200);
  assert.equal(response.json().meetingUrlUpdatedBy, admin.id);
  await app.close();
});

test('retorna erros coerentes para fila inativa, fila ausente e ticket ausente', async () => {
  const attendants = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(attendants);
  const authService = new AuthService(attendants, sessions);
  const attendantService = new AttendantService(attendants);
  await attendantService.create({
    name: 'Atendente',
    email: 'attendant@example.com',
    password: attendantPassword,
    role: 'ATTENDANT',
  });
  const login = await authService.login(
    'attendant@example.com',
    attendantPassword,
  );
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService,
    queueOperationsService: new QueueOperationsService(
      new MemoryOperationsRepository(),
    ),
  });
  const headers = { authorization: `Bearer ${login.token}` };

  const inactive = await app.inject({
    method: 'POST',
    url: `/queues/${missingQueueId}/call-next`,
    headers,
  });
  assert.equal(inactive.statusCode, 409);
  const absentQueue = await app.inject({
    method: 'GET',
    url: '/queues/33333333-3333-4333-8333-333333333333/tickets',
    headers,
  });
  assert.equal(absentQueue.statusCode, 404);
  const absentTicket = await app.inject({
    method: 'POST',
    url: '/tickets/55555555-5555-4555-8555-555555555555/start',
    headers,
  });
  assert.equal(absentTicket.statusCode, 404);
  await app.close();
});
