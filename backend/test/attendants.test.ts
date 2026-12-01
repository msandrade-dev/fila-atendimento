import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../src/app.js';
import { AttendantConflictError } from '../src/modules/attendants/errors.js';
import { AttendantService } from '../src/modules/attendants/service.js';
import {
  MemoryAttendantRepository,
  MemoryAuthSessionRepository,
} from './staff-test-helpers.js';
import { AuthService } from '../src/modules/auth/service.js';

const testPassword = 'senha forte de teste 2026';

test('ADMIN gerencia atendentes sem expor segredo e ATTENDANT recebe 403', async () => {
  const repository = new MemoryAttendantRepository();
  const sessions = new MemoryAuthSessionRepository(repository);
  const authService = new AuthService(repository, sessions);
  const attendantService = new AttendantService(repository);
  await attendantService.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: testPassword,
  });
  const attendant = await attendantService.create({
    name: 'Atendente',
    email: 'attendant@example.com',
    password: testPassword,
    role: 'ATTENDANT',
  });
  const adminSession = await authService.login(
    'admin@example.com',
    testPassword,
  );
  const attendantSession = await authService.login(
    'attendant@example.com',
    testPassword,
  );
  const app = buildApp({
    checkDatabase: async () => undefined,
    authService,
    attendantService,
  });

  const anonymous = await app.inject({ method: 'GET', url: '/attendants' });
  assert.equal(anonymous.statusCode, 401);
  const forbidden = await app.inject({
    method: 'GET',
    url: '/attendants',
    headers: { authorization: `Bearer ${attendantSession.token}` },
  });
  assert.equal(forbidden.statusCode, 403);

  const listed = await app.inject({
    method: 'GET',
    url: '/attendants',
    headers: { authorization: `Bearer ${adminSession.token}` },
  });
  assert.equal(listed.statusCode, 200);
  assert.equal(listed.json().length, 2);
  assert.equal(JSON.stringify(listed.json()).includes('passwordHash'), false);
  assert.equal(JSON.stringify(listed.json()).includes('password_hash'), false);

  const created = await app.inject({
    method: 'POST',
    url: '/attendants',
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: {
      name: ' Nova atendente ',
      email: 'NEW@EXAMPLE.COM',
      password: testPassword,
      role: 'ATTENDANT',
    },
  });
  assert.equal(created.statusCode, 201);
  assert.equal(created.json().email, 'new@example.com');
  assert.equal(created.json().name, 'Nova atendente');
  assert.equal(created.json().role, 'ATTENDANT');
  assert.equal(JSON.stringify(created.json()).includes('hash'), false);

  const duplicateEmail = await app.inject({
    method: 'POST',
    url: '/attendants',
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: {
      name: 'Outro nome',
      email: 'new@example.com',
      password: testPassword,
      role: 'ATTENDANT',
    },
  });
  assert.equal(duplicateEmail.statusCode, 409);

  const createAdmin = await app.inject({
    method: 'POST',
    url: '/attendants',
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: {
      name: 'Segundo admin',
      email: 'second-admin@example.com',
      password: testPassword,
      role: 'ADMIN',
    },
  });
  assert.equal(createAdmin.statusCode, 400);

  const mutateRole = await app.inject({
    method: 'PATCH',
    url: `/attendants/${attendant.id}`,
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: { role: 'ADMIN' },
  });
  assert.equal(mutateRole.statusCode, 400);
  const mutatePassword = await app.inject({
    method: 'PATCH',
    url: `/attendants/${attendant.id}`,
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: { passwordHash: 'secret' },
  });
  assert.equal(mutatePassword.statusCode, 400);

  const updated = await app.inject({
    method: 'PATCH',
    url: `/attendants/${attendant.id}`,
    headers: { authorization: `Bearer ${adminSession.token}` },
    payload: { name: 'Atendente atualizado', isActive: false },
  });
  assert.equal(updated.statusCode, 200);
  assert.equal(updated.json().isActive, false);
  await app.close();
});

test('valida dados, impede criação de ADMIN pela rota e não desativa último admin', async () => {
  const repository = new MemoryAttendantRepository();
  const service = new AttendantService(repository);
  const admin = await service.provisionInitialAdmin({
    name: 'Admin',
    email: 'admin@example.com',
    password: testPassword,
  });

  await assert.rejects(
    service.create({
      name: 'Outro admin',
      email: 'other@example.com',
      password: testPassword,
      role: 'ADMIN',
    }),
    /somente atendentes/,
  );
  await assert.rejects(
    service.create({
      name: 'Atendente',
      email: 'attendant@example.com',
      password: 'curta',
      role: 'ATTENDANT',
    }),
    /12 e 128/,
  );
  await assert.rejects(
    service.update(admin.id, { isActive: false }),
    AttendantConflictError,
  );
  assert.equal((await service.findAll())[0]?.isActive, true);
});
