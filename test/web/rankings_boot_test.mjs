import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import { playerDocument } from '../../web_worker/player_ssr.js';
import { countryPage, countryPreview } from '../../web_worker/rankings_ssr.js';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
// Mirror the release substitution in scripts/build_web.sh.
const identities = readFileSync(new URL('../../lib/desktop/rankings/federation_identities.dart', import.meta.url), 'utf8');
const codes = Object.fromEntries(Array.from(identities.matchAll(/'([a-z0-9-]+)':\s*\(\s*'([A-Z]{3})',/g),
  ([, slug, code]) => [slug, code]));
const script = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .find(([, source]) => source.includes('var relayHosts'))[1];
const api = '_rankings/api/chess-players/';
const get = { method: 'GET', credentials: 'same-origin', headers: { Accept: 'application/json' } };
const directory = { federations: [{ code: 'POL', slug: 'poland' }] };
const prefix = 'chessever.rankings.v2.';
const revision = '0123456789abcdef'.repeat(4);
const snapshot = (saved, extra = {}) => JSON.stringify({
  saved, revision, rows: Array.from({ length: 5 }, (_, i) => ({ fideid: i + 1 })), ...extra,
});

function boot(path, { streamed = null, base = 'https://chessever.com/', respond, localStorage, start = 0, release = {} } = {}) {
  const calls = [];
  const timers = [];
  let now = start;
  const window = {
    chessEverRankingCodes: codes,
    async fetch(url, init) {
      if (init?.signal?.aborted) throw init.signal.reason;
      calls.push(url);
      if (respond) return respond(url, init, calls.length);
      return Response.json(url.endsWith('/federations') ? directory : { call: calls.length });
    },
  };
  class XMLHttpRequest { open() {} }
  const source = script.replace('var streamedCountry = null;', 'var streamedCountry = ' + JSON.stringify(streamed) + ';')
    .replace('{/* ranking-start */}', JSON.stringify(release));
  runInNewContext(source, {
    window, document: { baseURI: base }, location: new URL(path, base),
    XMLHttpRequest, AbortSignal, URL, Response, TextDecoder,
    localStorage,
    Date: class extends Date { static now() { return now; } },
    setTimeout(fn, ms) { timers.push({ fn, ms }); },
  });
  return {
    calls, window,
    read: (resource, init = get) => window.fetch(new URL(resource, base + api).href, init),
    expire() {
      now += 16000;
      for (const timer of timers) if (timer.ms <= 16000) timer.fn();
    },
  };
}

test('a bundled first visit checks all twelve groups with a single marker', async () => {
  const start = Date.UTC(2026, 11, 16);
  const release = Object.fromEntries(['classical', 'rapid', 'blitz'].flatMap(list =>
    ['rating-leaders', 'women-leaders', 'junior-prospects', 'girls-prospects']
      .map(suffix => [list + '-' + suffix, start])));
  const { calls, read } = boot('rankings', { start, release });
  await new Promise(resolve => setImmediate(resolve));
  const paths = urls => urls.map(url => url.split(api)[1]);
  assert.deepEqual(paths(calls), ['publication', 'federations']);
  assert.deepEqual(await (await read('publication')).json(), {call: 1});
  assert.equal(calls.length, 2);
  const january = boot('rankings', { start: Date.UTC(2027, 0, 1), release });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(paths(january.calls).filter(p => p.endsWith('prospects?limit=5')).length, 6);
  for (const time of [start - 1, start + 35 * 86400000]) {
    assert.equal(boot('rankings', { start: time, release }).calls.length, 4);
  }
  delete release['rapid-women-leaders'];
  const partial = boot('rankings', { start, release });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(paths(partial.calls), ['publication', 'federations', 'category/rapid-women-leaders?limit=5']);
});

test('known country rows take priority over the directory and overview', () => {
  const calls = [];
  boot('chess-players/country/poland', { respond(url, init) {
    calls.push([url.split(api)[1], init.priority]);
    return Response.json({});
  } });
  assert.deepEqual(calls, [['federations','low'],['country/POL','high'],['country/POL/overview','low']]);
});

test('hub starts four reads before Flutter, each delivered exactly once', async () => {
  const { calls, read } = boot('rankings#players');
  const previews = ['classical', 'rapid', 'blitz'].map(list => 'category/' + list + '-rating-leaders?limit=5');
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
  const open = await (await read('category/rapid-rating-leaders?limit=5')).json();
  assert.match(open.url, /rapid-rating-leaders/);
  const women = read('category/rapid-women-leaders?limit=5');
  pending.resolve(Response.json({ loaded: true }));
  assert.deepEqual(await (await women).json(), { loaded: true });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(calls.length, 11); // Flutter claimed Rapid, so no duplicate warmup.
  await read('category/rapid-junior-prospects?limit=5');
  await read('category/rapid-girls-prospects?limit=5');
  assert.equal(new Set(calls).size, 13);
  assert.equal(calls.length, 13);
});

test('stored revisions survive month changes and leave publication checks to Flutter', async () => {
  const start = Date.UTC(2026, 11, 1);
  const saved = snapshot(Date.UTC(2026, 6, 1));
  const localStorage = { getItem: key => key.startsWith(prefix) ? saved : null };
  const hub = boot('rankings', { start, localStorage });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(hub.calls, []);
  assert.deepEqual(boot('chess-players/countries', { start, localStorage }).calls, []);
  const partial = boot('rankings', { start, localStorage: {
    getItem: key => key === prefix + 'rapid-women-leaders' ? null : localStorage.getItem(key),
  } });
  await new Promise(resolve => setImmediate(resolve));
  const women = 'category/rapid-women-leaders?limit=5';
  assert.deepEqual(partial.calls, ['https://chessever.com/' + api + women]);
  assert.deepEqual(await (await partial.read(women)).json(), { call: 1 });
  assert.deepEqual(await (await partial.read(women)).json(), { call: 2 });
});

test('only Juniors and Girls need new rows when the UTC year changes', async () => {
  const start = Date.UTC(2027, 0, 1);
  const localStorage = { getItem: () => snapshot(start - 1) };
  const hub = boot('rankings', { start, localStorage });
  await new Promise(resolve => setImmediate(resolve));
  const youth = ['classical', 'rapid', 'blitz'].flatMap(list =>
    ['junior', 'girls'].map(group => list + '-' + group + '-prospects'));
  assert.deepEqual(hub.calls.sort(), youth.map(slug =>
    'https://chessever.com/' + api + 'category/' + slug + '?limit=5').sort());
  for (const slug of ['rapid-junior-prospects', 'blitz-girls-prospects', 'rapid-women-leaders']) {
    const { calls } = boot('chess-players/' + slug + '?scope=all', { start, localStorage });
    assert.equal(calls.length, youth.includes(slug) ? 1 : 0);
  }
});

test('invalid, inaccessible and oversized stored values do not suppress preloads', () => {
  const start = Date.UTC(2026, 11, 1);
  for (const getItem of [
    () => snapshot(start + 1),
    () => snapshot(start, { revision: revision.toUpperCase() }),
    () => snapshot(start, { revision: revision.slice(1) }),
    () => snapshot(start, { revision: undefined }),
    () => snapshot(start, { rows: [] }),
    () => snapshot(start, { rows: null }),
    () => snapshot(start, { padding: 'x'.repeat(131072) }),
    () => '{',
    () => { throw new Error('storage disabled'); },
  ]) {
    assert.equal(boot('rankings', { start, localStorage: { getItem } }).calls.length, 4);
  }
  const localStorage = { getItem: () => snapshot(start, { padding: 'x'.repeat(8192) }) };
  assert.equal(boot('rankings', { start, localStorage }).calls.length, 3);
  assert.equal(boot('chess-players/rapid-rating-leaders', { start, localStorage }).calls.length, 0);
});

test('only exact stored list pages suppress reads, while country overview and news stay live', async () => {
  const start = Date.UTC(2027, 0, 1);
  const keys = new Set(['federations', 'page.country-v3/POL?list=rapid&scope=all',
    'page.category/rapid-rating-leaders?scope=all', 'page.country-v3/NOR',
    'page.country-v2/IND', 'page.country-v3/JPN?list=blitz',
    'page.country/POL'].map(key => prefix + key)); // Old snapshot without profile paths.
  const localStorage = { getItem: key => keys.has(key) ? snapshot(start - 1) : null };
  for (const [path, expected] of [
    ['country/poland?scope=all&list=rapid', ['country/POL/overview?list=rapid&scope=all']],
    ['country/norway', ['country/NOR/overview']],
    ['country/india', ['country/IND', 'country/IND/overview']],
    ['country/japan?list=blitz', ['country/JPN/overview?list=blitz']],
    ['country/poland/news?page=2', ['country/POL/news?page=2', 'country/POL/overview']],
    ['country/poland', ['country/POL', 'country/POL/overview']],
    ['rapid-rating-leaders?scope=all', []],
    ['rapid-rating-leaders', ['category/rapid-rating-leaders']],
  ]) {
    const { calls, read } = boot('chess-players/' + path, { start, localStorage });
    assert.deepEqual(calls, expected.map(p => 'https://chessever.com/' + api + p));
    for (const [index, resource] of expected.entries()) {
      assert.deepEqual(await (await read(resource)).json(), { call: index + 1 });
    }
    assert.equal(calls.length, expected.length);
  }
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
    ['poland/games', ['country/POL/overview']],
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

test('each claimed preload carries its original revision and storage policy', async () => {
  const { read, calls } = boot('chess-players/country/poland', {
    respond: () => Response.json({}, { headers: {
      'Cache-Control': 'no-store', 'X-Ranking-Revision': revision,
    } }),
  });
  for (const resource of ['federations', 'country/POL', 'country/POL/overview']) {
    const response = await read(resource);
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    assert.equal(response.headers.get('X-Ranking-Revision'), revision);
  }
  assert.equal(calls.length, 3);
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

for (const [slug, code] of [['uzbekistan', 'UZB'], ['philippines', 'PHI'], ['poland', 'POL']]) {
  test(slug + ' links only the 50 visible players in both HTML responses with one ranking read', async () => {
    const origin = 'https://chessever.com';
    const path = '/chess-players/country/' + slug;
    const page = { path, canonical: origin + path };
    const country = countryPage(page, html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes)));
    const players = Array.from({ length: 100 }, (_, i) => ({
      fideid: i + 1, name: 'Player ' + (i + 1), title: 'GM', country: code, rating: 2700 - i,
      profilePath: '/player/test-' + (i + 1) + '/' + (i + 1),
    }));
    for (const crawler of [false, true]) {
      const calls = [];
      const { markup } = await countryPreview(country, page, origin, {
        fetch(req) {
          calls.push(req.url);
          return Response.json({ players, nextCursor: 'more' });
        },
      }, null, crawler);
      assert.deepEqual(calls, [origin + '/api/chess-players/country/' + code]);
      const rows = markup.match(/<tbody>(.*?)<\/tbody>/s)[1];
      const links = [...rows.matchAll(/<a href="([^"]+)">([^<]+)<\/a>/g)];
      assert.equal(links.length, 50);
      for (const [i, [, href, label]] of links.entries()) {
        const url = new URL(href, origin + '/');
        assert.equal(url.pathname, players[i].profilePath);
        assert.equal(label, 'GM ' + players[i].name);
        assert.equal(playerDocument(new Request(url), url).identity, String(players[i].fideid));
      }
      assert.equal(markup.includes('chessEverCountryReady'), !crawler);
    }
  });
}

test('country player text stays escaped and cannot link to a different or unavailable profile', async () => {
  const paths = [null, undefined, '/player/someone/42', '/player/old/4-reused', '/player/test/0',
    'https://example.org/player/test/6', '//example.org/player/test/7', '/player/../8',
    '/player/test/9?from=search', '/player/test/10" onclick="alert(1)', '/player/valid/11'];
  const players = paths.map((profilePath, i) => ({
    name: '<A & B>', fideid: i === 4 ? 0 : i + 1, rating: 2200 - i, profilePath,
  }));
  const { markup } = await countryPreview({ title: 'Poland', resource: 'country/POL' },
    { path: '/chess-players/country/poland' }, 'https://chessever.com',
    { fetch: () => Response.json({ players }) }, null, true);
  const rows = markup.match(/<tbody>(.*?)<\/tbody>/s)[1];
  assert.equal(rows.match(/&lt;A &amp; B&gt;/g).length, players.length);
  assert.deepEqual(rows.match(/<a [^>]*>/g), ['<a href="player/valid/11">']);
});

test('country SSR streams 50 safe rows and hands the full page to Flutter once', async () => {
  const { default: worker } = await import('../../web_worker/index.js');
  const path = 'chess-players/country/poland?scope=all&list=rapid&email=private';
  const resource = 'country/POL?list=rapid&scope=all';
  const players = Array.from({ length: 100 }, (_, i) => ({
    name: i ? 'Player ' + (i + 1) : '</script><script>alert(1)</script>',
    fideid: i + 1, rapid_rating: 2100 - i, country: 'POL',
  }));
  const data = { players, nextCursor: 'next' };
  const site = 'https://chessever.com/';
  const rows = Promise.withResolvers();
  const response = await worker.fetch(new Request(site + path, { headers: { Cookie: 'private', Accept: 'text/html', 'User-Agent': 'Mozilla/5.0 Chrome/130.0' } }), {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes)),
      { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch(req) {
      assert.equal(req.url, site + 'api/chess-players/' + resource);
      assert.equal(req.headers.has('Cookie'), false);
      return rows.promise;
    } },
  });
  const reader = response.body.getReader();
  const first = new TextDecoder().decode((await reader.read()).value);
  assert.match(first, /var streamedCountry = "country\/POL\?list=rapid&scope=all"/);
  const preload = '<link rel="preload" href="ssr.css" as="style">';
  assert.ok(first.includes(preload));
  assert.ok(first.indexOf(preload) > first.indexOf('<base href='));
  assert.ok(first.indexOf(preload) < first.indexOf('{{flutter_bootstrap_js}}'));
  rows.resolve(Response.json(data, { headers: { 'Cache-Control': 'public, s-maxage=86400',
    'X-Ranking-Revision': revision } }));
  const tail = new TextDecoder().decode((await reader.read()).value);
  assert.match(tail, /<link rel="stylesheet" href="ssr\.css">/);
  assert.equal(tail.match(/<tbody>(.*?)<\/tbody>/s)[1].match(/<tr>/g).length, 50);
  assert.match(tail, /Player 50<\/td>/);
  assert.doesNotMatch(tail, /<script>alert/);
  const client = boot(path, { streamed: resource });
  assert.equal(client.calls.length, 2);
  const pending = client.read(resource);
  runInNewContext(tail.match(/<script>(.*?)<\/script>/s)[1], { window: client.window, document: {
    getElementById: () => ({ textContent: tail.split('id="country-rows">')[1].split('</script>')[0] }),
    querySelector: () => null,
  } });
  const result = await pending;
  assert.equal(result.headers.get('X-Ranking-Revision'), revision);
  assert.deepEqual(await result.json(), data);
  assert.equal(client.calls.length, 2);
  await client.read(resource);
  assert.equal(client.calls.length, 3);
});

test('a failed or interrupted country stream falls back to the ordinary request', async () => {
  const resource = 'country/POL';
  for (const interrupted of [false, true]) {
    const client = boot('chess-players/country/poland', { streamed: resource });
    const pending = client.read(resource);
    if (interrupted) client.expire();
    else client.window.chessEverCountryReady(null);
    assert.equal((await pending).status, 200);
    assert.equal(client.calls.at(-1), 'https://chessever.com/' + api + resource);
  }
});

test('a cold browser starts before metadata and a crawler reuses the head and standings', async t => {
  const { default: worker } = await import('../../web_worker/index.js');
  const entries = new Map();
  const previous = { caches: globalThis.caches, HTMLRewriter: globalThis.HTMLRewriter };
  t.after(() => {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) delete globalThis[key];
      else globalThis[key] = value;
    }
  });
  globalThis.caches = { default: {
    match: async key => entries.get(key.url ?? key)?.clone(),
    put: async (key, value) => entries.set(key.url ?? key, value),
  } };
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      if (selector === 'title') {
        let end;
        handler.element({ tagName: 'title', onEndTag: fn => { end = fn; } });
        handler.text({ text: 'India FIDE rankings' });
        end();
      }
      return this;
    }
    transform(response) { return response; }
  };
  const tasks = [];
  const ctx = { waitUntil: task => tasks.push(task) };
  const head = Promise.withResolvers();
  const calls = [];
  const path = 'https://chessever.com/chess-players/country/india';
  // A previous head could have published the URL despite the row's null path.
  entries.set('https://chessever.com/.chessever-apex-cache/country-head/v2/chess-players/country/india',
    Response.json({
      head: '<title>Previous rankings</title>',
      schema: [{ url: 'https://chessever.com/player/unlinked/2' }],
    }, { headers: { 'X-ChessEver-Apex-Stored-At': String(Date.now()) } }));
  const env = {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes)),
      { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch(req) {
      calls.push(req.url);
      if (req.url === path) return head.promise;
      return Response.json({ players: [
        { name: 'Test GM', fideid: 1, rating: 2600, profilePath: '/player/test-gm/1' },
        { name: 'Unlinked', fideid: 2, rating: 2580, profilePath: null },
      ], rankingSummary: {
        title: 'Top Chess Players in India – FIDE Classical Rankings',
        description: 'Test GM ranks No. 1 among active chess players representing India with a FIDE classical rating of 2600.',
      } },
        { headers: { 'Cache-Control': 'public, s-maxage=86400' } });
    } },
  };
  const visit = async ua => (await worker.fetch(new Request(path + '?year=2026', {
    headers: { 'User-Agent': ua },
  }), env, ctx)).text();
  const first = await visit('Mozilla/5.0 Chrome/130.0');
  assert.doesNotMatch(first, /player\/unlinked\/2/);
  assert.match(first, /<td><a href="player\/test-gm\/1">Test GM<\/a><\/td>/);
  assert.match(first, /<td>Unlinked<\/td>/);
  assert.match(first, /<title>Top Chess Players in India – FIDE Classical Rankings/);
  assert.match(first, /<p>Test GM ranks No\. 1/);
  head.resolve(new Response('public', { headers: { 'Content-Type': 'text/html' } }));
  await Promise.all(tasks);
  const bot = await visit('Googlebot');
  assert.doesNotMatch(bot, /player\/unlinked\/2/);
  assert.match(bot, /<title>India FIDE rankings<\/title>/);
  assert.match(bot, /<td><a href="player\/test-gm\/1">Test GM<\/a><\/td>/);
  assert.match(bot, /<td>Unlinked<\/td>/);
  assert.doesNotMatch(bot, /<script>window.chessEverCountryReady/);
  assert.deepEqual(calls.sort(), ['https://chessever.com/api/chess-players/country/IND', path]);
});

test('country summaries match the filtered URL and visible players without delaying or repeating the first batch', async () => {
  const origin = 'https://chessever.com';
  const shell = html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes));
  for (const [slug, query, title] of [
    ['india', '', 'Top Chess Players in India – FIDE Classical Rankings'],
    ['philippines', '?list=rapid', 'Top Chess Players in the Philippines – FIDE Rapid Rankings'],
    ['indonesia', '?list=blitz', 'Top Chess Players in Indonesia – FIDE Blitz Rankings'],
    ['japan', '?list=rapid&scope=all', 'Japan Chess Rankings – FIDE Rapid (All Players)'],
  ]) {
    const path = '/chess-players/country/' + slug;
    const page = { path, canonical: origin + path + query };
    const country = countryPage(page, shell);
    assert.equal(country.title, title);
    const description = 'A & B share first place. </script><script>unsafe()</script>';
    const players = Array.from({ length: slug === 'japan' ? 4 : 100 }, (_, i) => ({
      fideid: i + 1, name: 'Player ' + (i + 1), country: codes[slug], rating: 2000,
      profilePath: i === 0 ? null : i === 1 ? '/player/wrong/99' : '/player/test/' + (i + 1),
    }));
    const batch = { players, nextCursor: players.length === 100 ? 'more' : null, rankingSummary: { title, description } };
    for (const crawler of [false, true]) {
      const calls = [];
      const { markup } = await countryPreview(country, page, origin, {
        fetch(req) { calls.push(req.url); return Response.json(batch); },
      }, null, crawler);
      assert.deepEqual(calls, [origin + '/api/chess-players/country/' + codes[slug] + query]);
      assert.ok(markup.includes('<h1>' + country.heading + '</h1><p>A &amp; B share first place.'));
      assert.doesNotMatch(markup, /<script>unsafe/);
      const schema = JSON.parse(markup.match(/<script type="application\/ld\+json">(.*?)<\/script>/s)[1]);
      assert.equal(schema.url, page.canonical);
      assert.equal(schema.description, description);
      assert.equal(schema.mainEntity.numberOfItems, Math.min(players.length, 50));
      const items = schema.mainEntity.itemListElement;
      assert.equal(items.length, (markup.match(/<tr>/g) ?? []).length - 1);
      assert.equal(items[0].url, undefined);
      assert.equal(items[1].url, undefined);
      assert.equal(items[2].url, origin + '/player/test/3');
      assert.equal(items.at(-1).position, items.length);
      if (!crawler) {
        let received, meta;
        const textContent = markup.match(/<script type="application\/json" id="country-rows">(.*?)<\/script>/s)[1];
        runInNewContext(markup.match(/<script>(.*?)<\/script>/s)[1], {
          window: { chessEverCountryReady: data => {
            assert.equal(data.headers['Content-Type'], 'application/json');
            received = JSON.parse(data.bytes);
          } },
          document: {
            getElementById: id => id === 'country-rows' && { textContent },
            querySelector: () => ({ setAttribute: (_, text) => { meta = text; } }),
          },
        });
        assert.equal(meta, description);
        assert.deepEqual(received, batch);
      }
    }
  }
});

test('country summaries ignore mismatched controls and retain a neutral fallback without inventing a date', async () => {
  const path = '/chess-players/country/india';
  const origin = 'https://chessever.com';
  const page = { path, canonical: origin + path + '?list=blitz' };
  const country = countryPage(page, html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes)));
  const { markup } = await countryPreview(country, page, origin, {
    fetch: () => Response.json({ players: [], rankingSummary: {
      title: 'Top Chess Players in India – FIDE Rapid Rankings', description: 'Wrong Leader in April 2024',
    } }),
  }, null, true);
  assert.match(markup, /<p>Explore FIDE blitz ratings/);
  assert.doesNotMatch(markup, /Wrong Leader|April|No\. 1|ItemList/);
});

test('every country shell preserves the directory name, list and scope before the API responds', () => {
  const shell = html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes));
  const entries = [...identities.matchAll(/'([a-z0-9-]+)':\s*\(\s*'([A-Z]{3})',\s*'([^']+)'/g)];
  assert.equal(entries.length, Object.keys(codes).length);
  for (const [, slug, code, name] of entries) {
    const path = '/chess-players/country/' + slug;
    for (const label of ['Classical', 'Rapid', 'Blitz']) {
      for (const all of [false, true]) {
        const url = new URL(path, 'https://chessever.com');
        if (label !== 'Classical') url.searchParams.set('list', label.toLowerCase());
        if (all) url.searchParams.set('scope', 'all');
        const page = countryPage({ path, canonical: url.href }, shell);
        assert.equal(page.resource, 'country/' + code + url.search);
        assert.ok(page.heading.includes(name), slug);
        assert.equal(page.title, page.heading + ' – FIDE ' + label + (all ? ' (All Players)' : ' Rankings'));
        assert.ok(page.description.includes(name), slug);
      }
    }
  }
});

test('a failed metadata read keeps the same country title for crawlers and browsers', async () => {
  const { default: worker } = await import('../../web_worker/index.js');
  const shell = html.replace('{/* ranking-federation-codes */}', JSON.stringify(codes));
  const path = '/chess-players/country/india';
  const title = 'Top Chess Players in India – FIDE Classical Rankings';
  const description = 'A & B share first place.';
  for (const status of [503, 429, 404]) {
    const calls = [];
    const env = {
      WEB_APEX_CUTOVER: '1',
      ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
      RANKINGS_SITE: { fetch(req) {
        calls.push(req.url);
        if (new URL(req.url).pathname === path) return new Response('Unavailable', { status });
        return Response.json({
          players: [{ fideid: 1, name: 'A', rating: 2500, profilePath: '/player/a/1' },
            { fideid: 2, name: 'B', rating: 2500, profilePath: null }],
          rankingSummary: { title, description },
        });
      } },
    };
    const visit = async ua => worker.fetch(new Request('https://chessever.com' + path, {
      headers: { 'User-Agent': ua },
    }), env, { waitUntil() {} });
    const bot = await visit('Googlebot');
    const body = await bot.text();
    assert.equal(calls.length, 2);
    assert.match(body, /href="player\/a\/1"/);
    if (status === 404) {
      assert.equal(bot.headers.get('X-Robots-Tag'), 'noindex, nofollow');
      assert.doesNotMatch(body, /<title>Top Chess Players/);
      continue;
    }
    for (const document of [body, await (await visit('Mozilla/5.0 Chrome/142.0')).text()]) {
      assert.ok(document.includes('<title>' + title + ' | ChessEver</title>'));
      assert.ok(document.includes('<link rel="canonical" href="https://chessever.com' + path + '">'));
    }
    assert.match(body, /<meta name="description" content="A &amp; B share first place\."/);
    assert.match(body, /<p>A &amp; B share first place\.<\/p>/);
  }
});
