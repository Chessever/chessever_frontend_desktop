import { isApexAppPage } from './public_routes.js';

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
  ['/news', 'Chess News'], ['/auxnews', 'Auxiliary Chess News'], ['/home', 'ChessEver Home'],
  ['/events/chesscom', 'Chess.com Events'],
]);

const PUBLIC_DETAILS = [
  [/^\/events\/chesscom\/.+$/, 'Chess.com Events'],
  [/^\/watch\/creators\/language\/[a-z-]+$/, 'Chess Creators'],
  [/^\/watch\/(?:group|tour|round)\//, 'Watch Chess Live'],
  [/^\/chess-players\/.+$/, 'Chess players'],
  [/^\/player\/[a-z\d][a-z\d-]*\/(?:[1-9]\d{0,15}(?:-reused)?|memorial-[a-f0-9]{16})(?:\/(?:overview|about|games|events|news))?$/, 'Chess player profile'],
  [/^\/(?:news|auxnews)\/.+$/, 'Chess News'],
  [/^\/broadcast\/.+$/, 'Chess broadcast'],
  [/^\/calendar\/.+$/, 'Chess calendar event'],
  [/^\/games\/[\w.-]+(?:(?:%3A|:)[\w.-]+)?$/i, 'Chess game'],
  [/^\/collections\/[a-z\d][a-z\d-]{0,119}$/, 'Chess collection'],
];

const WORKSPACES = new Map([
  ['/analysis', ['Analysis board', 'Explore a chess position, test variations, and analyze games.']],
  ['/games/search', ['Chess game search', 'Find games by player, opening, or position.']],
  ['/collections', ['Collections', 'Browse chess collections and open collections shared with you.']],
  ['/books', ['Books', 'Browse chess books and open shared books.']],
  ['/folders', ['Folders', 'Open folders and organize your chess material.']],
  ['/databases', ['Databases', 'Browse game databases and manage your own imports.']],
  ['/players', ['Players', 'Open a player workspace to search and study their games.']],
  ['/favorites', ['Favorites', 'Open your saved players, events, and games.']],
  ['/countrymen', ['Countrymen', 'Find players and events by federation.']],
  ['/library', ['Library', 'Manage your chess books, databases, and games.']],
  ['/settings', ['Settings', 'Manage your ChessEver preferences.']],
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

const PUBLIC_FILTERS = new Set(['date', 'filter', 'status', 'page', 'year', 'list', 'scope', 'language', 'gender']);
const SCHEMA_TYPES = new Set([
  'Article', 'BreadcrumbList', 'CollectionPage', 'EventSeries', 'FAQPage', 'ItemList', 'NewsArticle',
  'Organization', 'Person', 'ProfilePage', 'SoftwareApplication', 'SportsEvent', 'VideoObject', 'WebPage', 'WebSite',
]);

export function pageDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept)) || url.searchParams.has('code')) return null;
  const path = url.pathname.replace(/\/$/, '') || '/';
  const logical = path.replace(/^\/app(?=\/)/, '');
  const title = PUBLIC.get(logical) ?? PUBLIC_DETAILS.find(([pattern]) => pattern.test(logical))?.[1];
  const exactWorkspace = WORKSPACES.get(logical);
  const workspace = exactWorkspace ?? WORKSPACES.get(`/${logical.split('/')[1]}`);
  if (workspace && (exactWorkspace || !title || path.startsWith('/app/collections/'))) {
    const isPositionSearch = path === '/games/search';
    return { title: workspace[0], description: workspace[1], noindex: true,
      canonical: isPositionSearch ? `${SITE}/games/search` : null };
  }

  // Use the same public route boundary as the apex cutover. The explicit list
  // also includes app-host aliases and names for an upstream failure.
  const appOnlyPreview = /^\/(?:auxnews|calendar|discovery|games|player)(?:\/|$)/.test(logical);
  if (!title || (!appOnlyPreview && !isApexAppPage(url))) return null;
  const home = logical === '/' || logical === '/home';
  const source = new URL(home ? '/broadcast' : logical, SITE);
  for (const [key, value] of url.searchParams) {
    if (PUBLIC_FILTERS.has(key) && /^[\w-]{1,40}$/.test(value)) source.searchParams.set(key, value);
  }
  return {
    source, title, canonical: `${SITE}${source.pathname}`,
    description: home ? 'Follow live chess tournaments, browse upcoming events, and explore recent games.' : undefined,
    summaryOnly: /^\/(?:games|broadcast)\//.test(logical),
  };
}

const ESCAPED = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const escape = (text) => text.replace(/[&<>"']/g, (char) => ESCAPED[char]);
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ',
  ndash: '–', mdash: '—', lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', hellip: '…' };
const normalized = (text) => text.replace(/&(?:#(x[\da-f]+|\d+)|([a-z]+));/gi, (entity, numeric, name) => {
  if (!numeric) return Object.hasOwn(ENTITIES, name) ? ENTITIES[name] : entity;
  const code = numeric[0].toLowerCase() === 'x' ? Number.parseInt(numeric.slice(1), 16) : Number(numeric);
  return code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff) ? String.fromCodePoint(code) : '\ufffd';
}).replace(/\s+/g, ' ').trim();

function addSchema(raw, schema, summaryOnly) {
  try {
    const document = JSON.parse(raw);
    if (!['https://schema.org', 'https://schema.org/'].includes(document?.['@context'])) return;
    const nodes = Array.isArray(document['@graph']) ? document['@graph'] : [document];
    for (const node of nodes) {
      const types = [node?.['@type']].flat();
      if (types.some((type) => summaryOnly ? type === 'BreadcrumbList' : SCHEMA_TYPES.has(type))) schema.push(node);
    }
  } catch {
    // A partial or invalid script is independent of the visible page content.
  }
}

async function readPublicPage(response, source, summaryOnly) {
  const content = { heading: '', description: '', blocks: [], schema: [], links: new Map() };
  const rewriter = new HTMLRewriter().on('meta[name="description"]', {
    element(element) { content.description ||= element.getAttribute('content')?.trim().slice(0, 500) ?? ''; },
  });
  const collect = (selector, maxSize, save) => {
    let text;
    let href;
    rewriter.on(selector, {
      element(element) {
        text = '';
        href = element.getAttribute('href');
        const tag = element.tagName;
        element.onEndTag(() => save(text, tag, href));
      },
      text(chunk) {
        if (text.length < maxSize) text += chunk.text.slice(0, maxSize - text.length);
      },
    });
  };
  collect('h1', 300, (text) => { content.heading ||= normalized(text); });
  if (!summaryOnly) {
    collect('main h2, main h3, main p, article h2, article h3, article p', 1200, (text, tag) => {
      const copy = normalized(text);
      if (copy && content.blocks.length < 24) content.blocks.push([tag, copy]);
    });
    collect('main a, article a', 160, (text, _, href) => {
      if (!href || href.startsWith('#') || content.links.size >= 16) return;
      const target = URL.parse(href, source);
      const label = normalized(text);
      if (!label || target?.origin !== SITE || target.pathname === source.pathname ||
          !pageDocument(new Request(target), target)?.source) return;
      content.links.set(target.pathname, label);
    });
  }
  collect('script[type="application/ld+json"]', 128_000, (text) => addSchema(text, content.schema, summaryOnly));
  const reader = rewriter.transform(response).body.getReader();
  try {
    let size = 0;
    while (size < 768_000) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
    }
  } catch (error) {
    if (!content.heading && !content.description) throw error;
  } finally {
    await reader.cancel().catch(() => {});
  }
  return content;
}

function preview(page, upstream) {
  const heading = upstream?.heading || page.title;
  const description = upstream?.description || page.description;
  const blocks = [];
  const seen = new Set([heading, description]);
  for (const [tag, copy] of upstream?.blocks ?? []) {
    if (seen.has(copy)) continue;
    seen.add(copy);
    blocks.push(`<${tag}>${escape(copy)}</${tag}>`);
  }
  const schema = upstream?.schema.length
    ? `<script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': upstream.schema }).replaceAll('<', '\\u003c')}</script>`
    : '';
  const links = upstream?.links.size ? `<nav aria-label="Related pages">${Array.from(upstream.links,
    ([path, label]) => `<a href="${escape(path === '/' ? '.' : path.slice(1))}">${escape(label)}</a>`).join('')}</nav>` : '';
  return `<main><nav aria-label="ChessEver"><a href="home">ChessEver</a></nav><h1>${escape(heading)}</h1>` +
    `${description ? `<p>${escape(description)}</p>` : ''}${blocks.join('')}${links}</main>${schema}`;
}

export async function loadPageDocument(site, page) {
  if (!site || !page.source) return preview(page);
  try {
    const signal = AbortSignal.timeout(8000);
    const read = (url) => site.fetch(new Request(url, { headers: { Accept: 'text/html' }, redirect: 'manual', signal }));
    let response = await read(page.source);
    if ([301, 302, 307, 308].includes(response.status)) {
      const location = response.headers.get('Location');
      const next = location && URL.parse(location, page.source);
      await response.body?.cancel();
      if (next?.origin !== SITE || (!['/broadcast', '/events'].includes(next.pathname) &&
          !pageDocument(new Request(next), next)?.source)) return preview(page);
      response = await read(next);
    }
    if (!response.ok || !response.headers.get('Content-Type')?.startsWith('text/html')) {
      await response.body?.cancel();
      return preview(page);
    }
    return preview(page, await readPublicPage(response, page.source, page.summaryOnly));
  } catch {
    return preview(page);
  }
}
