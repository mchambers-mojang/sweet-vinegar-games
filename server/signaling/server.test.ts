import * as http from 'http';
import WebSocket from 'ws';
import Database from 'better-sqlite3';
import { createServer, CreateServerOptions, createTurnProvider, IceServer, ServerBundle } from './server';
import { normalizeIceServers } from './turn';
import * as dbModule from './db';
import { openDb } from './db';

const messageQueues = new WeakMap<WebSocket, {
  queue: Record<string, unknown>[];
  resolvers: Array<(msg: Record<string, unknown>) => void>;
}>();

function connect(port: number): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://localhost:${port}`);
    const state = { queue: [] as Record<string, unknown>[], resolvers: [] as Array<(msg: Record<string, unknown>) => void> };
    messageQueues.set(ws, state);
    ws.on('message', (data: Buffer) => {
      const msg = JSON.parse(data.toString()) as Record<string, unknown>;
      if (state.resolvers.length > 0) {
        state.resolvers.shift()!(msg);
      } else {
        state.queue.push(msg);
      }
    });
    ws.on('open', () => resolve(ws));
    ws.on('error', reject);
  });
}

function nextMessage(ws: WebSocket): Promise<Record<string, unknown>> {
  const state = messageQueues.get(ws);
  if (!state) throw new Error('WebSocket not registered');
  return new Promise((resolve) => {
    if (state.queue.length > 0) {
      resolve(state.queue.shift()!);
    } else {
      state.resolvers.push(resolve);
    }
  });
}

function httpRequest(
  options: { method: string; port: number; path: string; body?: unknown }
): Promise<{ status: number; body: unknown }> {
  return new Promise((resolve, reject) => {
    const payload = options.body !== undefined ? JSON.stringify(options.body) : undefined;
    const req = http.request(
      {
        hostname: 'localhost',
        port: options.port,
        path: options.path,
        method: options.method,
        headers: payload
          ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) }
          : {},
      },
      (res) => {
        let data = '';
        res.on('data', (chunk: Buffer) => { data += chunk.toString(); });
        res.on('end', () => {
          resolve({ status: res.statusCode ?? 0, body: data ? JSON.parse(data) : null });
        });
      }
    );
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

interface ServerHandle extends ServerBundle {
  port: number;
}

async function makeServer(options?: Omit<CreateServerOptions, 'db'>): Promise<ServerHandle> {
  return new Promise((resolve) => {
    const server = createServer(0, { dbPath: ':memory:', ...options });
    server.httpServer.on('listening', () => {
      const addr = server.httpServer.address() as { port: number };
      resolve({ ...server, port: addr.port });
    });
  });
}

const TEST_UUID = '550e8400-e29b-41d4-a716-446655440000';
const TEST_UUID2 = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11';
const TEST_UUID3 = 'c2ddde11-2e2d-6001-dd8f-8dd1df502c33';

/** Seeds Alice (100s), Bob (200s), Carol invisible (50s) into sudoku:easy */
async function seedSudokuEasyScores(port: number): Promise<void> {
  await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 100 } });
  await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID2, game: 'sudoku', mode: 'easy', value: 200 } });
  await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID3, game: 'sudoku', mode: 'easy', value: 50 } });
}

describe('Signaling Server', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
  });

  afterEach(async () => {
    await server.close();
  });

  test('create → join → both receive correct SDPs', async () => {
    const creator = await connect(port);
    const joiner = await connect(port);

    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const roomCreated = await nextMessage(creator);

    expect(roomCreated.type).toBe('room_created');
    expect(typeof roomCreated.code).toBe('string');
    expect((roomCreated.code as string).length).toBe(4);
    expect(roomCreated.code).toMatch(/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}$/);

    const peerJoinedPromise = nextMessage(creator);
    joiner.send(JSON.stringify({ type: 'join', code: roomCreated.code, sdp: 'answer-sdp' }));

    const [peerJoined, roomJoined] = await Promise.all([
      peerJoinedPromise,
      nextMessage(joiner),
    ]);

    expect(peerJoined.type).toBe('peer_joined');
    expect(peerJoined.sdp).toBe('answer-sdp');
    expect(roomJoined.type).toBe('room_joined');
    expect(roomJoined.sdp).toBe('offer-sdp');

    creator.close();
    joiner.close();
  });

  test('join nonexistent code → error', async () => {
    const ws = await connect(port);
    ws.send(JSON.stringify({ type: 'join', code: 'ZZZZ', sdp: 'answer-sdp' }));
    const msg = await nextMessage(ws);

    expect(msg.type).toBe('error');
    expect(msg.message).toBe('Room not found');
    ws.close();
  });

  test('create without sdp → error', async () => {
    const ws = await connect(port);
    ws.send(JSON.stringify({ type: 'create' }));
    const msg = await nextMessage(ws);
    expect(msg.type).toBe('error');
    expect(msg.message).toBe('Missing or empty sdp');
    ws.close();
  });

  test('join without sdp → room_joined with offer (two-phase flow)', async () => {
    const creator = await connect(port);
    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const { code } = await nextMessage(creator) as { code: string };

    const joiner = await connect(port);
    joiner.send(JSON.stringify({ type: 'join', code }));
    const msg = await nextMessage(joiner);
    // Joiner receives the offer so they can create an answer
    expect(msg.type).toBe('room_joined');
    expect(msg.sdp).toBe('offer-sdp');
    creator.close();
    joiner.close();
  });

  test('answer relayed from joiner to creator', async () => {
    const creator = await connect(port);
    const joiner = await connect(port);

    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const { code } = await nextMessage(creator) as { code: string };

    // Joiner joins without SDP, gets offer
    joiner.send(JSON.stringify({ type: 'join', code }));
    await nextMessage(joiner); // room_joined

    // Joiner sends answer
    const peerJoinedPromise = nextMessage(creator);
    joiner.send(JSON.stringify({ type: 'answer', code, sdp: 'answer-sdp' }));
    const peerJoined = await peerJoinedPromise;
    expect(peerJoined.type).toBe('peer_joined');
    expect(peerJoined.sdp).toBe('answer-sdp');

    creator.close();
    joiner.close();
  });

  test('ICE from non-member → error', async () => {
    const creator = await connect(port);
    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const { code } = await nextMessage(creator) as { code: string };

    const outsider = await connect(port);
    outsider.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'evil' } }));
    const msg = await nextMessage(outsider);
    expect(msg.type).toBe('error');
    expect(msg.message).toBe('Not a member of this room');
    creator.close();
    outsider.close();
  });

  test('multiple creates from one connection are all cleaned up on disconnect', async () => {
    const creator = await connect(port);

    // Send two creates from the same connection
    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const first = await nextMessage(creator) as { code: string };
    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp-2' }));
    const second = await nextMessage(creator) as { code: string };

    creator.close();
    await new Promise((resolve) => setTimeout(resolve, 50));

    // Both rooms should now be gone
    for (const code of [first.code, second.code]) {
      const joiner = await connect(port);
      joiner.send(JSON.stringify({ type: 'join', code, sdp: 'answer-sdp' }));
      const msg = await nextMessage(joiner);
      expect(msg.type).toBe('error');
      expect(msg.message).toBe('Room not found');
      joiner.close();
    }
  });

  test('room expires after timeout', async () => {
    // Use a short expiry for this test — create a dedicated server
    const expServer = await makeServer({ roomExpiryMs: 100 });

    try {
      const creator = await connect(expServer.port);
      creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
      const roomCreated = await nextMessage(creator);
      expect(roomCreated.type).toBe('room_created');

      // Wait for expiry
      await new Promise((resolve) => setTimeout(resolve, 200));

      const joiner = await connect(expServer.port);
      joiner.send(JSON.stringify({ type: 'join', code: roomCreated.code, sdp: 'answer-sdp' }));
      const msg = await nextMessage(joiner);

      expect(msg.type).toBe('error');
      expect(msg.message).toBe('Room not found');

      creator.close();
      joiner.close();
    } finally {
      await expServer.close();
    }
  });

  test('ICE candidates are relayed to the other peer', async () => {
    const creator = await connect(port);
    const joiner = await connect(port);

    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const roomCreated = await nextMessage(creator);
    const code = roomCreated.code as string;

    const peerJoinedPromise = nextMessage(creator);
    joiner.send(JSON.stringify({ type: 'join', code, sdp: 'answer-sdp' }));
    await Promise.all([peerJoinedPromise, nextMessage(joiner)]);

    // Creator sends ICE → joiner receives it
    const joinerIcePromise = nextMessage(joiner);
    creator.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'cand1' } }));
    const joinerIce = await joinerIcePromise;
    expect(joinerIce.type).toBe('ice');
    expect((joinerIce.candidate as Record<string, unknown>).candidate).toBe('cand1');

    // Joiner sends ICE → creator receives it
    const creatorIcePromise = nextMessage(creator);
    joiner.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'cand2' } }));
    const creatorIce = await creatorIcePromise;
    expect(creatorIce.type).toBe('ice');
    expect((creatorIce.candidate as Record<string, unknown>).candidate).toBe('cand2');

    creator.close();
    joiner.close();
  });

  test('host ICE is buffered and flushed when joiner connects', async () => {
    const creator = await connect(port);

    creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const roomCreated = await nextMessage(creator);
    const code = roomCreated.code as string;

    // Host sends ICE candidates before joiner arrives
    creator.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'early-cand1' } }));
    creator.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'early-cand2' } }));

    // Small delay to ensure server processes the ICE messages
    await new Promise((resolve) => setTimeout(resolve, 50));

    // Now joiner connects — should receive buffered ICE after room_joined
    const joiner = await connect(port);
    joiner.send(JSON.stringify({ type: 'join', code }));

    // Joiner gets room_joined first
    const roomJoined = await nextMessage(joiner);
    expect(roomJoined.type).toBe('room_joined');

    // Then the buffered ICE candidates
    const ice1 = await nextMessage(joiner);
    expect(ice1.type).toBe('ice');
    expect((ice1.candidate as Record<string, unknown>).candidate).toBe('early-cand1');

    const ice2 = await nextMessage(joiner);
    expect(ice2.type).toBe('ice');
    expect((ice2.candidate as Record<string, unknown>).candidate).toBe('early-cand2');

    creator.close();
    joiner.close();
  });

  test('room expiry notifies creator with room_expired', async () => {
    const expServer = await makeServer({ roomExpiryMs: 80 });
    try {
      const creator = await connect(expServer.port);
      creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
      const roomCreated = await nextMessage(creator);
      const expired = await nextMessage(creator);
      expect(expired.type).toBe('room_expired');
      expect(expired.code).toBe(roomCreated.code);
      creator.close();
    } finally {
      await expServer.close();
    }
  });

  test('keepalive extends waiting room expiry and replies keepalive_ack', async () => {
    const expServer = await makeServer({ roomExpiryMs: 120 });
    try {
      const creator = await connect(expServer.port);
      creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
      const { code } = await nextMessage(creator) as { code: string };

      await new Promise((resolve) => setTimeout(resolve, 70));
      creator.send(JSON.stringify({ type: 'keepalive', code }));
      const ack = await nextMessage(creator);
      expect(ack.type).toBe('keepalive_ack');
      expect(ack.code).toBe(code);

      // Past original 120ms expiry, room should still exist because keepalive reset it
      await new Promise((resolve) => setTimeout(resolve, 70));
      const joiner = await connect(expServer.port);
      joiner.send(JSON.stringify({ type: 'join', code: code.toLowerCase() }));
      const joined = await nextMessage(joiner);
      expect(joined.type).toBe('room_joined');
      expect(joined.sdp).toBe('offer-sdp');

      creator.close();
      joiner.close();
    } finally {
      await expServer.close();
    }
  });

  test('matchmake pairs two clients, distributes TURN iceServers, and relays offer/answer/ICE', async () => {
    const fakeIce: IceServer[] = [
      { urls: ['stun:stun.cloudflare.com:3478', 'turn:turn.cloudflare.com:3478'], username: 'u', credential: 'p' },
    ];
    const mmServer = await makeServer({
      turnProvider: {
        isConfigured: () => true,
        getIceServers: async () => fakeIce,
      },
    });

    try {
      const p1 = await connect(mmServer.port);
      const p2 = await connect(mmServer.port);

      p1.send(JSON.stringify({ type: 'matchmake' }));
      expect((await nextMessage(p1)).type).toBe('queued');

      p2.send(JSON.stringify({ type: 'matchmake' }));
      expect((await nextMessage(p2)).type).toBe('queued');

      const [m1, m2] = await Promise.all([nextMessage(p1), nextMessage(p2)]);
      expect(m1.type).toBe('matched');
      expect(m2.type).toBe('matched');
      expect(m1.code).toBe(m2.code);
      expect(m1.role).toBe('host');
      expect(m2.role).toBe('joiner');
      expect(m1.iceServers).toEqual(fakeIce);
      expect(m2.iceServers).toEqual(fakeIce);

      const code = m1.code as string;

      // Host sends ICE before offer, then sends offer — joiner should receive offer first then buffered ICE
      p1.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'host-relay-1' } }));
      p1.send(JSON.stringify({ type: 'offer', code, sdp: 'matchmake-offer' }));

      const joined = await nextMessage(p2);
      expect(joined.type).toBe('room_joined');
      expect(joined.sdp).toBe('matchmake-offer');

      const bufferedIce = await nextMessage(p2);
      expect(bufferedIce.type).toBe('ice');
      expect((bufferedIce.candidate as Record<string, unknown>).candidate).toBe('host-relay-1');

      // Joiner sends answer and ICE -> host receives both
      p2.send(JSON.stringify({ type: 'answer', code, sdp: 'matchmake-answer' }));
      const peerJoined = await nextMessage(p1);
      expect(peerJoined.type).toBe('peer_joined');
      expect(peerJoined.sdp).toBe('matchmake-answer');

      p2.send(JSON.stringify({ type: 'ice', code, candidate: { candidate: 'joiner-relay-1' } }));
      const joinerIce = await nextMessage(p1);
      expect(joinerIce.type).toBe('ice');
      expect((joinerIce.candidate as Record<string, unknown>).candidate).toBe('joiner-relay-1');

      p1.close();
      p2.close();
    } finally {
      await mmServer.close();
    }
  });

  test('cancel_matchmake removes client from queue and skips disconnected clients', async () => {
    const p1 = await connect(port);
    const p2 = await connect(port);
    const p3 = await connect(port);

    p1.send(JSON.stringify({ type: 'matchmake' }));
    expect((await nextMessage(p1)).type).toBe('queued');
    p1.send(JSON.stringify({ type: 'cancel_matchmake' }));
    expect((await nextMessage(p1)).type).toBe('matchmake_cancelled');

    p2.send(JSON.stringify({ type: 'matchmake' }));
    expect((await nextMessage(p2)).type).toBe('queued');
    p3.send(JSON.stringify({ type: 'matchmake' }));
    expect((await nextMessage(p3)).type).toBe('queued');

    const [m2, m3] = await Promise.all([nextMessage(p2), nextMessage(p3)]);
    expect(m2.type).toBe('matched');
    expect(m3.type).toBe('matched');
    expect(m2.code).toBe(m3.code);

    p1.close();
    p2.close();
    p3.close();
  });

  test('stale matchmake queue entry times out with error', async () => {
    const mmServer = await makeServer({ matchQueueTimeoutMs: 100 });
    try {
      const p1 = await connect(mmServer.port);
      p1.send(JSON.stringify({ type: 'matchmake' }));
      expect((await nextMessage(p1)).type).toBe('queued');

      const timeoutMsg = await nextMessage(p1);
      expect(timeoutMsg.type).toBe('error');
      expect(timeoutMsg.message).toBe('Matchmaking timed out');
      p1.close();
    } finally {
      await mmServer.close();
    }
  });

  test('GET /health, GET /ice-servers, and join room_joined expose TURN config', async () => {
    const fakeIce: IceServer[] = [
      { urls: ['turn:turn.cloudflare.com:3478?transport=udp'], username: 'u', credential: 'c' },
    ];
    const tServer = await makeServer({
      turnProvider: {
        isConfigured: () => true,
        getIceServers: async () => fakeIce,
      },
    });

    try {
      const health = await httpRequest({ method: 'GET', port: tServer.port, path: '/health' });
      expect(health.status).toBe(200);
      expect((health.body as Record<string, unknown>).status).toBe('ok');
      expect((health.body as Record<string, unknown>).turn_configured).toBe(true);

      const iceRes = await httpRequest({ method: 'GET', port: tServer.port, path: '/ice-servers' });
      expect(iceRes.status).toBe(200);
      const iceBody = iceRes.body as Record<string, unknown>;
      expect(iceBody.iceServers).toEqual(fakeIce);
      expect((iceBody.capabilities as Record<string, unknown>).keepalive).toBe(true);
      expect((iceBody.capabilities as Record<string, unknown>).matchmake).toBe(true);

      const creator = await connect(tServer.port);
      const joiner = await connect(tServer.port);
      creator.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
      const { code } = await nextMessage(creator) as { code: string };
      joiner.send(JSON.stringify({ type: 'join', code }));
      const joined = await nextMessage(joiner);
      expect(joined.type).toBe('room_joined');
      expect(joined.iceServers).toEqual(fakeIce);

      creator.close();
      joiner.close();
    } finally {
      await tServer.close();
    }
  });
});

describe('Cloudflare TURN provider', () => {
  test('normalizeIceServers accepts both Cloudflare object and array formats', () => {
    const obj = { urls: ['turn:turn.cloudflare.com:3478'], username: 'u', credential: 'p' };
    expect(normalizeIceServers(obj)).toEqual([obj]);
    expect(normalizeIceServers([obj])).toEqual([obj]);
    expect(normalizeIceServers([])).toBeNull();
    expect(normalizeIceServers(null)).toBeNull();
  });

  test('returns null when credentials are not configured', async () => {
    const provider = createTurnProvider({ keyId: '', apiToken: '' });
    expect(provider.isConfigured()).toBe(false);
    expect(await provider.getIceServers()).toBeNull();
  });

  test('caches credentials until TTL expires and falls back to stale cache on error', async () => {
    let clock = 1_000;
    let calls = 0;
    let shouldFail = false;

    const fakeFetch = (async () => {
      calls += 1;
      if (shouldFail) {
        return { ok: false, status: 500, statusText: 'Server Error' } as Response;
      }
      return {
        ok: true,
        status: 200,
        statusText: 'OK',
        json: async () => ({
          iceServers: {
            urls: ['turn:turn.cloudflare.com:3478'],
            username: `user-${calls}`,
            credential: `pass-${calls}`,
          },
        }),
      } as Response;
    }) as typeof fetch;

    const errorSpy = jest.spyOn(console, 'error').mockImplementation(() => {});
    const logSpy = jest.spyOn(console, 'log').mockImplementation(() => {});
    try {
      const provider = createTurnProvider({
        keyId: 'test-key',
        apiToken: 'test-token',
        cacheTtlMs: 1_000,
        fetchImpl: fakeFetch,
        now: () => clock,
      });

      const first = await provider.getIceServers();
      expect(first).toHaveLength(1);
      expect(first![0].username).toBe('user-1');
      expect(calls).toBe(1);

      // Cached within TTL
      clock += 500;
      const second = await provider.getIceServers();
      expect(second![0].username).toBe('user-1');
      expect(calls).toBe(1);

      // Refresh after TTL expires; error falls back to stale cache
      clock += 600;
      shouldFail = true;
      const stale = await provider.getIceServers();
      expect(stale![0].username).toBe('user-1');
      expect(calls).toBe(2);

      // Succeeds when Cloudflare recovers
      shouldFail = false;
      const refreshed = await provider.getIceServers();
      expect(refreshed![0].username).toBe('user-3');
      expect(calls).toBe(3);
    } finally {
      errorSpy.mockRestore();
      logSpy.mockRestore();
    }
  });
});

describe('Profile Endpoints', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
  });

  afterEach(async () => {
    await server.close();
  });

  test('PUT /profile creates a new player — GET returns it', async () => {
    const put = await httpRequest({
      method: 'PUT',
      port,
      path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'Alice', visible: true },
    });
    expect(put.status).toBe(204);

    const get = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect(get.status).toBe(200);
    const body = get.body as Record<string, unknown>;
    expect(body.display_name).toBe('Alice');
    expect(body.visible).toBe(true);
    expect(typeof body.created_at).toBe('string');
  });

  test('PUT /profile updates existing player', async () => {
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'Alice', visible: true },
    });
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'Alicia', visible: false },
    });

    const get = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    const body = get.body as Record<string, unknown>;
    expect(body.display_name).toBe('Alicia');
    expect(body.visible).toBe(false);
  });

  test('GET /profile/:device_id returns 404 for unknown id', async () => {
    const res = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect(res.status).toBe(404);
  });

  test('PUT /profile trims whitespace from display_name', async () => {
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: '  Bob  ', visible: true },
    });
    const get = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect((get.body as Record<string, unknown>).display_name).toBe('Bob');
  });

  test('PUT /profile rejects empty display_name', async () => {
    const res = await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: '   ', visible: true },
    });
    expect(res.status).toBe(400);
  });

  test('PUT /profile rejects display_name over 20 chars', async () => {
    const res = await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'A'.repeat(21), visible: true },
    });
    expect(res.status).toBe(400);
  });

  test('PUT /profile returns 413 for body exceeding 4KB', async () => {
    const res = await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'A'.repeat(20), visible: true, junk: 'x'.repeat(4096) },
    });
    expect(res.status).toBe(413);
  });

  test('PUT /profile accepts display_name of exactly 20 chars', async () => {
    const res = await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'A'.repeat(20), visible: true },
    });
    expect(res.status).toBe(204);
  });

  test('PUT /profile rejects invalid device_id', async () => {
    const res = await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: 'not-a-uuid', display_name: 'Alice', visible: true },
    });
    expect(res.status).toBe(400);
  });

  test('GET /profile/:device_id rejects invalid device_id', async () => {
    const res = await httpRequest({ method: 'GET', port, path: '/profile/not-a-uuid' });
    expect(res.status).toBe(400);
  });

  test('PUT /profile defaults visible to true when not provided', async () => {
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'Charlie' },
    });
    const get = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect((get.body as Record<string, unknown>).visible).toBe(true);
  });

  test('GET /profile/:device_id for unknown route returns 404', async () => {
    const res = await httpRequest({ method: 'GET', port, path: '/unknown' });
    expect(res.status).toBe(404);
  });

  test('multiple players are independent', async () => {
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'PlayerOne', visible: true },
    });
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID2, display_name: 'PlayerTwo', visible: false },
    });

    const r1 = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    const r2 = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID2}` });

    expect((r1.body as Record<string, unknown>).display_name).toBe('PlayerOne');
    expect((r2.body as Record<string, unknown>).display_name).toBe('PlayerTwo');
    expect((r2.body as Record<string, unknown>).visible).toBe(false);
  });
});

describe('Score Endpoints', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
    // Seed a player profile for use in score tests
    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID, display_name: 'Alice', visible: true },
    });
  });

  afterEach(async () => {
    await server.close();
  });

  test('POST /scores accepts a valid asc (time-based) score', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 120 },
    });
    expect(res.status).toBe(200);
    const body = res.body as Record<string, unknown>;
    expect(body.accepted).toBe(true);
    expect(body.personal_best).toBe(120);
  });

  test('POST /scores accepts a valid desc (score-based) score', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'blockudoku', mode: 'standard', value: 5000 },
    });
    expect(res.status).toBe(200);
    const body = res.body as Record<string, unknown>;
    expect(body.accepted).toBe(true);
    expect(body.personal_best).toBe(5000);
  });

  test('only the accepted best supplies the puzzle code for the top and personal rows', async () => {
    const score = { device_id: TEST_UUID, game: 'crown_grid', mode: 'double_easy' };
    const submit = (value: number, puzzle_code?: string) => httpRequest({
      method: 'POST', port, path: '/scores', body: { ...score, value, puzzle_code },
    });
    const standings = async () => (await httpRequest({
      method: 'GET', port, path: `/leaderboard?game=crown_grid&mode=double_easy&device_id=${TEST_UUID}`,
    })).body;

    const first = 'CROWNGRID-0D2-9223372036854775807';
    await submit(100, first);
    await submit(100, 'CROWNGRID-0D2-5');
    await submit(110, 'CROWNGRID-0D2-6');
    expect(await standings()).toMatchObject({
      top: [{ value: 100, puzzle_code: first }], player_score: 100, player_puzzle_code: first,
    });
    await submit(90, 'CROWNGRID-0D-0');
    expect(await standings()).toMatchObject({
      top: [{ value: 90, puzzle_code: 'CROWNGRID-0D-0' }], player_puzzle_code: 'CROWNGRID-0D-0',
    });
    // An older client beats the record. Its time must not inherit the previous puzzle.
    await submit(80);
    expect(await standings()).toMatchObject({
      top: [{ value: 80, puzzle_code: null }], player_score: 80, player_puzzle_code: null,
    });
  });

  test.each([123, 'SVG1_abc', 'PIPES-4C-0', 'SUDOKU-0C-9223372036854775808', 'SUDOKU-0C-42 extra'])(
    'POST /scores rejects an invalid or unrelated puzzle code %p', async (puzzle_code) => {
      const result = await httpRequest({
        method: 'POST', port, path: '/scores',
        body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 120, puzzle_code },
      });
      expect(result.status).toBe(400);
    }
  );

  test('POST /scores upserts only when new value is better (asc: lower is better)', async () => {
    await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 300 },
    });
    // Better (lower) time — should be accepted
    const better = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 200 },
    });
    expect((better.body as Record<string, unknown>).accepted).toBe(true);
    expect((better.body as Record<string, unknown>).personal_best).toBe(200);

    // Worse (higher) time — should be rejected
    const worse = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 250 },
    });
    expect((worse.body as Record<string, unknown>).accepted).toBe(false);
    expect((worse.body as Record<string, unknown>).personal_best).toBe(200);
  });

  test('POST /scores upserts only when new value is better (desc: higher is better)', async () => {
    await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'blockudoku', mode: 'standard', value: 3000 },
    });
    // Better (higher) score — accepted
    const better = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'blockudoku', mode: 'standard', value: 5000 },
    });
    expect((better.body as Record<string, unknown>).accepted).toBe(true);
    expect((better.body as Record<string, unknown>).personal_best).toBe(5000);

    // Worse (lower) score — rejected
    const worse = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'blockudoku', mode: 'standard', value: 4000 },
    });
    expect((worse.body as Record<string, unknown>).accepted).toBe(false);
    expect((worse.body as Record<string, unknown>).personal_best).toBe(5000);
  });

  test('POST /scores rejects value below min bound', async () => {
    // sudoku:easy min is 10
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 5 },
    });
    expect(res.status).toBe(400);
  });

  test('POST /scores rejects value above max bound', async () => {
    // sudoku:easy max is 7200
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 7201 },
    });
    expect(res.status).toBe(400);
  });

  test('POST /scores accepts boundary values (min and max)', async () => {
    const atMin = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 10 },
    });
    expect(atMin.status).toBe(200);

    await httpRequest({
      method: 'PUT', port, path: '/profile',
      body: { device_id: TEST_UUID2, display_name: 'Bob', visible: true },
    });
    const atMax = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID2, game: 'sudoku', mode: 'easy', value: 7200 },
    });
    expect(atMax.status).toBe(200);
  });

  test('POST /scores accepts Evil Sudoku times', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'evil', value: 120 },
    });
    expect(res.status).toBe(200);
    expect((res.body as Record<string, unknown>).accepted).toBe(true);
  });

  test('POST /scores rejects unknown game:mode combo', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'nightmare', value: 100 },
    });
    expect(res.status).toBe(400);
  });

  test('POST /scores returns 404 for unknown device_id', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID2, game: 'sudoku', mode: 'easy', value: 120 },
    });
    expect(res.status).toBe(404);
  });

  test('POST /scores rejects invalid device_id', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: 'not-a-uuid', game: 'sudoku', mode: 'easy', value: 120 },
    });
    expect(res.status).toBe(400);
  });

  test('POST /scores rejects missing game field', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, mode: 'easy', value: 120 },
    });
    expect(res.status).toBe(400);
  });

  test('POST /scores rejects non-number value', async () => {
    const res = await httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 'fast' },
    });
    expect(res.status).toBe(400);
  });
});

describe('Delete Scores Endpoint', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID, display_name: 'Alice', visible: true } });
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID2, display_name: 'Bob', visible: true } });
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'sudoku', mode: 'easy', value: 100 } });
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'sudoku', mode: 'medium', value: 200 } });
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID2, game: 'sudoku', mode: 'easy', value: 150 } });
  });

  afterEach(async () => {
    await server.close();
  });

  test('DELETE /scores/:device_id removes all scores for that player', async () => {
    const res = await httpRequest({ method: 'DELETE', port, path: `/scores/${TEST_UUID}` });
    expect(res.status).toBe(204);

    // Alice's scores are gone — leaderboard should only show Bob
    const lb = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}` });
    const body = lb.body as Record<string, unknown>;
    const top = body.top as Array<Record<string, unknown>>;
    expect(top.length).toBe(1);
    expect(top[0].display_name).toBe('Bob');
    expect(body.player_rank).toBeNull();
    expect(body.player_score).toBeNull();
  });

  test('DELETE /scores/:device_id leaves other players\' scores intact', async () => {
    await httpRequest({ method: 'DELETE', port, path: `/scores/${TEST_UUID}` });

    const lb = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID2}` });
    const body = lb.body as Record<string, unknown>;
    expect(body.player_score).toBe(150);
  });

  test('DELETE /scores/:device_id with game and mode removes only that board', async () => {
    const res = await httpRequest({
      method: 'DELETE',
      port,
      path: `/scores/${TEST_UUID}?game=sudoku&mode=easy`,
    });
    expect(res.status).toBe(204);

    const easy = await httpRequest({
      method: 'GET',
      port,
      path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}`,
    });
    expect((easy.body as Record<string, unknown>).player_score).toBeNull();

    const medium = await httpRequest({
      method: 'GET',
      port,
      path: `/leaderboard?game=sudoku&mode=medium&device_id=${TEST_UUID}`,
    });
    expect((medium.body as Record<string, unknown>).player_score).toBe(200);
  });

  test('DELETE /scores/:device_id with purge_profile=true also removes the player profile', async () => {
    const res = await httpRequest({ method: 'DELETE', port, path: `/scores/${TEST_UUID}?purge_profile=true` });
    expect(res.status).toBe(204);

    const profile = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect(profile.status).toBe(404);
  });

  test('DELETE /scores/:device_id without purge_profile leaves the player profile', async () => {
    await httpRequest({ method: 'DELETE', port, path: `/scores/${TEST_UUID}` });

    const profile = await httpRequest({ method: 'GET', port, path: `/profile/${TEST_UUID}` });
    expect(profile.status).toBe(200);
  });

  test('DELETE /scores/:device_id returns 404 for unknown device_id', async () => {
    const res = await httpRequest({ method: 'DELETE', port, path: `/scores/${TEST_UUID3}` });
    expect(res.status).toBe(404);
  });

  test('DELETE /scores/:device_id returns 400 for invalid device_id', async () => {
    const res = await httpRequest({ method: 'DELETE', port, path: '/scores/not-a-uuid' });
    expect(res.status).toBe(400);
  });
});

describe('Leaderboard Endpoint', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
    // Seed three players
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID, display_name: 'Alice', visible: true } });
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID2, display_name: 'Bob', visible: true } });
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID3, display_name: 'Carol', visible: false } });
  });

  afterEach(async () => {
    await server.close();
  });

  test('GET /leaderboard returns top visible players and requester rank', async () => {
    // Alice: 100s, Bob: 200s, Carol (invisible): 50s
    await seedSudokuEasyScores(port);

    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}` });
    expect(res.status).toBe(200);
    const body = res.body as Record<string, unknown>;

    // Top 10 should only contain visible players (Alice and Bob)
    const top = body.top as Array<Record<string, unknown>>;
    expect(top.length).toBe(2);
    expect(top[0].display_name).toBe('Alice');   // 100s is better (lower) than Bob's 200s
    expect(top[1].display_name).toBe('Bob');

    // Alice is querying — she's rank 2 overall (Carol has 50s which is better)
    expect(body.player_rank).toBe(2);
    expect(body.player_score).toBe(100);
  });

  test('GET /leaderboard invisible player can see their own rank', async () => {
    await seedSudokuEasyScores(port);

    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID3}` });
    const body = res.body as Record<string, unknown>;

    // Carol (invisible) is rank 1 overall (50s is lowest/best)
    expect(body.player_rank).toBe(1);
    expect(body.player_score).toBe(50);

    // Top should still only show visible players (Alice, Bob)
    const top = body.top as Array<Record<string, unknown>>;
    expect(top.every((e) => e.display_name !== 'Carol')).toBe(true);
  });

  test('GET /leaderboard returns null rank/score when requester has no score', async () => {
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID2, game: 'sudoku', mode: 'easy', value: 200 } });

    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}` });
    const body = res.body as Record<string, unknown>;
    expect(body.player_rank).toBeNull();
    expect(body.player_score).toBeNull();
  });

  test('GET /leaderboard top ranks are dense (no gaps from invisible players)', async () => {
    await seedSudokuEasyScores(port);

    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}` });
    const top = (res.body as Record<string, unknown>).top as Array<Record<string, unknown>>;

    // Top visible ranks should be 1, 2 (not 2, 3 skipping the invisible rank 1)
    expect(top[0].rank).toBe(1);
    expect(top[1].rank).toBe(2);
  });

  test('GET /leaderboard returns 400 for missing game param', async () => {
    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?mode=easy&device_id=${TEST_UUID}` });
    expect(res.status).toBe(400);
  });

  test('GET /leaderboard returns 400 for missing mode param', async () => {
    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&device_id=${TEST_UUID}` });
    expect(res.status).toBe(400);
  });

  test('GET /leaderboard returns 400 for missing device_id param', async () => {
    const res = await httpRequest({ method: 'GET', port, path: '/leaderboard?game=sudoku&mode=easy' });
    expect(res.status).toBe(400);
  });

  test('GET /leaderboard returns 400 for unknown game:mode', async () => {
    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=nightmare&device_id=${TEST_UUID}` });
    expect(res.status).toBe(400);
  });

  test('GET /leaderboard returns 400 for invalid device_id', async () => {
    const res = await httpRequest({ method: 'GET', port, path: '/leaderboard?game=sudoku&mode=easy&device_id=not-a-uuid' });
    expect(res.status).toBe(400);
  });

  test('GET /leaderboard returns empty top when no scores submitted', async () => {
    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=sudoku&mode=easy&device_id=${TEST_UUID}` });
    expect(res.status).toBe(200);
    const body = res.body as Record<string, unknown>;
    expect((body.top as unknown[]).length).toBe(0);
    expect(body.player_rank).toBeNull();
    expect(body.player_score).toBeNull();
  });
});

import { BOARD_CONFIG } from './db';

describe('Logic Games Integration — leaderboard registry', () => {
  const NEW_KEYS = [
    'crown_grid:easy', 'crown_grid:medium', 'crown_grid:hard', 'crown_grid:expert', 'crown_grid:master',
    'crown_grid:double_easy', 'crown_grid:double_medium', 'crown_grid:double_hard',
    'charge_grid:easy', 'charge_grid:medium', 'charge_grid:hard',
    'bridges:starter', 'bridges:challenge', 'bridges:hard', 'bridges:expert',
    'slitherlink:starter', 'slitherlink:challenge', 'slitherlink:hard', 'slitherlink:expert',
    'skyscrapers:starter', 'skyscrapers:challenge', 'skyscrapers:hard',
    'calcudoku:4', 'calcudoku:5', 'calcudoku:6', 'calcudoku:7',
    'eclipse_grid:4', 'eclipse_grid:6', 'eclipse_grid:8', 'eclipse_grid:10',
    'number_path:easy', 'number_path:medium', 'number_path:hard', 'number_path:expert',
    'akari:5', 'akari:7', 'akari:9', 'akari:11', 'akari:13',
    'islands:5', 'islands:7', 'islands:9',
    'tents:5', 'tents:7', 'tents:9',
    'harbor:5', 'harbor:7', 'harbor:9', 'harbor:10',
    'crosslights:starter', 'crosslights:tricky', 'crosslights:challenge', 'crosslights:detours',
    'crosslights:expert', 'crosslights:master',
    'crosslights:classic_hard', 'crosslights:classic_expert', 'crosslights:classic_master', 'crosslights:detours_challenge',
    'parcel_post:starter', 'parcel_post:tricky', 'parcel_post:challenge', 'parcel_post:hard', 'parcel_post:expert',
    'aquarium:5', 'aquarium:7', 'aquarium:9', 'aquarium:11',
    'domino_weave:6', 'domino_weave:7', 'domino_weave:8',
    'domino_weave:9', 'domino_weave:10', 'domino_weave:11', 'domino_weave:12',
    'minesweeper:6', 'minesweeper:9', 'minesweeper:12',
    'pipes:4', 'pipes:6', 'pipes:8',
    'pipes:torus_4', 'pipes:torus_6', 'pipes:torus_8',
    'pipes:split_4', 'pipes:split_6', 'pipes:split_8',
    'sudoku:mini',
    'shikaku:shapes_5', 'shikaku:shapes_7', 'shikaku:shapes_8',
    'shikaku:shapes_10', 'shikaku:shapes_12', 'shikaku:shapes_15',
    'shikaku:perimeter_5', 'shikaku:perimeter_7', 'shikaku:perimeter_8',
    'shikaku:perimeter_10', 'shikaku:perimeter_12', 'shikaku:perimeter_15',
  ];

  test('all new game:mode boards are registered', () => {
    for (const key of NEW_KEYS) {
      expect(BOARD_CONFIG[key]).toBeDefined();
    }
  });

  test('new time-based boards sort ascending with sane bounds', () => {
    for (const key of NEW_KEYS) {
      const cfg = BOARD_CONFIG[key];
      expect(cfg.sort).toBe('asc');
      expect(cfg.min).toBeGreaterThanOrEqual(0);
      expect(cfg.max).toBeGreaterThan(cfg.min);
    }
  });

  test('BOARD_CONFIG keys are unique', () => {
    const keys = Object.keys(BOARD_CONFIG);
    expect(new Set(keys).size).toBe(keys.length);
  });

  test('existing legacy boards remain intact', () => {
    expect(BOARD_CONFIG['sudoku:easy']).toBeDefined();
    expect(BOARD_CONFIG['shikaku:5']).toBeDefined();
    expect(BOARD_CONFIG['blockudoku:standard'].sort).toBe('desc');
    // Standard Shikaku sizes must stay distinct from Shapes variants.
    expect(BOARD_CONFIG['shikaku:5']).not.toBe(BOARD_CONFIG['shikaku:shapes_5']);
    // Classic Pipes sizes must stay distinct from Torus variants.
    expect(BOARD_CONFIG['pipes:4']).not.toBe(BOARD_CONFIG['pipes:torus_4']);
  });
});

describe('Logic Games Integration — score submission', () => {
  let server: ServerHandle;
  let port: number;

  beforeEach(async () => {
    server = await makeServer();
    port = server.port;
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID, display_name: 'Alice', visible: true } });
    await httpRequest({ method: 'PUT', port, path: '/profile', body: { device_id: TEST_UUID2, display_name: 'Bob', visible: true } });
  });

  afterEach(async () => {
    await server.close();
  });

  test('accepts valid scores for each new distinct game', async () => {
    const cases = [
      { game: 'crown_grid', mode: 'expert', value: 90 },
      { game: 'charge_grid', mode: 'easy', value: 20 },
      { game: 'charge_grid', mode: 'medium', value: 45 },
      { game: 'charge_grid', mode: 'hard', value: 75 },
      { game: 'eclipse_grid', mode: '4', value: 15 },
      { game: 'number_path', mode: 'easy', value: 30 },
      { game: 'akari', mode: '9', value: 120 },
      { game: 'akari', mode: '11', value: 240 },
      { game: 'akari', mode: '13', value: 360 },
      { game: 'aquarium', mode: '7', value: 65 },
      { game: 'aquarium', mode: '9', value: 130 },
      { game: 'aquarium', mode: '11', value: 240 },
      { game: 'domino_weave', mode: '6', value: 35 },
      { game: 'domino_weave', mode: '7', value: 55 },
      { game: 'domino_weave', mode: '8', value: 90 },
      { game: 'domino_weave', mode: '9', value: 110 },
      { game: 'domino_weave', mode: '10', value: 130 },
      { game: 'domino_weave', mode: '11', value: 155 },
      { game: 'domino_weave', mode: '12', value: 180 },
      { game: 'minesweeper', mode: '6', value: 25 },
      { game: 'minesweeper', mode: '9', value: 75 },
      { game: 'minesweeper', mode: '12', value: 190 },
      { game: 'pipes', mode: '4', value: 18 },
      { game: 'pipes', mode: '6', value: 52 },
      { game: 'pipes', mode: '8', value: 140 },
      { game: 'pipes', mode: 'torus_4', value: 22 },
      { game: 'pipes', mode: 'torus_6', value: 64 },
      { game: 'pipes', mode: 'torus_8', value: 165 },
      { game: 'pipes', mode: 'split_4', value: 21 },
      { game: 'pipes', mode: 'split_6', value: 66 },
      { game: 'pipes', mode: 'split_8', value: 155 },
    ];
    for (const c of cases) {
      const res = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, ...c } });
      expect(res.status).toBe(200);
      expect((res.body as Record<string, unknown>).accepted).toBe(true);
    }
  });

  test.each([
    { game: 'akari', minimums: { '11': 12, '13': 16 } },
    { game: 'harbor', minimums: { '5': 2, '7': 4, '9': 8, '10': 10 } },
    { game: 'crosslights', minimums: {
      starter: 0.1, tricky: 0.2, challenge: 0.3, detours: 0.5, expert: 0.6, master: 0.7,
      classic_hard: 0.4, classic_expert: 0.5, classic_master: 0.6, detours_challenge: 0.4,
    } },
    { game: 'parcel_post', minimums: { starter: 0.25, tricky: 0.5, challenge: 0.75, hard: 1, expert: 1.25 } },
  ])('keeps separate $game mode records in fractional seconds', async ({ game, minimums }) => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game, mode, value },
    });
    for (const [mode, min] of Object.entries(minimums)) {
      expect((await submit(mode, min - 0.01)).status).toBe(400);
      expect((await submit(mode, 3601)).status).toBe(400);
      expect((await submit(mode, 3600)).body).toMatchObject({ accepted: true });
      expect((await submit(mode, min)).body).toMatchObject({ accepted: true });
      expect((await submit(mode, min + 0.01)).body).toMatchObject({ accepted: false, personal_best: min });
    }
    expect((await submit(game === 'parcel_post' ? 'master' : 'hard', 30)).status).toBe(400);
    expect((await submit('2', 30)).status).toBe(400);
  });

  test.each(['islands', 'tents'])('separates %s board sizes and checks their time bounds', async game => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game, mode, value },
    });
    expect((await submit('5', 18)).body).toMatchObject({ accepted: true });
    expect((await submit('7', 54)).body).toMatchObject({ accepted: true });
    expect((await submit('9', 120)).body).toMatchObject({ accepted: true });
    expect((await submit('5', 25)).body).toMatchObject({ accepted: false, personal_best: 18 });
    expect((await submit('5', 1)).status).toBe(400);
    expect((await submit('7', 3)).status).toBe(400);
    expect((await submit('9', 7)).status).toBe(400);
    expect((await submit('9', 3601)).status).toBe(400);
    expect((await submit('11', 90)).status).toBe(400);
  });

  test.each([
    { game: 'bridges', modes: ['starter', 'challenge', 'hard', 'expert'], invalid: 'master' },
    { game: 'slitherlink', modes: ['starter', 'challenge', 'hard', 'expert'], invalid: 'master' },
    { game: 'skyscrapers', modes: ['starter', 'challenge', 'hard'], invalid: 'expert' },
  ])('separates $game difficulties and checks their time bounds', async ({ game, modes, invalid }) => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game, mode, value },
    });
    for (let i = 0; i < modes.length; i++) {
      expect((await submit(modes[i], 20 + i * 30)).body).toMatchObject({ accepted: true });
    }
    expect((await submit('starter', 30)).body).toMatchObject({ accepted: false, personal_best: 20 });
    expect((await submit('challenge', 1)).status).toBe(400);
    expect((await submit('hard', 7)).status).toBe(400);
    if (modes.includes('expert')) {
      expect((await submit('expert', 11)).status).toBe(400);
    }
    expect((await submit('starter', 3601)).status).toBe(400);
    expect((await submit(invalid, 120)).status).toBe(400);
  });

  test.each([
    { game: 'minesweeper', modes: ['6', '9', '12'] },
    { game: 'pipes', modes: ['4', '6', '8'] },
    { game: 'pipes', modes: ['torus_4', 'torus_6', 'torus_8'] },
    { game: 'pipes', modes: ['split_4', 'split_6', 'split_8'] },
  ])('separates $game sizes and checks their time bounds', async ({ game, modes }) => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game, mode, value },
    });
    expect((await submit(modes[0], 20)).body).toMatchObject({ accepted: true });
    expect((await submit(modes[1], 60)).body).toMatchObject({ accepted: true });
    expect((await submit(modes[2], 120)).body).toMatchObject({ accepted: true });
    expect((await submit(modes[0], 30)).body).toMatchObject({ accepted: false, personal_best: 20 });
    expect((await submit(modes[0], 1)).status).toBe(400);
    expect((await submit(modes[2], 5)).status).toBe(400);
    expect((await submit(modes[2], 3601)).status).toBe(400);
    expect((await submit('99', 60)).status).toBe(400);
  });

  test('separates calcudoku board sizes and checks their time bounds', async () => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'calcudoku', mode, value },
    });
    expect((await submit('4', 18)).body).toMatchObject({ accepted: true });
    expect((await submit('5', 42)).body).toMatchObject({ accepted: true });
    expect((await submit('6', 95)).body).toMatchObject({ accepted: true });
    expect((await submit('7', 160)).body).toMatchObject({ accepted: true });
    expect((await submit('4', 25)).body).toMatchObject({ accepted: false, personal_best: 18 });
    expect((await submit('4', 1)).status).toBe(400);
    expect((await submit('7', 9)).status).toBe(400);
    expect((await submit('6', 3601)).status).toBe(400);
    expect((await submit('8', 120)).status).toBe(400);
  });

  test('keeps Double Crown times separate from Classic for the same player and tier', async () => {
    const submit = (mode: string, value: number) => httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'crown_grid', mode, value },
    });
    for (const tier of ['easy', 'medium', 'hard']) {
      expect((await submit(tier, 30)).body).toMatchObject({ accepted: true });
      expect((await submit(`double_${tier}`, 90)).body).toMatchObject({ accepted: true });
      expect((await submit(tier, 45)).body).toMatchObject({ accepted: false, personal_best: 30 });
    }
    expect((await submit('master', 14)).status).toBe(400);
    expect((await submit('master', 3601)).status).toBe(400);
    expect((await submit('master', 120)).body).toMatchObject({ accepted: true });
    expect((await submit('master', 15)).body).toMatchObject({ accepted: true });
    expect((await submit('double_hard', 120)).body).toMatchObject({ accepted: false, personal_best: 90 });
    expect((await submit('double_expert', 120)).status).toBe(400);
  });

  test('keeps mixed Sudoku scores separate and rejects incompatible rules', async () => {
    const submit = (mode: string) => httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'sudoku', mode, value: 120 },
    });
    for (const mode of ['x_hard', 'thermo_medium', 'kropki_easy', 'x_thermo_kropki_medium', 'antiknight_x_thermo_kropki_expert', 'antiking_thermo_easy']) {
      const result = await submit(mode);
      expect(result.status).toBe(200);
      expect(result.body).toMatchObject({ accepted: true });
    }
    for (const mode of ['mini_x_easy', 'killer_thermo_easy', 'thermo_x_hard', 'x_evil']) {
      expect((await submit(mode)).status).toBe(400);
    }
  });

  test('accepts Mini Sudoku and Shikaku Shapes mode scores', async () => {
    const mini = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'sudoku', mode: 'mini', value: 60 } });
    expect(mini.status).toBe(200);
    const shapes = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'shikaku', mode: 'shapes_10', value: 45 } });
    expect(shapes.status).toBe(200);
  });

  test('accepts only supported Shikaku Perimeters sizes and time ranges', async () => {
    const submit = (size: number, value: number) => httpRequest({
      method: 'POST', port, path: '/scores',
      body: { device_id: TEST_UUID, game: 'shikaku', mode: `perimeter_${size}`, value },
    });
    for (const [size, min] of [[5, 3], [7, 5], [8, 8], [10, 10], [12, 15], [15, 20]]) {
      expect((await submit(size, min - 1)).status).toBe(400);
      expect((await submit(size, 3601)).status).toBe(400);
      expect((await submit(size, 3600)).body).toMatchObject({ accepted: true });
      expect((await submit(size, min)).body).toMatchObject({ accepted: true });
    }
    expect((await submit(9, 60)).status).toBe(400);
  });

  test('rejects scores below the min bound for a new board', async () => {
    // crown_grid:expert min is 12
    const res = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'crown_grid', mode: 'expert', value: 1 } });
    expect(res.status).toBe(400);
  });

  test('rejects scores above the max bound for a new board', async () => {
    // number_path:easy max is 3600
    const res = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'number_path', mode: 'easy', value: 3601 } });
    expect(res.status).toBe(400);
  });

  test('keeps the better (lower) time for a new time-based board', async () => {
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'eclipse_grid', mode: '8', value: 100 } });
    const worse = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'eclipse_grid', mode: '8', value: 150 } });
    expect((worse.body as Record<string, unknown>).accepted).toBe(false);
    expect((worse.body as Record<string, unknown>).personal_best).toBe(100);
    const better = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'eclipse_grid', mode: '8', value: 80 } });
    expect((better.body as Record<string, unknown>).accepted).toBe(true);
    expect((better.body as Record<string, unknown>).personal_best).toBe(80);
  });

  test('rejects an unknown mode for a new game', async () => {
    const res = await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'crown_grid', mode: 'impossible', value: 60 } });
    expect(res.status).toBe(400);
  });

  test('ranks new-board times ascending (fastest first)', async () => {
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID, game: 'number_path', mode: 'hard', value: 120 } });
    await httpRequest({ method: 'POST', port, path: '/scores', body: { device_id: TEST_UUID2, game: 'number_path', mode: 'hard', value: 60 } });
    const res = await httpRequest({ method: 'GET', port, path: `/leaderboard?game=number_path&mode=hard&device_id=${TEST_UUID}` });
    const top = (res.body as Record<string, unknown>).top as Array<Record<string, unknown>>;
    expect(top[0].display_name).toBe('Bob');   // 60s beats 120s
    expect(top[1].display_name).toBe('Alice');
  });
});

import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { isMountPoint, JOURNAL_MODE } from './db';

/** Returns the mount-point warning messages captured from stderr during fn(). */
function captureMountPointWarnings(fn: () => void): string[] {
  const stderrSpy = jest.spyOn(process.stderr, 'write').mockImplementation(() => true);
  try {
    fn();
    return (stderrSpy.mock.calls as unknown[][])
      .map((args) => String(args[0]))
      .filter((msg) => msg.includes('is not a mount point'));
  } finally {
    stderrSpy.mockRestore();
  }
}

test('existing score databases keep their records without inventing a puzzle code', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'svtest-'));
  const dbPath = path.join(tmp, 'scores.db');
  try {
    const legacy = new Database(dbPath);
    legacy.exec(`
      CREATE TABLE scores (device_id TEXT, game TEXT, mode TEXT, value REAL, submitted_at TEXT,
        PRIMARY KEY (device_id, game, mode));
      INSERT INTO scores VALUES ('player', 'pipes', '4', 50, datetime('now'));
    `);
    legacy.close();
    captureMountPointWarnings(() => {
      const db = openDb(dbPath);
      try {
        dbModule.upsertPlayer(db, 'player', 'Alice', 1);
        expect(dbModule.getLeaderboard(db, 'pipes', '4', 'player').top).toMatchObject([{ value: 50, puzzle_code: null }]);
        dbModule.upsertScore(db, 'player', 'pipes', '4', 45, 'PIPES-4C-42');
        expect(dbModule.getLeaderboard(db, 'pipes', '4', 'player').player_puzzle_code).toBe('PIPES-4C-42');
      } finally {
        db.close();
      }
    });
  } finally {
    fs.rmSync(tmp, { recursive: true });
  }
});

describe('openDb — mount point validation', () => {
  test('isMountPoint returns false for a regular subdirectory', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'svtest-'));
    try {
      expect(isMountPoint(tmp)).toBe(false);
    } finally {
      fs.rmSync(tmp, { recursive: true });
    }
  });

  test('isMountPoint returns false when directory does not exist', () => {
    expect(isMountPoint('/nonexistent/path/xyz')).toBe(false);
  });

  test('openDb with :memory: does not write a mount warning to stderr', () => {
    const warnings = captureMountPointWarnings(() => {
      const db = openDb(':memory:');
      db.close();
    });
    expect(warnings.length).toBe(0);
  });

  test('openDb with a regular filesystem path writes a mount warning to stderr', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'svtest-'));
    const dbPath = path.join(tmp, 'test.db');
    let warnings: string[];
    try {
      warnings = captureMountPointWarnings(() => {
        const db = openDb(dbPath);
        db.close();
      });
    } finally {
      fs.rmSync(tmp, { recursive: true });
    }
    expect(warnings.length).toBeGreaterThan(0);
    expect(warnings[0]).toContain(tmp);
  });

  test('JOURNAL_MODE is a valid SQLite journal mode', () => {
    const valid = ['DELETE', 'TRUNCATE', 'PERSIST', 'MEMORY', 'WAL', 'OFF'];
    expect(valid).toContain(JOURNAL_MODE);
  });
});

function waitForListening(server: ServerBundle): Promise<number> {
  return new Promise((resolve) => {
    if (server.httpServer.listening) {
      resolve((server.httpServer.address() as { port: number }).port);
      return;
    }
    server.httpServer.once('listening', () => {
      resolve((server.httpServer.address() as { port: number }).port);
    });
  });
}

describe('Server disposal seam (close)', () => {
  test('close() terminates active WebSocket clients, stops HTTP/WS servers, and is idempotent', async () => {
    const server = createServer(0, { dbPath: ':memory:' });
    const port = await waitForListening(server);

    const client = await connect(port);
    client.send(JSON.stringify({ type: 'create', sdp: 'offer-sdp' }));
    const created = await nextMessage(client);
    expect(created.type).toBe('room_created');

    const clientClosed = new Promise<void>((resolve) => {
      client.once('close', () => resolve());
    });

    // Concurrent calls share the same shutdown sequence and never reject.
    await Promise.all([server.close(), server.close()]);
    await clientClosed;

    // Sequential repeat call is also a safe no-op.
    await expect(server.close()).resolves.toBeUndefined();
    expect(server.httpServer.listening).toBe(false);
    expect(server.wss.clients.size).toBe(0);

    await expect(
      httpRequest({ method: 'GET', port, path: '/health' })
    ).rejects.toThrow();
  });

  test('close() closes internally opened SQLite DB when options.db is omitted', async () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'svclose-'));
    const dbPath = path.join(tmp, 'owned.db');
    const openSpy = jest.spyOn(dbModule, 'openDb');
    const stderrSpy = jest.spyOn(process.stderr, 'write').mockImplementation(() => true);

    try {
      const server = createServer(0, { dbPath });
      const port = await waitForListening(server);

      expect(openSpy).toHaveBeenCalledWith(dbPath);
      const ownedDb = openSpy.mock.results[0].value as Database.Database;
      expect(ownedDb.open).toBe(true);

      // Exercise the owned DB via HTTP before closing.
      const putRes = await httpRequest({
        method: 'PUT',
        port,
        path: '/profile',
        body: { device_id: TEST_UUID, display_name: 'Owner', visible: true },
      });
      expect(putRes.status).toBe(204);

      await server.close();
      expect(ownedDb.open).toBe(false);
    } finally {
      stderrSpy.mockRestore();
      openSpy.mockRestore();
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  test('close() closes internally opened DB when options are completely omitted', async () => {
    const realOpenDb = dbModule.openDb;
    let openedDb: Database.Database | null = null;
    const openSpy = jest.spyOn(dbModule, 'openDb').mockImplementation(() => {
      openedDb = realOpenDb(':memory:');
      return openedDb;
    });

    try {
      const server = createServer(0);
      await waitForListening(server);

      expect(openSpy).toHaveBeenCalledTimes(1);
      expect(openedDb).not.toBeNull();
      expect(openedDb!.open).toBe(true);

      await server.close();
      expect(openedDb!.open).toBe(false);
    } finally {
      openSpy.mockRestore();
      if (openedDb && (openedDb as Database.Database).open) {
        (openedDb as Database.Database).close();
      }
    }
  });

  test('close() leaves a caller-injected options.db open for caller ownership', async () => {
    const injectedDb = openDb(':memory:');
    try {
      const server = createServer(0, { db: injectedDb });
      const port = await waitForListening(server);

      const putRes = await httpRequest({
        method: 'PUT',
        port,
        path: '/profile',
        body: { device_id: TEST_UUID, display_name: 'Injected', visible: true },
      });
      expect(putRes.status).toBe(204);

      await server.close();
      expect(server.httpServer.listening).toBe(false);
      expect(injectedDb.open).toBe(true);
      expect(dbModule.getPlayer(injectedDb, TEST_UUID)?.display_name).toBe('Injected');
    } finally {
      if (injectedDb.open) injectedDb.close();
    }
  });
});
