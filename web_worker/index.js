import { loadAuthorDocument } from './author_ssr.js';
import { loadHeadToHeadDocument } from './head_to_head.js';
import { discoveryFile } from './discovery.js';
import { eventSource, fallbackHead } from './public_seo.js';
import { isBookPath, openingAlias, openings, openingsOn } from '../openings/server/worker.mjs';
import { billingRead } from './billing_read.js';
import { contestPath, homeHead } from '../web/home_seo.js';
import { GIFT_CHECKOUT_PATH, relayGiftCheckout } from './gift_checkout.js';
import { countryPage, countryPreview } from './rankings_ssr.js';
import { relayRankings } from './rankings_relay.js';
import { friendMatch } from './rankings_match.js';
import { appRatings } from './app_ratings.js';
import { BR_PREFIX, brotliVariant, isBootAsset } from './boot_assets.js';
import { handleSignInPreview } from './signin_preview.js';
import { legacyEventsRedirect } from './legacy_events_redirect.js';
import { shapBotLimit } from './shapbot_limit.js';
import { isApexAppPage, isCrawlerRequest, isDocumentRequest, publicRedirect, requiresWebsite } from './public_routes.js';
import { escape } from './app_shell.js';
import { eventDocument, eventSummary, eventTabHead, loadEventDocument, tabCanonical, tabVerdict } from './events_ssr.js';
import { playerDocument, loadPlayerDocument } from './player_ssr.js';
import { contestMarkup, pageDocument, loadPageDocument, homePageParts, loadHomeCards } from './page_ssr.js';
import { liveDocument, liveFeed } from './live.js';
import { EVENT_TOURS_PATH, eventTours } from './event_tours.js';
import { LIVE_ROUND_PREFIX, liveRound } from './live_round.js';
import { cachedEventApi, cachedEventSite } from './event_api_cache.js';
import { isPhone, phoneScreen } from './phone_screen.js';
import { cachedEventHead, cachedPageHead, isAppEventsHeadPath, isWatchHeadPath } from './metadata_cache.js';

// app.chessever.com: the Flutter web build is served straight from static
// assets; this script only runs for /_img, /_broadcast/, /_rankings/, the sign-in preview
// API, page previews, /webapp and the content-hashed build files (run_worker_first in
// wrangler.web.jsonc).
//
// The same build is also served at chessever.com/webapp/. The chessever.com
// Worker (chessever_web_frontend cloudflare-worker.ts) forwards /webapp and
// /webapp/* here through its WEB_APP service binding with the original URL.
// serveMounted strips the prefix, answers exactly as app.chessever.com would,
// and rewrites index.html's <base href> to /webapp/ so the page and the app
// (lib/web/web_mount.dart) load and address everything under the mount.
//
// Flutter's web renderer decodes images from fetched bytes, so an image host
// that sends no CORS headers cannot be drawn. index.html rewrites requests for
// the hosts below to this same-origin relay. Only these hosts are relayed,
// including after a redirect, so the route is not an open proxy.
//
// The list covers every tours.image host that sends no
// Access-Control-Allow-Origin (hosts that do are fetched directly). Keep it in
// sync with relayHosts in web/index.html.
const RELAY_HOSTS = new Set([
  'image.lichess.org',
  'image.lichess1.org',
  'chessever.com',
  'www.chessever.com',
  'marketing.chess.com',
  'saintlouischessclub.org',
  'aicf.in',
  'ruchess.ru',
  'www.pucharpolskiamatorow.pl',
]);
// Shared hosts where only one bucket is relayed.
const RELAY_PREFIXES = [
  { host: 'storage.googleapis.com', path: '/cdn.chessmanager.com/' },
  // The FIDE calendar's event pictures (calendar_events.image_url).
  { host: 'calendar.fide.com', path: '/event_photos/' },
];
// image.lichess1.org now answers every request with a 301 to the same path on
// image.lichess.org; going there directly saves a round trip per image.
const HOST_ALIASES = { 'image.lichess1.org': 'image.lichess.org' };
// Event and player images are replaced under a new URL rather than edited in
// place (Lichess signs each one), so the edge and the browser keep them a week.
const CACHE_SECONDS = 7 * 86400;

// Keep configuration private: workerd validates named exports as entrypoints.
const MOUNT_HOST = 'chessever.com';
const MOUNT = '/webapp';

// web/_headers is not applied to responses this script returns, including
// assets it fetches through env.ASSETS, so the same policy is set here.
// See web/_headers for why the page needs it.
const ASSET_HEADERS = {
  'Document-Isolation-Policy': 'isolate-and-credentialless',
};
// scripts/build_web.sh builds with --web-content-hash: main.dart.* and every
// file under assets/ carry a hash of their content, so a new build gets new
// names and a browser may keep each file for a year without asking again.
// Everything else (index.html, which names the current hashes) keeps the
// default revalidate-every-time caching, so a deploy is seen on the next load.
//
// A build file that is not in this deploy (a hashed name asked for by a tab
// still running an older build) must be a 404 that is never stored: the SPA
// fallback would answer index.html with a 200, and a browser would keep that
// HTML under the name for a year, including after a later build brings the
// same file back. The few plain-named copies build_web.sh adds for packages
// that load a file by its path (loaded_by_name) keep the default caching.
const BUILD_PATH = /^\/(?:main\.dart\.[^/]+|assets\/.+)$/;
const HASHED_NAME = /\.[0-9a-f]{8}(?:\.[A-Za-z0-9]+)?$/;
const IMMUTABLE = 'public, max-age=31536000, immutable';
// The shared database worker, which every start waits for. Its name must not
// change (scripts/build_web.sh, 5b), so it is asked for once a day.
const DATABASE_WORKER = '/sqflite_sw.js';
const DATABASE_WORKER_CACHE = 'public, max-age=86400';

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    // The three web hosts share a build. Only the public, canonical routes
    // below may serve opening documents. Direct file paths stay private.
    if (url.pathname.startsWith('/_book/')) return new Response(null, { status: 404 });
    if (env.WEB_APEX_CUTOVER === '1' && url.hostname === MOUNT_HOST) {
      return serveApex(request, url, env, ctx);
    }
    if (url.hostname === MOUNT_HOST) {
      return serveMounted(request, url, env, ctx);
    }
    return route(request, url, env, ctx);
  },
};

function eventsUnavailable() {
  return Response.json({ error: 'Events are temporarily unavailable', retryable: true }, {
    status: 503,
    headers: { 'Retry-After': '2', 'Cache-Control': 'no-store' },
  });
}

// The two use-case guides have no index page of their own; the bare path
// would otherwise reach the website's unstyled 404.
const APEX_REDIRECTS = new Map([['/use-cases', '/use-cases/game-analysis']]);

async function serveApex(request, url, env, ctx) {
  // Before anything that asks a backend.
  const limited = await shapBotLimit(request, url, env);
  if (limited) return limited;

  const alias = publicRedirect(request, url, { apex: true });
  if (alias) return alias;

  const path = url.pathname;
  if (isDocumentRequest(request) && ['/sitemap.xml', '/video-sitemap.xml', '/author-sitemap.xml', '/robots.txt'].includes(path)) {
    return discoveryFile(request, url, env);
  }
  // The opening pages have their own documents, apart from the app.
  if (openingsOn(env)) {
    if (isBookPath(path)) return openings(request, env, ctx);
    const opening = isDocumentRequest(request) && openingAlias(url);
    if (opening) return opening;
  }
  // Public profiles never mint a click until the visitor chooses to join.
  const profile = /^\/@([a-z][a-z0-9_]{2,23})\/?$/i.exec(path);
  if (profile && ['GET', 'HEAD'].includes(request.method)) {
    return env.RANKINGS_SITE.fetch(new Request(
      url.origin + '/api/friends/profile?username=' + profile[1].toLowerCase(), request));
  }
  const friend = /^\/r\/([2-9a-hj-km-np-z]{8}|[a-f0-9]{32}|[a-z][a-z0-9_]{2,23})\/?$/i.exec(path);
  if (friend && ['GET', 'HEAD'].includes(request.method)) {
    return env.RANKINGS_SITE.fetch(new Request(
      url.origin + '/api/friends/click?code=' + friend[1].toLowerCase(), request));
  }
  const moved = APEX_REDIRECTS.get(path.replace(/\/$/, ''));
  if (moved && (request.method === 'GET' || request.method === 'HEAD')) {
    return new Response(null, { status: 301, headers: { Location: moved + url.search } });
  }
  // First-party Learn tutorial, including the byte-range requests used by video players.
  if (path === '/videos/learn/favorite-player-news.mp4') return serveAsset(request, env);
  if (path === '/rankings-history/match') return friendMatch(request, env);
  // Both frames and their monthly data are app assets, including JSON
  // requests without a document Accept header. Let the edge compress them.
  if (path.startsWith('/rankings-history/')) {
    const response = await serveAsset(request, env);
    if (response.ok || response.status === 304) {
      response.headers.set('Cache-Control', 'public, max-age=0, must-revalidate');
    }
    return response;
  }
  if (path === GIFT_CHECKOUT_PATH || path.startsWith('/api/signin-preview/') ||
      path.startsWith('/_rankings/') || path === '/_img' ||
      path.startsWith(BROADCAST_RELAY_PREFIX) || BUILD_PATH.test(path)) {
    return route(request, url, env, ctx);
  }
  // The website owns the event API. Its shared public reads are kept here
  // too, served stale while one read refreshes them (event_api_cache.js).
  // Skip the static asset lookup so a slow asset read cannot block them.
  if (path === '/api/live' && request.method === 'GET') return liveFeed(env, ctx);
  if (path.startsWith(LIVE_ROUND_PREFIX) && request.method === 'GET') return liveRound(env, ctx, path);
  if (path === EVENT_TOURS_PATH && request.method === 'GET') return eventTours(env, ctx, url);
  if (path.startsWith('/api/events/')) {
    const start = Date.now();
    let upstream;
    try {
      upstream = await cachedEventApi(request, env.RANKINGS_SITE, ctx, undefined, {
        crawler: isCrawlerRequest(request),
      });
    } catch (error) {
      // A cold read that times out or throws (with no last good entry to
      // fall back to) must not escape as Cloudflare's 1101 error page. The
      // app retries a retryable 503 on its own.
      console.error('event api read failed', path, error?.message ?? error);
      return eventsUnavailable();
    }
    // Off switch for the globe on the Events page (docs/agents/web.md): said in
    // the list the apps read anyway, so nobody pays a request for it.
    let body = upstream.body;
    if (env.EVENTS_GLOBE === 'off' && path === '/api/events/directory' && upstream.ok) {
      const text = await upstream.text();
      body = text.startsWith('{"') ? '{"globe":false,' + text.slice(1) : text;
    }
    const response = new Response(body, upstream);
    if (body !== upstream.body) response.headers.delete('Content-Length');
    // Keep the site's cache hit/miss and measure time to upstream headers.
    response.headers.append('Server-Timing', `event-api;dur=${Date.now() - start}`);
    return response;
  }
  // Pricing, founding-seat inventory and Stripe checkout are owned by the
  // website Worker; bypass static-asset lookup so GETs never wait on ASSETS.
  if (path === '/api/pricing' || path === '/api/lifetime-seats' || path === '/api/stripe-checkout') {
    return env.RANKINGS_SITE.fetch(request);
  }
  if (isDocumentRequest(request)) {
    // The 3D and immersive iframe uses a directory URL for relative assets.
    // Apex disables HTML handling, so request the bundle's index explicitly.
    if (/^\/board-3d\/[0-9a-f]{16}\/$/.test(path)) {
      const index = new URL(url);
      index.pathname += 'index.html';
      return serveAsset(new Request(index, request), env);
    }
    const event = await legacyEventsRedirect(request, url, env.RANKINGS_SITE, { apex: true });
    if (event) return event;
    if (isApexAppPage(url)) {
      if (path !== '/' && path.endsWith('/')) {
        return new Response(null, { status: 308, headers: { Location: path.slice(0, -1) + url.search } });
      }
      return serveAppDocument(new Request(new URL('/index.html', url), request), url, env, ctx);
    }

    // With SPA fallback disabled here, a real file can be served directly
    // and a missing asset can reach the website's own static assets or 404.
    const asset = await serveAsset(request, env);
    if (asset.status !== 404) return asset;
    await asset.body?.cancel();
  }

  return env.RANKINGS_SITE.fetch(request);
}

async function route(request, url, env, ctx) {
  if (url.pathname === '/api/live' && request.method === 'GET') return liveFeed(env, ctx);
  if (url.pathname.startsWith(LIVE_ROUND_PREFIX) && request.method === 'GET') return liveRound(env, ctx, url.pathname);
  if (url.pathname === EVENT_TOURS_PATH && request.method === 'GET') return eventTours(env, ctx, url);
  if (url.pathname.startsWith('/api/billing/')) return billingRead(request, env);
  // The apex already forwards these APIs to the website. On the legacy
  // and UAT hosts use their own website binding instead of the SPA fallback.
  if (url.pathname === '/api/lifetime-seats') {
    if (request.method !== 'GET') return new Response(null, { status: 405 });
    return env.RANKINGS_SITE.fetch(new Request('https://chessever.com/api/lifetime-seats', {
      headers: { Accept: 'application/json' }, redirect: 'manual',
    }));
  }
  if (url.pathname === '/api/pricing' || url.pathname === '/api/stripe-checkout') {
    const checkout = url.pathname === '/api/stripe-checkout';
    if (request.method !== (checkout ? 'POST' : 'GET')) {
      return new Response(null, { status: 405 });
    }
    if (checkout && request.headers.get('Origin') !== url.origin) {
      return new Response(null, { status: 403 });
    }
    const headers = new Headers({ Accept: 'application/json' });
    const country = request.headers.get('Cookie')?.match(/(?:^|;\s*)(chessever_pricing_country=[^;]{1,512})(?:;|$)/)?.[1];
    if (country) headers.set('Cookie', country);
    if (checkout) {
      const auth = request.headers.get('Authorization');
      if (!auth) return new Response(null, { status: 401 });
      headers.set('Authorization', auth);
      headers.set('Content-Type', 'application/json');
    }
    const response = await env.RANKINGS_SITE.fetch(new Request('https://chessever.com' + url.pathname, {
      method: request.method, headers, body: request.body, redirect: 'manual',
      cf: request.cf, duplex: 'half',
    }));
    if (checkout && url.hostname === 'uat.app.chessever.com' && response.status < 400) {
      // Never hand a live payment URL to a tester if UAT shares a backend.
      const body = await response.clone().json().catch(() => null);
      if (!/^https:\/\/checkout\.stripe\.com\/c\/pay\/cs_test_[a-zA-Z0-9]+(?:[?#]|$)/.test(body?.url)) {
        return Response.json({ message: 'Stripe sandbox checkout is unavailable on UAT.' },
          { status: 502, headers: { 'Cache-Control': 'no-store' } });
      }
    }
    return response;
  }
  if (url.pathname === GIFT_CHECKOUT_PATH) {
    return relayGiftCheckout(request, url, env.RANKINGS_SITE);
  }
  if (url.pathname.startsWith('/api/signin-preview/')) {
    return handleSignInPreview(request, env, ctx);
  }
  if (url.pathname === '/_rankings/app-ratings') return appRatings(request, ctx);
  if (url.pathname.startsWith('/_rankings/')) {
    return relayRankings(request, url, env.RANKINGS_SITE, env.RANKING_SEARCH_LIMITER, ctx);
  }
  if (url.pathname === '/_img') return relayImage(request, url, ctx);
  if (url.pathname.startsWith(BROADCAST_RELAY_PREFIX)) {
    return relayBroadcastStreams(request, url);
  }
  const path = url.pathname.replace(/\/$/, '');
  if (url.hostname !== MOUNT_HOST && isDocumentRequest(request) &&
      requiresWebsite(path, url.searchParams)) {
    return Response.redirect(`https://${MOUNT_HOST}${path}${url.search}`, 307);
  }
  return publicRedirect(request, url) ??
    await legacyEventsRedirect(request, url, env.RANKINGS_SITE) ??
    serveAppDocument(request, url, env, ctx);
}

// Fetch the existing stylesheet while the preview is still arriving. Keep
// the ordinary link in appShell and reserve the notice's position on browsers
// that cannot run Flutter before the first body chunk is ready.
// A cold player document's head: the name the address spells, until the
// profile's own head is at the edge.
function playerFallbackHead(player) {
  const source = new URL(player.canonical);
  const name = source.pathname.split('/')[2].split('-').filter(Boolean)
    .map(word => word[0].toUpperCase() + word.slice(1)).join(' ');
  return fallbackHead({ source, title: `${name} - Chess Player Profile`, canonical: player.canonical });
}

const SCREEN_WAIT_MS = 60;

// A first screen the edge holds goes out with the document, whole, so it is
// compressed. One that must be read first follows the loader in the stream,
// as a country's table does: the app's download never waits for it.
async function screenDocument(shell, marker, screen, asset, path, summary = '') {
  const slot = shell.indexOf(marker) + marker.length;
  const [start, end] = [shell.slice(0, slot), shell.slice(slot)];
  const drawn = await Promise.race([screen, new Promise(resolve => setTimeout(resolve, SCREEN_WAIT_MS))]);
  if (drawn === '') {
    return documentHeaders(new Response(summary ? preparePreview(start) + summary + end : shell, asset));
  }
  const ready = start.replace('<body>', () => (path.startsWith('/games/') ? '<link rel="preload" href="pieces.css" as="style">' : '') +
    '<body data-public-preview>');
  if (drawn) return documentHeaders(new Response(ready + drawn + end, asset));
  const encoder = new TextEncoder();
  const response = previewHeaders(new Response(new ReadableStream({
    start(controller) { controller.enqueue(encoder.encode(ready)); },
    async pull(controller) {
      controller.enqueue(encoder.encode((await screen || summary || '') + end));
      controller.close();
    },
  }), { status: asset.status, headers: asset.headers, encodeBody: 'manual' }));
  response.headers.set('Cache-Control', 'private, no-cache, no-transform');
  return response;
}

function preparePreview(shell) {
  return shell.replace('<body>', '<body data-public-preview>')
    .replace('<script id="chessever-appearance">', tag =>
      '<link rel="preload" href="ssr.css" as="style">\n  ' + tag);
}

async function serveAppDocument(request, url, env, ctx) {
  // Resolve HEAD through the same route as GET, but never start a preview read.
  const head = request.method === 'HEAD';
  const routeRequest = head ? new Request(url, { headers: request.headers }) : request;
  const publicRoute = !url.searchParams.has('code') && env.RANKINGS_SITE;
  const event = publicRoute && eventDocument(routeRequest, url);
  const player = !event && publicRoute && playerDocument(routeRequest, url);
  const page = !event && !player && pageDocument(routeRequest, url);
  if (!event && !player && !page) {
    const asset = await serveAsset(request, env, url.pathname.replace(/\/$/, ''));
    // Private app links and OAuth returns can bypass the public page parser.
    if (asset.headers.get('Content-Type')?.startsWith('text/html') &&
        (url.searchParams.has('code') || /^\/(?:app(?:\/|$)|my-prep(?:\/|$))/.test(url.pathname))) {
      asset.headers.set('X-Robots-Tag', 'noindex, follow');
    }
    return asset;
  }

  const canonical = (event || player || page).canonical;
  const documentPath = url.pathname.replace(/\/$/, '');
  const crawler = isCrawlerRequest(request);

  // Country standings also stream a live table to browsers below.
  const live = page?.path === '/live';
  const renderPreview = crawler || live || Boolean(page?.watchEmbed || page?.authorId);
  // A phone's own first screen, started beside everything below.
  const screen = head || renderPreview ? null : phoneScreen(request, url,
    event || (documentPath === '/app/events' && !url.search ? eventDocument(routeRequest, new URL('/events', url)) : null),
    env, ctx, cachedEventSite(env.RANKINGS_SITE, ctx));
  const publicPage = event
    ? { path: documentPath, source: eventSource(url, event), canonical: event.canonical, title: 'Chess Events', metadataOnly: true,
      // Keep the player list and coverage pages distinct from Games and Standings.
      ...(event.view === 'players' || (event.section === 'games' && event.view !== 'games')
        ? { shareUrl: event.canonical } : {}) }
    : page?.source ? { ...page, metadataOnly: !renderPreview } : null;
  const contest = page?.path === contestPath;
  if (!contest && !renderPreview && !publicPage && !player && !page?.period) {
    const asset = await serveAsset(request, env, documentPath);
    if (page?.noindex) asset.headers.set('X-Robots-Tag', 'noindex, follow');
    asset.headers.append('Vary', 'User-Agent');
    return asset;
  }

  // The preview can change even when index.html itself is unchanged.
  const headers = new Headers(request.headers);
  headers.delete('If-None-Match');
  headers.delete('If-Modified-Since');
  const asset = await serveAsset(new Request(request, { headers }), env, documentPath);
  if (!asset.ok || !asset.headers.get('Content-Type')?.startsWith('text/html')) return asset;

  // Only the app's small, fixed index.html asset is read here. Send the loader
  // as its own chunk so a slow catalog response cannot hold up Flutter startup.
  let shell = head ? '' : await asset.text();
  if (page?.period || contest) {
    shell = shell.replace(/<meta name="description"[^>]*>/, '')
      .replace('<title>ChessEver</title>',
        `<title>${page.title.replaceAll('&', '&amp;')}</title>\n${homeHead(page)}`);
  }
  const marker = '<div id="public-page-preview">';
  const offset = shell.indexOf(marker);
  if (offset < 0 && !head) return new Response(shell, asset);

  // The shared shell's indexing policy must not override the public route.
  // Missing documents receive their own robots policy after the lookup.
  if (canonical && !page?.noindex) asset.headers.delete('X-Robots-Tag');
  if (canonical && !asset.headers.has('Link')) asset.headers.append('Link', `<${canonical}>; rel="canonical"`);
  if (page?.noindex) asset.headers.set('X-Robots-Tag', 'noindex, follow');
  asset.headers.append('Vary', 'User-Agent');
  if (head) {
    if (event?.view) {
      const seo = await tabVerdict(event);
      if (seo) asset.headers.set('Link', `<${tabCanonical(event, seo)}>; rel="canonical"`);
    }
    return previewHeaders(new Response(null, asset));
  }

  if (contest) {
    shell = preparePreview(shell).replace(marker, () => marker + contestMarkup(page));
    return documentHeaders(new Response(shell, asset));
  }

  // Start the catalog read alongside the Next.js metadata read. The latter
  // is shared with the archive preview and never forwards browser cookies.
  // An event page's head is kept at the edge (metadata_cache.js): reading it
  // from Next took about 2 s and held the whole document.
  const site = env.RANKINGS_SITE && cachedEventSite(env.RANKINGS_SITE, ctx, { crawler });
  const country = env.RANKINGS_SITE && countryPage(page, shell);
  const phone = !crawler && env.PHONE_SCREEN !== 'off' && isPhone(request);
  const standings = country && countryPreview(country, page, url.origin, env.RANKINGS_SITE, ctx, crawler, phone);
  if (country && !crawler) {
    shell = (phone ? shell : preparePreview(shell)).replace('var streamedCountry = null;', () =>
      'var streamedCountry = ' + JSON.stringify(country.resource) + ';');
  }
  // Keep the route title and canonical if the separate Next metadata read fails.
  const countryHead = country && `<title>${escape(country.title)} | ChessEver</title>` +
    `<link rel="canonical" href="${escape(country.source.href)}">` +
    `<meta name="description" content="${escape(country.description)}">`;
  // The phone's Events link opens the same list as /events.
  const appEvents = !crawler && publicPage?.metadataOnly && isAppEventsHeadPath(publicPage.source.pathname);
  // A browser never waits for a head the edge does not hold yet (Next took
  // 2-5 s): it gets the route's own title now, and the read fills the cache.
  // Without an edge cache there is nothing to fill, so it reads as before.
  const browserHead = crawler || !publicPage || !globalThis.caches?.default ? undefined
    : { head: fallbackHead(appEvents ? { ...publicPage, title: 'Chess Events' } : publicPage) };
  // A browser's player document takes the profile's head and its preview
  // header from the edge too; a cold one gets the name from the address.
  const playerHead = player && !crawler && globalThis.caches?.default
    ? { head: playerFallbackHead(player), markup: '' } : undefined;
  const document = live ? liveDocument(env, ctx, page)
    : page?.authorId ? loadAuthorDocument(env, page)
    : page?.headToHead ? loadHeadToHeadDocument(env, page, ctx, !crawler)
    : page?.history || page?.local ? loadPageDocument(null, publicPage)
    : country ? cachedPageHead('country', country.source,
    () => loadPageDocument(env.RANKINGS_SITE, { ...page, source: country.source, metadataOnly: true }),
    ctx, globalThis.caches?.default, crawler ? undefined : { head: countryHead })
    : player ? (crawler ? loadPlayerDocument(env.RANKINGS_SITE, player, false)
      : cachedPageHead('player', new URL(player.canonical),
        () => loadPlayerDocument(env.RANKINGS_SITE, player, true), ctx, globalThis.caches?.default, playerHead))
    : event ? cachedEventHead(publicPage.source, () => loadPageDocument(env.RANKINGS_SITE, publicPage), ctx,
      globalThis.caches?.default, browserHead, crawler)
      // A browser's Watch page needs only the head; crawlers still read the
      // rendered body, which is never stored.
      : !crawler && publicPage?.metadataOnly && isWatchHeadPath(publicPage.source.pathname)
        ? cachedPageHead('watch', publicPage.source, () => loadPageDocument(env.RANKINGS_SITE, publicPage), ctx,
          globalThis.caches?.default, browserHead)
        : appEvents
          ? cachedPageHead('page', publicPage.source, () => loadPageDocument(env.RANKINGS_SITE, publicPage), ctx,
            globalThis.caches?.default, browserHead)
          // Every other browser page (/app/*, openings, ...) reads only the
          // head, keyed by its own path (the share URL is part of it) and the
          // query the website is asked with. A raw query would make every
          // click id from a social or ad link its own cold entry.
          : !crawler && publicPage?.metadataOnly
            ? cachedPageHead('document', documentPath.startsWith('/players/')
              ? publicPage.source : new URL(documentPath + publicPage.source.search, url.origin),
              () => loadPageDocument(env.RANKINGS_SITE, publicPage), ctx, globalThis.caches?.default, browserHead)
            : publicPage || !page.period ? loadPageDocument(env.RANKINGS_SITE, publicPage ?? page, env) : null;
  const eventMarkup = crawler && event ? loadEventDocument(site, event, document, ctx, env) : null;
  let summary = '';
  if (publicPage || player || page?.authorId) {
    let result = await document;
    // A 200 response with only a robots tag can be a failed metadata
    // render. Trust a confirmed catalog page, never override a 404 or 410.
    if (event && result.missing && !result.status) {
      const preview = await (eventMarkup || loadEventDocument(site, event, document, ctx, env));
      if (preview.markup) {
        result = { head: fallbackHead({ ...publicPage, title: preview.seo?.name || publicPage.title }) };
      }
    }
    if (result.status === 503) {
      asset.headers.delete('Link');
      asset.headers.set('Retry-After', '300');
      return previewHeaders(new Response(shell, { status: 503, headers: asset.headers }));
    }
    // A complete article is already readable. Flutter would replace it with
    // a viewport-sized canvas before a crawler can capture the full page.
    if (live) shell = preparePreview(shell);
    if (crawler && (result.newsDocument || live || page?.headToHead)) {
      shell = shell.replace(/<body(?: data-public-preview)?>/, '<body data-news-document>')
        .replace(/<script id="flutter-bootstrap">[\s\S]*?<\/script>/, '');
    }
    let { canonical: target, robots } = result;
    // The country preview streams its CollectionPage with the visible rows. There is
    // no FAQ in the app preview, so only retain the upstream breadcrumbs.
    const schema = country?.description ? result.schema?.filter(node => node['@type'] === 'BreadcrumbList') : result.schema;
    let card = result.head || (crawler && publicPage && !result.missing &&
      (countryHead || (!result.skipCard && fallbackHead(publicPage))));
    // Only tab previews need their content before committing the headers.
    // The directory and landing page still stream immediately.
    if (event?.view && !result.missing) {
      const seo = await tabVerdict(event, eventMarkup, ctx);
      ({ head: card, canonical: target, robots } = eventTabHead(event, result, card || fallbackHead(publicPage), seo));
    }
    if (country?.description && crawler && card) {
      // Crawlers already wait for the table. Use its description even if a
      // new list arrived during the independently cached head's lifetime.
      const { description } = await standings;
      card = card.replace(/(<meta (?:name|property)="(?:og:|twitter:)?description" content=")[^"]*"/g,
        (_, start) => start + escape(description) + '"');
    }
    if (target) asset.headers.set('Link', `<${target}>; rel="canonical"`);
    if (robots) asset.headers.set('X-Robots-Tag', robots);
    if (!crawler && event) summary = eventSummary(event, url.searchParams, result);
    if (card || schema?.length) {
      let metadata = card || '<title>ChessEver</title>';
      if (card) shell = shell.replace(/<meta name="description"[^>]*>/, '');
      if (card && card.includes('name="theme-color"')) shell = shell.replace(/<meta name="theme-color"[^>]*>/, '');
      if (schema?.length) {
        const json = JSON.stringify({ '@context': 'https://schema.org', '@graph': schema }).replaceAll('<', '\\u003c');
        metadata += `<script type="application/ld+json">${json}</script>`;
      }
      shell = shell.replace('<title>ChessEver</title>', () =>
        `<!--public-seo-start-->${metadata}<!--public-seo-end-->`);
    }
    if (result.missing) {
      asset.headers.delete('Link');
      if (country) {
        const { markup } = await standings;
        shell = preparePreview(shell).replace(marker, () => marker + markup);
      }
      return previewHeaders(new Response(shell, { status: result.status ?? asset.status, headers: asset.headers }));
    }
    // Only plain overview URLs use the lightweight public header. Leave
    // auth callbacks and deep links with query parameters to Flutter.
    if (!crawler && player && !url.search) summary = result.markup;
    // A phone's own screen comes first; this one stands in if it fails.
    if (summary && !screen) shell = preparePreview(shell).replace(marker, () => marker + summary);
  }
  if (!renderPreview && !country) {
    // Name this page's first Events read so index.html can start it while
    // Flutter loads, instead of after the app's first frame. The bare phone
    // link reads the default Current list, as /events does.
    const firstRead = event?.endpoint ?? (appEvents && documentPath === '/app/events' && !url.search
      ? eventDocument(routeRequest, new URL('/events', url))?.endpoint : null);
    if (firstRead) {
      shell = shell.replace('<head>', () =>
        `<head>\n  <meta name="chessever-events-api" content="${escape(firstRead.href)}">`);
    }
    if (screen) return screenDocument(shell, marker, screen, asset, documentPath, summary);
    // One whole document: let the edge compress it (about 85 KB to 20 KB).
    return documentHeaders(new Response(shell, asset));
  }
  if (country && phone) return screenDocument(shell, marker, standings.then(result => result.markup), asset, documentPath);
  const slot = shell.indexOf(marker) + marker.length;
  // Tell a fast Flutter startup which public read is already in flight.
  // Leave the loader in the first chunk, even when the directory is slow.
  const pending = event?.endpoint.pathname === '/api/events/directory' &&
    event.endpoint.searchParams.get('status') === 'current';
  // Home sends its heading and description with the loader; only the event
  // cards wait for the directory.
  const home = page?.period ? homePageParts(page) : null;
  const markup = country ? standings.then(result => result.markup) : event ? eventMarkup.then(preview => preview.markup || '')
    : home ? loadHomeCards(site, page)
      : document.then(result => result.markup);
  const encoder = new TextEncoder();
  const response = new Response(new ReadableStream({
    start(controller) {
      controller.enqueue(encoder.encode(pending
        ? shell.slice(0, slot - 1) + ` data-directory-api="${escape(event.endpoint.href)}">`
        : shell.slice(0, slot) + (home?.before ?? '')));
    },
    async pull(controller) {
      controller.enqueue(encoder.encode(await markup + (home?.after ?? '') + shell.slice(slot)));
      controller.close();
    },
  }), { status: asset.status, headers: asset.headers, encodeBody: 'manual' });
  return previewHeaders(response);
}

function previewHeaders(response) {
  // Avoid edge recompression buffering the loader chunk until the next write.
  response.headers.set('Cache-Control', 'no-store, no-transform');
  for (const header of ['ETag', 'Last-Modified', 'Content-Length', 'Content-Encoding']) {
    response.headers.delete(header);
  }
  response.headers.set('Content-Encoding', 'identity');
  return response;
}

// A document sent whole. Cloudflare compresses it for the browser, which a
// streamed preview cannot allow (no-transform, identity) without the edge
// holding its loader chunk back. Each one is built for its request, so the
// browser revalidates rather than reusing it.
function documentHeaders(response) {
  response.headers.set('Cache-Control', 'private, no-cache');
  for (const header of ['ETag', 'Last-Modified', 'Content-Length', 'Content-Encoding']) {
    response.headers.delete(header);
  }
  return response;
}

function missingBuildAsset() {
  return new Response('Not found', {
    status: 404,
    headers: { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' },
  });
}

async function serveAsset(request, env, documentPath) {
  const path = new URL(request.url).pathname;
  if (path.startsWith(BR_PREFIX)) return missingBuildAsset();
  // Off switch for the shader preparation (web/shader-prep), as a Worker secret
  // so that it needs no build: docs/agents/web.md.
  if (path === '/shader-prep/list.json' && env.SHADER_PREP === 'off') {
    return new Response(null, { status: 204, headers: { 'Cache-Control': 'no-store' } });
  }
  const boot = isBootAsset(path);
  const variant = boot && await brotliVariant(request, env.ASSETS);
  const asset = variant || await env.ASSETS.fetch(request);
  const build = BUILD_PATH.test(path);
  if (build && (asset.status === 404 || asset.headers.get('Content-Type')?.startsWith('text/html'))) {
    await asset.body?.cancel();
    return missingBuildAsset();
  }
  // Keep encodeBody: 'manual' on the already compressed stream.
  const response = variant || new Response(asset.body, asset);
  for (const [name, value] of Object.entries(ASSET_HEADERS)) {
    response.headers.set(name, value);
  }
  // Keep one indexable game search canonical across mounts. At apex the requested
  // path is already mapped to /index.html for the asset fetch.
  if (documentPath === '/games/search' && isDocumentRequest(request) &&
      (asset.status === 304 || (asset.ok && asset.headers.get('Content-Type')?.startsWith('text/html')))) {
    response.headers.delete('X-Robots-Tag');
    response.headers.append('Link', '<https://chessever.com/games/search>; rel="canonical"');
  }
  if (path === DATABASE_WORKER && (asset.status === 304 ||
      (asset.ok && asset.headers.get('Content-Type')?.includes('javascript')))) {
    response.headers.set('Cache-Control', DATABASE_WORKER_CACHE);
  }
  // A 304 refreshes the stored headers, so it carries the policy too.
  if (build && HASHED_NAME.test(path) && (asset.ok || asset.status === 304)) {
    response.headers.set('Cache-Control', variant ? IMMUTABLE + ', no-transform' : IMMUTABLE);
    if (boot && !/(^|,)\s*(accept-encoding|\*)\s*(,|$)/i.test(response.headers.get('Vary') || '')) {
      response.headers.append('Vary', 'Accept-Encoding');
    }
  }
  return response;
}

// chessever.com/webapp/<path> answers what app.chessever.com/<path> answers.
async function serveMounted(request, url, env, ctx) {
  if (url.pathname !== MOUNT && !url.pathname.startsWith(`${MOUNT}/`)) {
    return new Response('Not found', { status: 404 });
  }
  const inner = new URL(url);
  inner.pathname = url.pathname.slice(MOUNT.length) || '/';
  const response = await route(new Request(inner, request), inner, env, ctx);

  // Asset handling may redirect (e.g. /index.html to /); keep it mounted.
  const location = response.headers.get('Location');
  if (location?.startsWith('/') && !location.startsWith('//')) {
    const mounted = new Response(response.body, response);
    mounted.headers.set('Location', `${MOUNT}${location}`);
    return mounted;
  }
  if (!response.headers.get('Content-Type')?.startsWith('text/html')) {
    return response;
  }
  return new HTMLRewriter()
    .on('base', {
      element(base) {
        base.setAttribute('href', `${MOUNT}/`);
      },
    })
    .transform(response);
}

const MAX_REDIRECTS = 3;
// Keep slow or hung image origins from wedging browser/Worker sockets.
const IMAGE_RELAY_TIMEOUT_MS = 10_000;

// Only https on the default port, an allowlisted host, and no credentials.
function allowedTarget(target) {
  return target.protocol === 'https:' && target.port === '' &&
    target.username === '' && target.password === '' &&
    (RELAY_HOSTS.has(target.hostname) ||
      RELAY_PREFIXES.some((p) =>
        target.hostname === p.host && target.pathname.startsWith(p.path)));
}

async function relayImage(request, url, ctx) {
  if (request.method !== 'GET') return new Response(null, { status: 405 });

  let target;
  try {
    target = new URL(url.searchParams.get('u') ?? '');
  } catch {
    return new Response('Bad image URL', { status: 400 });
  }
  if (!allowedTarget(target)) {
    return new Response('Image host not allowed', { status: 403 });
  }
  const alias = HOST_ALIASES[target.hostname];
  if (alias) target.hostname = alias;

  const cache = caches.default;
  // Keyed by the canonical target, so both Lichess hostnames share entries.
  const cacheKey = new Request(
    `${url.origin}/_img?u=${encodeURIComponent(target.href)}`);
  const cached = await cache.match(cacheKey);
  if (cached) return cached;

  // Redirects are followed by hand so every hop must pass the same allowlist;
  // an open redirect on a relayed host cannot point the relay elsewhere.
  let upstream;
  for (let hop = 0; ; hop++) {
    try {
      upstream = await fetch(target.toString(), {
        redirect: 'manual',
        signal: AbortSignal.timeout(IMAGE_RELAY_TIMEOUT_MS),
        // Some hosts' bot protection refuses a request with no User-Agent.
        headers: {
          Accept: 'image/*',
          'User-Agent': 'Mozilla/5.0 (compatible; ChessEverImageRelay/1.0; +https://chessever.com)',
        },
        cf: { cacheEverything: true, cacheTtl: CACHE_SECONDS },
      });
    } catch (error) {
      const timedOut = error?.name === 'TimeoutError' || error?.name === 'AbortError';
      return new Response(timedOut ? 'Image upstream timed out' : null, {
        status: timedOut ? 504 : 502,
        headers: { 'Cache-Control': 'no-store' },
      });
    }
    if (upstream.status < 300 || upstream.status >= 400) break;
    const location = upstream.headers.get('Location');
    await upstream.body?.cancel();
    if (!location || hop >= MAX_REDIRECTS) {
      return new Response(null, { status: 502, headers: { 'Cache-Control': 'no-store' } });
    }
    try {
      target = new URL(location, target);
    } catch {
      return new Response(null, { status: 502, headers: { 'Cache-Control': 'no-store' } });
    }
    if (!allowedTarget(target)) {
      return new Response('Image host not allowed', { status: 403 });
    }
  }
  const type = upstream.headers.get('Content-Type') ?? '';
  if (!upstream.ok) {
    await upstream.body?.cancel();
    return new Response(null, { status: upstream.status, headers: { 'Cache-Control': 'no-store' } });
  }
  if (!type.startsWith('image/')) {
    await upstream.body?.cancel();
    return new Response(null, { status: 415, headers: { 'Cache-Control': 'no-store' } });
  }

  const response = new Response(upstream.body, {
    headers: {
      'Content-Type': type,
      'Cache-Control': `public, max-age=${CACHE_SECONDS}`,
      'X-Content-Type-Options': 'nosniff',
      // The app reads these bytes through fetch, which this header does not
      // affect. It stops an SVG opened directly at /_img from running script
      // in the app's origin, where the Supabase session lives.
      'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; sandbox",
    },
  });
  ctx.waitUntil(cache.put(cacheKey, response.clone()));
  return response;
}

// The Board pane's live-stream panel reads the editor-curated stream list
// from the public broadcast API. That API only sends CORS headers to
// chessever.com, so the web build reads it through this origin instead
// (broadcastApiWebRelayPath in lib/desktop/services/broadcast_video_streams.dart).
// Only read-only video-streams and Watch endpoints are relayed, with no
// cookies or credentials forwarded, so the route is not an open proxy.
const BROADCAST_RELAY_PREFIX = '/_broadcast/';
const BROADCAST_API_ORIGIN = 'https://api.broadcast.chessever.com';
// /_broadcast/api/broadcast/<tourId>/video-streams
// /_broadcast/api/broadcast/round/<roundId>/video-streams
const BROADCAST_STREAMS_PATH =
  /^\/_broadcast(\/api\/broadcast\/(?:round\/)?[A-Za-z0-9_-]{1,64}\/video-streams)$/;
const WATCH_INDEX_PATH = '/_broadcast/api/broadcast/watch-index';
const WATCH_SCOPE_PATH =
  /^\/_broadcast(\/api\/broadcast\/watch\/(?:group|tour|round)\/[A-Za-z0-9_-]{1,200})$/;

async function relayBroadcastStreams(request, url) {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  let path;
  if (url.pathname === WATCH_INDEX_PATH) {
    const after = url.searchParams.get('after') ?? '';
    if (!/^\d{1,15}$/.test(after) || url.searchParams.size !== 1) {
      return new Response('Invalid cursor', { status: 400 });
    }
    path = `/api/broadcast/watch-index?after=${after}`;
  } else {
    const match = BROADCAST_STREAMS_PATH.exec(url.pathname) ?? WATCH_SCOPE_PATH.exec(url.pathname);
    if (!match || url.search !== '') return new Response('Not found', { status: 404 });
    path = match[1];
  }
  let upstream;
  try {
    upstream = await fetch(`${BROADCAST_API_ORIGIN}${path}`, {
      method: request.method,
      redirect: 'manual',
      headers: { Accept: 'application/json' },
    });
  } catch {
    return new Response(null, { status: 502 });
  }
  if (upstream.status >= 300 && upstream.status < 400) {
    return new Response(null, { status: 502 });
  }
  const headers = {
    'Content-Type': upstream.headers.get('Content-Type') ?? 'application/json',
    'X-Content-Type-Options': 'nosniff',
  };
  const cacheControl = upstream.headers.get('Cache-Control');
  if (cacheControl) headers['Cache-Control'] = cacheControl;
  return new Response(upstream.body, { status: upstream.status, headers });
}
