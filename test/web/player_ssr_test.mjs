import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { playerDocument } from '../../web_worker/player_ssr.js';
import { profileHeader } from '../../web_worker/app_shell.js';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const siteProfile = 'https://chessever.com/player/magnus-carlsen/1503014';
const appProfile = 'https://app.chessever.com/player/magnus-carlsen/1503014/overview';
const person = {
  '@type': 'Person', '@id': `${siteProfile}#player`, name: 'Magnus Carlsen', honorificPrefix: 'GM', url: siteProfile,
};
const publisher = { '@type': 'Organization', '@id': 'https://chessever.com/#organization', name: 'ChessEver' };
const page = {
  '@type': 'ProfilePage', url: siteProfile, mainEntity: { '@id': person['@id'] },
  publisher: { '@id': publisher['@id'] },
  description: 'FIDE ratings <and> games',
};
const breadcrumb = { '@type': 'BreadcrumbList', itemListElement: [] };
const other = { '@type': 'ItemList', name: 'Recent games' };

// Model HTMLRewriter's script text and end-tag callbacks for Node.
globalThis.HTMLRewriter = class {
  on(selector, handler) {
    if (selector === 'script[type="application/ld+json"]') this.handler = handler;
    return this;
  }

  transform(response) {
    const handler = this.handler;
    return new Response(new ReadableStream({
      async start(controller) {
        const source = await response.text();
        for (const [, json] of source.matchAll(/<script type="application\/ld\+json">(.*?)<\/script>/gs)) {
          let end;
          handler.element({ onEndTag: (callback) => { end = callback; } });
          handler.text({ text: json.slice(0, 4) });
          handler.text({ text: json.slice(4) });
          end();
        }
        controller.close();
      },
    }));
  }
};

function profileResponse(...nodes) {
  return new Response(`<script type="application/ld+json">${JSON.stringify({ '@graph': nodes })}</script>`, {
    headers: { 'Content-Type': 'text/html' },
  });
}

function fixture(upstream) {
  const requests = [];
  return { requests, env: {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: (request) => {
      requests.push(request);
      return upstream(request);
    } },
  } };
}

test('renders the website profile graph and public summary on the Flutter overview URL', async () => {
  const { requests, env } = fixture(() => profileResponse(publisher, person, page, breadcrumb, other));
  const response = await worker.fetch(new Request(appProfile, { headers: { Cookie: 'session=private' } }), env);
  const html = await response.text();
  assert.equal(requests[0].url, siteProfile);
  assert.equal(requests[0].headers.get('Cookie'), null);
  assert.equal(response.headers.get('Link'), `<${siteProfile}>; rel="canonical"`);
  assert.match(html, /<div id="public-page-preview"><link rel="stylesheet" href="ssr\.css"><main>/);
  assert.match(html, /<title>GM Magnus Carlsen \| ChessEver<\/title>/);
  assert.ok(html.includes(`<link rel="canonical" href="${siteProfile}">`));
  assert.match(html, /name="description" content="FIDE ratings &lt;and&gt; games"/);
  assert.equal(html.match(/name="description"/g)?.length, 1);
  assert.match(html, /<h1>GM Magnus Carlsen<\/h1>/);
  assert.match(html, /<p>FIDE ratings &lt;and&gt; games<\/p>/);
  const structured = JSON.parse(html.match(/<script type="application\/ld\+json">([^<]+)<\/script>/)[1]);
  assert.deepEqual(structured['@graph'], [publisher, person, page, breadcrumb]);
  assert.ok(html.indexOf('{{flutter_bootstrap_js}}') < html.indexOf('<h1>GM Magnus'));
});

// Fischer's page asked for a FIDE photo that does not exist (December 2026).
test('a legend shows the memorial picture with its credit, never a missing FIDE photo', () => {
  const legend = { name: 'Robert James Fischer', deathDate: '2008-01-17', image: {
    '@type': 'ImageObject', url: 'https://chessever.com/images/memorial/players/robert-james-fischer.webp', creditText: 'Ulrich Kohls',
    copyrightNotice: 'CC BY-SA 3.0', license: 'https://creativecommons.org/licenses/by-sa/3.0', acquireLicensePage: 'https://commons.wikimedia.org/wiki/File:Bobby.jpg',
  } };
  const header = person => profileHeader(person, new URL('https://chessever.com/player/robert-james-fischer/2000016'), 'about', new Set());
  assert.match(header(legend), /src="https:\/\/chessever\.com\/images\/memorial\/players\/robert-james-fischer\.webp".*Photo: Ulrich Kohls · <a href="https:\/\/creativecommons/s);
  assert.doesNotMatch(header(legend) + header({ ...legend, image: undefined }), /player-photos/);
  assert.match(header({ ...legend, image: { url: 'https://example.org/x.webp' }, deathDate: undefined }), /player-photos\/fide\/2000016/);
});

const browserHeaders = { 'User-Agent': 'Mozilla/5.0 Chrome/130.0', Accept: 'text/html' };

test('a browser gets one escaped overview header from the existing public graph', async t => {
  const player = { ...person, name: 'Magnus Carlsen $& <b>', nationality: 'N&R', birthDate: '1990',
    additionalProperty: [{ name: 'classicalRating', value: 2800 }, { name: 'blitzRating', value: '<bad>' }] };
  const history = t.mock.method(globalThis, 'fetch', async () => { throw new Error('unexpected request'); });
  for (const url of [siteProfile, siteProfile + '/overview']) {
    const { requests, env } = fixture(() => profileResponse(publisher, player, page, breadcrumb, other));
    env.WEB_APEX_CUTOVER = '1';
    const response = await worker.fetch(new Request(url, {
      headers: { ...browserHeaders, Cookie: 'session=private', Authorization: 'private' },
    }), env);
    const html = await response.text();
    assert.deepEqual(requests.map(r => r.url), [siteProfile]);
    assert.equal(requests[0].headers.has('Cookie'), false);
    assert.equal(requests[0].headers.has('Authorization'), false);
    assert.equal(response.headers.get('Link'), '<' + siteProfile + '>; rel="canonical"');
    assert.equal(response.headers.get('Vary'), 'User-Agent');
    assert.equal(response.headers.get('Content-Encoding'), null);
    const graph = JSON.parse(html.match(/<script type="application\/ld\+json">([^<]+)<\/script>/)[1]);
    assert.deepEqual(graph['@graph'], [publisher, player, page, breadcrumb]);
    assert.equal(html.match(/<main><aside>/g)?.length, 1);
    assert.match(html, /<body data-public-preview>/);
    assert.match(html, /<link rel="preload" href="ssr\.css" as="style">/);
    assert.match(html, /<div id="public-page-preview"><link rel="stylesheet" href="ssr\.css"><main>/);
    assert.ok(html.indexOf('{{flutter_bootstrap_js}}') < html.indexOf('<main><aside>'));
    assert.match(html, /<span class="cover">MC<\/span>/);
    assert.match(html, /<h1>GM Magnus Carlsen \$&amp; &lt;b&gt;<\/h1>/);
    assert.match(html, /N&amp;R · FIDE 1503014 · Born 1990/);
    assert.match(html, /href="player\/magnus-carlsen\/1503014\/games">Classical<b>2800/);
    assert.match(html, /1503014\/overview" aria-current="page"/);
    assert.doesNotMatch(html, /player-photos|Rating history|Blitz<b>|<bad>|Recent games/);
  }
  assert.equal(history.mock.calls.length, 0);
});

test('query-bearing profiles, other sections and invalid reads keep the browser shell', async () => {
  const valid = () => profileResponse(person, page);
  for (const [suffix, upstream, robots = null] of [
    ['?code=private', valid, 'noindex, follow'], ['?tab=games', valid], ['/games', valid],
    ['', () => profileResponse({ ...person, url: siteProfile.replace('1503014', '1500000') }, page)],
    ['', () => profileResponse(person, { ...page, mainEntity: { '@id': 'another-player' } })],
    ['', () => new Response(null, { status: 503 })],
    ['', () => new Response(null, { status: 404 }), 'noindex, nofollow'],
  ]) {
    const { env } = fixture(upstream);
    env.WEB_APEX_CUTOVER = '1';
    const response = await worker.fetch(new Request(siteProfile + suffix, { headers: browserHeaders }), env);
    const html = await response.text();
    assert.match(html, /<div id="public-page-preview"><\/div>/);
    assert.doesNotMatch(html, /<body data-public-preview>/);
    assert.doesNotMatch(html, /ssr\.css|<main><aside>/);
    if (suffix === '?code=private') assert.doesNotMatch(html, /"@type":"ProfilePage"/);
    assert.equal(response.headers.get('X-Robots-Tag'), robots);
  }
});

test('falls back to Flutter when the website returns a different identity', async () => {
  const { env } = fixture(() => profileResponse({ ...person, url: siteProfile.replace('1503014', '1500000') }, page));
  const response = await worker.fetch(new Request(appProfile), env);
  assert.equal(await response.text(), shell);
});

test('does not follow profile redirects outside the public website and identity', async () => {
  for (const target of ['https://example.org/player/magnus-carlsen/1503014', '/player/other/1500000']) {
    const { requests, env } = fixture(() => new Response(null, { status: 308, headers: { Location: target } }));
    const response = await worker.fetch(new Request(appProfile), env);
    assert.equal(await response.text(), shell);
    assert.equal(requests.length, 1);
  }
});

test('only uses public profile read routes for the preview', () => {
  for (const [url, init] of [
    [appProfile, { method: 'HEAD' }], [appProfile, { headers: { Accept: 'application/json' } }],
    [appProfile.replace('/overview', '/games')], [appProfile.replace('1503014', 'private-id')],
  ]) {
    const request = new Request(url, init);
    assert.equal(playerDocument(request, new URL(request.url)), null);
  }
});

test('shows the player dashboard and rating history from public data before Flutter', async t => {
  const player = { ...person, birthDate: '1990', nationality: 'NOR',
    additionalProperty: ['classical', 'rapid', 'blitz'].map((key, i) =>
      ({ name: key + 'Rating', value: 2800 + i })) };
  const history = t.mock.method(globalThis, 'fetch', async () => Response.json({
    history: [{ date: '2026-03', rating: 2800 }, { date: 'bad', rating: 0 }, { date: '2026-01', rating: 2810 }],
  }));
  const { env } = fixture(() => profileResponse(player, page));
  const response = await worker.fetch(new Request(appProfile), env);
  const html = await response.text();
  assert.equal(history.mock.calls[0].arguments[0], 'https://fideratings.com/api/player/1503014/history?type=standard');
  assert.match(html, /player-photos\/fide\/1503014.jpg/);
  assert.match(html, /NOR · FIDE 1503014 · Born 1990/);
  assert.match(html, /Classical<b>2800/);
  assert.match(html, /Rapid<b>2801/);
  assert.match(html, /Blitz<b>2802/);
  assert.match(html, /1503014\/overview" aria-current="page"/);
  assert.match(html, /<polyline points="48,72 584,132"/);
  assert.match(html, /2026-01<\/text>.*2026-03<\/text>/);
});

test('apex HEAD on overview points to the same root profile as GET without fetching the player', async () => {
  const { requests, env } = fixture(() => profileResponse(publisher, person, page, breadcrumb));
  env.WEB_APEX_CUTOVER = '1';
  const url = siteProfile + '/overview';
  const get = await worker.fetch(new Request(url), env);
  assert.match(await get.text(), /GM Magnus Carlsen/);
  const count = requests.length;
  const head = await worker.fetch(new Request(url, { method: 'HEAD' }), env);
  assert.equal(requests.length, count);
  assert.equal(get.headers.get('Link'), '<' + siteProfile + '>; rel="canonical"');
  assert.equal(head.headers.get('Link'), get.headers.get('Link'));
  assert.equal(head.body, null);
});

class MemoryCache {
  entries = new Map();
  async match(key) {
    const entry = this.entries.get(key);
    return entry && new Response(entry.body, { headers: entry.headers });
  }
  async put(key, response) {
    this.entries.set(key, { body: await response.text(), headers: [...response.headers] });
  }
}

test('a browser on a cold edge never waits for the website profile', async t => {
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  t.after(() => { globalThis.caches = previous; });
  const { requests, env } = fixture(() => new Promise(() => {}));
  env.WEB_APEX_CUTOVER = '1';
  const pending = [];
  const response = await worker.fetch(new Request(siteProfile, { headers: browserHeaders }), env,
    { waitUntil: promise => pending.push(promise) });
  const html = await response.text();
  assert.equal(requests.length, 1);
  assert.equal(pending.length, 1);
  assert.match(html, /<title>Magnus Carlsen - Chess Player Profile \| ChessEver<\/title>/);
  // A whole document the edge may compress, unlike a streamed preview.
  assert.equal(response.headers.get('Cache-Control'), 'private, no-cache');
  assert.equal(response.headers.get('Content-Encoding'), null);
});

test('a crawler still waits for the full profile and gets a streamed document', async t => {
  const previous = globalThis.caches;
  globalThis.caches = { default: new MemoryCache() };
  t.after(() => { globalThis.caches = previous; });
  const { env } = fixture(() => profileResponse(publisher, person, page, breadcrumb, other));
  env.WEB_APEX_CUTOVER = '1';
  const response = await worker.fetch(new Request(siteProfile, {
    headers: { 'User-Agent': 'Googlebot/2.1', Accept: 'text/html' },
  }), env, { waitUntil() {} });
  const html = await response.text();
  assert.match(html, /<h1>GM Magnus Carlsen<\/h1>/);
  assert.equal(response.headers.get('Cache-Control'), 'no-store, no-transform');
});

const ANDROID = 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Mobile Safari/537.36';
const DESKTOP = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';

// A phone's document, with the public database answering `rows`.
async function phoneDocument(path, rows, { agent = ANDROID, env: extra } = {}) {
  const { env } = fixture(() => new Response(null, { status: 503 }));
  Object.assign(env, { WEB_APEX_CUTOVER: '1', CATALOG_SUPABASE_URL: 'https://catalog.supabase.co', CATALOG_ANON_KEY: 'public', ...extra });
  const real = globalThis.fetch;
  const asked = [];
  globalThis.fetch = async (url, init) => {
    asked.push({ url: new URL(url), init });
    return Response.json(rows(new URL(url)) ?? [], { status: rows(new URL(url)) ? 200 : 503 });
  };
  try {
    const response = await worker.fetch(new Request('https://chessever.com' + path, {
      headers: { Accept: 'text/html', 'User-Agent': agent, Cookie: 'sb-token=PRIVATE' },
    }), env, { waitUntil: promise => promise.catch(() => {}) });
    return { response, html: await response.text(), asked };
  } finally {
    globalThis.fetch = real;
  }
}

const carlsen = { fideid: 1503014, name: 'Carlsen, Magnus', title: 'GM', country: 'NOR', rating: 2804, rapid_rating: 2792, blitz_rating: 2867, birthday: 1990 };
const players = row => url => url.pathname.endsWith('/chess_players') ? [row] : [];

test('a phone gets the top of a profile with its document, a computer and a crawler do not', async () => {
  const phone = await phoneDocument('/player/magnus-carlsen/1503014/games', players(carlsen));
  assert.equal(phone.response.status, 200);
  const main = /<main class="phone">.*<\/main>/s.exec(phone.html)?.[0] ?? '';
  for (const text of ['Magnus Carlsen', '2804', '2792', '2867', 'FIDE ID 1503014']) assert.ok(main.includes(text), text);
  // The app still starts, and the public read carries nothing of the visitor.
  assert.match(phone.html, /flutter-bootstrap/);
  assert.ok(phone.asked.length > 0 && !JSON.stringify(phone.asked).includes('PRIVATE'));

  const others = [{ agent: DESKTOP }, { agent: ANDROID + ' (compatible; Googlebot/2.1)' }, { env: { PHONE_SCREEN: 'off' } }];
  for (const options of others) {
    const { html } = await phoneDocument('/player/magnus-carlsen/1503014/games', players(carlsen), options);
    assert.doesNotMatch(html, /<main class="phone">/, JSON.stringify(options));
  }
});

test('a phone page without its public data is the page it always was', async () => {
  for (const [name, rows] of [
    ['database down', () => null],
    ['withdrawn profile', () => []],
    ['number now of another person', players({ ...carlsen, name: 'Smith, John' })],
  ]) {
    const { response, html } = await phoneDocument('/player/magnus-carlsen/1503014', rows);
    assert.equal(response.status, 200, name);
    assert.doesNotMatch(html, /<main class="phone">|John Smith/, name);
    assert.match(html, /flutter-bootstrap/, name);
  }
});

test('names and stories from the database cannot add markup to a phone page', async () => {
  const evil = '<img src=x onerror=alert(1)>';
  const profile = await phoneDocument('/player/magnus-carlsen/1503014', players({ ...carlsen, name: 'Carlsen, ' + evil, birthday: evil, country: evil, title: evil }));
  assert.match(profile.html, /<main class="phone">/);
  const story = await phoneDocument('/news/923/x', url => url.pathname.endsWith('/news')
    ? [{ id: 923, title: evil, summary: evil, content: evil + '\n\nA ' + evil, image_url: 'https://x.y/"onload="alert(1)', published_at: '2026-12-29' }] : []);
  assert.match(story.html, /<main class="phone">/);
  for (const { html } of [profile, story]) assert.ok(!html.includes(evil) && !html.includes('"onload='));
});

test('the events list on a phone starts with the pinned event, as the app does', async () => {
  const card = (slug, more) => ({ slug, title: slug, start: '2026-12-28', end: '2027-01-05', state: 'live', ...more });
  const { env } = fixture(({ url }) => new URL(url).pathname === '/api/events/directory'
    ? Response.json({ groups: [
      { title: 'Live now', cards: [card('open-one'), card('open-two')] },
      { title: 'Playing later today', cards: [card('world-blitz', { pinnedAt: '2026-12-25T13:37:29Z' }), card('open-three')] },
    ] })
    : new Response(null, { status: 503 }));
  env.WEB_APEX_CUTOVER = '1';
  const html = await (await worker.fetch(new Request('https://chessever.com/events', {
    headers: { Accept: 'text/html', 'User-Agent': ANDROID },
  }), env, { waitUntil: promise => promise.catch(() => {}) })).text();
  const main = html.slice(html.indexOf('<main class="phone">'));
  assert.deepEqual([...main.matchAll(/<h2[^>]*>(.*?)<\/h2>|href="events\/([\w-]+)"/g)].map(m => m[1] ?? m[2]),
    ['Pinned', 'world-blitz', 'Live now', 'open-one', 'open-two', 'Playing later today', 'open-three']);
  assert.match(main, /Dec 28, 2026–Jan 5, 2027/);
});
