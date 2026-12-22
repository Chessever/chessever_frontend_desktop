const DIRECTORY_ALIASES = new Map([
  ['/broadcast', 'all'], ['/broadcasts', 'all'], ['/broadcast/hubs', 'all'],
  ['/calendar', 'fide'], ['/event', 'all'],
]);
const BROADCAST = /^\/broadcast\/([a-z\d_~.-]+)(?:\/([a-z\d_~.-]+)(?:\/round\/([a-z\d_~.-]+))?)?$/i;
const CALENDAR = /^\/calendar\/[a-z\d_~-]+\/[a-z\d_~-]+$/i;
const EVENT = /^\/events\/[a-z\d_~.-]+(?:\/(?:about|games|bracket|board-prizes|standings|player-standings|roster|players|results|schedule|news))?$/i;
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

export async function legacyEventsRedirect(request, url, site, { apex = false } = {}) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return null;
  const path = url.pathname.replace(/\/$/, '');
  const query = url.searchParams;
  if (DIRECTORY_ALIASES.has(path)) {
    return redirect(directoryLocation(path, query), apex);
  }

  const broadcast = BROADCAST.exec(path);
  if (!broadcast && !CALENDAR.test(path)) return null;
  const [, slug, id, round] = broadcast ?? [];
  if (id === 'teams' || (slug && slug.endsWith('.png')) || (id && id.endsWith('.png'))) return null;
  if (broadcast && (['editor', 'settings', 'signin'].includes(slug) ||
      (id ? ['game', 'view', 'embed', 'board'].some(key => query.has(key)) : query.size))) return null;

  const endpoint = new URL('https://chessever.com/api/events/resolve');
  endpoint.search = new URLSearchParams(id ? { slug, id } : { path });
  try {
    const response = site
      ? await site.fetch(new Request(endpoint, { redirect: 'manual', signal: AbortSignal.timeout(5000) }))
      : await fetch(endpoint, { redirect: 'manual', signal: AbortSignal.timeout(5000) });
    if (!response.ok) return null;
    const { path: resolved } = await response.json();
    if (typeof resolved !== 'string' || !resolved.startsWith('/events/')) return null;
    const destination = new URL(resolved, endpoint.origin);
    if (destination.origin !== endpoint.origin || !EVENT.test(destination.pathname)) return null;
    if (id) {
      const tab = query.get('tab');
      const section = tab === 'standings' && !round ? 'results'
        : tab === 'players' ? 'player-standings'
        : tab === 'about' || GAME_VIEWS.has(tab) ? tab
        : (tab === 'schedule' || tab === 'news') && !round ? tab : 'games';
      destination.pathname = `${destination.pathname.split('/').slice(0, 3).join('/')}/${section}`;
      if (GAME_VIEWS.has(section)) {
        const selectedRound = round ?? query.get('round');
        if (selectedRound) destination.searchParams.set('round', selectedRound);
        if (query.get('combined') === '1') destination.searchParams.set('combined', '1');
      }
    }
    return redirect(destination.pathname + destination.search);
  } catch {
    // The Flutter deep-link router can open the existing workspace if the catalog is unavailable.
    return null;
  }
}
