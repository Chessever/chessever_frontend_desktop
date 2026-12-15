// These are public Stripe sandbox price identifiers. Quote the same fixed
// tier to every UAT tester regardless of their IP or website pricing cookie.
const origin = 'https://uat.app.chessever.com';
const prices = {
  month: 'price_1Un06zRJuiLcpyoT648qkm2A',
  year: 'price_1Un08jRJuiLcpyoTb7wgnHsy',
};
const headers = { 'Cache-Control': 'private, no-store', 'Referrer-Policy': 'no-referrer' };
const reply = (value, status = 200) => Response.json(value, { status, headers });
const unavailable = () => reply({ message: 'Stripe sandbox checkout is unavailable on UAT.' }, 502);

async function account(send, env, request) {
  const auth = request.headers.get('Authorization');
  if (!auth?.startsWith('Bearer ')) return null;
  const base = env.SIGNIN_PREVIEW_SUPABASE_URL;
  if (!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(base) || !env.UAT_AUTH_ANON_KEY) throw Error();
  const response = await send(base + '/auth/v1/user', {
    headers: { apikey: env.UAT_AUTH_ANON_KEY, Authorization: auth }, redirect: 'manual',
  });
  if (!response.ok) {
    console.warn('sandbox-billing', 'auth', response.status);
    return null;
  }
  const user = await response.json();
  if (!user.id || user.is_anonymous !== false) return null;
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('chessever-uat:' + user.id));
  return 'uat_' + Array.from(new Uint8Array(hash), n => n.toString(16).padStart(2, '0')).join('');
}

async function stripe(send, env, path, body) {
  const response = await send('https://api.stripe.com/v1/checkout/sessions' + path, {
    method: body ? 'POST' : 'GET', body, redirect: 'manual',
    headers: { Authorization: 'Bearer ' + env.UAT_STRIPE_KEY, 'Stripe-Version': '2024-12-18.acacia' },
  });
  const data = await response.json();
  if (!response.ok || data.livemode !== false || !/^cs_test_[a-zA-Z0-9]+$/.test(data.id)) {
    console.warn('sandbox-billing', 'stripe', response.status, data.error?.code);
    throw Error();
  }
  return data;
}

async function membership(send, env, id, receipt) {
  const response = await send('https://api.revenuecat.com/v1/' +
    (receipt ? 'receipts' : 'subscribers/' + id), {
    method: receipt ? 'POST' : 'GET', redirect: 'manual',
    headers: {
      Authorization: 'Bearer ' + env.UAT_REVENUECAT_KEY,
      'Content-Type': 'application/json', 'X-Platform': 'stripe', 'X-Is-Sandbox': 'true',
    },
    body: receipt ? JSON.stringify({ app_user_id: id, fetch_token: receipt }) : undefined,
  });
  if (!response.ok) {
    const error = await response.json().catch(() => ({}));
    console.warn('sandbox-billing', 'revenuecat', response.status, Number(error.code));
    throw Error();
  }
  const { subscriber } = await response.json();
  const pro = subscriber.entitlements?.pro;
  const product = pro?.product_identifier;
  const sub = subscriber.subscriptions?.[product];
  if (!Object.values(prices).includes(product) || sub?.is_sandbox !== true ||
      sub.store !== 'stripe' || sub.refunded_at || !(Date.parse(pro.expires_date) > Date.now())) {
    return { is_premium: false };
  }
  return { is_premium: true, provider: 'revenuecat', status: 'active', tier: 3,
    product_id: product, expires_at: pro.expires_date, will_renew: !sub.unsubscribe_detected_at };
}

export async function sandboxBilling(request, env, send = fetch) {
  const url = new URL(request.url);
  if (url.origin !== origin) return reply({}, 403);
  if (url.pathname === '/api/pricing' && request.method === 'GET') {
    return reply({ currency: 'USD', tier: 3, monthlyAmount: 4.49, annualAmount: 31.99 });
  }
  const checkout = url.pathname === '/api/stripe-checkout';
  const returning = url.pathname === '/api/billing/return';
  if (!checkout && !returning && url.pathname !== '/api/billing/entitlement') return reply({}, 404);
  if (request.method !== (checkout ? 'POST' : 'GET')) return reply({}, 405);
  if (checkout && request.headers.get('Origin') !== origin) return reply({}, 403);
  if (!env.UAT_STRIPE_KEY?.startsWith('rk_test_') || !env.UAT_REVENUECAT_KEY?.startsWith('strp_')) {
    return unavailable();
  }
  try {
    const ip = request.headers.get('CF-Connecting-IP');
    if (!ip || !(await env.SIGNIN_PREVIEW_RATE_LIMIT.limit({ key: 'uat-billing:' + ip })).success) {
      return reply({}, 429);
    }
    // Cloudflare Access protects this host. Reconcile on return using only
    // server-set session metadata, never a user ID supplied by the browser.
    if (returning) {
      const id = url.searchParams.get('session_id');
      if (!/^cs_test_[a-zA-Z0-9]{1,240}$/.test(id)) return reply({}, 400);
      const session = await stripe(send, env, '/' + id + '?expand[]=line_items');
      const user = session.client_reference_id;
      const items = session.line_items?.data;
      if (session.id !== id || session.status !== 'complete' || session.payment_status !== 'paid' ||
          session.mode !== 'subscription' || !/^uat_[a-f0-9]{64}$/.test(user) ||
          !/^sub_[a-zA-Z0-9]+$/.test(session.subscription) || items?.length !== 1 ||
          !Object.values(prices).includes(items[0].price?.id)) return reply({}, 400);
      const active = await membership(send, env, user, session.subscription);
      if (!active.is_premium) return unavailable();
      return new Response(null, { status: 303, headers: { ...headers, Location: origin + '/premium' } });
    }
    const id = await account(send, env, request);
    if (!id) return reply({}, 401);
    const current = await membership(send, env, id);
    if (!checkout) return reply(current);
    if (current.is_premium) return reply({}, 409);
    const data = await request.json().catch(() => null);
    if (!data || !Object.hasOwn(prices, data.interval) || (data.promo_code && data.promo_code !== 'holidays27')) return reply({}, 400);
    const form = new URLSearchParams({
      mode: 'subscription', client_reference_id: id,
      'line_items[0][price]': prices[data.interval], 'line_items[0][quantity]': '1',
      success_url: origin + '/api/billing/return?session_id={CHECKOUT_SESSION_ID}',
      cancel_url: origin + '/premium',
    });
    const now = Date.now();
    if (now >= Date.UTC(2026, 11, 1) && now < Date.UTC(2027, 0, 1, 5, 59)) {
      form.set('discounts[0][coupon]', 'UAT_HOLIDAYS27');
    }
    const session = await stripe(send, env, '', form);
    const target = new URL(session.url);
    if (target.origin !== 'https://checkout.stripe.com' || target.username || target.password ||
        !['/c/pay/' + session.id, '/g/pay/' + session.id].includes(target.pathname)) {
      return unavailable();
    }
    return reply({ url: session.url });
  } catch (error) {
    console.warn('sandbox-billing', error.name, error.stack?.split('\n')[1]?.match(/[0-9]+:[0-9]+/)?.[0]);
    return unavailable();
  }
}
