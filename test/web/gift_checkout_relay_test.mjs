import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../../web_worker/index.js';

const path = '/api/gift/checkout';
const gift = JSON.stringify({ buyer_name: 'Buyer', recipient_name: 'Recipient' });

const testEnvironment = () => {
  const seen = [];
  const env = { RANKINGS_SITE: { async fetch(request) {
    seen.push(request);
    return Response.json({ url: 'https://checkout.stripe.com/c/pay/test' }, {
      headers: { 'Set-Cookie': 'upstream=discard' },
    });
  } } };
  return { env, seen };
};

test('the gift relay posts to the authoritative website without forwarding other cookies', async () => {
  for (const base of ['https://app.chessever.com', 'https://chessever.com/webapp']) {
    const { env, seen } = testEnvironment();
    const response = await worker.fetch(new Request(base + path, {
      method: 'POST',
      headers: {
        Origin: new URL(base).origin,
        'Content-Type': 'application/json',
        Authorization: 'Bearer example',
        Cookie: 'other=value; chessever_pricing_country=region',
      },
      body: gift,
    }), env, {});
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    assert.equal(response.headers.get('Set-Cookie'), null);
    assert.equal(seen[0].url, 'https://chessever.com' + path);
    assert.equal(seen[0].headers.get('Cookie'), 'chessever_pricing_country=region');
    assert.equal(seen[0].headers.get('Authorization'), 'Bearer example');
    assert.equal(await seen[0].text(), gift);
  }
});

test('the gift relay rejects cross-origin posts and oversized drafts', async () => {
  const base = 'https://app.chessever.com';
  const { env, seen } = testEnvironment();
  const send = (origin, body) => worker.fetch(new Request(base + path, {
    method: 'POST',
    headers: { Origin: origin, 'Content-Type': 'application/json' },
    body,
  }), env, {});
  assert.equal((await send('https://outside.example', gift)).status, 403);
  assert.equal((await send(base, 'x'.repeat(8193))).status, 413);
  assert.equal(seen.length, 0);
});
