import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../src/app.js';
import { AttendantNotFoundError } from '../src/modules/attendants/errors.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import { AuthService } from '../src/modules/auth/service.js';
import {
  MemoryAttendantRepository,
  MemoryAuthSessionRepository,
} from './staff-test-helpers.js';

const adminPassword = 'senha forte do admin 2026';
const attendantPassword = 'senha forte da atendente 2026';
const newPassword = 'nova senha bem forte 2026';

async function setup() {
  const repository = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(repository);
  const authService = new AuthService(repository, sessions);
  const attendantService = new AttendantService(repository);
  const admin = await attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: adminPassword,
  });
  const attendant = await attendantService.create({
    name: 'Atendente',
    email: 'attendant@example.com',
    password: attendantPassword,
    role: 'ATTENDANT',
  });
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService,
    attendantService,
  });

  const login = async (email: string, password: string) => {
    const response = await app.inject({
      method: 'POST',
      url: '/auth/login',
      payload: { email, password },
    });
    return {
      statusCode: response.statusCode,
      headers: {
        authorization: `Bearer ${response.json<{ token?: string }>().token}`,
      },
    };
  };
  const me = async (headers: { authorization: string }) =>
    (await app.inject({ method: 'GET', url: '/auth/me', headers })).statusCode;

  return { app, admin, attendant, attendantService, repository, login, me };
}

test('funcionário troca a própria senha e encerra as outras sessões', async () => {
  const { app, login, me } = await setup();
  const current = await login('attendant@example.com', attendantPassword);
  const otherDevice = await login('attendant@example.com', attendantPassword);

  const response = await app.inject({
    method: 'POST',
    url: '/auth/password',
    headers: current.headers,
    payload: { currentPassword: attendantPassword, newPassword },
  });

  assert.equal(response.statusCode, 204);
  assert.equal(response.body, '');
  assert.equal(await me(current.headers), 200, 'sessão atual continua');
  assert.equal(await me(otherDevice.headers), 401, 'outra sessão encerrada');
  assert.equal(
    (await login('attendant@example.com', attendantPassword)).statusCode,
    401,
  );
  assert.equal(
    (await login('attendant@example.com', newPassword)).statusCode,
    200,
  );
  await app.close();
});

test('senha atual errada responde 400 e mantém a sessão', async () => {
  const { app, login, me } = await setup();
  const session = await login('attendant@example.com', attendantPassword);

  const response = await app.inject({
    method: 'POST',
    url: '/auth/password',
    headers: session.headers,
    payload: { currentPassword: 'senha errada qualquer', newPassword },
  });

  assert.equal(response.statusCode, 400);
  assert.deepEqual(response.json(), {
    error: { code: 'VALIDATION_ERROR', message: 'Senha atual incorreta' },
  });
  assert.equal(await me(session.headers), 200);
  assert.equal(
    (await login('attendant@example.com', attendantPassword)).statusCode,
    200,
  );
  await app.close();
});

test('rejeita senha nova fraca, igual à atual ou corpo inválido', async () => {
  const { app, login } = await setup();
  const session = await login('attendant@example.com', attendantPassword);
  const cases = [
    {
      payload: { currentPassword: attendantPassword, newPassword: 'curta' },
      message: 'A senha deve ter entre 12 e 128 caracteres',
    },
    {
      payload: {
        currentPassword: attendantPassword,
        newPassword: ' '.repeat(12),
      },
      message: 'A senha não pode conter somente espaços',
    },
    {
      payload: {
        currentPassword: attendantPassword,
        newPassword: attendantPassword,
      },
      message: 'A nova senha deve ser diferente da atual',
    },
  ];

  for (const currentCase of cases) {
    const response = await app.inject({
      method: 'POST',
      url: '/auth/password',
      headers: session.headers,
      payload: currentCase.payload,
    });
    assert.equal(response.statusCode, 400, currentCase.message);
    assert.equal(response.json().error.message, currentCase.message);
  }

  const unknownField = await app.inject({
    method: 'POST',
    url: '/auth/password',
    headers: session.headers,
    payload: {
      currentPassword: attendantPassword,
      newPassword,
      role: 'ADMIN',
    },
  });
  assert.equal(unknownField.statusCode, 400);
  assert.equal(unknownField.body.includes(attendantPassword), false);

  const anonymous = await app.inject({
    method: 'POST',
    url: '/auth/password',
    payload: { currentPassword: attendantPassword, newPassword },
  });
  assert.equal(anonymous.statusCode, 401);
  await app.close();
});

test('ADMIN redefine a senha de um atendente e encerra todas as sessões dele', async () => {
  const { app, attendant, login, me } = await setup();
  const admin = await login('admin@example.com', adminPassword);
  const attendantSession = await login(
    'attendant@example.com',
    attendantPassword,
  );

  const response = await app.inject({
    method: 'PUT',
    url: `/attendants/${attendant.id}/password`,
    headers: admin.headers,
    payload: { newPassword },
  });

  assert.equal(response.statusCode, 204);
  assert.equal(response.body, '');
  assert.equal(await me(attendantSession.headers), 401);
  assert.equal(await me(admin.headers), 200);
  assert.equal(
    (await login('attendant@example.com', attendantPassword)).statusCode,
    401,
  );
  assert.equal(
    (await login('attendant@example.com', newPassword)).statusCode,
    200,
  );
  await app.close();
});

test('redefinição exige ADMIN e não vale para a própria conta', async () => {
  const { app, admin, attendant, login } = await setup();
  const adminSession = await login('admin@example.com', adminPassword);
  const attendantSession = await login(
    'attendant@example.com',
    attendantPassword,
  );
  const url = `/attendants/${attendant.id}/password`;

  const anonymous = await app.inject({
    method: 'PUT',
    url,
    payload: { newPassword },
  });
  assert.equal(anonymous.statusCode, 401);

  const forbidden = await app.inject({
    method: 'PUT',
    url: `/attendants/${admin.id}/password`,
    headers: attendantSession.headers,
    payload: { newPassword },
  });
  assert.equal(forbidden.statusCode, 403);

  const self = await app.inject({
    method: 'PUT',
    url: `/attendants/${admin.id}/password`,
    headers: adminSession.headers,
    payload: { newPassword },
  });
  assert.equal(self.statusCode, 400);
  assert.equal(
    self.json().error.message,
    'Para trocar a sua própria senha, use "Alterar minha senha"',
  );

  const missing = await app.inject({
    method: 'PUT',
    url: '/attendants/99999999-9999-4999-8999-999999999999/password',
    headers: adminSession.headers,
    payload: { newPassword },
  });
  assert.equal(missing.statusCode, 404);

  const weak = await app.inject({
    method: 'PUT',
    url,
    headers: adminSession.headers,
    payload: { newPassword: 'curta' },
  });
  assert.equal(weak.statusCode, 400);

  const invalidId = await app.inject({
    method: 'PUT',
    url: '/attendants/nao-e-uuid/password',
    headers: adminSession.headers,
    payload: { newPassword },
  });
  assert.equal(invalidId.statusCode, 400);

  assert.equal(
    (await login('attendant@example.com', attendantPassword)).statusCode,
    200,
    'nenhuma tentativa recusada alterou a senha',
  );
  await app.close();
});

test('recuperação de emergência aceita somente administradores', async () => {
  const { app, attendantService, login } = await setup();
  const adminSession = await login('admin@example.com', adminPassword);

  const admin = await attendantService.resetAdminPasswordByEmail({
    email: '  ADMIN@example.com ',
    newPassword,
  });
  assert.equal(admin.role, 'ADMIN');
  assert.equal(
    (
      await app.inject({
        method: 'GET',
        url: '/auth/me',
        headers: adminSession.headers,
      })
    ).statusCode,
    401,
    'sessões do administrador encerradas',
  );
  assert.equal((await login('admin@example.com', newPassword)).statusCode, 200);

  await assert.rejects(
    attendantService.resetAdminPasswordByEmail({
      email: 'attendant@example.com',
      newPassword,
    }),
    AttendantNotFoundError,
  );
  await assert.rejects(
    attendantService.resetAdminPasswordByEmail({
      email: 'ninguem@example.com',
      newPassword,
    }),
    AttendantNotFoundError,
  );
  assert.equal(
    (await login('attendant@example.com', attendantPassword)).statusCode,
    200,
  );
  await app.close();
});
