// node --test web_worker/gift_checkout.test.mjs
// Synthetic keys and tokens generated here; no live credentials are used.
import test from 'node:test';
import assert from 'node:assert/strict';
import { relayGiftCheckout } from './gift_checkout.js';

const SITE_URL = new URL('https://chessever.com/api/gift/checkout');
const ISSUER = 'https://oelbsuggrzyqwzmvidju.supabase.co/auth/v1';
const NOW = 1_800_000_000_000;
const now = () => NOW;

const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const other = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const publicJwk = async (keys, kid) => ({ ...(await crypto.subtle.exportKey('jwk', keys.publicKey)), kid, alg: 'ES256' });
const JWKS = { keys: [await publicJwk(pair, 'live')] };

const enc = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value)).toString('base64url');
async function token(claims = {}, { kid = 'live', keys = pair, alg = 'ES256' } = {}) {
  const head = enc({ alg, kid, typ: 'JWT' });
  const body = enc({
    iss: ISSUER, aud: 'authenticated', role: 'authenticated', sub: 'user-1',
    is_anonymous: false, exp: NOW / 1000 + 600, ...claims,
  });
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, keys.privateKey,
    new TextEncoder().encode(`${head}.${body}`));
  return `${head}.${body}.${Buffer.from(sig).toString('base64url')}`;
}

let jwksReads = 0;
const fetchImpl = async (url) => {
  assert.equal(url, `${ISSUER}/.well-known/jwks.json`);
  jwksReads++;
  return Response.json(JWKS);
};

// The website binding: records what reached checkout.
function site() {
  const seen = [];
  return {
    seen,
    fetch: async (request) => {
      seen.push(request);
      return Response.json({ url: 'https://checkout.stripe.com/c/pay/cs_test_x' });
    },
  };
}

function post({ origin, bearer, cookie } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (origin) headers.Origin = origin;
  if (bearer) headers.Authorization = `Bearer ${bearer}`;
  if (cookie) headers.Cookie = cookie;
  return new Request(SITE_URL, { method: 'POST', headers, body: '{"recipient_email":"a@b.c"}' });
}

const relay = (request, upstream) =>
  relayGiftCheckout(request, new URL(request.url), upstream, { fetchImpl, now });

test('native: no Origin with a valid signed-in token reaches checkout with the token', async () => {
  const upstream = site();
  const bearer = await token();
  const res = await relay(post({ bearer }), upstream);
  assert.equal(res.status, 200);
  assert.equal(upstream.seen.length, 1);
  assert.equal(upstream.seen[0].headers.get('Authorization'), `Bearer ${bearer}`);
});

test('native: no Origin without a usable token is refused before checkout', async () => {
  const cases = {
    'no token': undefined,
    'garbage': 'not-a-jwt',
    'expired': await token({ exp: NOW / 1000 - 1 }),
    'anonymous session': await token({ is_anonymous: true }),
    'other project': await token({ iss: 'https://evil.supabase.co/auth/v1' }),
    'service role': await token({ role: 'service_role' }),
    'unknown key': await token({}, { kid: 'nope', keys: other }),
    'forged with a known kid': await token({}, { keys: other }),
    'wrong algorithm': (await token()).replace(/^[^.]+/, enc({ alg: 'HS256', kid: 'live' })),
  };
  for (const [name, bearer] of Object.entries(cases)) {
    const upstream = site();
    const res = await relay(post({ bearer }), upstream);
    assert.equal(res.status, 401, name);
    assert.deepEqual(await res.json(), { error: 'sign_in_required' }, name);
    assert.equal(upstream.seen.length, 0, name);
  }
});

test('a cookie-only request without Origin never reaches checkout', async () => {
  const upstream = site();
  const res = await relay(post({ cookie: 'chessever_pricing_country=TR.sig; sb-session=x' }), upstream);
  assert.equal(res.status, 401);
  assert.equal(upstream.seen.length, 0);
});

test('a wrong Origin is refused even with a valid token', async () => {
  const upstream = site();
  const res = await relay(post({ origin: 'https://evil.example', bearer: await token() }), upstream);
  assert.equal(res.status, 403);
  assert.deepEqual(await res.json(), { error: 'invalid_origin' });
  assert.equal(upstream.seen.length, 0);
});

test('browser: the site Origin works as before, signed in or guest', async () => {
  for (const bearer of [undefined, await token()]) {
    const upstream = site();
    const res = await relay(post({ origin: 'https://chessever.com', bearer,
      cookie: 'chessever_pricing_country=TR.sig; other=1' }), upstream);
    assert.equal(res.status, 200);
    assert.equal(upstream.seen.length, 1);
    assert.equal(upstream.seen[0].headers.get('Cookie'), 'chessever_pricing_country=TR.sig');
  }
});

test('the signing keys are cached and read again for an unknown key id', async () => {
  const before = jwksReads;
  await relay(post({ bearer: await token() }), site());
  await relay(post({ bearer: await token() }), site());
  assert.equal(jwksReads, before, 'cached keys are reused');
  await relay(post({ bearer: await token({}, { kid: 'rotated', keys: other }) }), site());
  assert.equal(jwksReads, before + 1, 'one refresh for an unknown kid');
});
