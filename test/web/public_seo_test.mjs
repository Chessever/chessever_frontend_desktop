import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { pageDocument } from '../../web_worker/page_ssr.js';
import { fallbackHead } from '../../web_worker/public_seo.js';

const site = 'https://chessever.com';
const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const route = path => pageDocument(new Request(site + path), new URL(site + path));

// Model the streaming HTMLRewriter callbacks, including metadata emitted
// after the head and more than one social tag with the same key.
globalThis.HTMLRewriter = class {
  handlers = new Map();
  on(key, handler) { this.handlers.set(key, handler); return this; }
  transform(response) {
    const handlers = this.handlers;
    return new Response(new ReadableStream({
      async start(controller) {
        const { title, heading, canonical, fields, schema, paragraphs, moves } = await response.json();
        function send(selector, attrs, text) {
          let end;
          const handler = handlers.get(selector);
          handler.element({ tagName: selector === 'main a, article a' ? 'a' : selector.startsWith('main h2,') ? 'p' : selector.split('[')[0], getAttribute: key => attrs[key] ?? null,
            onEndTag: fn => { end = fn; } });
          if (text) {
            handler.text({ text: text.slice(0, 2) });
            handler.text({ text: text.slice(2), lastInTextNode: true });
          }
          end?.();
        }
        send('title', {}, title);
        if (heading) send('h1', {}, heading);
        send('link[rel="canonical"]', { href: canonical });
        send('link[rel="alternate"]', { href: '/rss.xml', type: 'application/rss+xml' });
        for (const field of fields) send('meta[content]', field);
        const body = [...handlers.keys()].find(key => key.startsWith('main h2,'));
        if (body) for (const [index, text] of (paragraphs ?? []).entries()) {
          for (const href of moves?.[index] ?? []) send('main a, article a', { href }, '1.e4');
          send(body, {}, text);
        }
        if (schema) send('script[type="application/ld+json"]', {}, JSON.stringify(schema));
        controller.close();
      },
    }));
  }
};

async function render(path, data, ua = 'Mozilla/5.0', status = 200) {
  const reads = [];
  const response = await worker.fetch(new Request(site + path, {
    headers: { 'User-Agent': ua, Cookie: 'session=private', Authorization: 'private' },
  }), {
    WEB_APEX_CUTOVER: '1',
    ...(data.moves && { CATALOG_SUPABASE_URL: 'https://example.supabase.co', CATALOG_ANON_KEY: 'anonymous' }),
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: request => {
      reads.push(request);
      if (new URL(request.url).pathname === '/api/news/42/events') {
        if (!data.events) throw new Error('Event lookup unavailable');
        return Response.json({ events: data.events });
      }
      return new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'text/html' } });
    } },
  });
  const html = await response.text();
  for (const request of reads) {
    assert.equal(request.headers.get('Cookie'), null);
    assert.equal(request.headers.get('Authorization'), null);
    assert.doesNotMatch(request.url, /private-query/);
  }
  const pages = reads.filter(request => !new URL(request.url).pathname.startsWith('/api/'));
  assert.equal(pages.length, 1, path);
  return { html, headers: response.headers, url: pages[0].url };
}

test('news keeps RSS, article data, repeated tags and safe JSON-LD in both heads', async () => {
  const data = { title: 'Chess &amp; News $&amp;', canonical: '/news/42/chess',
    fields: [{ name: 'description', content: 'A &quot;quote&quot; &lt;script&gt;' },
      { property: 'article:published_time', content: '2026-12-18' },
      ...['one', 'two'].map(content => ({ property: 'article:tag', content })),
      { name: 'twitter:title', content: 'News' }, { name: 'unrelated', content: 'discard' }],
    schema: { '@context': 'https://schema.org', '@type': 'NewsArticle', headline: '</script><script>unsafe' } };
  for (const ua of ['Mozilla/5.0', 'Googlebot']) {
    const { html, headers, url } = await render('/news/42/chess?email=private', data, ua);
    assert.equal(url, site + '/news/42/chess');
    assert.equal(headers.get('Link'), '<' + url + '>; rel="canonical"');
    assert.match(html, /<title>Chess &amp; News \$&amp;<\/title>/);
    assert.match(html, /A &quot;quote&quot; &lt;script&gt;/);
    assert.equal(html.match(/article:tag/g).length, 2);
    assert.match(html, /article:published_time/);
    assert.match(html, /application\/rss\+xml/);
    assert.match(html, /twitter:title/);
    assert.equal(html.match(/"@type":"NewsArticle"/g).length, 1);
    assert.doesNotMatch(html, /discard|<script>unsafe|ChessEver in your browser/);
    assert.equal(html.includes('ssr.css'), ua === 'Googlebot');
  }
});

test('valid public shares stay indexable for all crawlers', async () => {
  for (const path of ['/games/search', '/books/shared-book', '/analysis', '/collections/sicilian',
    '/app/collections', '/app/likes/week', '/app/reports', '/watch/round/aGnPkQXe/youtube-AY9wsd0xWUM',
    '/player/maria-del-mar-monsalve-grisales/44', '/player/magnus-carlsen/1503014/games', '/watch', '/premium']) {
    const canonical = path;
    const { html, headers, url } = await render(path, { title: 'Chess page', canonical, fields: [
      { name: 'robots', content: 'noindex, nofollow' }, { name: 'googlebot', content: 'noindex, follow' },
    ] });
    assert.equal(url, site + path);
    assert.equal(headers.get('X-Robots-Tag'), null);
    assert.doesNotMatch(html, /noindex|nofollow/);
    assert.match(html, /name="robots" content="index, follow"/);
    assert.match(html, /name="googlebot" content="index, follow"/);
  }
});

test('country Games keeps the ranking document, canonical and readable crawler content', async () => {
  const country = '/chess-players/country/uzbekistan';
  const games = country + '/games?list=rapid&page=2';
  assert.equal(route(games).canonical, site + country);
  assert.equal(route(country + '/games/extra'), null);
  for (const ua of ['Mozilla/5.0', 'Googlebot']) {
    const { headers, html, url } = await render(games, {
      title: 'Uzbekistan rankings', heading: 'Top players in Uzbekistan', canonical: country, fields: [],
    }, ua);
    assert.equal(url, site + country);
    assert.equal(headers.get('Link'), '<' + url + '>; rel="canonical"');
    assert.equal(headers.get('X-Robots-Tag'), null);
    assert.ok(html.includes('<link rel="canonical" href="' + url + '"'));
    if (ua === 'Googlebot') assert.match(html, /<h1>Top players in Uzbekistan<\/h1>/);
  }
});

test('country ranking variants keep their canonical, analysis shares forward only positions', () => {
  const country = '/chess-players/country/india?list=rapid&scope=all';
  assert.equal(route(country + '&other=ignored').canonical, site + country);
  const fen = '8/8/4k3/8/8/4K3/8/8 w - - 0 1';
  const position = route('/analysis/standard/' + fen.replaceAll(' ', '_') + '?pov=black&pgn=private');
  assert.equal(position.source.searchParams.get('fen'), fen.replaceAll(' ', '_'));
  assert.equal(position.source.searchParams.get('flip'), '1');
  assert.equal(position.source.searchParams.has('pgn'), false);
  assert.equal(route('/analysis?fen=private').source.href, site + '/analysis');
  assert.equal(route('/folders/private').source, null);
});

test('a generic parent card uses the page copy, curated cards survive unchanged', async () => {
  const { html, headers } = await render('/faq', { title: 'FAQ | ChessEver', canonical: '/', fields: [
    { name: 'description', content: 'Answers' },
    { property: 'og:title', content: 'ChessEver: Follow Live Chess Better' },
    { property: 'og:description', content: 'Generic' }, { property: 'og:url', content: site + '/' },
    { name: 'twitter:title', content: 'Custom preview' },
  ] });
  assert.match(html, /property="og:title" content="FAQ"/);
  assert.match(html, /property="og:description" content="Answers"/);
  assert.match(html, /name="twitter:title" content="Custom preview"/);
  assert.equal(headers.get('Link'), '<' + site + '/faq>; rel="canonical"');
});

test('game metadata retains sport and video entities, missing pages stay excluded', async () => {
  const data = { title: 'Game', canonical: '/games/example', fields: [{ name: 'game:start_time', content: '2026' }],
    schema: { '@context': 'https://schema.org', '@graph': [{ '@type': 'SportsEvent' }, { '@type': 'VideoObject' }] } };
  const { html } = await render('/games/example', data);
  assert.match(html, /SportsEvent/);
  assert.match(html, /VideoObject/);
  assert.match(html, /game:start_time/);
  const missing = await render('/games/example', data, 'Googlebot', 404);
  assert.equal(missing.headers.get('X-Robots-Tag'), 'noindex, nofollow');
  assert.doesNotMatch(missing.html, /SportsEvent/);
});

test('missing documents keep HTTP errors and never advertise a canonical', async () => {
  for (const path of ['/news/42/removed', '/player/example/12345', '/watch/group/cup/en', '/events/gone']) {
    for (const status of [404, 410]) {
      const response = await worker.fetch(new Request(site + path, {
        headers: { 'User-Agent': status === 404 ? 'Googlebot' : 'Mozilla/5.0' },
      }), {
        WEB_APEX_CUTOVER: '1',
        ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
        RANKINGS_SITE: { fetch: () => new Response('Missing', { status, headers: { 'Content-Type': 'text/html' } }) },
      });
      assert.equal(response.status, status, path);
      assert.equal(response.headers.get('Link'), null);
      assert.equal(response.headers.get('X-Robots-Tag'), 'noindex, nofollow');
      assert.match(await response.text(), /name="robots" content="noindex, nofollow"/);
    }
  }
});

test('private app shells and OAuth returns cannot be indexed', async () => {
  for (const path of ['/players/saved', '/databases', '/databases/private', '/app/favorites/games', '/app/my-likes',
    '/app/settings', '/app/inbox', '/app/countrymen?code=private', '/app/my-space/prep', '/app/my-prep/example', '/?code=private',
    '/events/cup/standings?code=private', '/player/magnus-carlsen/1503014?code=private']) {
    const response = await worker.fetch(new Request(site + path), {
      WEB_APEX_CUTOVER: '1',
      ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
      RANKINGS_SITE: { fetch: () => assert.fail('No public lookup for ' + path) },
    });
    assert.equal(response.headers.get('X-Robots-Tag'), 'noindex, follow', path);
    assert.equal(response.headers.get('Link'), null);
  }
});

test('missing and inherited canonicals use the public route including ranking filters', async () => {
  const path = '/chess-players/country/india?list=rapid&scope=all';
  for (const canonical of [undefined, '/', 'https://example.org/ignore',
    '/chess-players/country/india', '/chess-players/country/india?list=rapid-India']) {
    const { html, headers } = await render(path + '&email=private', {
      title: 'India Rapid', canonical, fields: [{ property: 'og:url', content: site + '/' }],
    });
    const expected = site + path.replace('&', '&amp;');
    assert.equal(headers.get('Link'), '<' + site + path + '>; rel="canonical"');
    assert.ok(html.includes('<link rel="canonical" href="' + expected + '">'));
    assert.ok(html.includes('property="og:url" content="' + expected + '"'));
    assert.doesNotMatch(html, /email=private|example\.org/);
  }
});

test('country news, archive years and player Games canonicalize supported URL state', async () => {
  const news = '/chess-players/country/norway/news';
  const games = '/player/magnus-carlsen/1503014/games';
  const archive = '/events/chesscom/titled-tuesday/results';
  for (const [path, upstream, expected] of [
    [news + '?page=01', news + '?page=1', news],
    [news + '?page=002&unrelated=mail', news, news + '?page=2'],
    [news + '?page=3', undefined, news + '?page=3'],
    [news + '?page=10000', news, news],
    [archive + '?year=2025&q=search', archive, archive + '?year=2025'],
    [archive + '?year=all', archive, archive + '?year=all'],
    [archive + '?year=2026', archive, archive],
    [games + '?time=rapid&color=white&eco=C65&page=2', games + '?time=rapid&page=2', games + '?time=rapid&color=white&eco=C65'],
    [games + '?sort=date&dir=desc&result=win', undefined, games + '?result=win'],
    ['/player/old-name/1503014/games?time=blitz', games, games + '?time=blitz'],
    [games + '?eco=b90&result=WIN&time=Rapid&color=BLACK', games, games + '?time=rapid&result=win&color=black&eco=B90'],
    [games + '?time=all&result=all&color=green&eco=Z00&page=2', games, games],
    [games + '?result=draw&result=loss&color=white&email=private', games, games + '?result=loss&color=white'],
    ['/player/1503014/games?eco=A00', games, games + '?eco=A00'],
  ]) {
    const { html, headers, url } = await render(path, { title: 'Chess', canonical: upstream,
      fields: [{ property: 'og:url', content: site + (upstream || '/') }] });
    assert.equal(headers.get('Link'), '<' + site + expected + '>; rel="canonical"', path);
    if (path.startsWith('/player/')) assert.equal(new URL(url).search, new URL(site + expected).search);
    const escaped = expected.replaceAll('&', '&amp;');
    assert.ok(html.includes('<link rel="canonical" href="' + site + escaped + '">'), path);
    assert.ok(html.includes('property="og:url" content="' + site + escaped + '"'), path);
  }
});
function checkCard(html, image) {
  const head = html.split('</head>')[0];
  for (const key of ['og:title', 'og:description', 'og:url', 'og:image', 'twitter:title',
    'twitter:description', 'twitter:image', 'twitter:card']) {
    const tags = [...head.matchAll(new RegExp('(?:property|name)="' + key + '" content="([^"]+)"', 'g'))];
    assert.equal(tags.length, 1, key);
    if (key.endsWith(':image')) assert.equal(tags[0][1], site + image);
    if (key === 'twitter:card') assert.equal(tags[0][1], 'summary_large_image');
  }
  assert.doesNotMatch(head, /private-query|session=private/);
}

test('game cards use the board for raw and encoded IDs even with incomplete metadata', async () => {
  for (const id of ['chess.com%3A189867634532', 'chess.com:189867634532', 'Game1234', 'gamebase%3A42']) {
    const path = '/games/' + id;
    const image = '/api/og/game?gameId=' + id.replace(':', '%3A');
    for (const ua of ['Twitterbot/1.0', 'WhatsApp', 'Mozilla/5.0']) {
      const { html, url } = await render(path + '?tour=private-query&ply=42', {
        heading: 'White &amp; Black', canonical: path, fields: [
          { property: 'og:image', content: site + '/api/og/card?kind=brand' },
          { name: 'twitter:image', content: site + '/api/og/game?gameId=wrong' },
        ],
      }, ua);
      assert.equal(url, site + path);
      assert.match(html, /name="twitter:title" content="White &amp; Black"/);
      checkCard(html, image);
    }
    checkCard((await render(path, {}, 'Twitterbot/1.0', 503)).html, image);
  }
});

test('public destinations complete partial cards without exposing private parameters', async () => {
  const brand = '/api/og/card?kind=brand';
  const broadcasts = '/api/og/card?kind=broadcasts';
  for (const [path, image] of [
    ['/games/search', brand], ['/player/magnus-carlsen/1503014', '/api/og/player-profile?fideId=1503014'],
    ['/news/42/chess', '/api/og/news?id=42'], ['/news/partners/rookreview/42', '/api/og/news?id=42&amp;source=rookreview'],
    ['/analysis', '/api/og/analysis'], ['/watch', broadcasts], ['/broadcast/open/123', broadcasts],
    ['/events', broadcasts], ['/rankings', brand], ['/premium', brand], ['/learn', brand],
    ['/miniatures/games', brand], ['/openings/B90', brand], ['/smart-events/blitz', brand],
    ['/app/reports', brand], ['/app/miniatures', brand], ['/app/collections', brand],
  ]) {
    const { html, url } = await render(path + '?email=private-query', { title: 'Chess', canonical: path, fields: [] }, 'Twitterbot');
    assert.doesNotMatch(url, /private-query/);
    checkCard(html, image);
  }
});

test('curated images survive and missing or unpublished shares have no card', async () => {
  const image = '/api/og/books?token=published';
  const { html } = await render('/books/published', { title: 'Chess', canonical: '/books/published',
    fields: [{ property: 'og:image', content: image }] }, 'Discordbot');
  checkCard(html, image);
  for (const [path, status] of [['/games/bad', 200], ['/games/bad', 404],
    ['/collections/unavailable', 503], ['/books/unavailable', 503]]) {
    const result = await render(path, { title: 'Game Not Found - ChessEver', fields: [] }, 'Twitterbot', status);
    assert.doesNotMatch(result.html, /twitter:card|og:image/);
  }
});

test('share aliases keep their own destination when the metadata comes from another route', async () => {
  for (const [path, source, image] of [
    ['/app/players/1503014/games', '/player/1503014/games', '/api/og/player-profile?fideId=1503014'],
    ['/miniatures/games?date=2026-12-15', '/app/miniatures/games?date=2026-12-15', '/api/og/card?kind=brand'],
  ]) {
    const { html, url, headers } = await render(path, { title: 'Chess', canonical: source,
      fields: [{ property: 'og:url', content: site + source }] }, 'TelegramBot');
    assert.equal(url, site + source);
    assert.equal(headers.get('Link'), '<' + site + path + '>; rel="canonical"');
    assert.ok(html.includes('property="og:url" content="' + site + path + '"'));
    checkCard(html, image);
  }
});

test('analysis previews retain the public position and orientation only', async () => {
  const query = new URLSearchParams({ fen: '8/8/4k3/8/8/4K3/8/8 w - - 0 1', flip: '1' });
  const { html } = await render('/analysis?' + query + '&pgn=private-query',
    { title: 'Endgame', canonical: '/analysis', fields: [] }, 'Slackbot');
  checkCard(html, '/api/og/analysis?' + query.toString().replace('&', '&amp;'));
});

test('a fallback head never names ChessEver twice', () => {
  const source = new URL('https://chessever.com/app/collections');
  assert.match(fallbackHead({ source, title: 'ChessEver' }), /^<title>ChessEver<\/title>\n/);
  assert.match(fallbackHead({ source, title: 'Chess Events' }), /^<title>Chess Events \| ChessEver<\/title>\n/);
});

test('public landing pages clear inherited shell exclusions on GET and HEAD', async () => {
  for (const path of ['/players', '/events', '/events/cup/players', '/player/example/44', '/watch']) {
    for (const method of ['GET', 'HEAD']) {
      const response = await worker.fetch(new Request(site + path, { method, headers: { 'User-Agent': 'Googlebot' } }), {
        WEB_APEX_CUTOVER: '1',
        ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html', 'X-Robots-Tag': 'noindex' } }) },
        RANKINGS_SITE: { fetch: () => new Response(null, { status: 503 }) },
      });
      assert.equal(response.headers.get('X-Robots-Tag'), null, path);
      assert.equal(response.headers.get('Link'), '<' + site + path + '>; rel="canonical"');
      const html = await response.text();
      assert.doesNotMatch(html, /noindex/i);
      if (path === '/players' && method === 'GET') {
        assert.match(html, /<title>Players . ChessEver<\/title>/);
        assert.match(html, /<h1>Players<\/h1>/);
      }
    }
  }
});

test('a matching player identity restores the profile when only noindex metadata arrived', async () => {
  const path = '/player/maria-del-mar-monsalve-grisales/44';
  const url = site + path;
  const id = url + '#player';
  const schema = { '@context': 'https://schema.org', '@graph': [
    { '@type': 'Person', '@id': id, name: 'Maria', url },
    { '@type': 'ProfilePage', mainEntity: { '@id': id } },
  ] };
  for (const agent of ['Googlebot', 'Mozilla/5.0']) {
    const { headers, html } = await render(path, { schema, fields: [{ name: 'robots', content: 'noindex' }] }, agent);
    assert.equal(headers.get('X-Robots-Tag'), null);
    assert.match(html, /<title>Maria . ChessEver<\/title>/);
    assert.doesNotMatch(html, /noindex/);
  }
});

test('filtered game lists and empty profiles stay out of search engines, real profiles stay in', async () => {
  const hidden = ({ html, headers }) => {
    assert.equal(headers.get('X-Robots-Tag'), 'noindex, follow');
    assert.match(html, /<meta name="robots" content="noindex, follow">/);
    assert.doesNotMatch(html, /content="index, follow/);
  };
  const upstream = { title: 'Magnus Carlsen Chess Games', fields: [{ name: 'robots', content: 'noindex, follow' }] };
  const base = '/player/magnus-carlsen/1503014';
  for (const query of ['?result=win', '?color=white&time=rapid', '?eco=C65']) {
    hidden(await render(base + '/games' + query, { ...upstream, canonical: base + '/games' }, 'Googlebot'));
  }
  // The backend's own mark for a player with no game, rating, title or biography.
  const empty = { fields: [{ name: 'robots', content: 'noindex, follow' }, { name: 'googlebot', content: 'noindex, follow' },
    { name: 'profile:search', content: 'empty' }] };
  const player = '/player/example-player/14207133';
  const id = site + player + '#player';
  const schema = { '@context': 'https://schema.org', '@graph': [
    { '@type': 'Person', '@id': id, name: 'Example Player', url: site + player },
    { '@type': 'ProfilePage', mainEntity: { '@id': id } },
  ] };
  for (const tab of ['', '/games', '/events']) {
    hidden(await render(player + tab, { ...empty, title: 'Example Player', canonical: player + tab, schema }, 'Googlebot'));
  }
  // A bare noindex is a failed render, not a verdict on the player.
  for (const path of [base, base + '/games', base + '/games?sort=date&page=2', base + '/events']) {
    const { html, headers } = await render(path, { ...upstream, canonical: path, schema: undefined }, 'Googlebot');
    assert.equal(headers.get('X-Robots-Tag'), null, path);
    assert.doesNotMatch(html, /noindex/, path);
  }
});

test('public tools and phone links allow indexing with clean canonicals across GET and HEAD', async () => {
  for (const [path, canonical] of [
    ['/play', '/play'], ['/countrymen', '/countrymen'], ['/app/countrymen/games', '/countrymen'],
    ['/app/countrymen/events', '/countrymen/events'], ['/countrymen/rankings', '/countrymen/rankings'],
    ['/search?q=private', '/search'], ['/app/search', '/search'], ['/app/explorer', '/explorer'],
    ['/explorer?moves=e4', '/explorer'], ['/app/positions?fen=8/8/4k3/8/8/4K3/8/8%20w%20-%20-%200%201', '/explorer'],
    ['/databases/twic?player=private', '/databases/twic'], ['/app/library/database', '/databases/twic'],
    ['/app/prep', '/players'], ['/app/my-prep?tab=profiles', '/players'],
    ['/app/home', '/'], ['/app/home/today', '/'],
  ]) {
    for (const [method, agent] of [['GET', 'Googlebot'], ['GET', 'Mozilla/5.0'], ['HEAD', 'Googlebot']]) {
      const response = await worker.fetch(new Request(site + path, { method, headers: { 'User-Agent': agent } }), {
        WEB_APEX_CUTOVER: '1',
        ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html', 'X-Robots-Tag': 'noindex' } }) },
        RANKINGS_SITE: { fetch: () => new Response(null, { status: 503 }) },
      });
      assert.equal(response.status, 200, path);
      assert.equal(response.headers.get('X-Robots-Tag'), null, path);
      assert.equal(response.headers.get('Link'), '<' + site + canonical + '>; rel="canonical"', path);
      if (method === 'GET') {
        const head = (await response.text()).split('</head>')[0];
        assert.equal(head.match(/<link rel="canonical" href="([^"]+)"/)?.[1], site + canonical, path);
        assert.doesNotMatch(head, /noindex|q=private|player=private/i);
      }
    }
  }
});

test('public aliases use the public record without propagating private filters or upstream exclusions', async () => {
  for (const [path, source, canonical = source] of [
    ['/app/openings/B90', '/app/openings/B90', '/openings/B90'],
    ['/smart-events/blitz', '/app/smart-events/blitz', '/smart-events/blitz'],
    ['/app/smart-events/gm', '/app/smart-events/gm', '/smart-events/gm'],
    ['/app/collections/weekly-games?tab=games', '/collections/weekly-games'],
    ['/players/1503014-saved-name?source=local', '/player/1503014'],
    ['/players/1503014-saved-name?tab=games&source=local', '/player/1503014/games'],
    ['/app/favorites/players', '/rankings'],
  ]) {
    const { html, headers, url } = await render(path, { title: 'Chess', canonical: source,
      fields: [{ name: 'robots', content: 'noindex' }, { name: 'googlebot', content: 'none' }] });
    assert.equal(url, site + source, path);
    assert.equal(headers.get('Link'), '<' + site + canonical + '>; rel="canonical"', path);
    assert.equal(headers.get('X-Robots-Tag'), null, path);
    assert.doesNotMatch(html, /noindex|name="googlebot" content="none"|saved-name|source=local/);
  }
});

test('news adds one article with public tournament, round and publication details', async () => {
  const canonical = '/news/42/final';
  const heading = 'Winter Cup, Round 4: A &amp; B';
  const data = {
    title: 'Winter Cup | ChessEver', heading, canonical,
    fields: [
      { property: 'og:type', content: 'website' },
      { name: 'author', content: 'Jane Smith' },
      { name: 'description', content: 'A close finish' },
      { property: 'article:published_time', content: '2026-12-18T10:00:00Z' },
      { property: 'article:modified_time', content: '2026-12-19T11:00:00Z' },
      { property: 'article:tag', content: 'Blitz' },
    ],
    paragraphs: Array.from({ length: 80 }, (_, i) => 'Game report ' + i),
    events: [
      { title: 'Winter Cup', href: '/events/winter-cup' },
      { title: 'Winter Cup', href: '/events/winter-cup' },
      { title: 'Invalid link', href: '/events/cup?private-query' },
    ],
  };
  for (const ua of ['Mozilla/5.0', 'Mozilla/5.0 Google-InspectionTool/1.0']) {
    const { html } = await render(canonical, data, ua);
    const graph = JSON.parse(html.match(/<script type="application\/ld\+json">(.*?)<\/script>/)[1])['@graph'];
    assert.equal(graph.length, 1);
    const [story] = graph;
    assert.equal(story['@type'], 'NewsArticle');
    assert.equal(story.headline, 'Winter Cup, Round 4: A & B');
    assert.equal(story.mainEntityOfPage, site + canonical);
    assert.equal(story.image, site + '/api/og/news?id=42');
    assert.equal(story.datePublished, '2026-12-18T10:00:00Z');
    assert.equal(story.dateModified, '2026-12-19T11:00:00Z');
    assert.equal(story.author.name, 'Jane Smith');
    assert.deepEqual(story.keywords, ['Blitz']);
    assert.deepEqual(story.about, [
      { '@type': 'Thing', name: 'Winter Cup', url: site + '/events/winter-cup' },
      { '@type': 'Thing', name: 'Round 4' },
    ]);
    assert.match(html, /property="og:type" content="article"/);
    assert.doesNotMatch(html, /Invalid link|private-query/);
    if (ua.includes('InspectionTool')) {
      assert.match(html, /<body data-news-document>/);
      assert.match(html, /<p>Game report 79<\/p>/);
      assert.match(html, /href="events\/winter-cup">Winter Cup/);
      assert.doesNotMatch(html, /flutter_bootstrap_js/);
    } else {
      assert.match(html, /flutter_bootstrap_js/);
      assert.doesNotMatch(html, /<body data-news-document>/);
    }
  }
});

test('a failed tournament lookup retains upstream article details and breadcrumbs', async () => {
  const canonical = '/news/42/final';
  const schema = { '@context': 'https://schema.org', '@graph': [
    { '@type': 'BreadcrumbList' },
    { '@type': 'Article', headline: 'Day 2', author: { '@type': 'Person', name: 'J. Doe' } },
  ] };
  const { html } = await render(canonical, { title: 'Day 2', canonical, fields: [], schema }, 'Googlebot');
  const graph = JSON.parse(html.match(/<script type="application\/ld\+json">(.*?)<\/script>/)[1])['@graph'];
  assert.deepEqual(graph.map(node => node['@type']), ['BreadcrumbList', 'NewsArticle']);
  assert.equal(graph[1].author.name, 'J. Doe');
  assert.equal(graph[1].about[0].name, 'Day 2');
  assert.match(html, /flutter_bootstrap_js/);
  const index = await render('/news', { title: 'News', canonical: '/news', fields: [] }, 'Googlebot');
  assert.doesNotMatch(index.html, /"NewsArticle"/);
});

test('inspection sees one board and plain notation per linked game, even with multiple moves', async t => {
  const canonical = '/news/42/final';
  const data = {
    title: 'Winter Cup', canonical, fields: [], paragraphs: ['Opening play', 'The finish'],
    moves: [['/games/game1?ply=1', '/games/game1?ply=2', '/games/other', 'https://example.org/games/game2?ply=1']],
  };
  const reads = [];
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    reads.push([url, options]);
    return Response.json([{
      id: 'game1', player_white: 'A & B', player_black: 'C',
      fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2',
      pgn: '[Event "Winter Cup"]\n\n1. e4 $247 {[%clk 1:00]} e5 $1 $242 *',
    }]);
  });
  const { html } = await render(canonical, data, 'Google-InspectionTool/1.0');
  assert.equal(reads.length, 1);
  assert.equal(reads[0][0].searchParams.get('id'), 'in.(game1)');
  assert.equal(reads[0][1].headers.Authorization, 'Bearer anonymous');
  assert.equal(html.match(/class="chessboard"/g)?.length, 1);
  assert.match(html, /Opening play[\s\S]*A &amp; B vs C[\s\S]*1\. e4 e5! \*[\s\S]*The finish/);
  assert.doesNotMatch(html, /%clk|id="flutter-bootstrap"/);
  globalThis.fetch.mock.mockImplementation(async () => new Response(null, { status: 503 }));
  const fallback = await render(canonical, data, 'Googlebot');
  assert.match(fallback.html, /The finish/);
  assert.doesNotMatch(fallback.html, /class="chessboard"/);
});
