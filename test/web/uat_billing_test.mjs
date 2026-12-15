import assert from 'node:assert/strict';
import test from 'node:test';
import uat from '../../web_worker/uat.js';
import { sandboxBilling } from '../../web_worker/uat_billing.js';

const origin = 'https://uat.app.chessever.com';
const env = {
  SIGNIN_PREVIEW_RATE_LIMIT: { limit: async () => ({ success: true }) },
  SIGNIN_PREVIEW_SUPABASE_URL: 'https://fixture.supabase.co', UAT_AUTH_ANON_KEY: 'anon',
  UAT_STRIPE_KEY: 'rk_test_fixture', UAT_REVENUECAT_KEY: 'strp_fixture',
};
const req = (path, body) => new Request(origin + '/api/' + path, {
  method: body ? 'POST' : 'GET', body: body && JSON.stringify(body),
  headers: { origin, authorization: 'Bearer fixture', 'CF-Connecting-IP': '192.0.2.1' },
});
const checkout = () => req('stripe-checkout', { interval: 'month', promo_code: 'holidays27', cancel_url: 'https://chessever.com' });
const returning = () => req('billing/return?session_id=cs_test_fixture');
const session = { id: 'cs_test_fixture', livemode: false,
  url: 'https://checkout.stripe.com/g/pay/cs_test_fixture#details' };
const price = 'price_1Un06zRJuiLcpyoT648qkm2A';
const paid = { ...session, status: 'complete', payment_status: 'paid', mode: 'subscription',
  client_reference_id: 'uat_' + 'a'.repeat(64), subscription: 'sub_fixture',
  line_items: { data: [{ price: { id: price } }] } };

test('UAT never forwards billing requests to the website or uses a live key', async () => {
  let forwarded = false;
  for (const key of [undefined, 'rk_live_fixture']) {
    for (const request of [checkout(), returning(), req('billing/entitlement'), req('gift/checkout', {})]) {
      const result = await uat.fetch(request, { ...env, UAT_STRIPE_KEY: key,
        RANKINGS_SITE: { fetch() { forwarded = true; } } });
      assert.ok(result.status >= 400);
    }
  }
  assert.equal(forwarded, false);
});

test('checkout uses a UAT identity, fixed sandbox price and local returns', async () => {
  let form;
  const result = await sandboxBilling(checkout(), env, async (url, options) => {
    if (url.endsWith('/auth/v1/user')) return Response.json({ id: 'fixture', is_anonymous: false });
    if (url.includes('/subscribers/uat_')) return Response.json({ subscriber: {} });
    form = options.body;
    return Response.json(session);
  });
  assert.equal((await result.json()).url, session.url);
  assert.equal(form.get('line_items[0][price]'), price);
  assert.equal(form.get('cancel_url'), origin + '/premium');
  assert.match(form.get('client_reference_id'), /^uat_[a-f0-9]{64}$/);
  assert.ok(form.get('success_url').startsWith(origin + '/api/billing/return?'));
});

test('live, unpaid or unrelated returns never post a receipt', async () => {
  for (const change of [{ livemode: true }, { payment_status: 'unpaid' },
    { client_reference_id: 'other' }, { line_items: { data: [] } }]) {
    let calls = 0;
    const result = await sandboxBilling(returning(), env, async () => {
      calls++;
      return Response.json({ ...paid, ...change });
    });
    assert.equal(calls, 1);
    assert.ok(result.status >= 400);
  }
});

test('only an active Stripe sandbox pro receipt confirms checkout', async () => {
  for (const is_sandbox of [true, false]) {
    let receipt;
    const result = await sandboxBilling(returning(), env, async (url, options) => {
      if (url.includes('/checkout/sessions/')) return Response.json(paid);
      receipt = JSON.parse(options.body);
      return Response.json({ subscriber: {
        entitlements: { pro: { product_identifier: price, expires_date: '2099-01-01' } },
        subscriptions: { [price]: { is_sandbox, store: 'stripe' } },
      } });
    });
    assert.deepEqual(receipt, { app_user_id: paid.client_reference_id, fetch_token: paid.subscription });
    assert.equal(result.status, is_sandbox ? 303 : 502);
  }
});

test('checkout rejects live, mismatched and off-site payment links', async () => {
  for (const url of ['https://checkout.stripe.com/g/pay/cs_live_fixture',
    'https://checkout.stripe.com/c/pay/cs_test_other', 'https://example.org/g/pay/cs_test_fixture']) {
    const result = await sandboxBilling(checkout(), env, async target => {
      if (target.endsWith('/user')) return Response.json({ id: 'fixture', is_anonymous: false });
      if (target.includes('/subscribers/')) return Response.json({ subscriber: {} });
      return Response.json({ ...session, url });
    });
    assert.equal(result.status, 502);
  }
});

test('an active sandbox subscription prevents a second session', async () => {
  const result = await sandboxBilling(checkout(), env, async target => {
    if (target.endsWith('/user')) return Response.json({ id: 'fixture', is_anonymous: false });
    assert.ok(target.includes('/subscribers/uat_'));
    return Response.json({ subscriber: {
      entitlements: { pro: { product_identifier: price, expires_date: '2099-01-01' } },
      subscriptions: { [price]: { is_sandbox: true, store: 'stripe' } },
    } });
  });
  assert.equal(result.status, 409);
});
