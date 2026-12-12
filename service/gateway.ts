import { randomBytes, randomUUID } from 'node:crypto';
import { createServer } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { pathToFileURL } from 'node:url';

const manifest = {
  protocolVersion: '0.1',
  worldId: 'helsinki-observatory',
  operator: 'Helsinki Observatory development fixture',
  content: { delivery: 'preinstalled', packageId: 'helsinki-observatory', packageVersion: '0.1.0' },
  entryPoints: [{ id: 'main' }],
  services: { sessions: '/v1/sessions' },
  intelligence: { provider: 'none' },
  activation: { mode: 'on-demand', idleGraceSeconds: 60 },
  billing: { mode: 'free' },
};

type Session = { token: string; phase: 'pending' | 'committed'; deadline: number };

export function createGateway({
  pendingMs = 30_000,
  leaseMs = 30_000,
  graceMs = 60_000,
  sweepMs = 250,
  now = () => performance.now(),
} = {}) {
  const sessions = new Map<string, Session>();
  const released = new Map<string, { token: string; deadline: number }>();
  let phase: 'DORMANT' | 'ACTIVE' | 'DRAINING' = 'DORMANT';
  let drainingUntil = 0;
  let feedStarts = 0;
  let observation = 0;
  let feed: NodeJS.Timeout | undefined;

  function sweep() {
    const time = now();
    for (const [id, session] of sessions) {
      if (session.deadline <= time) sessions.delete(id);
    }
    for (const [id, entry] of released) {
      if (entry.deadline <= time) released.delete(id);
    }
    const committed = [...sessions.values()].some((session) => session.phase === 'committed');
    if (committed) {
      if (!feed) {
        feedStarts++;
        feed = setInterval(() => observation++, 1_000);
      }
      phase = 'ACTIVE';
    } else if (phase === 'ACTIVE') {
      phase = 'DRAINING';
      drainingUntil = time + graceMs;
    }
    if (phase === 'DRAINING' && time >= drainingUntil) {
      phase = 'DORMANT';
      clearInterval(feed);
      feed = undefined;
      observation = 0;
    }
  }

  function health() {
    return {
      phase, pending: [...sessions.values()].filter((session) => session.phase === 'pending').length,
      active: [...sessions.values()].filter((session) => session.phase === 'committed').length,
      mockFeedConnections: Number(Boolean(feed)), feedStarts, observation, source: 'synthetic',
    };
  }

  async function handle(request: IncomingMessage, response: ServerResponse) {
    const reply = (status: number, body: object) => {
      response.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      response.end(JSON.stringify(body));
    };
    sweep();
    const { method, url } = request;
    if (method === 'GET' && url === '/.well-known/spatial-world.json') {
      return reply(200, {
        ...manifest, activation: { ...manifest.activation, idleGraceSeconds: graceMs / 1000 },
      });
    }
    if (method === 'GET' && url === '/health') return reply(200, health());

    if (method === 'POST' && url === '/v1/sessions') {
      let payload;
      try {
        let body = '';
        for await (const chunk of request) {
          body += chunk.toString();
          if (Buffer.byteLength(body) > 1024) return reply(413, { error: 'payload_too_large' });
        }
        payload = JSON.parse(body);
      } catch {
        return reply(400, { error: 'bad_json' });
      }
      if (payload?.entryPoint !== 'main' || payload?.packageVersion !== manifest.content.packageVersion) {
        return reply(422, { error: 'incompatible_entry' });
      }
      sweep();
      if (sessions.size >= 4) return reply(429, { error: 'capacity' });
      const sessionId = randomUUID();
      const session = { token: randomBytes(32).toString('base64url'), phase: 'pending', deadline: now() + pendingMs } as const;
      sessions.set(sessionId, session);
      return reply(201, { sessionId, token: session.token, phase: session.phase, leaseMs: pendingMs });
    }

    const route = /^\/v1\/sessions\/([a-f0-9-]{36})(?:\/(commit|heartbeat))?$/.exec(url ?? '');
    if (!route) return reply(404, { error: 'unknown_route' });
    const [, id, action] = route;
    const session = sessions.get(id);
    const deletion = method === 'DELETE' && !action;
    const token = session?.token ?? (deletion ? released.get(id)?.token : undefined);
    if (!token || request.headers.authorization !== `Bearer ${token}`) {
      return reply(401, { error: 'invalid_session' });
    }
    if (deletion) {
      if (session) {
        sessions.delete(id);
        if (released.size >= 128) released.delete(released.keys().next().value!);
        released.set(id, { token, deadline: now() + leaseMs });
        sweep();
      }
      return reply(200, { left: true });
    }
    if (!session || method !== 'POST' || !action) return reply(405, { error: 'unsupported_method' });
    if (action === 'heartbeat' && session.phase !== 'committed') return reply(409, { error: 'pending_session' });
    if (action === 'heartbeat' || session.phase === 'pending') session.deadline = now() + leaseMs;
    session.phase = 'committed';
    sweep();
    const { phase: runtimePhase, ...metrics } = health();
    return reply(200, {
      phase: session.phase, runtimePhase, leaseMs: Math.max(0, Math.floor(session.deadline - now())), ...metrics,
    });
  }

  const server = createServer((request, response) => {
    handle(request, response).catch(() => {
      if (!response.headersSent) response.writeHead(500);
      response.end();
    });
  });
  server.requestTimeout = 5_000;
  server.headersTimeout = 5_000;
  const timer = setInterval(sweep, sweepMs);
  server.on('close', () => {
    clearInterval(timer);
    clearInterval(feed);
    sessions.clear();
    released.clear();
  });
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.OBSERVATORY_PORT ?? 8790);
  createGateway().listen(port, '127.0.0.1', () => console.log(`Observatory fixture at http://127.0.0.1:${port}`));
}
