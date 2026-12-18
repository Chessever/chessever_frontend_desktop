// Stale-while-revalidate cache for a public page's SEO head.
//
// The browser's Events and Watch documents carry the website's title,
// description, canonical and JSON-LD, which loadPageDocument reads by
// rendering the Next.js page. That read took about 2 s and held the whole
// HTML response, so the loader and Flutter itself started late on every
// visit. The head changes rarely, so a stored copy answers at once and one
// background read per isolate replaces it once it is older than
// FRESH_SECONDS.

const KEY_BASE = 'https://chessever.com/.chessever-apex-cache';
// One key space per page family; the event one predates the others.
const KEY_PREFIXES = {
  event: `${KEY_BASE}/event-head/v1`,
  watch: `${KEY_BASE}/watch-head/v1`,
};
const STORED_AT = 'X-ChessEver-Apex-Stored-At';
const FRESH_SECONDS = 300;
const STALE_SECONDS = 86_400;
const MAX_BODY = 1_000_000;

const inflight = new Map();

// Store only a complete head. A failed or missing read is never kept.
function storable(result) {
  return Boolean(result?.head) && !result.missing && !result.markup;
}

function refresh(key, load, cache) {
  let pending = inflight.get(key);
  if (pending) return pending;
  pending = load().then(async (result) => {
    if (cache && storable(result)) {
      const body = JSON.stringify(result);
      if (body.length <= MAX_BODY) {
        try {
          await cache.put(key, new Response(body, {
            headers: {
              'Content-Type': 'application/json',
              'Cache-Control': `public, max-age=${FRESH_SECONDS + STALE_SECONDS}`,
              [STORED_AT]: String(Date.now()),
            },
          }));
        } catch {
          // The read still answers this document.
        }
      }
    }
    return result;
  }).finally(() => inflight.delete(key));
  inflight.set(key, pending);
  return pending;
}

export function cachedEventHead(source, load, ctx, cache = globalThis.caches?.default) {
  return cachedPageHead('event', source, load, ctx, cache);
}

/** The head of a Watch page: Streams, About, Creators and its languages. */
export function isWatchHeadPath(pathname) {
  return /^\/watch(?:\/(?:streams|about|creators(?:\/language\/[a-z]+(?:-[a-z]+){0,4})?))?$/.test(pathname);
}

export async function cachedPageHead(kind, source, load, ctx, cache = globalThis.caches?.default) {
  const key = `${KEY_PREFIXES[kind]}${source.pathname}${source.search}`;
  if (!cache || key.length > 2048) return load();
  let stored = null;
  try {
    const response = await cache.match(key);
    if (response) {
      const age = (Date.now() - Number(response.headers.get(STORED_AT))) / 1000;
      const value = await response.json();
      if (Number.isFinite(age) && age >= 0 && age < FRESH_SECONDS + STALE_SECONDS && storable(value)) {
        stored = { age, value };
      }
    }
  } catch {
    stored = null;
  }
  if (!stored) return refresh(key, load, cache);
  if (stored.age >= FRESH_SECONDS) {
    ctx?.waitUntil?.(refresh(key, load, cache).catch(() => null));
  }
  return stored.value;
}
