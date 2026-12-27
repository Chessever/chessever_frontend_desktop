import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';

test('binds the app and UAT relays to their corresponding website Workers', () => {
  for (const [config, service] of [
    ['wrangler.web.jsonc', 'chessever-web'],
    ['wrangler.web.uat.jsonc', 'chessever-web-uat'],
  ]) {
    const source = readFileSync(new URL(`../../${config}`, import.meta.url), 'utf8');
    assert.match(source, /"run_worker_first": \[[^\]]*"\/_rankings\/\*"/);
    assert.ok(source.includes(`"binding": "RANKINGS_SITE", "service": "${service}"`));
    assert.match(source, /"name": "RANKING_SEARCH_LIMITER"/);
  }
});

test('serves Rankings JSON at both app mounts without forwarding cookies', async () => {
  const seen = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    assert.equal(request.headers.get('Cookie'), null);
    seen.push(request.url);
    return Response.json({ players: [], nextCursor: null });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const response = await worker.fetch(new Request(
      base + '/_rankings/api/chess-players/country/NOR?list=blitz&scope=all&target=ignored',
      { headers: { Cookie: 'private=test' } },
    ), env);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { players: [], nextCursor: null });
  }
  assert.deepEqual(seen, Array(2).fill(
    'https://chessever.com/api/chess-players/country/NOR?list=blitz&scope=all',
  ));
});

test('relays list search with filters and cursors only on ranking rows', async () => {
  const paths = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    const { pathname, search } = new URL(request.url);
    paths.push(pathname + search);
    return Response.json({ players: [] });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    paths.length = 0;
    for (const path of [
      'country/NOR?list=blitz&scope=all&cursor=abc&q=Magnus+Carlsen',
      'category/rapid-rating-leaders?cursor=xyz&q=1503014',
      'country/NOR/overview?q=ignored',
      'country/NOR/news?q=ignored',
    ]) {
      const url = base + '/_rankings/api/chess-players/' + path;
      assert.equal((await worker.fetch(new Request(url), env)).status, 200);
    }
    assert.deepEqual(paths, [
      '/api/chess-players/country/NOR?list=blitz&scope=all&cursor=abc&q=Magnus+Carlsen',
      '/api/chess-players/category/rapid-rating-leaders?cursor=xyz&q=1503014',
      '/api/chess-players/country/NOR/overview',
      '/api/chess-players/country/NOR/news',
    ]);
  }
});

test('budgets filtered rankings separately from browsing and global search', async () => {
  const keys = [];
  const env = {
    RANKING_SEARCH_LIMITER: { async limit({key}) { keys.push(key); return {success:false}; } },
    RANKINGS_SITE: { async fetch(request) {
      assert.equal(request.headers.get('CF-Connecting-IP'), null);
      return Response.json({});
    } },
  };
  const request = path => worker.fetch(new Request(
    'https://app.chessever.com/_rankings/api/chess-players/' + path,
    {headers: {'CF-Connecting-IP': '192.0.2.1'}},
  ), env);
  assert.equal((await request('country/NOR?q=tari')).status, 429);
  assert.equal((await request('category/rapid-rating-leaders?q=tari')).status, 429);
  assert.equal((await request('country/NOR')).status, 200);
  assert.equal((await request('search?q=tari')).status, 200);
  assert.deepEqual(keys, Array(2).fill('ranking-search:192.0.2.1'));
});

test('rejects unsupported relay paths and write methods', async () => {
  const env = { RANKINGS_SITE: { async fetch() { assert.fail('unexpected upstream call'); } } };
  const url = 'https://app.chessever.com/_rankings/api/chess-players';
  assert.equal((await worker.fetch(new Request(url + '/other'), env)).status, 404);
  assert.equal((await worker.fetch(new Request(url + '/federations', {
    method: 'POST',
  }), env)).status, 405);
});

test('relays public country overview and Memorial data with scoped query keys', async () => {
  const urls = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    urls.push(new URL(request.url));
    return Response.json({});
  } } };
  const base = 'https://app.chessever.com/_rankings/api/chess-players';
  assert.equal((await worker.fetch(new Request(base + '/country/IND/overview?list=blitz&cursor=ignored'), env)).status, 200);
  assert.equal((await worker.fetch(new Request(base + '/memorial?q=ignored'), env)).status, 200);
  assert.deepEqual(urls.map(url => url.pathname + url.search), [
    '/api/chess-players/country/IND/overview?list=blitz',
    '/api/chess-players/memorial',
  ]);
});

test('relays federation news on both mounts with only the page parameter', async () => {
  const urls = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    urls.push(request.url);
    return Response.json({ items: [], totalCount: 0, pageSize: 24 });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const response = await worker.fetch(new Request(
      base + '/_rankings/api/chess-players/country/NOR/news?page=2&scope=all&list=blitz',
    ), env);
    assert.equal(response.status, 200);
  }
  assert.deepEqual(urls, Array(2).fill(
    'https://chessever.com/api/chess-players/country/NOR/news?page=2',
  ));
});

test('relays player editorial on both mounts without forwarding query parameters', async () => {
  const urls = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    urls.push(request.url);
    return Response.json({ about: null, news: { items: [], totalCount: 0 } });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const response = await worker.fetch(new Request(
      base + '/_rankings/api/chess-players/player/1503014/editorial?target=ignored',
    ), env);
    assert.equal(response.status, 200);
  }
  assert.deepEqual(urls, Array(2).fill(
    'https://chessever.com/api/chess-players/player/1503014/editorial',
  ));
});

test('returns an error when upstream redirects or serves HTML', async () => {
  const url = 'https://app.chessever.com/_rankings/api/chess-players/federations';
  for (const upstream of [Response.redirect('https://example.com'), new Response('<html>')]) {
    const env = { RANKINGS_SITE: { async fetch(request) {
      assert.equal(request.redirect, 'manual');
      return upstream;
    } } };
    assert.equal((await worker.fetch(new Request(url), env)).status, 502);
  }
});

test('serves the fixed Creators directory as inert text without session headers', async () => {
  const visited = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    visited.push(request.url);
    assert.equal(request.headers.get('Cookie'), null);
    assert.equal(request.headers.get('Authorization'), null);
    return new Response('<main>Chess Creators</main>', {
      headers: { 'Content-Type': 'text/html', 'Set-Cookie': 'test=value' },
    });
  } } };
  const path = '/_rankings/watch/creators';
  const response = await worker.fetch(new Request('https://app.chessever.com' + path, {
    headers: { Cookie: 'test=value', Authorization: 'Bearer test' },
  }), env);
  assert.equal(response.headers.get('Set-Cookie'), null);
  assert.equal(response.headers.get('Content-Type'), 'text/plain; charset=utf-8');
  assert.equal(await response.text(), '<main>Chess Creators</main>');
  assert.equal((await worker.fetch(new Request('https://app.chessever.com' + path + '?x=1'), env)).status, 404);
  assert.deepEqual(visited, ['https://chessever.com/watch/creators']);
});

test('relays only supported filters on creator language routes at both mounts', async () => {
  const seen = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    seen.push(request.url);
    return new Response('<main>Chess Creators</main>', {
      headers: { 'Content-Type': 'text/html' },
    });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const url = base + '/_rankings/watch/creators/language/spanish';
    const response = await worker.fetch(new Request(url + '?gender=women&activity=all&q=Jane+Doe'), env);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Content-Type'), 'text/plain; charset=utf-8');
    assert.equal((await worker.fetch(new Request(url + '?gender=unexpected'), env)).status, 400);
    assert.equal((await worker.fetch(new Request(url + '?q=one&q=two'), env)).status, 400);
    assert.equal((await worker.fetch(new Request(url + '?q=' + 'a'.repeat(161)), env)).status, 400);
    assert.equal((await worker.fetch(new Request(url + '?url=https://example.com'), env)).status, 404);
  }
  assert.deepEqual(seen, Array(2).fill(
    'https://chessever.com/watch/creators/language/spanish?gender=women&activity=all&q=Jane+Doe',
  ));
});

test('relays the public Watch artwork page as inert text', async () => {
  const env = { RANKINGS_SITE: { async fetch(request) {
    assert.equal(request.url, 'https://chessever.com/watch');
    assert.equal(request.headers.get('Cookie'), null);
    return new Response('<main class="wh-events-browser"></main>', {
      headers: { 'Content-Type': 'text/html' },
    });
  } } };
  const url = 'https://app.chessever.com/_rankings/watch';
  const response = await worker.fetch(new Request(url), env);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Type'), 'text/plain; charset=utf-8');
  assert.equal((await worker.fetch(new Request(url + '?url=https://example.com'), env)).status, 404);
});

test('published article events use a numeric, read-only path with no visitor headers or parameters', async () => {
  const seen = [];
  const env = { RANKINGS_SITE: { async fetch(req) {
    seen.push(req.url);
    assert.equal(req.headers.get('Cookie'), null);
    assert.equal(req.headers.get('Authorization'), null);
    return Response.json({ events: [{ title: 'Open', href: '/events/open' }] });
  } } };
  for (const host of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const base = host + '/_rankings/api/news/';
    const reply = await worker.fetch(new Request(base + '858/events?ignored=1',
      { headers: { Cookie: 'other=value', Authorization: 'unused' } }), env);
    assert.equal(reply.status, 200);
    assert.equal((await reply.json()).events[0].href, '/events/open');
    for (const bad of ['0/events', 'partner/events', '12/events/extra', '8', '1%2f2/events', '12345678901234567/events']) {
      assert.equal((await worker.fetch(new Request(base + bad), env)).status, 404);
    }
    assert.equal((await worker.fetch(new Request(base + '858/events', { method: 'POST' }), env)).status, 405);
  }
  assert.deepEqual(seen, Array(2).fill('https://chessever.com/api/news/858/events'));
});

test('position search forwards only a bounded FEN and optional page', async () => {
  const fen = '3r2k1/pb3ppp/1p2p1n1/1Pp1P1q1/8/P1Q1PPP1/1B1RB2P/6K1 w - - 0 1';
  const seen = [];
  const env = { RANKINGS_SITE: { async fetch(req) {
    seen.push(req.url);
    assert.equal(req.headers.get('Cookie'), null);
    assert.equal(req.headers.get('Authorization'), null);
    return Response.json({ games: [], hasMore: false });
  } } };
  for (const host of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const url = host + '/_rankings/api/games/search';
    for (const page of ['', '&page=0', '&page=200']) {
      const query = '?' + new URLSearchParams({ fen }) + page;
      const reply = await worker.fetch(new Request(url + query + '&referral=unused&other=ignored', {
        headers: { Cookie: 'unrelated=value', Authorization: 'unused' },
      }), env);
      assert.equal(reply.status, 200);
      assert.deepEqual(await reply.json(), { games: [], hasMore: false });
      assert.equal(seen.at(-1), 'https://chessever.com/api/games/search' + query);
    }
    for (const query of ['', 'fen=', 'fen=+', 'fen=' + '8'.repeat(257), 'fen=x&fen=y', 'fen=x&page=1&page=2',
        'fen=x&page=-1', 'fen=x&page=1.5', 'fen=x&page=201', 'fen=x&page=00']) {
      assert.equal((await worker.fetch(new Request(url + '?' + query), env)).status, 400);
    }
    assert.equal((await worker.fetch(new Request(url + '/extra'), env)).status, 404);
    assert.equal((await worker.fetch(new Request(url, { method: 'POST' }), env)).status, 405);
  }
  assert.equal(seen.length, 6);
});

test('relays the Watch library JSON with no visitor headers or parameters', async () => {
  const visited = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    visited.push(request.url);
    assert.equal(request.headers.get('Cookie'), null);
    assert.equal(request.headers.get('Authorization'), null);
    assert.equal(request.headers.get('Accept'), 'application/json');
    return Response.json({ schema: 1, events: [] }, { headers: { 'Set-Cookie': 'test=value' } });
  } } };
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const url = base + '/_rankings/api/watch/streams';
    const response = await worker.fetch(new Request(url, {
      headers: { Cookie: 'test=value', Authorization: 'Bearer test' },
    }), env);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Set-Cookie'), null);
    assert.equal(response.headers.get('Content-Type'), 'application/json; charset=utf-8');
    assert.deepEqual(await response.json(), { schema: 1, events: [] });
    assert.equal((await worker.fetch(new Request(url + '?after=0'), env)).status, 404);
    assert.equal((await worker.fetch(new Request(url, { method: 'POST' }), env)).status, 405);
  }
  assert.deepEqual(visited, Array(2).fill('https://chessever.com/api/watch/streams'));
});

test('keeps the last Watch library while the website cannot answer', async () => {
  const { cachedDirectory, DIRECTORY_JSON, DIRECTORY_FRESH_MS, DIRECTORY_STALE_MS } =
    await import('../../web_worker/rankings_relay.js');
  const store = new Map();
  const cache = {
    async match(key) { return store.get(key.url)?.clone(); },
    async put(key, response) { store.set(key.url, response); },
  };
  let clock = 1_000_000;
  let answer = () => Response.json({ events: ['first'] });
  let reads = 0;
  const site = { async fetch() { reads++; return answer(); } };
  const destination = new URL('/api/watch/streams', 'https://chessever.com');
  const read = () => cachedDirectory(destination, site, null, 'chessever.com',
    { cache, now: () => clock, format: DIRECTORY_JSON });
  assert.deepEqual(await (await read()).json(), { events: ['first'] });
  clock += DIRECTORY_FRESH_MS - 1;
  assert.deepEqual(await (await read()).json(), { events: ['first'] });
  assert.equal(reads, 1, 'a fresh copy is served without a website read');
  answer = () => Response.json({ error: 'loading' }, { status: 503 });
  clock += DIRECTORY_STALE_MS;
  assert.deepEqual(await (await read()).json(), { events: ['first'] },
    'a 503 from the website never replaces the last good library');
});

test('links relay isolates private reads from cookies, public cache and other routes', async () => {
  let reads = 0;
  const env = { WEB_APEX_CUTOVER: '1', RANKINGS_SITE: { async fetch(request) {
    reads++;
    assert.equal(request.url, 'https://chessever.com/api/chess-players/player/1503014/links');
    assert.equal(request.headers.get('Authorization'), 'Bearer reader');
    assert.equal(request.headers.get('Cookie'), null);
    assert.equal(request.redirect, 'manual');
    return Response.json({ accounts: [] }, { headers: { 'Cache-Control': 'public' } });
  } } };
  const url = 'https://chessever.com/_rankings/api/chess-players/player/1503014/links';
  const headers = { Authorization: 'Bearer reader', Cookie: 'private=test', 'CF-Connecting-IP': '192.0.2.1' };
  const response = await worker.fetch(new Request(url, { headers }), env);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), 'private, no-store');
  assert.equal((await worker.fetch(new Request(url), env)).status, 401);
  assert.equal((await worker.fetch(new Request(url + '?q=1', { headers }), env)).status, 400);
  const limited = await worker.fetch(new Request(url, { headers }), {
    ...env, RANKING_SEARCH_LIMITER: { limit: async ({ key }) => ({ success: key !== 'links:192.0.2.1' }) },
  });
  assert.equal(limited.status, 429);
  assert.equal(reads, 1);
});
