import { words, searchFold, refPath } from './format.mjs';
import { findMatches, correction } from './library.mjs';

// Good first openings, the first of them for White. Each one is a guide whose own
// level starts at "beginner" or "all levels"; tools/audit.mjs checks that.
export const starters = [
  ['italian-game', 'Natural moves, quick castling and an eye on f7.'],
  ['london-system', 'The same setup against almost anything. The plans matter more than memory.'],
  ['scotch-game', 'Opens the center on move three, with a clear plan and less theory.'],
  ['vienna-game', 'Quiet or a gambit: you choose after two moves.'],
  ['caro-kann-defense', 'Reliable and solid, and the bishop from c8 still gets out.'],
  ['scandinavian-defense', 'Easy to learn: you are in your opening on move one.'],
  ['kings-pawn-game', 'The classical answer, 1...e5. Open lines and quick development.'],
  ['queens-gambit-declined', 'The classical answer to 1.d4. A strong center first, then the pieces.'],
];
// The side an opening belongs to: a defense is Black's, and any other opening
// belongs to whoever made the move that names it.
export const sideOf = (o) =>
  /defense|countergambit|(?:accepted|declined)$/i.test(o.title) || words(o.lines[0].u).length % 2 === 0
    ? 'black'
    : 'white';

// Words around the opening in a question. They are in no name, or say nothing.
const filler = new Set(
  words(`how to do does did i you can could should would we it is are be get
  the a an and or for with as in on of from at by my your me their his her when after if
  beat beating stop stopping crush defeat destroy counter refute win punish fight face facing meet meeting handle
  play playing played plays learn learning study start starting use using know teach
  against vs versus answer answers response responses respond reply replies
  what which who why where best better good great top strongest favorite popular most common
  opening openings defense defenses chess guide guides theory tutorial explained lesson lessons course tips advice help
  opponent opponents someone people player players move moves first one white black`),
);
const easy = new Set(words('beginner beginners beginning easy easiest simple simplest newbie novice kid kids basic basics starter starters'));
const manners = {
  Attacking: 'aggressive attacking sharp tactical dynamic active',
  Solid: 'solid safe safest sound',
  Positional: 'positional strategic quiet calm slow',
  Gambit: 'gambits',
};
const mannerOf = (w) => Object.keys(manners).find((k) => words(manners[k]).includes(w));
// These say that it is a question, also when a name happens to have the words.
const asking = new Set(
  words('how what which why best good better easiest easy simple against beat stop learn play beginner beginners opponent'),
);
// The other name of a few things people look for.
const spoken = [
  [/\b(?:4|four)[ -]?moves? (?:check)?mate\b/, 'scholars mate'],
  [/\bcheckmates?\b/, 'mate'],
];
const opening = /^(?:\d+\.*)?(e4|d4|c4|nf3)$/i;

function wish(data, text) {
  const all = words(text.toLowerCase().replace(/[^\p{L}\p{N}.'’ -]+/gu, ' '));
  const first = all.map((w) => w.match(opening)?.[1]).find(Boolean);
  const plain = all.filter((w) => !opening.test(w)).map(searchFold).flatMap(words);
  const has = (list) => plain.some((w) => list.includes(w));
  const manner = plain.map(mannerOf).find(Boolean);
  const simple = plain.some((w) => easy.has(w));
  const rest = plain.filter((w) => !/^\d+$/.test(w) && !filler.has(w) && !easy.has(w) && !mannerOf(w));
  const against = has(['against', 'vs', 'versus', 'beat', 'stop', 'counter', 'answer', 'answers', 'response', 'reply', 'meet', 'face']);
  // "Best opening for black", and what to do against a first move.
  const side = has(['black']) || (first && against) ? 'black' : has(['white']) ? 'white' : '';
  return { plain, rest, first, manner, simple, side };
}
function openingsFor(data, { first, manner, simple, side }) {
  const fits = (o) =>
    o?.article &&
    (!side || sideOf(o) === side) &&
    (!first || words(o.lines[0].s)[0].toLowerCase() === first.toLowerCase());
  const byId = new Map(data.items.map((o) => [o.id, o]));
  const known = data.items.filter((o) => fits(o) && !o.id.includes('/'));
  known.sort((a, b) => (b.pop || 0) - (a.pop || 0));
  const picks = manner
    ? known.filter((o) => o.style.includes(manner))
    : [...starters.map(([id]) => byId.get(id)).filter(fits), ...(simple ? known.filter((o) => o.level === 0) : known)];
  const list = [...new Set(picks)].slice(0, 12);
  const kind =
    manner === 'Gambit'
      ? 'Gambits'
      : manner
        ? manner + ' openings'
        : simple || !(side || first)
          ? 'Good first openings'
          : 'Openings';
  const caption =
    kind +
    (side ? ` for ${side === 'black' ? 'Black' : 'White'}` : '') +
    (first ? ` ${side === 'black' ? 'against' : 'with'} 1.${/^n/i.test(first) ? 'Nf3' : first}` : '');
  return { caption, list };
}
// A whole question, "how to beat the london" or "best opening for black". Null
// when the text is a name, a code or moves, which findMatches reads as they are.
export function answer(data, items, text, limit = 12) {
  const typed = searchFold(text);
  const other = spoken.reduce((s, [from, to]) => s.replace(from, to), typed);
  const w = wish(data, other === typed ? text : other);
  const direct = findMatches(data, items, text, limit);
  const question = w.plain.some((x) => asking.has(x)) || (!w.rest.length && !!w.side);
  if (!w.plain.length || (direct.length && other === typed && !question)) return null;
  if (!w.rest.length) {
    if (other !== typed) return null;
    const found = openingsFor(data, w);
    const more = direct.filter((o) => !found.list.some((x) => x.id === o.id));
    return found.list.length ? { ...found, list: [...found.list, ...more].slice(0, limit) } : null;
  }
  const traps = w.rest.length > 1 && w.rest.some((x) => /^(?:traps?|tricks?)$/.test(x));
  const names = traps ? w.rest.filter((x) => !/^(?:traps?|tricks?)$/.test(x)) : w.rest;
  let name = names.join(' ') + (w.manner === 'Gambit' ? ' gambit' : '');
  if (name === typed) return null;
  let list = findMatches(data, items, name, limit);
  if (!list.length && (name = correction(items, name))) list = findMatches(data, items, name, limit);
  if (!list.length) return null;
  if (traps && list[0].traps)
    list = [{ ...list[0], href: refPath(list[0]) + '#traps', kind: 'Traps' }, ...list];
  return { caption: `Results for “${name}”`, list };
}
