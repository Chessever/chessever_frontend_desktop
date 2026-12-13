const PATH = /^\/_rankings(\/api\/chess-players\/(?:federations|search|memorial|player\/[1-9][0-9]{0,15}\/editorial|category\/[a-z0-9-]{1,64}|country\/[A-Z]{3}(?:\/(?:overview|news))?))$/;
const CREATORS_PATH = '/_rankings/watch/creators';

export async function relayRankings(request, url, site) {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  if (url.pathname === CREATORS_PATH && url.search === '') {
    try {
      const response = await site.fetch(new Request('https://chessever.com/watch/creators', {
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
    } catch {
      // A failure leaves the app's directory retry action available.
    }
    return new Response(null, { status: 502 });
  }
  const match = PATH.exec(url.pathname);
  if (!match) return new Response('Not found', { status: 404 });
  const destination = new URL(match[1], 'https://chessever.com');
  const route = destination.pathname.split('/')[3];
  const allowed = {
    federations: [],
    memorial: [],
    player: [],
    search: ['q'],
    category: ['scope', 'cursor', 'limit'],
    country: destination.pathname.endsWith('/news')
      ? ['page']
      : destination.pathname.endsWith('/overview')
        ? ['list', 'scope']
        : ['list', 'scope', 'cursor'],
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
