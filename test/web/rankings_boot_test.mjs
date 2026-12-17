import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
// Mirror the release substitution in scripts/build_web.sh.
const identities = readFileSync(new URL('../../lib/desktop/rankings/federation_identities.dart', import.meta.url), 'utf8');
const codes = Object.fromEntries(Array.from(identities.matchAll(/'([a-z0-9-]+)':\s*\(\s*'([A-Z]{3})',/g),
  ([, slug, code]) => [slug, code]));
const script = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .find(([, source]) => source.includes('var relayHosts'))[1]
  .replace('{/* ranking-federation-codes */}', JSON.stringify(codes));
const api = '_rankings/api/chess-players/';
const get = { method: 'GET', credentials: 'same-origin', headers: { Accept: 'application/json' } };
const directory = { federations: [{ code: 'POL', slug: 'poland' }] };

function boot(path, { base = 'https://chessever.com/', respond, localStorage, start = 0 } = {}) {
  const calls = [];
  const timers = [];
  let now = start;
  const window = {
    async fetch(url, init) {
      if (init?.signal?.aborted) throw init.signal.reason;
      calls.push(url);
      if (respond) return respond(url, init, calls.length);
      return Response.json(url.endsWith('/federations') ? directory : { call: calls.length });
    },
  };
  class XMLHttpRequest { open() {} }
  runInNewContext(script, {
    window, document: { baseURI: base }, location: new URL(path, base),
    XMLHttpRequest, AbortSignal, URL, Response, TextDecoder,
    localStorage,
    Date: class extends Date { static now() { return now; } },
    setTimeout(fn, ms) { timers.push({ fn, ms }); },
  });
  return {
    calls,
    read: (resource, init = get) => window.fetch(new URL(resource, base + api).href, init),
    expire() {
      now += 16000;
      for (const timer of timers) if (timer.ms <= 16000) timer.fn();
    },
  };
}

test('hub starts four reads before Flutter, each delivered exactly once', async () => {
  const { calls, read } = boot('rankings#players');
  const previews = ['classical', 'rapid', 'blitz'].map(list => 'category/' + list + '-rating-leaders?limit=3');
  assert.deepEqual(calls, [...previews, 'federations'].map(p => 'https://chessever.com/' + api + p));
  // Flutter has started its three Open reads, so it owns the hidden groups.
  const data = await Promise.all(previews.map(async path => (await read(path)).json()));
  assert.deepEqual(data, [{ call: 1 }, { call: 2 }, { call: 3 }]);
  assert.deepEqual(await (await read('federations')).json(), directory);
  assert.equal(calls.length, 4);
  assert.deepEqual(await (await read(previews[0])).json(), { call: 5 });
});

test('slow Flutter boot warms all groups at low priority without blocking Open or fetching twice', async () => {
  const pending = Promise.withResolvers();
  const priorities = [];
  const { calls, read } = boot('rankings', {
    respond: (url, init) => {
      priorities.push(init.priority);
      if (url.includes('/rapid-women-')) return pending.promise;
      return Response.json({ url });
    },
  });
  assert.equal(calls.length, 4);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(calls.length, 11); // Two complete cards, Rapid Open/Women, federations.
  assert.deepEqual(priorities.slice(0, 4), Array(4).fill('auto'));
  assert.deepEqual(priorities.slice(4), Array(7).fill('low'));
  const open = await (await read('category/rapid-rating-leaders?limit=3')).json();
  assert.match(open.url, /rapid-rating-leaders/);
  const women = read('category/rapid-women-leaders?limit=3');
  pending.resolve(Response.json({ loaded: true }));
  assert.deepEqual(await (await women).json(), { loaded: true });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(calls.length, 11); // Flutter claimed Rapid, so no duplicate warmup.
  await read('category/rapid-junior-prospects?limit=3');
  await read('category/rapid-girls-prospects?limit=3');
  assert.equal(new Set(calls).size, 13);
  assert.equal(calls.length, 13);
});

test('a fresh return starts zero hub reads, only missing or expired groups need network', async () => {
  const start = Date.UTC(2026, 11, 1, 0, 10);
  const localStorage = { getItem(key) {
    assert.ok(key.startsWith('chessever.rankings.preview.v1.'));
    return JSON.stringify({ saved: start - 2000 });
  } };
  const fresh = boot('rankings', { start, localStorage });
  assert.equal(fresh.calls.length, 0);
  assert.equal(boot('chess-players/countries', { start, localStorage }).calls.length, 1);
  const partial = boot('rankings', { start, localStorage: {
    getItem: key => key.includes('rapid-') ? null : localStorage.getItem(key),
  } });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(partial.calls.length, 4);
  assert.ok(partial.calls.every(url => url.includes('/rapid-')));
  for (const getItem of [
    () => JSON.stringify({ saved: start - 11 * 60_000 }), // last UTC month
    () => JSON.stringify({ saved: start + 1 }),
    () => '{',
    () => { throw new Error('storage disabled'); },
  ]) {
    assert.equal(boot('rankings', { start, localStorage: { getItem } }).calls.length, 4);
  }
  assert.equal(boot('rankings', { start: start + 30 * 60_000, localStorage }).calls.length, 4);
});

test('country opens start the correct filtered rows and overview in parallel with the directory', async () => {
  for (const base of ['https://chessever.com/', 'https://chessever.com/webapp/']) {
    const { calls, read } = boot('chess-players/country/poland/?list=rapid&scope=all&q=ignore&cursor=ignore', { base });
    const rows = 'country/POL?list=rapid&scope=all';
    const overview = 'country/POL/overview?list=rapid&scope=all';
    assert.deepEqual(calls, ['federations', rows, overview].map(path => base + api + path));
    assert.deepEqual(await (await read('federations')).json(), directory);
    for (const path of [rows, overview]) await (await read(path)).json();
    assert.equal(calls.length, 3);
  }
});

test('a slow directory does not block rows or news and unknown slugs make no guesses', async () => {
  for (const [path, expected] of [
    ['poland', ['country/POL', 'country/POL/overview']],
    ['poland/news?page=2', ['country/POL/news?page=2', 'country/POL/overview']],
    ['united-states', ['country/USA', 'country/USA/overview']],
    ['unknown', []],
    ['constructor', []],
  ]) {
    const gate = Promise.withResolvers();
    const { calls, read } = boot('chess-players/country/' + path, {
      respond: url => url.endsWith('/federations') ? gate.promise : Response.json({}),
    });
    const pending = read('federations');
    assert.deepEqual(calls, ['federations', ...expected].map(p => 'https://chessever.com/' + api + p));
    for (const resource of expected) await (await read(resource)).json();
    gate.resolve(Response.json(directory));
    assert.deepEqual(await (await pending).json(), directory);
    assert.deepEqual(calls, ['federations', ...expected].map(p => 'https://chessever.com/' + api + p));
  }
});

test('each federation identity yields one safe prefetch, with no duplicate codes', () => {
  assert.equal(Object.keys(codes).length, 205);
  assert.equal(new Set(Object.values(codes)).size, Object.keys(codes).length);
  for (const [slug, code] of Object.entries(codes)) {
    const { calls } = boot('chess-players/country/' + slug);
    assert.deepEqual(calls, ['federations', 'country/' + code, 'country/' + code + '/overview']
      .map(p => 'https://chessever.com/' + api + p));
  }
});

test('unrelated pages make no reads and only exact ranking GETs can take the preload', async () => {
  for (const path of ['events', 'chess-players', 'chess-players/missing', 'player/test/1', '']) {
    assert.equal(boot(path).calls.length, 0);
  }
  const { calls, read } = boot('chess-players/blitz-girls-prospects?scope=all');
  const page = 'category/blitz-girls-prospects?scope=all';
  assert.equal(calls.length, 1);
  await read(page, { method: 'POST' });
  await read(page, { ...get, cache: 'reload' });
  await read(page + '&cursor=next');
  await read(page + '&q=player');
  await read('https://other.example/' + api + page);
  await assert.rejects(read(page, { ...get, signal: AbortSignal.abort() }), { name: 'AbortError' });
  assert.deepEqual(await (await read(page)).json(), { call: 1 });
  assert.equal(calls.length, 6);
});

test('expired, failed and interrupted preloads fall back to the regular fetch', async () => {
  for (const failure of [
    () => Promise.reject(new Error('offline')),
    () => new Response('unavailable', { status: 503 }),
    () => new Response('<html>'),
    () => new Response(new ReadableStream({ start(c) { c.error(new Error('aborted')); } }),
      { headers: { 'Content-Type': 'application/json' } }),
  ]) {
    const { read } = boot('chess-players/countries', {
      respond: (_, __, call) => call === 1 ? failure() : Response.json(directory),
    });
    assert.deepEqual(await (await read('federations')).json(), directory);
  }
  const { read, expire } = boot('memorial');
  expire();
  assert.deepEqual(await (await read('memorial')).json(), { call: 2 });
});

test('the reader receives the original storage restrictions on preloads', async () => {
  const { read } = boot('chess-players/countries', {
    respond: () => Response.json(directory, { headers: { 'Cache-Control': 'no-store' } }),
  });
  assert.equal((await read('federations')).headers.get('Cache-Control'), 'no-store');
});

test('a completed preload remains readable if its original fetch times out before Flutter starts', async () => {
  let cancel;
  const { read } = boot('memorial', {
    respond: (_, __, call) => {
      assert.equal(call, 1);
      return new Response(new ReadableStream({
        start(controller) {
          controller.enqueue(new TextEncoder().encode('{"players":[]}'));
          controller.close();
          cancel = () => controller.error(new Error('timeout'));
        },
      }), { headers: { 'Content-Type': 'application/json' } });
    },
  });
  await new Promise(resolve => setImmediate(resolve));
  cancel();
  assert.deepEqual(await (await read('memorial')).json(), { players: [] });
});
