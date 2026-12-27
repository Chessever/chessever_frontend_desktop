// Test-only synthetic pages. No live credentials/data are used.
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DIRECTORY_FRESH_MS,
  DIRECTORY_KEEP_MS,
  DIRECTORY_STALE_MS,
  relayRankings,
  stripDirectoryScripts,
} from './rankings_relay.js';

const page = (marker) =>
  `<html><head><script>self.__next_f.push([1,"payload"])</script></head>` +
  `<body><div class="sr-directory"><div class="sr-row">${marker}</div></div>` +
  `<script type="application/ld+json">{"a":1}</script></body></html>`;

function fakeCache() {
  const entries = new Map();
  return {
    entries,
    async match(request) {
      const entry = entries.get(request.url);
      return entry && new Response(entry.body, { headers: entry.headers });
    },
    async put(request, response) {
      entries.set(request.url, { body: await response.text(), headers: response.headers });
    },
  };
}

function fakeSite(bodies) {
  const calls = [];
  return {
    calls,
    async fetch(request) {
      calls.push(request.url);
      const next = bodies.shift();
      if (next instanceof Error) throw next;
      if (typeof next === 'number') return new Response(null, { status: next });
      return new Response(next, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
    },
  };
}

function waiter() {
  const pending = [];
  return { pending, waitUntil: (promise) => pending.push(promise) };
}

async function relay(path, site, ctx, cache, now, { host = 'chessever.com', method = 'GET' } = {}) {
  const previous = globalThis.caches;
  globalThis.caches = { default: cache };
  const realNow = Date.now;
  Date.now = () => now;
  try {
    const url = new URL('https://' + host + path);
    return await relayRankings(new Request(url, { method }), url, site, null, ctx);
  } finally {
    globalThis.caches = previous;
    Date.now = realNow;
  }
}

test('strips every script and keeps the directory', () => {
  const stripped = stripDirectoryScripts(page('A'));
  assert.ok(!stripped.includes('<script'));
  assert.ok(stripped.includes('<div class="sr-row">A</div>'));
});

test('a miss reads the website once and stores the page without scripts', async () => {
  const cache = fakeCache();
  const site = fakeSite([page('A')]);
  const response = await relay('/_rankings/watch/creators?gender=women', site, waiter(), cache, 1_000);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Type'), 'text/plain; charset=utf-8');
  const body = await response.text();
  assert.ok(body.includes('sr-row">A'));
  assert.ok(!body.includes('<script'));
  assert.deepEqual(site.calls, ['https://chessever.com/watch/creators?gender=women']);
  assert.equal(cache.entries.size, 1);
  const [entry] = cache.entries.values();
  // Kept longer than it is served as is, so an old copy can cover an outage.
  assert.equal(entry.headers.get('Cache-Control'), `public, max-age=${DIRECTORY_KEEP_MS / 1000}`);
  assert.ok(DIRECTORY_KEEP_MS > DIRECTORY_STALE_MS);
});

test('a read before answering is handed to waitUntil, so it always settles', async () => {
  const ctx = waiter();
  await relay('/_rankings/watch/creators', fakeSite([page('A')]), ctx, fakeCache(), 1_000);
  assert.equal(ctx.pending.length, 1);
});

test('a fresh copy is served without reading the website', async () => {
  const cache = fakeCache();
  await relay('/_rankings/watch/creators', fakeSite([page('A')]), waiter(), cache, 1_000);
  const site = fakeSite([]);
  const ctx = waiter();
  const response = await relay('/_rankings/watch/creators', site, ctx, cache, 1_000 + DIRECTORY_FRESH_MS - 1);
  assert.ok((await response.text()).includes('sr-row">A'));
  assert.equal(site.calls.length, 0);
  assert.equal(ctx.pending.length, 0);
});

test('a stale copy is served at once and replaced in the background', async () => {
  const cache = fakeCache();
  await relay('/_rankings/watch/creators', fakeSite([page('A')]), waiter(), cache, 1_000);
  const site = fakeSite([page('B')]);
  const ctx = waiter();
  const later = 1_000 + DIRECTORY_FRESH_MS + 1;
  const response = await relay('/_rankings/watch/creators', site, ctx, cache, later);
  assert.ok((await response.text()).includes('sr-row">A'));
  assert.equal(ctx.pending.length, 1);
  await Promise.all(ctx.pending);
  const next = await relay('/_rankings/watch/creators', fakeSite([]), waiter(), cache, later + 1);
  assert.ok((await next.text()).includes('sr-row">B'));
});

test('a failed background read keeps the copy there was', async () => {
  const cache = fakeCache();
  await relay('/_rankings/watch/creators', fakeSite([page('A')]), waiter(), cache, 1_000);
  const ctx = waiter();
  const later = 1_000 + DIRECTORY_FRESH_MS + 1;
  await relay('/_rankings/watch/creators', fakeSite([new Error('down')]), ctx, cache, later);
  await Promise.all(ctx.pending);
  const next = await relay('/_rankings/watch/creators', fakeSite([503]), waiter(), cache, later + 1);
  assert.ok((await next.text()).includes('sr-row">A'));
});

test('an expired copy is read again, and served only when the website fails', async () => {
  const cache = fakeCache();
  await relay('/_rankings/watch/creators', fakeSite([page('A')]), waiter(), cache, 1_000);
  const expired = 1_000 + DIRECTORY_STALE_MS + 1;
  const fresh = await relay('/_rankings/watch/creators', fakeSite([page('B')]), waiter(), cache, expired);
  assert.ok((await fresh.text()).includes('sr-row">B'));
  const down = await relay('/_rankings/watch/creators', fakeSite([503]), waiter(), cache, expired + DIRECTORY_STALE_MS + 1);
  // (The edge drops a copy after DIRECTORY_KEEP_MS; this one is younger.)
  assert.equal(down.status, 200);
  assert.ok((await down.text()).includes('sr-row">B'));
});

test('each filter is its own copy, and failures without a copy keep their status', async () => {
  const cache = fakeCache();
  await relay('/_rankings/watch/creators', fakeSite([page('All')]), waiter(), cache, 1_000);
  const site = fakeSite([page('Spanish')]);
  const spanish = await relay('/_rankings/watch/creators/language/spanish', site, waiter(), cache, 1_001);
  assert.ok((await spanish.text()).includes('Spanish'));
  assert.equal(site.calls.length, 1);
  const missing = await relay('/_rankings/watch/creators/language/klingon', fakeSite([404]), waiter(), cache, 1_002);
  assert.equal(missing.status, 404);
  const broken = await relay('/_rankings/watch', fakeSite([500]), waiter(), cache, 1_003);
  assert.equal(broken.status, 502);
});

test('concurrent misses share one website read', async () => {
  const cache = fakeCache();
  let release;
  const gate = new Promise((resolve) => { release = resolve; });
  const calls = [];
  const site = {
    async fetch(request) {
      calls.push(request.url);
      await gate;
      return new Response(page('A'), { headers: { 'Content-Type': 'text/html' } });
    },
  };
  const first = relay('/_rankings/watch/creators?activity=all', site, waiter(), cache, 1_000);
  const second = relay('/_rankings/watch/creators?activity=all', site, waiter(), cache, 1_000);
  await new Promise((resolve) => setTimeout(resolve, 0));
  release();
  const bodies = await Promise.all([first, second].map(async (r) => (await r).text()));
  assert.equal(calls.length, 1);
  assert.ok(bodies.every((body) => body.includes('sr-row">A')));
});

test('filters are still validated before any read', async () => {
  const site = fakeSite([]);
  const bad = await relay('/_rankings/watch/creators?gender=x', site, waiter(), fakeCache(), 1_000);
  assert.equal(bad.status, 400);
  const unknown = await relay('/_rankings/watch/creators?metric=total', site, waiter(), fakeCache(), 1_000);
  assert.equal(unknown.status, 404);
  assert.equal(site.calls.length, 0);
});

function jsonSite(bodies) {
  const calls = [];
  return {
    calls,
    async fetch(request) {
      calls.push({ url: request.url, accept: request.headers.get('Accept') });
      const next = bodies.shift();
      if (typeof next === 'number') return new Response('{"error":"x"}', { status: next, headers: { 'Content-Type': 'application/json' } });
      return new Response(JSON.stringify(next), { headers: { 'Content-Type': 'application/json' } });
    },
  };
}

test('the Creators JSON is relayed, normalised and edge cached', async () => {
  const cache = fakeCache();
  const site = jsonSite([{ schema: 1, creators: [{ name: '<script>x</script>' }] }]);
  const response = await relay('/_rankings/api/watch/creators?activity=all&language=german&gender=all', site, waiter(), cache, 1_000);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Type'), 'application/json; charset=utf-8');
  // JSON is passed through untouched (no script stripping).
  assert.deepEqual(await response.json(), { schema: 1, creators: [{ name: '<script>x</script>' }] });
  // Defaults dropped, the rest in one order.
  assert.deepEqual(site.calls, [{ url: 'https://chessever.com/api/watch/creators?language=german&activity=all', accept: 'application/json' }]);
  const again = await relay('/_rankings/api/watch/creators?language=german&activity=all', jsonSite([]), waiter(), cache, 2_000);
  assert.equal((await again.json()).schema, 1);
});

test('the Creators JSON keeps the website 404 and rejects unknown filters', async () => {
  const site = jsonSite([404, 500]);
  const unknown = await relay('/_rankings/api/watch/creators?language=klingon', site, waiter(), fakeCache(), 1_000);
  assert.equal(unknown.status, 404);
  const broken = await relay('/_rankings/api/watch/creators', site, waiter(), fakeCache(), 1_000);
  assert.equal(broken.status, 502);
  for (const query of ['gender=x', 'activity=none', 'language=Bad%20Name', 'language=a&language=b']) {
    const bad = await relay('/_rankings/api/watch/creators?' + query, site, waiter(), fakeCache(), 1_000);
    assert.equal(bad.status, 400, query);
  }
  const extra = await relay('/_rankings/api/watch/creators?q=x', site, waiter(), fakeCache(), 1_000);
  assert.equal(extra.status, 404);
  assert.equal(site.calls.length, 2);
});

const ranking = '/_rankings/api/chess-players/';
const rankingPolicy = 'public, s-maxage=3600, stale-while-revalidate=86400';
const previewPlayers = [1, 2, 3, 4, 5].map(fideid => ({
  fideid, name: 'Player ' + fideid, rating: 2700 - fideid,
  rapid_rating: 2600 - fideid, blitz_rating: 2500 - fideid,
}));

function rankingsSite(policy = rankingPolicy) {
  const calls = [];
  return {
    calls,
    async fetch(request) {
      calls.push(request.url);
      const path = new URL(request.url).pathname;
      const data = path.endsWith('/federations') ? { federations: [{ code: 'POL', slug: 'poland', name: 'Poland' }] } :
        path.endsWith('/overview') ? { events: [], ratedPlayers: 1, grandmasters: 0, women: 1, juniors: 0 } :
        path.endsWith('/news') ? { items: [], totalCount: 0, pageSize: 10 } :
        path.endsWith('/memorial') ? { launchCount: 1, contributionUrl: '/memorial',
          players: [{ rank: 1, name: 'Player', title: 'GM', lastFederationCode: 'POL' }] } :
        request.url.endsWith('?limit=5') ? { players: previewPlayers } :
        { ...(path.includes('/country/') ? { rankingSummary: { title: 'Title', description: 'Text' } } : {}), players: [{ fideid: 1, name: 'Player', profilePath: '/player/player/1' }] };
      return Response.json({ ...data, revision: calls.length }, {
        headers: { 'Cache-Control': policy, 'X-Site': 'private' },
      });
    },
  };
}

test('first-page rankings keep the public headers and separate hosts, lists, scopes and preview sizes', async () => {
  const cache = fakeCache();
  const site = rankingsSite();
  const ctx = waiter();
  const paths = [
    'category/classical-rating-leaders?limit=5', 'category/classical-rating-leaders',
    'federations', 'memorial', 'country/POL', 'country/POL?list=blitz',
    'country/POL?scope=all&list=blitz', 'country/POL/overview', 'country/POL/news',
  ];
  for (const [index, path] of paths.entries()) {
    const first = await relay(ranking + path, site, ctx, cache, 1_000);
    await Promise.all(ctx.pending);
    const hit = await relay(ranking + path, site, ctx, cache, 60_999);
    assert.equal((await first.json()).revision, index + 1);
    assert.equal((await hit.json()).revision, index + 1);
    assert.deepEqual([...hit.headers], [...first.headers]);
    assert.equal(hit.headers.get('Cache-Control'), rankingPolicy);
    assert.equal(hit.headers.get('X-Content-Type-Options'), 'nosniff');
    assert.equal(hit.headers.get('X-Site'), null);
  }
  const same = await relay(ranking + 'country/POL?list=blitz&scope=all', site, ctx, cache, 2_000);
  assert.equal((await same.json()).revision, 7);
  assert.equal(site.calls.length, paths.length);
  await relay(ranking + 'country/POL', site, ctx, cache, 2_000, { host: 'preview.example' });
  await Promise.all(ctx.pending);
  assert.equal(site.calls.length, paths.length + 1);
});

const revision = 'X-Ranking-Revision';
const playerRevision = 'a'.repeat(64);
const federationRevision = 'b'.repeat(64);
const marker = 'https://chessever.com/api/chess-players/publication';

function publicationSite() {
  const lists = rankingsSite();
  return {
    lists: lists.calls,
    checks: 0,
    current: { players: playerRevision, federations: federationRevision },
    async fetch(request) {
      if (request.url === marker) {
        this.checks++;
        return Response.json(this.current, { headers: { 'Cache-Control': 'public, max-age=0, s-maxage=60' } });
      }
      const reply = await lists.fetch(request);
      const id = request.url.endsWith('/federations') ? this.current.federations : this.current.players;
      if (id) reply.headers.set(revision, id);
      return reply;
    },
  };
}

test('a verified country list from before profile paths cannot hide new links', async () => {
  const cache = fakeCache();
  const ctx = waiter();
  const path = ranking + 'country/POL';
  const old = { players: [{ fideid: 1, name: 'Player' }] };
  const headers = { 'Cache-Control': rankingPolicy, [revision]: playerRevision };
  const site = publicationSite();
  const legacy = { fetch: () => Response.json(old, { headers }) };
  await relay(path, legacy, ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  assert.equal(cache.entries.size, 0, 'do not persist an old API response during rollout');
  cache.entries.set('https://chessever.com/_rankings/list-cache/v2/api/chess-players/country/POL', {
    body: JSON.stringify(old), headers: new Headers({ ...headers,
      'X-Ranking-Cache-Control': rankingPolicy, 'X-Directory-Stored-At': '1000' }),
  });
  const result = await relay(path, site, ctx, cache, 2_000);
  assert.equal((await result.json()).players[0].profilePath, '/player/player/1');
  assert.equal(site.lists.length, 1);
  assert.equal(site.checks, 0);
});

test('a single short-lived publication verifies category, country and federation data independently', async () => {
  const cache = fakeCache();
  const site = publicationSite();
  const ctx = waiter();
  const paths = ['category/rapid-women-leaders?limit=5', 'category/classical-rating-leaders',
    'country/POL?list=rapid&scope=all', 'federations'];
  const read = async time => {
    const revisions = [];
    for (const path of paths) {
      const response = await relay(ranking + path, site, ctx, cache, time);
      await Promise.all(ctx.pending);
      assert.equal(response.headers.get('Cache-Control'), rankingPolicy);
      assert.equal(response.headers.get('X-Site'), null);
      assert.equal(response.headers.get(revision), path === 'federations' ? site.current.federations : site.current.players);
      revisions.push((await response.json()).revision);
    }
    return revisions;
  };
  const start = Date.UTC(2026, 10, 25);
  const later = Date.UTC(2026, 11, 12);
  assert.deepEqual(await read(start), [1, 2, 3, 4]);
  assert.equal(site.checks, 0, 'no extra read on a cold start');
  assert.deepEqual(await read(later), [1, 2, 3, 4]);
  assert.equal(site.checks, 1);
  const browser = await relay(ranking + 'publication?force=1', site, ctx, cache, later + 59_999);
  assert.deepEqual(await browser.json(), site.current);
  assert.equal(site.checks, 1);
  site.current.players = 'c'.repeat(64);
  assert.deepEqual(await read(later + 60_000), [5, 6, 7, 4]);
  site.current.federations = 'd'.repeat(64);
  assert.deepEqual(await read(later + 120_000), [5, 6, 7, 8]);
  assert.equal(site.checks, 3);
  assert.deepEqual(await read(later + 46 * 86_400_000), [9, 10, 11, 12]);
});

test('public marker requests and verified edge hits coalesce and never serve a known old revision on error', async () => {
  const site = publicationSite();
  const cache = fakeCache();
  const ctx = waiter();
  const path = ranking + 'country/POL';
  await relay(path, site, ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  const gate = Promise.withResolvers();
  const upstream = site.fetch.bind(site);
  site.current.players = 'c'.repeat(64);
  site.fetch = async request => {
    if (request.url !== marker) return Response.json({ error: 'unavailable' }, { status: 503 });
    await gate.promise;
    return upstream(request);
  };
  const first = relay(path, site, ctx, cache, 2_000);
  const second = relay(ranking + 'publication', site, ctx, cache, 2_000);
  await new Promise(resolve => setTimeout(resolve, 0));
  gate.resolve();
  const [list, check] = await Promise.all([first, second]);
  await Promise.all(ctx.pending);
  assert.equal(list.status, 503);
  assert.deepEqual(await check.json(), site.current);
  assert.equal(site.checks, 1);
});

test('a delayed marker can finish after a usable ranking has answered', { timeout: 3000 }, async () => {
  const site = publicationSite();
  const cache = fakeCache();
  const ctx = waiter();
  const path = ranking + 'country/POL';
  await relay(path, site, ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  const gate = Promise.withResolvers();
  const upstream = site.fetch.bind(site);
  site.fetch = async request => {
    if (request.url === marker) await gate.promise;
    return upstream(request);
  };
  const hit = await relay(path, site, ctx, cache, 2_000);
  assert.equal((await hit.json()).revision, 1);
  assert.equal(site.lists.length, 1);
  gate.resolve();
  await Promise.all(ctx.pending);
  const check = await relay(ranking + 'publication', site, ctx, cache, 3_000);
  assert.deepEqual(await check.json(), site.current);
  assert.equal(site.checks, 1);
});

test('revisions require public shareable responses on both lists and publications', async () => {
  for (const extra of [{ 'Cache-Control': 'private, s-maxage=60' }, { 'Set-Cookie': 'hidden' }, { Vary: '*' }]) {
    const cache = fakeCache();
    const ctx = waiter();
    const headers = { [revision]: playerRevision, 'Cache-Control': rankingPolicy, ...extra };
    const site = { fetch: async () => Response.json({ players: previewPlayers }, { headers }) };
    const list = await relay(ranking + 'country/POL', site, ctx, cache, 1_000);
    assert.equal(list.headers.get(revision), null);
    assert.equal(list.headers.get('Cache-Control'), headers['Cache-Control']);
    site.fetch = async () => Response.json({ players: playerRevision, federations: null }, { headers });
    assert.equal((await relay(ranking + 'publication', site, ctx, cache, 1_000)).status, 502);
    await Promise.all(ctx.pending);
    assert.equal(cache.entries.size, 0);
  }
});

test('unavailable or malformed publications do not extend the normal country lifetime', async () => {
  for (const players of [null, 'A'.repeat(64), 'bad']) {
    const site = publicationSite();
    const cache = fakeCache();
    const ctx = waiter();
    const read = time => relay(ranking + 'country/POL', site, ctx, cache, time);
    await read(1_000);
    await Promise.all(ctx.pending);
    site.current.players = players;
    assert.equal((await (await read(2_000)).json()).revision, 1);
    const expired = await read(601_000);
    assert.equal((await expired.json()).revision, 2);
    assert.equal(expired.headers.get(revision), null);
    await Promise.all(ctx.pending);
  }
});

test('search, news, and overview do not inherit list revisions and cursors bypass the cache', async () => {
  const site = publicationSite();
  const cache = fakeCache();
  const ctx = waiter();
  for (const path of ['country/POL?q=abc', 'country/POL/news', 'country/POL/overview', 'search?q=abc']) {
    const response = await relay(ranking + path, site, ctx, cache, 1_000);
    assert.equal(response.headers.get(revision), null);
  }
  for (let i = 0; i < 2; i++) {
    const next = await relay(ranking + 'country/POL?cursor=abc', site, ctx, cache, 2_000);
    assert.equal(next.headers.get(revision), playerRevision);
  }
  await Promise.all(ctx.pending);
  assert.equal(site.checks, 0);
  assert.equal(site.lists.length, 6);
});

test('without a revision, all twelve hub previews and federations refresh after five minutes and expire within a day', async () => {
  const paths = ['federations'];
  for (const list of ['classical', 'rapid', 'blitz']) {
    for (const group of ['rating-leaders', 'women-leaders', 'junior-prospects', 'girls-prospects']) {
      paths.push(`category/${list}-${group}?limit=5`);
    }
  }
  for (const path of paths) {
    const site = rankingsSite();
    const cache = fakeCache();
    const ctx = waiter();
    const read = async age => {
      const response = await relay(ranking + path, site, ctx, cache, 1_000 + age);
      await Promise.all(ctx.pending);
      return (await response.json()).revision;
    };
    assert.equal(await read(0), 1);
    assert.equal([...cache.entries.values()][0].headers.get('Cache-Control'), 'public, max-age=86400', path);
    assert.equal(await read(299_999), 1);
    assert.equal(site.calls.length, 1);
    assert.equal(await read(300_000), 1);
    assert.equal(await read(300_001), 2);
    const day = 86_400_000;
    const lastRefresh = 300_000 + day - 1;
    assert.equal(await read(lastRefresh), 2);
    assert.equal(site.calls.length, 3);
    assert.equal(await read(lastRefresh + day), 4);
  }
});

test('hub reuse respects upstream freshness, explicit stale allowance and the one-hour fresh cap', async () => {
  const path = ranking + 'category/rapid-women-leaders?limit=5';
  for (const [directives, keep] of [
    ['s-maxage=7200', 3600],
    ['s-maxage=3600', 3600],
    ['s-maxage=120, stale-while-revalidate=45', 165],
    ['s-maxage=120, stale-while-revalidate=bad', 120],
    ['s-maxage=120, stale-while-revalidate=60, must-revalidate', 120],
  ]) {
    const site = rankingsSite('public, ' + directives);
    const cache = fakeCache();
    const ctx = waiter();
    await relay(path, site, ctx, cache, 1_000);
    await Promise.all(ctx.pending);
    const down = jsonSite([503, 503, 503]);
    if (keep < 3600) {
      // One tenth of a 120-second freshness window, even with stale reuse.
      await relay(path, down, ctx, cache, 12_999);
      assert.equal(down.calls.length, 0);
      await relay(path, down, ctx, cache, 13_000);
      await Promise.all(ctx.pending);
      assert.equal(down.calls.length, 1);
    }
    const hit = await relay(path, down, ctx, cache, 1_000 + keep * 1000 - 1);
    assert.equal((await hit.json()).revision, 1, directives);
    await Promise.all(ctx.pending);
    assert.equal(down.calls.length, keep < 3600 ? 2 : 1);
    const expired = await relay(path, down, ctx, cache, 1_000 + keep * 1000);
    assert.equal(expired.status, 503, directives);
    await Promise.all(ctx.pending);
  }
});

test('hub previews without a verified publication expire at the next UTC month', async () => {
  const midnight = Date.UTC(2026, 11, 1);
  for (const path of ['category/blitz-rating-leaders?limit=5', 'federations']) {
    const site = rankingsSite();
    const cache = fakeCache();
    const ctx = waiter();
    await relay(ranking + path, site, ctx, cache, midnight - 1);
    await Promise.all(ctx.pending);
    const next = await relay(ranking + path, site, ctx, cache, midnight);
    assert.equal((await next.json()).revision, 2);
    await Promise.all(ctx.pending);
  }
});

test('junior and girls lists separate in-flight reads at the UTC year cutoff', async () => {
  const midnight = Date.UTC(2027, 0, 1);
  for (const path of ['category/blitz-junior-prospects?limit=5', 'category/classical-girls-prospects']) {
    const site = rankingsSite();
    const cache = fakeCache();
    const ctx = waiter();
    const gate = Promise.withResolvers();
    const put = cache.put;
    cache.put = async (...args) => { await gate.promise; return put(...args); };
    const dec = await relay(ranking + path, site, ctx, cache, midnight - 1);
    const jan = await relay(ranking + path, site, ctx, cache, midnight);
    gate.resolve();
    await Promise.all(ctx.pending);
    assert.equal((await dec.json()).revision, 1);
    assert.equal((await jan.json()).revision, 2);
    assert.equal(cache.entries.size, 2);
  }
});

test('full lists, all-player scope, other categories and country reads keep the ten-minute cap', async () => {
  for (const resource of [
    'category/classical-rating-leaders', 'category/classical-women-leaders?scope=all&limit=5',
    'category/rapid-grandmaster-leaders?limit=5', 'category/grandmaster-leaders?limit=5', 'country/POL',
  ]) {
    const site = rankingsSite();
    const cache = fakeCache();
    const ctx = waiter();
    await relay(ranking + resource, site, ctx, cache, 1_000);
    await Promise.all(ctx.pending);
    const next = await relay(ranking + resource, site, ctx, cache, 601_000);
    await Promise.all(ctx.pending);
    assert.equal((await next.json()).revision, 2, resource);
  }
});

test('incomplete, invalid or private previews never replace a previously valid hub copy', async () => {
  const path = ranking + 'category/blitz-girls-prospects?limit=5';
  const cache = fakeCache();
  const ctx = waiter();
  await relay(path, rankingsSite(), ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  const [a, b, c, d, e] = previewPlayers;
  const invalid = [
    [a, b, c], [a, b, c, d], [...previewPlayers, a], [a, b, c, d, null], [a, b, c, d, a],
    [a, b, c, d, { ...e, fideid: 0 }], [a, b, c, d, { ...e, name: '  ' }],
    [a, b, c, d, { ...e, blitz_rating: null }], [a, b, c, d, { ...e, blitz_rating: 0 }],
    [a, b, c, d, { ...e, blitz_rating: '2700' }],
  ];
  const headers = { 'Cache-Control': rankingPolicy };
  for (const reply of [
    ...invalid.map(players => Response.json({ players }, { headers })),
    Response.json({ players: previewPlayers }, { headers: { 'Cache-Control': 'private, s-maxage=3600' } }),
    Response.json({ players: previewPlayers }, { headers: { ...headers, 'Set-Cookie': 'test=1' } }),
    Response.json({ players: previewPlayers }, { headers, status: 503 }),
  ]) {
    const hit = await relay(path, { fetch: async () => reply }, ctx, cache, 4_000_000);
    await Promise.all(ctx.pending);
    assert.equal((await hit.json()).revision, 1);
    assert.equal(JSON.parse([...cache.entries.values()][0].body).revision, 1);
  }
});

test('a missing ranking shares a single read and answers before a slow cache write finishes', async () => {
  const cache = fakeCache();
  const site = rankingsSite();
  const ctx = waiter();
  const put = cache.put;
  const gate = Promise.withResolvers();
  cache.put = async (...args) => { await gate.promise; return put(...args); };
  const read = () => relay(ranking + 'country/POL', site, ctx, cache, 1_000);
  const first = await read();
  const second = await read();
  assert.equal(site.calls.length, 1);
  assert.deepEqual(await first.json(), await second.json());
  assert.equal(cache.entries.size, 0);
  gate.resolve();
  await Promise.all(ctx.pending);
  assert.equal(cache.entries.size, 1);
});

test('a stale overview refreshes in the background and never outlives the upstream shared TTL', async () => {
  const path = ranking + 'country/POL/overview';
  const cache = fakeCache();
  const site = rankingsSite('public, s-maxage=300, stale-while-revalidate=3600');
  const ctx = waiter();
  await relay(path, site, ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  const stale = await relay(path, site, ctx, cache, 31_000);
  assert.equal((await stale.json()).revision, 1);
  await Promise.all(ctx.pending);
  const fresh = await relay(path, site, ctx, cache, 32_000);
  assert.equal((await fresh.json()).revision, 2);
  const down = jsonSite([503, 503]);
  const retrying = await relay(path, down, ctx, cache, 61_000);
  assert.equal((await retrying.json()).revision, 2);
  await Promise.all(ctx.pending);
  const expired = await relay(path, down, ctx, cache, 331_000);
  assert.equal(expired.status, 503);
  assert.deepEqual(await expired.json(), { error: 'x' });
  await Promise.all(ctx.pending);
});

test('search, later pages, arbitrary filters, editorial and HEAD bypass the ranking cache', async () => {
  const cache = fakeCache();
  const site = rankingsSite();
  const ctx = waiter();
  for (const path of [
    'search?q=test', 'country/POL?q=test', 'category/rapid-rating-leaders?cursor=abc',
    'country/POL/news?page=2', 'category/rapid-rating-leaders?limit=17',
    'category/rapid-rating-leaders?limit=3', 'category/unknown-list?limit=5',
    'country/POL?list=unknown', 'player/123/editorial',
  ]) await relay(ranking + path, site, ctx, cache, 1_000);
  await relay(ranking + 'federations', site, ctx, cache, 1_000, { method: 'HEAD' });
  assert.equal(ctx.pending.length, 0);
  assert.equal(cache.entries.size, 0);
});

test('the ranking cache ignores private, malformed and failed replies and tolerates cache outages', async () => {
  const path = ranking + 'country/POL';
  const cache = fakeCache();
  const ctx = waiter();
  for (const policy of ['private, s-maxage=300', 'public, s-maxage=300, no-store',
    'public, s-maxage=300, no-cache', 'public, s-maxage=0', 'public', '']) {
    await relay(path, rankingsSite(policy), ctx, cache, 1_000);
    await Promise.all(ctx.pending);
  }
  const headers = { 'Cache-Control': rankingPolicy, 'Content-Type': 'application/json' };
  for (const reply of [
    new Response('{"players":', { headers }),
    Response.json({ error: 'no data' }, { headers }),
    Response.json({ players: [] }, { headers }),
    Response.json({ players: [null] }, { headers }),
    Response.json({ players: [{ fideid: 1 }] }, { headers }),
    Response.json({ players: [{ name: 'Player' }] }, { headers }),
    Response.json({ players: [{ fideid: 1, name: 'Player' }] }, { headers: { ...headers, 'Set-Cookie': 'test=1' } }),
    Response.json({ error: 'unavailable' }, { status: 503, headers }),
  ]) {
    const result = await relay(path, { fetch: async () => reply }, ctx, cache, 1_000);
    assert.equal(result.status, reply.status);
    await Promise.all(ctx.pending);
  }
  for (const [endpoint, data] of [
    ['federations', { federations: [{ code: 'POL' }] }],
    ['memorial', { players: [null] }],
    ['country/POL/news', { items: [null], pageSize: 10, totalCount: 1 }],
  ]) {
    await relay(ranking + endpoint, { fetch: async () => Response.json(data, { headers }) }, ctx, cache, 1_000);
    await Promise.all(ctx.pending);
  }
  const partial = { events: [], ratedPlayers: 1, grandmasters: 0, women: null, juniors: 0 };
  const overview = await relay(path + '/overview', {
    fetch: async () => Response.json(partial, { headers }),
  }, ctx, cache, 1_000);
  assert.deepEqual(await overview.json(), partial);
  await Promise.all(ctx.pending);
  assert.equal(cache.entries.size, 0);
  cache.match = cache.put = async () => { throw new Error('cache down'); };
  const response = await relay(path, rankingsSite(), ctx, cache, 1_000);
  assert.deepEqual(await response.json(), {
    rankingSummary: { title: 'Title', description: 'Text' },
    players: [{ fideid: 1, name: 'Player', profilePath: '/player/player/1' }], revision: 1,
  });
  await Promise.all(ctx.pending);
});

test('old country pages cannot hide new summaries for an unchanged ranking revision', async () => {
  const cache = fakeCache();
  const ctx = waiter();
  const path = ranking + 'country/POL?list=blitz';
  const old = { players: [{ fideid: 1, name: 'Player', profilePath: '/player/player/1' }] };
  const headers = { 'Cache-Control': rankingPolicy, [revision]: playerRevision };
  const legacy = { fetch: () => Response.json(old, { headers }) };
  await relay(path, legacy, ctx, cache, 1_000);
  await Promise.all(ctx.pending);
  assert.equal(cache.entries.size, 0);
  cache.entries.set('https://chessever.com/_rankings/list-cache/v3/api/chess-players/country/POL?list=blitz', {
    body: JSON.stringify(old), headers: new Headers({ ...headers,
      'X-Ranking-Cache-Control': rankingPolicy, 'X-Directory-Stored-At': '1000' }),
  });
  const rankingSummary = { title: 'Top Chess Players in Japan – FIDE Blitz Rankings', description: 'Blitz list for Japan.' };
  const current = { fetch: () => Response.json({ ...old, rankingSummary }, { headers }) };
  const result = await relay(path, current, ctx, cache, 2_000);
  assert.deepEqual((await result.json()).rankingSummary, rankingSummary);
  await Promise.all(ctx.pending);
  assert.equal(cache.entries.size, 2);
});
