import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker, { RankingsMatch } from '../../web_worker/apex.js';
import { isApexAppPage, isCrawlerRequest, publicRedirect } from '../../web_worker/public_routes.js';
import { openings } from '../../openings/server/worker.mjs';
import { createGuard } from '../../openings/server/guard.mjs';
import { question, requestFor } from '../../openings/server/gamebase.mjs';

const apex = 'https://chessever.com';
const app = 'https://app.chessever.com';
const request = (path, { origin = apex, method = 'GET' } = {}) =>
  new Request(origin + path, { method });

function environment({ website, assets, cutover = true } = {}) {
  return {
    WEB_APEX_CUTOVER: cutover ? '1' : undefined,
    ASSETS: { fetch: assets ?? (() => new Response(null, { status: 404 })) },
    RANKINGS_SITE: { fetch: website ?? (() => assert.fail('Unexpected website request')) },
  };
}

test('document routes run the Worker first on app and staging within the route limit', () => {
  const contract = readFileSync(new URL('../../web_worker/public_routes.js', import.meta.url), 'utf8');
  const listedPages = [...contract.slice(0, contract.indexOf('const CHESSCOM_ARCHIVE')).matchAll(/'([^']+)'/g)]
    .map((match) => match[1]);
  for (const file of ['wrangler.web.jsonc', 'wrangler.web.uat.jsonc']) {
    const source = readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8');
    const config = JSON.parse(source.replace(/^\s*\/\/.*$/gm, ''));
    if (file === 'wrangler.web.jsonc') {
      assert.equal(config.name, 'chessever-app');
      assert.deepEqual(config.routes, [
        { pattern: 'legacy-app.chessever.com', custom_domain: true },
        { pattern: 'app.chessever.com', custom_domain: true },
      ]);
      assert.equal(config.workers_dev, false);
      assert.equal(config.preview_urls, false);
    }
    const routes = config.assets.run_worker_first;
    assert.ok(routes.length <= 100);
    const matches = (path) => routes.some((route) => new RegExp(
      `^${route.replaceAll('.', '\\.').replaceAll('*', '.*')}$`).test(path));
    for (const path of [...listedPages, '/player/magnus-carlsen/1503014/overview', '/games/game1234',
      '/news/123/a-story', '/chess-players/country/india', '/watch/creators/language/english']) {
      assert.ok(matches(path), `${file} skips ${path}`);
    }
    assert.equal(matches('/flutter_bootstrap.js'), false);
    assert.equal(matches('/favicon.png'), false);
  }
});

function friendGames() {
  const matches = new Map();
  const env = {
    ...environment(),
    MATCH_LIMITER: { limit: async () => ({ success: true }) },
    RANKINGS_MATCHES: {
      idFromName: id => id,
      get(id) {
        if (!matches.has(id)) {
          const store = new Map();
          const storage = {
            get: key => structuredClone(store.get(key)),
            put: (key, value) => store.set(key, structuredClone(value)),
            setAlarm: time => store.set('alarm', time),
            deleteAll: () => store.clear(),
          };
          const object = new RankingsMatch({ storage, blockConcurrencyWhile: fn => fn() });
          matches.set(id, { store, object, fetch: (url, init) => object.fetch(new Request(url, init)) });
        }
        return matches.get(id);
      },
    },
  };
  function post(data, origin = apex) {
    return worker.fetch(new Request(apex + '/rankings-history/match', {
      method: 'POST', headers: { origin, 'content-type': 'application/json' },
      body: JSON.stringify(data),
    }), env);
  }
  return { env, post, matches };
}

test('a guest can finish first, refresh and compare the same two immutable scores', async () => {
  const { post } = friendGames();
  const game = 'higher-open-48213', a = 'a'.repeat(32), b = 'b'.repeat(32);
  const response = await post({ game, seat: a });
  assert.equal(response.status, 200);
  assert.match(response.headers.get('cache-control'), /no-store/);
  const { room, expires } = await response.json();
  const guest = { room, game, seat: b, score: 0 };
  const host = { room, game, seat: a, score: 5 };
  assert.deepEqual(await (await post(guest)).json(), { other: null, expires });
  assert.deepEqual(await (await post(host)).json(), { other: 0, expires });
  assert.deepEqual(await (await post({ room, game, seat: 'd'.repeat(32) })).json(),
    { target: null, expires });
  assert.deepEqual(await (await post(guest)).json(), { other: 5, expires });
  assert.equal((await post({ ...guest, score: 42 })).status, 409);
  assert.equal((await post({ ...guest, seat: 'c'.repeat(32) })).status, 409);
  assert.equal((await post({ ...guest, game: 'higher-women-48213' })).status, 400);
  assert.deepEqual(await (await post(host)).json(), { other: 0, expires });
});

test('a scored challenge expires one hour from creation, even after a draw and retries', async () => {
  const { post, matches } = friendGames();
  const start = Date.now(), game = 'ten-countries-20261224';
  const host = { game, seat: 'a'.repeat(32), score: 1578 };
  const { room, expires } = await (await post(host)).json();
  assert.ok(expires >= start + 3600000 && expires <= Date.now() + 3600000);
  const { store, object } = matches.get(room);
  assert.equal(store.get('alarm'), expires);
  const guest = { ...host, room, seat: 'b'.repeat(32) };
  assert.deepEqual(await (await post({ ...guest, score: undefined })).json(), { target: 1578, expires });
  assert.deepEqual(await (await post(guest)).json(), { other: 1578, expires });
  assert.deepEqual(await (await post({ ...host, room })).json(), { other: 1578, expires });
  assert.equal(store.get('alarm'), expires);
  store.get('match').expires = Date.now() - 1;
  assert.equal((await post({ ...guest, score: undefined })).status, 410);
  assert.equal((await post(guest)).status, 410);
  await object.alarm();
  assert.equal(store.size, 0);
  assert.equal((await post(guest)).status, 410);
});

test('only valid, same-origin score submissions reach a match', async () => {
  const { post, matches, env } = friendGames();
  const valid = { seat: '6'.repeat(32), game: 'year-women-12345', score: 5000 };
  assert.equal((await post(valid, 'https://example.org')).status, 403);
  for (const invalid of [{ score: -1 }, { score: 5001 }, { score: 1.2 }, { score: null },
    { room: '12345' }, { game: 'other-open-12345' }, { seat: undefined }]) {
    assert.equal((await post({ ...valid, ...invalid })).status, 400);
  }
  assert.equal((await post({ ...valid, text: 'a'.repeat(600) })).status, 413);
  env.MATCH_LIMITER.limit = async () => ({ success: false });
  assert.equal((await post(valid)).status, 429);
  assert.equal(matches.size, 0);
});

test('history data revalidates with the asset binding, including missing files', async () => {
  const env = environment({ assets: req => new Response(null, {
    status: new URL(req.url).pathname.endsWith('/missing.json') ? 404 : 304,
    headers: { ETag: '"monthly"' },
  }) });
  const data = await worker.fetch(request('/rankings-history/players.json'), env);
  assert.equal(data.status, 304);
  assert.equal(data.headers.get('etag'), '"monthly"');
  assert.match(data.headers.get('cache-control'), /must-revalidate/);
  assert.equal((await worker.fetch(request('/rankings-history/missing.json'), env)).status, 404);
});

test('Home redirects in one hop and advertises the final canonical on both hosts', async () => {
  for (const method of ['GET', 'HEAD']) {
    for (const origin of [apex, app]) {
      for (const [alias, target] of [
        ['/home', '/'], ['/home?tab=for-you', '/'], ['/?tab=for-you', '/'],
        ['/broadcast', '/?tab=current'], ['/broadcast/', '/?tab=current'],
        ['/broadcast?status=past&video=1', '/?video=1&tab=past'],
        ['/home?tab=upcoming', '/?tab=upcoming'],
        ...(origin === apex ? [['/webapp/home', '/'], ['/webapp/broadcast', '/?tab=current']] : []),
      ]) {
        const res = await worker.fetch(request(alias, { method, origin }), environment());
        assert.equal(res.status, 308, alias);
        assert.equal(res.headers.get('Location'), target, alias);
      }
      for (const path of ['/', '/?tab=current', '/?tab=past', '/?tab=upcoming']) {
        const res = await worker.fetch(request(path, { method, origin }), environment({
          assets: () => new Response(method === 'HEAD' ? null : '<div id="public-page-preview"></div>',
            { headers: { 'Content-Type': 'text/html' } }),
          website: () => Response.json({ groups: [] }),
        }));
        assert.equal(res.status, 200);
        assert.equal(res.headers.get('Link'), `<${apex}${path}>; rel="canonical"`);
        if (method === 'HEAD') assert.equal(await res.text(), '');
      }
    }
  }
});

test('search documents keep their query and advertise the shared search canonical', async () => {
  const query = '?fen=8%2F8%2F4k3%2F8%2F8%2F4K3%2F8%2F8+w+-+-+0+1&referral=rookreview';
  for (const origin of [app, apex]) {
    for (const method of ['GET', 'HEAD']) {
      const res = await worker.fetch(request('/games/search' + query, { origin, method }), environment({
        assets: input => {
          assert.equal(input.url, origin === apex ? apex + '/index.html' : app + '/games/search' + query);
          assert.equal(input.method, method);
          return new Response(method === 'GET' ? 'Flutter' : null, {
            headers: { 'Content-Type': 'text/html; charset=UTF-8' },
          });
        },
      }));
      assert.equal(res.status, 200);
      assert.equal(res.headers.get('X-Robots-Tag'), null);
      assert.equal(res.headers.get('Link'), '<https://chessever.com/games/search>; rel="canonical"');
      assert.equal(await res.text(), method === 'HEAD' ? '' : 'Flutter');
    }
  }
  for (const path of ['/webapp/games/search', '/games/search/']) {
    const res = await worker.fetch(request(path + query), environment());
    assert.equal(res.status, 308);
    assert.equal(res.headers.get('Location'), '/games/search' + query);
  }
});

test('search headers survive revalidation and stay off other games and errors', async () => {
  const refreshed = await worker.fetch(request('/games/search', { origin: app }), environment({
    assets: () => new Response(null, { status: 304 }),
  }));
  assert.equal(refreshed.headers.get('X-Robots-Tag'), null);
  assert.equal(refreshed.headers.get('Link'), '<https://chessever.com/games/search>; rel="canonical"');
  for (const [path, status, contentType] of [
    ['/games/abc12345?fen=example', 200, 'text/html'],
    ['/games/search', 404, 'text/html'],
    ['/games/search', 200, 'application/json'],
  ]) {
    const res = await worker.fetch(request(path, { origin: app }), environment({
      assets: () => new Response(null, { status, headers: { 'Content-Type': contentType } }),
    }));
    assert.equal(res.headers.get('X-Robots-Tag'), null);
    assert.equal(res.headers.get('Link'), null);
  }
});

test('every carried SitePage loads Flutter on its exact public path', async () => {
  const model = readFileSync(new URL(
    '../../lib/desktop/site_pages/site_page_model.dart', import.meta.url,
  ), 'utf8');
  const paths = [...model.matchAll(/^  \w+\('([^']+)', /gm)].map(match => match[1]);
  assert.ok(paths.includes('/premium'));
  assert.ok(paths.includes('/watch/about'));
  for (const path of [...paths, '/', '/events/chesscom', '/premium?utm_source=home', '/download/app', '/use-cases/chess-opening-training',
    '/events/chesscom/titled-tuesday', '/events/chesscom/results',
    '/events/chesscom/results?series=speed-chess-championship',
    '/events/chesscom/earnings', '/events/chesscom/thursday/results?year=all',
    '/events/chesscom/titled-tuesday/earnings?q=Nakamura',
    '/events/chesscom/editions/titled-tuesday-2026-12-01',
    '/events/chesscom/players/hikaru-nakamura', '/watch/creators/language/french?gender=women&q=Botez',
    '/events/example/games?round=round-2', '/chess-players/country/india/news?page=2',
    '/chess-players/country/uzbekistan/games',
    '/player/magnus-carlsen/1503014/overview', '/player/magnus-carlsen/1503014/games', '/news', '/news/123/old-slug',
    '/news/partners/rookreview/456/story-title',
    '/watch/group/club-open/youtube-sample-id', '/watch/tour/event-123/twitch-channel',
    '/watch/round/round-123/stream-456']) {
    for (const method of ['GET', 'HEAD']) {
      const res = await worker.fetch(request(path, { method }), environment({
        assets: input => {
          assert.equal(input.method, method);
          assert.equal(input.url, apex + '/index.html', path);
          return new Response(method === 'HEAD' ? null : 'Flutter');
        },
      }));
      assert.equal(res.status, 200, path);
      assert.equal(await res.text(), method === 'HEAD' ? '' : 'Flutter');
    }
  }
});

test('legacy links redirect with their query intact on both app hosts', async () => {
  const urls = [
    ['/pricing?interval=year&promo_code=WINTER', '/premium?interval=year&promo_code=WINTER'],
    ['/watch-live-chess?q=World+Cup', '/watch?q=World+Cup'],
    ['/watch/streamers/', '/watch/creators'],
    ['/watch/streamers/language/french?q=a&q=b', '/watch/creators/language/french?q=a&q=b'],
    ['/chess-memorial', '/memorial'],
    ['/chess-players/junior-watchlist', '/chess-players/classical-junior-prospects'],
    ['/chess-players/india-rating-leaders?list=rapid&scope=all',
      '/chess-players/country/india?list=rapid&scope=all'],
    ['/player/chess-player/12345/classical', '/player/chess-player/12345'],
    ['/player/chess-player/12345/rapid/', '/player/chess-player/12345'],
    ['/player/chess-player/12345/blitz?ref=abc', '/player/chess-player/12345?ref=abc'],
    ['/board?flip=1', '/analysis?flip=1'],
    ['/app/books/token123', '/books/token123'],
    ['/app/games/game1234?tour=slug&round=round', '/games/game1234?tour=slug&round=round'],
    ['/app/broadcast/abcdefgh', '/broadcast/event/abcdefgh'],
    ['/broadcast/chess-cup/round-one/abcdefgh/12345678?flip=1', '/games/12345678?flip=1'],
    ['/broadcast/chess-cup/round-one/abcdefgh', '/broadcast/chess-cup/abcdefgh'],
    ['/event/titled-tuesday/games?edition=2026', '/events/titled-tuesday/games?edition=2026'],
    ['/calendar/fdie-world-junior-u20-championships-2027/fide-21433',
      '/calendar/fide-world-junior-u20-championships-2027/fide-21433'],
    ['/app/news/123/old-news-slug', '/news/123/old-news-slug'],
  ];
  for (const origin of [apex, app]) {
    for (const [path, expected] of urls) {
      const res = await worker.fetch(request(path, { origin }), environment());
      assert.equal(res.status, 308, path);
      assert.equal(res.headers.get('Location'), expected, path);
    }
    const response = await worker.fetch(request('/app/calendar?k=v', { origin }), environment());
    assert.equal(response.status, 307);
    assert.equal(response.headers.get('Location'), '/calendar?k=v');
  }
});

test('Chess.com archive selectors redirect to public archive paths on both hosts', async () => {
  for (const origin of [apex, app]) {
    for (const [path, expected] of [
      ['/events/chesscom?series=titled-tuesday&view=earnings&year=all&q=Hikaru',
        '/events/chesscom/titled-tuesday/earnings?year=all&q=Hikaru'],
      ['/events/chesscom/results?series=thursday&year=2026&q=Search+Term',
        '/events/chesscom/thursday/results?q=Search+Term'],
      ['/events/chesscom/freestyle-friday?view=results',
        '/events/chesscom/freestyle-friday/results'],
    ]) {
      const response = await worker.fetch(request(path, { origin }), environment());
      assert.equal(response.status, 307, path);
      assert.equal(response.headers.get('Location'), expected, path);
    }
  }
});

test('old mounts and trailing slashes redirect within the apex origin', async () => {
  for (const [path, expected] of [
    ['/webapp?x=1', '/?x=1'],
    ['/webapp/watch/about?ref=old', '/watch/about?ref=old'],
    ['/webapp//elsewhere.example', '/elsewhere.example'],
    ['/watch/about/?ref=old', '/watch/about?ref=old'],
    ['/chess-players/country/wales/games/', '/chess-players/country/wales/games'],
    ['/collections', '/app/collections'],
    ['/miniatures', '/app/miniatures'],
  ]) {
    const response = await worker.fetch(request(path), environment());
    assert.equal(response.status, 308);
    assert.equal(response.headers.get('Location'), expected);
  }
});

test('apex canonicalization preserves functional queries and OAuth returns', async () => {
  const cases = [
    ['/about?UTM_medium=example', '/about', 308],
    ['/chess-players/country/india?list=rapid&scope=all&gclid=sample',
      '/chess-players/country/india?list=rapid&scope=all', 308],
    ['/events/titled-tuesday/home?edition=2026&tab=home',
      '/events/titled-tuesday/about?edition=2026', 307],
    ['/events/titled-tuesday/games?tour=abc&tab=about',
      '/events/titled-tuesday/about?tour=abc', 307],
    ['/events/cup/games?round=R1&tab=players', '/events/cup/player-standings?round=R1', 307],
    ['/events/cup/players?edition=2026&tab=roster', '/events/cup/players?edition=2026', 307],
    ['/events/cup/roster?edition=2026&tour=open', '/events/cup/players?edition=2026&tour=open', 307],
    ['/events/cup/roster', '/events/cup/players', 307],
    ['/events/cup/games?tab=board-prizes&round=2', '/events/cup/board-prizes?round=2', 307],
    ['/events/cup/games?tour=abc&tab=standings&combined=1', '/events/cup/standings?tour=abc&combined=1', 307],
    ['/events/cup/games?tour=abc&tab=bracket&round=2', '/events/cup/bracket?tour=abc&round=2', 307],
    ['/calendar?date=2026-12-14&utm_medium=example', '/calendar?date=2026-12-14', 308],
    ['/calendar?date=2026-12-14', '/events?filter=fide&date=2026-12-14', 308],
  ];
  for (const [path, target, status] of cases) {
    const response = await worker.fetch(request(path), environment());
    assert.equal(response.status, status);
    assert.equal(response.headers.get('Location'), target);
  }

  const res = await worker.fetch(request('/about?code=auth&gclid=sample'),
    environment({ assets: () => new Response('Flutter') }));
  assert.equal(await res.text(), 'Flutter');
});

test('dynamic broadcast redirects use the bound catalog and preserve context', async () => {
  const response = await worker.fetch(
    request('/broadcast/cup/abcdefgh/round/round-2?tab=standings&combined=1'),
    environment({
      website: input => {
        assert.equal(input.url, apex + '/api/events/resolve?slug=cup&id=abcdefgh');
        return Response.json({ path: '/events/chess-cup/games?edition=2026&tour=abcdefgh' });
      },
    }),
  );
  assert.equal(response.status, 307);
  assert.equal(response.headers.get('Location'),
    '/events/chess-cup/standings?edition=2026&tour=abcdefgh&round=round-2&combined=1');
});

test('ordinary Premium links stay in Flutter and checkout stays on the website API', async () => {
  for (const path of ['/premium', '/premium?view=plans', '/premium?interval=month',
    '/premium?interval=year', '/premium?interval=lifetime']) {
    const response = await worker.fetch(request(path), environment({assets: () => new Response('Flutter')}));
    assert.equal(await response.text(), 'Flutter', path);
  }
  for (const origin of [apex, 'https://uat.app.chessever.com', 'https://legacy-app.chessever.com']) {
    const env = environment({website: async input => {
      assert.equal(input.url, apex + '/api/stripe-checkout');
      assert.equal(input.headers.get('authorization'), 'Bearer fixture');
      assert.deepEqual(await input.json(), {interval: 'year', return_to: 'web'});
      return Response.json({url: 'https://checkout.stripe.com/c/pay/cs_test_fixture#details'});
    }});
    const res = await worker.fetch(new Request(origin + '/api/stripe-checkout', {
      method: 'POST', headers: {origin, authorization: 'Bearer fixture', 'content-type': 'application/json'},
      body: JSON.stringify({interval: 'year', return_to: 'web'}),
    }), env);
    assert.equal((await res.json()).url, 'https://checkout.stripe.com/c/pay/cs_test_fixture#details');
  }
});

test('UAT never returns a live Stripe payment URL', async () => {
  const origin = 'https://uat.app.chessever.com';
  const request = new Request(origin + '/api/stripe-checkout', {
    method: 'POST', headers: { origin, authorization: 'Bearer fixture' }, body: '{}',
  });
  const response = await worker.fetch(request, environment({
    website: () => Response.json({url: 'https://checkout.stripe.com/c/pay/cs_live_fixture'}),
  }));
  assert.equal(response.status, 502);
  assert.match((await response.json()).message, /sandbox/);
});

test('apex event API requests reach the website without a static asset lookup', async () => {
  for (const [path, method, status] of [
    ['/api/events/detail?slug=world-cup&section=about', 'GET', 200],
    ['/api/events/directory?status=current&page=0', 'GET', 503],
    ['/api/events/resolve?slug=cup&id=abcdefgh', 'HEAD', 404],
  ]) {
    const input = new Request(apex + path, { method, headers: { Origin: app, Accept: 'application/json' } });
    const output = new Response(method === 'HEAD' ? null : '{}', {
      status, headers: {
        'Access-Control-Allow-Origin': app, 'Cache-Control': 'no-store',
        'Server-Timing': 'edge-cache;desc="miss"',
      },
    });
    const response = await worker.fetch(input, environment({
      assets: () => assert.fail('Event APIs must not depend on static assets'),
      website: request => {
        assert.equal(request, input);
        return output;
      },
    }));
    assert.equal(response.status, status);
    assert.equal(response.headers.get('Access-Control-Allow-Origin'), app);
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    assert.match(response.headers.get('Server-Timing'), /^edge-cache;desc="miss", event-api;dur=\d+$/);
    assert.equal(await response.text(), method === 'HEAD' ? '' : '{}');
  }
});

test('website-only indexed pages, system files and transactions keep their original destinations', async () => {
  for (const path of [
    '/sitemap.xml', '/video-sitemap.xml', '/robots.txt', '/rss.xml',
    '/.well-known/assetlinks.json', '/_next/static/image.png',
    '/embed/video/round/round-123/stream-456', '/events/chesscom/unknown-series',
    '/events/chesscom/titled-tuesday/unknown-view', '/events/chesscom/editions/invalid_id',
    '/broadcast/name/teams', '/broadcast/name/tour1234?embed=1', '/broadcast/name/tour1234/teams',
    '/broadcast/name/tour1234/bracket.png', '/broadcast/editor', '/broadcast/signin',
    '/gift/claim?code=GIFT', '/gift/sent', '/download/macos',
    '/premium?action=checkout&interval=month', '/premium?return_to=desktop', '/account', '/api/pricing',
    '/premium?promo=WINTER', '/apps?promo_code=PARTNER&af_sub1=affiliate',
    '/api/events/resolve?slug=event&id=tour',
  ]) {
    const res = await worker.fetch(request(path), environment({
      website: input => {
        assert.equal(input.url, apex + path);
        return new Response('Website');
      },
    }));
    assert.equal(await res.text(), 'Website', path);
  }

  const notFound = await worker.fetch(request('/this-page-does-not-exist'), environment({
    website: () => new Response('The website 404', { status: 404 }),
  }));
  assert.equal(notFound.status, 404);
  assert.equal(await notFound.text(), 'The website 404');
  const post = await worker.fetch(request('/pricing', { method: 'POST' }), environment({
    website: input => {
      assert.equal(input.method, 'POST');
      return new Response(null, { status: 405 });
    },
  }));
  assert.equal(post.status, 405);
});

test('static files under Flutter route shapes reach the website, real event pages stay in Flutter', async () => {
  // tours.image links series covers such as /events/3_0_thursday.png; the
  // website serves them from public/events/ and every app loads that URL.
  const files = [];
  for (const name of ['3_0_thursday', 'freestyle_friday', 'titled_tuesday']) {
    for (const ext of ['png', 'webp', 'jpg', 'jpeg', 'gif', 'svg', 'avif', 'PNG']) {
      files.push(`/events/${name}.${ext}`);
    }
  }
  files.push(
    '/events/3_0_thursday.png?v=2', '/events/titled-tuesday/cover.webp',
    '/events/titled-tuesday/games/cover.jpg', '/events/cover.png/games',
    '/events/3_0_thursday%2Epng', '/events/3_0_thursday.png/',
    '/news/123/hero.jpg', '/games/board.gif', '/analysis/start/board.svg',
    '/collections/cover.avif', '/chess-players/x.png',
  );
  for (const path of files) {
    const url = new URL(apex + path);
    assert.equal(isApexAppPage(url), false, path);
    for (const method of ['GET', 'HEAD']) {
      const res = await worker.fetch(request(path, { method }), environment({
        website: input => {
          assert.equal(input.url, apex + path);
          return new Response(method === 'HEAD' ? null : 'image', { headers: { 'Content-Type': 'image/png' } });
        },
      }));
      assert.equal(res.status, 200, path);
      assert.equal(res.headers.get('Content-Type'), 'image/png', path);
    }
  }
  // A legacy ?tab= link must not redirect a file into an event page.
  const tab = await worker.fetch(request('/events/3_0_thursday.png?tab=home'), environment({
    website: () => new Response('image', { headers: { 'Content-Type': 'image/png' } }),
  }));
  assert.equal(tab.headers.get('Content-Type'), 'image/png');

  for (const path of [
    '/events/3-0-thursday', '/events/titled-tuesday', '/events/freestyle-friday/games',
    '/events/world-cup-2026/about', '/events/st.-louis-rapid-blitz', '/events/v1.2-open/players',
    '/events/example/results', '/events/example/schedule', '/events/example/news',
    '/events/chesscom/titled-tuesday', '/events/png', '/events/my.pngs-cup',
  ]) {
    assert.equal(isApexAppPage(new URL(apex + path)), true, path);
  }
});

test('namespaced game IDs and previously leaked routes open Flutter on apex', async () => {
  for (const path of [
    '/games/chess.com%3A189867634532',
    '/games/chess.com:189867634532',
    '/games/chess.com%3A189867634532?ply=12&flip=1',
    '/games/fide:12345',
    '/analysis/standard/rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR_b_KQkq_-_0_1',
    '/player/1503014',
    '/player/1503014/games',
    '/player/magnus-carlsen/1503014/games?color=black&eco=C65&time=classical&page=2',
    '/player/magnus-carlsen/550e8400-e29b-41d4-a716-446655440000/overview',
    '/broadcast/chess.com-titled-tuesday/abc12345',
    '/broadcast/name/tour1234?view=live&board=1',
    '/broadcast/AbCdEf12',
    '/calendar/world-open-2026/fide-21440',
    '/news/123',
    '/news/partners/rookreview/456',
    '/discovery',
    '/explorer',
    '/positions?fen=rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR%20b%20KQkq%20-%200%201',
    '/openings/C65',
    '/search',
    '/botvinnik',
    '/app/my-prep',
    '/app/my-prep?tab=profiles',
    '/app/my-prep/profile-1',
    '/my-prep/profile-1',
    '/app/miniatures',
    '/app/miniatures/games',
    '/app/profile',
    '/app/events',
    '/app/events/past',
    '/app/favorites/events',
    '/app/countrymen/rankings',
    '/app/players/1503014/games',
    '/players/13402935-vasif-durarbayli?tab=games&source=lichess-2',
    '/players/saved',
    '/app/library/database',
    '/app/databases/folder-1',
    '/app/folders/folder-1',
    '/app/collection-authors/account:0123456789abcdef0123456789abcdef',
    '/app/collection-authors/account%3A0123456789abcdef0123456789abcdef',
    '/smart-events/super-gm',
    '/app/smart-events/classical',
    '/watch/round/round-123/stream-456?view=website',
    '/watch/creators?view=website',
  ]) {
    const res = await worker.fetch(request(path), environment({
      assets: input => {
        assert.equal(input.url, apex + '/index.html', path);
        return new Response('Flutter');
      },
      // Legacy broadcast/calendar resolve misses must fall through to Flutter, not the old site.
      website: input => {
        assert.match(input.url, /\/api\/events\/resolve\?/, `unexpected website hit for ${path}: ${input.url}`);
        return new Response(null, { status: 404 });
      },
    }));
    assert.equal(res.status, 200, path);
    assert.equal(await res.text(), 'Flutter', path);
  }
});

test('legacy game, player, broadcast, likes, profile, and legal aliases redirect cleanly on apex', async () => {
  for (const [path, expected, expectedStatus] of [
    ['/app/games/chess.com%3A189867634532', '/games/chess.com%3A189867634532', 308],
    ['/broadcast/name/tour1234?game=chess.com:189867634532&flip=1', '/games/chess.com%3A189867634532?flip=1', 307],
    ['/player/magnus-carlsen/1503014/streaming', '/player/magnus-carlsen/1503014', 308],
    ['/player/magnus-carlsen/1503014-2', '/player/magnus-carlsen/1503014', 308],
    ['/player/magnus-carlsen/1503014-2/games', '/player/magnus-carlsen/1503014/games', 308],
    ['/app/calendar?date=2026-12-14', '/calendar?date=2026-12-14', 307],
    ['/likes', '/app/likes', 308],
    ['/likes/week?view=players', '/app/likes/week?view=players', 308],
    ['/app', '/mobile', 302],
    ['/gtc', '/privacy-policy', 308],
    ['/profile', '/app/profile', 307],
    ['/prep', '/players', 308],
    ['/prepare', '/players', 308],
    ['/app/prepare', '/players', 308],
    ['/app/versus', '/app/head-to-head', 308],
    ['/app/versus/countries', '/app/head-to-head', 308],
    ['/app/head-to-head/countries', '/app/head-to-head', 308],
  ]) {
    const res = await worker.fetch(request(path), environment());
    assert.equal(res.status, expectedStatus, path);
    assert.equal(res.headers.get('Location'), expected, path);
  }
});

test('interactive human browsers skip the intermediary SSR preview while crawlers still receive full SSR', async () => {
  const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const humanUAs = [
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:136.0) Gecko/20100101 Firefox/136.0',
  ];
  const crawlerUAs = [
    'Mozilla/5.0 (Linux; Android 6.0.1; Nexus 5X Build/MMB29P) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Chrome-Lighthouse',
    'Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)',
    'Twitterbot/1.0',
    'curl/8.7.1',
  ];
  for (const ua of humanUAs) {
    assert.equal(isCrawlerRequest(new Request(apex + '/', { headers: { 'User-Agent': ua } })), false, ua);
  }
  for (const ua of crawlerUAs) {
    assert.equal(isCrawlerRequest(new Request(apex + '/', { headers: { 'User-Agent': ua } })), true, ua);
  }

  // Human browser on Home: zero upstream RANKINGS_SITE calls, no intermediary
  // SSR preview or ssr.css, keeps Home <head> metadata and canonical Link.
  const humanHome = await worker.fetch(
    new Request(apex + '/', { headers: { 'User-Agent': humanUAs[0], Accept: 'text/html' } }),
    environment({
      assets: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }),
      website: () => assert.fail('Human browser on Home must not wait on RANKINGS_SITE'),
    }),
  );
  assert.equal(humanHome.status, 200);
  assert.equal(humanHome.headers.get('Link'), '<https://chessever.com/>; rel="canonical"');
  assert.equal(humanHome.headers.get('Vary'), 'User-Agent');
  assert.equal(humanHome.headers.get('Content-Encoding'), null);
  const humanHtml = await humanHome.text();
  assert.match(humanHtml, /<title>Live Chess, Tournaments &amp; Results \| ChessEver<\/title>/);
  assert.match(humanHtml, /<div id="public-page-preview"><\/div>/);
  assert.doesNotMatch(humanHtml, /ssr\.css|<div id="public-page-preview">[^<]*<main>/);

  // A failed game metadata read leaves a clean Flutter shell.
  const humanGame = await worker.fetch(
    new Request(apex + '/games/chess.com%3A189867634532', { headers: { 'User-Agent': humanUAs[0], Accept: 'text/html' } }),
    environment({
      assets: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }),
      website: () => new Response(null, { status: 503 }),
    }),
  );
  assert.equal(humanGame.status, 200);
  assert.equal(humanGame.headers.get('Link'), '<https://chessever.com/games/chess.com%3A189867634532>; rel="canonical"');
  assert.equal(humanGame.headers.get('Vary'), 'User-Agent');
  assert.equal(await humanGame.text(), shell);

  // Crawler on Home: receives full SSR preview + ssr.css + event cards.
  const botHome = await worker.fetch(
    new Request(apex + '/', { headers: { 'User-Agent': crawlerUAs[0], Accept: 'text/html' } }),
    environment({
      assets: () => new Response(shell, { headers: { 'Content-Type': 'text/html' } }),
      website: () => Response.json({ groups: [{ title: 'Live', cards: [{ title: 'World Cup', slug: 'world-cup', state: 'live' }] }] }),
    }),
  );
  assert.equal(botHome.status, 200);
  assert.equal(botHome.headers.get('Vary'), 'User-Agent');
  const botHtml = await botHome.text();
  assert.match(botHtml, /<link rel="stylesheet" href="ssr\.css"><main>/);
  assert.match(botHtml, /<h1>Live Chess, Tournaments &amp; Results<\/h1>/);
  assert.match(botHtml, /href="events\/world-cup">World Cup/);
});

test('Premium checkout preserves the signed request and regional pricing cookie', async () => {
  const url = apex + '/api/stripe-checkout';
  const body = JSON.stringify({ interval: 'year', return_to: 'web', currency: 'usd' });
  const res = await worker.fetch(new Request(url, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer example',
      cookie: 'region=example',
    },
    body,
  }), environment({
    website: async input => {
      assert.equal(input.url, url);
      assert.equal(input.method, 'POST');
      assert.equal(input.headers.get('authorization'), 'Bearer example');
      assert.equal(input.headers.get('cookie'), 'region=example');
      assert.equal(await input.text(), body);
      return new Response('checkout');
    },
  }));
  assert.equal(await res.text(), 'checkout');
});

test('the normal app deploy leaves apex takeover disabled', async () => {
  const assets = () => assert.fail('Unexpected asset request');
  const response = await worker.fetch(request('/watch'), environment({ assets, cutover: false }));
  assert.equal(response.status, 404);
  const checkout = await worker.fetch(request('/premium?action=checkout', {
    origin: app,
  }), environment({ assets, cutover: false }));
  assert.equal(checkout.status, 307);
  assert.equal(checkout.headers.get('Location'), apex + '/premium?action=checkout');
});

test('Lifetime inventory uses the website service on all web hosts', async () => {
  for (const origin of [apex, 'https://uat.app.chessever.com', 'https://legacy-app.chessever.com']) {
    const env = environment({ website: async input => {
      assert.equal(input.url, apex + '/api/lifetime-seats');
      return Response.json({ total: 100, remaining: 63 });
    }});
    const response = await worker.fetch(request('/api/lifetime-seats', { origin }), env);
    assert.deepEqual(await response.json(), { total: 100, remaining: 63 });
  }
});

test('apex pricing, lifetime inventory and checkout bypass static asset lookups', async () => {
  const assets = () => assert.fail('Unexpected asset request');
  for (const path of ['/api/pricing', '/api/lifetime-seats']) {
    const response = await worker.fetch(request(path), environment({
      assets,
      website: input => {
        assert.equal(input.url, apex + path);
        return Response.json({ ok: true });
      },
    }));
    assert.deepEqual(await response.json(), { ok: true }, path);
  }
  const checkout = await worker.fetch(request('/api/stripe-checkout', {
    method: 'POST',
    headers: { authorization: 'Bearer example', 'content-type': 'application/json' },
    body: JSON.stringify({ interval: 'year' }),
  }), environment({
    assets,
    website: input => {
      assert.equal(input.url, apex + '/api/stripe-checkout');
      assert.equal(input.method, 'POST');
      return Response.json({ url: 'https://checkout.stripe.com/c/pay/example' });
    },
  }));
  assert.deepEqual(await checkout.json(), { url: 'https://checkout.stripe.com/c/pay/example' });
});

test('Settings answers at the phone link and older Settings links redirect to it', async () => {
  for (const origin of [apex, app]) {
    for (const [alias, target] of [
      ['/broadcast/settings', '/app/settings'],
      ['/broadcast/settings?section=board', '/app/settings/board'],
      ['/broadcast/settings/', '/app/settings'],
      ['/settings', '/app/settings'],
      ['/settings?section=board&x=1', '/app/settings/board?x=1'],
    ]) {
      const res = await worker.fetch(request(alias, { origin }), environment());
      assert.equal(res.status, 308, alias);
      assert.equal(res.headers.get('Location'), target, alias);
    }
  }
  for (const path of ['/app/settings', '/app/settings/board', '/app/settings/engine']) {
    assert.ok(isApexAppPage(new URL(apex + path)), path);
  }
  assert.equal(isApexAppPage(new URL(apex + '/app/settings/unknown')), false);
});

test('every Auxiliary News address leads to the news in one permanent redirect', async () => {
  for (const path of ['/auxnews', '/auxnews/618/2026-uk-open-round-12-results?utm_source=x', '/app/auxnews/618']) {
    const response = publicRedirect(new Request(apex + path), new URL(apex + path), { apex: true });
    assert.equal(response.status, 308, path);
    assert.equal(new URL(response.headers.get('Location'), apex).href, apex + '/news', path);
  }
});

test('dedicated standings addresses never redirect to the Players page', async () => {
  for (const section of ['standings', 'player-standings', 'players-standings']) {
    const path = '/events/cup/' + section + '?edition=2025&tour=Open&round=R2';
    for (const method of ['GET', 'HEAD']) {
      for (const origin of [apex, app]) {
        assert.equal(publicRedirect(request(path, { origin, method }), new URL(path, origin),
          { apex: origin === apex }), null, path);
      }
    }
  }
});

test('legacy country lists reach their current view in one permanent redirect', async () => {
  const cases = [
    ['/chess-players/country/india?list=rapid-India', '/chess-players/country/india?list=rapid'],
    ['/chess-players/country/australia?list=blitz-Australia', '/chess-players/country/australia?list=blitz'],
    ['/chess-players/country/united-states/?list=rapid-United+States&scope=all',
      '/chess-players/country/united-states?list=rapid&scope=all'],
    ['/chess-players/country/india?list=classical-India', '/chess-players/country/india'],
  ];
  for (const origin of [apex, app]) {
    for (const method of ['GET', 'HEAD']) {
      for (const [from, to] of cases) {
        const response = await worker.fetch(request(from, { origin, method }), environment());
        assert.equal(response.status, 308, from);
        assert.equal(response.headers.get('Location'), to, from);
        assert.equal(publicRedirect(request(to, { origin, method }), new URL(to, origin), { apex: origin === apex }), null);
      }
    }
  }
  for (const path of ['/chess-players/country/india?list=rapid-Australia',
    '/chess-players/country/india/news?list=rapid-India']) {
    assert.equal(publicRedirect(request(path), new URL(path, apex), { apex: true }), null);
  }
});

test('sitemap resolves canonical locations, filters excluded pages and preserves upstream records across chunks', async () => {
  const paths = ['/events/cup/roster?tour=Open', '/events/cup/players?tour=Open',
    '/events/cup/games?tab=standings&amp;edition=2026&amp;tour=Open', '/events/cup/player-standings',
    '/events/fide-world-championship-2026', '/player/name/123/overview', '/player/name/123',
    '/watch/group/cup/youtube-123', '/app/miniatures', '/app/profile', '/databases', '/folders/private',
    '/app/library', '/players/saved', '/app/my-space/prep', '/events/cup?code=private',
    '/app/settings', '/r/abcd1234', '/analysis?fen=private', '/calendar', '/home', '/webapp/news',
    '/chess-players/country/india?list=rapid-India', '/app/openings/B90', '/pricing', '/events/cup/'];
  const xml = '<?xml version="1.0"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' +
    '<url>\n<loc>' + apex + '/news/456/élève</loc><lastmod>2026-12-24</lastmod></url>' +
    paths.map(path => '<url><loc>' + apex + path + '</loc></url>').join('') +
    '<url><loc>https://invalid.example/news</loc></url></urlset>';
  const bytes = new TextEncoder().encode(xml);
  const env = environment({ website: input => {
    assert.equal(input.headers.get('If-None-Match'), null);
    let at = 0;
    return new Response(new ReadableStream({ pull(controller) {
      if (at === bytes.length) controller.close();
      else controller.enqueue(bytes.slice(at, ++at));
    } }), { headers: { 'Content-Type': 'application/xml', ETag: 'old', 'Content-Length': String(bytes.length) } });
  } });
  const result = await worker.fetch(new Request(apex + '/sitemap.xml', { headers: { 'If-None-Match': 'old' } }), env);
  for (const key of ['ETag', 'Content-Length']) assert.equal(result.headers.get(key), null);
  const body = await result.text();
  assert.match(body, /<lastmod>2026-12-24<\/lastmod>/);
  assert.doesNotMatch(body, /private|invalid\.example|rapid-India|miniatures|\/roster|\/overview|\/webapp/);
  const urls = [...body.matchAll(/<loc>([^<]+)<\/loc>/g)].map(m => m[1].replaceAll('&amp;', '&'));
  const entries = new Set(urls);
  assert.equal(entries.size, urls.length);
  for (const path of ['/', '/?tab=current', '/events', '/events/cup', '/events/cup/players?tour=Open',
    '/events/cup/standings?edition=2026&tour=Open', '/events/cup/player-standings',
    '/events/fide-world-championship-match-2026', '/player/name/123', '/news/456/%C3%A9l%C3%A8ve',
    '/chess-players/country/india?list=rapid', '/watch/group/cup/youtube-123', '/players',
    '/search', '/play', '/app/collections', '/databases/twic', '/download/app', '/openings/B90',
    '/smart-events/gm', '/countrymen/rankings', '/app/likes/week', '/app/reports/brilliant']) {
    assert.ok(entries.has(apex + path), path);
  }
  assert.equal(urls.filter(url => url.startsWith(apex + '/openings/')).length, 500);
  for (const path of ['/app/profile', '/databases', '/players/saved', '/app/library', '/app/settings', '/calendar', '/home']) {
    assert.ok(!entries.has(apex + path), path);
  }
  for (const href of entries) {
    const url = new URL(href);
    assert.equal(url.origin, apex);
    assert.equal(publicRedirect(new Request(url), url, { apex: true }), null, href);
    const probe = await worker.fetch(new Request(url, { method: 'HEAD' }), environment({
      assets: () => new Response(null, { headers: { 'Content-Type': 'text/html' } }),
    }));
    assert.equal(probe.status, 200, href);
    assert.equal(probe.headers.get('X-Robots-Tag'), null, href);
    assert.equal(probe.headers.get('Link'), '<' + href + '>; rel="canonical"', href);
  }
});

test('the sitemap lists the opening guides instead of the plain ECO addresses and the old explorer', async () => {
  const env = environment({
    website: () => new Response('<urlset><url><loc>' + apex + '/news/456/name</loc></url><url><loc>' + apex +
      '/openings/B90</loc></url></urlset>', { headers: { 'Content-Type': 'application/xml' } }),
    assets: input => new URL(input.url).pathname === '/_book/sitemap.xml'
      ? new Response('<urlset xmlns="x"><url><loc>' + apex + '/openings/sicilian-defense</loc></url></urlset>')
      : new Response(null, { status: 404 }),
  });
  env.OPENINGS_ENABLED = '1';
  const body = await (await worker.fetch(new Request(apex + '/sitemap.xml'), env)).text();
  const urls = [...body.matchAll(/<loc>([^<]+)<\/loc>/g)].map(m => m[1]);
  assert.deepEqual(urls.filter(url => /opening|explorer/.test(url)), [
    apex + '/use-cases/chess-opening-training', apex + '/openings/sicilian-defense']);
  assert.ok(urls.includes(apex + '/news/456/name'));
  assert.ok(urls.includes(apex + '/players'));
});

test('robots keeps content and crawler policies, permits only the download landing and advertises each feed once', async () => {
  const policy = 'User-Agent: *\nContent-Signal: search=yes,ai-train=no\nDisallow: /download/\nDisallow: /api/\n\n' +
    'User-Agent: Googlebot\nDisallow: /download/\n\nUser-Agent: GPTBot\nDisallow: /\n\nSitemap: ' + apex + '/sitemap.xml\n';
  const env = environment({ website: () => new Response(policy, { headers: { ETag: 'abc' } }) });
  const response = await worker.fetch(request('/robots.txt'), env);
  const text = await response.text();
  assert.equal(response.headers.get('ETag'), null);
  assert.equal(text.match(/Allow: \/download\/app\$/g).length, 2);
  assert.match(text, /Content-Signal: search=yes,ai-train=no/);
  assert.match(text, /Disallow: \/api\//);
  assert.match(text, /User-Agent: GPTBot\nDisallow: \/\n\n/);
  for (const file of ['sitemap.xml', 'video-sitemap.xml']) {
    assert.equal(text.split('Sitemap: ' + apex + '/' + file).length, 2);
  }
  const head = await worker.fetch(request('/robots.txt', { method: 'HEAD' }), env);
  assert.equal(await head.text(), '');
  assert.equal(head.headers.get('ETag'), null);
});

test('the video sitemap only lists unique public playback destinations', async () => {
  const rows = ['/watch/tour/abc/youtube-123', '/watch/tour/abc/youtube-123?utm_source=x', '/app/library', '/watch', '/app/miniatures'];
  const env = environment({ website: () => new Response('<urlset>' + rows.map(path =>
    '<url><loc>' + apex + path + '</loc><video:video/></url>').join('') + '</urlset>', { headers: { 'Content-Type': 'text/xml' } }) });
  assert.equal(await (await worker.fetch(request('/video-sitemap.xml'), env)).text(),
    '<urlset><url><loc>' + apex + rows[0] + '</loc><video:video/></url></urlset>');
});

// Gamebase stops no count, so a visitor with a filter must not start many.
function openingReads({ limiter = async () => ({ success: true }) } = {}) {
  const upstream = [];
  const env = {
    SUPABASE_URL: 'https://guest.invalid', SUPABASE_ANON_KEY: 'public',
    ASSETS: { fetch: async () => new Response('<h1>Guide</h1>') },
    BOOK_CACHE: { store: new Map(), match(key) { return this.store.get(key.url)?.clone(); }, async put(key, value) { this.store.set(key.url, value); } },
    OPENINGS_FILTER_LIMITER: { limit: limiter },
    BOOK_FETCH: (url, options) => new Promise((resolve, reject) => upstream.push({ url, headers: options.headers, body: JSON.parse(options.body), reject,
      answer: status => resolve(status === 'nonsense' ? new Response('<html>') : status ? new Response(null, { status, headers: { 'Retry-After': '30' } }) : Response.json({ data: url.includes('aggregates') ? { moves: [] } : [] })) })),
  };
  const ask = (query, ip = '1', kind = 'moves') => openings(new Request('https://chessever.com/openings/api/' + kind + '?' + query, { headers: { 'CF-Connecting-IP': ip } }),
    env, { waitUntil: job => { job.catch(() => {}); } });
  return { upstream, env, ask };
}
const settled = () => new Promise(resolve => setTimeout(resolve, 5));

test('fifty visitors on one opening position are one Gamebase read', async () => {
  for (const [i, query] of ['line=a2a3', 'line=a2a3&minRating=2200'].entries()) {
    const { upstream, ask } = openingReads();
    const asked = Array.from({ length: 50 }, (_, ip) => ask(query, String(ip)));
    await settled();
    assert.equal(upstream.length, 1, query);
    assert.equal(upstream[0].headers['x-chessever-source'], 'openings');
    assert.equal(upstream[0].body.prewarmGames, false);
    upstream[0].answer();
    for (const response of await Promise.all(asked)) assert.deepEqual((await response.json()).rows, []);
    assert.equal((await ask(query)).status, 200);
    assert.equal(upstream.length, 1, 'kept: ' + i);
  }
});

test('filtered opening reads run two at a time and no more than the limit for a visitor', async () => {
  let minute = 0;
  const { upstream, ask } = openingReads({ limiter: async () => ({ success: ++minute <= 6 }) });
  const line = i => 'line=b2b3.' + 'abcdefgh'[i % 8] + '7' + 'abcdefgh'[i % 8] + (i < 8 ? '6' : '5') + '&yearFrom=2020';
  const first = [ask(line(0)), ask(line(1))];
  await settled();
  // Both places are taken, whoever asks. Other reads are not concerned.
  assert.equal((await ask(line(2), '2')).status, 429);
  assert.equal(upstream.length, 2);
  // Nor are the lists of strong players, whose rating the Worker sets.
  const plain = [ask('line=b2b3'), ...['top', 'recent', 'avgElo'].map(sort => ask('line=b2b3&sort=' + sort, '2', 'games'))];
  await settled();
  assert.equal(upstream.length, 6);
  upstream.forEach(read => read.answer());
  assert.deepEqual((await Promise.all([...first, ...plain])).map(r => r.status), Array(6).fill(200));
  const statuses = [];
  for (let i = 2; i < 10; i++) {
    const response = ask(line(i));
    await settled();
    upstream.at(-1).answer();
    statuses.push((await response).status);
  }
  assert.deepEqual(statuses, [200, 200, 200, 200, 429, 429, 429, 429]);
});

test('a filtered opening read keeps its place until Gamebase has answered', async () => {
  let time = 0;
  const read = createGuard(() => time);
  const asked = [];
  const ask = key => read(key, { filtered: true, admit: async () => true, keep: () => {} },
    () => new Promise((resolve, reject) => asked.push({ resolve, reject })));
  const timeout = new DOMException('late', 'TimeoutError');
  const lost = [ask('a'), ask('b')];
  await settled();
  asked[0].reject(timeout);
  asked[1].reject(Object.assign(Error(), { code: 504 }));
  for (const answer of lost) await assert.rejects(answer);
  // The Worker gave up, Gamebase did not.
  await assert.rejects(ask('c'), { code: 429 });
  await assert.rejects(ask('a'), timeout);
  time = 179000;
  await assert.rejects(ask('a'), { code: 429 });
  time = 180000;
  const next = ask('a');
  await settled();
  asked[2].reject(Object.assign(Error(), { code: 500 }));
  await assert.rejects(next);
  // A failed question is not asked again for a minute, others are.
  time += 59000;
  await assert.rejects(ask('a'), { code: 500 });
  assert.equal(asked.length, 3);
  // Gamebase has given up a count itself and says when to come back.
  const busy = [ask('d'), ask('e')];
  await settled();
  asked.slice(3).forEach(({ reject }) => reject(Object.assign(Error(), { code: 503, retry: '30' })));
  for (const answer of busy) await assert.rejects(answer, { code: 503 });
  const other = [ask('f'), ask('g')];
  await settled();
  asked.slice(5).forEach(({ resolve }) => resolve(1));
  assert.deepEqual(await Promise.all(other), [1, 1]);
  time += 29000;
  await assert.rejects(ask('d'), { code: 503 });
  time += 1000;
  const again = ask('d');
  await settled();
  asked[7].resolve(2);
  assert.equal(await again, 2);
});

test('a count that Gamebase gave up says when to ask again', async () => {
  const { upstream, ask } = openingReads();
  const asked = ask('line=h2h3&yearFrom=2020');
  await settled();
  upstream[0].answer(503);
  const response = await asked;
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('Retry-After'), '30');
});

test('an unreadable answer frees its place, and an unfiltered failure passes quickly', async () => {
  const { upstream, ask } = openingReads();
  const lost = ['a2a4', 'c2c4'].map(move => ask('line=' + move + '&yearFrom=2020'));
  await settled();
  upstream.forEach(read => read.answer('nonsense'));
  for (const answer of lost) assert.equal((await answer).status, 503);
  const next = ask('line=f2f4&yearFrom=2020');
  await settled();
  assert.equal(upstream.length, 3);
  upstream[2].answer();
  assert.equal((await next).status, 200);

  let time = 0;
  let calls = 0;
  const read = createGuard(() => time);
  const plain = () => read('p', { filtered: false, keep: () => {} }, async () => { calls++; throw Error('down'); });
  await assert.rejects(plain());
  time = 4999;
  await assert.rejects(plain());
  assert.equal(calls, 1);
  time = 5000;
  await assert.rejects(plain());
  assert.equal(calls, 2);
});

test('a broken filter limit closes only the filtered opening reads', async () => {
  const { upstream, env, ask } = openingReads({ limiter: async () => { throw Error('down'); } });
  assert.equal((await ask('minRating=2000')).status, 503);
  const plain = ask('');
  await settled();
  upstream[0].answer();
  assert.equal((await plain).status, 200);
  assert.equal((await openings(new Request('https://chessever.com/openings/B90'), env, {})).status, 200);
});

test('counts with a filter leave out the moves while Gamebase has them ready', () => {
  const line = 'g1f3.g8f6.f3g1.f6g8.'.repeat(5).split('.').filter(Boolean);
  const sent = (plies, query = '', kind = 'moves') => {
    const body = requestFor(kind, new URLSearchParams('line=' + line.slice(0, plies).join('.') + query));
    const asked = question(kind, body);
    assert.deepEqual({ ...asked, moves: body.moves }, body);
    return asked.moves.length;
  };
  for (const filter of ['&yearFrom=2020', '&minRating=2200', '&minRating=2200&timeControl=RAPID']) {
    assert.deepEqual([sent(4, filter), sent(19, filter), sent(20, filter)], [0, 0, 20], filter);
  }
  assert.deepEqual([sent(4), sent(20), sent(4, '&timeControl=RAPID'), sent(4, '&yearFrom=2020', 'games')], [4, 20, 4, 4]);
});
