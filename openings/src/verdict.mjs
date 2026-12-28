import { Chess } from 'chess.js';

// The symbol of a move: brilliant, top move, great, inaccuracy, mistake,
// blunder or missed win. The rules and numbers are the ones of the Game Review
// in the ChessEver app (game_analysis_report.dart, lichess_judgment.dart and
// move_position_facts.dart in Chessever/chessever-frontend), so a move gets the
// same symbol here as there.
//
// A position is { fen, lines }, the best line first. A line is { m: [uci...] }
// with cp or mate, counted for White.
const worth = { p: 1, n: 3, b: 3, r: 5, q: 9, k: 100 };
const chances = (cp) => 2 / (1 + Math.exp(-0.00368208 * cp)) - 1;
// White's winning chances in percent.
export const winShare = ({ cp, mate }) =>
  mate === undefined
    ? 50 + 50 * chances(Math.max(-1000, Math.min(1000, cp)))
    : mate > 0
      ? 100
      : 0;
const to = (u) => u.slice(2, 4);
const move = (game, u) =>
  game.move({ from: u.slice(0, 2), to: to(u), promotion: u[4] });
const other = (side) => (side === 'w' ? 'b' : 'w');
const legal = (game, u) =>
  game.moves({ square: u.slice(0, 2), verbose: true }).some((m) => m.lan === u);
function balance(game, side) {
  let sum = 0;
  for (const p of game.board().flat())
    if (p && p.type !== 'k') sum += p.color === side ? worth[p.type] : -worth[p.type];
  return sum;
}

// Lichess's judgment: how much of the winning chances a move gives away.
function judgment(before, after, u, white, margin) {
  const [a] = before.lines,
    [b] = after.lines;
  if (!a.m[0] || a.m[0] === u) return '';
  const sign = white ? 1 : -1;
  if (a.mate === undefined && b.mate === undefined) {
    const loss = (chances(a.cp) - chances(b.cp)) * sign - margin;
    return loss >= 0.3 ? 'b' : loss >= 0.2 ? 'm' : loss >= 0.1 ? 'i' : '';
  }
  const mateA = (a.mate ?? 0) * sign,
    mateB = (b.mate ?? 0) * sign;
  const cpA = (a.cp ?? 0) * sign,
    cpB = (b.cp ?? 0) * sign;
  if (a.mate === undefined && mateB < 0) return cpA < -999 ? 'i' : cpA < -700 ? 'm' : 'b';
  if (mateA > 0 && (b.mate === undefined || mateB < 0))
    return cpB > 999 ? 'i' : cpB > 700 ? 'm' : 'b';
  return '';
}

// A piece that can be taken for clearly less than it is worth.
function hanging(game, square) {
  const piece = game.get(square);
  if (!piece || worth[piece.type] < 3 || game.turn() === piece.color) return false;
  const takers = game
    .moves({ verbose: true })
    .filter((m) => m.to === square)
    .sort((a, b) => worth[a.piece] - worth[b.piece]);
  if (!takers.length) return false;
  const next = new Chess(game.fen());
  move(next, takers[0].lan);
  const back = next.moves({ verbose: true }).some((m) => m.to === square);
  return !back || worth[takers[0].piece] - worth[piece.type] <= -3;
}

function facts(fen, u, previous) {
  const game = new Chess(fen);
  const side = game.turn(),
    foe = other(side);
  const piece = game.get(u.slice(0, 2)),
    taken = game.get(to(u));
  const inCheck = game.inCheck(),
    only = game.moves().length <= 1;
  const attacked = game.isAttacked(u.slice(0, 2), foe);
  const loose = !!taken && !game.attackers(to(u), foe).length;
  const before = balance(game, side);
  const next = new Chess(fen);
  move(next, u);
  const recapture = !!taken && !!previous && to(previous) === to(u);
  const retreat =
    attacked && !taken && !next.inCheck() && !u[4] && !hanging(next, to(u));
  return {
    piece,
    taken,
    recapture,
    retreat,
    forced: only || (inCheck && (only || !taken)) || recapture || retreat,
    recovery: !!taken && loose && balance(next, side) >= before && !u[4],
  };
}

// A real piece sacrifice: it can be taken, and taking it wins material.
function invests(fen, u, reply) {
  const game = new Chess(fen);
  const piece = game.get(u.slice(0, 2)),
    taken = game.get(to(u));
  if (piece.type === 'k' || worth[piece.type] < 3) return false;
  if (taken && worth[taken.type] >= worth[piece.type]) return false;
  move(game, u);
  if (!reply.length) return false;
  if (to(reply[0]) === to(u) && legal(game, reply[0])) return true;
  return hanging(game, to(u));
}
// The idea behind the sacrifice still works a few moves later.
function lasts(fen, u, reply) {
  const game = new Chess(fen);
  const side = game.turn();
  move(game, u);
  if (game.isCheckmate()) return true;
  const accepted = reply[0] && to(reply[0]) === to(u);
  let check = false,
    after = balance(game, side);
  for (const [i, r] of reply.slice(0, 3).entries()) {
    if (!legal(game, r)) return false;
    move(game, r);
    if (i === 0 && accepted) after = balance(game, side);
    if (game.isCheckmate()) return game.turn() !== side;
    if (i >= 1 && game.inCheck()) check = true;
  }
  if (reply.length < 3) return false;
  return check || (accepted && balance(game, side) >= after);
}

const band = (v) => (v <= 10 ? 0 : v <= 25 ? 1 : v < 75 ? 2 : v < 90 ? 3 : 4);

// In a trap, where the win is certain already: does the player who set it give up
// a piece, or leave one to be taken, and win by that? It has to be the engine's
// choice too, and either mate comes soon or no other move wins like it. `line`
// is how the trap goes on.
export function sacrifices({ before, after, u, line = [] }) {
  const white = before.fen.split(' ')[1] === 'w';
  const mine = (l) => (white ? winShare(l) : 100 - winShare(l));
  const now = after.lines[0];
  if (u[4] || mine(now) < 70 || mine(now) < mine(before.lines[0]) - 1.5) return false;
  const other = before.lines.filter((l) => l.m[0] !== u).map(mine);
  const mates = now.mate !== undefined && Math.abs(now.mate) <= 3;
  if (!mates && mine(now) - Math.max(0, ...other) < 8) return false;
  // Short of a clear win, what was given up has to stay given up for a while.
  return (
    (mine(now) >= 90 && invests(before.fen, u, now.m)) ||
    [line, now.m].some((l) => offers(before.fen, u, l))
  );
}
// A piece left behind counts as well, as in Légal's mate: it is taken, and a
// move later the player is still behind, or it is mate.
export function offers(fen, u, [reply, next], least = 3) {
  if (!reply) return false;
  const game = new Chess(fen);
  const side = game.turn(),
    start = balance(game, side);
  move(game, u);
  if (!legal(game, reply)) return false;
  const taken = move(game, reply).captured;
  if (!taken || worth[taken] < least || balance(game, side) > start - 2) return false;
  if (next && legal(game, next)) move(game, next);
  return game.isCheckmate() || balance(game, side) <= start - 2;
}

// The symbol for the move u that leads from one position to the next. `pre` is
// the position before the opponent's last move, `last` that move and `error`
// its symbol. In a trap the first moves of a game count too, and so does taking
// what the slip gave away: that is what the trap is about. With a margin, a move
// right on the border between two symbols gets the milder one.
export function verdict({ before, after, u, pre, last = '', error = '', ply = 99, trap = false, margin = 0 }) {
  const white = before.fen.split(' ')[1] === 'w';
  const mine = (line) => (white ? winShare(line) : 100 - winShare(line));
  const [best] = before.lines;
  const from = mine(best),
    till = mine(after.lines[0]);
  const played = before.lines.find((l) => l.m[0] === u);
  const alternative = before.lines
    .filter((l) => l.m[0] !== u)
    .sort((a, b) => mine(b) - mine(a))[0];
  if (played && alternative) {
    const isBest = best.m[0] === u;
    const loss = Math.min(till - from, mine(played) - from);
    const gap = mine(played) - mine(alternative);
    const f = facts(before.fen, u, last);
    const reply = after.lines[0].m;
    const early = ply < 10 && !(f.taken && f.piece.type !== 'p');
    let praise = !f.forced;
    const escapes = band(from) === 0 && band(till) > 0 && till - from > 2;
    if (!trap && f.recovery && !escapes && band(till) <= band(from) && loss < 10) praise = false;
    const sacrifice = () =>
      !u[4] &&
      (trap || !early) &&
      (isBest || loss >= -1) &&
      gap >= 8 &&
      invests(before.fen, u, reply) &&
      lasts(before.fen, u, reply);
    if (praise) {
      const was = pre ? 100 - mineOf(pre, !white) : from;
      const punishes =
        error === 'b' &&
        was < 73 &&
        from >= 90 &&
        till >= 90 &&
        !before.lines.some((l) => l.m[0] !== u && mine(l) >= 73);
      const open = from < 92 && from > 8 && till < 95 && till >= 48;
      if ((punishes || (open && error !== 'b')) && sacrifice()) return 'x';
    }
    const allWin = from >= 90 && till >= 90 && mine(alternative) >= 90;
    if (allWin) praise = false;
    if (!trap && f.taken && band(from) === band(till) && band(from) !== 2 && loss < 10) praise = false;
    if (till <= 25 && (f.taken || f.retreat) && loss < 10 && !escapes) praise = false;
    if (praise && loss >= -2) {
      const saves =
        isBest && gap >= 5 && (escapes || (band(from) === 1 && band(till) >= 2 && till - from > 2));
      const fine = till >= 50 && mine(alternative) <= 97;
      const keeps = isBest && gap >= 5 && band(till) >= 3 && band(mine(alternative)) < 3;
      if (saves || (fine && (gap >= 7.5 || (isBest && 'bm'.includes(error || '-')) || keeps)))
        return 't';
      if (isBest && gap >= 2.5 && ((band(from) > 0 && band(from) < 4) || escapes)) return 'g';
    }
  }
  // The outcome was decided already, and still is.
  if ((from >= 77 && till >= 77) || (from <= 23 && till <= 23)) return '';
  const slip = judgment(before, after, u, white, margin);
  if (!slip || trap) return slip;
  if (error === 'b' && till - from < -5 && from >= 60) return 'w';
  if (from >= 75 && till <= 55 && till - from <= -15) return 'w';
  return slip;
}
const mineOf = (position, white) => {
  const v = winShare(position.lines[0]);
  return white ? v : 100 - v;
};
