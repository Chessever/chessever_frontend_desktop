// Stale-while-revalidate cache for an event page's SEO head.
//
// The browser's Events document carries the website's title, description,
// canonical and JSON-LD, which loadPageDocument reads by rendering the
// Next.js page. That read took about 2 s and held the whole HTML response,
// so the loader and Flutter itself started late on every visit. The head
// changes rarely, so a stored copy answers at once and one background read
// per isolate replaces it once it is older than FRESH_SECONDS.

const KEY_PREFIX = 'https://chessever.com/.chessever-apex-cache/event-head/v1';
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

export async function cachedEventHead(source, load, ctx, cache = globalThis.caches?.default) {
  const key = `${KEY_PREFIX}${source.pathname}${source.search}`;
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
