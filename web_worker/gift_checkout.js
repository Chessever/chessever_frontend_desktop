export const GIFT_CHECKOUT_PATH = '/api/gift/checkout';
const MAX_DRAFT_BYTES = 8 * 1024;

export async function relayGiftCheckout(request, url, site) {
  if (request.method !== 'POST') {
    return new Response(null, { status: 405, headers: { Allow: 'POST' } });
  }
  if (url.search || request.headers.get('Origin') !== url.origin) {
    return Response.json({ error: 'invalid_origin' }, { status: 403 });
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
