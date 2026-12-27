import { boundedJson, escape } from './app_shell.js';

const validId = id => typeof id === 'string' && /^[a-z0-9_-]{1,160}$/i.test(id);

// Use only public broadcast IDs from the catalog. Never include moves,
// credentials, or the supplemental response in the app's bootstrap.
async function broadcast(path) {
  try {
    const response = await fetch('https://api.broadcast.chessever.com/api/broadcast/' + path, {
      headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(1800),
    });
    if (!response.ok) {
      await response.body?.cancel();
      return null;
    }
    return await boundedJson(response, 2_000_000);
  } catch {
    return null;
  }
}

function table(headers, rows) {
  if (!rows.length) return '';
  return '<table><thead><tr>' + headers.map(h => '<th>' + h + '</th>').join('') +
    '</tr></thead><tbody>' + rows.map(row => '<tr>' +
      row.map(value => '<td>' + escape(value ?? '') + '</td>').join('') + '</tr>').join('') +
    '</tbody></table>';
}

export function boardPrizes(snapshot) {
  if (!Array.isArray(snapshot?.boards)) return '';
  return snapshot.boards.map((board, i) => {
    if (!Array.isArray(board)) return '';
    const rows = board.filter(row => row?.name && row.rank > 0)
      .map(row => [row.rank, row.name, row.team, row.games, row.performance]);
    return rows.length ? '<h3>Board ' + (i + 1) + '</h3>' +
      table(['Rank', 'Player', 'Team', 'Games', 'Performance'], rows) : '';
  }).join('');
}

// null means an unavailable source, distinct from a confirmed empty table.
export async function playerStandings(tour) {
  if (!validId(tour)) return '';
  const page = await broadcast(tour + '/players');
  if (!Array.isArray(page?.items)) return null;
  const rows = page.items.filter(row => row?.name && row.rank > 0 && Number.isFinite(row.score));
  if (!rows.some(row => row.played > 0 || row.score > 0)) return '';
  return table(['Rank', 'Player', 'Team', 'Score'],
    rows.map(row => [row.rank, row.name, row.team, row.score]));
}

export async function pairings(data, event) {
  if (!validId(data.tour) || !Array.isArray(data.rounds) || event.combined) return '';
  const selection = event.endpoint.searchParams.get('round');
  const rounds = data.rounds.filter(round => validId(round?.id) &&
    (!selection || selection === round.id || selection === round.slug));
  // Bound the preview even for long tournaments. Include the opening draw
  // when later stages have been scheduled but have no pairings yet.
  const sample = rounds.length <= 3 ? rounds : [rounds[0], ...rounds.slice(-2)];
  const bracket = event.view === 'bracket';
  const parts = await Promise.all(sample.map(async round => {
    const result = await broadcast('round/' + round.id);
    if (result?.tour?.id !== data.tour || result.round?.id !== round.id || !Array.isArray(result.games)) return null;
    const rows = [];
    for (const game of result.games) {
      if (!Array.isArray(game?.players)) continue;
      const [white, black] = game.players;
      if (!white?.name || !black?.name || (game.tourId && game.tourId !== data.tour) ||
          (game.roundId && game.roundId !== round.id)) continue;
      const score = ['1-0', '0-1', '1/2-1/2'].includes(game.status) ? game.status : '';
      if (bracket) {
        // Preserve the published colours and results. A single game
        // doesn't establish who advances in a multi-game knockout.
        rows.push([white.name + ' vs ' + black.name, score]);
      } else {
        rows.push([game.boardNr, white.name, black.name, score, game.opening]);
      }
      if (rows.length === 32) break;
    }
    const headings = bracket ? ['Matchup', 'Result'] : ['Board', 'White', 'Black', 'Result', 'Opening'];
    return rows.length ? '<h3>' + escape(round.title) + '</h3>' + table(headings, rows) : '';
  }));
  return parts.join('') || (parts.includes(null) || sample.length < rounds.length ? null : '');
}
