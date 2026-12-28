import { icon, ib, fileMode, host, humanDate, escape as h } from './format.mjs';
import { empty } from './ui.mjs';
import { boardLink } from './tools.mjs';
import { gameLine } from './game-row.mjs';
import { results, opensHere, onBoard } from './games.mjs';

const playerName = (p) => p.name || 'Unknown player';
function table(data) {
  const side = (p) => ({ name: playerName(p), title: p.title, elo: p.elo, fed: p.fed });
  return data
    .map((g) =>
      gameLine(
        { white: side(g.w), black: side(g.b), result: results[g.result] },
        [g.event, g.date && humanDate(g.date)].filter(Boolean).join(' · '),
        opensHere(g.id) ? `data-open-game="${h(g.id)}"` : `href="${h(onBoard(g.id))}"`,
      ),
    )
    .join('');
}
export function gameTable(data, full, offset, filters) {
  if (!data.games?.length && full && offset)
    return empty(
      'There are no more games for this position.',
      `<button type="button" class="text-link" data-page="${offset - 1}">${icon('chevron-left', 15)} Previous page</button>`,
      'swords',
    );
  if (!data.games?.length)
    return empty(
      fileMode
        ? 'This preview has no game for this position. The site searches every ChessEver game.'
        : 'No games found for this position.',
      filters ? '<button class="text-link" data-clear-db>Clear filters</button>' : '',
      'swords',
    );
  const nav =
    full && (offset || data.more)
      ? `<div class="pager">
    ${ib('chevron-left', 'Previous page', `data-page="${offset - 1}" ${!offset ? 'disabled' : ''}`)}
    <span>Page ${offset + 1}</span>${ib('chevron-right', 'Next page', `data-page="${offset + 1}" ${offset >= 19 || !data.more ? 'disabled' : ''}`)}</div>`
      : '';
  const note =
    full && data.games.some((g) => !opensHere(g.id))
      ? `<p class="list-note">${icon('lock', 14)}These games open on the analysis board with Premium.</p>`
      : '';
  return note + table(full ? data.games : data.games.slice(0, 6)) + nav;
}

// After move 10, as in ChessEver's own explorer: the numbers and the games are
// Premium. The rows behind the notice are shapes, not data.
const shapes = [[52, 22, 26], [44, 30, 26], [58, 18, 24], [40, 26, 34], [50, 28, 22]];
const ghosts = {
  moves: () =>
    shapes
      .map(
        ([w, d, b], i) =>
          `<div class="ghost-move"><i style="width:${26 + ((i * 7) % 12)}px"></i><i style="width:${88 - i * 9}px"></i><i></i><b><s style="width:${w}%"></s><s style="width:${d}%"></s><s style="width:${b}%"></s></b></div>`,
      )
      .join(''),
  games: (n = 5) =>
    shapes
      .slice(0, n)
      .map(([w, , b], i) => `<div class="ghost-game"><i style="width:${w + 20}%"></i><i style="width:${b + 34 + i * 3}%"></i><i style="width:${70 - i * 6}%"></i></div>`)
      .join(''),
};
export const ghostRows = (kind, n) => `<div class="ghosts" aria-hidden="true">${ghosts[kind](n)}</div>`;
export const waiting = (n) => `<div class="ghosts waiting" aria-hidden="true">${ghosts.games(n)}</div>`;
export function locked(kind, u) {
  return `<div class="locked">${ghostRows(kind)}<div class="locked-card">${icon('lock', 20)}
      <strong>${kind === 'moves' ? 'Explorer statistics' : 'Games'} past move 10 are Premium</strong>
      <p>Every line is free up to move 10.</p>
      <a class="primary" href="${host}/premium">See Premium</a>
      <a class="text-link" href="${boardLink(u)}" target="_blank" rel="noopener">Have Premium? Open this position ${icon('arrow-up-right', 14)}</a></div></div>`;
}
