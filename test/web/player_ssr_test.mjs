import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { playerDocument } from '../../web_worker/player_ssr.js';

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
    assert.equal(selector, 'script[type="application/ld+json"]');
    this.handler = handler;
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
  assert.match(html, /<div id="public-page-preview"><main>/);
  assert.match(html, /<h1>GM Magnus Carlsen<\/h1>/);
  assert.match(html, /<p>FIDE ratings &lt;and&gt; games<\/p>/);
  const structured = JSON.parse(html.match(/<script type="application\/ld\+json">([^<]+)<\/script>/)[1]);
  assert.deepEqual(structured['@graph'], [publisher, person, page, breadcrumb]);
  assert.ok(html.indexOf('{{flutter_bootstrap_js}}') < html.indexOf('<h1>GM Magnus'));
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
