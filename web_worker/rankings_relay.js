const PATH = /^\/_rankings(\/api\/chess-players\/(?:federations|search|memorial|player\/[1-9][0-9]{0,15}\/editorial|category\/[a-z0-9-]{1,64}|country\/[A-Z]{3}(?:\/(?:overview|news))?))$/;
const ARTICLE_EVENTS = /^\/_rankings(\/api\/news\/[1-9][0-9]{0,15}\/events)$/;
const POSITION_SEARCH = /^\/_rankings(\/api\/games\/search)$/;
const WATCH_PATH = '/_rankings/watch';
const CREATORS_PATH = /^\/_rankings(\/watch\/creators(?:\/language\/[a-z]+(?:-[a-z]+){0,4})?)$/;
const CREATORS_API_PATH = '/_rankings/api/watch/creators';
const LANGUAGE_SLUG = /^[a-z]+(?:-[a-z]+){0,4}$/;

// The Watch and Creators pages are rendered by the website on every request
// (about 3 s each, measured 2026-12-16), and half of each page is the
// website's own script payload, which the app never reads. The website's
// Creators JSON (/api/watch/creators) answers in 1-1.7 s even from its own
// cache. A copy of each (pages without their <script> elements) is kept in
// this colo's edge cache: one fresh for
// DIRECTORY_FRESH_MS is served as is; one up to DIRECTORY_STALE_MS old is
// served at once while a single background read replaces it (so its live
// marks are never more than a few minutes old); an older one, or none, is
// read before answering. The cache holds a copy for DIRECTORY_KEEP_MS, and an
// old copy is served only when the website cannot be read.
export const DIRECTORY_FRESH_MS = 30_000;
export const DIRECTORY_STALE_MS = 5 * 60_000;
export const DIRECTORY_KEEP_MS = 24 * 60 * 60_000;
const STORED_AT = 'X-Directory-Stored-At';
const pendingDirectoryReads = new Map();

/** The page without its <script> elements: what the app parses. */
export function stripDirectoryScripts(page) {
  return page.replace(/<script\b[^>]*>[\s\S]*?<\/script\s*>/gi, '');
}

/** What a cached directory is read as and served as. */
export const DIRECTORY_PAGE = {
  accept: 'text/html',
  type: 'text/plain; charset=utf-8',
  read: stripDirectoryScripts,
};
export const DIRECTORY_JSON = {
  accept: 'application/json',
  type: 'application/json; charset=utf-8',
  read: body => body,
};

function directoryBody(body, format) {
  return new Response(body, { headers: {
    'Content-Type': format.type,
    'X-Content-Type-Options': 'nosniff',
  } });
}

async function readDirectory(destination, site, format) {
  const response = await site.fetch(new Request(destination, {
    method: 'GET',
    redirect: 'manual',
    headers: { Accept: format.accept },
  }));
  if (response.ok && response.headers.get('Content-Type')?.startsWith(format.accept)) {
    return { page: format.read(await response.text()) };
  }
  return { status: response.status === 404 ? 404 : 502 };
}

async function storeDirectory(cache, key, page, now, format) {
  try {
    await cache?.put(key, new Response(page, { headers: {
      'Content-Type': format.type,
      'Cache-Control': 'public, max-age=' + DIRECTORY_KEEP_MS / 1000,
      [STORED_AT]: String(now),
    } }));
  } catch {
    // A cache write failure must not drop a page that was read.
  }
}

/**
 * One read per page per isolate at a time; the others wait for it. Every
 * caller hands the read to ctx.waitUntil, so it outlives the request that
 * started it and always settles (a cancelled read would otherwise stay in
 * pendingDirectoryReads for the life of the isolate).
 */
function refreshDirectory(destination, site, cache, key, now, ctx, format) {
  const id = destination.toString();
  let pending = pendingDirectoryReads.get(id);
  if (!pending) {
    pending = readDirectory(destination, site, format)
      .then(async result => {
        if (result.page !== undefined) await storeDirectory(cache, key, result.page, now(), format);
        return result;
      }, () => ({ status: 502 }))
      .finally(() => pendingDirectoryReads.delete(id));
    pendingDirectoryReads.set(id, pending);
  }
  if (ctx?.waitUntil) ctx.waitUntil(pending);
  return pending;
}

export async function cachedDirectory(destination, site, ctx, host, {
  cache = globalThis.caches?.default,
  now = Date.now,
  format = DIRECTORY_PAGE,
} = {}) {
  // Keyed by the serving host, so a test deployment never shares pages with
  // production.
  const key = new Request(`https://${host}/_rankings/directory-cache/v1${destination.pathname}${destination.search}`);
  let cached;
  try {
    cached = await cache?.match(key);
  } catch {
    // Edge cache reads can fail independently of the website.
  }
  const storedAt = Number(cached?.headers.get(STORED_AT));
  const age = Number.isFinite(storedAt) && storedAt > 0 ? now() - storedAt : Infinity;
  if (cached && age < DIRECTORY_STALE_MS) {
    if (age >= DIRECTORY_FRESH_MS) {
      refreshDirectory(destination, site, cache, key, now, ctx, format);
    }
    return directoryBody(cached.body, format);
  }
  const result = await refreshDirectory(destination, site, cache, key, now, ctx, format);
  if (result.page !== undefined) return directoryBody(result.page, format);
  // An expired copy still beats an error while the website is down.
  if (cached) return directoryBody(cached.body, format);
  return new Response(null, { status: result.status });
}

export async function relayRankings(request, url, site, searchLimiter, ctx) {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  if (url.pathname === CREATORS_API_PATH) {
    // Defaults are dropped and the rest set in one order, so equal filters
    // share one cached copy.
    const destination = new URL('/api/watch/creators', 'https://chessever.com');
    const allowed = {
      language: value => value === 'all' || (value.length <= 48 && LANGUAGE_SLUG.test(value)),
      gender: value => ['all', 'women', 'men'].includes(value),
      activity: value => ['active', 'all'].includes(value),
    };
    const defaults = { language: 'all', gender: 'all', activity: 'active' };
    for (const key of url.searchParams.keys()) {
      if (!(key in allowed)) return new Response('Not found', { status: 404 });
    }
    for (const key of Object.keys(allowed)) {
      const values = url.searchParams.getAll(key);
      if (values.length > 1 || (values.length && !allowed[key](values[0]))) {
        return new Response('Invalid creator filters', { status: 400 });
      }
      if (values.length && values[0] !== defaults[key]) destination.searchParams.set(key, values[0]);
    }
    if (request.method === 'HEAD') return new Response(null, { headers: { 'Content-Type': DIRECTORY_JSON.type } });
    return cachedDirectory(destination, site, ctx, url.host, { format: DIRECTORY_JSON });
  }
  const creators = CREATORS_PATH.exec(url.pathname);
  const watch = url.pathname === WATCH_PATH && url.search === '';
  if (watch || (creators && creators[1].length <= 96)) {
    const destination = new URL(watch ? '/watch' : creators[1], 'https://chessever.com');
    for (const [key, value] of url.searchParams) {
      if (!['q', 'gender', 'activity'].includes(key)) {
        return new Response('Not found', { status: 404 });
      }
      if (destination.searchParams.has(key) ||
          (key === 'q' && (value.length > 160 || /[\x00-\x1f]/.test(value))) ||
          (key === 'gender' && !['women', 'men'].includes(value)) ||
          (key === 'activity' && value !== 'all')) {
        return new Response('Invalid creator filters', { status: 400 });
      }
      destination.searchParams.set(key, value);
    }
    if (request.method === 'GET') return cachedDirectory(destination, site, ctx, url.host);
    try {
      const response = await site.fetch(new Request(destination, {
        method: request.method,
        redirect: 'manual',
        headers: { Accept: 'text/html' },
      }));
      if (response.ok && response.headers.get('Content-Type')?.startsWith('text/html')) {
        return new Response(response.body, { headers: {
          'Content-Type': 'text/plain; charset=utf-8',
          'X-Content-Type-Options': 'nosniff',
        } });
      }
      if (response.status === 404) return new Response(null, { status: 404 });
    } catch {
      // A failure leaves the app's directory retry action available.
    }
    return new Response(null, { status: 502 });
  }
  const articleEvents = ARTICLE_EVENTS.exec(url.pathname);
  const positionSearch = POSITION_SEARCH.exec(url.pathname);
  const match = articleEvents ?? positionSearch ?? PATH.exec(url.pathname);
  if (!match) return new Response('Not found', { status: 404 });
  const destination = new URL(match[1], 'https://chessever.com');
  const route = destination.pathname.split('/')[3];
  if (positionSearch) {
    const fen = url.searchParams.getAll('fen');
    const pages = url.searchParams.getAll('page');
    if (fen.length !== 1 || !fen[0].trim() || fen[0].length > 256 ||
        pages.length > 1 || (pages.length && (!/^(0|[1-9]\d{0,2})$/.test(pages[0]) || Number(pages[0]) > 200))) {
      return new Response('Invalid query', { status: 400 });
    }
    destination.searchParams.set('fen', fen[0]);
    if (pages.length) destination.searchParams.set('page', pages[0]);
  }
  const allowed = articleEvents || positionSearch ? [] : {
    federations: [],
    memorial: [],
    player: [],
    search: ['q'],
    category: ['scope', 'cursor', 'limit', 'q'],
    country: destination.pathname.endsWith('/news')
      ? ['page']
      : destination.pathname.endsWith('/overview')
        ? ['list', 'scope']
        : ['list', 'scope', 'cursor', 'q'],
  }[route];
  for (const key of allowed) {
    const value = url.searchParams.get(key);
    if (value !== null) {
      if (value.length > (key === 'cursor' ? 512 : 160)) {
        return new Response('Invalid query', { status: 400 });
      }
      destination.searchParams.set(key, value);
    }
  }

  // Only ranked matches require extra work to find their unfiltered positions.
  // Limit at the app edge, before the service binding drops client headers.
  if ((route === 'category' || route === 'country') && destination.searchParams.has('q')) {
    const ip = request.headers.get('CF-Connecting-IP');
    if (ip && searchLimiter) {
      const { success } = await searchLimiter.limit({key: 'ranking-search:' + ip});
      if (!success) return Response.json({error: 'Too many searches'}, {
        status: 429, headers: {'Retry-After': '60', 'Cache-Control': 'no-store'},
      });
    }
  }
  let upstream;
  try {
    upstream = await site.fetch(new Request(destination, {
      method: request.method,
      redirect: 'manual',
      headers: { Accept: 'application/json' },
    }));
  } catch {
    return new Response(null, { status: 502 });
  }
  const contentType = upstream.headers.get('Content-Type');
  if (!contentType?.startsWith('application/json') ||
      (upstream.status >= 300 && upstream.status < 400)) {
    return new Response(null, { status: 502 });
  }

  const headers = {
    'Content-Type': contentType,
    'X-Content-Type-Options': 'nosniff',
  };
  const cacheControl = upstream.headers.get('Cache-Control');
  if (cacheControl) headers['Cache-Control'] = cacheControl;
  return new Response(upstream.body, { status: upstream.status, headers });
}
