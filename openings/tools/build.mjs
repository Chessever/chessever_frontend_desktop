import { loadBook } from './load-book.mjs';
import { loadTraps } from './traps.mjs';
import { fileURLToPath } from 'node:url';
import {
  readFileSync as read,
  writeFileSync as write,
  mkdirSync as mkdir,
  cpSync,
  existsSync,
} from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { createHash } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { dirname } from 'node:path';
import { build } from 'esbuild';
import { Chess } from 'chess.js';
import { assets, host, guidePath, refPath, words, escape as h } from '../src/format.mjs';
import { featured, tags } from '../src/library.mjs';
import { videoFile } from '../src/video-links.mjs';
import { videoTargets } from '../src/video-targets.mjs';
import { study } from './article.mjs';
import { Line } from '../src/chess.mjs';
import { MOST_MOVES, reached } from '../server/reached.mjs';
import { home, shell, crumbs, frame } from './shell.mjs';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
const output = 'dist/',
  bundle = output + 'opening-assets/',
  pageDir = output + '_book/';
function save(path, content) {
  mkdir(dirname(path), { recursive: true });
  write(path, content);
}
function json(name) {
  return JSON.parse(read(name, 'utf8'));
}
const book = loadBook();
const { entries, guides, codes } = book;
book.snapshots = json('data/snapshots.json');
// Model games, by the ID each has in ChessEver's own games table. A row holds
// what the lists show and the first moves, to match the board's position.
const model = JSON.parse(gunzipSync(read('data/model-games.json.gz')));
// Notes printed with some of these games in books and magazines that are out of
// copyright. See SOURCES.md.
const gameNotes = json('data/game-notes.json');
// The place is in the line above the note already.
const place = /^[A-Z\u00c0-\u017d][\w\u00c0-\u017e-]*(?: (?:del|aan|[A-Z\u00c0-\u017d][\w\u00c0-\u017e-]*))*\. (?=[A-Z])/;
const notedBy = (id) => {
  const from = gameNotes.sources[gameNotes.games[id]?.[0]];
  return from ? from.by || from.title : undefined;
};
for (const id of Object.keys(gameNotes.games)) if (!model.games[id]) throw Error('Notes for an unknown game ' + id);
book.models = {};
for (const [id, rows] of Object.entries(model.guides)) {
  if (!guides[id]) throw Error('Unknown model game selection ' + id);
  if (rows.length)
    book.models[id] = rows.map(([game, from, line, why]) => {
      const { d, e, w, b, r, u } = model.games[game];
      return { id: game, from, line, d, e, w, b, r, u: words(u).slice(0, 36).join(' '), ...(why ? { why: why.replace(place, '') } : {}), notes: notedBy(game) };
    });
}
// An arrow starts at a piece of its side, or where another arrow brought one
// (Nd2-f1, f1-g3). A plan for a pawn that is not there yet, b5-b4 while the pawn
// stands on b7, is only text.
function drawable(line, arrows) {
  const board = new Chess(new Line(line).now);
  let shown = [],
    left = arrows.split(' ');
  for (let more = true; more; ) {
    const next = left.filter(
      (a) =>
        board.get(a.slice(1, 3))?.color === a[0] ||
        shown.some((b) => b[0] === a[0] && b.slice(3, 5) === a.slice(1, 3)),
    );
    more = next.length > 0;
    shown = shown.concat(next);
    left = left.filter((a) => !next.includes(a));
  }
  return arrows.split(' ').filter((a) => shown.includes(a)).join(' ');
}
// Board positions and arrows for each article paragraph, in reading order.
const scenes = json('data/scenes.json');
for (const [id, guide] of Object.entries(guides)) {
  guide.sections.forEach((s, i) => {
    const list = scenes[id]?.[i];
    if (list?.length !== s.paragraphs.length) throw Error('Scenes are out of date for ' + id);
    s.scenes = list.map((scene) =>
      scene?.a ? { ...scene, a: drawable(scene.l || entries[id].lines[0].u, scene.a) } : scene,
    );
    for (const scene of list) if (scene?.l) new Line(scene.l);
  });
}
const manifest = json('data/analysis-videos.json');
const published = videoFile(manifest);
// The client bundles this file as provided. Reject extra fields and unreviewed
// URL parameters instead of shipping data the interface does not display.
if (!isDeepStrictEqual(manifest, { version: 1, videos: published }))
  throw Error('Use a reviewed export from My videos for data/analysis-videos.json.');
function validMark(board, mark) {
  if (!/^([a-h][1-8]){1,2}$/.test(mark)) return false;
  if (mark.length === 2) return true;
  const from = mark.slice(0, 2),
    to = mark.slice(2),
    p = board.get(from);
  if (!p) return false;
  // Arrows may show a defended square, a threat or a plan by the side
  // that is waiting. A pawn push is the one move that isn't an attack.
  if (board.attackers(to, p.color).includes(from)) return true;
  if (p.type !== 'p' || from[0] !== to[0] || board.get(to)) return false;
  const direction = p.color === 'w' ? 1 : -1;
  const step = (Number(to[1]) - Number(from[1])) * direction;
  return (
    step === 1 ||
    (step === 2 &&
      Number(from[1]) === (direction === 1 ? 2 : 7) &&
      !board.get(from[0] + (Number(from[1]) + direction)))
  );
}
// A plan belongs to an exact position, including any castling rights.
// Related ECO routes must never inherit arrows for a different board.
const ideas = json('data/ideas.json');
for (const [id, guide] of Object.entries(guides)) {
  const [marks, text] = ideas[id] || [];
  const key = entries[id].lines[0].k;
  const b = new Chess(key + ' 0 1');
  if (!text || !marks || !words(marks).every((mark) => validMark(b, mark)))
    throw Error('Check opening diagram for ' + id);
  guide.idea = { marks, text, key };
}
const weight = (o) =>
  featured.includes(o.id)
    ? featured.indexOf(o.id)
    : 100 + ({ flagship: 0, major: 1, concise: 2 }[guides[o.id]?.depth] ?? 3);
book.items = Object.values(entries).sort(
  (a, b) => weight(a) - weight(b) || a.title.localeCompare(b.title, 'en'),
);
// How often each name is played, as a step of half a power of two. Only the
// order of the search results uses it. Counted in the public game collections
// named in SOURCES.md.
const popularity = json('data/popularity.json');
book.under = {};
for (const o of book.items) {
  if (popularity[o.id]) o.pop = popularity[o.id];
  const a = guides[o.id];
  if (a)
    Object.assign(o, {
      count: a.main.length,
      ...tags(o, a),
    });
  const owner = entries[o.parent]?.guide || (!o.article && o.guide);
  if (owner && owner !== o.id) (book.under[owner] ??= []).push(o);
}
book.traps = loadTraps(book, model);
for (const o of book.items)
  if (guides[o.id]) o.traps = book.traps.counts[o.id];
const redirects = {};
for (const o of book.items) if (!o.article) redirects[o.id] = refPath(o);
save(pageDir + 'links.json', JSON.stringify(redirects));

// Inside the site's repository the pages say which release they belong to.
try {
  frame.release = read('../pubspec.yaml', 'utf8').match(/^version:\s*([\d.]+)/m)?.[1] || '';
} catch {
  /* A copy of this folder alone. */
}
cpSync('static', bundle, { recursive: true });
const sourceIcons = json('node_modules/lucide-static/icon-nodes.json');
// The icons used on chessever.com. Anything missing here falls back to Lucide.
const siteIcons = json('data/site-icons.json');
const icons =
  words(`search arrow-right arrow-left arrow-down arrow-up arrow-up-right chevron-right chevron-left chevron-up chevron-down chevrons-left chevrons-right
  book-open heart bookmark bookmark-check share-2 sliders-horizontal database cpu crosshair target compass git-fork swords
  trophy graduation-cap keyboard repeat-2 settings-2 rotate-ccw ellipsis play pause step-forward corner-down-left loader-circle
  check circle-check circle-alert triangle-alert plus minus x external-link clock-3 clock history save copy copy-check link download
  menu layout-grid list list-filter list-ordered info eye lock move-right move-up-right shuffle dices
  circle-help lightbulb settings volume-2 volume-x panel-top-close panel-top-open trash-2 timer
  arrow-left-right maximize-2 minimize-2 focus sun moon lock-keyhole refresh-cw flag chess-king chess-pawn chess-knight
  chess-bishop chess-queen chess-rook award check-check zap expand shrink shield-check rotate-cw keyboard-music
  mouse-pointer-click mouse-pointer-2 scan-line book-marked pencil ruler hand scan-eye dot square-arrow-out-up-right
  house calendar-days tv-minimal-play users-round library-big user-round-search grid-3x3 gamepad-2 panel-left-close panel-left-open
  board log-in install help feedback menu-open sync sync-off
  video step-back arrow-up-down rewind circle-play
  rows-3 clipboard clipboard-check filter fast-forward move-horizontal infinity circle-dot alarm-clock file-text corner-up-left`);
const sprite = icons
  .map((name) => {
    if (siteIcons[name])
      return `<symbol id="${name}" viewBox="0 -960 960 960"><path fill="currentColor" stroke="none" d="${siteIcons[name]}"/></symbol>`;
    if (name === 'board')
      return `<symbol id="board" viewBox="0 0 24 24"><g fill="currentColor" stroke="none"><path d="M3 3h18v18H3zm2 2v14h14V5z" fill-rule="evenodd"/><path d="${[0, 1, 2, 3].flatMap((r) => [0, 1].map((c) => `M${5 + ((r % 2) + c * 2) * 3.5} ${5 + r * 3.5}h3.5v3.5h-3.5z`)).join('')}"/></g></symbol>`;
    if (!sourceIcons[name]) {
      const path =
        'node_modules/lucide-static/icons/' +
        (name === 'circle-help' ? 'circle-question-mark' : name) +
        '.svg';
      if (!existsSync(path)) throw new Error('Icon not available ' + name);
      return (
        '<symbol id="' +
        name +
        '" viewBox="0 0 24 24">' +
        read(path, 'utf8')
          .split(/<svg[^>]*>/)
          .pop()
          .split('</svg>')[0] +
        '</symbol>'
      );
    }
    return `<symbol id="${name}" viewBox="0 0 24 24">${sourceIcons[name]
      .map(
        ([node, attrs]) =>
          `<${node} ${Object.entries(attrs)
            .map(([k, v]) => `${k}="${h(v)}"`)
            .join(' ')}/>`,
      )
      .join('')}</symbol>`;
  })
  .join('');
save(bundle + 'icons.svg', `<svg xmlns="http://www.w3.org/2000/svg">${sprite}</svg>`);

const opts = {};
for (const [ext, entry] of Object.entries({ js: 'src/app.mjs', css: 'styles/site.css' })) {
  const result = await build({
    entryPoints: [entry],
    bundle: true,
    format: 'esm',
    target: 'es2021',
    platform: 'browser',
    external: ['/opening-assets/*'],
    define: { __BOOK_FILE__: 'false' },
    write: false,
    minify: true,
    legalComments: 'none',
  });
  const file = result.outputFiles[0].contents;
  const hash = createHash('sha256').update(file).digest('hex').slice(0, 12);
  const name = 'book.' + hash + '.' + ext;
  save(bundle + name, file);
  opts[ext] = name;
}
const rules = (
  await build({
    entryPoints: ['node_modules/chess.js/dist/esm/chess.js'],
    bundle: true,
    format: 'esm',
    target: 'es2021',
    platform: 'neutral',
    write: false,
    minify: true,
    legalComments: 'none',
  })
).outputFiles[0].contents;
save(
  'server/rules.mjs',
  '// chess.js 1.4.0, BSD-2-Clause. See static/legal/chess-js.txt. Generated with tools/build.mjs.\n' +
    Buffer.from(rules).toString(),
);
const catalog = JSON.stringify({
  items: book.items,
  traps: book.traps.search,
  codes: Object.fromEntries(Object.entries(codes).map(([c, r]) => [c, { id: r.id, line: r.line }])),
});
save(bundle + 'catalog.json', catalog);
save(bundle + 'positions.json', gunzipSync(read('data/positions.json.gz')));
save(bundle + 'game-notes.json', JSON.stringify(gameNotes));
save(bundle + 'sample.json', JSON.stringify(book.snapshots));
save(pageDir + 'explore.html', study(book, opts));
save(pageDir + 'home.html', home(book, opts));
const target = videoTargets(book);
for (const row of published) {
  if (!target(row.target)) throw Error('Unknown video target ' + row.target);
}
const credits = [
  [
    'Opening names, codes and move orders',
    'Lichess chess-openings · CC0 1.0',
    'https://github.com/lichess-org/chess-openings',
  ],
  [
    'Chess pieces',
    'CBurnett set by Colin M. L. Burnett, converted to WebP · CC BY-SA 3.0',
    'https://creativecommons.org/licenses/by-sa/3.0/',
  ],
  [
    'Move symbols',
    'ChessEver. The limits for a mistake and a blunder follow Lichess',
    'https://github.com/lichess-org/lila',
  ],
  [
    'Notes to older games',
    'Capablanca, Lasker, Löwenthal, the British Chess Magazine and others, 1860–1928 · out of copyright. Each game names its own source',
    'https://www.gutenberg.org/ebooks/33870',
  ],
  ['Move rules', 'chess.js 1.4.0 · BSD 2-Clause', assets + 'legal/chess-js.txt'],
  [
    'Local analysis',
    'Stockfish 19 lite, via stockfish.js 19.0.1 · GPL v3',
    assets + 'stockfish/COPYING.txt',
  ],
  [
    'Engine source',
    'Stockfish.js · v19.0.1',
    'https://github.com/nmrugg/stockfish.js/tree/v19.0.1',
  ],
  ['Type', 'Inter · SIL Open Font License', assets + 'legal/inter.txt'],
  ['Icons', 'Material Symbols · Apache 2.0', assets + 'legal/material-symbols.txt'],
  ['More icons', 'Lucide · ISC and MIT', assets + 'legal/icons.txt'],
  ['Flags', 'flag-icons · MIT', assets + 'legal/flags.txt'],
];
const historySources = [
  ...new Set(Object.values(guides).flatMap((g) => g.history.flatMap((claim) => claim.source_ids))),
]
  .map((key) => book.sources[key])
  .sort((a, b) => a.title.localeCompare(b.title));
save(
  pageDir + 'credits.html',
  shell({
    ...opts,
    title: 'Opening Sources & Licenses | ChessEver',
    description: 'About the ChessEver opening guides, explorer data, engine and artwork.',
    canonical: '/openings/credits',
    robots: 'noindex, follow',
    data: { view: 'credits' },
    body: `<main id="content" class="simple-page">${crumbs([{ name: 'Openings', url: '/openings' }])}<h1>Sources &amp; licenses</h1><div class="prose">
<p>The guides and the traps are written for ChessEver. Their history draws on the sources at the end of this page. The Games tab shows games from ChessEver’s own database for the position on the board.</p>
<p>Move percentages describe wins for White, draws and wins for Black among games with a result. They are rounded to total 100%. The engine score uses White’s point of view. Stockfish runs locally when switched on.</p>
<p>Saved openings and preferences are stored on this device. See also the <a href="${host}/privacy-policy">privacy policy</a>.</p>
<h2>Video links</h2>
<p>You can save a link to an opening, a line or a game. Your additions stay in this browser unless you export them. Choosing to play a YouTube video connects to YouTube and loads its player. You can also open a link on the provider’s website. Twitch and Kick links go directly to the channel.</p>
${credits.map(([label, source, url]) => `<h2>${label}</h2><a href="${url}">${source}</a>`).join('')}
<h2>History in the guides</h2>
<ul class="source-list">${historySources.map((s) => `<li><a href="${h(s.url)}" target="_blank" rel="noopener noreferrer">${h(s.title)}</a> <span>${h(s.publisher)}</span></li>`).join('')}</ul></div></main>`,
  }),
);
save(
  pageDir + '404.html',
  shell({
    ...opts,
    title: 'Opening not found | ChessEver',
    description: 'Search the opening library.',
    canonical: '/openings',
    robots: 'noindex, follow',
    data: { view: 'missing' },
    body: `<main id="content" class="simple-page"><p class="code">404</p><h1>Opening not found</h1><p>Try a name, a move sequence or an ECO code from A00 to E99.</p><div class="missing-links"><button type="button" class="primary" data-search>Search openings</button><a class="text-link" href="/openings">Browse openings</a></div></main>`,
  }),
);

for (const id of Object.keys(guides)) save(pageDir + id + '.html', study(book, opts, { id }));
for (const code of Object.keys(codes)) save(pageDir + code + '.html', study(book, opts, { code }));
const paths = ['/openings', ...Object.keys(guides).sort().map(guidePath)];
const links = paths.map((path) => `<url><loc>${host}${path}</loc></url>`).join('\n');
save(
  pageDir + 'sitemap.xml',
  `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${links}\n</urlset>`,
);
// Every named position, for links from a game's opening label. When two names
// share a position, one with a guide of its own wins, then the closer name.
const named = {};
const closer = (a, b) => (!!a.article - !!b.article || a.id.split('/').length - b.id.split('/').length) > 0;
for (const o of book.items)
  for (const { k, u } of o.lines) {
    const place = k.split(' ', 2).join(' ');
    if (!named[place] || closer(o, named[place])) named[place] = o;
    if (words(u).length > MOST_MOVES) throw Error('Raise MOST_MOVES for ' + o.id);
  }
const places = Object.fromEntries(Object.entries(named).map(([place, o]) => [place, refPath(o)]));
for (const o of book.items)
  for (const { k, u } of o.lines)
    if (reached(words(u), places) !== places[k.split(' ', 2).join(' ')]) throw Error('Opening label misses ' + o.id);
save(pageDir + 'free-games.json', JSON.stringify(Object.keys(model.games)));
save(pageDir + 'reached.json', JSON.stringify(places));
console.log(
  `${paths.length} canonical URLs · ${Object.keys(codes).length} ECO routes · ${book.traps.all.length} traps`,
);
if (process.argv.includes('--portable')) {
  const { writePortable } = await import('./portable.mjs');
  await writePortable(book, opts);
}
