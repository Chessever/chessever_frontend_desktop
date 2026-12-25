import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import { cachedEventApi, eventApiCacheKey, settleBudget } from '../../web_worker/event_api_cache.js';
import { cachedEventHead } from '../../web_worker/metadata_cache.js';
import worker from '../../web_worker/index.js';

const CURRENT = 'https://chessever.com/api/events/directory?filter=all&view=timeline&status=current&page=0';

class MemoryCache {
  entries = new Map();
  async match(key) {
    const entry = this.entries.get(typeof key === 'string' ? key : key.url);
    return entry && new Response(entry.bytes.slice(0), { status: entry.status, headers: entry.headers });
  }
  async delete(key) {
    return this.entries.delete(typeof key === 'string' ? key : key.url);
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

test('a broadcast event address is kept by the apex, answered at once and refreshed for a day', async () => {
  const RESOLVE = 'https://chessever.com/api/events/resolve?slug=gashimov-rapid&id=LAtGV6qT';
  const cache = new MemoryCache();
  // The website marks no TTL on resolve answers.
  const upstream = site((_, n) => Response.json({ path: `/events/gashimov-${n}/games?tour=LAtGV6qT` }));
  const key = (url) => eventApiCacheKey(new Request(url))?.key;
  assert.equal(key(RESOLVE), key('https://chessever.com/api/events/resolve?id=LAtGV6qT&slug=gashimov-rapid'));
  assert.equal(key('https://chessever.com/api/events/resolve?slug=gashimov-rapid'), undefined);

  const miss = await cachedEventApi(new Request(RESOLVE), upstream, context(), cache);
  assert.equal((await miss.json()).path, '/events/gashimov-1/games?tour=LAtGV6qT');
  assert.match(miss.headers.get('Server-Timing'), /desc="miss"/);
  const hit = await cachedEventApi(new Request(RESOLVE), upstream, context(), cache);
  assert.match(hit.headers.get('Server-Timing'), /desc="hit"/);
  assert.equal((await hit.json()).path, '/events/gashimov-1/games?tour=LAtGV6qT');
  assert.equal(upstream.calls.length, 1);

  // Hours later the old address still answers at once while one read replaces it.
  cache.age(6 * 3600);
  const later = context();
  const stale = await cachedEventApi(new Request(RESOLVE), upstream, later, cache);
  assert.match(stale.headers.get('Server-Timing'), /desc="stale"/);
  assert.equal((await stale.json()).path, '/events/gashimov-1/games?tour=LAtGV6qT');
  await later.settle();
  const fresh = await cachedEventApi(new Request(RESOLVE), upstream, context(), cache);
  assert.equal((await fresh.json()).path, '/events/gashimov-2/games?tour=LAtGV6qT');
});

test('an unlinked broadcast stops resolving to its old event after the next read', async () => {
  const RESOLVE = 'https://chessever.com/api/events/resolve?slug=old&id=T1';
  const cache = new MemoryCache();
  let unlinked = false;
  const upstream = site(() => unlinked
    ? Response.json({ error: 'Event not found' }, { status: 404 })
    : Response.json({ path: '/events/old/games?tour=T1' }));
  await cachedEventApi(new Request(RESOLVE), upstream, context(), cache);
  cache.age(700);
  unlinked = true;
  const later = context();
  const stale = await cachedEventApi(new Request(RESOLVE), upstream, later, cache);
  assert.match(stale.headers.get('Server-Timing'), /desc="stale"/);
  await later.settle();
  assert.equal(cache.entries.size, 0);
  const next = await cachedEventApi(new Request(RESOLVE), upstream, context(), cache);
  assert.equal(next.status, 404);
  assert.match(next.headers.get('Server-Timing'), /desc="miss"/);
});

test('a missing or foreign resolve answer is never kept', async () => {
  const cache = new MemoryCache();
  for (const respond of [
    () => Response.json({ error: 'Event not found' }, { status: 404 }),
    () => Response.json({ error: 'down' }, { status: 503 }),
    () => Response.json({ path: 'https://example.com/events/x' }),
    () => Response.json({ path: '/broadcast/x/y' }),
  ]) {
    const url = 'https://chessever.com/api/events/resolve?slug=x&id=y';
    await cachedEventApi(new Request(url), site(respond), context(), cache);
    assert.equal(cache.entries.size, 0);
  }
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

test('a crawler reads an edited event at once, while a browser keeps the fast stored head', async () => {
  const cache = new MemoryCache();
  const source = new URL('https://chessever.com/events/calendar~fide-13798/about');
  let copy = 'The festival includes two opens';
  let status = 200;
  const load = async () => status === 200 ? { head: `<meta name="description" content="${copy}">`, schema: [], markup: '' }
    : status === 404 ? { head: '<title>ChessEver</title>', missing: true, gone: true } : { markup: '' };
  const read = (current) => {
    const ctx = context();
    return cachedEventHead(source, load, ctx, cache, current ? undefined : { head: 'fallback' }, current)
      .then(async result => { await ctx.settle(); return result.head; });
  };
  await read(true);
  copy = 'Zeng Chongsheng won Classic Open A';
  // Still fresh: neither asks the website again.
  assert.match(await read(true), /festival includes/);
  cache.age(3600);
  assert.match(await read(true), /Zeng Chongsheng won/);

  copy = 'Edited again';
  cache.age(3600);
  assert.match(await read(false), /Zeng Chongsheng won/);
  assert.match(await read(false), /Edited again/);

  // An outage keeps the last good head. A withdrawn event does not.
  cache.age(3600);
  status = 503;
  assert.match(await read(true), /Edited again/);
  status = 404;
  assert.equal(await read(true), '<title>ChessEver</title>');
  assert.equal(cache.entries.size, 0);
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
  // The read starts with the script, before Flutter asks, and lets the
  // edge settle an old Current list first.
  assert.equal(network.length, 1);
  assert.equal(network[0].input, CURRENT);
  assert.equal(network[0].init.headers['X-ChessEver-Settle'], '4000');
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

const settling = (budget = '3000', url = CURRENT) =>
  new Request(url, { headers: { 'X-ChessEver-Settle': budget } });

test('the first read of an Events page waits for the replacement of an old Current page', async () => {
  const cache = new MemoryCache();
  const release = Promise.withResolvers();
  const upstream = site(async (_, n) => {
    if (n > 1) await release.promise;
    return page(n);
  });
  await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  cache.age(120);
  const waiting = cachedEventApi(settling(), upstream, context(), cache);
  // Everyone else still gets the old page at once, and shares the one read.
  const other = await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  assert.equal((await other.json()).n, 1);
  assert.match(other.headers.get('Server-Timing'), /desc="stale"/);
  release.resolve();
  const settled = await waiting;
  assert.equal((await settled.json()).n, 2);
  assert.match(settled.headers.get('Server-Timing'), /desc="settled"/);
  assert.equal(settled.headers.get('Cache-Control'), 'no-store');
  assert.equal(upstream.calls.length, 2);
  // The replacement was stored as usual.
  assert.equal((await (await cachedEventApi(new Request(CURRENT), upstream, context(), cache)).json()).n, 2);
});

test('past its budget the first read gets the old page, and the replacement still lands', async () => {
  const cache = new MemoryCache();
  const release = Promise.withResolvers();
  const upstream = site(async (_, n) => {
    if (n > 1) await release.promise;
    return page(n);
  });
  await cachedEventApi(new Request(CURRENT), upstream, context(), cache);
  cache.age(120);
  const ctx = context();
  const started = Date.now();
  const late = await cachedEventApi(settling('30'), upstream, ctx, cache);
  assert.ok(Date.now() - started < 1000);
  assert.equal((await late.json()).n, 1);
  assert.match(late.headers.get('Server-Timing'), /desc="stale"/);
  release.resolve();
  await ctx.settle();
  assert.equal((await (await cachedEventApi(new Request(CURRENT), upstream, context(), cache)).json()).n, 2);

  // A failed replacement leaves the old page in place, without waiting out the budget.
  const failing = site(() => Response.json({ error: 'down' }, { status: 503 }));
  cache.age(120);
  const kept = await cachedEventApi(settling(), failing, context(), cache);
  assert.equal((await kept.json()).n, 2);
  assert.match(kept.headers.get('Server-Timing'), /desc="stale"/);
});

test('only an old Current page, asked with a budget, is settled', () => {
  const detail = 'https://chessever.com/api/events/detail?slug=open';
  const budget = (request, age) => settleBudget(request, new URL(request.url).pathname, age);
  assert.equal(budget(settling(), 60), 3000);
  assert.equal(budget(settling('99999'), 60), 4000);
  // The app keeps a page younger than 20 s; leave room for the read's own time.
  assert.equal(budget(settling(), 12), 0);
  assert.equal(budget(settling(), 16), 3000);
  assert.equal(budget(new Request(CURRENT), 60), 0);
  assert.equal(budget(settling('soon'), 60), 0);
  assert.equal(budget(settling('-1'), 60), 0);
  assert.equal(budget(settling('3000', detail), 60), 0);
});

function documentEnv(shell, reads, release) {
  return {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: async (request) => {
      if (request.headers.get('Accept') !== 'text/html') return page(1);
      reads.push(new URL(request.url).pathname);
      await release;
      return new Response('<html><head><title>Website head</title></head></html>', {
        headers: { 'Content-Type': 'text/html' },
      });
    } },
  };
}

test('a browser Events document never waits for a head the edge does not hold yet', async (t) => {
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  const rewriter = globalThis.HTMLRewriter;
  t.after(() => {
    globalThis.caches = previous;
    if (rewriter) globalThis.HTMLRewriter = rewriter;
    else delete globalThis.HTMLRewriter;
  });
  // Node has no HTMLRewriter; this one reports the website's title.
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      if (selector === 'title') {
        let end;
        handler.element({ tagName: 'title', onEndTag: (fn) => { end = fn; } });
        handler.text({ text: 'Website head' });
        end();
      }
      return this;
    }
    transform(response) { return response; }
  };
  const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const browser = (url) => new Request(url, {
    headers: { Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/140' },
  });
  for (const url of ['https://chessever.com/events', 'https://chessever.com/events/world-championship/games',
    'https://chessever.com/app/events']) {
    const reads = [];
    const release = Promise.withResolvers();
    const ctx = context();
    // The website's head render never answers while this document is served.
    const html = await (await worker.fetch(browser(url), documentEnv(shell, reads, release.promise), ctx)).text();
    const head = html.split('</head>')[0];
    const games = url.endsWith('/games');
    if (games) assert.match(head, /<title>World Championship – Games \| ChessEver<\/title>/);
    else assert.match(head, /<title>Chess Events \| ChessEver<\/title>/, url);
    assert.equal(reads.length, 1, url);
    release.resolve();
    await ctx.settle();
    // The next visit has the website's own head, without a read.
    const next = await (await worker.fetch(browser(url), documentEnv(shell, reads, release.promise), context())).text();
    assert.match(next.split('</head>')[0], games ? /World Championship – Games/ : /Website head/, url);
    assert.equal(reads.length, 1, url);
  }
});

test('the phone Events link starts the same first read as /events', async () => {
  const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const env = {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => new Response('<html><head><title>Chess Events</title></head></html>', {
      headers: { 'Content-Type': 'text/html' },
    }) },
  };
  const api = async (url, ua = 'Mozilla/5.0 Chrome/140') => {
    const response = await worker.fetch(new Request(url, { headers: { Accept: 'text/html', 'User-Agent': ua } }), env,
      { waitUntil() {} });
    return (await response.text()).match(/<meta name="chessever-events-api" content="([^"]+)">/)?.[1]
      .replaceAll('&amp;', '&');
  };
  assert.equal(await api('https://chessever.com/app/events'), CURRENT);
  // Other periods and filtered links keep reading after the app starts.
  assert.equal(await api('https://chessever.com/app/events/past'), undefined);
  assert.equal(await api('https://chessever.com/app/events?date=2026-12-01'), undefined);
  assert.equal(await api('https://chessever.com/app/events', 'Googlebot/2.1'), undefined);
});

test('a reader that gives up first leaves the shared read alive for the next one', async () => {
  const kept = [];
  let finish;
  const slow = { fetch: () => new Promise((resolve) => { finish = resolve; }) };
  const url = 'https://chessever.com/api/events/directory?filter=all&view=timeline&status=current&page=0&stuck=1';
  const reader = new AbortController();
  const first = cachedEventApi(new Request(url, { signal: reader.signal }), slow,
    { waitUntil: (promise) => kept.push(promise) }, null);
  const gaveUp = assert.rejects(first);
  await new Promise((resolve) => setTimeout(resolve));
  reader.abort();
  await gaveUp;
  // The runtime drops a read nothing holds, and it then blocks this key forever.
  assert.equal(kept.length, 1);
  finish(Response.json({ groups: [] }));
  await Promise.all(kept);
});
