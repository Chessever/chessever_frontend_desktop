import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../../web_worker/index.js';

const preview = (path, options) => new Request(`https://app.chessever.com${path}`, options);
const page = { ASSETS: { fetch: () => new Response('Flutter') } };

test('directory aliases redirect without fetching Flutter or the Events API', async () => {
  const assets = { ASSETS: { fetch: () => assert.fail('Unexpected asset request') } };
  for (const [path, target] of [
    ['/broadcast/?filter=major&tab=past&q=World+Cup&date=2026-12-10&page=2',
      '/events?filter=all&status=past&q=World+Cup&date=2026-12-10&page=2'],
    ['/broadcast/hubs', '/events?filter=all'],
    ['/broadcasts', '/events?filter=all'],
    ['/broadcasts?tab=upcoming', '/events?filter=all&status=upcoming'],
    ['/broadcast?tab=current&date=2026-12-10', '/events?filter=all&status=current&date=2026-12-10'],
    ['/calendar?filter=all&date=2026-02-30', '/events?filter=fide'],
    ['/calendar?month=2026-11', '/events?filter=fide&month=2026-11'],
    ['/calendar?month=2026-13', '/events?filter=fide'],
    ['/broadcast?status=current&month=2026-10', '/events?filter=all&status=current'],
    ['/event', '/events?filter=all'],
  ]) {
    const response = await worker.fetch(preview(path, { method: 'HEAD' }), assets);
    assert.equal(response.status, 307);
    assert.equal(response.headers.get('Location'), target);
    assert.equal(await response.text(), '');
  }
});

test('resolved bookmarks retain the edition, tour and round', async (t) => {
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url.href, 'https://chessever.com/api/events/resolve?slug=league&id=tour');
    assert.equal(options.headers, undefined);
    return Response.json({ path: '/events/major-league/games?edition=current&tour=tour' });
  });
  const response = await worker.fetch(preview('/broadcast/league/tour/round/round-2?tab=standings&combined=1'), page);
  assert.equal(response.status, 307);
  assert.equal(response.headers.get('Location'),
    '/events/major-league/standings?edition=current&tour=tour&round=round-2&combined=1');
});

test('a provisional event address reopens its Schedule, News or About section', async (t) => {
  t.mock.method(globalThis, 'fetch', async () => Response.json({ path: '/events/major-league/games?tour=tour' }));
  for (const [tab, target] of [
    ['players', '/events/major-league/player-standings?tour=tour'],
    ['bracket', '/events/major-league/bracket?tour=tour'],
    ['schedule', '/events/major-league/schedule?tour=tour'],
    ['news', '/events/major-league/news?tour=tour'],
    ['about', '/events/major-league/about?tour=tour'],
    ['standings', '/events/major-league/results?tour=tour'],
  ]) {
    const response = await worker.fetch(preview(`/broadcast/league/group?tab=${tab}`), page);
    assert.equal(response.status, 307, tab);
    assert.equal(response.headers.get('Location'), target, tab);
  }
});

test('utilities, game links and unresolved or invalid results retain the existing workspace', async (t) => {
  const lookup = t.mock.method(globalThis, 'fetch', async () => new Response(null, { status: 404 }));
  for (const [path, method] of [
    ['/app/settings', 'GET'], ['/broadcast/league/tour?game=game-id', 'GET'],
    ['/broadcast/league/tour/player/1', 'GET'], ['/broadcast', 'POST'],
  ]) {
    assert.equal((await worker.fetch(preview(path, { method }), page)).status, 200);
  }
  // Settings moved to the phone's /app/settings without an events lookup.
  const settings = await worker.fetch(preview('/broadcast/settings'), page);
  assert.equal(settings.status, 308);
  assert.equal(settings.headers.get('Location'), '/app/settings');
  assert.equal(lookup.mock.callCount(), 0);
  assert.equal(await (await worker.fetch(preview('/broadcast/league/tour'), page)).text(), 'Flutter');
  lookup.mock.mockImplementation(async () => Response.json({ path: '/events/../other' }));
  assert.equal(await (await worker.fetch(preview('/broadcast/league/tour'), page)).text(), 'Flutter');
});
