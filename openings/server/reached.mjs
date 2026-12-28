// Which named opening a game reached. The app links a game's opening label to
// /openings/<ECO>?moves=<uci.uci...>. Positions are compared, not move orders,
// so a transposition still finds its opening.
const START = 'rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR';
const UCI = /^[a-h][1-8][a-h][1-8][qrbn]?$/;
const at = (square) => square.charCodeAt(0) - 97 + (8 - +square[1]) * 8;

// A game past this point is no longer in any named line (the longest has 36).
export const MOST_MOVES = 44;

export function placement(board, white) {
  const rows = [];
  for (let i = 0; i < 64; i += 8)
    rows.push(board.slice(i, i + 8).join('').replace(/\.+/g, (gap) => gap.length));
  return rows.join('/') + (white ? ' w' : ' b');
}

// The moves were played in a real game. Only their effect is needed here, not
// their legality. Returns null when a move has no piece to make it.
export function play(board, uci) {
  const from = at(uci);
  let to = at(uci.slice(2));
  const piece = board[from];
  const white = piece === piece.toUpperCase();
  if (piece === '.') return null;
  const next = [...board];
  next[from] = '.';
  if (/k/i.test(piece)) {
    // Castling is written as the king's two steps or as king takes own rook.
    const rook = white ? 'R' : 'r';
    const home = from === (white ? 60 : 4);
    const side = Math.sign(to - from);
    if (home && ((board[to] === rook && from >> 3 === to >> 3) || Math.abs(to - from) === 2)) {
      next[side > 0 ? from + 3 : from - 4] = '.';
      next[from + side] = rook;
      to = from + 2 * side;
    }
  }
  if (/p/i.test(piece) && (to - from) % 8 && board[to] === '.')
    next[to + (white ? 8 : -8)] = '.';
  next[to] = uci[4] ? (white ? uci[4].toUpperCase() : uci[4]) : piece;
  return next;
}

export function reached(moves, places) {
  let board = [...START];
  let found = null;
  for (const [i, uci] of moves.slice(0, MOST_MOVES).entries()) {
    if (!UCI.test(uci)) break;
    board = play(board, uci);
    if (!board) break;
    found = places[placement(board, i % 2 === 1)] ?? found;
  }
  return found;
}
