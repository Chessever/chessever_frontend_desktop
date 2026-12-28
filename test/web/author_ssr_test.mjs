import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const site = 'https://chessever.com';
const env = {
  WEB_APEX_CUTOVER: '1',
  CATALOG_SUPABASE_URL: 'https://example.supabase.co',
  CATALOG_ANON_KEY: 'fixture',
  ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
  RANKINGS_SITE: { fetch: () => new Response(null, { status: 503 }) },
};
const id = '0123456789abcdef0123456789abcdef';
const request = (path, agent = 'Googlebot') => worker.fetch(new Request(site + path, {
  headers: { 'User-Agent': agent, Cookie: 'account=private', Authorization: 'Bearer private' },
}), env);
// Node takes redirect: 'error', Cloudflare Workers throw on it.
const acceptedByWorkers = init => assert.ok(['follow', 'manual'].includes(init.redirect ?? 'follow'), init.redirect);
const catalog = items => Response.json({ status: 'success', data: { items, total: items.length } });

test('published account and credit profiles share canonical metadata and public links', async t => {
  const api = t.mock.method(globalThis, 'fetch', async (url, init) => {
    const authorId = url.searchParams.get('authorId');
    return url.pathname.endsWith('/authors')
      ? catalog([{ id: authorId, name: 'A & B', about: 'Chess </script><script>unsafe', email: 'private' }])
      : catalog([{ authorId, title: 'A & B games', slug: 'games-1' },
        { authorId: 'other', title: 'Wrong author', slug: 'wrong' },
        { title: 'Invalid', slug: '../private' }]);
  });
  for (const kind of ['account', 'credit']) {
    const path = '/app/collection-authors/' + kind + ':' + id;
    for (const variant of [path, path.replace(':', '%3A'), path.slice(4)]) {
      const response = await request(variant + '?tab=about&token=private', variant === path ? 'Googlebot' : 'Mozilla/5.0');
      assert.equal(response.status, 200);
      assert.equal(response.headers.get('X-Robots-Tag'), null);
      assert.equal(response.headers.get('Link'), '<' + site + path + '>; rel="canonical"', variant);
      const html = await response.text();
      assert.ok(html.includes('<link rel="canonical" href="' + site + path + '">'));
      assert.match(html, /property="og:type" content="profile"/);
      for (const key of ['og:image', 'twitter:image']) {
        assert.ok(html.includes(key + '" content="' + site + '/api/og/card?kind=brand"'));
      }
      assert.match(html, /name="robots" content="index, follow"/);
      assert.match(html, /<h1>A &amp; B<\/h1>/);
      assert.match(html, /href="collections\/games-1">A &amp; B games/);
      assert.match(html, /"@type":"ProfilePage"/);
      assert.doesNotMatch(html, /noindex|Wrong author|<script>unsafe|fixture|account=private|"email"/);
    }
  }
  assert.equal(api.mock.calls.length, 12);
  for (const { arguments: [url, init] } of api.mock.calls) {
    acceptedByWorkers(init);
    assert.equal(url.origin, env.CATALOG_SUPABASE_URL);
    assert.equal(url.searchParams.get('offers'), 'stripe');
    assert.doesNotMatch(url.href, /private|tab=/);
    assert.equal(init.headers.Cookie, undefined);
    assert.equal(init.headers.Authorization, 'Bearer fixture');
  }
});

test('unknown authors return 404 and catalog failures are retryable', async t => {
  const path = '/app/collection-authors/credit:' + id;
  const api = t.mock.method(globalThis, 'fetch', async () => catalog([]));
  const absent = await request(path);
  assert.equal(absent.status, 404);
  assert.equal(absent.headers.get('X-Robots-Tag'), 'noindex, nofollow');
  api.mock.mockImplementation(async () => new Response(null, { status: 502 }));
  const unavailable = await request(path);
  assert.equal(unavailable.status, 503);
  assert.equal(unavailable.headers.get('Retry-After'), '300');
  assert.doesNotMatch(await unavailable.text(), /ProfilePage|noindex/);
});

test('Miniatures, private app shells and OAuth callbacks stay excluded', async t => {
  const api = t.mock.method(globalThis, 'fetch', async () => catalog([]));
  for (const path of ['/app/miniatures', '/app/miniatures/games', '/miniatures/games',
    '/miniatures/players', '/miniatures/about', '/app/profile',
    '/app/collection-authors/account:' + id + '?code=private']) {
    const response = await request(path);
    assert.equal(response.headers.get('X-Robots-Tag'), 'noindex, follow', path);
  }
  assert.equal(api.mock.calls.length, 0);
});

test('author sitemap uses anonymous catalog pagination and excludes invalid or unpublished identities', async t => {
  const api = t.mock.method(globalThis, 'fetch', async (url, init) => {
    acceptedByWorkers(init);
    assert.equal(url.searchParams.has('authorId'), false);
    assert.equal(init.headers.Cookie, undefined);
    const items = url.searchParams.get('offset') === '0'
      ? [{ id: 'credit:' + id, name: 'Author' }, { id: 'private', name: 'Other' }]
      : [{ id: 'account:' + id, name: ' ' }, { id: 'credit:' + id, name: 'Author' }];
    return Response.json({ data: { items, total: 4 } });
  });
  const response = await request('/author-sitemap.xml');
  assert.equal(response.status, 200);
  const xml = await response.text();
  assert.equal(xml.match(/<loc>/g).length, 1);
  assert.ok(xml.includes('<loc>' + site + '/app/collection-authors/credit:' + id + '</loc>'));
  assert.doesNotMatch(xml, /private|account:|fixture/);
  assert.equal(api.mock.calls.length, 2);
  for (const status of [503, 302]) {
    api.mock.mockImplementation(async () => new Response(null, { status, headers: { Location: site } }));
    assert.equal((await request('/author-sitemap.xml')).status, 503);
  }
});
