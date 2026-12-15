// The protected app hosts are outside the billing API's browser origin list.
// Use only the caller's own bearer token for these two read-only operations.
export async function billingRead(request, env, send = fetch) {
  const url = new URL(request.url);
  const path = url.pathname;
  if (path !== '/api/billing/entitlement' && path !== '/api/billing/stripe-checkout') {
    return new Response(null, { status: 404 });
  }
  if (request.method !== 'GET') return new Response(null, { status: 405 });
  const auth = request.headers.get('Authorization');
  if (!auth?.startsWith('Bearer ')) return new Response(null, { status: 401 });
  if (url.search && (path !== '/api/billing/stripe-checkout' || !/^\?tier=[123]$/.test(url.search))) {
    return new Response(null, { status: 400 });
  }
  const origin = env.SIGNIN_PREVIEW_SUPABASE_URL;
  if (!/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) {
    return new Response(null, { status: 503 });
  }
  const target = new URL('/functions/v1/' + path.split('/').pop() + url.search, origin);
  const response = await send(target, {
    headers: { Authorization: auth, Accept: 'application/json' },
    redirect: 'manual',
  });
  if (response.status !== 200 || !response.headers.get('Content-Type')?.startsWith('application/json')) {
    return new Response(null, { status: response.status >= 400 ? response.status : 502 });
  }
  return new Response(response.body, {
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store' },
  });
}
