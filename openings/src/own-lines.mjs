// The moves someone plays on the board stay in the notation: going back and
// trying something else adds a line next to the first one. Kept per opening, on
// this device, until they are cleared.
import { Line } from './chess.mjs';
import { escape as h, num, verdictIcon, verdictNames, words } from './format.mjs';

const LINES = 40;
const OPENINGS = 80;
const LONGEST = 200;
const within = (u, line) => (line + ' ').startsWith(u ? u + ' ' : '');

const sans = new Map();
function sanOf(line) {
  if (!sans.has(line)) sans.set(line, new Line(line).san);
  return sans.get(line);
}
const legal = (line) => {
  try {
    return typeof line === 'string' && words(line).length <= LONGEST && !!sanOf(line);
  } catch {
    return false;
  }
};

export class OwnLines {
  constructor(id, storage) {
    this.id = id || 'start';
    this.storage = storage;
    this.lines = this.kept();
  }
  kept() {
    const kept = this.storage.read('own-lines', {})[this.id]?.lines;
    return Array.isArray(kept) ? kept.filter(legal).slice(-LINES) : [];
  }
  // Another tab may have changed them since. Without room in this browser they
  // live only here.
  refresh() {
    if (!this.unsaved) this.lines = this.kept();
  }
  has(u) {
    return this.lines.some((line) => within(u, line));
  }
  add(u) {
    this.refresh();
    if (this.has(u) || words(u).length > LONGEST) return;
    this.put(u);
    this.store();
  }
  put(u) {
    if (this.has(u)) return;
    const at = this.lines.findIndex((line) => within(line, u));
    if (at < 0) this.lines.push(u);
    else this.lines[at] = u;
    this.lines = this.lines.slice(-LINES);
  }
  // The line someone played on from here, for the forward button.
  next(u) {
    return this.lines.find((line) => line !== u && within(u, line)) || '';
  }
  // A move goes with everything after it. What led to it stays.
  remove(u, seed) {
    this.refresh();
    const before = words(u).slice(0, -1).join(' ');
    this.lines = this.lines.filter((line) => !within(u, line));
    if (!within(before, seed)) this.put(before);
    this.store();
  }
  clear() {
    this.lines = [];
    this.store();
  }
  store() {
    const all = { ...this.storage.read('own-lines', {}) };
    delete all[this.id];
    if (this.lines.length) all[this.id] = { lines: this.lines };
    this.unsaved =
      this.storage.save('own-lines', Object.fromEntries(Object.entries(all).slice(-OPENINGS))) === false;
  }
}

// All lines as one tree. The first line that passes a position gives its main
// move.
export function moveTree(lines) {
  const root = { next: [] };
  for (const line of lines) {
    const san = sanOf(line);
    let at = root;
    words(line).forEach((move, i) => {
      let node = at.next.find((n) => n.move === move);
      if (!node) {
        node = { move, san: san[i], ply: i + 1, u: (at.u ? at.u + ' ' : '') + move, next: [] };
        at.next.push(node);
      }
      at = node;
    });
  }
  return root;
}
export const branches = (node) => node.next.length > 1 || node.next.some(branches);

function written(node, fresh, move, open, close) {
  const [main, ...others] = node.next;
  if (!main) return [];
  return [
    move(main, fresh),
    ...others.flatMap((n) => [open, move(n, true), ...written(n, false, move, open, close), close]),
    ...written(main, others.length > 0, move, open, close),
  ];
}
// `now` is the line on the board. Its moves carry data-ply like in a single line.
export function treeHtml(root, now, code) {
  const at = words(now);
  const button = (n) => {
    const sign = code(n.u);
    const here = n.ply <= at.length && within(n.u, now);
    return `<button type="button" data-node="${n.u}" ${here ? `data-ply="${n.ply}"` : ''} aria-label="${num(n.ply - 1) + h(n.san) + (sign ? ', ' + verdictNames[sign] : '')}">${h(n.san)}${verdictIcon(sign)}</button>`;
  };
  const move = (n, fresh) =>
    `<span class="pair">${fresh || n.ply % 2 === 1 ? `<span>${num(n.ply - 1)}</span>` : ''}${button(n)}</span>`;
  // Without another try it is the strip of moves as everywhere.
  if (!branches(root)) {
    let strip = '';
    for (let n = root.next[0]; n; n = n.next[0]?.next[0])
      strip += `<span class="pair"><span>${num(n.ply - 1)}</span>${button(n)}${n.next[0] ? button(n.next[0]) : ''}</span>`;
    return strip;
  }
  const inside = (n) => written(n, false, move, '<span class="aside"><i>(</i>', '<i>)</i></span>').join('');
  // The first line runs through. Every other try has a row of its own below it,
  // and what branches off there stands in brackets.
  let main = '';
  let tries = '';
  for (let at = root; at.next.length; at = at.next[0]) {
    const [first, ...others] = at.next;
    main += move(first, false);
    for (const n of others) tries += `<div class="try">${move(n, true)}${inside(n)}</div>`;
  }
  return `<div>${main}</div>${tries}`;
}
export function treePgn(root, title) {
  const move = (n, fresh) => (fresh || n.ply % 2 ? num(n.ply - 1) + ' ' : '') + n.san;
  const text = written(root, true, move, '(', ')')
    .join(' ')
    .replaceAll('( ', '(')
    .replaceAll(' )', ')');
  const rows = [''];
  for (const word of (text + ' *').trim().split(' ')) {
    if (rows.at(-1).length + word.length > 82) rows.push('');
    rows[rows.length - 1] += (rows.at(-1) ? ' ' : '') + word;
  }
  const tags = {
    Event: title.replace(/[\\"\r\n]/g, ''),
    Site: 'https://chessever.com/openings',
    Date: '????.??.??',
    Round: '?',
    White: '?',
    Black: '?',
    Result: '*',
  };
  return `${Object.entries(tags)
    .map(([k, v]) => `[${k} "${v}"]`)
    .join('\n')}\n\n${rows.join('\n')}\n`;
}
