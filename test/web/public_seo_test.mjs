import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { pageDocument } from '../../web_worker/page_ssr.js';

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
        const { title, canonical, fields, schema } = await response.json();
        function send(selector, attrs, text) {
          let end;
          const handler = handlers.get(selector);
          handler.element({ tagName: selector.split('[')[0], getAttribute: key => attrs[key] ?? null,
            onEndTag: fn => { end = fn; } });
          if (text) {
            handler.text({ text: text.slice(0, 2) });
            handler.text({ text: text.slice(2), lastInTextNode: true });
          }
          end?.();
        }
        send('title', {}, title);
        send('link[rel="canonical"]', { href: canonical });
        send('link[rel="alternate"]', { href: '/rss.xml', type: 'application/rss+xml' });
        for (const field of fields) send('meta[content]', field);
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
    ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
    RANKINGS_SITE: { fetch: request => {
      reads.push(request);
      return new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'text/html' } });
    } },
  });
  const html = await response.text();
  assert.equal(reads.length, 1, path);
  assert.equal(reads[0].headers.get('Cookie'), null);
  assert.equal(reads[0].headers.get('Authorization'), null);
  return { html, headers: response.headers, url: reads[0].url };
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

test('valid public shares and filtered games stay indexable for all crawlers', async () => {
  for (const path of ['/games/search', '/books/shared-book', '/analysis', '/collections/sicilian',
    '/app/collections', '/player/magnus-carlsen/1503014/games?result=win&color=white', '/watch', '/premium']) {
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
  for (const path of ['/app/my-space/prep', '/app/my-prep/example', '/?code=private']) {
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
