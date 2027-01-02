// Stale-while-revalidate cache for a public page's SEO head.
//
// The browser's Events, Watch, player and other public documents carry the website's title,
// description, canonical and JSON-LD, which loadPageDocument reads by
// rendering the Next.js page. That read took about 2 s and held the whole
// HTML response, so the loader and Flutter itself started late on every
// visit. The head changes rarely, so a stored copy answers at once and one
// background read per isolate replaces it once it is older than
// FRESH_SECONDS. A read that finds the page withdrawn (the website's own 404)
// removes the copy; a failed one keeps it.

const KEY_BASE = 'https://chessever.com/.chessever-apex-cache';
// One key space per page family; the event one predates the others.
const KEY_PREFIXES = {
  event: `${KEY_BASE}/event-head/v2`,
  // Earlier ItemLists included a URL even when the profile is suppressed.
  country: `${KEY_BASE}/country-head/v4`,
  watch: `${KEY_BASE}/watch-head/v1`,
  // The phone's Events link (isAppEventsHeadPath).
  page: `${KEY_BASE}/page-head/v1`,
  // A browser's other public pages, keyed by the document's own address.
  document: `${KEY_BASE}/document-head/v4`,
  // A browser's player profile: its head and the preview header markup.
  player: `${KEY_BASE}/player-head/v1`,
};
const STORED_AT = 'X-ChessEver-Apex-Stored-At';
const FRESH_SECONDS = 300;
const STALE_SECONDS = 86_400;
const COUNTRY_SECONDS = 6 * 3600;
const MAX_BODY = 1_000_000;

const inflight = new Map();

// Store only a complete head. A failed or missing read is never kept. Only
// a player entry keeps its preview markup (a small profile header).
function storable(result, kind) {
  return Boolean(result?.head) && !result.missing && (kind === 'player' || !result.markup);
}

function refresh(key, load, cache, lifetime, kind) {
  let pending = inflight.get(key);
  if (pending) return pending;
  pending = load().then(async (result) => {
    if (cache && result?.gone) {
      try {
        await cache.delete(key);
      } catch {
        // An unavailable cache has nothing to remove.
      }
    }
    if (cache && storable(result, kind)) {
      const body = JSON.stringify(result);
      if (body.length <= MAX_BODY) {
        try {
          await cache.put(key, new Response(body, {
            headers: {
              'Content-Type': 'application/json',
              'Cache-Control': `public, max-age=${lifetime}`,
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

// A browser's Events document has no use for a head it must wait for: with
// `fallback`, a cold entry answers with it at once and fills in behind.
// `current` is for a crawler, which indexes what it is given and may not be
// back for weeks: past FRESH_SECONDS it waits for the replacement.
export function cachedEventHead(source, load, ctx, cache = globalThis.caches?.default, fallback, current) {
  return cachedPageHead('event', source, load, ctx, cache, fallback, current);
}

/** The head of a Watch page: Streams, About, Creators and its languages. */
export function isWatchHeadPath(pathname) {
  return /^\/watch(?:\/(?:streams|about|creators(?:\/language\/[a-z]+(?:-[a-z]+){0,4})?))?$/.test(pathname);
}

/** The phone's Events link and its periods. Their head took 1.3-2.6 s. */
export function isAppEventsHeadPath(pathname) {
  return /^\/app\/events(?:\/(?:current|past|upcoming))?$/.test(pathname);
}

export async function cachedPageHead(kind, source, load, ctx, cache = globalThis.caches?.default, fallback, current = false) {
  const key = `${KEY_PREFIXES[kind]}${source.pathname}${source.search}`;
  const country = kind === 'country';
  const lifetime = country ? COUNTRY_SECONDS : FRESH_SECONDS + STALE_SECONDS;
  if (!cache || key.length > 2048) return fallback ?? load();
  let stored = null;
  try {
    const response = await cache.match(key);
    if (response) {
      const age = (Date.now() - Number(response.headers.get(STORED_AT))) / 1000;
      const value = await response.json();
      if (Number.isFinite(age) && age >= 0 && age < lifetime && storable(value, kind)) {
        stored = { age, value };
      }
    }
  } catch {
    stored = null;
  }
  if (!stored) {
    const pending = refresh(key, load, cache, lifetime, kind);
    // A cold country visit can start Flutter while the full SEO head fills.
    if (!fallback || !ctx?.waitUntil) return pending;
    ctx.waitUntil(pending.catch(() => null));
    return fallback;
  }
  const event = kind === 'event';
  if (event && current) {
    // Crawlers index what they are given; never hand back an unverified event head.
    const update = refresh(key, load, cache, lifetime, kind).catch(() => null);
    ctx?.waitUntil?.(update);
    const result = await update;
    // A failed read keeps the stored head, as it does for a browser.
    if (result?.gone || storable(result, kind)) return result;
    return stored.value;
  }
  if (!country && (event || stored.age >= FRESH_SECONDS)) {
    const update = refresh(key, load, cache, lifetime, kind).catch(() => null);
    ctx?.waitUntil?.(update);
    if (current) {
      const result = await update;
      // A failed read keeps the stored head, as it does for a browser.
      if (result?.gone || storable(result, kind)) return result;
    }
  }
  return stored.value;
}
