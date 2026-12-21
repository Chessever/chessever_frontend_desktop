// Run: node --test web_worker/apex_fallbacks.test.mjs
// The apex Worker answers an Events API failure as retryable JSON (never
// Cloudflare's 1101 page) and sends the bare /use-cases to a guide.
import assert from 'node:assert/strict';
import test from 'node:test';
import worker from './index.js';

const DETAIL = 'https://chessever.com/api/events/detail?slug=some-open-2026';
const ctx = { waitUntil() {} };

function apexEnv(siteFetch) {
  return {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response('missing', { status: 404 }) },
    RANKINGS_SITE: { fetch: siteFetch },
  };
}

// The edge cache is empty in Node, so every read is a cold miss.
test('a cold Events API read that throws answers a retryable JSON 503', async () => {
  const env = apexEnv(() => Promise.reject(new Error('The operation was aborted due to timeout')));
  const originalError = console.error;
  console.error = () => {};
  let response;
  try {
    response = await worker.fetch(new Request(DETAIL), env, ctx);
  } finally {
    console.error = originalError;
  }
  assert.equal(response.status, 503);
  assert.equal(response.headers.get('Retry-After'), '2');
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.match(response.headers.get('Content-Type'), /application\/json/);
  assert.deepEqual(await response.json(),
    { error: 'Events are temporarily unavailable', retryable: true });
});

test('a working Events API read is relayed unchanged', async () => {
  const env = apexEnv(() => Response.json({ ok: 1 }, {
    headers: { 'X-ChessEver-Event-Edge-TTL': '600' },
  }));
  const response = await worker.fetch(new Request(DETAIL), env, ctx);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: 1 });
  assert.match(response.headers.get('Server-Timing'), /event-api;dur=/);
});

test('the bare /use-cases moves to the game analysis guide', async () => {
  const env = apexEnv(() => { throw new Error('must not reach the website'); });
  for (const path of ['/use-cases', '/use-cases/']) {
    const response = await worker.fetch(new Request(`https://chessever.com${path}?ref=x`, {
      headers: { Accept: 'text/html' },
    }), env, ctx);
    assert.equal(response.status, 301, path);
    assert.equal(response.headers.get('Location'), '/use-cases/game-analysis?ref=x');
  }
});

test('the use-case guides themselves are not redirected', async () => {
  const env = apexEnv(() => new Response('site'));
  env.ASSETS.fetch = () => new Response('<html><head></head><body></body></html>', {
    headers: { 'Content-Type': 'text/html' },
  });
  const response = await worker.fetch(new Request('https://chessever.com/use-cases/game-analysis', {
    headers: { Accept: 'text/html' },
  }), env, ctx);
  assert.notEqual(response.status, 301);
});

test('3D and immersive frames load the versioned board index with exact asset paths', async () => {
  const root = 'https://chessever.com/board-3d/0123456789abcdef/';
  const env = apexEnv(() => new Response('website 404', { status: 404 }));
  const files = new Map([
    [root + 'index.html', 'board frame'],
    [root + 'board.js', 'renderer'],
    [root + 'board.css', 'styles'],
  ]);
  env.ASSETS.fetch = request => files.has(request.url)
    ? new Response(files.get(request.url))
    : new Response('missing', { status: 404 });

  for (const [url, body] of files) {
    const request = new Request(url === root + 'index.html' ? root : url);
    const response = await worker.fetch(request, env, ctx);
    assert.equal(response.status, 200, request.url);
    assert.equal(await response.text(), body);
  }
});
