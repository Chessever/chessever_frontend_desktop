import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import { cachedEventHead, cachedPageHead, isWatchHeadPath } from '../../web_worker/metadata_cache.js';
import worker from '../../web_worker/index.js';
import { loadPageDocument } from '../../web_worker/page_ssr.js';
import { loadPlayerDocument } from '../../web_worker/player_ssr.js';
import { missingPage } from '../../web_worker/public_seo.js';

const CREATORS = 'https://chessever.com/_rankings/api/watch/creators?activity=all';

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
  async delete(key) { return this.entries.delete(typeof key === 'string' ? key : key.url); }
}

function context() {
  const pending = [];
  return { waitUntil: (promise) => pending.push(promise), settle: () => Promise.allSettled(pending) };
}

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');

// Node has no HTMLRewriter; this one reports a heading and a description,
// which is what the head is built from.
function withRewriter(t) {
  const previous = globalThis.HTMLRewriter;
  t.after(() => {
    if (previous) globalThis.HTMLRewriter = previous;
    else delete globalThis.HTMLRewriter;
  });
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      for (const [tag, text] of [['title', 'Chess Creators | ChessEver'], ['h1', 'Chess Creators']]) {
        if (selector !== tag) continue;
        let end;
        handler.element({ tagName: tag, onEndTag: fn => { end = fn; } });
        handler.text({ text });
        end();
      }
      if (selector === 'meta[content]') {
        handler.element({
          getAttribute: name => ({ name: 'description', content: 'Chess creators ranked by audience' })[name] ?? null,
        });
      }
      return this;
    }
    transform(response) { return response; }
  };
}

function env(reads) {
  return {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: (request) => {
      reads.push(new URL(request.url).pathname);
      return new Response(
        '<html><head><title>Chess Creators | ChessEver</title><meta name="description" content="Creators"></head>' +
        '<body><main><h1>Chess Creators</h1><p>Rows</p></main></body></html>',
        { headers: { 'Content-Type': 'text/html' } });
    } },
  };
}

test('every Watch page head is cached, and nothing else', () => {
  for (const path of ['/watch', '/watch/streams', '/watch/about', '/watch/creators',
    '/watch/creators/language/english', '/watch/creators/language/language-unknown']) {
    assert.equal(isWatchHeadPath(path), true, path);
  }
  for (const path of ['/watch/tour/abc', '/watch/creators/x', '/watch/creators/language/',
    '/watch/creators/language/English', '/watchlist', '/events', '/watch/']) {
    assert.equal(isWatchHeadPath(path), false, path);
  }
});

test('Watch and Events heads never share a key', async () => {
  const cache = new MemoryCache();
  const source = new URL('https://chessever.com/watch');
  await cachedEventHead(source, async () => ({ head: '<title>Events</title>' }), context(), cache);
  const watch = await cachedPageHead('watch', source, async () => ({ head: '<title>Watch</title>' }), context(), cache);
  assert.equal(watch.head, '<title>Watch</title>');
  assert.equal(cache.entries.size, 2);
});

test('a browser Creators document never waits for the website and takes its head from the edge', async t => {
  withRewriter(t);
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  try {
    const reads = [];
    const request = () => new Request('https://chessever.com/watch/creators', {
      headers: { Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/140' },
    });
    const head = html => html.split('</head>')[0].match(/<!--public-seo-start-->[\s\S]*<!--public-seo-end-->/)?.[0];
    // A cold edge answers at once with the route's own title and fills
    // the cache behind the response.
    const cold = context();
    const first = head(await (await worker.fetch(request(), env(reads), cold)).text());
    assert.doesNotMatch(first, /Chess creators ranked by audience/);
    assert.match(first, /<title>[^<]+ \| ChessEver<\/title>/);
    await cold.settle();
    assert.equal(reads.length, 1);
    const second = head(await (await worker.fetch(request(), env(reads), context())).text());
    assert.match(second, /Chess creators ranked by audience/);
    // The second document waited for no website render.
    assert.equal(reads.length, 1);
  } finally {
    globalThis.caches = previous;
  }
});

test('crawlers still read the rendered Creators page every time', async t => {
  withRewriter(t);
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  try {
    const reads = [];
    const request = () => new Request('https://chessever.com/watch/creators', {
      headers: { Accept: 'text/html', 'User-Agent': 'Googlebot/2.1' },
    });
    await (await worker.fetch(request(), env(reads), context())).text();
    const html = await (await worker.fetch(request(), env(reads), context())).text();
    assert.equal(reads.filter(path => path === '/watch/creators').length, 2);
    assert.match(html, /Chess creators ranked by audience/);
  } finally {
    globalThis.caches = previous;
  }
});

function boot(path) {
  const bootstrap = [...shell.matchAll(/<script>([\s\S]*?)<\/script>/g)]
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
    querySelector: () => null,
    getElementById: () => null,
  };
  runInNewContext(bootstrap, {
    window, document, location: new URL(path, 'https://chessever.com'),
    XMLHttpRequest: class { open() {} }, URL, Response, AbortSignal, setTimeout, clearTimeout,
  });
  return { window, network };
}

test('a Creators page starts its one list read before Flutter, and hands it over once', async () => {
  for (const path of ['/watch/creators', '/watch/creators/language/english?gender=women']) {
    const { window, network } = boot(path);
    assert.equal(network.length, 1, path);
    assert.equal(network[0].input, CREATORS);
    assert.deepEqual(await (await window.fetch(CREATORS, { method: 'GET' })).json(), { n: 1 });
    assert.equal(network.length, 1);
    // Only once; a later refresh goes to the network.
    assert.deepEqual(await (await window.fetch(CREATORS, { method: 'GET' })).json(), { n: 2 });
  }
});

test('other pages start no Creators read', () => {
  for (const path of ['/watch', '/watch/about', '/events', '/watch/creators/language/x/y']) {
    const { network } = boot(path);
    assert.equal(network.some(({ input }) => String(input).includes('/watch/creators')), false, path);
  }
});

const STREAMS = 'https://chessever.com/_rankings/api/watch/streams';

test('the Streams page starts its one library read before Flutter, and hands it over once', async () => {
  for (const path of ['/watch', '/watch/']) {
    const { window, network } = boot(path);
    assert.equal(network.length, 1, path);
    assert.equal(network[0].input, STREAMS);
    assert.equal(network[0].init.headers.Accept, 'application/json');
    assert.deepEqual(await (await window.fetch(STREAMS, { method: 'GET' })).json(), { n: 1 });
    assert.equal(network.length, 1);
    // Only once; a later refresh goes to the network.
    assert.deepEqual(await (await window.fetch(STREAMS, { method: 'GET' })).json(), { n: 2 });
  }
});

test('other pages start no Watch library read', () => {
  for (const path of ['/watch/about', '/watch/creators', '/watch/round/abc/youtube-x', '/events', '/']) {
    const { network } = boot(path);
    assert.equal(network.some(({ input }) => String(input).includes('/watch/streams')), false, path);
  }
});

test('a player entry keeps its preview markup; other kinds never store markup', async () => {
  const cache = new MemoryCache();
  const source = new URL('https://chessever.com/player/magnus-carlsen/1503014');
  const value = { head: '<title>GM Magnus Carlsen</title>', markup: '<main>header</main>' };
  await cachedPageHead('player', source, async () => value, context(), cache);
  assert.deepEqual(await cachedPageHead('player', source, async () => ({}), context(), cache), value);
  await cachedPageHead('document', source, async () => value, context(), cache);
  assert.equal(cache.entries.size, 1);
});

test('a browser /app page answers before the website and is cached by its own address', async t => {
  withRewriter(t);
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  try {
    const reads = [];
    const request = () => new Request('https://chessever.com/app/collections', {
      headers: { Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/140' },
    });
    const cold = context();
    await (await worker.fetch(request(), env(reads), cold)).text();
    await cold.settle();
    assert.equal(reads.length, 1);
    await (await worker.fetch(request(), env(reads), context())).text();
    assert.equal(reads.length, 1);
    assert.ok([...globalThis.caches.default.entries.keys()].some(key => key.includes('/document-head/v1/app/collections')));
  } finally {
    globalThis.caches = previous;
  }
});

const later = 301_000;

test('every kind of head drops its copy when the page is withdrawn, and keeps it through a failure', async t => {
  const start = Date.now();
  let now = start;
  t.mock.method(Date, 'now', () => now);
  const site = answer => ({ fetch: async () => {
    if (answer === 'timeout') throw new DOMException('timed out', 'TimeoutError');
    return new Response(answer === 404 ? 'gone' : 'upstream', { status: answer, headers: { 'Content-Type': 'text/html' } });
  } });
  withRewriter(t);
  const value = { head: '<title>GM Magnus Carlsen</title>', markup: '' };
  const page = path => ({ source: new URL(path, 'https://chessever.com'), metadataOnly: true, title: 'Page' });
  const profile = { canonical: 'https://chessever.com/player/magnus-carlsen/1503014', identity: '1503014' };
  const kinds = {
    player: [profile.canonical, answer => loadPlayerDocument(site(answer), profile, true)],
    event: ['/events/tata-steel', answer => loadPageDocument(site(answer), page('/events/tata-steel'))],
    watch: ['/watch', answer => loadPageDocument(site(answer), page('/watch'))],
    page: ['/app/events', answer => loadPageDocument(site(answer), page('/app/events'))],
    document: ['/collections/book', answer => loadPageDocument(site(answer), page('/collections/book'))],
  };
  for (const [kind, [path, load]] of Object.entries(kinds)) {
    const source = new URL(path, 'https://chessever.com');
    const cache = new MemoryCache();
    now = start;
    await cachedPageHead(kind, source, async () => value, context(), cache);
    now = start + later;
    for (const failure of [500, 503, 'timeout']) {
      const ctx = context();
      assert.deepEqual(await cachedPageHead(kind, source, () => load(failure), ctx, cache), value);
      await ctx.settle();
      assert.equal(cache.entries.size, 1, `${kind} ${failure}`);
    }
    const ctx = context();
    await cachedPageHead(kind, source, () => load(404), ctx, cache);
    await ctx.settle();
    assert.equal(cache.entries.size, 0, kind);
    // The next visit no longer names the withdrawn page's old head.
    const fallback = { head: '<title>Address</title>' };
    assert.equal(await cachedPageHead(kind, source, () => load(404), context(), cache, fallback), fallback);
  }
});

test('a page the website could not read just now keeps its copy', async () => {
  // A collection it cannot load answers 200 with a bare noindex head.
  const cache = new MemoryCache();
  const source = new URL('https://chessever.com/collections/book');
  const value = { head: '<title>Book</title>' };
  const real = Date.now;
  try {
    await cachedPageHead('document', source, async () => value, context(), cache);
    const start = real();
    Date.now = () => start + later;
    const ctx = context();
    await cachedPageHead('document', source, async () => missingPage(), ctx, cache);
    await ctx.settle();
    assert.deepEqual(await cachedPageHead('document', source, async () => ({}), context(), cache), value);
  } finally {
    Date.now = real;
  }
});

test('click ids from social and ad links reuse the clean address\'s head', async t => {
  withRewriter(t);
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  try {
    const reads = [];
    const open = async path => {
      const ctx = context();
      const html = await (await worker.fetch(new Request('https://chessever.com' + path, {
        headers: { Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/140' },
      }), env(reads), ctx)).text();
      await ctx.settle();
      return html.split('</head>')[0];
    };
    for (const path of ['/games/abcd1234', '/collections/my-book', '/openings/B90', '/app/collections']) {
      const before = reads.length;
      await open(path);
      assert.equal(reads.length, before + 1, path);
      for (const query of ['?fbclid=one', '?fbclid=two', '?gclid=x&utm_source=ad']) {
        assert.match(await open(path + query), /Chess creators ranked by audience/, path + query);
      }
      assert.equal(reads.length, before + 1, path);
    }
    // A query the website does render keeps its own head.
    const before = reads.length;
    await open('/app/collections?tab=players&fbclid=one');
    await open('/app/collections?tab=players&fbclid=two');
    assert.equal(reads.length, before + 1);
    assert.ok([...globalThis.caches.default.entries.keys()]
      .some(key => key.endsWith('/document-head/v1/app/collections?tab=players')));
  } finally {
    globalThis.caches = previous;
  }
});
