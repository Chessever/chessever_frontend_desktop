import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { contestPageInfo } from '../../web/home_seo.js';
import { contestMarkup, pageDocument, publicContent, readPublicPage } from '../../web_worker/page_ssr.js';
import { historyProfile } from '../../web/rankings-history/profile-links.js';

const APP = 'https://app.chessever.com';
const SITE = 'https://chessever.com';
const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const request = (path, init) => new Request(APP + path, init);
const document = (path, init) => pageDocument(request(path, init), new URL(APP + path));

test('both history routes ship their own card and crawler content without a backend read', async () => {
  assert.equal(historyProfile('Magnus Carlsen', ['Magnus Carlsen', 'NOR', 1990, null, 1503014]),
    '/player/magnus-carlsen/1503014/about');
  assert.equal(historyProfile('Magnus Carlsen', ['Magnus Carlsen', 'NOR', 1990, null, 1]), null);
  assert.equal(historyProfile('Robert J Fischer'), '/player/robert-james-fischer/2000016');
  for (const [path, name] of [['/rankings/time-machine', 'time-machine'], ['/rankings/game', 'game']]) {
    for (const crawler of [true, false]) {
      const response = await worker.fetch(new Request(SITE + path + '?private=ignored', {
        headers: { 'User-Agent': crawler ? 'Googlebot' : 'Mozilla/5.0' },
      }), {
        WEB_APEX_CUTOVER: '1',
        ASSETS: { fetch: req => {
          assert.equal(new URL(req.url).pathname, '/index.html');
          return new Response(shell, { headers: { 'Content-Type': 'text/html' } });
        } },
        RANKINGS_SITE: { fetch: () => assert.fail('unexpected upstream') },
      });
      const body = await response.text();
      assert.equal(response.status, 200);
      assert.ok(body.includes(`<link rel="canonical" href="${SITE}${path}">`));
      assert.ok(body.includes(`property="og:image" content="${SITE}/rankings-history/og-${name}.jpg"`));
      assert.match(body, /<title>[^<]+ \| ChessEver<\/title>/);
      assert.equal(body.includes('private=ignored'), false);
      assert.equal(body.includes(name === 'game' ? 'The rankings game' : 'Robert J Fischer'), crawler);
    }
  }
});

test('routes marketing, news, rankings, games, and player tabs through the public site', () => {
  for (const [path, source] of [
    ['/desktop', '/desktop'], ['/faq', '/faq'],
    ['/news/123/chess-news', '/news/123/chess-news'], ['/memorial', '/memorial'],
    ['/collections/published-chess-book', '/collections/published-chess-book'],
    ['/chess-players/country/india?list=rapid&email=private@example.org', '/chess-players/country/india?list=rapid'],
    ['/premium?utm_source=home', '/premium'],
    ['/games/Game1234?fen=private', '/games/Game1234'], ['/games/chess.com%3A123', '/games/chess.com%3A123'],
    ['/player/magnus-carlsen/1503014/news', '/player/magnus-carlsen/1503014/news'],
    ['/events/chesscom/titled-tuesday/results?year=2025', '/events/chesscom/titled-tuesday/results?year=2025'],
  ]) {
    assert.equal(document(path)?.source.href, SITE + source, path);
  }
});

test('collection browsers and crawlers share a large card, only crawlers see the preview', async t => {
  const path = '/collections/weekly-games';
  const image = SITE + '/api/og/collection?slug=weekly-games&amp;v=2026-12-15';
  let upstreamImage = image + '&amp;private=discard';
  const previous = globalThis.HTMLRewriter;
  t.after(() => {
    if (previous) globalThis.HTMLRewriter = previous;
    else delete globalThis.HTMLRewriter;
  });
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      if (selector === 'h1') {
        let end;
        handler.element({ tagName: 'h1', onEndTag: fn => { end = fn; } });
        handler.text({ text: 'Oro &amp; Cumpe $&' });
        end();
      }
      if (selector === 'meta[name="description"]') {
        handler.element({ getAttribute: () => 'GM &quot;Ulvi&quot; &lt;script&gt;' });
      }
      if (selector === 'meta[property="og:image"]') {
        handler.element({ getAttribute: () => upstreamImage });
      }
      return this;
    }
    transform(response) { return response; }
  };
  const reads = [];
  const fetchPage = async ua => {
    const response = await worker.fetch(new Request(SITE + path + '?email=private', {
      headers: { 'User-Agent': ua, Cookie: 'session=private' },
    }), {
      WEB_APEX_CUTOVER: '1',
      ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
      RANKINGS_SITE: { fetch: req => {
        reads.push(req);
        return new Response('public', { headers: { 'Content-Type': 'text/html' } });
      } },
    });
    assert.match(response.headers.get('Vary'), /User-Agent/i);
    return response.text();
  };
  const browser = await fetchPage('Mozilla/5.0 Chrome/130.0');
  assert.match(browser, /twitter:card/);
  assert.doesNotMatch(browser, /ssr\.css/);
  assert.equal(reads.length, 1);
  const html = await fetchPage('Twitterbot/1.0');
  assert.equal(reads.length, 2);
  assert.equal(reads[0].url, SITE + path);
  assert.equal(reads[0].headers.get('cookie'), null);
  const [head, body] = html.split('</head>');
  assert.ok(head.includes('name="twitter:card" content="summary_large_image"'));
  assert.ok(head.includes('name="twitter:title" content="Oro &amp; Cumpe $&amp;"'));
  assert.ok(head.includes('property="og:description" content="GM &quot;Ulvi&quot; &lt;script&gt;"'));
  assert.ok(head.includes(`name="twitter:image" content="${image}"`));
  assert.ok(head.includes(`property="og:image" content="${image}"`));
  assert.ok(head.includes(`property="og:url" content="${SITE + path}"`));
  assert.doesNotMatch(head, /discard|email=private|ChessEver in your browser/);
  assert.ok(body.includes('<h1>Oro &amp; Cumpe $&amp;</h1>'));
  for (upstreamImage of ['', image.replace(SITE, 'https://other.example'), image.replace('weekly-games', 'another')]) {
    assert.doesNotMatch(await fetchPage('TelegramBot'), /twitter:card|og:image/);
  }
});

test('renders the workspace shell with no account lookup or private identifiers', async () => {
  let reads = 0;
  const response = await worker.fetch(request('/folders/private-share-token?email=private@example.org', {
    headers: { Cookie: 'session=private' },
  }), {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => { reads++; return new Response(null, { status: 404 }); } },
  });
  const html = await response.text();
  assert.match(html, /<div id="public-page-preview"><link rel="stylesheet" href="ssr\.css"><main>/);
  assert.match(html, /<h1>Folders<\/h1>/);
  assert.doesNotMatch(html, /private-share-token|private@example.org|application\/ld\+json/);
  assert.equal(response.headers.get('X-Robots-Tag'), 'noindex, follow');
  assert.equal(response.headers.get('Link'), null);
  assert.equal(reads, 0);
});

test('rebuilds the public preview from text and JSON-LD without copying upstream scripts', async () => {
  const blocks = [
    ['h1', 'h1', 'Chess &amp; players'],
    ['main h2,', 'p', 'Games from the world&#8217;s leading players.'],
    ['main a,', 'a', 'Next page', '/chess-players/country/norway/news?page=002&campaign=private'],
    ['main a,', 'a', 'Chess News', '/news?campaign=private'],
    ['main a,', 'a', 'Rankings at peak', '/rankings/time-machine#players-2014-05'],
    ['script[', 'script', JSON.stringify({ '@context': 'https://schema.org', '@type': 'CollectionPage', name: 'Chess players' })],
  ];
  const previous = globalThis.HTMLRewriter;
  globalThis.HTMLRewriter = class {
    handlers = new Map();
    on(selector, handler) { this.handlers.set(selector, handler); return this; }
    transform(response) {
      for (const [selector, handler] of this.handlers) {
        for (const [prefix, tagName, text, href] of blocks) {
          if (!selector.startsWith(prefix)) continue;
          let end;
          handler.element({ tagName, getAttribute: () => href, onEndTag: (fn) => { end = fn; } });
          handler.text({ text });
          end();
        }
      }
      return response;
    }
  };
  try {
    const reads = [];
    const response = await worker.fetch(request('/chess-players?email=private@example.org', { headers: { Cookie: 'session=private' } }), {
      ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
      RANKINGS_SITE: { fetch: (incoming) => {
        reads.push(incoming);
        return new Response('<script>alert("unsafe")</script>', { headers: { 'Content-Type': 'text/html' } });
      } },
    });
    const html = await response.text();
    assert.equal(reads[0].url, `${SITE}/chess-players`);
    assert.equal(reads[0].headers.get('Cookie'), null);
    assert.match(html, /<h1>Chess &amp; players<\/h1>/);
    assert.match(html, /Games from the world’s leading players/);
    assert.match(html, /href="news">Chess News/);
    assert.ok(html.includes('href="chess-players/country/norway/news?page=2">Next page'));
    assert.match(html, /href="rankings\/time-machine#players-2014-05"/);
    assert.match(html, /"@type":"CollectionPage"/);
    assert.doesNotMatch(html, /alert\("unsafe"\)|private@example.org|campaign=private/);
  } finally {
    if (previous) globalThis.HTMLRewriter = previous;
    else delete globalThis.HTMLRewriter;
  }
});

test('a biography keeps the links to its sources for crawlers', async () => {
  const about = new URL(SITE + '/player/lisa-lane/memorial-c59db127d660f8fa/about');
  const blocks = [
    ['main h2,', 'p', 'Lisa Lane brought chess to the front page.'],
    ['main h2,', 'h2', 'Sources'],
    ['main h2,', 'li', 'Wikipedia article ↗'],
    ['main a,', 'a', 'Wikipedia article ↗', 'https://en.wikipedia.org/wiki/Lisa_Lane?a=1&b="2'],
    ['main a,', 'a', 'Unsafe ↗', 'javascript:alert(1)'],
  ];
  const previous = globalThis.HTMLRewriter;
  globalThis.HTMLRewriter = class {
    handlers = new Map();
    on(selector, handler) { this.handlers.set(selector, handler); return this; }
    transform(response) {
      for (const [selector, handler] of this.handlers) {
        for (const [prefix, tagName, text, href, title] of blocks) {
          if (!selector.startsWith(prefix)) continue;
          let end;
          handler.element({ tagName, getAttribute: name => name === 'title' ? title : href, onEndTag: (fn) => { end = fn; } });
          handler.text({ text });
          end();
        }
      }
      return response;
    }
  };
  try {
    const html = publicContent(await readPublicPage(new Response('<main></main>'), about, false));
    assert.match(html, /<h2>Sources<\/h2><ul><li><a href="https:\/\/en\.wikipedia\.org\/wiki\/Lisa_Lane\?a=1&amp;b=%222" rel="noopener">Wikipedia article ↗<\/a><\/li><\/ul>/);
    assert.equal(html.match(/Wikipedia article/g).length, 1);
    assert.doesNotMatch(html, /javascript:/);
    // A legend's own address opens on the biography.
    const profile = new URL(about.href.replace('/about', ''));
    assert.match(publicContent(await readPublicPage(new Response('<main></main>'), profile, false)), /wikipedia\.org/);
    // The form strip is one letter with the game in its tooltip.
    blocks.push(['main a,', 'a', 'D', '/games/abcd1234', 'Jeffery Xiong vs Lisa Lane'], ['main a,', 'a', 'W', '/games/abcd1235', 'Jeffery Xiong vs Lisa Lane'],
      ['main a,', 'a', 'W', '/games/abcd1236']);
    const form = publicContent(await readPublicPage(new Response('<main></main>'), profile, false));
    assert.match(form, />Jeffery Xiong vs Lisa Lane · Draw<\/a>/);
    assert.match(form, />Jeffery Xiong vs Lisa Lane · Lisa Lane won<\/a>/);
    assert.match(form, />W<\/a>/);
    const games = new URL(SITE + '/player/lisa-lane/memorial-c59db127d660f8fa/games');
    assert.doesNotMatch(publicContent(await readPublicPage(new Response('<main></main>'), games, false)), /wikipedia\.org/);
  } finally {
    if (previous) globalThis.HTMLRewriter = previous;
    else delete globalThis.HTMLRewriter;
  }
});

test('retains a route heading when the public website is unavailable', async () => {
  const response = await worker.fetch(request('/desktop'), {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => Response.json({}, { status: 503 }) },
  });
  assert.match(await response.text(), /<h1>ChessEver Desktop<\/h1>/);
  assert.equal(response.headers.get('Link'), '<https://chessever.com/desktop>; rel="canonical"');
});

test('skips assets, OAuth callbacks, and unknown routes', () => {
  for (const path of ['/favicon.png', '/assets/x', '/api/billing', '/?code=private', '/unknown-page']) {
    assert.equal(document(path), null, path);
  }
  assert.equal(document('/about', { headers: { Accept: 'application/json' } }), null);
  assert.equal(document('/about', { method: 'POST' }), null);
});

test('Home reads the public event timeline and renders event cards without credentials', async () => {
  const reads = [];
  const response = await worker.fetch(request('/?tab=past', { headers: { Cookie: 'private' } }), {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: req => {
      reads.push(req);
      return Response.json({ groups: [{ title: 'Past', cards: [{ title: 'Closed', slug: 'closed' }] }] });
    } },
  });
  const html = await response.text();
  assert.equal(reads[0].headers.get('Cookie'), null);
  assert.match(reads[0].url, /status=past/);
  assert.match(html, /href="events\/closed">Closed/);
  assert.match(html, /href="\.\/\?tab=past" aria-current="page"/);
});

test('analysis board starts with the default pieces only on a clean URL', async () => {
  const env = { ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) } };
  const html = await (await worker.fetch(request('/analysis'), env)).text();
  assert.equal(html.match(/<i(?: class="\w+")?><\/i>/g).length, 64);
  const custom = await (await worker.fetch(request('/analysis?fen=private'), env)).text();
  assert.doesNotMatch(custom, /class="chessboard"|fen=private/);
});

test('public ranking rows are linked, escaped and available when the article is unavailable', async () => {
  const response = await worker.fetch(request('/rankings?email=private@example.org'), {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: req => {
      if (req.url !== SITE + '/api/chess-players/category/classical-rating-leaders?limit=50&profiles=1') {
        return new Response(null, { status: 503 });
      }
      return Response.json({ players: [
        { name: 'Magnus Carlsen', title: 'GM', rating: 2800, profilePath: '/player/magnus-carlsen/1503014' },
        { name: '<script>bad()</script>', profilePath: 'javascript:bad()' },
      ] });
    } },
  });
  const html = await response.text();
  assert.match(html, /href="player\/magnus-carlsen\/1503014">GM Magnus Carlsen/);
  assert.match(html, /<td>2800<\/td>/);
  assert.doesNotMatch(html, /private@example|javascript:bad|<script>bad/);
});

test('Home sends complete, distinct metadata before Flutter on both production hosts', async () => {
  for (const origin of [SITE, APP]) {
    const titles = new Set();
    for (const tab of ['', 'current', 'past', 'upcoming']) {
      const path = tab ? '/?tab=' + tab : '/';
      const canonical = SITE + path;
      const response = await worker.fetch(new Request(origin + path + (tab ? '&' : '?') + 'q=private-query'), {
        WEB_APEX_CUTOVER: '1',
        ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
        RANKINGS_SITE: { fetch: () => Response.json({ groups: [] }) },
      });
      assert.equal(response.status, 200);
      assert.equal(response.headers.get('Link'), '<' + canonical + '>; rel="canonical"');
      const html = await response.text();
      const head = html.split('</head>')[0];
      const one = pattern => {
        const hits = [...head.matchAll(pattern)];
        assert.equal(hits.length, 1, String(pattern));
        return hits[0][1];
      };
      const title = one(/<title>([^<]+)<\/title>/g);
      titles.add(title);
      const description = one(/<meta name="description" content="([^"]+)"/g);
      assert.equal(one(/<link rel="canonical" href="([^"]+)"/g), canonical);
      assert.equal(one(/property="og:url" content="([^"]+)"/g), canonical);
      assert.match(one(/name="robots" content="([^"]+)"/g), /^index, follow, max-image-preview:large/);
      assert.equal(one(/name="twitter:card" content="([^"]+)"/g), 'summary_large_image');
      for (const field of ['og', 'twitter']) {
        assert.equal(one(new RegExp(field + ':title" content="([^"]+)"', 'g')), title);
        assert.equal(one(new RegExp(field + ':description" content="([^"]+)"', 'g')), description);
        assert.equal(one(new RegExp(field + ':image" content="([^"]+)"', 'g')),
          SITE + '/api/og/card?kind=' + (tab ? 'broadcasts' : 'brand'));
      }
      const graph = JSON.parse(one(/<script type="application\/ld\+json"[^>]*>([^<]+)<\/script>/g))['@graph'];
      assert.deepEqual(graph.map(node => node['@type']), ['Organization', 'WebSite', 'CollectionPage']);
      assert.equal(graph[2].url, canonical);
      assert.equal(graph[2].description, description);
      assert.equal(graph[2].name, title.replaceAll('&amp;', '&'));
      assert.ok(html.includes('<h1>' + title.split(' | ')[0] + '</h1>'));
      assert.doesNotMatch(head, /private-query|chessever\.com\/broadcast["<]/);
    }
    assert.equal(titles.size, 4);
  }
});

test('Home keeps crawlable links when the catalog fails and does not leak tags to other pages', async () => {
  const env = {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => new Response(null, { status: 503 }) },
  };
  const home = await (await worker.fetch(request('/'), env)).text();
  assert.match(home, /href="events">Browse chess events/);
  assert.match(home, /href="\.\/\?tab=current"/);
  const news = await (await worker.fetch(request('/news'), env)).text();
  assert.doesNotMatch(news, /data-home-seo/);
  assert.match(news, /property="og:title" content="Chess News"/);
  for (const path of ['/folders/private', '/?code=oauth']) {
    const html = await (await worker.fetch(request(path), env)).text();
    assert.doesNotMatch(html, /data-home-seo|property="og:site_name"/);
  }
});

test('public previews retain article images, table destinations and public summaries', async t => {
  const previous = globalThis.HTMLRewriter;
  t.after(() => { globalThis.HTMLRewriter = previous; });
  globalThis.HTMLRewriter = class {
    handlers = new Map();
    on(selector, handler) { this.handlers.set(selector, handler); return this; }
    transform(response) {
      const emit = (selector, tagName, attrs = {}, text = '') => {
        const handler = this.handlers.get(selector);
        let end = () => {};
        handler?.element({ tagName, getAttribute: key => attrs[key], onEndTag: fn => { end = fn; } });
        if (text) handler?.text({ text });
        return end;
      };
      emit('h1', 'h1', {}, 'Chess final')();
      emit('meta[name="description"]', 'meta', { content: 'A &amp; B' })();
      emit('main img, article img', 'img', {
        src: '/cover.webp?w=600&amp;h=400', width: '600', alt: 'A &amp; B &quot;final&quot;',
      })();
      const table = emit('main table, article table', 'table');
      const row = emit('main tr, article tr', 'tr');
      for (const href of ['/events/cup?token=private', '/app/inbox/secret', 'https://example.org/foreign']) {
        emit('main a, article a', 'a', { href }, 'Cup')();
      }
      emit('main td, main th, article td, article th', 'td', {}, 'Score')();
      row();
      table();
      return response;
    }
  };
  const env = {
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: () => new Response('public', { headers: { 'Content-Type': 'text/html' } }) },
  };
  for (const path of ['/news/42/final', '/games/123', '/books/shared', '/broadcast/cup/abcdefgh']) {
    const html = await (await worker.fetch(request(path, { headers: { 'User-Agent': 'Googlebot' } }), env)).text();
    assert.match(html, /<h1>Chess final<\/h1><p>A &amp; B<\/p>/, path);
    assert.match(html, /href="events\/cup">Cup<\/a>/, path);
    assert.doesNotMatch(html, /token=private|inbox\/secret|example.org\/foreign/);
    assert.equal(html.includes('<td>Score</td>'), path.startsWith('/news/') || path.startsWith('/broadcast/'));
    if (path.startsWith('/news/')) {
      assert.ok(html.includes('<img src="https://chessever.com/cover.webp?w=600&amp;h=400" alt="A &amp; B &quot;final&quot;"'));
    }
  }
});

test('country heads fill off the browser critical path and expire after six hours', async t => {
  const { cachedPageHead } = await import('../../web_worker/metadata_cache.js');
  const entries = new Map();
  const cache = {
    match: async key => entries.get(key)?.clone(),
    put: async (key, value) => entries.set(key, value),
  };
  const tasks = [];
  const ctx = { waitUntil: task => tasks.push(task) };
  const original = Date.now;
  let now = original();
  t.mock.method(Date, 'now', () => now);
  const pending = Promise.withResolvers();
  let calls = 0;
  const read = (filters = '', fallback) => cachedPageHead('country',
    new URL(SITE + '/chess-players/country/india' + filters),
    () => { calls++; return pending.promise; }, ctx, cache, fallback);
  const fallback = { head: '<title>India</title>' };
  assert.equal(await read('', fallback), fallback);
  assert.equal(await read('', fallback), fallback);
  const full = { head: '<title>India rankings</title>', markup: '' };
  pending.resolve(full);
  await Promise.all(tasks);
  assert.equal(entries.values().next().value.headers.get('Cache-Control'), 'public, max-age=21600');
  now += 21600000 - 1;
  assert.deepEqual(await read(), full);
  assert.equal(calls, 1);
  now++;
  await read();
  assert.equal(calls, 2);
  await read('?list=rapid');
  await read('?list=rapid&scope=all');
  assert.equal(calls, 4);
});

test('contest HTML is public and independent of account, tracking and referral data', async () => {
  const canonical = SITE + '/referrals/year-end';
  for (const agent of ['Googlebot', 'Twitterbot/1.0', 'Mozilla/5.0']) {
    const response = await worker.fetch(new Request(canonical + '?utm_campaign=hidden-value', {
      headers: { 'User-Agent': agent, Cookie: 'example=private-value' },
    }), {
      WEB_APEX_CUTOVER: '1',
      ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
      RANKINGS_SITE: { fetch: () => assert.fail('contest preview must not read private data') },
    });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Link'), '<' + canonical + '>; rel="canonical"');
    const body = await response.text();
    assert.equal(body.match(/<meta name="description"/g)?.length, 1);
    assert.ok(body.includes('<link rel="canonical" href="' + canonical + '"'));
    assert.ok(body.includes('property="og:url" content="' + canonical + '"'));
    assert.match(body, /name="twitter:card" content="summary_large_image"/);
    assert.match(body, /<article><h1>[^<]+<\/h1><p>/);
    const schema = JSON.parse(body.match(/<script type="application\/ld\+json" data-home-seo>(.*?)<\/script>/s)[1]);
    assert.ok(schema['@graph'].some(node => node['@type'] === 'WebPage' && node.url === canonical));
    assert.doesNotMatch(body, /hidden-value|private-value|knight_owl/);
  }
  assert.equal(document('/referrals/year-end?code=private'), null);
});

test('contest metadata and public preview stop inviting entries at the UTC cutoff', () => {
  const end = Date.UTC(2027, 0, 5);
  const active = contestPageInfo(end - 1);
  const closed = contestPageInfo(end);
  assert.equal(active.closed, false);
  assert.equal(closed.closed, true);
  assert.notEqual(active.description, closed.description);
  assert.notEqual(active.title, closed.title);
  assert.notEqual(contestMarkup(active), contestMarkup(closed));
  assert.equal(active.canonical, closed.canonical);
});
