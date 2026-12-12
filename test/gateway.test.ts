import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import { createGateway } from '../service/gateway.ts';

test('manifest, session fencing, shared feed, reentry and expiry', async (t) => {
  let time = 0;
  const server = createGateway({ pendingMs: 30, leaseMs: 30, graceMs: 60, now: () => time });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise<void>((resolve) => server.close(() => resolve())));
  const address = server.address();
  assert(address && typeof address !== 'string');
  const origin = `http://127.0.0.1:${address.port}`;

  async function send(path: string, method = 'GET', token?: string, payload?: object) {
    const response = await fetch(origin + path, {
      method,
      headers: token ? { Authorization: `Bearer ${token}` } : {},
      body: payload && JSON.stringify(payload),
    });
    return { status: response.status, body: await response.json() };
  }

  const health = async () => (await send('/health')).body;
  const reserve = async () => {
    const result = await send('/v1/sessions', 'POST', undefined, { entryPoint: 'main', packageVersion: '0.1.0' });
    assert.equal(result.status, 201);
    return { route: '/v1/sessions/' + result.body.sessionId, token: result.body.token };
  };
  const manifest = (await send('/.well-known/spatial-world.json')).body;
  assert.equal(manifest.content.delivery, 'preinstalled');
  assert.equal((await health()).phase, 'DORMANT');
  assert.equal((await send('/v1/sessions', 'POST', undefined, { entryPoint: 'main', packageVersion: '9' })).status, 422);

  const expired = await reserve();
  assert.equal((await health()).mockFeedConnections, 0);
  assert.equal((await send(expired.route + '/heartbeat', 'POST', expired.token)).status, 409);
  time = 30;
  assert.equal((await send(expired.route + '/commit', 'POST', expired.token)).status, 401);
  assert.equal((await health()).pending, 0);

  const first = await reserve();
  const second = await reserve();
  assert.equal((await send(first.route + '/commit', 'POST', second.token)).status, 401);
  assert.equal((await send(first.route + '/commit', 'POST', first.token)).status, 200);
  assert.equal((await send(second.route + '/commit', 'POST', second.token)).body.active, 2);
  time = 35;
  assert.equal((await send(second.route + '/commit', 'POST', second.token)).body.leaseMs, 25);
  assert.equal((await health()).feedStarts, 1);
  assert.equal((await health()).mockFeedConnections, 1);
  assert.equal((await send(first.route, 'DELETE', first.token)).status, 200);
  assert.equal((await send(first.route, 'DELETE', first.token)).status, 200);
  assert.equal((await health()).phase, 'ACTIVE');
  assert.equal((await send(second.route, 'DELETE', second.token)).status, 200);
  assert.equal((await health()).phase, 'DRAINING');

  const third = await reserve();
  assert.equal((await send(third.route + '/commit', 'POST', third.token)).body.feedStarts, 1);
  time = 55;
  assert.equal((await send(third.route + '/heartbeat', 'POST', third.token)).status, 200);
  time = 65;
  assert.equal((await health()).phase, 'ACTIVE');
  time = 85;
  assert.equal((await health()).phase, 'DRAINING');
  time = 145;
  assert.equal((await health()).phase, 'DORMANT');
  assert.equal((await health()).mockFeedConnections, 0);
});
