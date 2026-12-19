import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import { cachedEventApi, eventApiCacheKey } from '../../web_worker/event_api_cache.js';
import { cachedEventHead } from '../../web_worker/metadata_cache.js';
import worker from '../../web_worker/index.js';

const CURRENT = 'https://chessever.com/api/events/directory?filter=all&view=timeline&status=current&page=0';

class MemoryCache {
  entries = new Map();
  async match(key) {
    const entry = this.entries.get(typeof key === 'string' ? key : key.url);
    return entry && new Response(entry.bytes.slice(0), { status: entry.status, headers: entry.headers });
  }
  async put(key, response) {
    this.entries.set(typeof key === 'string' ? key : key.url, {
      status: response.status, headers: [...response.headers], bytes: await response.arrayBuffer(),
    });
  }
  // Move every stored entry back in time.
  age(seconds) {
    for (const entry of this.entries.values()) {
      entry.headers = entry.headers.map(([name, value]) => name.toLowerCase() === 'x-chessever-apex-stored-at'
        ? [name, String(Number(value) - seconds * 1000)] : [name, value]);
    }
  }
}

function site(respond) {
  const calls = [];
  return {
    calls,
    fetch(request) {
      calls.push(request);
      return respond(request, calls.length);
    },
  };
}

const page = (n, ttl = '10') => Response.json({ groups: [{ title: 'Live', cards: [] }], n }, {
  headers: { 'X-ChessEver-Event-Edge-TTL': ttl },
});

function context() {
  const tasks = [];
  return { tasks, waitUntil: (task) => tasks.push(task), settle: () => Promise.all(tasks) };
}

test('only shared public reads are keyed, in any query order', () => {
  const key = (url, init) => eventApiCacheKey(new Request(url, init))?.key;
  assert.equal(key(CURRENT), key('https://chessever.com/api/events/directory?page=0&status=current&view=timeline&filter=all'));
  assert.equal(key(CURRENT, { headers: { Origin: 'https://chessever.com' } }), key(CURRENT));
  assert.equal(key(CURRENT, { headers: { Authorization: 'Bearer x' } }), undefined);
  assert.equal(key(CURRENT, { headers: { Origin: 'https://example.com' } }), undefined);
  assert.equal(key(CURRENT, { method: 'POST' }), undefined);
  assert.equal(key('https://chessever.com/api/events/resolve?path=/x'), undefined);
  assert.equal(key(`${CURRENT}&q=${'x'.repeat(1100)}`), undefined);
});

test('a fresh entry answers without the website, an expired one at once while one read replaces it', async () => {
  const cache = new MemoryCache();
  const upstream = site((_, n) => page(n));
  const first = context();
  const miss = await cachedEventApi(new Request(CURRENT, { headers: { Cookie: 'session=private' } }), upstream, first, cache);
  assert.equal((await miss.json()).n, 1);
  assert.match(miss.headers.get('Server-Timing'), /apex-cache;desc="miss"/);
  assert.equal(miss.headers.get('Cache-Control'), 'no-store');
  assert.equal(upstream.calls[0].headers.get('Cookie'), null);
  assert.equal(upstream.calls[0].url, CURRENT);

  const hit = await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  assert.equal((await hit.json()).n, 1);
  assert.match(hit.headers.get('Server-Timing'), /desc="hit"/);
  assert.equal(hit.headers.get('X-ChessEver-Apex-Stored-At'), null);
  assert.equal(upstream.calls.length, 1);

  cache.age(60);
  const later = context();
  const answers = await Promise.all([1, 2, 3].map(() => cachedEventApi(new Request(CURRENT), upstream, later, cache)));
  for (const answer of answers) {
    assert.equal((await answer.json()).n, 1);
    assert.match(answer.headers.get('Server-Timing'), /desc="stale"/);
    assert.equal(Number(answer.headers.get('Age')) >= 60, true);
  }
  await later.settle();
  assert.equal(upstream.calls.length, 2);
  assert.equal((await (await cachedEventApi(new Request(CURRENT), upstream, context(), cache)).json()).n, 2);
});

test('concurrent misses share one website read', async () => {
  const cache = new MemoryCache();
  const release = Promise.withResolvers();
  const upstream = site(async (_, n) => {
    await release.promise;
    return page(n);
  });
  const answers = Array.from({ length: 50 }, () => cachedEventApi(new Request(CURRENT), upstream, context(), cache));
  release.resolve();
  for (const answer of await Promise.all(answers)) assert.equal((await answer.json()).n, 1);
  assert.equal(upstream.calls.length, 1);
});

test('responses the website did not mark as shared are passed through and never stored', async () => {
  const cache = new MemoryCache();
  const upstream = site((_, n) => Response.json({ n }));
  await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  const second = await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  assert.equal((await second.json()).n, 2);
  assert.equal(cache.entries.size, 0);

  const failing = site(() => Response.json({ error: 'down' }, { status: 503 }));
  const error = await cachedEventApi(new Request(CURRENT), failing, context(), cache);
  assert.equal(error.status, 503);
  assert.equal(cache.entries.size, 0);
});

test('a live entry is not served long past its TTL, but a failure falls back to it', async () => {
  const cache = new MemoryCache();
  const detail = 'https://chessever.com/api/events/detail?slug=open';
  let down = false;
  const upstream = site((_, n) => down ? Response.json({ error: 'down' }, { status: 503 }) : page(n));
  await cachedEventApi(new Request(detail), upstream, context(), cache);
  cache.age(45);
  const blocking = await cachedEventApi(new Request(detail), upstream, context(), cache);
  assert.match(blocking.headers.get('Server-Timing'), /desc="miss"/);
  assert.equal((await blocking.json()).n, 2);

  down = true;
  cache.age(45);
  const fallback = await cachedEventApi(new Request(detail), upstream, context(), cache);
  assert.equal(fallback.status, 200);
  assert.match(fallback.headers.get('Server-Timing'), /desc="stale-if-error"/);
  assert.equal((await fallback.json()).n, 2);
});

test('the head is stored only when complete and refreshed in the background', async () => {
  const cache = new MemoryCache();
  const source = new URL('https://chessever.com/events?filter=all');
  let reads = 0;
  const load = async () => ({ head: `<title>Events ${++reads}</title>`, schema: [], markup: '' });
  const ctx = context();
  assert.equal((await cachedEventHead(source, load, ctx, cache)).head, '<title>Events 1</title>');
  assert.equal((await cachedEventHead(source, load, ctx, cache)).head, '<title>Events 1</title>');
  assert.equal(reads, 1);
  cache.age(600);
  assert.equal((await cachedEventHead(source, load, ctx, cache)).head, '<title>Events 1</title>');
  await ctx.settle();
  assert.equal(reads, 2);
  assert.equal((await cachedEventHead(source, load, ctx, cache)).head, '<title>Events 2</title>');

  const missing = new URL('https://chessever.com/events/gone/about');
  const gone = async () => ({ markup: '', head: '<title>ChessEver</title>', missing: true });
  await cachedEventHead(missing, gone, ctx, cache);
  assert.equal([...cache.entries.keys()].some(key => key.includes('/events/gone')), false);
});

test('a browser Events document names its first read, and the page starts it before Flutter', async () => {
  const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const env = {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => new Response('<html><head><title>Chess Events</title></head></html>', {
      headers: { 'Content-Type': 'text/html' },
    }) },
  };
  const response = await worker.fetch(new Request('https://chessever.com/events?filter=all', {
    headers: { Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/140' },
  }), env, { waitUntil() {} });
  const html = await response.text();
  const api = html.match(/<meta name="chessever-events-api" content="([^"]+)">/)[1].replaceAll('&amp;', '&');
  assert.equal(api, CURRENT);
  assert.ok(html.indexOf('chessever-events-api') < html.indexOf('var relayHosts'));

  const bootstrap = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .find(([, script]) => script.includes('var relayHosts'))[1];
  const network = [];
  const window = {
    fetch(input, init) {
      network.push({ input, init });
      return Promise.resolve(Response.json({ n: network.length }));
    },
  };
  const document = {
    baseURI: 'https://chessever.com/',
    querySelector: (selector) => selector === 'meta[name="chessever-events-api"]' ? { content: api } : null,
    getElementById: () => null,
  };
  runInNewContext(bootstrap, {
    window, document, location: new URL('https://chessever.com/events?filter=all'),
    XMLHttpRequest: class { open() {} }, URL, Response, AbortSignal, setTimeout, clearTimeout,
  });
  // The read starts with the script, before Flutter asks.
  assert.equal(network.length, 1);
  assert.equal(network[0].input, CURRENT);
  const reordered = 'https://chessever.com/api/events/directory?page=0&status=current&view=timeline&filter=all';
  assert.deepEqual(await (await window.fetch(reordered, { method: 'GET' })).json(), { n: 1 });
  assert.equal(network.length, 1);
  // Only once; the next refresh goes to the network.
  assert.deepEqual(await (await window.fetch(CURRENT, { method: 'GET' })).json(), { n: 2 });
});

test('crawlers keep the server-rendered bootstrap and get no preload tag', async () => {
  const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const env = {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: (request) => request.headers.get('Accept') === 'text/html'
      ? new Response(null, { status: 503 }) : page(1) },
  };
  const response = await worker.fetch(new Request('https://chessever.com/events?filter=all', {
    headers: { Accept: 'text/html', 'User-Agent': 'Googlebot/2.1' },
  }), env, { waitUntil() {} });
  const html = await response.text();
  assert.doesNotMatch(html, /<meta name="chessever-events-api"/);
  assert.match(html, /id="events-bootstrap"/);
});

test('an entry the website already held keeps its age', async () => {
  const cache = new MemoryCache();
  const upstream = site((_, n) => {
    const response = page(n);
    response.headers.set('Age', '8');
    return response;
  });
  await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  cache.age(3);
  const answer = await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  assert.match(answer.headers.get('Server-Timing'), /desc="stale"/);
  assert.equal(Number(answer.headers.get('Age')), 11);
});

test('a caller that gave up still sees its own abort', async () => {
  const controller = new AbortController();
  const pending = cachedEventApi(new Request(CURRENT, { signal: controller.signal }),
    site(() => new Promise(() => {})), context(), new MemoryCache());
  controller.abort(new DOMException('gave up', 'TimeoutError'));
  await assert.rejects(pending, { name: 'TimeoutError' });
});
