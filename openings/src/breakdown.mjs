import { escape as h, icon, results, fmtInt, longDate, moveText } from './format.mjs';
import { modal } from './ui.mjs';

export function breakdown(board, rows, asOf, filters) {
  if (!rows.length) return;
  const total = rows.reduce(
    (a, r) => ({ n: a.n + r.n, w: a.w + r.w, d: a.d + r.d, b: a.b + r.b }),
    {
      n: 0,
      w: 0,
      d: 0,
      b: 0,
    },
  );
  const name = board.line.ply
    ? moveText(board.line.san.slice(0, board.line.ply))
    : 'Starting position';
  const percent = (n) => ((100 * n) / total.n).toFixed(1) + '%';
  const score = (n) => percent(n + total.d / 2);
  const segments = [
    ['White wins', total.w],
    ['Draws', total.d],
    ['Black wins', total.b],
  ];
  const labels = [
    filters.timeControl?.toLowerCase(),
    filters.minRating ? filters.minRating + '+ Elo' : '',
    filters.yearFrom ? 'since ' + filters.yearFrom : '',
  ]
    .filter(Boolean)
    .join(' · ');
  const minutes = asOf ? 'Snapshot from ' + longDate(asOf) : 'ChessEver Gamebase';
  modal(
    'Results from this position',
    `<div class="breakdown">
    <p>${h(name)}</p>
    <h3>${fmtInt(total.n)} ${total.n === 1 ? 'game' : 'games'} · ${rows.length} ${rows.length === 1 ? 'reply' : 'replies'}</h3>
    ${labels ? `<div class="subheading">${h(labels)}</div>` : ''}
    ${results(total)}
    <dl>${segments.map(([label, n], i) => `<div><dt><i class="result-dot r${i}"></i>${label}</dt><dd>${fmtInt(n)}</dd><dd>${percent(n)}</dd></div>`).join('')}</dl>
    <p>With a draw worth half a point, White scored <strong>${score(total.w)}</strong> and Black scored <strong>${score(total.b)}</strong>.</p>
    <small>${icon('database', 14)} ${minutes}. Counts include games with a recorded reply and a result.</small>
  </div>`,
  );
}
