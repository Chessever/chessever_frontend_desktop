// Stale-while-revalidate edge cache for the public Events API.
//
// The website Worker (chessever-web) builds /api/events/* from Supabase and
// marks the responses every visitor shares with X-ChessEver-Event-Edge-TTL
// (10 s for the Current directory and live events, 600 s for other events).
// Its own cache only holds a response for that TTL, so a quiet data center
// pays the full Supabase read (about 2 s) on almost every visit, and every
// expiry under load sends a burst of misses to Postgres.
//
// This cache sits in front of it in the apex Worker. A fresh entry is
// answered at once. An expired one is still answered at once while one
// background read per isolate replaces it, so visitors never wait for
// Supabase while an entry is within its stale window. The one exception is
// the first Current read of an Events page, which may wait briefly for that
// replacement (settleBudget). The Flutter Events list reads `renderedAt` and
// refreshes a stale first page within seconds (currentDirectoryRefreshDelay
// in lib/desktop/events/event_directory.dart), which then lands on the
// replacement. An upstream failure falls back to the last good entry for a
// while instead of an error.
//
// Only what the website already declares public is stored: GET, no
// Authorization or Range, same-origin or no Origin, and a 200 JSON response
// carrying one of the two TTLs. Cookies are never forwarded upstream.

export const EVENT_API_ORIGIN = 'https://chessever.com';
const TTL_HEADER = 'X-ChessEver-Event-Edge-TTL';
const STORED_AT = 'X-ChessEver-Apex-Stored-At';
const CACHEABLE_TTLS = new Set([10, 600]);
const PATHS = new Set(['/api/events/directory', '/api/events/detail', '/api/events/resolve']);
// A broadcast's event address (/api/events/resolve?slug&id) changes only when
// the catalog is edited, yet the website reads it from Postgres on every call
// (3-5 s) and marks no TTL. Opening an event from Home or search waits for it
// before the address bar and the event's sections can be shown, so the apex
// keeps it itself: fresh for 10 minutes, then answered at once for a day
// while one read replaces it. Only a 200 with a same-site event path is kept.
const RESOLVE_PATH = '/api/events/resolve';
const RESOLVE_TTL = 600;
// Bump when the stored form changes.
const KEY_PREFIX = `${EVENT_API_ORIGIN}/.chessever-apex-cache/events/v1`;
const MAX_BODY = 4_000_000;
// Longer than the app's own 18 s read, so this cache never ends a read the
// website would still have answered. A live event's detail can take 10 s.
const UPSTREAM_TIMEOUT_MS = 25_000;
// After the stale window, a failed read may still use the last entry.
// Short, so a long outage does not keep showing old live badges.
const ERROR_GRACE_SECONDS = 300;

// The first read of an Events page (index.html's preload) names how long it
// may wait in X-ChessEver-Settle. An old Current page is the list the app
// would replace a few seconds after drawing it (it re-reads a page older than
// 20 s), moving every card under the reader. That read instead waits up to
// its budget for the replacement this cache is fetching anyway. The preload
// runs beside the app's own download, so on a first visit the wait is mostly
// hidden behind it; past the budget it still gets the old page at once.
const SETTLE_HEADER = 'X-ChessEver-Settle';
const MAX_SETTLE_MS = 4000;
// Below the app's 20 s, measured from the website's render, which can
// precede this entry's own clock by the length of a read.
const SETTLE_AFTER_SECONDS = 15;

export function settleBudget(request, path, age) {
  if (path !== '/api/events/directory' || !(age > SETTLE_AFTER_SECONDS)) return 0;
  const value = request.headers.get(SETTLE_HEADER);
  return value && /^\d{1,5}$/.test(value) ? Math.min(Number(value), MAX_SETTLE_MS) : 0;
}

// The directory's client refreshes a stale page by its renderedAt. A live
// event page has no such refresh, so it is only served briefly past its TTL.
export function staleSeconds(path, ttl) {
  if (path === '/api/events/directory') return 600;
  if (path === RESOLVE_PATH) return 86_400;
  return ttl === 10 ? 30 : 3600;
}

export function eventApiCacheKey(request) {
  if (request.method !== 'GET' || request.headers.has('Authorization') ||
      request.headers.has('Range')) return null;
  const origin = request.headers.get('Origin');
  if (origin && origin !== EVENT_API_ORIGIN) return null;
  const url = new URL(request.url);
  if (!PATHS.has(url.pathname)) return null;
  // Legacy paths (?path=) are rare redirects; only the broadcast form is kept.
  if (url.pathname === RESOLVE_PATH &&
      (!url.searchParams.get('slug') || !url.searchParams.get('id') || url.searchParams.has('path'))) {
    return null;
  }
  const query = new URLSearchParams(url.searchParams);
  query.sort();
  const search = query.toString();
  if (search.length > 1024) return null;
  // Upstream gets the query as asked; equivalent orders share one entry.
  return { path: url.pathname, upstream: `${EVENT_API_ORIGIN}${url.pathname}${url.search}`,
    key: `${KEY_PREFIX}${url.pathname}?${search}` };
}

// One background or foreground read per key per isolate.
const inflight = new Map();

async function readUpstream(site, entry) {
  const response = await site.fetch(new Request(entry.upstream, {
    headers: { Accept: 'application/json' },
    redirect: 'manual',
    signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
  }));
  const length = Number(response.headers.get('Content-Length'));
  if (Number.isFinite(length) && length > MAX_BODY) {
    await response.body?.cancel();
    throw new Error('Event API response too large');
  }
  const bytes = await response.arrayBuffer();
  if (bytes.byteLength > MAX_BODY) throw new Error('Event API response too large');
  const ttl = entry.path === RESOLVE_PATH
    ? (response.status === 200 && resolvedEventPath(bytes) ? RESOLVE_TTL : null)
    : Number(response.headers.get(TTL_HEADER));
  const type = response.headers.get('Content-Type')?.split(';')[0].trim().toLowerCase();
  const cacheable = response.status === 200 && type === 'application/json' &&
    !response.headers.has('Set-Cookie') && CACHEABLE_TTLS.has(ttl);
  // The website may answer from its own cache. Count freshness from when it
  // read Supabase, so copying between caches never renews an entry.
  const upstreamAge = Number(response.headers.get('Age'));
  const age = Number.isFinite(upstreamAge) && upstreamAge > 0 ? Math.min(upstreamAge, ttl) : 0;
  return {
    status: response.status,
    headers: [...response.headers].filter(([name]) => name.toLowerCase() !== 'age'),
    bytes,
    ttl: cacheable ? ttl : null,
    storedAt: Date.now() - age * 1000,
  };
}

function resolvedEventPath(bytes) {
  try {
    const path = JSON.parse(new TextDecoder().decode(bytes))?.path;
    return typeof path === 'string' && /^\/events\/[^/?#]+(?:\/[a-z]+)?(?:\?[^#]*)?$/.test(path);
  } catch {
    return false;
  }
}

function refresh(site, entry, cache) {
  let pending = inflight.get(entry.key);
  if (pending) return pending;
  pending = readUpstream(site, entry).then(async (result) => {
    // A broadcast that lost its event address must stop opening that page at
    // once, not after a day of stale answers. Only a server failure keeps it.
    if (entry.path === RESOLVE_PATH && result.ttl === null && result.status < 500 && cache) {
      try {
        await cache.delete(entry.key);
      } catch {
        // An unavailable cache has nothing to remove.
      }
    }
    if (result.ttl !== null && cache) {
      const headers = new Headers(result.headers);
      headers.set(STORED_AT, String(result.storedAt));
      // Resolve answers carry no TTL of their own; record the apex's.
      headers.set(TTL_HEADER, String(result.ttl));
      headers.set('Cache-Control',
        `public, max-age=${result.ttl + staleSeconds(entry.path, result.ttl) + ERROR_GRACE_SECONDS}`);
      headers.delete('Set-Cookie');
      try {
        await cache.put(entry.key, new Response(result.bytes.slice(0), { status: 200, headers }));
      } catch {
        // A full or unavailable cache still answers this read.
      }
    }
    return result;
  }).finally(() => inflight.delete(entry.key));
  inflight.set(entry.key, pending);
  return pending;
}

function answer(status, headers, body, state, age) {
  const response = new Response(body, { status, headers });
  response.headers.delete(STORED_AT);
  response.headers.set('Cache-Control', 'no-store');
  if (age !== null) response.headers.set('Age', String(Math.max(0, Math.floor(age))));
  response.headers.append('Server-Timing', `apex-cache;desc="${state}"`);
  return response;
}

function fromResult(result, state) {
  // Coalesced readers each get their own copy of the shared bytes.
  return answer(result.status, result.headers, result.bytes.slice(0), state, null);
}

// A caller's own timeout (SSR reads) ends its wait, never the shared read.
function untilAborted(promise, signal) {
  if (!signal) return promise;
  if (signal.aborted) return Promise.reject(signal.reason);
  return new Promise((resolve, reject) => {
    const abort = () => reject(signal.reason);
    signal.addEventListener('abort', abort, { once: true });
    promise.then(resolve, reject).finally(() => signal.removeEventListener('abort', abort));
  });
}

export async function cachedEventApi(request, site, ctx, cache = globalThis.caches?.default) {
  const entry = eventApiCacheKey(request);
  if (!entry) return site.fetch(request);

  let stored = null;
  if (cache) {
    try {
      stored = await cache.match(entry.key);
    } catch {
      stored = null;
    }
  }
  let age = Infinity;
  let ttl = 0;
  if (stored) {
    ttl = Number(stored.headers.get(TTL_HEADER));
    age = (Date.now() - Number(stored.headers.get(STORED_AT))) / 1000;
    if (!CACHEABLE_TTLS.has(ttl) || !Number.isFinite(age) || age < 0) {
      await stored.body?.cancel();
      stored = null;
    }
  }
  if (stored && age < ttl) return answer(200, stored.headers, stored.body, 'hit', age);
  if (stored && age < ttl + staleSeconds(entry.path, ttl)) {
    const update = refresh(site, entry, cache).catch(() => null);
    ctx?.waitUntil?.(update);
    const budget = settleBudget(request, entry.path, age);
    if (budget > 0) {
      let timer;
      const settled = await Promise.race([update, new Promise((resolve) => {
        timer = setTimeout(resolve, budget, null);
      })]);
      clearTimeout(timer);
      // Only a replacement this cache would keep; anything else, the old page.
      if (settled?.status === 200 && settled.ttl !== null) {
        await stored.body?.cancel();
        return fromResult(settled, 'settled');
      }
    }
    return answer(200, stored.headers, stored.body, 'stale', age);
  }

  try {
    // Keep the shared read alive when this caller gives up first. Without it
    // the runtime drops the read unsettled, `inflight` keeps it, and every
    // later visitor of this isolate waits on a read that never finishes.
    const read = refresh(site, entry, cache);
    ctx?.waitUntil?.(read.catch(() => null));
    const result = await untilAborted(read, request.signal);
    if (result.status < 500 || !stored) {
      await stored?.body?.cancel();
      return fromResult(result, 'miss');
    }
  } catch (error) {
    if (!stored || request.signal?.aborted) {
      await stored?.body?.cancel();
      throw error;
    }
  }
  // The website failed. Keep showing the last good list.
  return answer(200, stored.headers, stored.body, 'stale-if-error', age);
}

// A service binding stand-in whose Events API reads share the cache.
export function cachedEventSite(site, ctx) {
  return {
    fetch(request) {
      const path = new URL(request.url).pathname;
      return PATHS.has(path) ? cachedEventApi(request, site, ctx) : site.fetch(request);
    },
  };
}
