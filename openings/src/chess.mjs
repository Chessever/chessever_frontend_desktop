import { Chess } from 'chess.js';
import { uciArray, positionKey } from './format.mjs';

export const uciPattern = /^[a-h][1-8][a-h][1-8][qrbn]?$/;
export function makeMove(game, u) {
  if (!uciPattern.test(u)) throw new Error('Invalid notation');
  const move = game.move({ from: u.slice(0, 2), to: u.slice(2, 4), promotion: u[4] });
  if (move.lan !== u) {
    game.undo();
    throw new Error('Invalid move suffix');
  }
  return move;
}
export function playFrom(fen, moves) {
  const chess = new Chess(fen);
  return uciArray(moves).map((u) => makeMove(chess, u));
}
export function sanFrom(fen, moves) {
  return playFrom(fen, moves).map((m) => m.san);
}
export function nextPositions(fen) {
  const b = new Chess(fen);
  return b.moves({ verbose: true }).map((m) => ({ u: m.lan, s: m.san, k: positionKey(m.after) }));
}
// A plan in a sentence ("...e5", "Bd3") as an arrow, when the piece can go there
// in this position. Whose turn it is does not matter for a plan.
export function planned(fen, text) {
  const bare = (san) => san.replace(/^\.{3}|[+#]$/g, '');
  const [board, , castling] = fen.split(' ');
  try {
    const game = new Chess(`${board} ${text.startsWith('...') ? 'b' : 'w'} ${castling} - 0 1`);
    const found = game.moves({ verbose: true }).filter((m) => bare(m.san) === bare(text));
    return found.length === 1 ? found[0].from + found[0].to : '';
  } catch {
    return '';
  }
}
export function knownPosition(data, fen, u) {
  const choices = data.boards.get(positionKey(fen)) || [];
  return choices.find((c) => c.line.u === u) ?? choices[0];
}
// Keep a line and an independently movable cursor. Rejected inputs are atomic:
// a bad shared link must leave the current board and its history intact.
export class Line {
  constructor(moves = '') {
    this.load(moves);
  }
  load(moves, ply = Infinity) {
    const line = [...uciArray(moves)];
    if (line.length > 512) throw Error('This line is too long');
    const game = new Chess();
    const states = [game.fen()],
      san = [];
    for (const u of line) {
      const m = makeMove(game, u);
      san.push(m.san);
      states.push(m.after);
    }
    this.states = states;
    this.moves = line;
    this.san = san;
    this.seek(ply);
  }
  get now() {
    return this.states[this.ply];
  }
  get prefix() {
    return this.moves.slice(0, this.ply);
  }
  get u() {
    return this.prefix.join(' ');
  }
  get last() {
    return this.moves[this.ply - 1] || '';
  }
  get end() {
    return this.ply === this.moves.length;
  }
  get first() {
    return this.ply === 0;
  }
  get turn() {
    return this.game.turn();
  }
  get repetitions() {
    // Seeking builds a new Chess from the current FEN. Count the actual
    // played prefix, skipping the other side's turns and any future moves.
    const key = positionKey(this.now);
    const first = Math.max(0, this.ply - Number(this.now.split(' ')[4]));
    let count = 1;
    for (let i = this.ply - 2; i >= first; i -= 2) if (positionKey(this.states[i]) === key) count++;
    return count;
  }
  get status() {
    const b = this.game;
    const side = this.turn === 'w' ? 'White' : 'Black';
    if (b.isCheckmate())
      return {
        text: (this.turn === 'b' ? 'White' : 'Black') + ' wins by mate',
        ended: true,
        mate: true,
      };
    if (b.isStalemate()) return { text: 'Stalemate', ended: true };
    if (b.isInsufficientMaterial())
      return { text: 'Draw', detail: 'Insufficient material', ended: true };
    const count = this.repetitions;
    if (count >= 5) return { text: 'Draw', detail: 'Fivefold repetition', ended: true };
    if (Number(this.now.split(' ')[4]) >= 150)
      return { text: 'Draw', detail: '75-move rule', ended: true };
    if (count >= 3 || b.isDrawByFiftyMoves())
      return {
        text: count >= 3 ? 'Threefold repetition' : '50-move rule',
        detail: side + ' can claim a draw',
      };
    return { text: side + ' to move' + (b.inCheck() ? ' · Check' : '') };
  }
  seek(ply) {
    this.ply = Math.max(0, Math.min(this.moves.length, Math.trunc(ply) || 0));
    this.game = new Chess(this.now);
  }
  add(u) {
    if (u === this.moves[this.ply]) {
      this.seek(this.ply + 1);
      return;
    }
    if (this.ply >= 512) throw Error('This line is too long');
    const m = makeMove(this.game, u);
    this.moves.splice(this.ply, this.moves.length, u);
    this.san.splice(this.ply, this.san.length, m.san);
    this.states.splice(this.ply + 1, this.states.length, m.after);
    this.ply++;
  }
  export(title = 'Opening study', drawings = []) {
    const game = new Chess();
    game.setHeader('Event', title.replace(/[\\"\r\n]/g, ''));
    game.setHeader('Site', 'https://chessever.com/openings');
    for (const u of this.prefix) makeMove(game, u);
    if (drawings.length) {
      const annotations = [
        ['cal', 5],
        ['csl', 3],
      ]
        .map(([key, n]) => {
          const list = drawings.filter(
            (v) => v.length === n && /^[RGBY](?:[a-h][1-8]){1,2}$/.test(v),
          );
          return list.length ? '[%' + key + ' ' + list.join(',') + ']' : '';
        })
        .filter(Boolean)
        .join(' ');
      if (annotations) game.setComment(annotations);
    }
    return game.pgn({ maxWidth: 84, newline: '\n' });
  }
}
