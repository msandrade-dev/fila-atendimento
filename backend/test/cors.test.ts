import assert from 'node:assert/strict';
import test from 'node:test';
import { buildApp } from '../src/app.js';
import { loadCorsConfig } from '../src/config/cors.js';

const developmentCors = loadCorsConfig({ NODE_ENV: 'development' });

function corsApp(
  corsConfig: ReturnType<typeof loadCorsConfig> = developmentCors,
) {
  return buildApp({
    checkDatabase: async () => undefined,
    corsConfig,
  });
}

test('desenvolvimento permite localhost com porta dinâmica', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'http://localhost:40761' },
  });

  assert.equal(
    response.headers['access-control-allow-origin'],
    'http://localhost:40761',
  );
  await app.close();
});

test('desenvolvimento permite 127.0.0.1 com porta dinâmica', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'http://127.0.0.1:40761' },
  });

  assert.equal(
    response.headers['access-control-allow-origin'],
    'http://127.0.0.1:40761',
  );
  await app.close();
});

test('desenvolvimento não permite origem externa', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'https://site-externo.example' },
  });

  assert.equal(response.headers['access-control-allow-origin'], undefined);
  await app.close();
});

test('preflight de origem externa não recebe cabeçalhos CORS', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'OPTIONS',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    headers: {
      origin: 'https://site-externo.example',
      'access-control-request-method': 'GET',
      'access-control-request-headers': 'authorization,content-type',
    },
  });

  assert.equal(response.statusCode, 404);
  assert.equal(response.headers['access-control-allow-origin'], undefined);
  assert.equal(response.headers['access-control-allow-methods'], undefined);
  assert.equal(response.headers['access-control-allow-headers'], undefined);
  await app.close();
});

test('origem externa não recebe permissão de leitura pelo navegador', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'GET',
    url: '/health',
    headers: { origin: 'https://site-externo.example' },
  });

  assert.equal(response.statusCode, 200);
  assert.equal(response.headers['access-control-allow-origin'], undefined);
  await app.close();
});

test('requisição sem Origin mantém compatibilidade com clientes não navegador', async () => {
  const app = corsApp();
  const response = await app.inject({ method: 'GET', url: '/health' });

  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.json(), { status: 'ok' });
  assert.equal(response.headers['access-control-allow-origin'], undefined);
  await app.close();
});

test('produção permite somente origens explicitamente configuradas', async () => {
  const corsConfig = loadCorsConfig({
    NODE_ENV: 'production',
    CORS_ALLOWED_ORIGINS: 'https://app.example.com,https://admin.example.com',
  });
  const app = corsApp(corsConfig);

  const allowed = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'https://app.example.com' },
  });
  const notConfigured = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'https://other.example.com' },
  });

  assert.equal(
    allowed.headers['access-control-allow-origin'],
    'https://app.example.com',
  );
  assert.equal(notConfigured.headers['access-control-allow-origin'], undefined);
  await app.close();
});

test('produção aceita origens múltiplas, porta explícita e remove duplicatas', () => {
  const corsConfig = loadCorsConfig({
    NODE_ENV: 'production',
    CORS_ALLOWED_ORIGINS:
      ' https://app.example.com:8443, https://admin.example.com,https://app.example.com:8443 ',
  });

  assert.deepEqual(corsConfig.allowedOrigins, [
    'https://app.example.com:8443',
    'https://admin.example.com',
  ]);
});

test('produção sem origens configuradas bloqueia origem de navegador', async () => {
  const app = corsApp(
    loadCorsConfig({ NODE_ENV: 'production', CORS_ALLOWED_ORIGINS: '' }),
  );
  const response = await app.inject({
    method: 'GET',
    url: '/queues',
    headers: { origin: 'https://app.example.com' },
  });

  assert.equal(response.headers['access-control-allow-origin'], undefined);
  await app.close();
});

test('preflight autoriza GET e cabeçalhos Authorization e Content-Type', async () => {
  const app = corsApp();
  const response = await app.inject({
    method: 'OPTIONS',
    url: '/queues/11111111-1111-4111-8111-111111111111/tickets',
    headers: {
      origin: 'http://localhost:40761',
      'access-control-request-method': 'GET',
      'access-control-request-headers': 'authorization,content-type',
    },
  });

  assert.equal(response.statusCode, 204);
  assert.equal(
    response.headers['access-control-allow-origin'],
    'http://localhost:40761',
  );
  assert.match(response.headers['access-control-allow-methods'] ?? '', /GET/);
  const allowedHeaders = response.headers['access-control-allow-headers'] ?? '';
  assert.match(allowedHeaders.toLowerCase(), /authorization/);
  assert.match(allowedHeaders.toLowerCase(), /content-type/);
  await app.close();
});

test('produção rejeita portas inválidas, protocolos e origens com partes extras', () => {
  const invalidOrigins = [
    'https://app.example.com:invalid',
    'https://app.example.com:65536',
    'ftp://app.example.com',
    'https://app.example.com/path',
    'https://app.example.com?client=web',
    'https://user@app.example.com',
    'not-an-origin',
  ];

  for (const origin of invalidOrigins) {
    assert.throws(
      () =>
        loadCorsConfig({
          NODE_ENV: 'production',
          CORS_ALLOWED_ORIGINS: origin,
        }),
      /CORS_ALLOWED_ORIGINS/,
      origin,
    );
  }
});
