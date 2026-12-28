// The traps, matched to the openings they belong to by position.
import { readFileSync } from 'node:fs';
import { traps as rows, alsoIn, classic } from '../data/traps.mjs';
import { Line } from '../src/chess.mjs';
import { Chess } from 'chess.js';
import { positionKey, lastName } from '../src/format.mjs';

// Black's moves start with three dots, as in the guides. The single character
// for them lets a line end between the dots and the move.
const dots = (text) => text.replace(/\u2026(?=[a-hKQRBNO])/g, '...');
function compile([id, name, win, san, safe, ...texts]) {
  const [hook, before, after, end, why] = texts.map((t) => t && dots(t));
  const game = new Chess();
  let slip = -1;
  for (const [i, move] of san.split(' ').entries()) {
    if (move.endsWith('?')) slip = i;
    game.move(move.replace('?', ''), { strict: true });
  }
  if (slip < 0) throw Error('No slip in trap ' + id);
  const u = game.history({ verbose: true }).map((m) => m.lan);
  const line = new Line(u);
  const other = new Chess(line.states[slip]);
  const instead = u.slice(0, slip).concat(other.move(safe, { strict: true }).lan).join(' ');
  const keys = line.states.slice(0, slip + 1).map(positionKey);
  return { id, name, win, u: u.join(' '), slip, safe, instead, hook, before, after, end, why, keys };
}
const marks = JSON.parse(readFileSync('data/trap-marks.json', 'utf8'));
// "Ruy Lopez: Open Defense" and "Siberian Trap in the Smith-Morra Gambit":
// the opening people know is enough on a card.
const fullNames = {
  'Alekhine Defense': "Alekhine's Defense",
  'Petrov Defense': "Petrov's Defense",
  'Caro-Kann': 'Caro-Kann Defense',
  'Four Knights': 'Four Knights Game',
  'Two Knights': 'Two Knights Defense',
  'Nimzo-Indian': 'Nimzo-Indian Defense',
  "Queen's Indian": "Queen's Indian Defense",
  'QGD Orthodox': "Queen's Gambit Declined",
};
const family = (title) => {
  const name = title
    .split(': ')[0]
    .replace(/ \(.*\)$/, '')
    .replace(/^.*\b(?:Trap|Mate)\b.* in the /, '');
  return fullNames[name] || name;
};
// Sections of the gallery. Openings with only a trap or two share one.
const sections = [
  ["King's Gambit", /^King's Gambit/],
  ["Queen's Gambit, Slav and Catalan", /^(Catalan|Queen's Gambit|Slav|Semi-Slav|Tarrasch|Englund)/],
  ["London and Queen's Pawn", /^(London|Jobava|Queen's Pawn|Torre|Trompowsky|Richter|Blackmar)/],
  ['Indian Defenses', /Indian Defenses?$|^(Benoni|Benko|Gr\u00fcnfeld)/],
  ['Pirc and Modern', /^(Pirc|Modern)/],
  ['English, R\u00e9ti and others', /^(English|R\u00e9ti|Zukertort|King's Indian Attack|Nimzo-Larsen|Bird|Polish|Barnes)/],
  ['Four Knights Game', /^(Four|Three) Knights/],
  ["Bishop's Opening and Danish", /^(Bishop's|Danish)/],
  ['Rare replies to 1.e4', /^(King's Pawn|Alekhine|Latvian|Nimzowitsch|Owen|Ponziani|Mikenas)/],
];
const section = (name) => sections.find(([, match]) => match.test(name))?.[0] || name;
// `games` has the ID of one real game for the traps that happened in one.
export function loadTraps(book, { games = {}, traps: played = {} } = {}) {
  const all = rows.map(compile);
  // The symbols: one letter per move, from tools/grade_traps.mjs.
  for (const t of all) {
    [t.marks, t.safeMark] = marks[t.id] || [];
    if (t.marks?.length !== t.u.split(' ').length)
      throw Error('No symbols for trap ' + t.id + '. Run tools/trap_evals.py and grade_traps.mjs');
  }
  if (new Set(all.map((t) => t.id)).size !== all.length) throw Error('Two traps share an ID');
  for (const id of Object.keys(classic))
    if (!all.some((t) => t.id === id)) throw Error('No trap for the game ' + id);
  const guides = book.items.filter((o) => o.article);
  // A trap lives with the most specific opening it passes through.
  for (const t of all) {
    let deepest = -1;
    const named = alsoIn[t.id];
    if (named && !guides.some((o) => o.id === named)) throw Error('No opening ' + named);
    for (const o of guides)
      for (const l of o.lines) {
        const at = t.keys.indexOf(l.k);
        if (at > deepest) {
          deepest = at;
          t.home = o.id;
          t.opening = family(o.title);
        }
      }
    if (named) t.home = named;
    if (!t.home) throw Error('No opening for trap ' + t.id);
    // The gallery is grouped by the opening at the root of that page.
    t.group = section(family(book.entries[t.home.split('/')[0]].title));
    // Inside its section a card names the variation, or the opening if the
    // section holds several.
    const { title } = book.entries[t.home];
    const shared = sections.some(([label]) => label === t.group);
    const name = shared
      ? t.opening
      : lastName(title).replace(/ \(.*\)$/, '').replace(/^.*\bTrap\b.* in the /, '');
    t.line = [t.group, t.name].includes(name) ? '' : name;
    const real = (played[t.id] || []).map((id) => ({ id, ...games[id] }));
    if (real.length) t.games = real.map(({ id, d, e, w, b, r }) => ({ id, d, e, w, b, r }));
    else if (classic[t.id]) t.classic = classic[t.id];
  }
  // Traps that pass through this opening, then the ones that leave its main
  // line latest. A page without traps of its own still has something to show.
  const most = 120;
  const counts = {};
  function near(item) {
    // The King's Pawn Game is 1.e4 e5, also when its page knows 1.e4 as well.
    const start = item.lines[0].u;
    const lines = item.lines.filter((l) => l.u === start || !(start + ' ').startsWith(l.u + ' '));
    // The ones that spring soonest after this position come first.
    const wait = (t) =>
      Math.min(
        ...lines.map((l) => t.keys.lastIndexOf(l.k)).filter((at) => at >= 0).map((at) => t.slip - at),
        alsoIn[t.id] === item.id ? 0 : Infinity,
      );
    const own = all.filter((t) => wait(t) < Infinity).sort((a, b) => wait(a) - wait(b));
    counts[item.id] = own.length;
    const path = new Line(start).states.map(positionKey);
    const shared = (t) => path.findLastIndex((k) => t.keys.includes(k));
    const others = all
      .filter((t) => !own.includes(t) && shared(t) >= 2)
      .sort((a, b) => shared(b) - shared(a));
    return [
      // A card in the gallery links here, so this page has to have the trap.
      ...own.filter((t, i) => i < most || t.home === item.id).map((t) => [all.indexOf(t), 1]),
      ...others.slice(0, Math.max(0, 6 - own.length)).map((t) => [all.indexOf(t), 0]),
    ];
  }
  // What the openings page and the search need.
  const cards = all.map((t) => {
    const line = new Line(t.u);
    return {
      id: t.id,
      name: t.name,
      hook: t.hook,
      win: t.win,
      home: t.home,
      opening: t.opening,
      group: t.group,
      line: t.line,
      first: ((m) => (['e4', 'd4', 'c4', 'Nf3'].includes(m) ? m : 'other'))(line.san[0]),
      k: line.states[t.slip].split(' ').slice(0, 4).join(' '),
      u: line.moves[t.slip - 1] || '',
      // The move that tempts.
      slip: line.moves[t.slip].slice(0, 4),
    };
  });
  const search = all.map((t) => {
    const line = new Line(t.u);
    return {
      id: t.id,
      name: t.name,
      home: t.home,
      eco: book.entries[t.home].eco,
      u: t.u,
      s: line.san.join(' '),
    };
  });
  // Plain data: the single-file reader builds its pages from this in the browser.
  const pages = Object.fromEntries(guides.map((o) => [o.id, near(o)]));
  return { all: all.map(({ keys, group, line, ...t }) => t), pages, counts, cards, search };
}
