import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { pageDocument } from '../../web_worker/page_ssr.js';

const APP = 'https://app.chessever.com';
const SITE = 'https://chessever.com';
const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const request = (path, init) => new Request(APP + path, init);
const document = (path, init) => pageDocument(request(path, init), new URL(APP + path));

test('routes marketing, news, rankings, games, and player tabs through the public site', () => {
  for (const [path, source] of [
    ['/', '/broadcast'], ['/home?tab=for-you', '/broadcast'], ['/desktop', '/desktop'], ['/faq', '/faq'],
    ['/news/123/chess-news', '/news/123/chess-news'], ['/memorial', '/memorial'],
    ['/collections/published-chess-book', '/collections/published-chess-book'],
    ['/chess-players/country/india?list=rapid&email=private@example.org', '/chess-players/country/india?list=rapid'],
    ['/games/Game1234?fen=private', '/games/Game1234'], ['/games/chess.com%3A123', '/games/chess.com%3A123'],
    ['/player/magnus-carlsen/1503014/news', '/player/magnus-carlsen/1503014/news'],
    ['/events/chesscom/titled-tuesday/results?year=2025', '/events/chesscom/titled-tuesday/results?year=2025'],
  ]) {
    assert.equal(document(path)?.source.href, SITE + source, path);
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
  assert.match(html, /<div id="public-page-preview"><main>/);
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
    ['main a,', 'a', 'Chess News', '/news?campaign=private'],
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
    assert.match(html, /"@type":"CollectionPage"/);
    assert.doesNotMatch(html, /alert\("unsafe"\)|private@example.org|campaign=private/);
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
