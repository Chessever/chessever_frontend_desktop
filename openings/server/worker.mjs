import { account, requirePremium, AVATARS } from './account.mjs';
import { readGamebase, requestFor, FREE_PLIES, PLIES } from './gamebase.mjs';
import { createGuard, isFiltered } from './guard.mjs';
import { reached } from './reached.mjs';

const AREA = /^\/openings(?:\/|$)/;
const STATIC = '/opening-assets/';
const INTERNAL = '/_book/';
const allowedPath = /^(?:[a-z0-9]+(?:-[a-z0-9]+)*\/)*[a-z0-9]+(?:-[a-z0-9]+)*$/;
const code = /^[A-E]\d\d$/i;
const BUNDLE = /^book\.[a-f0-9]{12}\.(js|css)$/;
const redirect = (destination) =>
  new Response(null, { status: 308, headers: { Location: destination } });
const unavailable = (status = 503, retry) =>
  Response.json(
    {
      error: status === 400 ? 'Invalid position query' : 'Gamebase is unavailable',
      retry: retry || null,
    },
    {
      status,
      headers: { 'Cache-Control': 'no-store', ...(retry ? { 'Retry-After': retry } : {}) },
    },
  );

// OPENINGS_ENABLED ships the pages. Setting the secret OPENINGS to "off" takes
// them down again within a minute, without a new build.
export const openingsOn = (env) => env.OPENINGS_ENABLED === '1' && env.OPENINGS !== 'off';

// The singular address, and the old explorer page. A link to a position in the
// old explorer still opens that position, on the app's own board.
export function openingAlias(url) {
  const path = url.pathname.replace(/\/+$/, '');
  const query = url.searchParams;
  let to;
  if (/^\/opening(?:\/|$)/.test(path)) to = '/openings' + path.slice('/opening'.length) + url.search;
  else if (/^(?:\/app)?\/explorer$/.test(path) && !query.has('fen') && !query.has('moves')) to = '/openings';
  if (!to) return null;
  return new Response(null, {
    status: 308,
    headers: { Location: to, 'Cache-Control': 'public, max-age=3600' },
  });
}

let places;
async function openingReached(env, url, raw) {
  const moves = url.searchParams.get('moves').toLowerCase().split(/[^a-h1-8qrbn]+/, 60).filter(Boolean);
  if (!places) {
    const asset = await getAsset(env, url, INTERNAL + 'reached.json');
    if (asset.ok) places = await asset.json();
    else await asset.body?.cancel();
  }
  const found = places && reached(moves, places);
  return new Response(null, {
    status: 302,
    headers: {
      Location: found || (code.test(raw) ? '/openings/' + raw.toUpperCase() : '/openings'),
      'Cache-Control': found ? 'public, max-age=3600' : 'no-store',
      'X-Robots-Tag': 'noindex',
    },
  });
}

function getAsset(env, url, path) {
  return env.ASSETS.fetch(new Request(new URL(path, url.origin), { headers: { Accept: '*/*' } }));
}
function pageResponse(asset, head, status = 200) {
  const headers = new Headers(asset.headers);
  headers.set('Content-Type', 'text/html; charset=utf-8');
  headers.set('Cache-Control', status === 200 ? 'public, max-age=0, must-revalidate' : 'no-store');
  headers.set('X-Content-Type-Options', 'nosniff');
  headers.set('Referrer-Policy', 'strict-origin-when-cross-origin');
  headers.set(
    'Content-Security-Policy',
    `default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self'; frame-src https://www.youtube-nocookie.com; img-src 'self' data: ${AVATARS.join(' ')}; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'self'; form-action 'self'`,
  );
  if (head) asset.body?.cancel();
  return new Response(head ? null : asset.body, { status, headers });
}

export async function openingSitemap(env, url) {
  const response = await getAsset(env, url, INTERNAL + 'sitemap.xml');
  if (!response.ok) return '';
  const xml = await response.text();
  return xml.match(/<urlset[^>]*>([\s\S]+)<\/urlset>/)?.[1] || '';
}

let games;
async function freeGames(env, url) {
  if (!games) {
    const asset = await getAsset(env, url, INTERNAL + 'free-games.json');
    if (asset.ok) games = new Set(await asset.json());
    else await asset.body?.cancel();
  }
  return games;
}

// Local preview supplies the two public settings directly. The release bundles
// its existing public web client settings in the internal assets.
async function settings(env, url) {
  if (env.SUPABASE_URL && env.SUPABASE_ANON_KEY) return { url: env.SUPABASE_URL, anon: env.SUPABASE_ANON_KEY };
  const client = await getAsset(env, url, INTERNAL + 'guest.json');
  if (client.ok) return client.json();
  await client.body?.cancel();
  return null;
}
const guarded = createGuard();
// Only the browser of the member may keep these.
function forMember(response) {
  const headers = new Headers(response.headers);
  headers.set('Cache-Control', 'private, max-age=60');
  headers.set('Vary', 'Cookie');
  return new Response(response.body, { status: response.status, headers });
}

async function api(request, url, env, ctx) {
  const kind = url.pathname.slice('/openings/api/'.length);
  if (url.search.length > 350 + PLIES * 6) return unavailable(400);
  if (env.OPENINGS_LIMITER) {
    const { success } = await env.OPENINGS_LIMITER.limit({
      key: request.headers.get('CF-Connecting-IP') || 'unknown',
    });
    if (!success) return unavailable(429, '60');
  }
  if (kind === 'account') {
    const config = await settings(env, url);
    return config ? account(request, url, config, env.BOOK_FETCH) : unavailable();
  }
  const body = requestFor(kind, url.searchParams);
  if (!body) return unavailable(400);
  // The game of a guide or a trap can be read by everyone. Any other game of
  // the big database is Premium, and so is a position past move 10.
  const premium = kind === 'game' ? !(await freeGames(env, url))?.has(body.id) : body.moves.length > FREE_PLIES;
  if (premium) {
    try {
      const config = await settings(env, url);
      if (!config) return unavailable();
      await requirePremium(request, config, env.BOOK_FETCH);
    } catch (error) {
      if (error.code !== 401 && error.code !== 403) return unavailable();
      return Response.json(
        { error: error.code === 401 ? 'Sign in to ChessEver' : 'This is part of ChessEver Premium' },
        { status: error.code, headers: { 'Cache-Control': 'no-store' } },
      );
    }
  }
  const out = premium ? forMember : (response) => response;
  const store = env.BOOK_CACHE || globalThis.caches?.default;
  const clean = new URL(url);
  clean.searchParams.sort();
  // Raise this when a list or a game gains a field, so that no copy without it
  // stays in the edge cache for its day.
  if (kind !== 'moves') clean.searchParams.set('shape', '3');
  const key = new Request(clean.toString());
  try {
    const hit = await store?.match(key);
    if (hit) return out(hit);
  } catch {
    /* Book reads still work without an edge cache. */
  }
  try {
    const config = await settings(env, url);
    if (!config) return unavailable();
    const answer = (data) =>
      Response.json(data, {
        headers: {
          'Cache-Control':
            kind === 'game'
              ? 'public, max-age=3600, s-maxage=86400'
              : kind === 'moves'
                ? 'public, max-age=90, s-maxage=3600'
                : body.sortBy === 'avgElo'
                  ? 'public, max-age=60, s-maxage=86400'
                  : 'public, max-age=60, s-maxage=900',
          'X-Robots-Tag': 'noindex',
          'Content-Type': 'application/json; charset=utf-8',
        },
      });
    const ask = async () => {
      const result = await readGamebase(kind, body, config, env.BOOK_FETCH);
      const data = { ...result, retrievedAt: new Date().toISOString() };
      if (store) ctx.waitUntil(store.put(key, answer(data)).catch(() => {}));
      return data;
    };
    if (kind === 'game') return out(answer(await ask()));
    return out(
      answer(await guarded(
        clean.toString(),
        {
          filtered: isFiltered(url.searchParams),
          keep: (job) => ctx.waitUntil(job),
          admit: async () =>
            !env.OPENINGS_FILTER_LIMITER ||
            (
              await env.OPENINGS_FILTER_LIMITER.limit({
                key: request.headers.get('CF-Connecting-IP') || 'unknown',
              })
            ).success,
        },
        ask,
      )),
    );
  } catch (error) {
    if (error.code === 429) return unavailable(429, error.retry || '60');
    return unavailable(503, error.code === 503 && error.retry);
  }
}

// For a few seconds after a release one server has the new pages and the next one
// still the old files, or the other way around. A page must not stay without its
// buttons for that. The script it asked for is requested again until a server has
// it, and after some tries the page is loaded once more. Its styles come from the
// release that this server has.
const again = `const at = new URL(import.meta.url);
const n = Number(at.searchParams.get('again')) + 1;
const key = 'chess.openings.reloaded';
const reload = () => {
  try {
    if (Date.now() - Number(sessionStorage.getItem(key)) < 60000) return;
    sessionStorage.setItem(key, Date.now());
    location.reload();
  } catch {}
};
setTimeout(() => {
  at.searchParams.set('again', n);
  if (n < 5) import(at.href).catch(reload);
  else reload();
}, 300 * n);
`;
async function betweenReleases(env, url, file, head) {
  const headers = {
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Robots-Tag': 'noindex',
  };
  if (file.endsWith('.js'))
    return new Response(head ? null : again, {
      headers: { ...headers, 'Content-Type': 'text/javascript; charset=utf-8' },
    });
  const home = await getAsset(env, url, INTERNAL + 'home.html');
  const own = home.ok && (await home.text()).match(/opening-assets\/(book\.[a-f0-9]{12}\.css)/)?.[1];
  const css = own && own !== file && (await getAsset(env, url, STATIC + own));
  if (!css?.ok) return new Response(null, { status: 404, headers });
  return new Response(head ? null : css.body, {
    headers: { ...headers, 'Content-Type': 'text/css; charset=utf-8' },
  });
}

export function isBookPath(path) {
  return AREA.test(path) || path.startsWith(STATIC) || path.startsWith(INTERNAL);
}

// Do not route /app/openings/* here. That is the phone's own link format.
export async function openings(request, env, ctx) {
  const url = new URL(request.url);
  const path = url.pathname;
  const head = request.method === 'HEAD';
  if (!isBookPath(path) || path.startsWith(INTERNAL)) return new Response(null, { status: 404 });
  if (request.method !== 'GET' && !head && !(request.method === 'POST' && path === '/openings/api/account'))
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  if (path.startsWith(STATIC)) {
    const file = path.slice(STATIC.length);
    if (!/^[a-zA-Z0-9/_\-.]+$/.test(file) || file.includes('..') || file.includes('//'))
      return new Response(null, { status: 404 });
    const asset = await env.ASSETS.fetch(request);
    if (asset.status === 404 && BUNDLE.test(file)) {
      await asset.body?.cancel();
      return betweenReleases(env, url, file, head);
    }
    if (!asset.ok) return asset;
    const copy = new Response(asset.body, asset);
    copy.headers.set(
      'Cache-Control',
      BUNDLE.test(file)
        ? 'public, max-age=31536000, immutable'
        : 'public, max-age=300, must-revalidate',
    );
    copy.headers.set('X-Content-Type-Options', 'nosniff');
    copy.headers.set('X-Robots-Tag', 'noindex');
    return copy;
  }
  if (path.startsWith('/openings/api/'))
    return head
      ? new Response(null, { status: 405, headers: { Allow: 'GET' } })
      : api(request, url, env, ctx);
  if (path === '/openings/sitemap.xml') {
    const asset = await getAsset(env, url, INTERNAL + 'sitemap.xml');
    if (head) await asset.body?.cancel();
    return new Response(head ? null : asset.body, {
      status: asset.status,
      headers: {
        'Content-Type': 'application/xml; charset=utf-8',
        'Cache-Control': 'public, max-age=300',
      },
    });
  }
  if (path.endsWith('/')) return redirect(path.replace(/\/+$/, '') + url.search);
  const raw = path.slice('/openings/'.length);
  if (url.searchParams.has('moves') && (!raw || code.test(raw))) return openingReached(env, url, raw);
  const slug = code.test(raw) ? raw.toUpperCase() : raw.toLowerCase();
  if (raw && raw !== slug && (code.test(slug) || allowedPath.test(slug)))
    return redirect('/openings/' + slug + url.search);
  if (
    slug.length <= 180 &&
    !['home', '404'].includes(slug) &&
    (!slug || code.test(slug) || allowedPath.test(slug))
  ) {
    const asset = await getAsset(env, url, INTERNAL + (slug || 'home') + '.html');
    if (asset.status === 200) return pageResponse(asset, head);
    if (asset.status !== 404)
      return new Response(null, { status: 503, headers: { 'Cache-Control': 'no-store' } });
    await asset.body?.cancel();
    if (slug && !code.test(slug)) {
      const links = await getAsset(env, url, INTERNAL + 'links.json');
      if (links.ok) {
        const map = await links.json();
        if (Object.hasOwn(map, slug)) return redirect(map[slug]);
      }
    }
  }
  const error = await getAsset(env, url, INTERNAL + '404.html');
  return pageResponse(error, head, 404);
}
