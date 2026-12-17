import * as http from 'http';
import { WebSocketServer, WebSocket } from 'ws';
import { IceServer } from './turn';

export const VALID_CHARS = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
export const CODE_LENGTH = 4;
export const MAX_ROOMS = 100;
export const DEFAULT_ROOM_EXPIRY_MS = 60_000;
export const DEFAULT_MATCH_QUEUE_TIMEOUT_MS = 5 * 60_000;
export const MAX_BUFFERED_ICE = 20;

export interface Room {
  code: string;
  creatorSdp: string;
  creator: WebSocket;
  joiner?: WebSocket;
  timer: ReturnType<typeof setTimeout> | null;
  pendingIceForJoiner: object[];  // ICE from host before joiner arrives or offer is sent
  pendingIceForCreator: object[]; // ICE from joiner before creator receives answer
  offerSentToJoiner?: boolean;
}

export interface QueueEntry {
  ws: WebSocket;
  timestamp: number;
}

export interface AttachSignalingOptions {
  rooms: Map<string, Room>;
  roomExpiryMs: number;
  matchQueue?: QueueEntry[];
  matchQueueTimeoutMs?: number;
  getIceServers?: () => Promise<IceServer[] | null>;
}

export function generateCode(existing: Map<string, unknown>): string {
  let code: string;
  do {
    code = Array.from({ length: CODE_LENGTH }, () =>
      VALID_CHARS[Math.floor(Math.random() * VALID_CHARS.length)]
    ).join('');
  } while (existing.has(code));
  return code;
}

function send(ws: WebSocket, data: object): void {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(data));
  }
}

function normalizeCode(raw: unknown): string {
  return typeof raw === 'string' ? raw.trim().toUpperCase() : '';
}

/**
 * Attaches a WebSocket signaling server to the given HTTP server.
 * Manages room creation, joining, matchmaking, offer/answer forwarding,
 * room keepalive, ICE relay, and optional TURN iceServers distribution.
 * Returns the WebSocketServer instance.
 */
export function attachSignaling(
  httpServer: http.Server,
  options: AttachSignalingOptions
): WebSocketServer {
  const { rooms, roomExpiryMs } = options;
  const matchQueue = options.matchQueue ?? [];
  const matchQueueTimeoutMs = options.matchQueueTimeoutMs ?? DEFAULT_MATCH_QUEUE_TIMEOUT_MS;
  const getIceServers = options.getIceServers ?? (async () => null);
  const connectionRooms = new WeakMap<WebSocket, Set<string>>();

  function trackRoom(ws: WebSocket, code: string): void {
    let owned = connectionRooms.get(ws);
    if (!owned) {
      owned = new Set<string>();
      connectionRooms.set(ws, owned);
    }
    owned.add(code);
  }

  function deleteRoom(code: string): void {
    const room = rooms.get(code);
    if (room) {
      if (room.timer) clearTimeout(room.timer);
      rooms.delete(code);
    }
  }

  function scheduleRoomExpiry(room: Room): void {
    if (room.timer) clearTimeout(room.timer);
    room.timer = setTimeout(() => {
      const current = rooms.get(room.code);
      if (!current || current !== room || current.joiner) return;
      rooms.delete(room.code);
      send(room.creator, { type: 'room_expired', code: room.code });
    }, roomExpiryMs);
  }

  function removeFromQueue(ws: WebSocket): void {
    const idx = matchQueue.findIndex((entry) => entry.ws === ws);
    if (idx !== -1) matchQueue.splice(idx, 1);
  }

  function findSingleCreatorRoom(ws: WebSocket): Room | null {
    const owned = connectionRooms.get(ws);
    if (!owned) return null;
    for (const code of owned) {
      const room = rooms.get(code);
      if (room && room.creator === ws) return room;
    }
    return null;
  }

  async function tryMatch(): Promise<void> {
    while (matchQueue.length >= 2) {
      const hostEntry = matchQueue.shift()!;
      const joinerEntry = matchQueue.shift()!;

      if (hostEntry.ws.readyState !== WebSocket.OPEN) {
        if (joinerEntry.ws.readyState === WebSocket.OPEN) matchQueue.unshift(joinerEntry);
        continue;
      }
      if (joinerEntry.ws.readyState !== WebSocket.OPEN) {
        matchQueue.unshift(hostEntry);
        continue;
      }
      if (rooms.size >= MAX_ROOMS) {
        send(hostEntry.ws, { type: 'error', message: 'Server full' });
        send(joinerEntry.ws, { type: 'error', message: 'Server full' });
        continue;
      }

      const code = generateCode(rooms);
      const room: Room = {
        code,
        creatorSdp: '',
        creator: hostEntry.ws,
        joiner: joinerEntry.ws,
        timer: null,
        pendingIceForJoiner: [],
        pendingIceForCreator: [],
        offerSentToJoiner: false,
      };
      rooms.set(code, room);
      trackRoom(hostEntry.ws, code);
      trackRoom(joinerEntry.ws, code);

      const iceServers = await getIceServers();

      // Re-verify sockets stayed open while TURN credentials were fetched.
      if (
        hostEntry.ws.readyState !== WebSocket.OPEN ||
        joinerEntry.ws.readyState !== WebSocket.OPEN
      ) {
        deleteRoom(code);
        if (hostEntry.ws.readyState === WebSocket.OPEN) {
          matchQueue.unshift({ ws: hostEntry.ws, timestamp: Date.now() });
        }
        if (joinerEntry.ws.readyState === WebSocket.OPEN) {
          matchQueue.unshift({ ws: joinerEntry.ws, timestamp: Date.now() });
        }
        continue;
      }

      const matchPayload = iceServers ? { iceServers } : { iceServers: null };
      send(hostEntry.ws, { type: 'matched', code, role: 'host', ...matchPayload });
      send(joinerEntry.ws, { type: 'matched', code, role: 'joiner', ...matchPayload });
    }
  }

  const pruneIntervalMs = Math.min(30_000, Math.max(50, Math.floor(matchQueueTimeoutMs / 2)));
  const queuePruneTimer = setInterval(() => {
    const now = Date.now();
    for (let i = matchQueue.length - 1; i >= 0; i--) {
      if (now - matchQueue[i].timestamp > matchQueueTimeoutMs) {
        const entry = matchQueue[i];
        matchQueue.splice(i, 1);
        send(entry.ws, { type: 'error', message: 'Matchmaking timed out' });
      }
    }
  }, pruneIntervalMs);
  queuePruneTimer.unref();

  const wss = new WebSocketServer({ server: httpServer, maxPayload: 16384 });

  wss.on('close', () => {
    clearInterval(queuePruneTimer);
    for (const code of Array.from(rooms.keys())) {
      deleteRoom(code);
    }
    matchQueue.length = 0;
  });

  wss.on('connection', (ws: WebSocket) => {
    // Track all rooms this connection owns so every room is cleaned up on disconnect,
    // even if the client sent multiple `create` messages.
    const myRoomCodes = new Set<string>();
    connectionRooms.set(ws, myRoomCodes);

    ws.on('message', (raw: Buffer) => {
      let msg: Record<string, unknown>;
      try {
        msg = JSON.parse(raw.toString()) as Record<string, unknown>;
      } catch {
        send(ws, { type: 'error', message: 'Invalid JSON' });
        return;
      }

      switch (msg.type) {
        case 'create': {
          if (typeof msg.sdp !== 'string' || !msg.sdp) {
            send(ws, { type: 'error', message: 'Missing or empty sdp' });
            return;
          }
          if (rooms.size >= MAX_ROOMS) {
            send(ws, { type: 'error', message: 'Server full' });
            return;
          }
          const code = generateCode(rooms);
          const room: Room = {
            code,
            creatorSdp: msg.sdp,
            creator: ws,
            timer: null,
            pendingIceForJoiner: [],
            pendingIceForCreator: [],
            offerSentToJoiner: false,
          };
          rooms.set(code, room);
          scheduleRoomExpiry(room);
          myRoomCodes.add(code);
          send(ws, { type: 'room_created', code });
          break;
        }

        case 'keepalive': {
          const code = normalizeCode(msg.code);
          const room = rooms.get(code);
          if (!room) {
            send(ws, { type: 'error', message: 'Room not found' });
            return;
          }
          if (ws !== room.creator) {
            send(ws, { type: 'error', message: 'Only the creator can keep a room alive' });
            return;
          }
          if (!room.joiner) {
            scheduleRoomExpiry(room);
          }
          send(ws, { type: 'keepalive_ack', code });
          break;
        }

        case 'join': {
          const code = normalizeCode(msg.code);
          const room = rooms.get(code);
          if (!room) {
            send(ws, { type: 'error', message: 'Room not found' });
            return;
          }
          if (room.joiner) {
            send(ws, { type: 'error', message: 'Room already full' });
            return;
          }
          if (room.timer) {
            clearTimeout(room.timer);
            room.timer = null;
          }
          room.joiner = ws;
          room.offerSentToJoiner = true;
          myRoomCodes.add(code);

          const answerSdp = typeof msg.sdp === 'string' && msg.sdp ? msg.sdp : null;
          const bufferedIce = room.pendingIceForJoiner;
          room.pendingIceForJoiner = [];

          void getIceServers().then((iceServers) => {
            if (ws.readyState !== WebSocket.OPEN) return;
            // Send creator's offer (plus TURN credentials when available) to joiner
            const payload: Record<string, unknown> = {
              type: 'room_joined',
              code,
              sdp: room.creatorSdp,
            };
            if (iceServers) {
              payload.iceServers = iceServers;
            }
            send(ws, payload);
            // Flush any ICE candidates from host that arrived before joiner
            for (const ice of bufferedIce) {
              send(ws, { type: 'ice', candidate: ice });
            }
            // If joiner included an answer SDP, forward it to creator immediately
            if (answerSdp) {
              send(room.creator, { type: 'peer_joined', sdp: answerSdp });
            }
          });
          break;
        }

        case 'matchmake': {
          removeFromQueue(ws);
          matchQueue.push({ ws, timestamp: Date.now() });
          send(ws, { type: 'queued' });
          void tryMatch();
          break;
        }

        case 'cancel_matchmake': {
          removeFromQueue(ws);
          send(ws, { type: 'matchmake_cancelled' });
          break;
        }

        case 'offer': {
          if (typeof msg.sdp !== 'string' || !msg.sdp) {
            send(ws, { type: 'error', message: 'Missing or empty sdp' });
            return;
          }
          const code = normalizeCode(msg.code);
          const offerRoom = code ? rooms.get(code) : findSingleCreatorRoom(ws);
          if (!offerRoom) {
            send(ws, { type: 'error', message: 'Room not found' });
            return;
          }
          if (ws !== offerRoom.creator) {
            send(ws, { type: 'error', message: 'Only the creator can send an offer' });
            return;
          }
          offerRoom.creatorSdp = msg.sdp;
          if (offerRoom.joiner) {
            offerRoom.offerSentToJoiner = true;
            send(offerRoom.joiner, { type: 'room_joined', code: offerRoom.code, sdp: msg.sdp });
            for (const ice of offerRoom.pendingIceForJoiner) {
              send(offerRoom.joiner, { type: 'ice', candidate: ice });
            }
            offerRoom.pendingIceForJoiner = [];
          }
          break;
        }

        case 'ice': {
          const code = normalizeCode(msg.code);
          const room = rooms.get(code);
          if (!room) {
            send(ws, { type: 'error', message: 'Room not found' });
            return;
          }
          if (ws !== room.creator && ws !== room.joiner) {
            send(ws, { type: 'error', message: 'Not a member of this room' });
            return;
          }
          if (ws === room.creator) {
            if (room.joiner && room.offerSentToJoiner) {
              send(room.joiner, { type: 'ice', candidate: msg.candidate });
            } else if (room.pendingIceForJoiner.length < MAX_BUFFERED_ICE) {
              room.pendingIceForJoiner.push(msg.candidate as object);
            }
          } else {
            if (room.creator) {
              send(room.creator, { type: 'ice', candidate: msg.candidate });
            } else if (room.pendingIceForCreator.length < MAX_BUFFERED_ICE) {
              room.pendingIceForCreator.push(msg.candidate as object);
            }
          }
          break;
        }

        case 'answer': {
          // Joiner sends answer SDP after receiving the offer via room_joined
          if (typeof msg.sdp !== 'string' || !msg.sdp) {
            send(ws, { type: 'error', message: 'Missing or empty sdp' });
            return;
          }
          const code = normalizeCode(msg.code);
          const answerRoom = rooms.get(code);
          if (!answerRoom) {
            send(ws, { type: 'error', message: 'Room not found' });
            return;
          }
          if (ws !== answerRoom.joiner) {
            send(ws, { type: 'error', message: 'Only the joiner can send an answer' });
            return;
          }
          send(answerRoom.creator, { type: 'peer_joined', sdp: msg.sdp });
          for (const ice of answerRoom.pendingIceForCreator) {
            send(answerRoom.creator, { type: 'ice', candidate: ice });
          }
          answerRoom.pendingIceForCreator = [];
          break;
        }

        default:
          send(ws, { type: 'error', message: 'Unknown message type' });
      }
    });

    ws.on('close', () => {
      removeFromQueue(ws);
      for (const code of myRoomCodes) {
        deleteRoom(code);
      }
    });
  });

  return wss;
}
