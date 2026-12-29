import {
  icon,
  ib,
  escape as h,
  host,
  assets,
  refPath,
  words,
  boardInner,
  notation,
  miniBoard,
  results,
  compact,
  shortTitle,
  moveText,
} from '../src/format.mjs';
import { totals, dailyTrap, trapTile } from '../src/library.mjs';
import { starters, sideOf } from '../src/questions.mjs';

export const safeJSON = (value) =>
  JSON.stringify(value)
    .replaceAll('<', '\\u003c')
    .replaceAll('>', '\\u003e')
    .replaceAll('&', '\\u0026');
export const brand = `<a class="brand" href="${host}/" aria-label="ChessEver home"><img alt="" width="30" height="30" src="${assets}mark.png">ChessEver</a>`;

// The sidebar ends with the release, as in the app. The build fills it in.
export const frame = { release: '' };

// The frame of chessever.com: icons on the left, one tab for the open page.
const destinations = [
  ['Search', 'search', '/search'],
  ['Home', 'house', '/'],
  ['Events', 'calendar-days', '/events'],
  ['Creators', 'tv-minimal-play', '/watch/creators'],
  ['Rankings', 'users-round', '/rankings'],
  ['Library', 'library-big', '/databases'],
  ['Prepare', 'user-round-search', '/players'],
  ['Openings', 'compass', '/openings'],
  ['Board', 'board', '/analysis'],
  ['Play', 'gamepad-2', '/play'],
];
const siteLink = ([title, ico, path], cls = '', attributes = '') => {
  const here = path === '/openings';
  return `<a class="site-link ${cls}" ${attributes} href="${here ? path : host + path}" title="${title}" aria-label="${title}" ${here ? 'aria-current="true"' : ''}>${icon(ico, 18)}<span>${title}</span></a>`;
};
// src/account.mjs fills this row in. As it is sent, nobody is known yet.
const accountRow = `<a class="site-link account-row visitor asking" data-account href="${host}/app/profile" title="Sign in" aria-label="Sign in">${icon('log-in', 18)}<span>Sign in</span></a>`;
// The same column as the app's own sidebar (lib/desktop/shell/desktop_sidebar.dart).
const rail = () => `<aside class="site-rail" id="site-rail" aria-label="ChessEver sidebar">
   <div class="rail-head">${ib('menu', 'Expand sidebar', 'data-rail aria-expanded="false" aria-controls="site-nav"', 19)}</div>
   ${accountRow}
   <nav id="site-nav" aria-label="ChessEver">${destinations.map((row) => siteLink(row)).join('')}</nav>
   <div class="rail-end">${siteLink(['Get Premium', 'award', '/premium'], 'site-offer asking', 'data-premium')}
     ${siteLink(['Download app', 'install', '/apps'], 'site-offer')}
     ${siteLink(['Settings', 'settings', '/app/settings'], 'rail-settings')}
     <div class="rail-foot"><a class="icon-button" href="${host}/how-to-use" title="How to use" aria-label="How to use ChessEver">${icon('help', 16)}</a>${frame.release ? `<small>v${frame.release}</small>` : ''}</div>
   </div>
</aside>`;
export const savedButton = `<button type="button" data-saved class="saved-trigger" aria-label="Saved openings" title="Saved openings">${icon('heart', 18)}<span>Saved</span><b hidden></b></button>`;
export const searchField = (text = 'Search openings') =>
  `<button type="button" data-search class="search-field" aria-label="Search openings">${icon('search', 17)}<span>${text}</span></button>`;

function header() {
  return `<a class="skip" href="#content">Skip to content</a>
    ${rail()}<header class="mast"><div class="nav-shell">
      ${brand}<div class="site-tab"><a href="/openings" aria-current="page">${icon('compass', 18)}<span>Openings</span></a>
        <a class="tab-close" href="${host}/" aria-label="Close and go to ChessEver" title="Close">${icon('x', 16)}</a></div>
      <div class="top-actions">
        <button type="button" data-search class="icon-button" aria-label="Search openings">${icon('search', 21)}</button>
        ${savedButton}
        <button type="button" data-menu class="icon-button mobile-menu" aria-label="Open navigation">${icon('menu', 22)}</button>
      </div></div></header>`;
}
export const footer = `<footer class="site-footer"><a href="/openings">ChessEver Openings</a>
  <span>·</span><a href="/openings/credits">Sources &amp; licenses</a>
  <span>·</span><a href="${host}/privacy-policy">Privacy</a>
  <button class="link-button" data-shortcuts>${icon('keyboard', 16)} Shortcuts</button></footer>`;

export function shell({
  title,
  description,
  canonical,
  body,
  data,
  robots = '',
  schema = [],
  type = 'website',
  css,
  js,
  cover = false,
}) {
  const url = host + canonical;
  const image = host + assets + 'cover.webp';
  return `<!DOCTYPE html>
<html lang="en"><head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
  <title>${h(title)}</title><meta name="description" content="${h(description)}">
  ${robots ? `<meta name="robots" content="${robots}">` : ''}
  <link rel="canonical" href="${h(url)}"><meta name="theme-color" content="#141416">
  <meta name="color-scheme" content="dark"><link rel="icon" type="image/png" href="${assets}mark.png">
  <meta property="og:site_name" content="ChessEver"><meta property="og:type" content="${type}">
  <meta property="og:title" content="${h(title)}"><meta property="og:description" content="${h(description)}">
  <meta property="og:url" content="${h(url)}"><meta property="og:image" content="${image}">
  <meta property="og:image:alt" content="A white king on a blue chessboard">
  <meta name="twitter:card" content="summary_large_image">
  <link rel="preload" href="${assets}inter.woff2" as="font" type="font/woff2" crossorigin>
  ${cover ? `<link rel="preload" href="${assets}cover.webp" as="image">` : ''}
  <link rel="stylesheet" href="${assets}${css}">
  ${schema.length ? `<script type="application/ld+json">${safeJSON({ '@context': 'https://schema.org', '@graph': schema })}</script>` : ''}
  <script type="module" src="${assets}${js}"></script>
  </head>
  <body data-view="${data.view}">${header()}${body}
    <dialog class="modal" id="modal" aria-labelledby="modal-label"></dialog>
    <div id="toast" aria-live="polite" role="status" hidden></div>
    <script id="page-data" type="application/json">${safeJSON(data)}</script>
  </body></html>`;
}

export function crumbs(items) {
  return `<nav class="crumbs" aria-label="Breadcrumb">${items.map(({ url, name }) => `<a href="${url}">${h(name)}</a>`).join(icon('chevron-right', 14))}</nav>`;
}
export function breadSchema(items) {
  return {
    '@type': 'BreadcrumbList',
    itemListElement: items.map(({ name, url }, i) => ({
      '@type': 'ListItem',
      position: i + 1,
      name,
      item: host + url,
    })),
  };
}

// The twelve named openings with the most games in the ChessEver database. Whole
// first moves such as 1.d4 have their own section below.
const mostPlayed = [
  'sicilian-defense',
  'english-opening',
  'french-defense',
  'queens-gambit',
  'caro-kann-defense',
  'ruy-lopez',
  'kings-indian-defense',
  'italian-game',
  'queens-gambit-declined',
  'slav-defense',
  'pirc-defense',
  'nimzo-indian-defense',
];
// Position of the day. Each one takes a sacrifice or a quiet move, and Stockfish
// puts the answer at least two pawns ahead of every other move.
const famousTraps = [
  'elephant-trap',
  'blackburne-shilling-trap',
  'legals-mate',
  'noahs-ark-trap',
  'siberian-trap',
  'fishing-pole-trap',
  'lasker-trap',
  'fried-liver-attack',
  'englund-gambit',
];
// Every game that reached a line, also the few that stopped right there. That
// number is in the row of the position before it.
function gamesIn(book, u) {
  const moves = u.split(' '),
    last = moves.pop();
  const row = book.snapshots[moves.join(' ')]?.rows.find((r) => r.u === last);
  return compact(row?.n ?? totals(book.snapshots[u]).n);
}
function tile(o, book) {
  const { u } = o.lines[0],
    sum = totals(book.snapshots[u]);
  return `<article class="tile"><a href="${refPath(o)}">${miniBoard(o.lines[0].k, o.lines[0].u)}
    <span class="tile-text"><strong>${h(o.title.replace(/ \(.*\)$/, ''))}</strong><small>${h(moveText(o.lines[0].s))}</small><small>${gamesIn(book, u)} games</small></span>${results(sum)}</a>
    <button type="button" class="card-save icon-button" data-save="${o.id}" aria-label="Save ${h(o.title)}" title="Save ${h(o.title)}">${icon('heart', 18)}</button></article>`;
}
// "1.c4 e6 (Agincourt Defense)": the name is what matters in the list.
const replyName = (o) => {
  const name = shortTitle(o.title);
  return /^\d/.test(name) ? name.match(/\((.*)\)$/)?.[1] || name : name.replace(/ \(.*\)$/, '');
};
const firstNames = { e2e4: 'King’s Pawn', d2d4: 'Queen’s Pawn', g1f3: 'Zukertort', c2c4: 'English' };
function firstMoves(book) {
  const start = book.snapshots[''];
  const byLine = new Map();
  for (const o of book.items)
    for (const l of o.lines) {
      const known = byLine.get(l.u);
      if (!known || (o.article && !known.article)) byLine.set(l.u, o);
    }
  return ['e2e4', 'd2d4', 'g1f3', 'c2c4']
    .map((u) => {
      const snapshot = book.snapshots[u],
        san = start.rows.find((r) => r.u === u).s;
      const replies = snapshot.rows
        .map((r) => [r, byLine.get(u + ' ' + r.u)])
        .filter(([, o]) => o)
        .slice(0, 5)
        .map(
          ([r, o]) =>
            `<a href="${refPath(o)}"><b>1...${h(r.s)}</b><span>${h(replyName(o))}</span><i>${compact(r.n)}</i></a>`,
        )
        .join('');
      return `<article class="list-card"><header><h3>1.${h(san)}<small>${firstNames[u]} · ${gamesIn(book, u)} games</small></h3>
        <a class="text-link" href="/openings/explore#line=${u}">Explore</a></header>${replies}</article>`;
    })
    .join('');
}
// For someone who has no opening yet: what to try, for which side and why.
function starterTile(o, why) {
  const { k, u, s } = o.lines[0];
  const white = sideOf(o) === 'white';
  return `<a class="trap-tile" href="${refPath(o)}">${miniBoard(k, u)}<span><strong>${h(o.title.replace(/ \(.*\)$/, ''))}</strong>
    <span class="trap-hook">${h(why)}</span><small><i class="side ${white ? 'white' : 'black'}"></i>${white ? 'For White' : `For Black against 1.${h(words(s)[0])}`}</small></span></a>`;
}
export function home(book, opts) {
  const { items } = book;
  const featured = items.filter((o) => o.article);
  const traps = book.traps.cards;
  const famous = famousTraps.map((id) => traps.find((t) => t.id === id));
  const title = 'Chess Openings & Opening Explorer | ChessEver';
  const description =
    'Search 3,259 chess openings by name, ECO code or moves. Play through 495 guides, compare results in ChessEver games and watch opening traps.';
  const filters = [
    ['', 'Any'],
    ['e4', '1.e4'],
    ['d4', '1.d4'],
    ['c4', '1.c4'],
    ['Nf3', '1.Nf3'],
    ['other', 'Other'],
  ];
  const letters = Array.from(new Set(featured.map((o) => o.title[0].toUpperCase()))).sort();
  const all = letters
    .map((letter) => {
      const group = featured
        .filter((o) => o.title[0].toUpperCase() === letter)
        .sort((a, b) => a.title.localeCompare(b.title, 'en'));
      return `<div class="letter"><h3>${h(letter)}</h3>${group.map((o) => `<a href="${refPath(o)}">${h(o.title)}</a>`).join('')}</div>`;
    })
    .join('');
  const shown = (id, label, on = false) =>
    `<button type="button" data-show="${id}" aria-pressed="${on}">${label}</button>`;
  const body = `<main id="content" class="library" data-showing="popular">
    <div class="page-tools">
      <h1>Openings</h1>
      <div class="segmented" role="group" aria-label="Openings to show">${shown('popular', 'Popular', true)}${shown('all', 'All openings')}${shown('traps', 'Traps')}</div>
      <div class="segmented lib-switch" role="group" aria-label="Filter by first move">
        ${filters.map(([v, label]) => `<button type="button" data-first="${v}" aria-pressed="${!v}">${label}</button>`).join('')}</div>
      <div class="segmented trap-switch" role="group" aria-label="Who wins"><button type="button" data-wins="" aria-pressed="true">Both sides</button><button type="button" data-wins="w" aria-pressed="false">White wins</button><button type="button" data-wins="b" aria-pressed="false">Black wins</button></div>
      <span class="push">${searchField('Search by name, ECO code or moves')}${savedButton}</span>
    </div>
    <div class="shelves">
      <section class="shelf" aria-labelledby="most-played"><div class="lib-head"><h2 id="most-played">Most played</h2><button type="button" class="text-link" data-show="all">All ${featured.length} guides</button></div>
        <div class="tiles">${mostPlayed.map((id) => tile(book.entries[id], book)).join('')}</div></section>
      <section class="shelf" aria-labelledby="start-here"><h2 id="start-here">Good first openings</h2>
        <div class="trap-tiles first-openings">${starters.map(([id, why]) => starterTile(book.entries[id], why)).join('')}</div></section>
      <section class="shelf" aria-labelledby="first-moves"><div class="lib-head"><h2 id="first-moves">By first move</h2>
        <a href="/openings/explore" class="text-link">Start from move one</a></div>
        <div class="list-cards">${firstMoves(book)}</div></section>
      <section class="shelf" aria-labelledby="today-trap"><div class="lib-head"><h2 id="today-trap">Traps of the day</h2>
        <button type="button" class="text-link" data-show="traps">All ${traps.length} traps</button></div>
        <div id="daily-traps">${dailyTrap(famous[0])}${dailyTrap(famous[1])}${dailyTrap(famous[2])}</div></section>
      <section class="shelf" aria-labelledby="famous-traps"><h2 id="famous-traps">Famous traps</h2>
        <div class="trap-tiles">${famous.map((t) => trapTile(t)).join('')}</div></section>
    </div>
    <section class="trap-gallery" aria-label="Opening traps">
      <div class="trap-filter"><div class="chips" id="trap-groups" role="group" aria-label="Opening"></div></div>
      <p id="trap-total" role="status" class="sr-only"></p><div id="trap-tiles"></div></section>
    <section class="library-body" aria-label="All openings">
      <div class="lib-tools">
        <div class="lib-controls">
          <button type="button" class="control movie-filter" data-videos aria-pressed="false" aria-label="Show attached videos">${icon('video', 17)} Videos</button>
          <button type="button" data-lib-filters class="control" aria-label="Filters" title="Filters">${icon('sliders-horizontal', 16)}<span>Filters</span></button>
          <label class="control sort-menu">${icon('arrow-up-down', 16, 'sort-icon')}<span id="sort-text">By opening</span>${icon('chevron-down', 14)}<select id="sort-by" aria-label="Sort guides"><option value="start">By opening</option><option value="name">A to Z</option><option value="eco">ECO code</option><option value="lines">Most lines</option></select></label>
        </div>
      </div>
      <div hidden id="chosen-filters"></div>
      <section id="video-collection" hidden aria-label="Attached videos"></section>
      <div class="chips" id="families" role="group" aria-label="Opening"></div>
      <div id="opening-sections"></div>
      <div class="cards" id="cards"></div>
      <div class="more-guides"><button data-more-guides type="button" class="secondary">Show more openings ${icon('chevron-down', 16)}</button>
      <span role="status" id="lib-total"></span></div>
      <details class="directory" id="directory"><summary>A to Z ${icon('chevron-down')}</summary>
      <div class="letter-grid">${all}</div></details>
    </section>
    ${footer}
    </main>`;
  const canonical = '/openings';
  const schema = [
    {
      '@type': 'CollectionPage',
      name: 'Chess openings',
      url: host + canonical,
      description,
      mainEntity: {
        '@type': 'ItemList',
        numberOfItems: featured.length,
        itemListElement: featured.slice(0, 12).map((o, i) => ({
          '@type': 'ListItem',
          position: i + 1,
          url: host + refPath(o),
          name: o.title,
        })),
      },
    },
  ];
  return shell({
    title,
    description,
    canonical,
    schema,
    body,
    data: { view: 'library', traps },
    ...opts,
  });
}

export function stage(line) {
  const ply = words(line.u).length,
    turn = ply % 2 ? 'Black' : 'White';
  return `<aside class="stage" aria-label="Interactive board">
    <p class="sr-only" id="turn" role="status" aria-live="polite">${turn} to move</p>
    <div class="player-plate" hidden></div>
    <div class="board-wrap">
      <div class="bar" role="img" aria-label="Engine evaluation" id="bar"><span></span><i></i><b>…</b></div>
      <div class="board" id="board" role="group" aria-label="Chessboard. Select a piece and its destination or drag to move.">
        ${boardInner(line.k, line.u)}<svg id="arrows" class="arrows" viewBox="0 0 800 800" aria-hidden="true"></svg>
      </div>
      <div class="board-note" id="board-note" hidden></div>
    </div>
    <div class="player-plate" hidden></div>
    <div class="moves-shell"><div class="notation" id="notation" role="group" aria-label="Played moves">${notation(line.s, ply)}</div>
    </div>
    <div class="toolbar">
      <div class="aux left">${ib('repeat-2', 'Flip board (F)', 'data-action="flip"', 20)}${ib('settings-2', 'Board settings', 'data-settings', 19)}</div>
      <div class="navigation">
        ${ib('chevrons-left', 'First position (Home)', 'data-action="first"', 21)}
        ${ib('chevron-left', 'Previous move (←)', 'data-action="prev"', 23)}
        ${ib('play', 'Replay line (Space)', 'data-action="play"', 19)}
        ${ib('chevron-right', 'Next move (→)', 'data-action="next"', 23)}
        ${ib('chevrons-right', 'Last position (End)', 'data-action="last"', 21)}
      </div>
      <div class="aux right">${ib('rotate-ccw', 'Return to the opening (R)', 'data-action="reset"', 18)}${ib('ellipsis', 'Position tools', 'data-board-tools', 21)}</div>
    </div>
    <section class="engine" aria-label="Engine">
      <header><strong>SF 19</strong><span id="depth"></span><a class="control play-here" data-play-here href="${host}/play" aria-label="Play from here">${icon('gamepad-2', 18)}<span>Play<i> from here</i></span></a><button role="switch" aria-checked="true" aria-label="Engine" type="button" data-engine class="switch"></button></header>
      <div id="engine-lines">${[0, 1, 2].map((n) => `<button type="button" class="pv" data-pv="${n}" disabled><b>${n ? '' : '…'}</b><span></span></button>`).join('')}</div>
    </section>
    <div id="session" hidden></div>
    <noscript>Enable JavaScript to play moves, use Stockfish and see current games. The guides can be read below.</noscript>
  </aside>`;
}
