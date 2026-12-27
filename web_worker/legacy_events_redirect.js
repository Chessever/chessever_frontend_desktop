import { movedSection } from './moved_sections.js';

const DIRECTORY_ALIASES = new Map([
  ['/broadcast', 'all'], ['/broadcasts', 'all'], ['/broadcast/hubs', 'all'],
  ['/calendar', 'fide'], ['/event', 'all'],
]);
const BROADCAST = /^\/broadcast\/([a-z\d_~.-]+)(?:\/([a-z\d_~.-]+)(?:\/round\/([a-z\d_~.-]+))?)?$/i;
const CALENDAR = /^\/calendar\/[a-z\d_~-]+\/[a-z\d_~-]+$/i;
const EVENT = /^\/events\/[a-z\d_~.-]+(?:\/(?:about|games|bracket|board-prizes|standings|player-standings|roster|players|results|schedule|news))?$/i;
// Empty copies left by a rename, by event id or page name, and the real event's page.
const RENAMED_EVENTS = new Map([
  ['fide_world_championship_2026', '/events/fide-world-championship-match-2026'],
  ['fide-world-championship-2026', '/events/fide-world-championship-match-2026'],
]);
const GAME_VIEWS = new Set(['games', 'bracket', 'board-prizes', 'standings', 'player-standings']);

function redirect(location, permanent = false) {
  return new Response(null, {
    status: permanent ? 308 : 307,
    headers: permanent ? { Location: location } : {
      Location: location, 'Cache-Control': 'no-store',
    },
  });
}

function directoryLocation(path, query) {
  const params = new URLSearchParams();
  const filter = path === '/calendar' ? 'fide' : query.get('filter') ?? DIRECTORY_ALIASES.get(path);
  if (filter === 'all' || filter === 'major') params.set('filter', 'all');
  if (filter === 'fide') params.set('filter', 'fide');
  if (filter === 'hubs') params.set('filter', 'all');
  const period = query.get('status') ?? query.get('tab');
  if (period === 'past' || period === 'current' || period === 'upcoming') params.set('status', period);
  const search = Array.from((query.get('q') ?? '').trim()).slice(0, 100).join('');
  if (search) params.set('q', search);
  const day = query.get('date') ?? '';
  if (/^[1-9]\d{3}-\d{2}-\d{2}$/.test(day)) {
    const date = new Date(day);
    if (!Number.isNaN(date.valueOf()) && date.toISOString().startsWith(day)) params.set('date', day);
  }
  const month = query.get('month') ?? '';
  if (!params.has('date') && period !== 'current' && /^[1-9]\d{3}-(0[1-9]|1[0-2])$/.test(month)) {
    params.set('month', month);
  }
  const page = query.get('page') ?? '';
  if (/^\d{1,4}$/.test(page) && Number(page) > 0) params.set('page', String(Number(page)));
  return params.size ? `/events?${params}` : '/events';
}

// The event tab a broadcast address stands for.
function broadcastTab(query, round) {
  const tab = query.get('tab');
  return tab === 'standings' && !round ? 'results'
    : tab === 'players' ? 'player-standings'
    : tab === 'about' || GAME_VIEWS.has(tab) ? tab
    : (tab === 'schedule' || tab === 'news') && !round ? tab : 'games';
}

// The website's answer for a broadcast: { status, path }. Null when it cannot
// be asked, which says nothing about whether the broadcast exists.
async function resolveEvent(site, params) {
  const endpoint = new URL('https://chessever.com/api/events/resolve');
  endpoint.search = new URLSearchParams(params);
  const options = { redirect: 'manual', signal: AbortSignal.timeout(5000) };
  try {
    const response = site
      ? await site.fetch(new Request(endpoint, options))
      : await fetch(endpoint, options);
    if (response.ok) return { status: response.status, path: (await response.json()).path };
    await response.body?.cancel();
    return { status: response.status };
  } catch {
    return null;
  }
}

function movedRedirect({ location, permanent }) {
  const response = redirect(location, permanent);
  // Browsers keep a 308 for good; an hour leaves room to undo the merge.
  if (permanent) response.headers.set('Cache-Control', 'public, max-age=3600');
  return response;
}

// Sitemaps cannot do a catalog lookup per record. Only the unified
// event inventory can certify destinations for old calendar/broadcast links.
export function legacySitemapPath(url) {
  const path = url.pathname;
  if (DIRECTORY_ALIASES.has(path)) return directoryLocation(path, url.searchParams);
  const moved = movedSection(url, broadcastTab);
  if (moved) return moved.location;
  if (EVENT.test(path)) {
    const [, , page, tab] = path.split('/');
    const renamed = RENAMED_EVENTS.get(page);
    if (renamed) return tab ? renamed + '/' + tab : renamed;
  }
  if (CALENDAR.test(path) || (BROADCAST.test(path) && !path.endsWith('/teams'))) return null;
  return path + url.search;
}

export async function legacyEventsRedirect(request, url, site, { apex = false } = {}) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return null;
  const path = url.pathname.replace(/\/$/, '');
  const query = url.searchParams;
  if (DIRECTORY_ALIASES.has(path)) {
    return redirect(directoryLocation(path, query), apex);
  }

  const moved = movedSection(url, broadcastTab);
  let known;
  if (moved?.until) known = await resolveEvent(site, { slug: 'section', id: moved.until });
  if (moved && (!moved.until || known?.status === 404)) return movedRedirect(moved);

  const broadcast = BROADCAST.exec(path);
  const [, , page, tab] = EVENT.test(path) ? path.split('/') : [];
  const renamed = RENAMED_EVENTS.get(broadcast?.[2] ?? page);
  if (renamed) return movedRedirect({ location: tab ? `${renamed}/${tab}` : renamed, permanent: true });
  if (!broadcast && !CALENDAR.test(path)) return null;
  const [, slug, id, round] = broadcast ?? [];
  if (id === 'teams' || (slug && slug.endsWith('.png')) || (id && id.endsWith('.png'))) return null;
  if (broadcast && (['editor', 'settings', 'signin'].includes(slug) ||
      (id ? ['game', 'view', 'embed', 'board'].some(key => query.has(key)) : query.size))) return null;

  // The Flutter deep-link router can open the existing workspace if the catalog is unavailable.
  const result = moved?.until && moved.until === id ? known : await resolveEvent(site, id ? { slug, id } : { path });
  const resolved = result?.path;
  if (typeof resolved !== 'string' || !resolved.startsWith('/events/')) return null;
  const destination = URL.parse(resolved, 'https://chessever.com');
  if (destination?.origin !== 'https://chessever.com' || !EVENT.test(destination.pathname)) return null;
  if (id) {
    const section = broadcastTab(query, round);
    destination.pathname = `${destination.pathname.split('/').slice(0, 3).join('/')}/${section}`;
    if (GAME_VIEWS.has(section)) {
      const selectedRound = round ?? query.get('round');
      if (selectedRound) destination.searchParams.set('round', selectedRound);
      if (query.get('combined') === '1') destination.searchParams.set('combined', '1');
    }
  }
  return redirect(destination.pathname + destination.search);
}
