// Give every move of every trap its symbol, by the rules of src/verdict.mjs.
// Reads data/trap-evals.json.gz (made by tools/trap_evals.py) and writes
// data/trap-marks.json: one letter per move, a dot for a move without one.
// Usage: node tools/grade_traps.mjs [--print]
import { readFileSync as read, writeFileSync as write } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { Chess } from 'chess.js';
import { traps } from '../data/traps.mjs';
import { offers, sacrifices, verdict, winShare } from '../src/verdict.mjs';

const evals = JSON.parse(gunzipSync(read('data/trap-evals.json.gz')));
// The en passant square is written only by some programs.
const key = (fen) => fen.split(' ').slice(0, 3).join(' ');
const looks = new Map(Object.entries(evals).map(([fen, lines]) => [key(fen), lines]));
const position = (fen) => {
  const lines = looks.get(key(fen));
  if (!lines) throw Error('Not evaluated yet: ' + fen);
  return { fen, lines };
};
const out = {};
const list = [];
for (const [id, , win, san, safe] of traps) {
  const words = san.split(' ');
  const slip = words.findIndex((w) => w.endsWith('?'));
  const line = new Chess();
  const played = words.map((w) => line.move(w.replace('?', '')).lan);
  const game = new Chess();
  const seen = [position(game.fen())],
    moves = [];
  let marks = '';
  const look = (at, m, after, error) =>
    verdict({
      before: seen[at],
      after,
      u: m.lan,
      pre: seen[at - 1],
      last: moves[at - 1],
      error: error === '.' ? '' : error,
      ply: at,
      trap: true,
      margin: 0.03,
    });
  // The engine's first choice is a top move, one as good as that (2 points of
  // winning chances at most) a good one.
  const asGood = (at, m, after) => {
    const [best] = seen[at].lines;
    if (best.m[0] === m.lan) return 't';
    return Math.abs(winShare(best) - winShare(after.lines[0])) <= 2 ? 'g' : '';
  };
  // Offering the queen for a mate, with the better game if it is declined.
  const mates = line.isCheckmate();
  const offersQueen = (at, m) => {
    const [best] = seen[at].lines;
    const share = m.color === 'w' ? winShare(best) : 100 - winShare(best);
    return mates && best.m[0] === m.lan && share >= 60 && offers(m.before, m.lan, played.slice(at + 1), 9);
  };
  let safeMark = '';
  for (const [i, w] of words.entries()) {
    if (i === slip) {
      const m = new Chess(game.fen()).move(safe);
      const code = look(i, m, position(m.after), marks.at(-1));
      safeMark = 'xtg'.includes(code || '-') ? code : asGood(i, m, position(m.after));
      list.push(['safe', id, w, safe, code + '>' + safeMark]);
    }
    const m = game.move(w.replace('?', ''));
    const after = position(game.fen());
    let code = look(i, m, after, marks.at(-1));
    if (i < slip) {
      // Everyone plays these opening moves. Only a real mistake is marked.
      if (!'mbw'.includes(code || '-')) code = i === slip - 1 && offersQueen(i, m) ? 'x' : '';
    } else if (i === slip) {
      // In a few famous traps the slip costs little if the rest is played well.
      // It is still the move not to play.
      code ||= 'i';
    } else if ((i - slip) % 2) {
      // A sacrifice that wins, the move that punishes the slip, and mate.
      if (offersQueen(i, m) || sacrifices({ before: seen[i], after, u: m.lan, line: played.slice(i + 1) }))
        code = 'x';
      if (!code && game.isCheckmate()) code = 't';
      if (!code && i === slip + 1) code = asGood(i, m, after);
    }
    list.push([i < slip ? 'before' : i === slip ? 'slip' : 'after', id, w, m.san, code]);
    marks += code || '.';
    moves.push(m.lan);
    seen.push(after);
  }
  out[id] = safeMark ? [marks, safeMark] : [marks];
}
write('data/trap-marks.json', JSON.stringify(out, null, 0).replaceAll('],"', '],\n"') + '\n');
const count = (kind) => {
  const c = {};
  for (const [k, , , , code] of list) if (k === kind) c[code || 'none'] = (c[code || 'none'] || 0) + 1;
  return c;
};
for (const kind of ['before', 'slip', 'after', 'safe']) console.log(kind, count(kind));
if (process.argv.includes('--print')) for (const r of list) console.log(r.join('\t'));
