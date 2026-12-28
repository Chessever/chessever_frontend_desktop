import { Chess } from 'chess.js';

// The guide of a main line: another guide the line runs through after it leaves
// the page's own opening. One that has the name of the line comes first, then
// the deepest one.
const key = (fen) => fen.split(' ').slice(0, 4).join(' ');
const names = (text) =>
  new Set(
    text
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/['’]/g, '')
      .split(/[^a-z]+/)
      .filter((w) => w.length > 2 && !/^(variation|defense|gambit|attack|system|line|main|with|the|game|opening)$/.test(w)),
  );
// Lines that only pass through another opening on their way.
const elsewhere = new Set([
  'philidor-defense Endgame line',
  'nimzo-larsen-attack/classical-variation 2...Nf6',
]);
// Lines that stop just before the guide of the same name begins.
const before = {
  'queens-pawn-game Colle System': 'colle-system',
  'ruy-lopez/closed Zaitsev Variation': 'ruy-lopez/closed/zaitsev-system',
  'scotch-game/schmidt-variation Scotch Four Knights': 'four-knights-game/scotch-variation',
};
export function lineGuides(data) {
  const at = new Map();
  for (const e of Object.values(data.entries))
    if (e.article) for (const l of e.lines) at.set(l.k, (at.get(l.k) || new Set()).add(e.id));
  return (entry, line) => {
    if (elsewhere.has(entry.id + ' ' + line.label)) return null;
    const next = before[entry.id + ' ' + line.label];
    if (next) return data.entries[next];
    const own = new Set(entry.lines.map((l) => l.k));
    const above = new Set();
    for (let id = entry.id; id; id = data.entries[id]?.parent) above.add(id);
    const path = line.s.split(' ');
    // How far the line follows the opening of this page.
    let start = Math.max(
      ...entry.lines.map((l) => {
        const s = l.s.split(' ');
        const i = s.findIndex((m, n) => m !== path[n]);
        return i < 0 ? s.length : i;
      }),
    );
    const game = new Chess();
    let found = [];
    for (const [i, san] of path.entries()) {
      game.move(san);
      const k = key(game.fen());
      if (own.has(k)) {
        found = [];
        start = i + 1;
      } else if (i + 1 > start)
        for (const id of at.get(k) || []) if (!above.has(id)) found.push(id);
    }
    const label = names(line.label);
    const named = found.filter((id) => {
      const title = names(data.entries[id].title.split(': ').at(-1));
      return label.size && title.size && Array.from(title).every((w) => label.has(w));
    });
    // "Sämisch Variation" is the Sämisch guide, not one of the lines inside it.
    const last = (id) => Array.from(names(data.entries[id].title.split(': ').at(-1)));
    const top = named.filter(
      (id) =>
        !named.some((x) => id.startsWith(x + '/') && last(id).every((w) => last(x).includes(w))),
    );
    return data.entries[top.at(-1) || found.at(-1)] || null;
  };
}
