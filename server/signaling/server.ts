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
  /**
   * Idempotently shuts down the WebSocket server (terminating any open client
   * sockets), closes the HTTP server, and closes the SQLite database if it was
   * opened internally by `createServer()`. Caller-injected `options.db`
   * instances remain open and owned by the caller.
   */
  close: () => Promise<void>;
}

export interface CreateServerOptions {
  roomExpiryMs?: number;
  matchQueueTimeoutMs?: number;
  /**
   * Externally owned SQLite database. When provided, `ServerBundle.close()`
   * leaves this database open for the caller to manage. When omitted,
   * `createServer()` opens its own database (at `dbPath ?? DEFAULT_DB_PATH`)
   * and closes it during `close()`.
   */
  db?: Database.Database;
  dbPath?: string;
  turnProvider?: TurnProvider;
}

const PORT = parseInt(process.env.PORT ?? '8080', 10);

export function createServer(
  port: number,
  options: CreateServerOptions = {}
): ServerBundle {
  const roomExpiryMs = options.roomExpiryMs ?? DEFAULT_ROOM_EXPIRY_MS;
  const matchQueueTimeoutMs = options.matchQueueTimeoutMs ?? DEFAULT_MATCH_QUEUE_TIMEOUT_MS;
  const ownsDb = options.db === undefined;
  const db = options.db ?? openDb(options.dbPath ?? DEFAULT_DB_PATH);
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

  let closePromise: Promise<void> | null = null;

  function close(): Promise<void> {
    if (closePromise) return closePromise;

    closePromise = (async () => {
      try {
        await new Promise<void>((resolve, reject) => {
          wss.close((err) => {
            if (err && err.message !== 'The server is not running') {
              reject(err);
              return;
            }
            resolve();
          });
          for (const client of wss.clients) {
            client.terminate();
          }
        });

        await new Promise<void>((resolve, reject) => {
          httpServer.close((err) => {
            const code = (err as NodeJS.ErrnoException | undefined)?.code;
            if (err && code !== 'ERR_SERVER_NOT_RUNNING') {
              reject(err);
              return;
            }
            resolve();
          });
          if (typeof httpServer.closeIdleConnections === 'function') {
            httpServer.closeIdleConnections();
          }
        });
      } finally {
        if (ownsDb && db.open) {
          db.close();
        }
      }
    })();

    return closePromise;
  }

  httpServer.listen(port);
  return { wss, httpServer, close };
}

if (require.main === module) {
  const server = createServer(PORT);
  server.httpServer.on('listening', () => {
    console.log(`Signaling server listening on port ${PORT}`);
  });

  const shutdown = (signal: NodeJS.Signals): void => {
    console.log(`Received ${signal}, shutting down signaling server...`);
    void server.close().then(
      () => process.exit(0),
      (err) => {
        console.error('Error during signaling server shutdown:', err);
        process.exit(1);
      }
    );
  };

  process.once('SIGINT', () => shutdown('SIGINT'));
  process.once('SIGTERM', () => shutdown('SIGTERM'));
}
