// Only wrangler.web.uat.jsonc loads this entrypoint. Never relay a UAT
// payment request to the website, even when sandbox secrets are missing.
import app from './index.js';
import { sandboxBilling } from './uat_billing.js';

export default {
  fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.origin !== 'https://uat.app.chessever.com') return new Response(null, { status: 404 });
    if (url.pathname.startsWith('/api/billing/') ||
        ['/api/stripe-checkout', '/api/pricing', '/api/gift/checkout'].includes(url.pathname)) {
      return sandboxBilling(request, env);
    }
    return app.fetch(request, env, ctx);
  },
};
