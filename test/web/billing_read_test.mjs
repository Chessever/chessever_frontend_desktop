import assert from 'node:assert/strict';
import test from 'node:test';
import { billingRead } from '../../web_worker/billing_read.js';

const env = { SIGNIN_PREVIEW_SUPABASE_URL: 'https://fixture.supabase.co' };
const req = (path, method = 'GET') => new Request('https://example.org/api/billing/' + path, {
  method, headers: { Authorization: 'Bearer fixture', Cookie: 'omit=1' },
});

test('membership and offer reads use the caller token without forwarding cookies', async () => {
  for (const path of ['entitlement', 'stripe-checkout', 'stripe-checkout?tier=3']) {
    const response = await billingRead(req(path), env, (url, init) => {
      assert.equal(url.href, env.SIGNIN_PREVIEW_SUPABASE_URL + '/functions/v1/' + path);
      assert.deepEqual(init.headers, { Authorization: 'Bearer fixture', Accept: 'application/json' });
      assert.equal(init.redirect, 'manual');
      return Response.json({ is_premium: false });
    });
    assert.equal(response.headers.get('Cache-Control'), 'private, no-store');
    assert.deepEqual(await response.json(), { is_premium: false });
  }
});

test('billing reads reject writes, arbitrary paths, session queries and redirects', async () => {
  const reject = () => assert.fail('should not contact backend');
  assert.equal((await billingRead(req('stripe-checkout', 'POST'), env, reject)).status, 405);
  assert.equal((await billingRead(req('other'), env, reject)).status, 404);
  assert.equal((await billingRead(req('stripe-checkout?session_id=fixture'), env, reject)).status, 400);
  assert.equal((await billingRead(req('entitlement'), env, () => Response.redirect('https://example.org'))).status, 502);
});
