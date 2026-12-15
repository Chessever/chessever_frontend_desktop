// Run: node --test test/web/image_relay_timeout_test.mjs
import assert from 'node:assert/strict';
import test from 'node:test';

const worker = (await import('../../web_worker/index.js')).default;
const ctx = { waitUntil() {} };

globalThis.caches = {
  default: {
    async match() { return undefined; },
    async put() {},
  },
};

test('/_img returns 504 no-store when upstream times out', async (t) => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });

  let sawSignal = false;
  globalThis.fetch = async (_url, init) => {
    sawSignal = init?.signal instanceof AbortSignal;
    const error = new DOMException('The operation timed out.', 'TimeoutError');
    throw error;
  };

  const res = await worker.fetch(
    new Request('https://app.chessever.com/_img?u=https%3A%2F%2Fimage.lichess.org%2Fcover.png'),
    {},
    ctx,
  );
  assert.equal(sawSignal, true);
  assert.equal(res.status, 504);
  assert.equal(res.headers.get('Cache-Control'), 'no-store');
});

test('/_img returns 502 no-store when upstream fails with network error', async (t) => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });

  globalThis.fetch = async () => {
    throw new TypeError('fetch failed');
  };

  const res = await worker.fetch(
    new Request('https://app.chessever.com/_img?u=https%3A%2F%2Fimage.lichess.org%2Fcover.png'),
    {},
    ctx,
  );
  assert.equal(res.status, 502);
  assert.equal(res.headers.get('Cache-Control'), 'no-store');
});
