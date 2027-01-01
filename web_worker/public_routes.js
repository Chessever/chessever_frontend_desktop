import { headToHeadPath, headToHeadPaths } from './head_to_head_paths.js';

// Canonical destinations carried by Flutter. The apex Worker sends the other
// requests to the website so indexed detail pages, feeds and APIs stay live.
const SITE_PAGES = new Set([
  '/about', '/faq', '/privacy-policy', '/terms-of-use', '/apps',
  '/followchess-alternative', '/chessbase-alternative', '/watch',
  '/live', '/watch/about', '/watch/creators', '/learn', '/events/chesscom', '/premium',
  '/gift', '/desktop', '/mobile', '/download', '/download/app',
  '/fide-chess-player-profiles', '/use-cases/chess-opening-training',
  '/use-cases/game-analysis', '/mcp/setup', '/tui',
]);

const WORKSPACE_PAGES = new Set([
  '/', '/home', '/events', '/analysis', '/games/search', '/collections',
  '/books', '/folders', '/databases', '/players', '/favorites', '/countrymen',
  '/rankings', '/chess-players', '/memorial', '/library', '/settings', '/news',
  '/rankings/time-machine', '/rankings/game', '/head-to-head',
  '/discovery', '/explorer', '/positions', '/search', '/botvinnik',
  '/broadcast/settings', '/how-to-use', '/play', '/reports', '/repertoire',
  '/my-likes', '/inbox', '/app/inbox', '/app/likes', '/app/reports', '/app/collections',
  '/app/repertoire', '/app/library', '/app/my-likes', '/app/settings',
  '/referrals/year-end', '/app/referrals', '/app/points', '/app/settings/board', '/app/profile', '/app/home', '/app/home/today',
  '/app/board', '/app/learn', '/app/rankings', '/app/events',
  '/app/events/current', '/app/events/past', '/app/events/upcoming',
  '/app/favorites', '/app/favorites/games', '/app/favorites/list',
  '/app/favorites/events', '/app/favorites/players', '/app/countrymen',
  '/app/countrymen/events', '/app/countrymen/games', '/app/countrymen/rankings',
  '/app/my-space/prep', '/app/my-space/library', '/app/my-space/likes',
  '/app/miniatures', '/app/explorer', '/app/positions', '/app/search',
  '/app/botvinnik', '/app/news',
]);

const CHESSCOM_ARCHIVE = '/events/chesscom';
export const CHESSCOM_DEFAULT_YEAR = '2026';
const CHESSCOM_SERIES = new Set([
  'titled-tuesday', 'thursday', 'freestyle-friday', 'bullet-brawl', 'chesscom-open',
]);
const ARCHIVE_VIEWS = new Set(['results', 'earnings']);

export function chesscomArchivePath(path) {
  if (path === CHESSCOM_ARCHIVE) return { series: null, view: null };
  if (!path.startsWith(CHESSCOM_ARCHIVE + '/')) return null;
  const [first, second, ...rest] = path.slice(CHESSCOM_ARCHIVE.length + 1).split('/');
  if (rest.length) return null;
  if (['editions', 'players'].includes(first) && /^[a-z0-9][a-z0-9-]*$/.test(second ?? '')) {
    return { detail: second };
  }
  if (second === undefined && ARCHIVE_VIEWS.has(first)) return { series: null, view: first };
  if (CHESSCOM_SERIES.has(first) && (second === undefined || ARCHIVE_VIEWS.has(second))) {
    return { series: first, view: second ?? null };
  }
  return null;
}

export const COLLECTION_AUTHOR = /^\/(?:app\/)?collection-authors\/(account|credit)(?::|%3A)([a-f0-9]{32})$/i;
export const WATCH_PLAYBACK = /^\/watch\/(?:group|tour|round)\/[A-Za-z0-9_-]{1,200}\/[A-Za-z0-9_-]{1,80}$/;

// Seed discovery from the same fixed routes used by the apex router.
// The sitemap applies the document's canonical and privacy rules to each.
export function* sitemapCandidates() {
  yield* SITE_PAGES;
  yield* WORKSPACE_PAGES;
  yield* headToHeadPaths();
  yield* ['/chess-players/countries', '/countrymen/events', '/countrymen/rankings', '/databases/twic',
    '/?tab=current', '/?tab=past', '/?tab=upcoming'];
  for (const filter of ['', 'filter=fide']) {
    for (const status of ['', 'status=past', 'status=upcoming']) {
      if (filter || status) yield '/events?' + [filter, status].filter(Boolean).join('&');
    }
  }
  for (const series of ['', ...CHESSCOM_SERIES]) {
    const root = CHESSCOM_ARCHIVE + (series ? '/' + series : '');
    yield root;
    for (const view of ARCHIVE_VIEWS) yield root + '/' + view;
  }
  for (const view of ['about', 'games', 'players', 'today', 'week', 'month', 'year']) yield '/app/likes/' + view;
  for (const type of ['missed_chance', 'brilliant', 'upside_down', 'comeback', 'one_blunder',
    'great_escape', 'domination', 'squeeze', 'miniature', 'marathon']) yield '/app/reports/' + type;
  for (const group of ['super-gm', 'gm', 'im', 'fm', 'cm', 'classical', 'rapid', 'blitz']) yield '/smart-events/' + group;
  for (const letter of 'ABCDE') {
    for (let i = 0; i < 100; i++) yield '/openings/' + letter + String(i).padStart(2, '0');
  }
}

const MIGRATED_DETAILS = [
  WATCH_PLAYBACK,
  /^\/news\/(?:partners\/rookreview\/)?[1-9][0-9]{0,15}(?:\/(?!\.{1,2}$)[^/]+)?$/,
  /^\/watch\/creators\/language\/[a-z]+(?:-[a-z]+){0,4}$/,
  /^\/events\/(?!chesscom(?:\/|$))[\w~.-]+(?:\/(?:about|games|bracket|board-prizes|standings|player-standings|roster|players|results|schedule|news))?$/,
  /^\/chess-players\/[a-z0-9-]+$/,
  /^\/chess-players\/country\/[a-z0-9-]+(?:\/(?:news|games))?$/,
  /^\/player\/[^/]+\/(?:\d+(?:-reused)?|memorial-[a-f0-9]{16}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:\/(?:overview|about|games|events|news))?$/i,
  /^\/player\/(?:\d+(?:-reused)?|memorial-[a-f0-9]{16})(?:\/(?:overview|about|games|events|news))?$/,
  /^\/app\/players\/[1-9]\d{0,11}(?:\/(?:about|overview|games|events|news))?$/,
  /^\/games\/(?!\.{1,2}$)[^/]+$/,
  /^\/analysis\/.+$/,
  /^\/(?:collections|books|databases|folders)\/[^/]+$/,
  /^\/app\/(?:databases|folders)\/[^/]+$/,
  /^\/broadcast\/(?!editor$|signin$)[\w~.-]+\/(?!teams$)(?!.*\.png$)[\w~.-]+(?:\/(?:round|player|team)\/(?!.*\.png$)[^/]+)?$/,
  /^\/broadcast\/(?!editor$|signin$)(?!.*\.png$)[\w~]+$/,
  /^\/calendar\/[\w~.-]+\/[\w~.-]+$/,
  /^\/(?:favorites|countrymen|players)\/[^/]+$/,
  /^\/app\/(?:inbox|likes|reports)\/[^/]+$/,
  /^\/(?:app\/)?openings\/[A-E]\d{2}$/,
  /^\/(?:app\/)?smart-events\/(?:super-gm|gm|im|fm|cm|classical|rapid|blitz)$/,
  COLLECTION_AUTHOR,
  /^\/(?:app\/)?miniatures\/(?:about|games|players)$/,
  // The phone's Settings sections; the app opens Settings on them.
  /^\/app\/settings\/(?:engine|botvinnik|notifications|customization)$/,
];

const APEX_HUB_ALIASES = new Set([
  '/feed', '/miniatures', '/reports', '/my-prep', '/library', '/my-likes',
  '/collections', '/inbox',
]);

const PROMO_QUERY = ['promo_code', 'promo', 'discount_code', 'af_sub2'];
const ALIASES = new Map([
  ['/pricing', '/premium'],
  ['/watch-live-chess', '/watch'],
  ['/watch/streamers', '/watch/creators'],
  ['/chess-memorial', '/memorial'],
  ['/chess-players/active-player-leaders', '/chess-players/classical-rating-leaders'],
  ['/chess-players/junior-watchlist', '/chess-players/classical-junior-prospects'],
  ['/chess-players/india-rating-leaders', '/chess-players/country/india'],
  ['/chess-players/usa-rating-leaders', '/chess-players/country/united-states'],
  ['/calendar/total-chess-world-championship-tour-pilot-2026/fide-21440',
    '/calendar/total-chess-2026-pilot/fide-17694'],
  ['/calendar/fdie-world-junior-u20-championships-2027/fide-21433',
    '/calendar/fide-world-junior-u20-championships-2027/fide-21433'],
  ['/board', '/analysis'],
  ['/profile', '/app/profile'],
  ['/prep', '/players'],
  // The page's earlier name; a typed address should reach it
  // instead of the website's 404.
  ['/prepare', '/players'],
  ['/app/prepare', '/players'],
  ['/app', '/mobile'],
  ['/gtc', '/privacy-policy'],
  ['/app/home/discovery', '/discovery'],
]);

const TRACKING_QUERY = new Set([
  '_ga', 'dclid', 'fbclid', 'gbraid', 'gclid', 'igshid', 'mc_cid', 'mc_eid',
  'msclkid', 'srsltid', 'ttclid', 'twclid', 'wbraid', 'yclid',
]);
const LEGACY_CACHED_PAGES =
  /^\/(?:player|rankings|chess-players|news|calendar|about|faq|watch-live-chess|chessbase-alternative|followchess-alternative|privacy-policy|terms-of-use)(?:\/|$)/;

function cleanApexQuery(path, original) {
  if (original.has('code') || (path !== '/' && !LEGACY_CACHED_PAGES.test(path))) {
    return original;
  }
  const tracking = [...original.keys()].filter(key => {
    const normalized = key.toLowerCase();
    return normalized.startsWith('utm_') || TRACKING_QUERY.has(normalized);
  });
  if (!tracking.length) return original;
  const cleaned = new URLSearchParams(original);
  for (const key of tracking) cleaned.delete(key);
  return cleaned;
}

export function isDocumentRequest(request) {
  return request.method === 'GET' || request.method === 'HEAD';
}

export function publicRedirect(request, url, { apex = false } = {}) {
  if (!isDocumentRequest(request)) return null;
  const path = url.pathname.replace(/\/$/, '') || '/';
  // The historical page predates the recycled-ID suffix. Its slug is unique.
  if (/^\/player\/eva-karakas\/704660-reused(?:\/|$)/.test(path)) {
    const canonical = new URL(url);
    canonical.pathname = path.replace('704660-reused', '704660');
    return new Response(null, { status: 301, headers: { Location: canonical.href } });
  }
  // Only the bare install link varies by device. Never cache one phone's
  // destination for another, or forward the original query to a store.
  if (apex && path === '/app') {
    const ua = request.headers.get('User-Agent') || '';
    const params = cleanApexQuery(path, url.searchParams).toString();
    let target = params ? `/mobile?${params}` : '/mobile';
    if (!isCrawlerRequest(request)) {
      if (/iPhone|iPad|iPod|Macintosh.*Mobile\//i.test(ua)) {
        target = 'https://apps.apple.com/app/id6752567269';
      } else if (/Android/i.test(ua)) {
        target = 'https://play.google.com/store/apps/details?id=com.chessEver.app';
      }
    }
    return new Response(null, {
      status: 302,
      headers: { Location: target, 'Cache-Control': 'private, no-store', Vary: 'User-Agent' },
    });
  }
  let query = apex ? cleanApexQuery(path, url.searchParams) : url.searchParams;
  let location = ALIASES.get(path);
  let status = ['/profile', '/app/home/discovery', '/app/calendar'].includes(path) ? 307 : 308;

  const homePath = apex ? path.replace(/^\/webapp(?=\/|$)/, '') || '/' : path;
  const broadcast = homePath === '/broadcast' &&
    !['filter', 'date', 'month', 'page', 'q'].some(key => query.has(key));
  if (homePath === '/home' || broadcast ||
      (homePath === '/' && query.get('tab') === 'for-you')) {
    location = '/';
    query = new URLSearchParams(query);
    if (broadcast) {
      if (['current', 'past', 'upcoming'].includes(query.get('status'))) {
        query.set('tab', query.get('status'));
        query.delete('status');
      }
      if (!query.has('tab')) query.set('tab', 'current');
    }
    if (query.get('tab') === 'for-you') query.delete('tab');
    if (apex) query = cleanApexQuery('/', query);
  } else if (apex && (path === '/webapp' || path.startsWith('/webapp/'))) {
    const inner = path.slice('/webapp'.length);
    // Keep the redirect on this origin even with encoded or repeated slashes.
    location = '/' + inner.replace(/^\/+/, '');
  } else if (apex && APEX_HUB_ALIASES.has(path)) {
    location = '/app' + path;
  } else if (path === '/broadcast/settings' || path === '/settings') {
    // Settings lives at the phone's /app/settings; ?section=board was the
    // website-era form of /app/settings/board.
    location = query.get('section') === 'board' ? '/app/settings/board' : '/app/settings';
    query = new URLSearchParams(query);
    query.delete('section');
  } else if (path === '/app/calendar') {
    location = '/calendar';
  } else if ((headToHeadPath(path) ?? path) !== path) {
    // The phone's address, the old ones, and the two players swapped.
    location = headToHeadPath(path);
  } else if (path === '/likes' || /^\/likes\/(?:today|week|month|year|about|games|players)$/.test(path)) {
    location = '/app' + path;
  } else if (/^\/watch\/streamers\/language\/[a-z]+(?:-[a-z]+){0,4}$/.test(path)) {
    location = path.replace('/watch/streamers/', '/watch/creators/');
  } else if (/^\/app\/games\/(?!\.{1,2}$)[^/]+$/.test(path) &&
      !query.has('fen') && !query.has('src')) {
    location = path.slice('/app'.length);
  } else if (/^\/app\/collections\/[^/]+$/.test(path) && !query.has('tab')) {
    location = path.slice('/app'.length);
  } else if (/^\/app\/(?:news(?:\/.*)?|books\/[^/]+|player\/.+|broadcast\/.+)$/.test(path)) {
    location = path.replace(/^\/app\/broadcast\/([\w~-]+)$/, '/broadcast/event/$1');
    if (location === path) location = path.slice('/app'.length);
  } else if (/^\/event\/[\w~.-]+(?:\/(?:about|games|bracket|board-prizes|standings|player-standings|roster|players|results|schedule|news))?$/.test(path)) {
    location = path.replace('/event/', '/events/');
  } else if (/^\/player\/[a-z0-9][a-z0-9-]{0,199}\/[1-9]\d{0,15}\/(?:classical|rapid|blitz)$/.test(path)) {
    // The website treats these old rating suffixes as the default profile.
    // Resolve directly so a redirect doesn't require rendering the profile.
    location = path.slice(0, path.lastIndexOf('/'));
  } else if (/^\/player\/[^/]+\/[^/]+\/streaming$/.test(path)) {
    location = path.slice(0, -'/streaming'.length);
  } else if (/^\/player\/([^/]+)\/([1-9]\d{0,15})-\d+(?:\/(overview|about|games|events|news))?$/.test(path)) {
    // Drop accidental -NN suffixes from legacy FIDE profile links in one hop.
    location = path.replace(/^\/player\/([^/]+)\/([1-9]\d{0,15})-\d+/, '/player/$1/$2');
  } else if (/^\/(?:app\/)?auxnews(?:\/|$)/.test(path)) {
    // Auxiliary News was removed in December 2026.
    location = '/news';
    query = new URLSearchParams();
  } else if (/^\/news\/page\/[^/]+$/.test(path)) {
    location = '/news';
    status = 307;
  }

  // Old country links included the country name in the list selector.
  // Only strip a suffix that names the country already in the path.
  const country = /^\/chess-players\/country\/([a-z0-9-]+)$/.exec(location ?? path);
  if (country) {
    const list = /^(classical|rapid|blitz)-(.+)$/i.exec(query.get('list') ?? '');
    if (list && list[2].toLowerCase().replace(/\s+/g, '-') === country[1]) {
      location ??= path;
      query = new URLSearchParams(query);
      const speed = list[1].toLowerCase();
      if (speed === 'classical') query.delete('list');
      else query.set('list', speed);
    }
  }

  const archive = chesscomArchivePath(path);
  if (archive && !archive.detail) {
    const legacySeries = query.get('series');
    const legacyView = query.get('view');
    const series = archive.series ?? (CHESSCOM_SERIES.has(legacySeries) ? legacySeries : null);
    const view = archive.view ?? (ARCHIVE_VIEWS.has(legacyView) ? legacyView : null);
    if (series !== archive.series || view !== archive.view) {
      location = [CHESSCOM_ARCHIVE, series, view].filter(Boolean).join('/');
      const filters = new URLSearchParams();
      if (query.has('year') && query.get('year') !== CHESSCOM_DEFAULT_YEAR) filters.set('year', query.get('year'));
      if (query.has('q')) filters.set('q', query.get('q'));
      query = filters;
      status = 307;
    }
  }

  const legacyEventTab = /^\/events\/((?!chesscom(?:\/|$))[\w~.-]+)(?:\/(home|games|players|roster))?$/.exec(path);
  if (legacyEventTab && !isStaticFilePath(path)) {
    const [, slug, section] = legacyEventTab;
    const tab = query.get('tab');
    let view;
    if (section === 'home' || (!section && ['home', 'about'].includes(tab))) view = 'about';
    if (section === 'games' && ['about', 'bracket', 'board-prizes', 'standings'].includes(tab)) view = tab;
    if (section === 'games' && tab === 'players') view = 'player-standings';
    if (section === 'roster' || (section === 'players' && tab === 'roster')) view = 'players';
    if (view) {
      location = `/events/${slug}/${view}`;
      query = new URLSearchParams(query);
      query.delete('tab');
      status = 307;
    }
  }

  // The former website also accepts the Lichess broadcast share format and
  // query-based ?game=<id> spectator links.
  const parts = path.split('/');
  const shortId = /^[A-Za-z0-9]{8}$/;
  if (parts[1] === 'broadcast') {
    if (parts.length === 6 && shortId.test(parts[4]) && shortId.test(parts[5])) {
      location = `/games/${parts[5]}`;
    } else if (parts.length === 5 && shortId.test(parts[4]) &&
        parts[3] !== 'player' && parts[3] !== 'team' &&
        (/round/i.test(parts[3]) || !shortId.test(parts[3]))) {
      location = `/broadcast/${parts[2]}/${parts[4]}`;
    } else if (apex && !query.has('embed') && query.has('game')) {
      const gameId = (query.get('game') ?? '').trim();
      if (gameId && gameId !== '.' && gameId !== '..' && /^[^/\s]{1,128}$/.test(gameId)) {
        location = `/games/${encodeURIComponent(gameId)}`;
        const kept = new URLSearchParams();
        for (const key of ['flip', 'ply', 'fen', 'src', 'combined']) {
          if (query.has(key)) kept.set(key, query.get(key));
        }
        query = kept;
        status = 307;
      }
    }
  }

  const sameQuery = query === url.searchParams;
  if (!location && sameQuery) return null;
  const search = sameQuery ? url.search : query.size ? `?${query}` : '';
  return new Response(null, {
    status,
    headers: { Location: (location ?? url.pathname) + search },
  });
}

// A segment ending in a static file extension is a file, never a page:
// series covers such as /events/3_0_thursday.png live in the website's
// public/ folder, and tours.image links to them from every app.
const STATIC_FILE_SEGMENT =
  /\.(?:png|webp|jpe?g|gif|svg|avif|ico|bmp|tiff?|apng|jxl|heic|mp4|webm|mov|mp3|wav|ogg|pdf|txt|xml|json|webmanifest|css|js|mjs|map|wasm|woff2?|ttf|otf)$/i;

export function isStaticFilePath(path) {
  return path.split('/').some(segment => {
    let decoded = segment;
    try { decoded = decodeURIComponent(segment); } catch { /* keep raw */ }
    return STATIC_FILE_SEGMENT.test(segment) || STATIC_FILE_SEGMENT.test(decoded);
  });
}

export function isApexAppPage(url) {
  const path = url.pathname.replace(/\/$/, '') || '/';
  const query = url.searchParams;
  if (isStaticFilePath(path)) return false;
  if (requiresWebsite(path, query)) return false;
  // The slug/teams directory otherwise looks like an event with id "teams".
  if (/^\/broadcast\/[^/]+\/teams$/.test(path)) return false;
  // Explicit broadcast embeds stay on the website spectator embed.
  if (path.startsWith('/broadcast/') && query.has('embed')) {
    return false;
  }
  if ((path === '/my-prep' || path === '/app/my-prep' || path === '/app/prep') &&
      (!query.size || query.get('tab') === 'profiles')) {
    return true;
  }
  if (/^\/(?:app\/)?my-prep\/[^/]+$/.test(path) && !query.has('account')) {
    return true;
  }
  if (path === '/app/library/database' && !query.size) {
    return true;
  }
  return SITE_PAGES.has(path) || WORKSPACE_PAGES.has(path) || headToHeadPath(path) === path || chesscomArchivePath(path) !== null ||
    MIGRATED_DETAILS.some(pattern => pattern.test(path)) ||
    /^\/app\/(?:games|collections)\/[^/]+$/.test(path);
}

// Pricing and affiliate/checkout fallbacks use the currently published site.
export function requiresWebsite(path, query) {
  if (path === '/premium') {
    return ['action', 'return_to', 'currency', 'affiliate_code', 'af_sub1']
        .concat(PROMO_QUERY).some(key => query.has(key));
  }
  if (path === '/apps') {
    return [...PROMO_QUERY, 'affiliate_code', 'af_sub1'].some(key => query.has(key));
  }
  return false;
}

const CRAWLER_UA =
  /bot\b|crawler|spider|slurp|lighthouse|pagespeed|ptst|inspectiontool|googleother|google-read-aloud|duplexweb-google|feedfetcher|mediapartners-google|adsbot-google|apis-google|bingpreview|facebookexternalhit|facebot|twitterbot|linkedinbot|slackbot|telegrambot|whatsapp|discordbot|pinterest|embedly|skypeuripreview|vkshare|line-poker|snap url preview|quora link preview|outbrain|w3c_validator|oai-searchbot|gptbot|chatgpt-user|claudebot|claude-web|anthropic-ai|perplexitybot|bytespider|ccbot|amazonbot|meta-externalagent|diffbot|cohere-ai|yandex|baiduspider|duckduck|sogou|exabot|seznambot|qwantify|petalbot|yeti|ia_archiver|ahrefs|semrush|mj12bot|dotbot|rogerbot|screaming frog|sitebulb|gtmetrix|pingdom|headlesschrome|prerender|phantomjs|curl|wget|python-requests|go-http-client|undici/i;

// Search engines, social unfurlers, Lighthouse/PageSpeed and non-browser HTTP
// clients receive the server-rendered HTML preview (#public-page-preview).
// Interactive browsers share the public metadata but skip the preview body.
export function isCrawlerRequest(request) {
  const ua = request.headers.get('User-Agent');
  if (!ua || !/mozilla\/5\.0/i.test(ua)) return true;
  return CRAWLER_UA.test(ua);
}
