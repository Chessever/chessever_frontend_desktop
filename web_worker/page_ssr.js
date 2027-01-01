import { playerGamesQuery, playerProfilePath } from '../web/player_games_seo.js';
import { completeNewsArticle, newsEvents, newsBoards, NEWS_STORY } from './news_ssr.js';
import { watchMetadata } from './watch_thumbnail.js';
import { collectPublicHead, fallbackHead, filteredPlayerGames, gonePage, missingPage, publicAppPage } from './public_seo.js';
import { contestPageInfo, contestPath, homePageInfo } from '../web/home_seo.js';
import { headToHeadPage } from './head_to_head.js';
import { rankingHistoryPage, rankingHistoryDocument, rankingNav, rankingTable } from './rankings_ssr.js';
import { board } from './board_ssr.js';
import { appShell, boundedJson, cover, escape, profileHeader, sized } from './app_shell.js';
import { eventCards, eventDocument } from './events_ssr.js';
import { CHESSCOM_DEFAULT_YEAR, chesscomArchivePath, COLLECTION_AUTHOR, isApexAppPage, WATCH_PLAYBACK } from './public_routes.js';

const SITE = 'https://chessever.com';
const PUBLIC = new Map([
  ['/', 'ChessEver'], ['/about', 'About ChessEver'], ['/faq', 'Frequently asked questions'],
  ['/privacy-policy', 'Privacy policy'], ['/terms-of-use', 'Terms of use'], ['/apps', 'ChessEver Apps'],
  ['/followchess-alternative', 'Followchess alternative'], ['/chessbase-alternative', 'ChessBase alternative'],
  ['/watch', 'Watch Chess Live'], ['/watch/about', 'About ChessEver Watch'], ['/watch/creators', 'Chess Creators'],
  ['/learn', 'Learn chess'], ['/premium', 'ChessEver Premium'], ['/gift', 'Give ChessEver Premium'],
  ['/desktop', 'ChessEver Desktop'], ['/mobile', 'ChessEver Mobile'], ['/download', 'Download ChessEver'],
  ['/download/app', 'Download ChessEver'], ['/fide-chess-player-profiles', 'FIDE chess player profiles'],
  ['/use-cases/chess-opening-training', 'Chess opening training'], ['/use-cases/game-analysis', 'Chess game analysis'],
  ['/mcp/setup', 'Public MCP setup'], ['/tui', 'ChessEver Terminal'], ['/discovery', 'Discover chess'],
  ['/chess-players', 'Chess players'], ['/rankings', 'Chess rankings'], ['/memorial', 'Chess Memorial'],
  ['/news', 'Chess News'], ['/home', 'ChessEver Home'],
  ['/events/chesscom', 'Chess.com Events'],
]);

const PUBLIC_DETAILS = [
  [/^\/events\/chesscom\/.+$/, 'Chess.com Events'],
  [/^\/watch\/creators\/language\/[a-z-]+$/, 'Chess Creators'],
  [WATCH_PLAYBACK, 'Watch Chess Live'],
  [/^\/chess-players\/.+$/, 'Chess players'],
  [playerProfilePath, 'Chess player profile'],
  [/^\/news\/.+$/, 'Chess News'],
  [/^\/broadcast\/.+$/, 'Chess broadcast'],
  [/^\/calendar\/.+$/, 'Chess calendar event'],
  [/^\/games\/[\w.-]+(?:(?:%3A|:)[\w.-]+)*$/i, 'Chess game'],
  [/^\/collections\/[a-z\d][a-z\d-]{0,119}$/, 'Chess collection'],
];

const WORKSPACES = new Map([
  ['/analysis', ['Analysis board', 'Explore a chess position, test variations, and analyze games.']],
  ['/games/search', ['Chess game search', 'Find games by player, opening, or position.']],
  ['/collections', ['Collections', 'Browse chess collections and open collections shared with you.']],
  ['/books', ['Books', 'Browse chess books and open shared books.']],
  ['/folders', ['Folders', 'Open folders and organize your chess material.']],
  ['/databases/twic', ['TWIC chess database', 'Search The Week in Chess games by player, opponent and date.']],
  ['/countrymen/events', ['Countrymen events', 'Follow chess tournaments featuring players from your federation.']],
  ['/countrymen/rankings', ['Countrymen rankings', 'Browse chess player rankings by federation.']],
  ['/databases', ['Databases', 'Browse game databases and manage your own imports.']],
  ['/players', ['Players', 'Open a player workspace to search and study their games.']],
  ['/favorites', ['Favorites', 'Open your saved players, events, and games.']],
  ['/countrymen', ['Countrymen', 'Find players and events by federation.']],
  ['/library', ['Library', 'Manage your chess books, databases, and games.']],
  ['/settings', ['Settings', 'Manage your ChessEver preferences.']],
  // /app/settings/board is read here without its /app prefix.
  ['/settings/board', ['Board settings', 'Set your board and live broadcast preferences.']],
  ['/broadcast/settings', ['Broadcast settings', 'Set your board and live broadcast preferences.']],
  ['/how-to-use', ['How to use ChessEver', 'Find help with the ChessEver workspace.']],
  ['/play', ['Play chess', 'Choose a game or tournament and play chess.']],
  ['/reports', ['Reports', 'Open your game and training reports.']],
  ['/repertoire', ['Repertoire', 'Organize and study your opening repertoire.']],
  ['/my-likes', ['My Likes', 'Open the games you liked.']],
  ['/likes', ['Community Likes', 'Explore chess games liked by the community.']],
  ['/inbox', ['Inbox', 'Open your ChessEver inbox.']],
  ['/account', ['Account', 'Manage your ChessEver account.']],
  ['/botvinnik', ['Botvinnik', 'Open the ChessEver chess assistant.']],
  ['/explorer', ['Opening explorer', 'Explore chess openings and positions.']],
  ['/openings', ['Opening explorer', 'Explore chess openings and positions.']],
  ['/positions', ['Chess positions', 'Explore chess positions and related games.']],
  ['/search', ['Search ChessEver', 'Find players, events, games, and more.']],
]);

// Only these workspaces have public landing pages. Resolve exact addresses
// before the private workspace fallback so saved lists and imports stay out.
const PUBLIC_WORKSPACES = new Set([
  '/players', '/explorer', '/search', '/play', '/databases/twic',
  '/countrymen', '/countrymen/events', '/countrymen/rankings',
]);

function publicWorkspace(path, query) {
  if (path === '/app/library/database' && !query.size) return '/databases/twic';
  if (['/app/prep', '/app/my-prep', '/my-prep'].includes(path) &&
      (!query.size || query.get('tab') === 'profiles')) return '/players';
  const name = path.replace(/^\/app(?=\/)/, '');
  if (name === '/countrymen/games') return '/countrymen';
  // Position links open the explorer with a FEN. Never publish the position.
  if (name === '/positions' && workspaceSource('/analysis', query).searchParams.has('fen')) return '/explorer';
  return PUBLIC_WORKSPACES.has(name) ? name : null;
}

const PUBLIC_FILTERS = new Set(['date', 'filter', 'status', 'page', 'year', 'list', 'scope', 'language', 'gender']);
const COUNTRY_NEWS = /^\/chess-players\/country\/[a-z0-9-]+\/news$/;

function workspaceSource(path, query) {
  if (path === '/games/search' || /^\/books\/[a-zA-Z0-9_-]+$/.test(path)) return new URL(path, SITE);
  if (path !== '/analysis' && !path.startsWith('/analysis/')) return null;
  const source = new URL('/analysis', SITE);
  const fen = query.get('fen') ?? path.slice('/analysis/'.length).replace(/^(?:fromPosition|standard)\//, '');
  // Position links can use encoded ranks or a query. Never send PGNs,
  // private workspace parameters or arbitrary text to the public renderer.
  let position;
  try { position = decodeURIComponent(fen); } catch { return source; }
  if (/^(?:[rnbqkpRNBQKP1-8]+\/){7}[rnbqkpRNBQKP1-8]+(?:[ _+][wbKQkqa-h0-9 +_-]+)?$/.test(position) && position.length <= 200) {
    source.searchParams.set('fen', position);
    if (['1', 'true'].includes(query.get('flip')) || query.get('pov') === 'black' || query.get('color') === 'black') {
      source.searchParams.set('flip', '1');
    }
  }
  return source;
}

// Only public rules belong in the first response. Flutter loads the signed-in
// player's link, score and leaderboard after the session has been checked.
export function contestMarkup(page) {
  const intro = page.closed
    ? 'The contest has ended. See the leaderboard, and the confirmed winners after review.'
    : 'Bring the most chess friends to ChessEver. Share your link or invite them by email. Each friend who verifies a new account earns you one referral and 100 points.';
  return appShell(page.path, 'Referral contest',
    `<article><h1>${escape(page.heading)}</h1><p>${intro}</p>` +
    '<h2>The prizes</h2><p>Free Premium for the top five: 1 year for 1st place, 9 months for 2nd, 6 months for 3rd, 3 months for 4th and 1 month for 5th. Winners announced January 5 after review.</p>' +
    '<h2>How referrals count</h2><p>Friends must verify between December 24, 2026 at 20:37:25 UTC and the end of January 4, 2027 UTC. Each new friend counts once.</p>' +
    '<p>The last referral link used in the 30 days before signup gets credit. Otherwise the first matching email invitation in that period counts.</p>' +
    '<p>If scores tie, the player who reached that total first ranks higher.</p></article>');
}

export function pageDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept)) || url.searchParams.has('code')) return null;
  const path = url.pathname.replace(/\/$/, '') || '/';
  if (path === '/live') return {
    path, title: 'Live Chess Games', canonical: SITE + path, source: new URL(path, SITE),
    description: 'Watch live chess games from current tournaments with live boards, move notation, Stockfish analysis and Toby predictions. See upcoming chess events between rounds.',
  };
  if (path === contestPath) return contestPageInfo();
  const versus = headToHeadPage(path);
  if (versus) return versus;
  const history = rankingHistoryPage(path, SITE);
  if (history) return history;
  const logical = path.replace(/^\/app(?=\/)/, '');
  const author = COLLECTION_AUTHOR.exec(path);
  if (author) {
    const authorId = (author[1] + ':' + author[2]).toLowerCase();
    const canonical = SITE + '/app/collection-authors/' + authorId;
    return { path, authorId, canonical, title: 'Collection author' };
  }
  if (path === '/app/home' || path === '/app/home/today') {
    return { path: '/', ...homePageInfo(url.searchParams.get('tab')) };
  }
  if (path === '/app/favorites/players') {
    return pageDocument(request, new URL('/rankings', SITE));
  }
  // A shared Prepare link opens the public profile for a visitor. Use only
  // the FIDE ID, never the saved name, account, or preparation filters.
  const prepare = /^\/players\/([1-9]\d{0,11})-[a-z0-9-]{1,120}$/.exec(path);
  if (prepare) {
    const games = url.searchParams.get('tab') === 'games' ? '/games' : '';
    return pageDocument(request, new URL('/player/' + prepare[1] + games, SITE));
  }
  const landing = publicWorkspace(path, url.searchParams);
  if (landing) {
    const [title, description] = WORKSPACES.get(landing);
    return { path: landing, title, description, workspace: true, local: true,
      source: new URL(landing, SITE), canonical: SITE + landing };
  }
  // Only public phone landing pages with known share metadata. Never
  // forward personal inbox IDs, account selectors or private library links.
  if (/^\/app\/(?:collections|events(?:\/(?:current|past|upcoming))?|miniatures(?:\/(?:about|games|players))?|reports(?:\/[a-z0-9_-]+)?|likes(?:\/(?:today|week|month|year|about|games|players))?|rankings|learn|board)$/.test(path)) {
    const source = new URL(path, SITE);
    for (const key of ['date', 'tab', 'view']) {
      const value = url.searchParams.get(key);
      if (value && /^[a-z0-9-]{1,30}$/.test(value)) source.searchParams.set(key, value);
    }
    return { path, source, title: 'ChessEver', canonical: source.href,
      noindex: !publicAppPage(path) };
  }
  if (/^\/app\/players\/[1-9]\d{0,11}(?:\/(?:about|overview|games|events|news))?$/.test(path)) {
    const source = new URL(path.replace('/app/players/', '/player/'), SITE);
    return { path, source, title: 'Chess player profile', canonical: SITE + path, shareUrl: SITE + path };
  }
  // These public destinations have phone landing pages with share metadata.
  if (/^\/(?:miniatures\/(?:about|games|players)|smart-events\/(?:super-gm|gm|im|fm|cm|classical|rapid|blitz)|openings\/[A-E]\d{2})$/.test(logical)) {
    const source = new URL('/app' + logical, SITE);
    const date = url.searchParams.get('date');
    if (path.startsWith('/miniatures/') && /^\d{4}-\d{2}-\d{2}$/.test(date)) source.searchParams.set('date', date);
    const shareUrl = SITE + logical + source.search;
    // Miniatures links still have share cards, but browser navigation opens Home.
    return { path, title: 'ChessEver', source, canonical: shareUrl, shareUrl, noindex: path.startsWith('/miniatures/') };
  }
  const title = PUBLIC.get(logical) ?? PUBLIC_DETAILS.find(([pattern]) => pattern.test(logical))?.[1];
  const exactWorkspace = WORKSPACES.get(logical) ??
    (logical === '/players/saved'
      ? ['Prep', 'Study a player\'s openings, results and games before you meet them.'] : undefined);
  const workspace = exactWorkspace ?? WORKSPACES.get(`/${logical.split('/')[1]}`);
  if (workspace && (exactWorkspace || !title)) {
    const source = workspaceSource(path, url.searchParams);
    return { path: logical, defaultBoard: logical === '/analysis' && !url.search, title: workspace[0], description: workspace[1], workspace: true, source, summaryOnly: logical.startsWith('/books/'),
      noindex: !source, canonical: source ? SITE + source.pathname : null };
  }

  // Use the same public route boundary as the apex cutover. The explicit list
  // also includes app-host aliases and names for an upstream failure.
  const appOnlyPreview = /^\/(?:calendar|discovery|games|player)(?:\/|$)/.test(logical);
  if (!title || (!appOnlyPreview && !isApexAppPage(url))) return null;
  if (logical === '/' || logical === '/home') {
    return { path: logical, ...homePageInfo(url.searchParams.get('tab')) };
  }
  // Games is a shareable view of the country ranking. Use its existing
  // public document for metadata and crawler links. Next has no /games page.
  if (/^\/chess-players\/country\/[a-z0-9-]+\/games$/.test(logical)) {
    const source = new URL(logical.slice(0, -'/games'.length), SITE);
    return { path: logical, source, title, canonical: source.href };
  }
  const source = new URL(logical, SITE);
  const playerGames = /^\/player\/.+\/games$/.test(logical);
  if (playerGames) {
    source.search = playerGamesQuery(url.searchParams);
  } else {
    for (const [key, value] of url.searchParams) {
      if (PUBLIC_FILTERS.has(key) && /^[\w-]{1,40}$/.test(value)) source.searchParams.set(key, value);
    }
  }
  const canonical = new URL(source.pathname, SITE);
  if (playerGames) canonical.search = source.search;
  // Every mix of time control, result, color and opening is an address of its
  // own. Readers can share them, search engines only list the full table.
  const noindex = filteredPlayerGames(source);
  // Country news uses one-based paging.
  if (COUNTRY_NEWS.test(logical)) {
    const raw = source.searchParams.get('page') ?? '';
    const page = /^\d+$/.test(raw) ? Number(raw) : 1;
    if (page > 1 && page <= 9999) canonical.searchParams.set('page', String(page));
    source.search = canonical.search;
  }
  const archive = chesscomArchivePath(logical);
  if (archive && !archive.detail) {
    const year = source.searchParams.get('year');
    if (year === 'all' || (/^20\d\d$/.test(year) && year < CHESSCOM_DEFAULT_YEAR)) {
      canonical.searchParams.set('year', year);
    }
  }
  if (/^\/chess-players\/country\/[a-z0-9-]+$/.test(logical)) {
    const list = source.searchParams.get('list');
    if (['rapid', 'blitz'].includes(list)) canonical.searchParams.set('list', list);
    if (source.searchParams.get('scope') === 'all') canonical.searchParams.set('scope', 'all');
  }
  return {
    path: logical, source, title,
    // Match broadcastVideoEmbedPageUri. Only the curated player resolves a
    // stream ID to a provider, including legacy IDs and channel aliases.
    watchEmbed: WATCH_PLAYBACK.test(logical)
      ? SITE + logical.replace('/watch/', '/embed/video/') + '?autoplay=0' : null,
    canonical: canonical.href,
    ...(noindex && { noindex }),
    summaryOnly: logical.startsWith('/games/'),
  };
}

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ',
  ndash: '–', mdash: '—', lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', hellip: '…' };
const decodeEntities = (text) => text.replace(/&(?:#(x[\da-f]+|\d+)|([a-z]+));/gi, (entity, numeric, name) => {
  if (!numeric) return Object.hasOwn(ENTITIES, name) ? ENTITIES[name] : entity;
  const code = numeric[0].toLowerCase() === 'x' ? Number.parseInt(numeric.slice(1), 16) : Number(numeric);
  return code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff) ? String.fromCodePoint(code) : '\ufffd';
});
const FORM = { W: ' won', D: '', L: ' lost' };
const normalized = (text) => decodeEntities(text).replace(/\s+/g, ' ').trim();

function addSchema(raw, schema) {
  try {
    const document = JSON.parse(raw);
    if (!['https://schema.org', 'https://schema.org/'].includes(document?.['@context'])) return;
    const nodes = Array.isArray(document['@graph']) ? document['@graph'] : [document];
    for (const node of nodes) {
      if (node && typeof node === 'object' && node['@type']) schema.push(node);
    }
  } catch {
    // A partial or invalid script is independent of the visible page content.
  }
}

export async function readPublicPage(response, source, summaryOnly, onSchema, metadataOnly = false, shareUrl, fallbackCanonical) {
  const content = { heading: '', description: '', blocks: [], schema: [], sources: [], links: new Map(), images: new Map(), tables: [], rates: new Map(), openings: new Map(), colors: new Map() };
  const rewriter = new HTMLRewriter().on('meta[name="description"]', {
    element(element) { content.description ||= element.getAttribute('content')?.trim().slice(0, 500) ?? ''; },
  });
  if (source.pathname.startsWith('/collections/')) {
    rewriter.on('meta[property="og:image"]', {
      element(element) {
        const image = URL.parse(normalized(element.getAttribute('content') ?? ''));
        if (image?.origin !== SITE || image.pathname !== '/api/og/collection' ||
            image.searchParams.get('slug') !== source.pathname.slice('/collections/'.length)) return;
        const card = new URL(image.pathname, SITE);
        card.searchParams.set('slug', image.searchParams.get('slug'));
        const version = image.searchParams.get('v');
        if (version) card.searchParams.set('v', version);
        content.collectionImage = card.href;
      },
    });
  }
  // Navigation, footer and dialogs on the website are not page content.
  let excluded = 0;
  rewriter.on('main header, main footer, main [role="dialog"], main dialog, main [hidden], main div[aria-hidden="true"]', {
    element(element) {
      if (['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr', 'svg', 'path', 'use'].includes(element.tagName)) return;
      excluded++;
      element.onEndTag(() => { excluded--; });
    },
  });
  if (!metadataOnly && NEWS_STORY.test(source.pathname)) content.moveLinks = new Map();
  let anchor;
  let table;
  let row;
  const collect = (selector, maxSize, save) => {
    // A list item can contain a heading, paragraph or another list.
    const stack = [];
    const script = selector.startsWith('script[');
    rewriter.on(selector, {
      element(element) {
        const current = { text: '' };
        stack.push(current);
        const href = element.tagName === 'a' ? element.getAttribute('href') : null;
        const tag = element.tagName;
        if (href) current.title = element.getAttribute('title');
        if (tag === 'a') anchor = href;
        element.onEndTag(() => {
          stack.pop();
          if (!excluded || script || tag === 'h1') save(current.text, tag, href, current.title);
          if (tag === 'a') anchor = null;
        });
      },
      text(chunk) {
        const current = stack.at(-1);
        if (!current || current.text.length >= maxSize || (excluded && !script && selector !== 'h1')) return;
        current.text += chunk.text.slice(0, maxSize - current.text.length);
        if (!script && selector !== 'title' && chunk.lastInTextNode) current.text += ' ';
      },
    });
  };
  // A legend's profile opens on the biography, without /about in its address.
  const biography = /^\/player\/[^/]+\/[^/]+(?:\/about)?$/.test(source.pathname);
  const publicHead = collectPublicHead(rewriter, collect, decodeEntities, source, shareUrl);
  collect('h1', 300, (text) => { content.heading ||= normalized(text); });
  if (!summaryOnly && !metadataOnly) {
    collect('main h2, main h3, main p, article h2, article h3, article p, main h4, main li, main blockquote, main summary', 8000, (text, tag) => {
      const copy = normalized(text);
      if (copy && !row && !anchor && content.blocks.length < 512) {
        content.blocks.push([tag === 'summary' ? 'h3' : tag === 'li' ? 'p' : tag, copy]);
      }
    });
    rewriter.on('main img, article img', {
      element(element) {
        const src = element.getAttribute('src');
        if (excluded || !src || content.images.size >= 120) return;
        const target = anchor && URL.parse(anchor, source);
        if (target?.origin === SITE) content.images.set(target.pathname, decodeEntities(src));
        else if (!anchor && !content.hero && Number(element.getAttribute('width')) >= 300) {
          content.hero = decodeEntities(src);
          content.heroAlt = normalized(element.getAttribute('alt') ?? '').slice(0, 500);
        }
      },
    });
    rewriter.on('main table, article table', {
      element(element) {
        table = [];
        element.onEndTag(() => {
          if (table?.length && content.tables.length < 20) content.tables.push(table);
          table = null;
        });
      },
    }).on('main tr, article tr', {
      element(element) {
        row = [];
        element.onEndTag(() => {
          if (row?.length && table?.length < 250) table.push(row);
          row = null;
        });
      },
    });
    collect('main td, main th, article td, article th', 400, (text, tag) => {
      if (row?.length < 32) row.push([tag, normalized(text)]);
    });
  }
  if (!metadataOnly) {
    // Game pages keep a public summary. Related players and events are
    // still discoverable, including links in standings and results tables.
    collect('main a, article a', 300, (text, _, href, title) => {
      if (!href || href.startsWith('#')) return;
      const target = URL.parse(decodeEntities(href), source);
      let label = normalized(text);
      // The form strip shows a letter and names the game in its tooltip.
      if (Object.hasOwn(FORM, label) && title && target?.pathname.startsWith('/games/')) {
        const players = normalized(title).slice(0, 200);
        const own = source.pathname.split('/')[2];
        const name = players.split(' vs ').find(side => side.toLowerCase().replace(/[^a-z0-9]+/g, '-') === own);
        label = players + ' · ' + (label === 'D' ? 'Draw' : name ? name + FORM[label] : label);
      }
      if (label && biography && target?.protocol === 'https:' && target.origin !== SITE) {
        // Only what stands under the biography's own "Sources" heading.
        const heading = content.blocks.findLast(([tag]) => tag === 'h2')?.[1];
        if (heading === 'Sources' && content.sources.length < 20) content.sources.push([target.href, label]);
        return;
      }
      if (!label || target?.origin !== SITE) return;
      // The enclosing paragraph closes after its move links.
      if (content.moveLinks && content.moveLinks.size < 12) {
        const id = /^\/games\/([\w-]{4,40})$/.exec(target.pathname)?.[1];
        const ply = target.searchParams.get('ply');
        if (id && /^\d{1,4}$/.test(ply) && Number(ply) <= 1000 && !content.moveLinks.has(id)) {
          content.moveLinks.set(id, content.blocks.length);
        }
      }
      if (COUNTRY_NEWS.test(target.pathname) && content.links.size < 120) {
        const news = pageDocument(new Request(SITE + target.pathname), target);
        if (news && news.canonical !== fallbackCanonical) content.links.set(news.canonical.slice(SITE.length), label);
        return;
      }
      if (target.pathname === source.pathname) return;
      const eco = target.searchParams.get('eco');
      if (/^[A-E]\d{2}$/.test(eco)) {
        content.openings.set(eco, label);
        return;
      }
      const color = target.searchParams.get('color');
      if (['white', 'black'].includes(color)) {
        content.colors.set(color, label);
        return;
      }
      const result = target.searchParams.get('result');
      if (['win', 'draw', 'loss'].includes(result)) {
        const rate = label.match(/(?:100|\d{1,2})(?:\.\d+)?%/);
        if (rate && !content.rates.has(result)) content.rates.set(result, rate[0]);
        return;
      }
      const path = target.pathname;
      if (content.links.size >= 120 || content.links.has(path)) return;
      const request = new Request(SITE + path);
      const url = new URL(request.url);
      const page = pageDocument(request, url);
      if ((page?.source && !page.noindex) || page?.authorId || page?.period || eventDocument(request, url)) {
        const month = path === '/rankings/time-machine' && /^#players-\d{4}-(0[1-9]|1[0-2])$/.test(target.hash);
        content.links.set(month ? path + target.hash : path, label);
      }
    });
  }
  collect('script[type="application/ld+json"]', 128_000, onSchema ??
    ((text) => addSchema(text, content.schema)));
  const reader = rewriter.transform(response).body.getReader();
  try {
    let size = 0;
    while (size < 768_000) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (metadataOnly && source.pathname.startsWith('/events') && content.schema.some(node => node['@type'] === 'BreadcrumbList') && publicHead().head) break;
    }
  } catch (error) {
    if (!content.heading && !content.description) throw error;
  } finally {
    await reader.cancel().catch(() => {});
  }
  content.seo = publicHead(content, fallbackCanonical);
  return content;
}

export function publicContent(upstream, omit = []) {
  const blocks = [];
  const sources = upstream?.sources ?? [];
  // A source is also read as plain text, without its link.
  const seen = new Set([...omit, ...sources.map(([, label]) => label)]);
  for (const [index, [tag, copy]] of (upstream?.blocks ?? []).entries()) {
    const figures = upstream.boards?.get(index);
    if (seen.has(copy) && !figures) continue;
    seen.add(copy);
    blocks.push(`<${tag}>${escape(copy)}</${tag}>`);
    if (figures) blocks.push(figures);
    if (tag === 'h2' && copy === 'Sources' && sources.length) {
      blocks.push('<ul>' + sources.map(([href, label]) =>
        `<li><a href="${escape(href)}" rel="noopener">${escape(label)}</a></li>`).join('') + '</ul>');
    }
  }
  const tables = (upstream?.tables ?? []).map(rows =>
    '<div class="scroll"><table>' + rows.map(cells =>
      '<tr>' + cells.map(([tag, text]) => `<${tag}>${escape(text)}</${tag}>`).join('') + '</tr>'
    ).join('') + '</table></div>').join('');
  const cards = Array.from(upstream?.links ?? [], ([path, label]) =>
    `<a href="${escape(path === '/' ? '.' : path.slice(1))}">${cover(sized(upstream.images.get(path), 216))}${escape(label)}</a>`).join('');
  return blocks.join('') + tables + (cards ? `<nav class="cards" aria-label="Related pages">${cards}</nav>` : '');
}

function workspace(page) {
  const group = [
    ['library', 'books', 'databases', 'folders', 'collections'],
    ['players', 'favorites', 'countrymen'],
    ['settings', 'account', 'how-to-use'],
    ['analysis', 'explorer', 'games/search'],
    ['inbox', 'likes', 'my-likes', 'reports'],
  ].find(paths => paths.some(path => page.path === '/' + path || page.path.startsWith('/' + path + '/')));
  const tabs = group?.map(path => {
    const name = WORKSPACES.get('/' + path)[0];
    return `<a href="${path}"${name === page.title ? ' aria-current="page"' : ''}>${name}</a>`;
  }).join('');
  const panel = `<section class="panel"><h1>${escape(page.title)}</h1><p>${escape(page.description)}</p></section>`;
  return (tabs ? `<nav class="tabs">${tabs}</nav>` : '') +
    (page.defaultBoard ? `<div class="analysis">${board()}${panel}</div>` : panel);
}

function preview(page, upstream, listing = '') {
  const heading = upstream?.heading || page.title;
  const book = page.workspace && page.path.startsWith('/books/') && upstream?.heading;
  const description = upstream?.description ? normalized(upstream.description) : book ? '' : page.description;
  if (page.workspace && !book) return appShell(page.path, heading, workspace(page));
  const player = /^\/player\/[^/]+\/([^/]+)\/(about|games|events|news)$/.exec(page.path);
  let header;
  if (player && upstream) {
    const person = upstream.schema.find(node => node['@type'] === 'Person' && typeof node.name === 'string' &&
      URL.parse(node.url)?.origin === SITE && /^\/player\/[a-z0-9-]+\/[^/]+$/.test(URL.parse(node.url).pathname) &&
      URL.parse(node.url).pathname.split('/')[3] === player[1]);
    if (person) header = profileHeader(person, new URL(person.url), player[2], upstream.links);
  }
  if (listing && upstream) {
    upstream.tables = [];
    for (const path of upstream.links.keys()) {
      if (path.startsWith('/player/') || path.startsWith('/chess-players/country/')) upstream.links.delete(path);
    }
  }
  const video = page.watchEmbed && upstream
    ? `<iframe id="watch-preview" title="${escape(heading)}" src="${escape(page.watchEmbed)}" ` +
      'allow="encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>'
    : '';
  const content = publicContent(upstream, [heading, description]);
  const reading = book || /^\/(?:news\/|about|faq|privacy-policy|terms-of-use|learn|use-cases)/.test(page.path);
  const tag = reading ? 'article' : 'section';
  return appShell(page.path, heading, rankingNav(page.path) + `<${tag}>` + (header || `<h1>${escape(heading)}</h1>`) +
    video + (description ? `<p>${escape(description)}</p>` : '') +
    listing + (reading ? cover(upstream?.hero, '', upstream?.heroAlt) : '') + content + `</${tag}>`);
}

async function homeCards(site, page) {
  const params = new URLSearchParams({ filter: 'all', status: page.period, view: 'timeline', page: '0' });
  const response = await site.fetch(new Request(`${SITE}/api/events/directory?${params}`, {
    headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(3000),
  }));
  if (!response.ok || !response.headers.get('Content-Type')?.startsWith('application/json')) {
    await response.body?.cancel();
    return '';
  }
  const data = await boundedJson(response, 4_000_000);
  if (!Array.isArray(data?.groups)) return '';
  return eventCards(data, page.period) || '<p>No events found.</p>';
}

function homePage(page, cards) {
  const links = ['past', 'current', 'upcoming'].map(period =>
    `<a href="./?tab=${period}"${!page.forYou && page.period === period ? ' aria-current="page"' : ''}>${period[0].toUpperCase() + period.slice(1)}</a>`
  ).join('');
  return appShell('/', 'Home', `<h1>${escape(page.heading)}</h1><p>${escape(page.description)}</p>` +
    `<nav class="tabs"><a href="./"${page.forYou ? ' aria-current="page"' : ''}>For You</a>${links}<a href="discovery">Discovery</a></nav>` +
    (cards || '<p><a href="events">Browse chess events</a></p>'));
}

// Home's preview in two parts: the heading, description and tabs need no
// data, so the Worker sends them in the first chunk and the page paints its
// largest text at once; the event cards follow when the directory answers
// (about 3 s from the backend), filling the slot between the parts.
export function homePageParts(page) {
  const slot = '\u0000home-cards\u0000';
  const [before, after] = homePage(page, slot).split(slot);
  return { before, after };
}

export async function loadHomeCards(site, page) {
  return (site ? await homeCards(site, page).catch(() => '') : '') ||
    '<p><a href="events">Browse chess events</a></p>';
}

export async function loadPageDocument(site, page, env) {
  if (page.local) return { head: fallbackHead(page), markup: page.metadataOnly ? '' : preview(page) };
  if (page.history) return rankingHistoryDocument(page);
  if (page.period) return { markup: homePage(page, site ? await homeCards(site, page).catch(() => '') : '') };
  if (!site || !page.source) return { markup: preview(page) };
  const events = /^\/events(?:\/|$)/.test(page.source.pathname);
  const listing = page.metadataOnly ? '' : rankingTable(site, page).catch(() => '');
  try {
    const signal = AbortSignal.timeout(8000);
    // Request blocking metadata so large game lists cannot push it beyond
    // the bounded HTML read when Next streams a page.
    const headers = { Accept: 'text/html' };
    headers['User-Agent'] = 'ChessEver-Preview (compatible; Twitterbot/1.0)';
    const read = (url) => site.fetch(new Request(url, { headers, redirect: 'manual', signal }));
    const tournaments = newsEvents(site, page.source.pathname).catch(() => []);
    let response = await read(page.source);
    if ([301, 302, 307, 308].includes(response.status)) {
      const location = response.headers.get('Location');
      const next = location && URL.parse(location, page.source);
      await response.body?.cancel();
      const allowed = next?.origin === SITE && (events
        ? eventDocument(new Request(next), next) || pageDocument(new Request(next), next)?.source?.pathname.startsWith('/events/')
        : ['/broadcast', '/events'].includes(next.pathname) || pageDocument(new Request(next), next)?.source);
      if (!allowed) {
        return { skipCard: true, markup: preview(page, null, await listing) };
      }
      if (page.watchEmbed) {
        const target = pageDocument(new Request(next), next);
        if (!target?.watchEmbed) return { markup: preview(page) };
        page = target;
      }
      response = await read(next);
    }
    if (response.status === 404 || response.status === 410) {
      await response.body?.cancel();
      return gonePage(response.status);
    }
    if (!response.ok || !response.headers.get('Content-Type')?.startsWith('text/html')) {
      await response.body?.cancel();
      return { skipCard: response.status < 500, markup: preview(page, null, await listing) };
    }
    const content = await readPublicPage(response, page.source, page.summaryOnly, undefined, page.metadataOnly, page.shareUrl, page.canonical);
    if (content.seo?.missing) return missingPage();
    if (content.seo.news) {
      if (content.moveLinks?.size && content.blocks.length) {
        content.boards = await newsBoards(env, content.moveLinks).catch(() => null);
      }
      completeNewsArticle(content, await tournaments);
    }
    return {
      robots: content.seo.robots,
      newsDocument: Boolean(content.seo.news && content.blocks.length),
      canonical: content.seo.canonical || (page.watchEmbed ? page.canonical : undefined),
      head: page.watchEmbed ? await watchMetadata(page, content, content.seo.head || '') : content.seo.head,
      schema: content.schema,
      markup: page.metadataOnly ? '' : preview(page, content, await listing),
    };
  } catch {
    return { markup: preview(page, null, await listing) };
  }
}
