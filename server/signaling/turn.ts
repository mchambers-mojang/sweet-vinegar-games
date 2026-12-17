export interface IceServer {
  urls: string | string[];
  username?: string;
  credential?: string;
}

export interface TurnProvider {
  isConfigured(): boolean;
  getIceServers(): Promise<IceServer[] | null>;
}

export interface TurnProviderOptions {
  keyId?: string;
  apiToken?: string;
  cacheTtlMs?: number;
  credentialTtlSeconds?: number;
  fetchImpl?: typeof fetch;
  now?: () => number;
}

export const DEFAULT_TURN_CACHE_TTL_MS = 12 * 60 * 60 * 1000; // 12 hours
export const DEFAULT_TURN_CREDENTIAL_TTL_SECONDS = 86_400; // 24 hours

/**
 * Normalizes Cloudflare's TURN response into an array of RTCIceServer entries.
 * Cloudflare's /credentials/generate endpoint returns an object for `iceServers`,
 * while some endpoints return an array; Godot's WebRTCPeerConnection expects an array.
 */
export function normalizeIceServers(raw: unknown): IceServer[] | null {
  if (Array.isArray(raw)) {
    const valid = raw.filter(
      (entry): entry is IceServer =>
        Boolean(entry) && typeof entry === 'object' && 'urls' in (entry as Record<string, unknown>)
    );
    return valid.length > 0 ? valid : null;
  }
  if (raw && typeof raw === 'object' && 'urls' in (raw as Record<string, unknown>)) {
    return [raw as IceServer];
  }
  return null;
}

/**
 * Creates a cached Cloudflare Calls TURN credential provider.
 * Returns null from getIceServers() when credentials are not configured.
 */
export function createTurnProvider(options: TurnProviderOptions = {}): TurnProvider {
  const keyId = options.keyId ?? process.env.CLOUDFLARE_TURN_KEY_ID ?? '';
  const apiToken = options.apiToken ?? process.env.CLOUDFLARE_TURN_API_TOKEN ?? '';
  const cacheTtlMs = options.cacheTtlMs ?? DEFAULT_TURN_CACHE_TTL_MS;
  const credentialTtlSeconds = options.credentialTtlSeconds ?? DEFAULT_TURN_CREDENTIAL_TTL_SECONDS;
  const fetchImpl = options.fetchImpl ?? fetch;
  const now = options.now ?? (() => Date.now());

  let cache: IceServer[] | null = null;
  let fetchedAt = 0;
  let inFlight: Promise<IceServer[] | null> | null = null;

  function isConfigured(): boolean {
    return Boolean(keyId && apiToken);
  }

  async function refreshCredentials(): Promise<IceServer[] | null> {
    try {
      const res = await fetchImpl(
        `https://rtc.live.cloudflare.com/v1/turn/keys/${keyId}/credentials/generate`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${apiToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ ttl: credentialTtlSeconds }),
        }
      );

      if (!res.ok) {
        console.error(`[TURN] Cloudflare API error: ${res.status} ${res.statusText}`);
        return cache;
      }

      const data = (await res.json()) as { iceServers?: unknown };
      const normalized = normalizeIceServers(data.iceServers);
      if (!normalized) {
        console.error('[TURN] Cloudflare API returned unexpected iceServers payload');
        return cache;
      }

      cache = normalized;
      fetchedAt = now();
      console.log('[TURN] Refreshed Cloudflare TURN credentials');
      return cache;
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error(`[TURN] Failed to fetch credentials: ${message}`);
      return cache;
    }
  }

  async function getIceServers(): Promise<IceServer[] | null> {
    if (!isConfigured()) {
      return null;
    }

    if (cache && now() - fetchedAt < cacheTtlMs) {
      return cache;
    }

    if (!inFlight) {
      inFlight = refreshCredentials().finally(() => {
        inFlight = null;
      });
    }
    return inFlight;
  }

  return { isConfigured, getIceServers };
}
