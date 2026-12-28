import { icon, ib, fileMode, humanDate, escape as h } from './format.mjs';
import { empty } from './ui.mjs';
import { boardLink } from './tools.mjs';
import { gameLine } from './game-row.mjs';
import { results } from './games.mjs';

const playerName = (p) => p.name || 'Unknown player';
function table(data) {
  const side = (p) => ({ name: playerName(p), title: p.title, elo: p.elo, fed: p.fed });
  return data
    .map((g) =>
      gameLine(
        { white: side(g.w), black: side(g.b), result: results[g.result] },
        [g.event, g.date && humanDate(g.date)].filter(Boolean).join(' · '),
        `data-open-game="${h(g.id)}"`,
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
  return table(full ? data.games : data.games.slice(0, 6)) + nav;
}
export function deeper(u) {
  return empty(
    'The numbers cover the first 10 moves. You can go on with this line on the board.',
    `<a class="text-link" href="${boardLink(u)}" target="_blank" rel="noopener">Open on the analysis board ${icon('arrow-up-right', 15)}</a>`,
    'compass',
  );
}
