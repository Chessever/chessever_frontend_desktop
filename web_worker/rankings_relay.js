const PATH = /^\/_rankings(\/api\/chess-players\/(?:federations|search|memorial|player\/[1-9][0-9]{0,15}\/editorial|category\/[a-z0-9-]{1,64}|country\/[A-Z]{3}(?:\/(?:overview|news))?))$/;
const ARTICLE_EVENTS = /^\/_rankings(\/api\/news\/[1-9][0-9]{0,15}\/events)$/;
const POSITION_SEARCH = /^\/_rankings(\/api\/games\/search)$/;
const WATCH_PATH = '/_rankings/watch';
const CREATORS_PATH = /^\/_rankings(\/watch\/creators(?:\/language\/[a-z]+(?:-[a-z]+){0,4})?)$/;

export async function relayRankings(request, url, site, searchLimiter) {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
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
