import assert from 'node:assert/strict';
import test from 'node:test';
import type { FastifyInstance } from 'fastify';
import type { Pool } from 'pg';
import { buildApp } from '../src/app.js';
import { runMigrations } from '../src/database/migrations.js';
import { createDatabasePool } from '../src/database/pool.js';
import { AuthRepository } from '../src/modules/auth/repository.js';
import { AuthService } from '../src/modules/auth/service.js';
import { AttendantConflictError } from '../src/modules/attendants/errors.js';
import { AttendantRepository } from '../src/modules/attendants/repository.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import { QueueRepository } from '../src/modules/queues/repository.js';
import { QueueService } from '../src/modules/queues/service.js';
import { QueueOperationsRepository } from '../src/modules/operations/repository.js';
import { QueueOperationsService } from '../src/modules/operations/service.js';
import { TicketRepository } from '../src/modules/tickets/repository.js';
import { TicketService } from '../src/modules/tickets/service.js';

const testDatabaseUrl = process.env.TEST_DATABASE_URL;
const testPassword = 'senha segura para integração 2026';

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

test(
  'integra sessões de funcionários e fluxo de atendimento com PostgreSQL',
  { skip: !testDatabaseUrl ? 'TEST_DATABASE_URL não configurada' : false },
  async () => {
    assertIsTestDatabase(testDatabaseUrl!);

    let pool: Pool | undefined;
    let app: FastifyInstance | undefined;
    let executionError: unknown;
    let executionFailed = false;
    const queueIds: string[] = [];
    const attendantIds: string[] = [];

    try {
      pool = createDatabasePool(testDatabaseUrl!, 8);
      await runMigrations(pool);

      const suffix = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
      const queueRepository = new QueueRepository(pool);
      const queueService = new QueueService(queueRepository);
      const inactiveQueue = await queueService.create({
        name: `Fila inativa ${suffix}`,
        status: 'INACTIVE',
      });
      queueIds.push(inactiveQueue.id);
      const queue = await queueService.create({ name: `Fila staff ${suffix}` });
      queueIds.push(queue.id);

      const attendantRepository = new AttendantRepository(pool);
      const attendantService = new AttendantService(attendantRepository);
      const admin = await attendantService.provisionInitialAdmin({
        name: 'Admin integração',
        email: `admin-${suffix}@example.test`,
        password: testPassword,
      });
      attendantIds.push(admin.id);
      await assert.rejects(
        attendantService.provisionInitialAdmin({
          name: 'Outro admin',
          email: `other-admin-${suffix}@example.test`,
          password: testPassword,
        }),
        AttendantConflictError,
      );

      const authService = new AuthService(
        attendantRepository,
        new AuthRepository(pool),
      );
      const testApp = buildApp({
        checkDatabase: async () => {
          await pool!.query('SELECT 1');
        },
        closeDatabase: () => pool!.end().then(() => undefined),
        queueService,
        ticketService: new TicketService(new TicketRepository(pool)),
        authService,
        attendantService,
        queueOperationsService: new QueueOperationsService(
          new QueueOperationsRepository(pool),
        ),
      });
      app = testApp;

      const adminLogin = await testApp.inject({
        method: 'POST',
        url: '/auth/login',
        payload: {
          email: admin.email,
          password: testPassword,
        },
      });
      assert.equal(adminLogin.statusCode, 200);
      const adminSession = adminLogin.json<{
        token: string;
        attendant: { id: string; role: string };
      }>();
      assert.equal(adminSession.attendant.id, admin.id);
      assert.equal(adminSession.attendant.role, 'ADMIN');
      assert.equal('passwordHash' in adminLogin.json().attendant, false);

      const sessionRecord = await pool.query<{ token_hash: string }>(
        `
          SELECT token_hash FROM attendant_sessions
          WHERE attendant_id = $1
          ORDER BY created_at DESC LIMIT 1
        `,
        [admin.id],
      );
      assert.equal(sessionRecord.rows[0]?.token_hash.length, 64);
      assert.notEqual(sessionRecord.rows[0]?.token_hash, adminSession.token);

      const adminHeaders = {
        authorization: `Bearer ${adminSession.token}`,
      };
      const attendantsList = await testApp.inject({
        method: 'GET',
        url: '/attendants',
        headers: adminHeaders,
      });
      assert.equal(attendantsList.statusCode, 200);
      assert.equal(
        JSON.stringify(attendantsList.json()).includes('password'),
        false,
      );

      const attendantResponse = await testApp.inject({
        method: 'POST',
        url: '/attendants',
        headers: adminHeaders,
        payload: {
          name: 'Atendente integração',
          email: `attendant-${suffix}@example.test`,
          password: testPassword,
          role: 'ATTENDANT',
        },
      });
      assert.equal(attendantResponse.statusCode, 201);
      const attendant = attendantResponse.json<{ id: string; email: string }>();
      attendantIds.push(attendant.id);
      const duplicateAttendant = await testApp.inject({
        method: 'POST',
        url: '/attendants',
        headers: adminHeaders,
        payload: {
          name: 'E-mail duplicado',
          email: attendant.email,
          password: testPassword,
          role: 'ATTENDANT',
        },
      });
      assert.equal(duplicateAttendant.statusCode, 409);

      const secondAdmin = await testApp.inject({
        method: 'POST',
        url: '/attendants',
        headers: adminHeaders,
        payload: {
          name: 'Admin público',
          email: `second-admin-${suffix}@example.test`,
          password: testPassword,
          role: 'ADMIN',
        },
      });
      assert.equal(secondAdmin.statusCode, 400);

      const disableLastAdmin = await testApp.inject({
        method: 'PATCH',
        url: `/attendants/${admin.id}`,
        headers: adminHeaders,
        payload: { isActive: false },
      });
      assert.equal(disableLastAdmin.statusCode, 409);

      const attendantLogin = await testApp.inject({
        method: 'POST',
        url: '/auth/login',
        payload: {
          email: attendant.email,
          password: testPassword,
        },
      });
      assert.equal(attendantLogin.statusCode, 200);
      const attendantSession = attendantLogin.json<{ token: string }>();
      const attendantHeaders = {
        authorization: `Bearer ${attendantSession.token}`,
      };

      const publicTicketIds: string[] = [];
      const publicTicketTokens: string[] = [];
      for (const customerName of [
        'Primeiro',
        'Segundo',
        'Terceiro',
        'Quarto',
      ]) {
        const created = await testApp.inject({
          method: 'POST',
          url: `/queues/${queue.id}/tickets`,
          payload: { customerName },
        });
        assert.equal(created.statusCode, 201);
        const createdBody = created.json<{
          ticket: { id: string };
          accessToken: string;
        }>();
        publicTicketIds.push(createdBody.ticket.id);
        publicTicketTokens.push(createdBody.accessToken);
      }

      const noStaffSession = await testApp.inject({
        method: 'GET',
        url: `/queues/${queue.id}/tickets`,
      });
      assert.equal(noStaffSession.statusCode, 401);
      const ticketList = await testApp.inject({
        method: 'GET',
        url: `/queues/${queue.id}/tickets`,
        headers: attendantHeaders,
      });
      assert.equal(ticketList.statusCode, 200);
      assert.deepEqual(
        ticketList.json<Array<{ id: string }>>().map((ticket) => ticket.id),
        publicTicketIds,
      );
      assert.equal(JSON.stringify(ticketList.json()).includes('token'), false);

      const unauthenticatedMeetingLink = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[0]}/meeting-link`,
        payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
      });
      assert.equal(unauthenticatedMeetingLink.statusCode, 401);
      const waitingMeetingLink = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[2]}/meeting-link`,
        headers: attendantHeaders,
        payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
      });
      assert.equal(waitingMeetingLink.statusCode, 409);

      const [firstCall, concurrentCall] = await Promise.all([
        testApp.inject({
          method: 'POST',
          url: `/queues/${queue.id}/call-next`,
          headers: attendantHeaders,
        }),
        testApp.inject({
          method: 'POST',
          url: `/queues/${queue.id}/call-next`,
          headers: attendantHeaders,
        }),
      ]);
      assert.deepEqual(
        [firstCall.statusCode, concurrentCall.statusCode].sort(),
        [200, 409],
      );
      const calledResponse =
        firstCall.statusCode === 200 ? firstCall : concurrentCall;
      const calledTicket = calledResponse.json<{
        ticket: { id: string; calledByAttendantId: string };
      }>().ticket;
      assert.equal(calledTicket.id, publicTicketIds[0]);
      assert.equal(calledTicket.calledByAttendantId, attendant.id);

      await assert.rejects(
        pool.query("UPDATE tickets SET status = 'CALLED' WHERE id = $1", [
          publicTicketIds[1],
        ]),
        (error: unknown) =>
          typeof error === 'object' &&
          error !== null &&
          'code' in error &&
          error.code === '23505',
      );

      const start = await testApp.inject({
        method: 'POST',
        url: `/tickets/${publicTicketIds[0]}/start`,
        headers: attendantHeaders,
      });
      assert.equal(start.statusCode, 200);
      assert.equal(start.json().startedByAttendantId, attendant.id);

      const firstMeetingLink = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[0]}/meeting-link`,
        headers: attendantHeaders,
        payload: { meetingUrl: 'https://meet.google.com/abc-defg-hij' },
      });
      assert.equal(firstMeetingLink.statusCode, 200);
      assert.equal(firstMeetingLink.json().meetingUrlUpdatedBy, attendant.id);
      const firstMeetingUpdatedAt = Date.parse(
        firstMeetingLink.json().meetingUrlUpdatedAt,
      );
      const replacedMeetingLink = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[0]}/meeting-link`,
        headers: adminHeaders,
        payload: {
          meetingUrl: 'https://meet.google.com/new-room?authuser=1',
        },
      });
      assert.equal(replacedMeetingLink.statusCode, 200);
      assert.equal(
        replacedMeetingLink.json().meetingUrl,
        'https://meet.google.com/new-room?authuser=1',
      );
      assert.equal(replacedMeetingLink.json().meetingUrlUpdatedBy, admin.id);
      assert.equal(
        Date.parse(replacedMeetingLink.json().meetingUrlUpdatedAt) >=
          firstMeetingUpdatedAt,
        true,
      );

      const persistedMeetingAudit = await pool.query<{
        meeting_url: string;
        meeting_url_updated_at: Date;
        meeting_url_updated_by: string;
      }>(
        `
          SELECT meeting_url, meeting_url_updated_at, meeting_url_updated_by
          FROM tickets WHERE id = $1
        `,
        [publicTicketIds[0]],
      );
      assert.equal(
        persistedMeetingAudit.rows[0]?.meeting_url,
        'https://meet.google.com/new-room?authuser=1',
      );
      assert.equal(
        persistedMeetingAudit.rows[0]?.meeting_url_updated_by,
        admin.id,
      );
      assert.equal(
        persistedMeetingAudit.rows[0]?.meeting_url_updated_at instanceof Date,
        true,
      );

      const privateMeetingTicket = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: {
          authorization: `Bearer ${publicTicketTokens[0]}`,
        },
      });
      assert.equal(privateMeetingTicket.statusCode, 200);
      assert.equal(
        privateMeetingTicket.json().meetingUrl,
        'https://meet.google.com/new-room?authuser=1',
      );
      assert.equal(
        typeof privateMeetingTicket.json().meetingUrlUpdatedAt,
        'string',
      );
      assert.equal('meetingUrlUpdatedBy' in privateMeetingTicket.json(), false);

      const operationalListAfterLink = await testApp.inject({
        method: 'GET',
        url: `/queues/${queue.id}/tickets`,
        headers: attendantHeaders,
      });
      assert.equal(operationalListAfterLink.statusCode, 200);
      const linkedTicket = operationalListAfterLink
        .json<
          Array<{
            id: string;
            meetingUrl: string | null;
            meetingUrlUpdatedAt: string | null;
          }>
        >()
        .find((ticket) => ticket.id === publicTicketIds[0]);
      assert.equal(
        linkedTicket?.meetingUrl,
        'https://meet.google.com/new-room?authuser=1',
      );
      assert.equal(typeof linkedTicket?.meetingUrlUpdatedAt, 'string');
      assert.equal(
        JSON.stringify(operationalListAfterLink.json()).includes(
          'meetingUrlUpdatedBy',
        ),
        false,
      );

      const complete = await testApp.inject({
        method: 'POST',
        url: `/tickets/${publicTicketIds[0]}/complete`,
        headers: attendantHeaders,
      });
      assert.equal(complete.statusCode, 200);
      assert.equal(complete.json().completedByAttendantId, attendant.id);
      const completedMeetingTicket = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: `Bearer ${publicTicketTokens[0]}` },
      });
      assert.equal(completedMeetingTicket.statusCode, 200);
      assert.equal(completedMeetingTicket.json().meetingUrl, null);
      assert.equal(completedMeetingTicket.json().meetingUrlUpdatedAt, null);
      assert.equal(complete.json().meetingUrl, null);
      const operationalListAfterComplete = await testApp.inject({
        method: 'GET',
        url: `/queues/${queue.id}/tickets`,
        headers: attendantHeaders,
      });
      const completedListTicket = operationalListAfterComplete
        .json<Array<{ id: string; meetingUrl: string | null }>>()
        .find((ticket) => ticket.id === publicTicketIds[0]);
      assert.equal(completedListTicket?.meetingUrl, null);
      const completedLinkUpdate = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[0]}/meeting-link`,
        headers: attendantHeaders,
        payload: { meetingUrl: 'https://meet.google.com/late-room' },
      });
      assert.equal(completedLinkUpdate.statusCode, 409);

      const nextCall = await testApp.inject({
        method: 'POST',
        url: `/queues/${queue.id}/call-next`,
        headers: attendantHeaders,
      });
      assert.equal(nextCall.statusCode, 200);
      assert.equal(nextCall.json().ticket.id, publicTicketIds[1]);
      const noShow = await testApp.inject({
        method: 'POST',
        url: `/tickets/${publicTicketIds[1]}/no-show`,
        headers: attendantHeaders,
      });
      assert.equal(noShow.statusCode, 200);
      assert.equal(noShow.json().noShowByAttendantId, attendant.id);
      const noShowMeetingTicket = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: `Bearer ${publicTicketTokens[1]}` },
      });
      assert.equal(noShowMeetingTicket.json().meetingUrl, null);
      const noShowLinkUpdate = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[1]}/meeting-link`,
        headers: attendantHeaders,
        payload: { meetingUrl: 'https://meet.google.com/late-room' },
      });
      assert.equal(noShowLinkUpdate.statusCode, 409);

      const inactiveQueueCall = await testApp.inject({
        method: 'POST',
        url: `/queues/${inactiveQueue.id}/call-next`,
        headers: attendantHeaders,
      });
      assert.equal(inactiveQueueCall.statusCode, 409);
      const missingQueue = await testApp.inject({
        method: 'GET',
        url: '/queues/55555555-5555-4555-8555-555555555555/tickets',
        headers: attendantHeaders,
      });
      assert.equal(missingQueue.statusCode, 404);

      // Troca e redefinição de senha com uma conta própria deste trecho.
      const passwordAccountResponse = await testApp.inject({
        method: 'POST',
        url: '/attendants',
        headers: adminHeaders,
        payload: {
          name: 'Conta de senha',
          email: `password-${suffix}@example.test`,
          password: testPassword,
          role: 'ATTENDANT',
        },
      });
      assert.equal(passwordAccountResponse.statusCode, 201);
      const passwordAccount = passwordAccountResponse.json<{
        id: string;
        email: string;
      }>();
      attendantIds.push(passwordAccount.id);
      const loginAs = async (password: string) => {
        const response = await testApp.inject({
          method: 'POST',
          url: '/auth/login',
          payload: { email: passwordAccount.email, password },
        });
        return {
          statusCode: response.statusCode,
          headers: {
            authorization: `Bearer ${response.json<{ token?: string }>().token}`,
          },
        };
      };
      const meStatus = async (headers: { authorization: string }) =>
        (await testApp.inject({ method: 'GET', url: '/auth/me', headers }))
          .statusCode;
      const hashOf = async () =>
        (
          await pool!.query<{ password_hash: string }>(
            'SELECT password_hash FROM attendants WHERE id = $1',
            [passwordAccount.id],
          )
        ).rows[0]?.password_hash;

      const currentDevice = await loginAs(testPassword);
      const otherDevice = await loginAs(testPassword);
      const hashBefore = await hashOf();
      const ownChange = await testApp.inject({
        method: 'POST',
        url: '/auth/password',
        headers: currentDevice.headers,
        payload: {
          currentPassword: testPassword,
          newPassword: 'senha trocada na integração 2026',
        },
      });
      assert.equal(ownChange.statusCode, 204);
      assert.equal(await meStatus(currentDevice.headers), 200);
      assert.equal(await meStatus(otherDevice.headers), 401);
      const hashAfterChange = await hashOf();
      assert.notEqual(hashAfterChange, hashBefore);
      assert.equal(hashAfterChange?.includes('senha trocada'), false);
      assert.equal((await loginAs(testPassword)).statusCode, 401);

      const reset = await testApp.inject({
        method: 'PUT',
        url: `/attendants/${passwordAccount.id}/password`,
        headers: adminHeaders,
        payload: { newPassword: 'senha provisória da integração' },
      });
      assert.equal(reset.statusCode, 204);
      assert.equal(await meStatus(currentDevice.headers), 401);
      assert.equal(
        (await loginAs('senha trocada na integração 2026')).statusCode,
        401,
      );
      assert.equal(
        (await loginAs('senha provisória da integração')).statusCode,
        200,
      );
      assert.equal(await meStatus(adminHeaders), 200);

      const deactivated = await testApp.inject({
        method: 'PATCH',
        url: `/attendants/${attendant.id}`,
        headers: adminHeaders,
        payload: { isActive: false },
      });
      assert.equal(deactivated.statusCode, 200);
      const revokedSession = await testApp.inject({
        method: 'GET',
        url: `/queues/${queue.id}/tickets`,
        headers: attendantHeaders,
      });
      assert.equal(revokedSession.statusCode, 401);

      const cancelledTicket = await testApp.inject({
        method: 'POST',
        url: '/tickets/me/cancel',
        headers: { authorization: `Bearer ${publicTicketTokens[3]}` },
      });
      assert.equal(cancelledTicket.statusCode, 200);
      const cancelledPrivateTicket = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: `Bearer ${publicTicketTokens[3]}` },
      });
      assert.equal(cancelledPrivateTicket.json().meetingUrl, null);
      assert.equal(cancelledPrivateTicket.json().meetingUrlUpdatedAt, null);
      const cancelledLinkUpdate = await testApp.inject({
        method: 'PUT',
        url: `/tickets/${publicTicketIds[3]}/meeting-link`,
        headers: adminHeaders,
        payload: { meetingUrl: 'https://meet.google.com/late-room' },
      });
      assert.equal(cancelledLinkUpdate.statusCode, 409);

      const adminCall = await testApp.inject({
        method: 'POST',
        url: `/queues/${queue.id}/call-next`,
        headers: adminHeaders,
      });
      assert.equal(adminCall.statusCode, 200);
      assert.equal(adminCall.json().ticket.id, publicTicketIds[2]);
      assert.equal(adminCall.json().ticket.calledByAttendantId, admin.id);
      const adminStart = await testApp.inject({
        method: 'POST',
        url: `/tickets/${publicTicketIds[2]}/start`,
        headers: adminHeaders,
      });
      assert.equal(adminStart.statusCode, 200);
      const [racedLinkUpdate, adminComplete] = await Promise.all([
        testApp.inject({
          method: 'PUT',
          url: `/tickets/${publicTicketIds[2]}/meeting-link`,
          headers: adminHeaders,
          payload: { meetingUrl: 'https://meet.google.com/race-room' },
        }),
        testApp.inject({
          method: 'POST',
          url: `/tickets/${publicTicketIds[2]}/complete`,
          headers: adminHeaders,
        }),
      ]);
      assert.equal(adminComplete.statusCode, 200);
      assert.equal(adminComplete.json().completedByAttendantId, admin.id);
      assert.equal([200, 409].includes(racedLinkUpdate.statusCode), true);
      if (racedLinkUpdate.statusCode === 200) {
        assert.equal(racedLinkUpdate.json().meetingUrlUpdatedBy, admin.id);
      }
      const racedTicketState = await pool.query<{
        status: string;
        meeting_url_updated_at: Date | null;
        completed_at: Date;
      }>(
        `
          SELECT status, meeting_url_updated_at, completed_at
          FROM tickets WHERE id = $1
        `,
        [publicTicketIds[2]],
      );
      assert.equal(racedTicketState.rows[0]?.status, 'COMPLETED');
      if (racedLinkUpdate.statusCode === 200) {
        const racedRow = racedTicketState.rows[0];
        assert.ok(racedRow?.meeting_url_updated_at);
        assert.ok(racedRow.completed_at);
        assert.equal(
          racedRow.meeting_url_updated_at.getTime() <=
            racedRow.completed_at.getTime(),
          true,
        );
      } else {
        assert.equal(racedTicketState.rows[0]?.meeting_url_updated_at, null);
      }
      const racedPrivateTicket = await testApp.inject({
        method: 'GET',
        url: '/tickets/me',
        headers: { authorization: `Bearer ${publicTicketTokens[2]}` },
      });
      assert.equal(racedPrivateTicket.json().meetingUrl, null);
      assert.equal(racedPrivateTicket.json().meetingUrlUpdatedAt, null);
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
    if (pool && attendantIds.length > 0) {
      await attemptCleanup(() =>
        pool!.query(
          'DELETE FROM attendant_sessions WHERE attendant_id = ANY($1::uuid[])',
          [attendantIds],
        ),
      );
      await attemptCleanup(() =>
        pool!.query('DELETE FROM attendants WHERE id = ANY($1::uuid[])', [
          attendantIds,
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
        'A integração e a limpeza falharam',
        { cause: executionError },
      );
    }
    if (executionFailed) throw executionError;
    if (cleanupErrors.length === 1) throw cleanupErrors[0];
    if (cleanupErrors.length > 1) {
      throw new AggregateError(
        cleanupErrors,
        'Falhas durante a limpeza da integração',
      );
    }
  },
);
