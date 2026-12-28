// Run: node --test web_worker/apex_fallbacks.test.mjs
// The apex Worker answers an Events API failure as retryable JSON (never
// Cloudflare's 1101 page) and sends the bare /use-cases to a guide.
import assert from 'node:assert/strict';
import test from 'node:test';
import worker from './index.js';
import { publicRedirect } from './public_routes.js';
import { profileHeader } from './app_shell.js';

const DETAIL = 'https://chessever.com/api/events/detail?slug=some-open-2026';
const ctx = { waitUntil() {} };

test('the Karakas memorial photo stays separate from the current holder of 704660', async () => {
  const url = new URL('https://chessever.com/player/eva-karakas/704660');
  const active = new URL('https://chessever.com/player/marcell-hajdu/704660');
  const asset = '/images/memorial/players/eva-karakas.webp';
  const header = profileHeader({ name: 'Éva Karakas' }, url, 'about', new Map());
  assert.ok(header.includes(asset));
  assert.ok(header.includes('Karakas_%C3%89va_2.jpg'));
  assert.ok(!header.includes('/fide/704660.jpg'));
  assert.ok(!profileHeader({ name: 'Marcell Hajdu' }, active, 'about', new Map()).includes(asset));
  const env = apexEnv(() => assert.fail('unexpected upstream lookup'));
  env.ASSETS.fetch = () => new Response('memorial', { headers: { 'Content-Type': 'image/webp' } });
  const photo = await worker.fetch(new Request(new URL(asset, url)), env, ctx);
  assert.equal(photo.headers.get('Content-Type'), 'image/webp');
  const alias = await worker.fetch(new Request(url.href + '-reused/about'), env, ctx);
  assert.equal(alias.headers.get('Location'), url.href + '/about');
});

function apexEnv(siteFetch) {
  return {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response('missing', { status: 404 }) },
    RANKINGS_SITE: { fetch: siteFetch },
  };
}

// The edge cache is empty in Node, so every read is a cold miss.
test('a cold Events API read that throws answers a retryable JSON 503', async () => {
  const env = apexEnv(() => Promise.reject(new Error('The operation was aborted due to timeout')));
  const originalError = console.error;
  console.error = () => {};
  let response;
  try {
    response = await worker.fetch(new Request(DETAIL), env, ctx);
  } finally {
    console.error = originalError;
  }
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('Retry-After'), '2');
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.match(response.headers.get('Content-Type'), /application\/json/);
  assert.deepEqual(await response.json(),
    { error: 'Events are temporarily unavailable', retryable: true });
});

test('the globe is switched off inside the Events list, and only there', async () => {
  const list = 'https://chessever.com/api/events/directory?status=current';
  const env = apexEnv(() => Response.json({ view: 'timeline', groups: [] }));
  const read = async (url) => (await worker.fetch(new Request(url), env, ctx)).json();
  assert.deepEqual(await read(list), { view: 'timeline', groups: [] });
  env.EVENTS_GLOBE = 'off';
  assert.deepEqual(await read(list), { globe: false, view: 'timeline', groups: [] });
  assert.deepEqual(await read(DETAIL), { view: 'timeline', groups: [] });
});

test('a working Events API read is relayed unchanged', async () => {
  const env = apexEnv(() => Response.json({ ok: 1 }, {
    headers: { 'X-ChessEver-Event-Edge-TTL': '600' },
  }));
  const response = await worker.fetch(new Request(DETAIL), env, ctx);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: 1 });
  assert.match(response.headers.get('Server-Timing'), /event-api;dur=/);
});

test('only ShapBot is slowed, before any backend is asked, and it can be switched off', async () => {
  const SHAPBOT = 'Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko); compatible; ShapBot/0.1.0';
  let reads = 0, counted = 0;
  const env = apexEnv(() => { reads++; return Response.json({ ok: 1 }); });
  env.SHAPBOT_LIMITER = { limit: async () => ({ success: ++counted <= 10 }) };
  const read = (path, ua = SHAPBOT, asn = 396982) => {
    const request = new Request('https://chessever.com' + path, {
      headers: { 'User-Agent': ua, Accept: 'text/html' },
    });
    Object.defineProperty(request, 'cf', { value: { asn } });
    return worker.fetch(request, env, ctx);
  };
  const detail = '/api/events/detail?slug=some-open-2026';
  for (let i = 0; i < 10; i++) assert.equal((await read(detail)).status, 200);
  assert.equal(reads, 10);

  for (const path of [detail, '/events/some-open-2026/games', '/broadcast/some-open/AbCd1234',
    '/games/AbCd1234', '/player/some-name/1503014', '/calendar/some-open/fide-1']) {
    const refused = await read(path);
    assert.equal(refused.status, 429, path);
    assert.equal(refused.headers.get('Retry-After'), '60');
    assert.equal(refused.headers.get('Cache-Control'), 'no-store');
  }
  assert.equal(reads, 10, 'a refused request asks no backend');

  const before = counted;
  for (const path of ['/robots.txt', '/sitemap.xml', '/ssr.css', '/main.dart.0a1b2c3d.mjs']) {
    assert.notEqual((await read(path)).status, 429, path);
  }
  for (const [ua, asn] of [
    ['Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko; compatible; Claude-SearchBot/1.0; +searchbot@anthropic.com)', 16509],
    ['Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)', 15169],
    ['Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 9121],
    // A reader behind a Google Cloud address, and somebody else using the name.
    ['Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36', 396982],
    [SHAPBOT, 9121],
  ]) assert.equal((await read(detail, ua, asn)).status, 200, ua);
  assert.equal(counted, before, 'nobody else is counted');

  env.SHAPBOT = 'off';
  assert.equal((await read(detail)).status, 200);
  delete env.SHAPBOT;
  env.SHAPBOT_LIMITER.limit = async () => { throw new Error('limiter down'); };
  assert.equal((await read(detail)).status, 200);
});

test('the bare /use-cases moves to the game analysis guide', async () => {
  const env = apexEnv(() => { throw new Error('must not reach the website'); });
  for (const path of ['/use-cases', '/use-cases/']) {
    const response = await worker.fetch(new Request(`https://chessever.com${path}?ref=x`, {
      headers: { Accept: 'text/html' },
    }), env, ctx);
    assert.equal(response.status, 301, path);
    assert.equal(response.headers.get('Location'), '/use-cases/game-analysis?ref=x');
  }
});

test('the use-case guides themselves are not redirected', async () => {
  const env = apexEnv(() => new Response('site'));
  env.ASSETS.fetch = () => new Response('<html><head></head><body></body></html>', {
    headers: { 'Content-Type': 'text/html' },
  });
  const response = await worker.fetch(new Request('https://chessever.com/use-cases/game-analysis', {
    headers: { Accept: 'text/html' },
  }), env, ctx);
  assert.notEqual(response.status, 301);
});

test('3D and immersive frames load the versioned board index with exact asset paths', async () => {
  const root = 'https://chessever.com/board-3d/0123456789abcdef/';
  const env = apexEnv(() => new Response('website 404', { status: 404 }));
  const files = new Map([
    [root + 'index.html', 'board frame'],
    [root + 'board.js', 'renderer'],
    [root + 'board.css', 'styles'],
  ]);
  env.ASSETS.fetch = request => files.has(request.url)
    ? new Response(files.get(request.url))
    : new Response('missing', { status: 404 });

  for (const [url, body] of files) {
    const request = new Request(url === root + 'index.html' ? root : url);
    const response = await worker.fetch(request, env, ctx);
    assert.equal(response.status, 200, request.url);
    assert.equal(await response.text(), body);
  }
});

test('bare /app chooses the phone store without caching or leaking query parameters', async () => {
  const apple = 'https://apps.apple.com/app/id6752567269';
  const play = 'https://play.google.com/store/apps/details?id=com.chessEver.app';
  for (const [ua, target] of [
    ['Mozilla/5.0 (iPhone; CPU iPhone OS 18_0)', apple],
    ['Mozilla/5.0 (iPad; CPU OS 17_0)', apple],
    ['Mozilla/5.0 (Macintosh; Intel Mac OS X) Mobile/15E148', apple],
    ['Mozilla/5.0 (Linux; Android 15; Pixel 8)', play],
    ['Mozilla/5.0 (Windows NT 10.0; Win64; x64)', '/mobile'],
    ['Mozilla/5.0 (Linux; Android 10) Googlebot', '/mobile'],
    ['facebookexternalhit/1.1', '/mobile'],
  ]) {
    for (const method of ['GET', 'HEAD']) {
      const path = method === 'GET' ? '/app' : '/app/';
      const req = new Request('https://chessever.com' + path + (target === '/mobile' ? '' : '?utm_source=push'), {
        method, headers: { 'User-Agent': ua },
      });
      const res = await worker.fetch(req, apexEnv(), ctx);
      assert.equal(res.status, 302);
      assert.equal(res.headers.get('location'), target);
      assert.match(res.headers.get('cache-control'), /no-store/);
      assert.equal(res.headers.get('vary'), 'User-Agent');
    }
  }
});

test('phone store redirects leave nested app links and non-navigation requests alone', () => {
  const headers = { 'User-Agent': 'Mozilla/5.0 (iPhone)' };
  for (const path of ['/app/inbox', '/app/events', '/app/collections/example']) {
    const url = new URL(path, 'https://chessever.com');
    const res = publicRedirect(new Request(url, { headers }), url, { apex: true });
    assert.equal(res?.headers.get('Location'), path.includes('collections') ? '/collections/example' : undefined);
  }
  const url = new URL('https://chessever.com/app');
  assert.equal(publicRedirect(new Request(url, { headers, method: 'POST' }), url, { apex: true }), null);
});

test('friend links forward only the original code to the click endpoint', async () => {
  for (const code of ['k7m2pz94', 'abcd'.repeat(8), 'knight_23', 'zoe']) {
    const env = apexEnv(request => Response.json({ url: request.url }));
    const response = await worker.fetch(
      new Request(`https://chessever.com/r/${code}?code=spoofed`), env, ctx);
    assert.equal((await response.json()).url, `https://chessever.com/api/friends/click?code=${code}`);
  }
});

test('a public profile resolves its path without creating a referral click', async () => {
  const env = apexEnv(request => Response.json({ url: request.url }));
  const response = await worker.fetch(
    new Request('https://chessever.com/@Knight_23?username=someone'), env, ctx);
  assert.equal((await response.json()).url, 'https://chessever.com/api/friends/profile?username=knight_23');
});

test('the opening library is opt-in on the public apex and replaces the old explorer', async () => {
  const env = apexEnv(() => new Response('legacy site'));
  const get = (path, host = 'chessever.com') => worker.fetch(new Request('https://' + host + path), env, ctx);
  const place = 'r2q1rk1/pp2ppbp/4b1p1/n7/3PP3/3BBP2/P3N1PP/R2Q1RK1 w';
  const asset = async req => {
    const path = new URL(req.url).pathname;
    if (path === '/_book/B90.html') return new Response('Najdorf');
    if (path === '/_book/home.html') return new Response('Opening library');
    if (path === '/_book/404.html') return new Response('No opening');
    if (path === '/_book/reached.json') return Response.json({ [place]: '/openings/grunfeld-defense/exchange-variation' });
    return new Response(null, { status: 404 });
  };
  env.ASSETS.fetch = asset;
  assert.equal(await (await get('/openings')).text(), 'legacy site');
  env.OPENINGS_ENABLED = '1';
  assert.equal(await (await get('/openings?traps=1')).text(), 'Opening library');
  assert.equal(await (await get('/openings/B90')).text(), 'Najdorf');
  assert.equal((await get('/openings/missing')).status, 404);
  for (const host of ['chessever.com', 'app.chessever.com', 'uat.app.chessever.com']) {
    assert.equal((await get('/_book/B90.html', host)).status, 404);
  }

  // A game's opening label. Both spellings of castling, and a later move that
  // has no name, lead to the opening the game reached.
  const line = 'd2d4.g8f6.c2c4.g7g6.b1c3.d7d5.c4d5.f6d5.e2e4.d5c3.b2c3.f8g7.f1c4.CASTLE.g1e2.c7c5.e1g1.b8c6.c1e3.c5d4.c3d4.c8g4.f2f3.c6a5.c4d3.g4e6.a1c1';
  for (const [path, target] of [
    ['/openings/D89?moves=' + line.replace('CASTLE', 'e8g8'), '/openings/grunfeld-defense/exchange-variation'],
    ['/openings/D89?moves=' + line.replace('CASTLE', 'e8h8'), '/openings/grunfeld-defense/exchange-variation'],
    ['/openings/D89?moves=e2e4', '/openings/D89'],
    ['/openings?moves=e2e4', '/openings'],
    ['/openings/b90', '/openings/B90'],
    ['/opening', '/openings'], ['/opening/', '/openings'], ['/opening/B90?a=1', '/openings/B90?a=1'],
    ['/explorer', '/openings'], ['/app/explorer/', '/openings'],
  ]) assert.equal((await get(path)).headers.get('Location'), target, path);

  // Links to one position, and the phone's own links, keep their own handler.
  const paths = [];
  env.ASSETS.fetch = req => {
    paths.push(new URL(req.url).pathname);
    return new Response('workspace');
  };
  for (const path of ['/explorer?moves=e2e4', '/app/openings/B90']) {
    assert.equal((await get(path)).headers.get('Location'), null);
  }
  assert.ok(paths.length);
  assert.ok(paths.every(path => !path.startsWith('/_book/')));

  // The off switch needs no new build.
  env.ASSETS.fetch = asset;
  env.OPENINGS = 'off';
  assert.equal(await (await get('/openings')).text(), 'legacy site');
});
