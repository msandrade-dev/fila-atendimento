import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../src/app.js';
import {
  hashPassword,
  hashSessionToken,
  verifyPassword,
} from '../src/modules/auth/crypto.js';
import { AuthenticationError } from '../src/modules/auth/errors.js';
import { AuthService } from '../src/modules/auth/service.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import {
  MemoryAttendantRepository,
  MemoryAuthSessionRepository,
} from './staff-test-helpers.js';

const testPassword = 'senha forte de teste 2026';

function createAuthContext() {
  const attendants = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(attendants);
  let now = new Date('2026-12-01T12:00:00.000Z');
  const auth = new AuthService(attendants, sessions, () => new Date(now));
  const attendantService = new AttendantService(attendants);
  return {
    attendants,
    sessions,
    auth,
    attendantService,
    setNow(value: Date) {
      now = value;
    },
  };
}

test('gera hashes scrypt salgados e compara senhas em tempo seguro', async () => {
  const firstHash = await hashPassword(testPassword);
  const secondHash = await hashPassword(testPassword);

  assert.notEqual(firstHash, secondHash);
  assert.equal(firstHash.startsWith('scrypt$'), true);
  assert.equal(firstHash.includes(testPassword), false);
  assert.equal(await verifyPassword(testPassword, firstHash), true);
  assert.equal(await verifyPassword('outra senha', firstHash), false);
});

test('login entrega token opaco e persiste apenas seu hash', async () => {
  const context = createAuthContext();
  const admin = await context.attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: ' ADMIN@EXAMPLE.COM ',
    password: testPassword,
  });

  const result = await context.auth.login('admin@example.com', testPassword);
  const savedSession = context.sessions.sessions[0];

  assert.equal(admin.email, 'admin@example.com');
  assert.equal(result.attendant.id, admin.id);
  assert.match(result.token, /^[A-Za-z0-9_-]{43}$/);
  assert.notEqual(savedSession?.tokenHash, result.token);
  assert.equal(savedSession?.tokenHash, hashSessionToken(result.token));
  assert.equal(
    Date.parse(result.expiresAt) - Date.parse('2026-12-01T12:00:00.000Z'),
    12 * 60 * 60 * 1000,
  );
  assert.equal('passwordHash' in result.attendant, false);
  assert.equal(JSON.stringify(result).includes('password'), false);
});

test('login rejeita conta inexistente, senha incorreta e funcionário desativado genericamente', async () => {
  const context = createAuthContext();
  await context.attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: testPassword,
  });
  const attendant = await context.attendantService.create({
    name: 'Atendente',
    email: 'attendant@example.com',
    password: testPassword,
    role: 'ATTENDANT',
  });
  await context.attendantService.update(attendant.id, { isActive: false });

  for (const [email, password] of [
    ['missing@example.com', testPassword],
    ['admin@example.com', 'senha incorreta 2026'],
    ['attendant@example.com', testPassword],
  ]) {
    await assert.rejects(
      context.auth.login(email, password),
      (error: unknown) => {
        assert.equal(error instanceof AuthenticationError, true);
        assert.equal((error as Error).message, 'E-mail ou senha inválidos');
        return true;
      },
    );
  }
  assert.equal(context.sessions.sessions.length, 0);
});

test('sessão expira, logout revoga e tokens de cliente não autenticam funcionários', async () => {
  const context = createAuthContext();
  await context.attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: testPassword,
  });
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService: context.auth,
  });

  const noToken = await app.inject({ method: 'GET', url: '/auth/me' });
  assert.equal(noToken.statusCode, 401);
  const clientToken = await app.inject({
    method: 'GET',
    url: '/auth/me',
    headers: { authorization: 'Bearer token-de-cliente' },
  });
  assert.equal(clientToken.statusCode, 401);

  const login = await app.inject({
    method: 'POST',
    url: '/auth/login',
    payload: { email: 'admin@example.com', password: testPassword },
  });
  assert.equal(login.statusCode, 200);
  const { token } = login.json<{ token: string }>();
  const me = await app.inject({
    method: 'GET',
    url: '/auth/me',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(me.statusCode, 200);
  assert.equal(me.json().role, 'ADMIN');
  assert.equal('passwordHash' in me.json(), false);

  const logout = await app.inject({
    method: 'POST',
    url: '/auth/logout',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(logout.statusCode, 204);
  const afterLogout = await app.inject({
    method: 'GET',
    url: '/auth/me',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(afterLogout.statusCode, 401);
  const repeatedLogout = await app.inject({
    method: 'POST',
    url: '/auth/logout',
    headers: { authorization: `Bearer ${token}` },
  });
  assert.equal(repeatedLogout.statusCode, 204);

  const secondLogin = await context.auth.login(
    'admin@example.com',
    testPassword,
  );
  context.setNow(new Date('2026-12-02T00:00:00.000Z'));
  await assert.rejects(
    context.auth.authenticate(`Bearer ${secondLogin.token}`),
    AuthenticationError,
  );
  await app.close();
});
