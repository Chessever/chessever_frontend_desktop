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

test('live document carries one current board per event, notation, links and search metadata', async t => {
  const cards = ['north', 'south'].map(slug => ({ slug, title: slug + ' Open', state: 'live', groupIds: [slug] }));
  const env = apexEnv(() => Response.json({ groups: [{ cards }] }));
  env.CATALOG_SUPABASE_URL = 'https://example.supabase.co';
  env.CATALOG_ANON_KEY = 'anonymous';
  env.ASSETS.fetch = () => new Response('<head><title>ChessEver</title></head><body><script id="flutter-bootstrap"></script><div id="public-page-preview"></div></body>',
    { headers: { 'Content-Type': 'text/html' } });
  t.mock.method(globalThis, 'fetch', async url => {
    if (url.pathname.endsWith('/tours')) {
      assert.equal(url.searchParams.get('games.status'), 'eq.*');
      return Response.json(cards.map(({ slug }) => ({
        group_broadcast_id: slug, games: [1, 2].map(board_nr => ({
          id: slug + board_nr, board_nr, round_id: 'round', last_move_time: new Date().toISOString(),
          player_white: 'A & B', player_black: 'C',
        })),
      })));
    }
    assert.equal(url.searchParams.get('id'), 'in.(north1,south1)');
    return Response.json(cards.map(({ slug }) => ({
      id: slug + '1', status: '*', fen: '4k3/8/8/8/8/8/8/4K3 w - - 0 1', pgn: '[White "A"]\n\n1. e4 {[%clk 1:00]} c5 *',
    })));
  });
  for (const agent of ['Mozilla/5.0', 'Googlebot']) {
    const response = await worker.fetch(new Request('https://chessever.com/live', {
      headers: { Accept: 'text/html', 'User-Agent': agent },
    }), env, ctx);
    const html = await response.text();
    assert.equal(response.status, 200);
    assert.match(html, /<title>Live Chess Games<\/title>/);
    assert.match(html, /name="description" content="Watch live chess games/);
    assert.match(html, /rel="canonical" href="https:\/\/chessever.com\/live"/);
    assert.equal(html.match(/class="chessboard"/g)?.length, 2);
    assert.match(html, /games\/north1/);
    assert.match(html, /events\/south\/games/);
    assert.match(html, /1\. e4 c5/);
    assert.equal(html.includes('flutter-bootstrap'), agent !== 'Googlebot');
  }
});

test('between rounds the live feed returns only the next four events', async () => {
  const env = apexEnv(request => {
    const upcoming = new URL(request.url).searchParams.get('status') === 'upcoming';
    return Response.json({ groups: [{ cards: Array.from({ length: 6 }, (_, i) => ({
      state: upcoming ? 'upcoming' : 'current', slug: 'open-' + i, title: 'Open ' + i,
    })) }] });
  });
  const response = await worker.fetch(new Request('https://chessever.com/api/live'), env, ctx);
  assert.deepEqual((await response.json()).events.map(e => e.slug), ['open-0','open-1','open-2','open-3']);
});

test('a first board finishing during the PGN read hands off to the next live board', async t => {
  const env = apexEnv(() => Response.json({ groups: [{ cards: [
    { slug: 'open', title: 'Open', state: 'live', groupIds: ['group'] },
  ] }] }));
  env.CATALOG_SUPABASE_URL = 'https://example.supabase.co';
  env.CATALOG_ANON_KEY = 'anonymous';
  t.mock.method(globalThis, 'fetch', async url => {
    if (url.pathname.endsWith('/tours')) {
      return Response.json([{ group_broadcast_id: 'group', games: [
        { id: 'old', round_id: 'previous', last_move_time: '2026-01-01T11:00:00Z' },
        { id: 'first', round_id: 'latest', last_move_time: '2026-01-01T11:15:00Z' },
        { id: 'second', round_id: 'latest', last_move_time: '2026-01-01T11:16:00Z' },
      ] }]);
    }
    if (url.searchParams.get('id') === 'in.(first)') return Response.json([{ id: 'first', status: '1-0' }]);
    return Response.json([{ id: 'second', status: '*', fen: '4k3/8/8/8/8/8/8/4K3 w - - 0 1' }]);
  });
  const response = await worker.fetch(new Request('https://chessever.com/api/live'), env, ctx);
  assert.deepEqual((await response.json()).events[0].games.map(g => g.id), ['second']);
});

test('a round is read once for everybody, and an outage leaves the last answer', async t => {
  const stored = new Map();
  let now = 1_000_000, reads = 0, down = false;
  t.mock.method(Date, 'now', () => now);
  t.mock.method(globalThis, 'fetch', async url => {
    reads++;
    assert.equal(url.searchParams.get('round_id'), 'eq.bDNumlhe');
    assert.ok(!/pgn|players/.test(url.searchParams.get('select')));
    if (down) return new Response('no', { status: 500 });
    return Response.json([{ id: 'bDNumlhe-1', fen: 'f' + reads, status: '*' }]);
  });
  globalThis.caches = { default: {
    match: async key => stored.get(key.url)?.clone(),
    put: async (key, response) => { stored.set(key.url, response); },
  } };
  t.after(() => { delete globalThis.caches; });
  const env = apexEnv(() => assert.fail('unexpected upstream lookup'));
  env.CATALOG_SUPABASE_URL = 'https://example.supabase.co';
  env.CATALOG_ANON_KEY = 'anonymous';
  const ask = async (id = 'bDNumlhe') => {
    const response = await worker.fetch(new Request('https://chessever.com/api/live-round/' + id), env, ctx);
    return { status: response.status, ...await response.json() };
  };
  assert.equal((await ask()).games[0].fen, 'f1');
  now += 1500;
  assert.equal((await ask()).games[0].fen, 'f1');
  now += 1000;
  assert.equal((await ask()).games[0].fen, 'f2');
  // Two at once: the second does not wait and does not ask again.
  now += 2500;
  const together = await Promise.all([ask(), ask()]);
  assert.equal(reads, 3);
  assert.deepEqual(together.map(a => a.games[0].fen).sort(), ['f2', 'f3']);
  down = true;
  now += 10_000;
  assert.equal((await ask()).games[0].fen, 'f3');
  now += 20_000;
  assert.equal((await ask()).status, 503);
  const before = reads;
  assert.equal((await ask('a,b)')).status, 404);
  env.LIVE_ROUND = 'off';
  assert.equal((await ask()).off, true);
  assert.equal(reads, before);
});

// One data center: its cache, its clock, and as many isolates as asked for.
function liveRoundPlace(t) {
  const place = {
    now: 1_798_560_000_000, stream: null, database: [], reads: { stream: 0, database: 0 }, kept: new Map(),
    writes: Promise.resolve(),
  };
  t.mock.method(Date, 'now', () => place.now);
  t.mock.method(globalThis, 'fetch', async (url) => {
    if (String(url).startsWith('https://live.chessever.com/v1/round/r1/snapshot')) {
      place.reads.stream++;
      if (!place.stream) return new Response(null, { status: 204 });
      return Response.json({ at: place.now, source: 'do', epoch: 'e1', ...place.stream });
    }
    assert.match(new URL(url).searchParams.get('select'), /,ply:live_ply_count$/);
    place.reads.database++;
    return Response.json(place.database);
  });
  const caches = globalThis.caches;
  globalThis.caches = { default: {
    match: async (key) => place.kept.get(key.url)?.clone(),
    put: async (key, response) => {
      await place.writes;
      place.kept.set(key.url, response);
    },
  } };
  t.after(() => { globalThis.caches = caches; });
  place.isolate = async (name) => (await import('./live_round.js?isolate=' + name)).liveRound;
  place.ask = async (liveRound, source = 'do') => {
    const waiting = [];
    const env = { CATALOG_SUPABASE_URL: 'https://abc.supabase.co', CATALOG_ANON_KEY: 'key', LIVE_ROUND_SOURCE: source };
    const response = await liveRound(env, { waitUntil: (work) => waiting.push(work) }, '/api/live-round/r1');
    await Promise.all(waiting);
    assert.equal(response.status, 200);
    return (await response.json()).games.map((game) => game.ply + game.status);
  };
  return place;
}
const liveRow = (id, ply, status = '*', fen = '') => ({ id, board_nr: 1, fen, status, ply });

test('a live round comes from the stream, and the database does not set it back', async (t) => {
  const place = liveRoundPlace(t);
  const one = await place.isolate('a1'), two = await place.isolate('a2');
  place.stream = { seq: 5, games: [liveRow('a', 30), liveRow('b', 11, '1-0')] };
  place.database = [liveRow('a', 28), liveRow('b', 11)];
  assert.deepEqual(await place.ask(one), ['30*', '111-0']);
  place.now += 900;
  await place.ask(one);
  assert.deepEqual(place.reads, { stream: 1, database: 0 });
  place.now += 200;
  await place.ask(one);
  assert.deepEqual(place.reads, { stream: 2, database: 0 });

  // Nobody asks for 40 s, then the stream is gone. The minute counts from
  // here, in every isolate.
  place.now += 40_000;
  place.stream = null;
  assert.deepEqual(await place.ask(one), ['30*', '111-0']);
  place.now += 21_000;
  assert.deepEqual(await place.ask(two), ['30*', '111-0']);
  place.now += 38_000;
  place.database = [liveRow('a', 31), liveRow('b', 11)];
  assert.deepEqual(await place.ask(one), ['31*', '111-0']);
  // Then the database alone decides, also about a move taken back.
  place.database = [liveRow('a', 26), liveRow('b', 11)];
  place.now += 2_000;
  assert.deepEqual(await place.ask(two), ['26*', '11*']);
  place.now += 30_000;
  assert.deepEqual(await place.ask(one), ['26*', '11*']);
});

test('games are held back by their count of moves, and by the newest answer', async (t) => {
  const place = liveRoundPlace(t);
  const one = await place.isolate('b1'), two = await place.isolate('b2');
  // A game from a set-up position: its FEN says move 40.
  const fen = '8/8/8/8/8/8/8/K1k5 w - - 0 40';
  place.stream = { seq: 9, games: [liveRow('a', 4, '*', fen)] };
  await place.ask(one);
  // An answer overtaken on its way does not replace the newer one.
  place.now += 1_100;
  place.stream = { seq: 8, games: [liveRow('a', 3, '*', fen)] };
  assert.deepEqual(await place.ask(two), ['4*']);
  place.now += 1_100;
  place.stream = null;
  place.database = [liveRow('a', 3, '*', fen)];
  assert.deepEqual(await place.ask(two), ['4*']);
  place.now += 2_100;
  place.database = [liveRow('a', 5, '*', '8/8/8/8/8/8/8/K1k5 b - - 0 1')];
  assert.deepEqual(await place.ask(one), ['5*']);
});

test('switched off, no isolate knows anything the stream has said', async (t) => {
  const place = liveRoundPlace(t);
  const one = await place.isolate('c1'), two = await place.isolate('c2');
  place.stream = { seq: 1, games: [liveRow('a', 30, '1-0')] };
  place.database = [liveRow('a', 20)];
  assert.deepEqual(await place.ask(one), ['301-0']);
  place.stream = null;
  place.now += 1_100;
  assert.deepEqual(await place.ask(one), ['301-0']);
  const { stream } = place.reads;
  for (const source of ['supabase', null, '']) {
    place.now += 2_100;
    assert.deepEqual(await place.ask(one, source), ['20*']);
    assert.deepEqual(await place.ask(two, source), ['20*']);
  }
  assert.equal(place.reads.stream, stream);
});

test('a slow write does not put an older answer over a newer one', async (t) => {
  const place = liveRoundPlace(t);
  const one = await place.isolate('d1'), two = await place.isolate('d2');
  place.stream = { seq: 1, games: [liveRow('a', 1)] };
  let release;
  place.writes = new Promise((resolve) => { release = resolve; });
  const first = place.ask(one);
  await new Promise(setImmediate);
  place.now += 1_100;
  place.stream = { seq: 2, games: [liveRow('a', 2)] };
  const second = place.ask(one);
  await new Promise(setImmediate);
  release();
  await Promise.all([first, second]);
  place.now += 100;
  assert.deepEqual(await place.ask(two), ['2*']);
});
