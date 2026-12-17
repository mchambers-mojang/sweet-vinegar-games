import * as http from 'http';
import { WebSocketServer } from 'ws';
import Database from 'better-sqlite3';
import { DEFAULT_DB_PATH, openDb } from './db';
import {
  Room,
  QueueEntry,
  DEFAULT_ROOM_EXPIRY_MS,
  DEFAULT_MATCH_QUEUE_TIMEOUT_MS,
  attachSignaling,
  generateCode,
  VALID_CHARS,
  CODE_LENGTH,
  MAX_ROOMS,
  MAX_BUFFERED_ICE,
} from './signaling';
import { MAX_BODY_BYTES, handleLeaderboardRequest } from './leaderboard';
import { IceServer, TurnProvider, createTurnProvider } from './turn';

export {
  VALID_CHARS,
  CODE_LENGTH,
  MAX_ROOMS,
  DEFAULT_ROOM_EXPIRY_MS,
  DEFAULT_MATCH_QUEUE_TIMEOUT_MS,
  MAX_BUFFERED_ICE,
  MAX_BODY_BYTES,
  generateCode,
  createTurnProvider,
};
export type { Room, QueueEntry, IceServer, TurnProvider };

export interface ServerBundle {
  wss: WebSocketServer;
  httpServer: http.Server;
}

export interface CreateServerOptions {
  roomExpiryMs?: number;
  matchQueueTimeoutMs?: number;
  db?: Database.Database;
  turnProvider?: TurnProvider;
}

const PORT = parseInt(process.env.PORT ?? '8080', 10);

export function createServer(
  port: number,
  options: CreateServerOptions = {}
): ServerBundle {
  const roomExpiryMs = options.roomExpiryMs ?? DEFAULT_ROOM_EXPIRY_MS;
  const matchQueueTimeoutMs = options.matchQueueTimeoutMs ?? DEFAULT_MATCH_QUEUE_TIMEOUT_MS;
  const db = options.db ?? openDb(DEFAULT_DB_PATH);
  const turnProvider = options.turnProvider ?? createTurnProvider();
  const rooms = new Map<string, Room>();
  const matchQueue: QueueEntry[] = [];
  let wssRef: WebSocketServer | null = null;

  const httpServer = http.createServer((req, res) => {
    const url = req.url ?? '/';
    if (req.method === 'GET' && (url === '/' || url === '/health')) {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(
        JSON.stringify({
          status: 'ok',
          clients: wssRef ? wssRef.clients.size : 0,
          rooms: rooms.size,
          queue: matchQueue.length,
          turn_configured: turnProvider.isConfigured(),
        })
      );
      return;
    }

    if (req.method === 'GET' && url === '/ice-servers') {
      void turnProvider.getIceServers().then((iceServers) => {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(
          JSON.stringify({
            iceServers: iceServers ?? [],
            capabilities: {
              keepalive: true,
              matchmake: true,
            },
          })
        );
      });
      return;
    }

    if (handleLeaderboardRequest(db, req, res)) return;
    res.writeHead(404, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  const wss = attachSignaling(httpServer, {
    rooms,
    roomExpiryMs,
    matchQueue,
    matchQueueTimeoutMs,
    getIceServers: () => turnProvider.getIceServers(),
  });
  wssRef = wss;

  httpServer.listen(port);
  return { wss, httpServer };
}

if (require.main === module) {
  const { httpServer } = createServer(PORT);
  httpServer.on('listening', () => {
    console.log(`Signaling server listening on port ${PORT}`);
  });
}
