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

const EVENT = '/events/fide-world-rapid-blitz-2026';
const SECTION = 'fide-world-rapid-blitz-championships-2026-';
const MERGED = ['TJVFnFcL', 'at3BwiaH', 'PVuyLaQd', 'ohoeQnUv'];

// The public site, with a catalog that answers `lookup(id)` for a section.
async function openApex(path, lookup) {
  const asked = [];
  const response = await worker.fetch(new Request(`https://chessever.com${path}`), {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response('Flutter') },
    RANKINGS_SITE: { fetch: (request) => {
      const url = new URL(request.url);
      if (url.pathname !== '/api/events/resolve') return new Response('', { status: 404 });
      asked.push(url.searchParams.get('id'));
      return lookup(url.searchParams.get('id'));
    } },
  });
  return { status: response.status, location: response.headers.get('Location'),
    cache: response.headers.get('Cache-Control'), asked };
}
const found = (id) => Response.json({ path: `${EVENT}/games?tour=${id}` });
const missing = () => Response.json({ error: 'Event not found' }, { status: 404 });
const afterMerge = (id) => MERGED.includes(id) ? missing() : found(id);

test('merged World Rapid & Blitz sections lead to the section that took their boards', async () => {
  for (const [path, target] of [
    [`/broadcast/${SECTION}rapid-open-boards-31/TJVFnFcL`, `${EVENT}/games?tour=wUgQa6Qd`],
    ['/broadcast/any-slug/at3BwiaH', `${EVENT}/games?tour=6IfWO9Z4`],
    ['/broadcast/any-slug/TJVFnFcL?tab=standings', `${EVENT}/results?tour=wUgQa6Qd`],
    ['/broadcast/any-slug/TJVFnFcL?tab=players', `${EVENT}/player-standings?tour=wUgQa6Qd`],
    ['/broadcast/any-slug/TJVFnFcL/round/round-6', `${EVENT}/games?tour=wUgQa6Qd&round=round-6`],
    ['/broadcast/any-slug/TJVFnFcL/round/ZNfpgTAm', `${EVENT}/games?tour=wUgQa6Qd&round=G1U6CbQm`],
    ['/broadcast/any-slug/6HIueMc7', `${EVENT}/games?tour=6IfWO9Z4&round=yZOMa3Si`],
    ['/broadcast/any-slug/TJVFnFcL/player/1503014', `/broadcast/${SECTION}rapid-open/wUgQa6Qd/player/1503014`],
    ['/broadcast/any-slug/at3BwiaH?embed=1', `/broadcast/${SECTION}blitz-open/6IfWO9Z4?embed=1`],
    [`${EVENT}/games?tour=TJVFnFcL&round=UTLqimSQ`, `${EVENT}/games?tour=wUgQa6Qd&round=NlCPBXB4`],
    [`${EVENT}/player-standings?tour=at3BwiaH`, `${EVENT}/player-standings?tour=6IfWO9Z4`],
    [`/events/${SECTION}rapid-open-boards-31/standings`, `${EVENT}/standings?tour=wUgQa6Qd`],
  ]) {
    const { status, location, cache } = await openApex(path, afterMerge);
    assert.deepEqual([status, location], [308, target], path);
    assert.equal(cache, 'public, max-age=3600');
  }
  // The other kind of round address takes the site's usual step in between.
  const step = await openApex('/broadcast/any-slug/round-1/UTLqimSQ', afterMerge);
  assert.equal((await openApex(step.location, afterMerge)).location, `${EVENT}/games?tour=wUgQa6Qd&round=NlCPBXB4`);
});

test('the finals lead to their Blitz section for now, never for good', async () => {
  for (const [path, target] of [
    ['/broadcast/any-slug/PVuyLaQd', `${EVENT}/games?tour=6IfWO9Z4`],
    ['/broadcast/any-slug/ohoeQnUv/round/finals-game-1', `${EVENT}/games?tour=rsPSCskS`],
    ['/broadcast/any-slug/CovD9SWa', `${EVENT}/games?tour=6IfWO9Z4`],
    ['/broadcast/any-slug/ohoeQnUv/player/1503014', `/broadcast/${SECTION}blitz-women/rsPSCskS/player/1503014`],
    ['/broadcast/any-slug/PVuyLaQd/round/CovD9SWa?embed=1', `/broadcast/${SECTION}blitz-open/6IfWO9Z4?embed=1`],
    [`${EVENT}/standings?tour=ohoeQnUv&round=v940WbYd`, `${EVENT}/standings?tour=rsPSCskS`],
    [`/events/${SECTION}blitz-stage-2-open`, `${EVENT}?tour=6IfWO9Z4`],
    [`/events/${SECTION}blitz-stage-2-women/games?round=finals-game-1`, `${EVENT}/games?tour=rsPSCskS`],
  ]) {
    const { status, location, cache } = await openApex(path, afterMerge);
    assert.deepEqual([status, location, cache], [307, target, 'no-store'], path);
  }
});

test('old sections keep working while the catalog has them or cannot be asked', async () => {
  for (const id of MERGED) {
    const { status, location, asked } = await openApex(`/broadcast/any-slug/${id}/round/round-2`, found);
    assert.deepEqual([status, location], [307, `${EVENT}/games?tour=${id}&round=round-2`]);
    assert.deepEqual(asked, [id], 'one lookup');
    for (const lookup of [found, () => new Response('', { status: 503 }), () => { throw new Error('offline'); }]) {
      assert.equal((await openApex(`${EVENT}/games?tour=${id}`, lookup)).status, 200);
    }
    assert.equal((await openApex(`/broadcast/any-slug/${id}`, () => new Response('', { status: 503 }))).status, 200);
  }
});

test('renamed sections and the empty twin of the event move at any time, without a lookup', async () => {
  for (const [path, target] of [
    [`/events/${SECTION}rapid-open-boards-1-30`, `${EVENT}?tour=wUgQa6Qd`],
    [`/events/${SECTION}rapid-open-boards-1-30/games?round=round-3`, `${EVENT}/games?tour=wUgQa6Qd&round=round-3`],
    [`/events/${SECTION}blitz-stage-1-open-boards-1-30/standings`, `${EVENT}/standings?tour=6IfWO9Z4`],
    [`/events/${SECTION}blitz-stage-1-women`, `${EVENT}?tour=rsPSCskS`],
    [`/events/${SECTION}rapid-open`, `${EVENT}?tour=wUgQa6Qd`],
    ['/events/fide_world_rapid_blitz_championship_2026', EVENT],
    ['/events/fide_world_rapid_blitz_championships_2026/standings', `${EVENT}/standings`],
    ['/broadcast/event/fide_world_rapid_blitz_championship_2026', `${EVENT}/games`],
    ['/broadcast/event/fide_world_championship_2026', '/events/fide-world-championship-match-2026'],
    ['/events/fide-world-championship-2026', '/events/fide-world-championship-match-2026'],
    ['/events/fide-world-championship-2026/games', '/events/fide-world-championship-match-2026/games'],
  ]) {
    const { status, location, asked } = await openApex(path, found);
    assert.deepEqual([status, location, asked], [308, target, []], path);
  }
  // The sections that stay, and the event itself, are left alone.
  for (const path of [EVENT, `${EVENT}/games?tour=wUgQa6Qd&round=NlCPBXB4`, `${EVENT}/standings?tour=ZgU5O7qM`,
    '/events/fide-world-championship-match-2026/games']) {
    assert.deepEqual((await openApex(path, found)).location, null, path);
  }
});
