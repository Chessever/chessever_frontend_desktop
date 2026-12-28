// The curve and the labels of ChessEver's own evaluation bar.
export function barFor(pawns) {
  const x = Math.min(20, Math.max(-20, pawns));
  return Math.min(98, Math.max(2, 100 / (1 + Math.exp(-x / 3))));
}
const signed = (n, digits) => (n > 0 ? '+' : n < 0 ? '-' : '') + Math.abs(n).toFixed(digits);
export function analysisLine(line, turn) {
  if (!line.startsWith('info ')) return;
  const depth = line.match(/\bdepth (\d+)/);
  const multipv = line.match(/\bmultipv (\d+)/);
  const score = line.match(/\bscore (cp|mate) (-?\d+)/);
  const pv = line.match(/\bpv ((?:[a-h][1-8][a-h][1-8][brnq]?\s*)+)/);
  if (!depth || !score || !pv || /\b(?:lowerbound|upperbound)\b/.test(line)) return;
  const n = +score[2] * (turn === 'w' ? 1 : -1);
  const mate = score[1] === 'mate';
  const tenths = Math.round(n / 10) / 10;
  return {
    ...(mate ? { mate: n } : { cp: n }),
    depth: +depth[1],
    index: multipv ? Number(multipv[1]) - 1 : 0,
    display: mate ? '#' + n : signed(n / 100, 2),
    badge: mate ? '#' + n : signed(tenths, 1),
    height: barFor(mate ? (n > 0 ? 10 : -10) : n / 100),
    moves: pv[1].trim().split(/\s+/).slice(0, 12),
  };
}
