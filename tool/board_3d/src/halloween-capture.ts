import { Chess } from 'chess.js';

/** Only an exact, legal, single forward transition may stage a capture. */
export function halloweenCapture(before: string, after: string, lastMove?: string | null): { from: string; to: string; victim: string } | null {
  if (!lastMove || !/^[a-h][1-8][a-h][1-8][qrbn]?$/.test(lastMove)) return null;
  try {
    const position = new Chess(before);
    const move = position.move({ from: lastMove.slice(0, 2), to: lastMove.slice(2, 4), promotion: lastMove[4] ?? 'q' });
    if (!move?.captured || position.fen() !== new Chess(after).fen()) return null;
    return { from: move.from, to: move.to, victim: move.flags.includes('e') ? `${move.to[0]}${move.from[1]}` : move.to };
  } catch {
    return null;
  }
}
