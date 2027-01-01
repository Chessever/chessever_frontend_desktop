import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from '../../web_worker/index.js';
import { headToHeadScore } from '../../web_worker/head_to_head.js';
import { headToHeadPaths } from '../../web_worker/head_to_head_paths.js';

const file = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const shell = file('web/index.html');
const rows = JSON.parse(file('test/fixtures/versus_carlsen_caruana_archive.json'));
const site = 'https://chessever.com';
const ids = { 1503014: 'c19ee764-c4f2-4af4-9902-48a12ab53553', 2020009: '08b8d5f8-4cf1-40a9-a66f-e36c1894b138' };
const env = {
  WEB_APEX_CUTOVER: '1',
  CATALOG_SUPABASE_URL: 'https://example.supabase.co',
  CATALOG_ANON_KEY: 'fixture',
  ASSETS: { fetch: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }) },
  RANKINGS_SITE: { fetch: request => new URL(request.url).pathname === '/sitemap.xml'
    ? new Response('<urlset></urlset>', { headers: { 'Content-Type': 'application/xml' } })
    : new Response(null, { status: 503 }) },
};
const ask = (path, agent = 'Googlebot') => worker.fetch(new Request(site + path, {
  redirect: 'manual', headers: { 'User-Agent': agent, Cookie: 'account=private', Authorization: 'Bearer private' },
}), env);
const pair = '/head-to-head/magnus-carlsen-vs-fabiano-caruana';
const archive = async (url, init) => {
  assert.equal(init.headers.Authorization, 'Bearer fixture');
  assert.equal(init.headers.Cookie, undefined);
  const fide = url.searchParams.get('fideId');
  return Response.json(fide ? { data: [{ id: ids[fide], fideId: fide }] } : { data: rows, metadata: { hasMore: false } });
};

// The same archive the app's own test reads (head_to_head_score_test.dart):
// 220 games without Chess960, 61 of them classical, +15 =40 -6.
test('the score is the app\'s', () => {
  const score = headToHeadScore([...rows, ...rows]);
  assert.equal(score.total.games, 220);
  assert.deepEqual([score.classical.wins, score.classical.draws, score.classical.losses], [15, 40, 6]);
  assert.equal(score.total.games + score.chess960.games, 245);
  assert.equal(score.online.games + score.board.games, 220);
});

test('a search engine reads a matchup with its score, and is asked back when there is none', async t => {
  t.mock.method(globalThis, 'fetch', archive);
  const response = await ask(pair);
  const html = await response.text();
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('X-Robots-Tag'), null);
  assert.equal(response.headers.get('Link'), `<${site}${pair}>; rel="canonical"`);
  assert.match(html, /<title>Magnus Carlsen vs Fabiano Caruana: Head-to-Head Record \| ChessEver<\/title>/);
  assert.match(html, /leads Fabiano Caruana 142–78 after 220 games, and 35–26 in classical chess/);
  assert.match(html, /"@type":"BreadcrumbList"/);
  assert.match(html, /href="player\/fabiano-caruana\/2020009"/);
  assert.doesNotMatch(html, /id="flutter-bootstrap"|account=private|fixture/);
  t.mock.restoreAll();
  t.mock.method(globalThis, 'fetch', async () => new Response(null, { status: 502 }));
  assert.equal((await ask('/head-to-head/magnus-carlsen-vs-hikaru-nakamura')).status, 503);
});

test('a visitor gets the app with the matchup\'s own title, without waiting for a score', async t => {
  const api = t.mock.method(globalThis, 'fetch', archive);
  const html = await (await ask(pair, 'Mozilla/5.0 (Macintosh) Chrome/140')).text();
  assert.match(html, /<title>Magnus Carlsen vs Fabiano Caruana: Head-to-Head Record \| ChessEver<\/title>/);
  assert.match(html, /id="flutter-bootstrap"/);
  assert.equal(api.mock.callCount(), 0);
});

test('every other address of a page leads to it, and the sitemap has them all', async () => {
  for (const [from, to] of [
    ['/app/head-to-head', '/head-to-head'], ['/app/versus', '/head-to-head'], ['/app/versus/countries', '/head-to-head'],
    ['/app/head-to-head/countries', '/head-to-head'], ['/head-to-head/fabiano-caruana-vs-magnus-carlsen', pair],
  ]) {
    const response = await ask(from);
    assert.equal(response.status, 308, from);
    assert.equal(new URL(response.headers.get('Location'), site).pathname, to);
  }
  const sitemap = await (await ask('/sitemap.xml')).text();
  for (const path of headToHeadPaths()) assert.ok(sitemap.includes(`<loc>${site}${path}</loc>`), path);
  const hub = await (await ask('/head-to-head')).text();
  for (const path of headToHeadPaths().slice(1)) assert.ok(hub.includes(`href="${path.slice(1)}"`), path);
});
