const PATH = /^\/_rankings(\/api\/chess-players\/(?:publication|federations|search|memorial|player\/[1-9][0-9]{0,15}\/editorial|category\/[a-z0-9-]{1,64}|country\/[A-Z]{3}(?:\/(?:overview|news))?))$/;
const PUBLICATION_PATH = '/api/chess-players/publication';
const REVISION = 'X-Ranking-Revision';
const isRevision = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const ARTICLE_EVENTS = /^\/_rankings(\/api\/news\/[1-9][0-9]{0,15}\/events)$/;
const POSITION_SEARCH = /^\/_rankings(\/api\/games\/search)$/;
const WATCH_PATH = '/_rankings/watch';
const CREATORS_PATH = /^\/_rankings(\/watch\/creators(?:\/language\/[a-z]+(?:-[a-z]+){0,4})?)$/;
const CREATORS_API_PATH = '/_rankings/api/watch/creators';
// The Watch library as JSON (the website's /api/watch/streams, one answer
// for every event and video), kept here like the Creators JSON.
const STREAMS_API_PATH = '/_rankings/api/watch/streams';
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
  // Account links are private. Keep them out of every public ranking cache.
  const links = /^\/_rankings(\/api\/chess-players\/player\/[1-9][0-9]{0,15}\/links)$/.exec(url.pathname);
  if (links) {
    const headers = new Headers({ 'Cache-Control': 'private, no-store', 'Content-Type': 'application/json' });
    if (request.method !== 'GET' || url.search) return new Response(null, { status: 400, headers });
    const auth = request.headers.get('Authorization');
    if (!auth?.startsWith('Bearer ')) return new Response(null, { status: 401, headers });
    const ip = request.headers.get('CF-Connecting-IP');
    if (ip && searchLimiter && !(await searchLimiter.limit({ key: 'links:' + ip })).success) {
      headers.set('Retry-After', '60');
      console.warn('[PlayerLinks] Rate limit network');
      return new Response(null, { status: 429, headers });
    }
    const response = await site.fetch(new Request('https://chessever.com' + links[1], {
      redirect: 'manual', headers: { Authorization: auth, Accept: 'application/json' },
    }));
    if (response.status === 429) headers.set('Retry-After', '60');
    if (response.status !== 200 || !response.headers.get('Content-Type')?.startsWith('application/json')) {
      return new Response(null, { status: response.status >= 400 ? response.status : 502, headers });
    }
    return new Response(response.body, { headers });
  }
  if (url.pathname === STREAMS_API_PATH) {
    if (url.search !== '') return new Response('Not found', { status: 404 });
    if (request.method === 'HEAD') return new Response(null, { headers: { 'Content-Type': DIRECTORY_JSON.type } });
    const destination = new URL('/api/watch/streams', 'https://chessever.com');
    return cachedDirectory(destination, site, ctx, url.host, { format: DIRECTORY_JSON });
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
    publication: [],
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
  const cache = globalThis.caches?.default;
  const result = request.method === 'GET' && cache && ctx?.waitUntil && firstRankingPage(route, destination)
    ? await cachedRanking(destination, site, ctx, cache, url.host)
    : await readJson(destination, site, request.method);
  return new Response(result.body, result);
}

const PLAYER_CATEGORY = /^\/api\/chess-players\/category\/(classical|rapid|blitz)-(?:rating-leaders|women-leaders|junior-prospects|girls-prospects)$/;
const COUNTRY_LIST = /\/country\/[A-Z]{3}$/;
export function validRankingSummary(summary) {
  return typeof summary?.title === 'string' && !!summary.title.trim() && summary.title.length <= 120 &&
    typeof summary.description === 'string' && !!summary.description.trim() && summary.description.length <= 400;
}
const FEATURED_CATEGORY = /^\/api\/chess-players\/category\/(?:(?:women-)?grandmaster-leaders|federation-leaders)$/;

// Only the small set of first-page filters the app sends. Never retain
// search terms, arbitrary cursors or other public APIs that use this relay.
function firstRankingPage(route, { pathname, searchParams: params }) {
  if (route === 'category' && !PLAYER_CATEGORY.test(pathname) && !FEATURED_CATEGORY.test(pathname)) return false;
  return ['publication', 'federations', 'category', 'country', 'memorial'].includes(route) &&
    !params.has('q') && !params.has('cursor') && !params.has('page') &&
    [null, '5'].includes(params.get('limit')) &&
    [null, 'rapid', 'blitz'].includes(params.get('list')) &&
    [null, 'all'].includes(params.get('scope'));
}

function publicationField({ pathname, searchParams }) {
  if (pathname === '/api/chess-players/federations') return 'federations';
  if (!searchParams.has('q') && /^\/api\/chess-players\/(?:category\/[^/]+|country\/[A-Z]{3})$/.test(pathname)) return 'players';
}

function publication(body) {
  try {
    const data = JSON.parse(body);
    if (data && !data.error && ['players', 'federations'].every(k => data[k] === null || isRevision(data[k]))) return data;
  } catch {
    // An invalid marker cannot extend the lifetime of a cached list.
  }
}

function jsonHeaders(type, policy, revision) {
  const headers = { 'Content-Type': type, 'X-Content-Type-Options': 'nosniff' };
  if (policy) headers['Cache-Control'] = policy;
  if (isRevision(revision)) headers[REVISION] = revision;
  return headers;
}

async function readJson(destination, site, method, buffer = false) {
  try {
    const marker = destination.pathname === PUBLICATION_PATH;
    const upstream = await site.fetch(new Request(destination, {
      method,
      redirect: 'manual',
      headers: { Accept: 'application/json' },
      // Shared reads must settle even if the first visitor leaves. Keep
      // them inside RankingsReader's 12s request timeout.
      signal: marker ? AbortSignal.timeout(6000) : buffer ? AbortSignal.timeout(11000) : undefined,
    }));
    const type = upstream.headers.get('Content-Type');
    if (type?.startsWith('application/json') && (upstream.status < 300 || upstream.status >= 400)) {
      const body = (buffer || marker) && upstream.body ? await upstream.text() : upstream.body;
      const policy = upstream.headers.get('Cache-Control');
      const shareable = !upstream.headers.has('Set-Cookie') && upstream.headers.get('Vary') !== '*' &&
        !!rankingTimes(policy, false, marker);
      if (marker && method === 'GET' && upstream.status === 200 && (!shareable || !publication(body))) {
        return { body: null, status: 502 };
      }
      const revision = upstream.status === 200 && shareable && publicationField(destination) && upstream.headers.get(REVISION);
      return {
        body,
        status: upstream.status,
        headers: jsonHeaders(type, policy, revision),
        shareable,
      };
    }
    await upstream.body?.cancel();
  } catch {
    // Treat an unavailable website like a redirect or a non-JSON reply.
  }
  return { body: null, status: 502 };
}

const pendingRankings = new Map();
const RANKING_POLICY = 'X-Ranking-Cache-Control';

// Fallback policy for lists without a verified current publication.
function hubList({ pathname, search }) {
  if (pathname === '/api/chess-players/federations') return 'federations';
  if (search !== '?limit=5') return;
  return PLAYER_CATEGORY.exec(pathname)?.[1];
}

function rankingTimes(policy, hub, marker) {
  if (!policy || !/(?:^|,)\s*public\s*(?:,|$)/i.test(policy) || /\b(private|no-store|no-cache)\b/i.test(policy)) return;
  const seconds = policy.match(/(?:^|,)\s*s-maxage=(\d+)\s*(?:,|$)/i)?.[1];
  if (!Number(seconds)) return;
  if (marker) {
    const keep = Math.min(60, Number(seconds));
    return { refresh: keep, keep };
  }
  const fresh = Math.min(hub ? 3600 : 600, Number(seconds));
  const stale = hub && !/\b(?:must|proxy)-revalidate\b/i.test(policy)
    ? Number(policy.match(/(?:^|,)\s*stale-while-revalidate=(\d+)\s*(?:,|$)/i)?.[1]) || 0
    : 0;
  return { refresh: Math.min(300, fresh / 10), keep: Math.min(86400, fresh + stale) };
}

function completeRanking(path, data, hub) {
  if (!data || data.error) return false;
  if (path.endsWith('/publication')) return true; // Validated by readJson.
  if (path.endsWith('/overview')) {
    // A failed individual count is reported as null, even on HTTP 200.
    return Array.isArray(data.events) && data.events.every(event =>
      typeof event?.title === 'string' && typeof event.href === 'string' && typeof event.dateStart === 'string') &&
      ['ratedPlayers', 'grandmasters', 'women', 'juniors'].every(k => Number.isInteger(data[k]));
  }
  if (path.endsWith('/news')) {
    return Number.isInteger(data.totalCount) && Number.isInteger(data.pageSize) &&
      Array.isArray(data.items) && data.items.every(item =>
        typeof item?.title === 'string' && typeof item.path === 'string' && Array.isArray(item.roles));
  }
  if (path.endsWith('/federations')) {
    return Array.isArray(data.federations) && data.federations.length > 0 &&
      data.federations.every(row => typeof row?.name === 'string' && typeof row.slug === 'string' &&
        /^[A-Z]{3}$/.test(row.code));
  }
  if (!Array.isArray(data.players) || !data.players.length) return false;
  if (path.endsWith('/memorial')) {
    return Number.isInteger(data.launchCount) && typeof data.contributionUrl === 'string' &&
      data.players.every(row => typeof row?.name === 'string' && Number.isInteger(row.rank) &&
        typeof row.title === 'string' && typeof row.lastFederationCode === 'string');
  }
  if (hub) {
    if (data.players.length !== 5) return false;
    const rating = hub === 'classical' ? 'rating' : hub + '_rating';
    const ids = data.players.map(row => row?.fideid ?? row?.fideId);
    return new Set(ids).size === 5 && ids.every(id => Number.isSafeInteger(id) && id > 0) &&
      data.players.every(row => typeof row.name === 'string' && row.name.trim() &&
        Number.isSafeInteger(row[rating]) && row[rating] > 0);
  }
  const country = COUNTRY_LIST.test(path);
  if (country && !validRankingSummary(data.rankingSummary)) return false;
  return data.players.every(row =>
    typeof row?.name === 'string' && Number.isInteger(row.fideid ?? row.fideId) &&
    (!country || row.profilePath === null || typeof row.profilePath === 'string'));
}

// Retain the bytes across a normal publication cycle. They can only be
// served beyond their ordinary lifetime after checking the current revision.
const VERIFIED_KEEP = 45 * 86400;

async function storeRanking(cache, key, { status, headers, body, shareable }, now, hub, marker) {
  if (status !== 200 || !shareable) return;
  const policy = headers['Cache-Control'];
  const times = rankingTimes(policy, hub, marker);
  if (!times) return;
  const revision = headers[REVISION];
  try {
    // Keep a truncated reply or an error envelope from replacing a good copy.
    if (!completeRanking(new URL(key.url).pathname, JSON.parse(body), hub)) return;
    await cache.put(key, new Response(body, { headers: {
      'Content-Type': headers['Content-Type'],
      'Cache-Control': 'public, max-age=' + (revision ? VERIFIED_KEEP : times.keep),
      ...(revision ? { [REVISION]: revision } : {}),
      [RANKING_POLICY]: policy,
      [STORED_AT]: String(now()),
    } }));
  } catch {
    // Cache failures never change the original reply.
  }
}

// The browser may wait for a cold publication. A list gives it 800ms of
// its 12s budget, leaving the shared read to finish via ctx.waitUntil.
async function checkPublication(destination, site, ctx, cache, host, now) {
  let timer;
  try {
    const check = await Promise.race([
      cachedRanking(new URL(PUBLICATION_PATH, destination), site, ctx, cache, host, now),
      new Promise(resolve => { timer = setTimeout(resolve, 800); }),
    ]);
    if (check?.status === 200) return publication(check.body);
  } finally {
    clearTimeout(timer);
  }
}

async function cachedRanking(destination, site, ctx, cache, host, now = Date.now) {
  const hub = hubList(destination);
  const marker = destination.pathname === PUBLICATION_PATH;
  // A player's age group can change on January 1 even with the same list.
  const year = /-(?:junior|girls)-prospects$/.test(destination.pathname) ? new Date(now()).getUTCFullYear() : '';
  // Older country batches lacked summaries even at the same FIDE revision.
  const version = COUNTRY_LIST.test(destination.pathname) ? 'v4' : 'v2' + year;
  const key = new Request(`https://${host}/_rankings/list-cache/${version}${destination.pathname}${destination.search}`);
  let cached, markerBody;
  try {
    cached = await cache.match(key);
    if (marker && cached) markerBody = await cached.text();
  } catch {
    // A failed cache read is a miss.
    cached = undefined;
  }
  const policy = cached?.headers.get(RANKING_POLICY);
  const times = rankingTimes(policy, hub, marker);
  const storedAt = Number(cached?.headers.get(STORED_AT));
  const age = now() - storedAt;
  const month = new Date(now()).toISOString().slice(0, 7);
  const revision = cached?.headers.get(REVISION);
  let usable = times && age >= 0 && age < times.keep * 1000 &&
    (!hub || new Date(storedAt).toISOString().startsWith(month));
  let current;
  // Cold reads take just one trip. On hits, all lists and the app share a
  // single short-lived marker. Never extend a list from an unverified reply.
  const field = publicationField(destination);
  if (field && isRevision(revision) && times && age >= 0 && age < VERIFIED_KEEP * 1000) {
    current = (await checkPublication(destination, site, ctx, cache, host, now))?.[field];
    if (current) usable = current === revision;
  }
  let pending;
  if (!usable || (!current && age >= times.refresh * 1000)) {
    // Share only buffered results between requests. Keep the read registered
    // until the write completes, without making the first visitor wait for it.
    const id = key.url + '#' + (current || (hub ? month : ''));
    pending = pendingRankings.get(id);
    if (!pending) {
      const read = readJson(destination, site, 'GET', true);
      const stored = read.then(result => storeRanking(cache, key, result, now, hub, marker))
        .finally(() => pendingRankings.delete(id));
      pending = { read, stored };
      pendingRankings.set(id, pending);
    }
    ctx.waitUntil(pending.stored);
  }
  if (!usable) return pending.read;
  return {
    body: marker ? markerBody : cached.body,
    status: 200, shareable: true,
    headers: jsonHeaders(cached.headers.get('Content-Type'), policy, revision),
  };
}
