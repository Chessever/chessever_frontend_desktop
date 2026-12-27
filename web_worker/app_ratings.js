// Public US storefronts. Each has its own refresh window so a temporary
// outage on one never causes extra calls to the other.
const APPLE = 'https://itunes.apple.com/lookup?id=6752567269&country=us';
const APP_STORE = 'https://apps.apple.com/us/app/chessever-follow-live-chess/id6752567269';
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
  return { score: Math.round(value * 10) / 10, count };
}

function listingRating(html, ios) {
  // Apple's JSON-LD has no URL. Check the listing's canonical app ID
  // before reading its aggregate, never an individual review.
  if (ios && !/<link\b[^>]*\brel=["']canonical["'][^>]*\bhref=["']https:\/\/apps\.apple\.com\/us\/app\/[^/"']+\/id6752567269["']/i.test(html)) return null;
  // Use only the application's structured aggregate. The listing also
  // contains individual reviews and recommendations for unrelated apps.
  const scripts = /<script\b[^>]*\btype\s*=\s*["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script\s*>/gi;
  for (const [, json] of html.matchAll(scripts)) {
    try {
      const app = JSON.parse(json);
      if (app?.['@type'] !== 'SoftwareApplication') continue;
      if (ios) {
        if (!/^ChessEver\b/i.test(app.name)) continue;
        return rating(app.aggregateRating?.ratingValue, app.aggregateRating?.reviewCount);
      }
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
  // Keep both Apple attempts within the five-second client budget.
  if (ios) {
    try {
      const lookup = await fetch(APPLE, {
        redirect: 'manual',
        signal: AbortSignal.timeout(1600),
        headers: { Accept: 'application/json' },
      });
      if (lookup.status === 200) {
        const app = (await lookup.json()).results?.find(item => item.trackId === 6752567269);
        const found = rating(app?.averageUserRating, app?.userRatingCount);
        if (found !== null) return found;
      }
    } catch {
      // Apple may still publish the aggregate on its public listing.
    }
  }
  const res = await fetch(ios ? APP_STORE : PLAY, {
    redirect: 'manual',
    signal: AbortSignal.timeout(ios ? 2400 : 4000),
    headers: { Accept: 'text/html' },
  });
  if (res.status !== 200) return null;
  return listingRating(await res.text(), ios);
}

async function storeRating(platform, origin, ctx) {
  const key = new Request(origin + '/_rankings/app-ratings/cache-v3/' + platform);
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
      ? { ...latest, expires: now + MAX_AGE, refresh: now + DAY }
      : { score: previous?.score ?? null, count: previous?.count ?? null, expires: previous?.expires ?? now + RETRY, refresh: now + RETRY };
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
  const scores = {
    ios: ios.score,
    android: android.score,
    iosCount: ios.count,
    androidCount: android.count,
  };
  return new Response(request.method === 'HEAD' ? null : JSON.stringify(scores), {
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'public, max-age=' + Math.max(0, Math.min(RETRY, remaining)),
      'X-Content-Type-Options': 'nosniff',
    },
  });
}
