// Public US storefronts. Each has its own refresh window so a temporary
// outage on one never causes extra calls to the other.
const APPLE = 'https://itunes.apple.com/lookup?id=6752567269&country=us';
const PLAY = 'https://play.google.com/store/apps/details?id=com.chessEver.app&hl=en_US&gl=US';
const DAY = 86400;
const RETRY = 900;
const MAX_AGE = 3 * DAY;

function rating(value, count) {
  if (typeof value === 'string' && /^\d(?:\.\d+)?$/.test(value)) value = Number(value);
  if (typeof count === 'string' && /^\d+$/.test(count)) count = Number(count);
  if (!Number.isInteger(count) || count < 1 || !Number.isFinite(value) || value < 1 || value > 5) {
    return null;
  }
  return Math.round(value * 10) / 10;
}

function playRating(html) {
  // Use only the application's structured aggregate. The listing also
  // contains individual reviews and recommendations for unrelated apps.
  const scripts = /<script\b[^>]*\btype\s*=\s*["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script\s*>/gi;
  for (const [, json] of html.matchAll(scripts)) {
    try {
      const app = JSON.parse(json);
      if (app?.['@type'] !== 'SoftwareApplication') continue;
      const url = new URL(app.url);
      if (url.origin !== 'https://play.google.com' || url.searchParams.get('id') !== 'com.chessEver.app') continue;
      return rating(app.aggregateRating?.ratingValue, app.aggregateRating?.ratingCount);
    } catch {
      // An unrelated metadata block may be malformed.
    }
  }
  return null;
}

async function readStore(platform) {
  const ios = platform === 'ios';
  const res = await fetch(ios ? APPLE : PLAY, {
    redirect: 'manual',
    signal: AbortSignal.timeout(4000),
    headers: { Accept: ios ? 'application/json' : 'text/html' },
  });
  if (res.status !== 200) return null;
  if (!ios) return playRating(await res.text());
  const app = (await res.json()).results?.find(item => item.trackId === 6752567269);
  return rating(app?.averageUserRating, app?.userRatingCount);
}

async function storeRating(platform, origin, ctx) {
  const key = new Request(origin + '/_rankings/app-ratings/cache-v1/' + platform);
  const now = Math.floor(Date.now() / 1000);
  const cache = globalThis.caches?.default;
  let previous;
  try {
    const cached = await cache?.match(key);
    if (cached) previous = await cached.json();
  } catch {
    // Edge cache reads can fail independently of the stores.
  }
  if (!(previous?.expires > now)) previous = null;
  if (previous?.refresh > now) return previous;

  async function refresh() {
    const latest = await readStore(platform).catch(() => null);
    const entry = latest !== null
      ? { score: latest, expires: now + MAX_AGE, refresh: now + DAY }
      : { score: previous?.score ?? null, expires: previous?.expires ?? now + RETRY, refresh: now + RETRY };
    try {
      await cache?.put(key, Response.json(entry, {
        headers: { 'Cache-Control': 'public, max-age=' + (entry.expires - now) },
      }));
    } catch {
      // A cache write failure should not drop a verified result.
    }
    return entry;
  }

  // Cache API does not implement stale-while-revalidate. Serve the last
  // verified score during refresh, but never extend its original expiry.
  if (previous && ctx?.waitUntil) {
    ctx.waitUntil(refresh());
    return previous;
  }
  return refresh();
}

export async function appRatings(request, ctx) {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  const { origin } = new URL(request.url);
  const [ios, android] = await Promise.all([
    storeRating('ios', origin, ctx),
    storeRating('android', origin, ctx),
  ]);
  const remaining = Math.min(ios.expires, android.expires) - Math.floor(Date.now() / 1000);
  const scores = { ios: ios.score, android: android.score };
  return new Response(request.method === 'HEAD' ? null : JSON.stringify(scores), {
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'public, max-age=' + Math.max(0, Math.min(RETRY, remaining)),
      'X-Content-Type-Options': 'nosniff',
    },
  });
}
