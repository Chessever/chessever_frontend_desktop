export const GIFT_CHECKOUT_PATH = '/api/gift/checkout';
const MAX_DRAFT_BYTES = 8 * 1024;

// Supabase signs session tokens with an ES256 key published here. A public
// address; nothing secret is needed to check a token.
const AUTH_ISSUER = 'https://oelbsuggrzyqwzmvidju.supabase.co/auth/v1';
const JWKS_TTL_MS = 10 * 60 * 1000;
let jwksCache = null;

// A browser always sends Origin on this cross-site-capable POST, so a present
// Origin must be the site's own. The desktop app (dart:io) sends no Origin and
// no cookies; it is let through only with a valid, signed-in session token.
// A cookie-only request without Origin therefore never reaches checkout.
export async function relayGiftCheckout(request, url, site, { fetchImpl = fetch, now = Date.now } = {}) {
  if (request.method !== 'POST') {
    return new Response(null, { status: 405, headers: { Allow: 'POST' } });
  }
  const origin = request.headers.get('Origin');
  if (url.search || (origin !== null && origin !== url.origin)) {
    return Response.json({ error: 'invalid_origin' }, { status: 403 });
  }
  if (origin === null && !await verifiedSession(request.headers.get('Authorization'), fetchImpl, now)) {
    return Response.json({ error: 'sign_in_required' }, { status: 401 });
  }
  if (request.headers.get('Content-Type')?.split(';')[0].trim() !== 'application/json') {
    return Response.json({ error: 'invalid_json' }, { status: 415 });
  }
  if (!request.body || Number(request.headers.get('Content-Length')) > MAX_DRAFT_BYTES) {
    return Response.json({ error: 'invalid_json' }, { status: 413 });
  }

  const reader = request.body.getReader();
  const bytes = new Uint8Array(MAX_DRAFT_BYTES);
  let size = 0;
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    if (size + value.byteLength > MAX_DRAFT_BYTES) {
      await reader.cancel();
      return Response.json({ error: 'invalid_json' }, { status: 413 });
    }
    bytes.set(value, size);
    size += value.byteLength;
  }

  const headers = new Headers({ Accept: 'application/json', 'Content-Type': 'application/json' });
  const authorization = request.headers.get('Authorization');
  if (authorization) headers.set('Authorization', authorization);
  // Keep the site's signed pricing selection and Cloudflare country. Other
  // cookies and client-supplied pricing headers are unnecessary.
  const priceCountry = request.headers.get('Cookie')?.match(/(?:^|;\s*)(chessever_pricing_country=[^;]{1,512})(?:;|$)/)?.[1];
  if (priceCountry) headers.set('Cookie', priceCountry);
  let upstream;
  try {
    upstream = await site.fetch(new Request(`https://chessever.com${GIFT_CHECKOUT_PATH}`, {
      method: 'POST',
      redirect: 'manual',
      headers,
      body: bytes.subarray(0, size),
      cf: request.cf,
    }));
  } catch {
    return Response.json({ error: 'gift_unreachable' }, { status: 502 });
  }
  if (!upstream.headers.get('Content-Type')?.startsWith('application/json') ||
      (upstream.status >= 300 && upstream.status < 400)) {
    return Response.json({ error: 'gift_unreachable' }, { status: 502 });
  }
  return new Response(upstream.body, {
    status: upstream.status,
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

const b64url = (text) => Uint8Array.from(atob(text.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
const json = (part) => JSON.parse(new TextDecoder().decode(b64url(part)));

async function signingKeys(fetchImpl, now, refresh) {
  if (!refresh && jwksCache && now() - jwksCache.at < JWKS_TTL_MS) return jwksCache.keys;
  const response = await fetchImpl(`${AUTH_ISSUER}/.well-known/jwks.json`, {
    headers: { Accept: 'application/json' }, redirect: 'manual',
  });
  if (!response.ok) throw new Error('jwks');
  const keys = ((await response.json())?.keys ?? []).filter(key =>
    key.kty === 'EC' && key.crv === 'P-256' && typeof key.kid === 'string');
  jwksCache = { at: now(), keys };
  return keys;
}

// A signed-in (not anonymous) user's current Supabase access token.
async function verifiedSession(authorization, fetchImpl, now) {
  const token = /^Bearer ([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)$/.exec(authorization ?? '');
  if (!token) return false;
  try {
    const [, head, body, signature] = token;
    const header = json(head);
    if (header.alg !== 'ES256' || typeof header.kid !== 'string') return false;
    let jwk = (await signingKeys(fetchImpl, now, false)).find(key => key.kid === header.kid);
    // A rotated key: read the set once more before refusing.
    jwk ??= (await signingKeys(fetchImpl, now, true)).find(key => key.kid === header.kid);
    if (!jwk) return false;
    const key = await crypto.subtle.importKey('jwk',
      { kty: 'EC', crv: 'P-256', x: jwk.x, y: jwk.y, ext: true },
      { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    const signed = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, key,
      b64url(signature), new TextEncoder().encode(`${head}.${body}`));
    if (!signed) return false;
    const claims = json(body);
    const seconds = now() / 1000;
    return claims.iss === AUTH_ISSUER && claims.aud === 'authenticated' &&
      claims.role === 'authenticated' && claims.is_anonymous === false &&
      typeof claims.sub === 'string' && claims.sub.length > 0 &&
      typeof claims.exp === 'number' && claims.exp > seconds;
  } catch {
    return false;
  }
}
