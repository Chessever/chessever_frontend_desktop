// broadcast.chessever.com and broadcasting.chessever.com: retired hosts kept
// alive as redirects (wrangler.legacy-hosts.jsonc, Worker chessever-legacy-hosts).
//
// The spectator site on broadcast.chessever.com (chessever-broadcasting
// apps/web) was retired on 2026-09-24 and its DNS record deleted, so every link
// organizers had shared or embedded stopped resolving. This Worker sends each
// old address to its chessever.com equivalent in a single hop:
//
//   /                                   -> /?tab=current (what /broadcast opens)
//   /<tourSlug>                         -> /broadcast/<tourSlug>/<tourId>
//                                          (the newest tour with that slug, from the API)
//   /<tourSlug>/<tourId>                -> /broadcast/<tourSlug>/<tourId>
//   /<tourSlug>/<roundSlug>/<roundId>   -> /broadcast/<tourSlug>/<tourId>/round/<roundId>
//                                          (the tour is read from the broadcast API)
//   /<tourSlug>/<tourId>/player|team|round/<x> -> /broadcast/<tourSlug>/<tourId>/<kind>/<x>
//   /<tourSlug>/<roundSlug>/<roundId>/<gameId> -> /games/<gameId>
//   /player/<fideId>                    -> /player/<fideId>
//   organizer desk (/new, /mine, /manage/..., /admin/..., /docs) -> /account/broadcast/...
//   /account -> /account#broadcast-api, /settings -> /app/settings,
//   /signin and /editor -> /broadcast/signin and /broadcast/editor
//
// The query string is kept, so ?embed links still reach the website's embed.
// Kept working, not redirected:
//   /api/*                  proxied to the broadcast API: chessever-host and
//                           chessever-sim binaries from before the retirement
//                           default to this origin, and a redirect would drop
//                           their request bodies.
//   /install.sh|.ps1, /releases/*  307 to the API host that serves them.

const SITE = 'https://chessever.com';
const API_ORIGIN = 'https://api.broadcast.chessever.com';
const HOSTS = new Set(['broadcast.chessever.com', 'broadcasting.chessever.com']);
const ROUND_LOOKUP_TIMEOUT_MS = 5000;

const DESK = '/account/broadcast';
// First segments that were app pages, never tour slugs.
const PAGES = {
  account: () => '/account#broadcast-api',
  docs: () => `${DESK}/docs`,
  new: () => `${DESK}/new`,
  mine: () => DESK,
  settings: () => '/app/settings',
  signin: (_, search) => `/broadcast/signin${search}`,
  editor: (_, search) => `/broadcast/editor${search}`,
  manage: (rest) => {
    if (rest.length === 1) return `${DESK}/manage/${seg(rest[0])}`;
    if (rest.length === 2 && rest[1] === 'parent') return `${DESK}/manage/${seg(rest[0])}/parent`;
    return DESK;
  },
  admin: (rest) => {
    const [page, ...more] = rest;
    if (!page) return DESK;
    if (page === 'docs' && !more.length) return `${DESK}/admin-docs`;
    if ((page === 'servers' || page === 'writers') && !more.length) return `${DESK}/servers`;
    if (page === 'repair' && more.length === 1) return `${DESK}/repair/${seg(more[0])}`;
    if (page === 'repair' && more.length === 2 && more[0] === 'game') {
      return `${DESK}/repair/game/${seg(more[1])}`;
    }
    return DESK;
  },
  player: (rest) => (rest.length === 1 && /^[1-9]\d{0,15}$/.test(rest[0])
    ? `/player/${rest[0]}` : HOME),
};
// The old site's internal proxies. Nothing outside it called them.
const INTERNAL = new Set(['analysis-api', 'gamebase-api', 'premium-api', '_next']);

const HOME = '/?tab=current';
const SHORT_ID = /^[A-Za-z0-9]{8}$/;
const STATIC_FILE = /\.(?:png|webp|jpe?g|gif|svg|ico|webmanifest|txt|xml|json|css|js|woff2?|wasm|mp3|ogg)$/i;

const seg = (s) => encodeURIComponent(s);

function moved(path, permanent = true) {
  return new Response(null, {
    status: permanent ? 301 : 302,
    headers: {
      Location: `${SITE}${path}`,
      'Cache-Control': permanent ? 'public, max-age=86400' : 'no-store',
    },
  });
}

function decodeParts(pathname) {
  const parts = [];
  for (const raw of pathname.split('/')) {
    if (!raw) continue;
    try {
      parts.push(decodeURIComponent(raw));
    } catch {
      return null;
    }
  }
  return parts;
}

// The old root listed broadcasts; map its status filter like the apex does.
function homePath(query) {
  if (['filter', 'date', 'month', 'page', 'q'].some((key) => query.has(key))) {
    return `/broadcast?${query}`;
  }
  const status = query.get('status');
  const tab = ['current', 'past', 'upcoming'].includes(status) ? status : 'current';
  return `/?tab=${tab}`;
}

// Old round links carry no tour id; chessever.com's round route needs one.
// A round never changes tour, so its answer is kept a day.
const roundTarget = (roundId, search, fetchImpl) =>
  tourTarget(`round/${seg(roundId)}`, `/round/${seg(roundId)}${search}`, 86400, fetchImpl);
// A bare slug was the human entry URL; the API owns the newest-visible
// tie-break between tours that share a slug, and that can change.
const slugTarget = (slug, search, fetchImpl) =>
  tourTarget(`slug/${seg(slug)}`, search, 600, fetchImpl);

async function tourTarget(lookup, suffix, ttl, fetchImpl) {
  try {
    const res = await fetchImpl(`${API_ORIGIN}/api/broadcast/${lookup}`, {
      headers: { Accept: 'application/json' },
      redirect: 'manual',
      signal: AbortSignal.timeout(ROUND_LOOKUP_TIMEOUT_MS),
      cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': ttl, 404: 60, '500-599': 0 } },
    });
    if (!res.ok) {
      await res.body?.cancel();
      return null;
    }
    const tour = (await res.json())?.tour;
    if (typeof tour?.id !== 'string' || typeof tour?.slug !== 'string' || !tour.id || !tour.slug) {
      return null;
    }
    return `/broadcast/${seg(tour.slug)}/${seg(tour.id)}${suffix}`;
  } catch {
    return null;
  }
}

export async function handleLegacyHost(request, { fetchImpl = fetch } = {}) {
  const url = new URL(request.url);
  const path = url.pathname;

  if (path === '/api' || path.startsWith('/api/')) {
    return fetchImpl(new Request(`${API_ORIGIN}${path}${url.search}`, request));
  }
  if (path === '/install.sh' || path === '/install.ps1' || path.startsWith('/releases/')) {
    return Response.redirect(`${API_ORIGIN}${path}${url.search}`, 307);
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Not found', { status: 404, headers: { 'Cache-Control': 'no-store' } });
  }

  const search = url.search;
  const parts = decodeParts(path);
  if (!parts) return moved(HOME);
  if (parts.length === 0 || (parts.length === 1 && parts[0] === 'index.html')) {
    return moved(homePath(url.searchParams));
  }

  const [first, ...rest] = parts;
  if (Object.hasOwn(PAGES, first)) return moved(PAGES[first](rest, search));
  if (INTERNAL.has(first)) return moved(HOME);
  // Icons, flags and pieces: chessever.com serves its own copies or a 404.
  if (STATIC_FILE.test(path)) return moved(path + search);

  // Without a resolved tour, chessever.com's own /broadcast/<slug> page has the
  // last word (a hub slug, or its not-found page); never cached.
  const unresolved = () => moved(`/broadcast/${seg(first)}${search}`, false);
  if (parts.length === 1) {
    const target = await slugTarget(first, search, fetchImpl);
    return target ? moved(target, false) : unresolved();
  }
  if (parts.length === 2) return moved(`/broadcast/${seg(first)}/${seg(parts[1])}${search}`);
  if (parts.length === 3) {
    const target = await roundTarget(parts[2], search, fetchImpl);
    if (target) return moved(target);
    const tour = await slugTarget(first, search, fetchImpl);
    return tour ? moved(tour, false) : unresolved();
  }
  if (parts.length === 4) {
    if (['player', 'team', 'round'].includes(parts[2])) {
      return moved(`/broadcast/${seg(first)}/${seg(parts[1])}/${parts[2]}/${seg(parts[3])}${search}`);
    }
    if (SHORT_ID.test(parts[2]) && SHORT_ID.test(parts[3])) {
      return moved(`/games/${seg(parts[3])}${search}`);
    }
  }
  const tour = await slugTarget(first, search, fetchImpl);
  return tour ? moved(tour, false) : unresolved();
}

export default {
  async fetch(request) {
    const host = new URL(request.url).hostname.toLowerCase();
    if (!HOSTS.has(host)) return new Response('Not found', { status: 404 });
    return handleLegacyHost(request);
  },
};
