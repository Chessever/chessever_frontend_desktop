import { loadBook } from './load-book.mjs';
// Validate the documents delivered to a crawler and replay their linked moves.
// Run after npm run build. All checks are local, including opening snapshots.
import assert from 'node:assert/strict';
import { readFileSync as read, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { gunzipSync } from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { parse } from 'parse5';
import { Chess } from 'chess.js';
import { makeMove, Line, planned } from '../src/chess.mjs';
import {
  videoSource,
  videoFile,
  attachment,
  changeVideo,
  mergeVideos,
} from '../src/video-links.mjs';
import { videoTargets } from '../src/video-targets.mjs';
import { validTarget } from '../src/video-links.mjs';
import {
  positionKey,
  words,
  moveText,
  initial,
  host,
  refPath,
  guidePath,
  percentages,
} from '../src/format.mjs';
import {
  searchIndex,
  findMatches,
  correction,
  resultType,
  openingGroups,
} from '../src/library.mjs';
import { analysisLine } from '../src/evaluation.mjs';
import { asKey, parseMoves } from '../src/position-search.mjs';
import { requestFor, normalize, FREE_PLIES, PLIES } from '../server/gamebase.mjs';
import { readSession, sessionCookie, sessionCookies } from '../server/account.mjs';
import { OwnLines, moveTree, branches, treeHtml, treePgn } from '../src/own-lines.mjs';
import { answer, starters, sideOf } from '../src/questions.mjs';
import { openings, isBookPath } from '../server/worker.mjs';
import { localAssets } from '../serve.mjs';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
const data = loadBook();
const file = (f) => read('dist/' + f, 'utf8');
const json = (f) => JSON.parse(file(f));
const positions = json('opening-assets/positions.json');
const catalog = json('opening-assets/catalog.json');
const redirects = json('_book/links.json');
const { entries, guides, codes } = data;
assert.equal(Object.keys(positions).length, 7994);
assert.equal(catalog.items.length, 3259);
assert.equal(Object.keys(guides).length, 495);
assert.equal(Object.keys(codes).length, 500);
assert.equal(entries['kings-pawn-game'].eco, codes.C20.line.e);
assert.equal(codes.C20.line.u, 'e2e4 e7e5');
assert.equal(codes.B00.line.u, 'e2e4');
const watched = new Set();
// Published and personal links must identify the same board, even when two
// ECO positions share a guide or a game appears in more than one collection.
const resolveVideo = videoTargets(catalog);
for (const o of catalog.items) assert(resolveVideo('opening:' + (o.covered || o.id)), o.id);
assert.equal(resolveVideo('opening:B00').path, guidePath('B00') + '#videos');
assert.equal(
  resolveVideo('opening:kings-pawn-game').path,
  guidePath('kings-pawn-game') + '#videos',
);
assert.equal(resolveVideo('line:e2e4 c7c5').path, guidePath('explore') + '#line=e2e4.c7c5');
assert(!resolveVideo('line:e2e5'));
assert(!resolveVideo('opening:missing-guide'));
{
  // Local input only. The tests never resolve a provider URL over the network.
  const sample = 'demoBoard42';
  const watch = 'https://www.youtube.com/watch?v=' + sample;
  const clip = videoSource('See (youtu.be/' + sample + '?t=1h2m3s&end=3770&loop=1&si=unused).');
  assert.equal(clip.url, watch + '&start=3723&end=3770&loop=1');
  assert.equal(new URL(clip.embed).origin, 'https://www.youtube-nocookie.com');
  assert.equal(new URL(clip.embed).searchParams.get('playlist'), sample);
  assert.equal(new URL(clip.href).searchParams.get('t'), '3723s');
  assert.equal(videoSource('youtube.com/live/' + sample + '#t=90').url, watch + '&start=90');
  assert.equal(videoSource('youtube.com/shorts/' + sample).url, watch);
  assert.equal(videoSource('twitch.tv/Some_Chess/').url, 'https://www.twitch.tv/some_chess');
  assert.equal(videoSource('kick.com/Some-Chess').url, 'https://kick.com/some-chess');
  for (const s of [
    'twitch.tv/videos/123',
    'kick.com/settings',
    'host.invalid/?url=' + watch,
    watch + '&t=4:78',
    watch + '&start=90&end=80',
    watch + '&hl=bad%20code',
  ])
    assert.throws(() => videoSource(s));
  const initial = attachment({ target: 'opening:B00', url: watch, title: 'Example' });
  const other = { ...initial, target: 'line:e2e4' };
  const updated = { ...initial, url: clip.url };
  const rows = videoFile({ version: 1, videos: [initial, other] });
  assert.throws(() => videoFile({ version: 1, videos: [initial, updated] }));
  const next = changeVideo(rows, initial, updated);
  assert.deepEqual(mergeVideos(next, rows), [updated, other]);
  assert.deepEqual(changeVideo(next, updated, null), [other]);
  assert.throws(() => changeVideo(next, initial, null));
  assert.throws(() => changeVideo(next, null, initial));
}
const urls = [...file('_book/sitemap.xml').matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1]);
const canonical = new Set(['/openings', ...Object.keys(guides).map(guidePath)]);
assert.equal(urls.length, canonical.size);
assert.deepEqual(new Set(urls), new Set([...canonical].map((url) => host + url)));
const allowed = new Set([
  ...canonical,
  ...['explore', 'credits', ...Object.keys(codes)].map(guidePath),
]);
const titles = new Set(),
  descriptions = new Set(),
  refLinks = new Set(),
  linked = new Set(),
  checkedAssets = new Set();
const fens = new Map([['', { fen: new Chess().fen(), s: '' }]]);
function replay(u) {
  if (fens.has(u)) return fens.get(u);
  const i = u.lastIndexOf(' '),
    parent = replay(i < 0 ? '' : u.slice(0, i));
  try {
    const b = new Chess(parent.fen);
    const m = makeMove(b, u.slice(i + 1));
    fens.set(u, { fen: m.after, s: (parent.s + ' ' + m.san).trim() });
    return fens.get(u);
  } catch (error) {
    throw Error('Invalid line ' + u + ' (' + error.message + ')');
  }
}
function checkLine(line) {
  const { fen, s } = replay(line.u);
  if (line.k) assert.equal(positionKey(fen), line.k, line.u);
  if (line.s) assert.equal(s, line.s, line.u);
}
let chapters = 0,
  games = 0,
  annotations = 0,
  documents = 0;
for (const [epd, [id, u, owner]] of Object.entries(positions)) {
  assert.equal('p_' + createHash('sha256').update(epd).digest('hex').slice(0, 16), id);
  if (owner) assert(entries[owner], owner);
  checkLine({ u, k: epd });
}
for (const item of catalog.items) {
  assert(guides[item.guide], item.id);
  if (!item.article) assert.equal(redirects[item.id], refPath(item));
  const [path, fragment] = refPath(item).split('#');
  assert.equal(path, guidePath(item.guide), item.id);
  if (fragment) assert.equal(fragment, 'ref=' + item.id);
  const target = entries[fragment ? fragment.slice(4) : item.guide];
  assert.equal(target.lines[0].u, item.lines[0].u, 'Wrong opening move order for ' + item.id);
  for (const line of item.lines) checkLine(line);
}
for (const chapter of Object.values(guides)) {
  for (const line of [...chapter.main, ...chapter.games]) checkLine(line);
  chapters += chapter.main.length;
  games += chapter.games.length;
}
for (const paths of Object.values(data.relations)) for (const line of paths) checkLine(line);
for (const [u, snapshot] of Object.entries(json('opening-assets/sample.json'))) {
  for (const row of snapshot.rows) {
    const f = replay((u + ' ' + row.u).trim());
    assert.equal(words(f.s).at(-1), row.s);
    assert.equal(row.w + row.d + row.b, row.n);
  }
}
console.log(
  `Verified all ${Object.keys(positions).length} position IDs, ${chapters} main lines and ${games} game excerpts.`,
);
const svg = file('opening-assets/icons.svg');
function checkAsset(src) {
  if (!src || checkedAssets.has(src)) return;
  checkedAssets.add(src);
  const [path, icon] = src.split('#');
  if (path.startsWith('/opening-assets/')) {
    assert(existsSync('dist' + path), 'Missing asset ' + path);
    if (icon) assert(svg.includes('id="' + icon + '"'), 'Missing icon ' + icon);
  }
}
const text = (el) => (el.childNodes || []).map((child) => child.value ?? text(child)).join('');
function auditDoc(slug) {
  const route = guidePath(slug === 'home' ? '' : slug);
  const doc = parse(file('_book/' + slug + '.html'));
  const ids = new Set(),
    links = [],
    errors = [];
  let title = '',
    description = '',
    badge = '',
    href = '',
    page,
    article = false,
    h1 = 0,
    robots = '',
    squares = 0,
    paragraphs = 0;
  const check = (yes, msg) => {
    if (!yes) errors.push(msg);
  };
  function walk(node) {
    if (node.tagName) {
      const a = Object.fromEntries(node.attrs.map((x) => [x.name, x.value]));
      if (a['data-analysis'])
        check(resolveVideo(a['data-analysis']), 'unresolved video destination');
      if (a.id) {
        check(!ids.has(a.id), 'repeated ID ' + a.id);
        ids.add(a.id);
      }
      switch (node.tagName) {
        case 'title':
          title = text(node).trim();
          break;
        case 'h1':
          h1++;
          break;
        // The code is under the title and, for a phone, above the text.
        case 'b':
          if (a.class === 'eco') badge ||= text(node).trim();
          break;
        case 'p':
          paragraphs++;
          break;
        case 'meta':
          if (a.name === 'description') description = a.content;
          if (a.name === 'robots') robots = a.content;
          break;
        case 'link':
          if (a.rel === 'canonical') href = a.href;
          else checkAsset(a.href);
          break;
        case 'script':
          if (a.id === 'page-data') page = JSON.parse(text(node));
          if (a.type === 'application/ld+json') {
            const graph = JSON.parse(text(node))['@graph'];
            article = graph.some((n) => n['@type'] === 'Article');
          }
          checkAsset(a.src);
          break;
        case 'img':
          checkAsset(a.src);
          break;
        case 'use':
          checkAsset(a.href);
          break;
        case 'a':
          if (a.href) links.push(a.href);
          else errors.push('link without an href');
          break;
      }
      if (a['data-sq']) squares++;
      if (a['data-line']) {
        const u = a['data-line'];
        replay(u);
        if (a['data-step']) check(+a['data-step'] <= words(u).length, 'step past end of line');
        if (a.class?.includes('inline-move')) annotations++;
      }
      if (a['data-square']) check(/^[a-h][1-8]$/.test(a['data-square']), 'bad square');
      if (a['data-replay']) replay(a['data-replay']);
    }
    for (const child of node.childNodes || []) walk(child);
  }
  walk(doc);
  if (page?.seedId)
    check(resolveVideo('opening:' + page.seedId), 'incorrect video destination for guide or ECO');
  check(h1 === 1 && title && description && href, 'missing document metadata');
  check(href.startsWith(host + '/openings'), 'bad canonical');
  check(
    !title.includes('undefined') && !description.includes('undefined'),
    'invalid title or description',
  );
  if (canonical.has(route)) {
    check(href === host + route, 'canonical mismatch');
    check(!robots.includes('noindex'), 'canonical page is noindex');
    check(!titles.has(title), 'duplicate title');
    check(!descriptions.has(description), 'duplicate description');
    titles.add(title);
    descriptions.add(description);
  } else if (!codes[slug]) check(robots.includes('noindex'), 'non-guide is indexable');
  if (guides[slug]) {
    check(badge === entries[slug].eco, 'wrong guide ECO label');
    assert.equal(page.idea.key, entries[slug].lines[0].k);
    assert(page.idea.text && page.idea.marks);
    check(article && paragraphs >= 5, 'missing guide text or schema');
    check(page.id === slug && page.seedId === slug, 'wrong guide ID');
    // Every model game has a ChessEver ID and reaches the guide's position.
    check(page.models?.length > 0, 'guide without model games');
    assert.equal(new Set(page.models.map((g) => g.id)).size, page.models.length);
    for (const g of page.models) {
      assert(validTarget('game:' + g.id) && requestFor('game', new URLSearchParams({ id: g.id })));
      assert(['W', 'B', 'D'].includes(g.r) && g.w[0] && g.b[0] && /^\d{4}-\d\d-\d\d$/.test(g.d));
      assert(g.line === -1 || page.main[g.line], 'Model game names a missing line');
      const { fen } = replay(words(g.u).slice(0, g.from).join(' '));
      assert(
        entries[slug].lines.some((p) => p.k === positionKey(fen)),
        'Model game misses the opening ' + slug + ' ' + g.id,
      );
      modelGames.add(g.id);
    }
    check(
      ids.has('guide') && ids.has('games') && ids.has('lines') && ids.has('explorer'),
      'missing content',
    );
    // A trap belongs to a page when its moves pass through that opening before
    // the slip. The last position has to be a win for the right side.
    for (const s of page.stories || []) {
      const { fen } = replay(s.u);
      replay(s.instead);
      assert(s.hook && s.before && s.after && s.end && s.why, 'Unfinished trap ' + s.id);
      assert(words(s.u).length > s.slip, 'No slip in trap ' + s.id);
      // A symbol for the slip, and one of praise for whoever wins.
      assert.equal(s.marks?.length, words(s.u).length, 'Symbols of trap ' + s.id);
      assert.match(s.marks[s.slip], /[bmiw]/, 'No symbol on the slip of trap ' + s.id);
      assert.match(
        [...s.marks].filter((_, i) => i > s.slip && (i - s.slip) % 2).join(''),
        /[xtg]/,
        'Nothing good after the slip of trap ' + s.id,
      );
      const last = new Chess(fen);
      if (last.isCheckmate())
        assert.equal(last.turn(), s.win === 'w' ? 'b' : 'w', 'Wrong winner in trap ' + s.id);
      watched.add(s.id);
    }
    assert.equal(ids.has('traps'), !!page.stories?.length, 'Traps tab on ' + slug);
  }
  if (codes[slug]) {
    const source = codes[slug];
    check(badge === slug, 'wrong ECO label');
    if (source.line.u !== entries[page.id].lines[0].u) {
      check(title.startsWith(slug + ' · '), 'missing ECO in the variation title');
      check(description.includes(moveText(source.line.s)), 'wrong move order in the description');
    }
    assert.equal(page.code, slug);
    assert.deepEqual(page.line, source.line);
    const savedLine = codes[page.seedId]?.line || entries[page.seedId]?.lines[0];
    assert.equal(savedLine?.u, source.line.u, 'ECO bookmark changed position for ' + slug);
    check(href === host + guidePath(entries[source.id].guide), 'wrong ECO destination');
    check(canonical.has(href.slice(host.length)), 'no matching guide');
    if (source.alternate) checkLine(source.alternate);
  }
  if (page.line) {
    check(squares === 64, 'incomplete static board');
    checkLine(page.line);
  }
  if (guides[slug]) {
    const expected = catalog.items.filter((item) => refPath(item).startsWith(route + '#ref='));
    assert.deepEqual(
      page.references.map((o) => o.id),
      expected.map((o) => o.id),
    );
    for (const ref of page.references)
      assert.equal(
        ref.lines[0].u,
        entries[ref.id].lines[0].u,
        'Wrong embedded move order ' + ref.id,
      );
  }
  for (const link of links) {
    const url = new URL(link, host + route);
    if (link.startsWith('#')) {
      check(ids.has(link.slice(1)), 'missing target ' + link);
      continue;
    }
    if (url.origin !== host || !url.pathname.startsWith('/openings')) continue;
    check(allowed.has(url.pathname), 'bad internal link ' + link);
    if (url.hash.startsWith('#ref=')) {
      const id = url.hash.slice(5);
      check(!!entries[id] && refPath(entries[id]) === link, 'reference lost ' + id);
      refLinks.add(id);
    }
    if (slug === 'home') linked.add(url.pathname);
  }
  assert.deepEqual(errors, [], route + ' · ' + errors.slice(0, 4).join(', '));
  documents++;
}
const modelGames = new Set();
for (const slug of [
  'home',
  'credits',
  'explore',
  '404',
  ...Object.keys(guides),
  ...Object.keys(codes),
])
  auditDoc(slug);
{
  const home = JSON.parse(
    read('dist/_book/home.html', 'utf8').match(/id="page-data"[^>]*>(.*?)<\/script>/s)[1],
  );
  assert.deepEqual(watched, new Set(home.traps.map((t) => t.id)));
  assert.equal(catalog.traps.length, home.traps.length);
  for (const t of home.traps) assert(guides[t.home], 'No opening for trap ' + t.id);
  const names = home.traps.map((t) => t.name);
  assert.equal(new Set(names).size, names.length, 'Two traps share a name');
}
console.log('Verified ' + watched.size + ' traps to watch.');
console.log('Verified ' + modelGames.size + ' model games by ChessEver ID.');
// Notes from old books: every move in them has to be legal, and read as it is
// written, after the moves of the game that the note starts from.
{
  const notes = JSON.parse(read('data/game-notes.json', 'utf8'));
  const { games } = JSON.parse(gunzipSync(read('data/model-games.json.gz')));
  let count = 0,
    moves = 0;
  for (const [id, [source, ...list]] of Object.entries(notes.games)) {
    const from = notes.sources[source];
    assert(modelGames.has(id), 'Notes for a game no guide shows ' + id);
    assert(from?.title && from.year < 1931 && /^https:/.test(from.url), 'Notes without a source ' + id);
    const main = words(games[id].u);
    let last = 0;
    for (const [ply, ...parts] of list) {
      assert(ply > last && ply <= main.length && parts.length, 'Note out of place ' + id + ' ' + ply);
      last = ply;
      count++;
      for (const p of parts) {
        if (typeof p === 'string') continue;
        const path = [...main.slice(0, p[1]), ...words(p[2])];
        const { san } = new Line(path.join(' '));
        assert.equal(p[0].replace(/^\d+\.+\s?/, ''), san.at(-1), 'Wrong move in a note ' + id + ' ' + ply);
        const number = p[0].match(/^(\d+)(\.+)/);
        if (number)
          assert.equal(2 * number[1] - (number[2] === '.' ? 1 : 0), path.length, 'Wrong number in a note ' + id + ' ' + ply);
        moves++;
      }
    }
  }
  console.log(`Verified ${count} notes and ${moves} moves in them, in ${Object.keys(notes.games).length} games.`);
}
for (const route of canonical) assert(linked.has(route), 'missing from directory ' + route);
assert.equal(titles.size, 496);
assert.equal(descriptions.size, 496);
console.log(
  `Verified ${documents} rendered documents, ${titles.size} unique canonical titles and descriptions, all 500 ECO boards.`,
);
console.log(
  `Checked ${fens.size} distinct move prefixes, ${annotations} inline SAN links, ${refLinks.size} reference destinations and ${checkedAssets.size} asset references.`,
);

// Exercise public lookups against the exact output and an in-memory guest client.
// No web requests or production credentials are needed for this part.
const index = searchIndex(catalog);
const [kingPawn] = findMatches(catalog, index, 'B00', 1);
const [openGame] = findMatches(catalog, index, 'C20', 1);
assert.equal(kingPawn.id, openGame.id);
assert.notEqual(kingPawn.title, openGame.title);
assert(!kingPawn.title.includes('e5'));
assert(openGame.title.includes('e5'));
// A reader can save an ECO move order beside a similarly named guide.
const savedTargets = new Map();
function checkSavedTarget(item) {
  const name = [resultType(item), item.eco, item.title].join(' ');
  const key = item.lines[0].u;
  if (savedTargets.has(name))
    assert.equal(savedTargets.get(name), key, 'Ambiguous bookmark ' + name);
  savedTargets.set(name, key);
}
for (const item of catalog.items) checkSavedTarget(item);
for (const code of Object.keys(codes)) {
  const [match] = findMatches(catalog, index, code.toLowerCase(), 1);
  assert.equal(match?.href, guidePath(code));
  assert.deepEqual(match.lines[0], codes[code].line);
  if (match.lines[0].u !== entries[match.id].lines[0].u) checkSavedTarget(match);
}
assert.equal(findMatches(catalog, index, 'elephant trap', 1)[0].id, 'trap:elephant-trap');
// What people type, and the opening they mean.
for (const [text, id] of Object.entries({
  sicilian: 'sicilian-defense',
  spanish: 'ruy-lopez',
  russian: 'petrovs-defense',
  berlin: 'ruy-lopez/berlin-defense',
  najdorf: 'sicilian-defense/najdorf-variation',
  kan: 'sicilian-defense/kan-variation',
  carokann: 'caro-kann-defense',
  kingsindian: 'kings-indian-defense',
  'caro advance': 'caro-kann-defense/advance-variation',
  qgd: 'queens-gambit-declined',
  sicilain: 'sicilian-defense',
  grunfled: 'grunfeld-defense',
  'ruy lopes': 'ruy-lopez',
  'c3 sicilian': 'sicilian-defense/alapin-variation',
  'open sicilian': 'sicilian-defense/open',
  'french winawer': 'french-defense/winawer-variation',
  'nimzo e3': 'nimzo-indian-defense/rubinstein-system',
  '1 e4 c5 2 nf3 d6 3 d4 cxd4 4 nxd4 nf6 5 nc3 a6': 'sicilian-defense/najdorf-variation',
})) {
  const matches = findMatches(catalog, index, text, 1);
  const [found] = matches.length
    ? matches
    : findMatches(catalog, index, correction(index, text), 1);
  assert.equal(found?.id, id, 'Search for ' + text);
}
assert.equal(correction(index, 'zzzzqqqq'), '');
// Whole questions, and the first opening they lead to.
for (const [text, id] of Object.entries({
  'how to beat the london': 'london-system',
  'how do i play the caro kann': 'caro-kann-defense',
  'learn sicilan': 'sicilian-defense',
  'best opening for beginners': 'italian-game',
  'easy opening for white': 'italian-game',
  'best opening for black': 'caro-kann-defense',
  'best defense against 1.e4': 'caro-kann-defense',
  'what to play against d4': 'queens-gambit-declined',
  'solid openings for black': 'caro-kann-defense',
  'caro kann traps': 'caro-kann-defense',
  '4 move checkmate': 'trap:scholars-mate',
}))
  assert.equal(answer(catalog, index, text)?.list[0].id, id, 'Question ' + text);
// Names stay names.
for (const text of ['sicilian', 'fried liver', 'gambit', 'elephant trap', 'B90', 'quiet'])
  assert.equal(answer(catalog, index, text), null, text + ' is no question');
// A first opening is one that its own guide gives to beginners.
for (const [id] of starters) {
  const o = catalog.items.find((x) => x.id === id);
  assert(o?.article && o.level === 0, id + ' is not for beginners');
}
assert.equal(sideOf(entries['kings-indian-defense']), 'black');
assert.equal(sideOf(entries['italian-game']), 'white');
// Every guide has a section on the openings page.
const guideItems = catalog.items.filter((o) => o.article);
assert.equal(openingGroups(guideItems).flatMap(([, all]) => all).length, guideItems.length);
const { line: najdorf } = codes.B90;
assert.equal(parseMoves('1.e4 c5 2.Nf3 d6 3.d4 cxd4 4.Nxd4 Nf6 5.Nc3 a6').u, najdorf.u);
assert.equal(asKey(najdorf.k + ' 0 6'), najdorf.k);
assert.equal(parseMoves('e2e4 e7e6 g1f3')?.s, 'e4 e6 Nf3');
assert.equal(parseMoves('1.e4 1…c5 2.Nf3 d6 1/2-1/2')?.s, 'e4 c5 Nf3 d6');
assert.equal(parseMoves('1.e4 e5 2.Nf3 1–0')?.s, 'e4 e5 Nf3');
assert.equal(
  asKey('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1'),
  parseMoves('e4').k,
);
assert.equal(parseMoves('e2e4 e7e6 e2e4'), null);
// A game as a file has it, and texts that only look like one.
assert.equal(
  parseMoves('[Event "A (B) {C}"]\n[Result "1-0"]\n\n1. e4 {a (b} c5 $1 (1... e5 2. Nf3 (2. f4)) 2. Nf3 ; so\nd6 1-0').s,
  'e4 c5 Nf3 d6',
);
const longGame = 'Nf3 Nf6 Ng1 Ng8 '.repeat(100);
assert.equal(parseMoves(longGame).path.length, 300);
for (const text of ['', '(', '{', '[', '1.', 'It was 1.e4', '('.repeat(1e6), '{('.repeat(5e5), 'e4 '.repeat(4e5), ' '.repeat(1e6) + '('])
  assert.equal(parseMoves(text), null);
assert.equal(findMatches(catalog, index, 'Caro-Kann Defence', 1)[0].id, 'caro-kann-defense');
const played = new Line(najdorf.u);
const original = played.now;
assert.throws(() => played.load('e2e4 a7a5 a1a4'));
assert.equal(played.now, original);
played.add('c1g5');
played.seek(10);
played.add('c1e3');
const reloaded = new Chess();
reloaded.loadPgn(played.export('Najdorf'));
assert.equal(reloaded.fen(), played.now);
const loop = words('g1f3 g8f6 f3g1 f6g8');
const repeat = new Line([...loop, ...loop, ...loop, ...loop]);
assert.equal(repeat.status.detail, 'Fivefold repetition');
assert(repeat.status.ended);
repeat.seek(8);
assert.equal(repeat.status.text, 'Threefold repetition');
assert(!repeat.status.ended);
repeat.seek(7);
assert.equal(repeat.repetitions, 2);
repeat.add('d7d6');
assert.equal(repeat.repetitions, 1);
assert.equal(repeat.status.text, 'White to move');
assert.equal(analysisLine('info depth 10 score cp 54 pv c7c5', 'b').display, '-0.54');
assert.equal(analysisLine('info depth 10 score cp 34 pv e2e4', 'w').badge, '+0.3');
assert.equal(analysisLine('info depth 10 score mate -2 pv e7e5', 'b').display, '#2');
assert.equal(analysisLine('info depth 10 score mate 2 pv e7e5', 'b').height.toFixed(1), '3.4');
assert.equal(analysisLine('info depth 10 score cp 32 lowerbound pv e2e4', 'w'), undefined);
for (const row of [
  { w: 1, b: 1, d: 1 },
  { w: 9, b: 91, d: 0 },
  { w: 1104, b: 291, d: 232 },
]) {
  assert.equal(
    percentages(row).reduce((sum, n) => sum + n),
    100,
  );
}
const params = (s) => new URLSearchParams(s);
const request = (kind, s) => requestFor(kind, params(s));
const free = Array(FREE_PLIES / 4)
  .fill('g1f3.g8f6.f3g1.f6g8')
  .join('.');
assert.equal(request('moves', 'line=' + free).moves.length, 20);
const shuffled = (n) => Array(n / 4).fill('g1f3.g8f6.f3g1.f6g8').join('.');
assert.equal(request('moves', 'line=' + free + '.e2e4').moves.length, 21);
assert.equal(request('moves', 'line=' + shuffled(PLIES)).moves.length, PLIES);
assert.equal(request('moves', 'line=' + shuffled(PLIES) + '.e2e4'), null);
assert.equal(positionKey(request('moves', '').fen), initial);
for (const bad of [
  'line=e2e6',
  'line=e2e4q',
  'line=e2e4..e7e5',
  'line=e2e4&line=d2d4',
  'page=20',
  'sort=unknown',
  'minRating=1',
  'timeControl=STANDARD',
  'yearFrom=1700',
  'fen=arbitrary',
]) {
  assert.equal(request('games', bad), null, bad);
}
for (const bad of ['', 'id=1', 'id=a..b/../c', 'id=01234567-0123-4567-89ab-0123456789ab&page=1'])
  assert.equal(request('game', bad), null, bad);
const p = request('games', 'timeControl=BLITZ&minRating=2200&yearFrom=2020&page=19&sort=avgElo');
assert.equal(p.minRating, 2200);
assert.equal(p.pageNumber, 19);
assert.equal(p.yearFrom, 2020);
assert.equal(p.orderBy[0].field, 'avgElo');
// Top games are strong classical games over the board, by rating or by date.
for (const [sort, field] of [['top', 'avgElo'], ['recent', 'date']]) {
  const top = request('games', 'line=e2e4&sort=' + sort);
  assert.deepEqual(
    [top.sortBy, top.orderBy[0].field, top.timeControl, top.isOnline, top.minRating, top.maxRating],
    [field, field, 'CLASSICAL', false, 2500, 2870],
  );
}
assert.equal(request('games', 'line=e2e4&sort=top&timeControl=BLITZ&minRating=2700').minRating, 2700);
const preCastle = request('moves', 'line=e2e4.e7e5.g1f3.b8c6.f1c4.g8f6');
const m = { white: 10, black: 12, draws: 8, lastPlayed: '2026-06-01' };
const valid = normalize(
  'moves',
  {
    data: {
      moves: [
        { ...m, uci: 'e1h1' },
        { ...m, uci: 'e4e7' },
      ],
    },
  },
  preCastle.fen,
);
assert.equal(valid.rows.length, 1);
assert.equal(valid.rows[0].s, 'O-O');
assert.equal(valid.rows[0].n, 30);
// A player's country arrives as a code, as a name or not at all.
const flagged = normalize('games', {
  data: [
    ['United States of America', 'RUS'],
    ['FIDE', 'Unknown'],
  ].map(([whiteFed, blackFed]) => ({
    id: '00000000-0000-4000-8000-000000000000',
    result: 'W',
    white: 'White',
    black: 'Kasparov, G',
    blackFideId: '4100018',
    whiteFed,
    blackFed,
  })),
});
assert.deepEqual(flagged.games.map((g) => [g.w.fed, g.b.fed]), [['USA', 'RUS'], ['FID', 'RUS']]);
assert(!isBookPath('/app/openings/B90'));
assert(!isBookPath('/explorer'));
const records = new Map();
let calls = 0;
const ctx = {
  waitUntil(job) {
    return job;
  },
};
const env = {
  ASSETS: localAssets,
  SUPABASE_URL: 'https://guest.invalid',
  SUPABASE_ANON_KEY: 'local-test',
  BOOK_CACHE: {
    match(req) {
      return records.get(req.url)?.clone();
    },
    async put(req, res) {
      records.set(req.url, res);
    },
  },
  async BOOK_FETCH(endpoint, options) {
    calls++;
    assert.equal(options.redirect, 'manual');
    if (endpoint.endsWith('/api/game/01234567-0123-4567-89ab-0123456789ab?includePgn=true')) {
      return Response.json({
        data: {
          id: '01234567-0123-4567-89ab-0123456789ab',
          result: 'B',
          date: '2026-08-17',
          event: 'Test Open',
          whiteName: 'One, Player',
          blackName: 'Two, Player',
          blackElo: 2500,
          pgn: '[Round "3.1"]\n[WhiteTitle "GM"]\n\n1. e4 {[%clk 1:30:00]} c5 (1... e5 2. Nf3) 2. Nf3 $1 d6 0-1',
        },
      });
    }
    if (endpoint.includes('/rest/v1/games?')) {
      const q = new URL(endpoint).searchParams;
      assert.equal(q.get('limit'), '1');
      if (q.get('id') !== 'eq.1IAn5ryb') return Response.json([]);
      return Response.json([
        {
          id: '1IAn5ryb',
          status: '0-1',
          game_day: '2026-08-17',
          players: [{ fed: 'HUN' }, { fed: 'GER' }],
          pgn: '[Event "Kanizsa Open"]\n[White "Varga, Csaba Zoltan"]\n[Black "Kantor, Gergely"]\n[Round "3.36"]\n[WhiteElo "2260"]\n[BroadcastName "Kanizsa Open 2026 | Group A"]\n\n1. e4 { [%eval 0.18] } 1... e5 2. Ke2 $2 { Mistake. } 0-1',
        },
      ]);
    }
    assert(!endpoint.includes('/api/game/'));
    const body = JSON.parse(options.body);
    assert.equal(positionKey(body.fen), najdorf.k);
    if (endpoint.endsWith('aggregates/query')) {
      return Response.json({ data: { moves: [{ ...m, uci: 'c1g5' }] } });
    }
    return Response.json({
      data: [
        {
          id: '01234567-0123-4567-89ab-0123456789ab',
          whiteCanonicalName: '曹咏菁',
          black: '陈楚嫣',
          event: '总决赛',
          result: 'D',
          continuation: ['c1g5', 'e7e6'],
        },
      ],
      metadata: { hasMore: true },
    });
  },
};
// The test games stand in for games of a guide.
const guideGames = {
  fetch: async (req) =>
    new URL(req.url).pathname === '/_book/free-games.json'
      ? Response.json(['01234567-0123-4567-89ab-0123456789ab', '11111111-0123-4567-89ab-0123456789ab', '1IAn5ryb', 'zzzzzzzz'])
      : localAssets.fetch(req),
};
env.ASSETS = guideGames;
const get = (path, method = 'GET', overrides = {}) =>
  openings(new Request(host + path, { method }), { ...env, ...overrides }, ctx);
// Between two releases a page still gets a script that asks again, and styles.
const late = await get('/opening-assets/book.0123456789ab.js');
assert.equal(late.status, 200);
assert.equal(late.headers.get('Cache-Control'), 'no-store');
assert.match(await late.text(), /import\(at\.href\)/);
const lateStyles = await get('/opening-assets/book.0123456789ab.css');
assert.equal(lateStyles.status, 200);
assert.equal(lateStyles.headers.get('Cache-Control'), 'no-store');
assert.match(lateStyles.headers.get('Content-Type'), /text\/css/);
assert.equal((await get('/opening-assets/other.js')).status, 404);
const line = 'line=' + najdorf.u.replaceAll(' ', '.');
const rows = await (await get('/openings/api/moves?' + line + '&minRating=2200')).json();
assert.equal(rows.rows[0].s, 'Bg5');
assert.equal((await get('/openings/api/moves?minRating=2200&' + line)).status, 200);
assert.equal(calls, 1);
const gamesPage = await (await get('/openings/api/games?' + line)).json();
assert.equal(gamesPage.games[0].event, '总决赛');
assert.equal(gamesPage.games[0].w.name, '曹咏菁');
assert.equal(gamesPage.games[0].b.name, '陈楚嫣');
assert.equal(gamesPage.more, true);
assert.equal(calls, 2);
const opened = await get('/openings/api/game?id=01234567-0123-4567-89AB-0123456789AB');
assert.match(opened.headers.get('Cache-Control'), /max-age=3600/);
const { game: sheet } = await opened.json();
assert.equal(sheet.u, 'e2e4 c7c5 g1f3 d7d6');
assert.deepEqual([sheet.round, sheet.result, sheet.event], ['3.1', 'B', 'Test Open']);
assert.equal(sheet.b.elo, 2500);
assert.equal((await get('/openings/api/game?id=11111111-0123-4567-89ab-0123456789ab')).status, 503);
assert.equal((await get('/openings/api/game?id=x')).status, 400);
// Any other game of the database is Premium.
assert.equal((await get('/openings/api/game?id=22222222-0123-4567-89ab-0123456789ab')).status, 401);
const cast = (await (await get('/openings/api/game?id=1IAn5ryb')).json()).game;
assert.equal(cast.u, 'e2e4 e7e5 e1e2');
assert.deepEqual(
  [cast.event, cast.date, cast.round, cast.result, cast.w.fed, cast.b.fed, cast.w.elo],
  ['Kanizsa Open 2026 · Group A', '2026-08-17', '3.36', 'B', 'HUN', 'GER', 2260],
);
assert.equal((await get('/openings/api/game?id=zzzzzzzz')).status, 503);
assert.equal((await get('/openings/B90', 'HEAD')).body, null);
assert.equal((await get('/openings/b90?traps=1')).headers.get('Location'), '/openings/B90?traps=1');
assert.equal((await get('/openings/B90/')).headers.get('Location'), '/openings/B90');
assert.equal((await get('/openings/api/moves?line=a1a5')).status, 400);
assert.equal((await get('/openings/api/games', 'GET', { SUPABASE_ANON_KEY: '' })).status, 503);
assert.equal(
  (
    await get('/openings/api/moves', 'GET', {
      OPENINGS_LIMITER: { limit: async () => ({ success: false }) },
    })
  ).status,
  429,
);
assert.equal((await get('/openings/B90', 'POST')).status, 405);
assert.equal((await get('/_book/B90.html')).status, 404);
assert.equal((await get('/openings/not-a-real-opening')).status, 404);
for (const [id, to] of Object.entries(redirects).filter((_, i) => i % 99 === 0)) {
  assert.equal((await get(guidePath(id))).headers.get('Location'), to);
}
// Plans in the text are arrows only where the piece can go.
assert.equal(planned(najdorf.k + ' 0 1', '...e5'), 'e7e5');
assert.equal(planned(najdorf.k + ' 0 1', 'Bg5'), 'c1g5');
assert.equal(planned(najdorf.k + ' 0 1', '...Rc8'), '');
// Someone's own moves stay in the notation next to each other.
let stored = {};
const storage = { read: () => stored, save: (key, value) => (stored = value) };
const seed = 'e2e4 c7c5';
const own = new OwnLines('test', storage);
for (const u of ['e2e4 c7c5 g1f3', 'e2e4 c7c5 g1f3 d7d6', 'e2e4 c7c5 b1c3', 'e2e4 c7c5 g1f3 b8c6', 'e2e4 c7c5 g1f3']) own.add(u);
assert.deepEqual(own.lines, ['e2e4 c7c5 g1f3 d7d6', 'e2e4 c7c5 b1c3', 'e2e4 c7c5 g1f3 b8c6']);
assert.deepEqual(new OwnLines('test', storage).lines, own.lines);
assert.deepEqual(new OwnLines('other', storage).lines, []);
assert.equal(own.next(seed), own.lines[0]);
assert.equal(own.next('e2e4 c7c5 b1c3'), '');
const tries = moveTree([seed, ...own.lines, 'e2e4 c7c5 c2c3']);
assert(branches(tries) && !branches(moveTree([seed, own.lines[0]])));
const written = treeHtml(tries, 'e2e4 c7c5 c2c3', () => '');
assert.equal(written.match(/class="try"/g).length, 3);
assert.equal(written.match(/data-ply=/g).length, 3);
assert.match(treePgn(tries, 'Mine'), /\n\n1\. e4 c5 2\. Nf3 \(2\. Nc3\) \(2\. c3\) 2\.\.\. d6 \(2\.\.\. Nc6\) \*\n$/);
own.remove('e2e4 c7c5 g1f3 b8c6', seed);
assert.deepEqual(own.lines, ['e2e4 c7c5 g1f3 d7d6', 'e2e4 c7c5 b1c3']);
own.remove('e2e4 c7c5 g1f3', seed);
assert.deepEqual(own.lines, ['e2e4 c7c5 b1c3']);
own.clear();
assert.deepEqual(stored, {});
stored = { test: { lines: ['e2e5', 'e2e4', 7] } };
assert.deepEqual(new OwnLines('test', storage).lines, ['e2e4']);
// Two tabs of one browser, and a browser that has no room.
stored = {};
const [here, there] = [new OwnLines('test', storage), new OwnLines('test', storage)];
here.add('e2e4');
there.add('d2d4');
here.add('c2c4');
assert.deepEqual(stored.test.lines, ['e2e4', 'd2d4', 'c2c4']);
there.remove('e2e4', '');
here.add('g1f3');
assert.deepEqual(stored.test.lines, ['d2d4', 'c2c4', 'g1f3']);
const full = new OwnLines('test', { read: () => stored, save: () => false });
full.add('b2b3');
full.add('a2a3');
assert.deepEqual(full.lines, ['d2d4', 'c2c4', 'g1f3', 'b2b3', 'a2a3']);

// The reader's account, from the sign-in the app keeps in its cookies.
const token = (id, seconds) =>
  ['{"alg":"none"}', JSON.stringify({ sub: id, exp: Math.floor(Date.now() / 1000) + seconds })]
    .map((part) => Buffer.from(part).toString('base64url'))
    .concat('sign')
    .join('.');
const session = (id, seconds = 3000, user = {}) => ({
  access_token: token(id, seconds),
  refresh_token: 'refresh-' + id,
  token_type: 'bearer',
  expires_in: 3600,
  user: { id, email: id + '@example.com', user_metadata: { full_name: 'Żuk Łukasz ' + 'x'.repeat(9), ...user } },
});
const jar = async (value, before, name = 'chessever.com') =>
  (await sessionCookies(value, before, name)).map((line) => line.split(';')[0]).join('; ');
// More than one cookie, and there and back.
const large = session('large', 3000, { note: [...Array(9000)].map((_, i) => ((i * 7919) % 9973).toString(36)).join('') });
const largeJar = await jar(large);
assert(+largeJar.match(/session=(\d)/)[1] > 2);
assert.deepEqual(await readSession(sessionCookie('theme=dark; ' + largeJar)), large);
const lines = await sessionCookies(session('free'), sessionCookie(largeJar), 'chessever.com');
assert(lines.some((line) => line.startsWith('chessever-app-session.1=; Max-Age=0')));
assert(lines.every((line) => line.endsWith('; Domain=chessever.com; Path=/; Secure; SameSite=Lax')));
assert.equal(sessionCookie(''), null);
assert.equal(sessionCookie('chessever-app-session=0'), '');
assert.equal(sessionCookie('chessever-app-session=2; chessever-app-session.0=abc'), null);
assert.equal(await readSession('damaged'), null);
const asked = [];
const accounts = async (endpoint, options) => {
  const path = new URL(endpoint).pathname;
  asked.push(path);
  assert.equal(options.redirect, 'manual');
  const bearer = options.headers.Authorization?.slice(7) || '';
  const id = bearer === 'local-test' ? '' : bearer && JSON.parse(Buffer.from(bearer.split('.')[1], 'base64url')).sub;
  if (path === '/functions/v1/entitlement') {
    if (id === 'down') return Response.json({}, { status: 500 });
    if (id === 'revoked') return Response.json({ error: 'unauthorized' }, { status: 401 });
    return Response.json({ is_premium: id === 'member' || id === 'late' });
  }
  if (path === '/rest/v1/user_play_profiles')
    return Response.json(id === 'member' ? [{ display_name: ' Magnus ' }] : []);
  if (path === '/auth/v1/token') {
    const old = JSON.parse(options.body).refresh_token;
    if (old === 'refresh-gone') return Response.json({ error: 'invalid_grant' }, { status: 400 });
    return Response.json({ ...session(old.slice(8)), refresh_token: 'next' });
  }
  const body = JSON.parse(options.body);
  assert.equal(bearer, 'local-test');
  assert(body.moves.length > FREE_PLIES);
  return path.endsWith('aggregates/query')
    ? Response.json({ data: { moves: [{ ...m, uci: 'd7d5' }] } })
    : Response.json({ data: [], metadata: { hasMore: false } });
};
const as = (cookie, path, options = {}) =>
  openings(
    new Request(host + path, { ...options, headers: { ...(cookie ? { Cookie: cookie } : {}), ...options.headers } }),
    { ...env, BOOK_FETCH: accounts },
    ctx,
  );
const accountOf = async (cookie, options) => {
  const answer = await as(cookie, '/openings/api/account', options);
  assert.equal(answer.headers.get('Cache-Control'), 'private, no-store');
  return { status: answer.status, cookies: answer.headers.getSetCookie(), ...(await answer.json()) };
};
assert.equal((await accountOf('')).signedIn, false);
assert.equal((await accountOf('chessever-app-session=0')).signedIn, false);
assert.equal((await accountOf('chessever-app-session=1; chessever-app-session.0=damaged')).signedIn, false);
assert.equal((await accountOf(await jar({ ...session('guest'), user: { id: 'guest', is_anonymous: true } }))).signedIn, false);
assert.equal(asked.length, 0);
const member = await jar(session('member', 3000, { avatar_url: 'https://lh3.googleusercontent.com/a/b=s96-c' }));
const memberNow = await accountOf(member);
assert.deepEqual(
  [memberNow.name, memberNow.premium, memberNow.avatar, memberNow.cookies.length, memberNow.session],
  ['Magnus', true, 'https://lh3.googleusercontent.com/a/b=s96-c', 0, undefined],
);
const freeJar = await jar(session('free', 3000, { avatar_url: 'https://elsewhere.example/a.png' }));
const freeNow = await accountOf(freeJar);
assert.deepEqual([freeNow.name, freeNow.premium, freeNow.avatar], ['Żuk Łukasz xxxxxxxxx', false, '']);
// An hour is over: a new token, and cookies for it that open pages follow.
const lateNow = await accountOf(await jar(session('late', -60)));
assert.deepEqual([lateNow.premium, lateNow.session.refresh_token], [true, 'next']);
assert.equal((await readSession(sessionCookie(lateNow.cookies.map((c) => c.split(';')[0]).join('; ')))).refresh_token, 'next');
const gone = await accountOf(await jar(session('gone', -60)));
assert.deepEqual([gone.signedIn, gone.cookies.length], [false, 0]);
// Nothing is known when the lookup fails, and nobody is signed out for it.
assert.deepEqual([(await accountOf(await jar(session('down')))).status, asked.at(-1)], [503, '/rest/v1/user_play_profiles']);
assert.equal((await accountOf(await jar(session('revoked')))).signedIn, false);
// The app's own copy brings lost cookies back, for this site only.
const copied = { method: 'POST', body: JSON.stringify(session('member')) };
assert.equal((await accountOf('', { ...copied, headers: { Origin: host } })).cookies.length, 2);
assert.equal((await accountOf('', { ...copied, headers: { Origin: 'https://elsewhere.example' } })).status, 403);
assert.equal((await accountOf('chessever-app-session=0', { ...copied, headers: { Origin: host } })).signedIn, false);
assert.equal((await accountOf(member, { headers: { 'Sec-Fetch-Site': 'cross-site' } })).status, 403);
// Past move 10 the lists are for members, also when the cache has them.
for (const kind of ['moves', 'games']) {
  const deepLine = `/openings/api/${kind}?line=${shuffled(FREE_PLIES)}.g1f3`;
  const status = async (cookie) => (await as(cookie, deepLine)).status;
  assert.deepEqual([await status(''), await status(freeJar), await status(await jar(session('late', -60)))], [401, 403, 401]);
  const list = await as(member, deepLine);
  assert.equal(list.status, 200);
  assert.match(list.headers.get('Cache-Control'), /^private/);
  assert.equal(records.size > 0 && (await as(member, deepLine)).status, 200);
  assert.deepEqual([await status(''), await status(freeJar), await status(await jar(session('down')))], [401, 403, 503]);
}
assert.equal((await as(member, '/openings/api/game?id=22222222-0123-4567-89ab-0123456789ab')).status, 503);
assert.equal((await as(freeJar, '/openings/api/game?id=22222222-0123-4567-89ab-0123456789ab')).status, 403);
console.log(
  'Verified accounts, Premium, ECO search, PGN round trips, analysis signs, UTF-8, guest limits, caching and public routes.',
);
