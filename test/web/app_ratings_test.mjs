// Run: node --test test/web/app_ratings_test.mjs
import assert from 'node:assert/strict';
import test from 'node:test';
import { appRatings } from '../../web_worker/app_ratings.js';
import worker from '../../web_worker/index.js';

const endpoint = 'https://app.chessever.com/_rankings/app-ratings';
const request = (method = 'GET') => new Request(endpoint + '?ignored=1', {
  method, headers: { Cookie: 'test=1', Authorization: 'Bearer test' },
});
const ios = (averageUserRating = 4.92, userRatingCount = 3, trackId = 6752567269) =>
  Response.json({ results: [{ averageUserRating, userRatingCount, trackId }] });
const play = (ratingValue = '4.75', ratingCount = '12', id = 'com.chessEver.app') =>
  new Response('<script type="application/ld+json">bad</script>' +
    '<script type="application/ld+json" nonce="abc">' + JSON.stringify({
      '@type': 'SoftwareApplication',
      url: 'https://play.google.com/store/apps/details?id=' + id,
      aggregateRating: { ratingValue, ratingCount },
    }).replace('id=', 'id\\u003d') + '</script>');

function fixture(t) {
  const cache = new Map();
  const tasks = [];
  const calls = [];
  let time = Date.now();
  t.mock.method(Date, 'now', () => time);
  const original = globalThis.caches;
  globalThis.caches = { default: {
    match: async key => cache.get(key.url)?.clone(),
    put: async (key, value) => cache.set(key.url, value),
  } };
  t.after(() => { globalThis.caches = original; });
  const stores = { apple: ios, google: play, listing: () => new Response('', {status: 503}) };
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    calls.push({url, init});
    if (url.startsWith('https://apps.apple.com/')) return stores.listing();
    return url.startsWith('https://itunes.apple.com/') ? stores.apple() : stores.google();
  });
  const read = async () => {
    const res = await appRatings(request(), { waitUntil: task => tasks.push(task) });
    await Promise.all(tasks.splice(0));
    return res.json();
  };
  return { stores, calls, read, advance: seconds => { time += seconds * 1000; } };
}

test('only fixed US listings supply the public aggregate, with no credentials forwarded', async t => {
  const { calls } = fixture(t);
  const res = await appRatings(request());
  assert.deepEqual(await res.json(), { ios: 4.9, android: 4.8, iosCount: 3, androidCount: 12 });
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=900');
  assert.deepEqual(calls.map(c => c.url).sort(), [
    'https://itunes.apple.com/lookup?id=6752567269&country=us',
    'https://play.google.com/store/apps/details?id=com.chessEver.app&hl=en_US&gl=US',
  ]);
  for (const {init} of calls) {
    assert.equal(init.redirect, 'manual');
    assert.deepEqual(Object.keys(init.headers), ['Accept']);
    assert.ok(init.signal instanceof AbortSignal);
  }
  assert.equal((await appRatings(request('HEAD'))).body, null);
  assert.equal((await appRatings(request('POST'))).status, 405);
  assert.equal(calls.length, 2);
});

test('serves both mounts without a call to the website', async t => {
  const { calls } = fixture(t);
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const response = await worker.fetch(new Request(base + '/_rankings/app-ratings'), {});
    assert.deepEqual(await response.json(), { ios: 4.9, android: 4.8, iosCount: 3, androidCount: 12 });
  }
  assert.equal(calls.length, 4);
});

test('invalid, unrelated or unrated listings never produce stars', async t => {
  const { stores, read, advance } = fixture(t);
  for (const [apple, google] of [
    [() => ios(5, 0), () => play('4', '0')],
    [() => ios(5.1), () => play('-1')],
    [() => ios(4, 15, 1234), () => play('5', '9', 'other')],
    [() => new Response('invalid'), () => new Response('5 stars')],
    [() => new Response('', { status: 429 }), () => { throw new Error('timeout'); }],
  ]) {
    stores.apple = apple;
    stores.google = google;
    assert.deepEqual(await read(), { ios: null, android: null, iosCount: null, androidCount: null });
    advance(900);
  }
});

const listing = (id = '6752567269', name = 'ChessEver: Follow Live Chess', count = 56) =>
  new Response('<link rel="canonical" href="https://apps.apple.com/us/app/chessever-follow-live-chess/id' + id + '">' +
    '<script type="application/ld+json">{"@type":"Organization"}</script>' +
    '<script type="application/ld+json">' + JSON.stringify({
      '@type': 'SoftwareApplication', name, aggregateRating: { ratingValue: 4.96, reviewCount: count },
    }) + '</script>');

test('an unavailable Apple lookup falls back to the official US listing and caches it', async t => {
  const { stores, calls, read } = fixture(t);
  stores.apple = () => { throw new Error('timeout'); };
  stores.listing = listing;
  assert.deepEqual(await read(), { ios: 5, android: 4.8, iosCount: 56, androidCount: 12 });
  assert.deepEqual(await read(), { ios: 5, android: 4.8, iosCount: 56, androidCount: 12 });
  assert.equal(calls.length, 3);
  const fallback = calls.find(c => c.url.startsWith('https://apps.apple.com/'));
  assert.equal(fallback.url, 'https://apps.apple.com/us/app/chessever-follow-live-chess/id6752567269');
  assert.equal(fallback.init.redirect, 'manual');
  assert.deepEqual(fallback.init.headers, { Accept: 'text/html' });
});

test('Apple fallback rejects wrong app IDs, unrelated software and zero reviews', async t => {
  const { stores, read, advance } = fixture(t);
  stores.apple = () => new Response('', {status: 429});
  for (const source of [() => listing('1234'), () => listing(undefined, 'Other'), () => listing(undefined, undefined, 0)]) {
    stores.listing = source;
    assert.deepEqual(await read(), { ios: null, android: 4.8, iosCount: null, androidCount: 12 });
    advance(900);
  }
});

test('a cold partial failure retries only the missing store after 15 minutes', async t => {
  const { stores, calls, read, advance } = fixture(t);
  stores.apple = () => new Response('', {status: 503});
  assert.deepEqual(await read(), { ios: null, android: 4.8, iosCount: null, androidCount: 12 });
  stores.apple = () => ios(4.964);
  advance(899);
  assert.deepEqual(await read(), { ios: null, android: 4.8, iosCount: null, androidCount: 12 });
  advance(1);
  assert.deepEqual(await read(), { ios: 5, android: 4.8, iosCount: 3, androidCount: 12 });
  assert.equal(calls.length, 4);
});

test('refreshes in the background daily and drops an unavailable score at 72 hours', async t => {
  const { stores, calls, read, advance } = fixture(t);
  const day = 86400;
  assert.deepEqual(await read(), { ios: 4.9, android: 4.8, iosCount: 3, androidCount: 12 });
  stores.apple = () => ios(4.67);
  stores.google = () => new Response('unavailable');
  advance(day - 1);
  assert.deepEqual(await read(), { ios: 4.9, android: 4.8, iosCount: 3, androidCount: 12 });
  assert.equal(calls.length, 2);
  advance(1);
  assert.deepEqual(await read(), { ios: 4.9, android: 4.8, iosCount: 3, androidCount: 12 });
  assert.deepEqual(await read(), { ios: 4.7, android: 4.8, iosCount: 3, androidCount: 12 });
  assert.equal(calls.length, 4);
  advance(day * 2 - 1);
  assert.deepEqual(await read(), { ios: 4.7, android: 4.8, iosCount: 3, androidCount: 12 });
  advance(1);
  assert.deepEqual(await read(), { ios: 4.7, android: null, iosCount: 3, androidCount: null });
});
