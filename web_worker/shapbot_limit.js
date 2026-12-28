// ShapBot reads the site in bursts of several requests a second, from a dozen
// addresses, and nearly every page asks the website and the broadcast API. All
// its requests in a Cloudflare location share SHAPBOT_LIMITER
// (wrangler.web.apex.jsonc); past that it is told to come back in a minute.
// Off switch: docs/agents/web.md.
const NETWORK = 396982; // Google Cloud: anybody can write the name alone.
// Files cost no backend request, and robots.txt and the sitemaps must stay
// readable.
const FILE = /\.(?:css|ico|jpe?g|js|json|mjs|mp4|otf|png|svg|ttf|txt|wasm|webp|woff2?|xml)$/i;

export async function shapBotLimit(request, url, env) {
  if (!env.SHAPBOT_LIMITER || env.SHAPBOT === 'off' || request.cf?.asn !== NETWORK ||
      !request.headers.get('User-Agent')?.includes('ShapBot/') || FILE.test(url.pathname)) return null;
  try {
    if ((await env.SHAPBOT_LIMITER.limit({ key: 'shapbot' })).success) return null;
  } catch {
    return null;
  }
  return new Response(null, {
    status: 429,
    headers: { 'Retry-After': '60', 'Cache-Control': 'no-store' },
  });
}
