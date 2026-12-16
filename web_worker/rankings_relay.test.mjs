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

const request = (path, method = 'GET') => new Request('https://chessever.com' + path, { method });

async function relay(path, site, ctx, cache, now) {
  const previous = globalThis.caches;
  globalThis.caches = { default: cache };
  const realNow = Date.now;
  Date.now = () => now;
  try {
    const url = new URL('https://chessever.com' + path);
    return await relayRankings(request(path), url, site, null, ctx);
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
