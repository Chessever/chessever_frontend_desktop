import { Chess } from 'chess.js';
import { guidePath, positionKey, words, refPath } from './format.mjs';
import { uciPattern, makeMove } from './chess.mjs';

// Accept four-field EPD or full FEN. Chess.js drops an uncapturable en
// passant target just as python-chess does when making the catalog keys.
export function asKey(input) {
  const fields = words(input);
  if (![4, 6].includes(fields.length) || fields[0].split('/').length !== 8) return '';
  try {
    const game = new Chess(fields.length === 4 ? input.trim() + ' 0 1' : input.trim());
    return positionKey(game.fen());
  } catch {
    return '';
  }
}
// "nf3" typed in a hurry is Nf3.
function written(game, text) {
  if (!/^[nrqko]/.test(text)) return text;
  const plain = (s) => s.toLowerCase().replace(/[x+#=-]/g, '');
  const found = game.moves().filter((s) => plain(s) === plain(text));
  return found.length === 1 ? found[0] : text;
}
// What a file of a game has around the moves: the names on top, comments, other
// lines in brackets and the numbers of symbols. One pass, whatever is in there.
function bare(text) {
  let out = '',
    depth = 0,
    until = '';
  for (const c of text.replace(/^\s*(?:\[\s*\w+\s+"[^"]*"\s*\]\s*)+/, '')) {
    if (until) until = c === until ? '' : until;
    else if (c === '{') until = '}';
    else if (c === ';') until = '\n';
    else if (c === '(') depth++;
    else if (c === ')') depth = Math.max(0, depth - 1);
    else if (!depth) out += c;
    if (until || depth) out += out.endsWith(' ') ? '' : ' ';
  }
  return out.replace(/\$\d+/g, ' ').replace(/\s+/g, ' ');
}
// The moves in a text, or null. `path` has the position after each of them.
const MOST = 300;
export function parseMoves(value) {
  let s = bare(value.slice(0, 50000))
    .trim()
    .replace(/[–—]/g, '-')
    .replace(/\s*(?:1-0|0-1|1\/2-1\/2|½-½|\*)\s*$/, '')
    .replace(/…/g, '...')
    .replace(/\b0-0-0\b/g, 'O-O-O')
    .replace(/\b0-0\b/g, 'O-O')
    .replace(/(^|\s)\d{1,3}(?=\s)/g, '$1')
    .trim();
  if (!s || !/^(\d+\.|[a-h1-8NBQRK][a-h1-8x])/i.test(s)) return null;
  const tokens = words(
    s
      .replace(/(?:^|\s)\d+\.(?:\.\.)?/g, ' ')
      .replace(/[?!]/g, '')
      .replace(/[,.]/g, ' '),
  );
  if (!tokens.length) return null;
  const game = new Chess(),
    moves = [],
    san = [],
    path = [];
  try {
    for (const text of tokens.slice(0, MOST)) {
      const m = uciPattern.test(text) ? makeMove(game, text) : game.move(written(game, text), { strict: true });
      moves.push(m.lan);
      san.push(m.san);
      path.push({ u: moves.join(' '), s: san.join(' '), k: positionKey(game.fen()) });
    }
  } catch {
    return null;
  }
  return { ...path.at(-1), path };
}
export function searchPosition(catalog, k, line, id) {
  const matches = catalog.boards.get(k) || [];
  const hit =
    matches.find((m) => m.item.id === id) || matches.find((m) => m.line.u === line.u) || matches[0];
  const item = hit?.item;
  const path = guidePath(item?.guide || 'explore');
  const url =
    item && item.lines[0].u === line.u
      ? refPath(item)
      : line.u
        ? path + '#line=' + line.u.replaceAll(' ', '.')
        : guidePath('explore');
  return {
    id: item?.id || '',
    title: item?.title || (line.u ? 'Explore this position' : 'Starting position'),
    lines: [line],
    eco: hit?.line.e || 'Board',
    href: url,
    position: true,
    article: !!item?.article,
  };
}
export function positionResult(data, positions, epd) {
  if (!epd || !Object.hasOwn(positions, epd)) return null;
  const [, u, id] = positions[epd];
  const game = new Chess();
  const s = words(u)
    .map((t) => makeMove(game, t).san)
    .join(' ');
  return searchPosition(data, epd, { k: epd, u, s }, id);
}
