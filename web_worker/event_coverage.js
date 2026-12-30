import { boundedJson, escape } from './app_shell.js';
import { broadcastRows } from './board_ssr.js';

const validId = id => typeof id === 'string' && /^[a-z0-9_-]{1,160}$/i.test(id);

// A search engine asks for an event's tabs one after another, and several of
// them do so at once. Each page needs up to three rounds from the live server,
// which also answers everybody watching. So an answer is reused for ten seconds,
// counted from the question. There is no longer time for old events: a rest day
// looks the same. A failed or an empty answer is not kept.
const KEY_PREFIX = 'https://chessever.com/.chessever-apex-cache/broadcast/v1/';
const ASKED_AT = 'X-ChessEver-Asked-At';
const REUSE_SECONDS = 10;
const READ_TIMEOUT_MS = 1800;

// One read per path per isolate. An older one lost its request: ask again.
const inflight = new Map();
const LEASE_MS = READ_TIMEOUT_MS + 200;

async function kept(cache, key) {
  try {
    const response = await cache?.match(key);
    if (!response) return null;
    const age = Date.now() - Number(response.headers.get(ASKED_AT));
    if (age >= 0 && age < REUSE_SECONDS * 1000) return await response.json();
    response.body?.cancel().catch(() => {});
  } catch {
    // An unavailable cache has nothing to give.
  }
  return null;
}

async function read(path, cache, ctx) {
  const asked = Date.now();
  const response = await fetch('https://api.broadcast.chessever.com/api/broadcast/' + path, {
    // The name lets the live server's log tell these reads from the rest.
    headers: { Accept: 'application/json', 'User-Agent': 'chessever-web-worker (+https://chessever.com)' },
    redirect: 'manual', signal: AbortSignal.timeout(READ_TIMEOUT_MS),
  });
  if (!response.ok) {
    await response.body?.cancel();
    return null;
  }
  const value = await boundedJson(response, 2_000_000);
  if (cache && (value?.games ?? value?.items)?.length) {
    // The page does not wait for the write.
    const write = Promise.resolve().then(() => cache.put(KEY_PREFIX + path, Response.json(value, { headers: {
      'Cache-Control': `public, max-age=${REUSE_SECONDS}`, [ASKED_AT]: String(asked),
    } }))).catch(() => {});
    ctx?.waitUntil?.(write);
  }
  return value;
}

// Use only public broadcast IDs from the catalog. Never include moves,
// credentials, or the supplemental response in the app's bootstrap.
async function broadcast(path, ctx) {
  const cache = globalThis.caches?.default;
  const value = await kept(cache, KEY_PREFIX + path);
  if (value) return value;
  let entry = inflight.get(path);
  if (!entry || Date.now() - entry.startedAt >= LEASE_MS) {
    entry = { startedAt: Date.now() };
    inflight.set(path, entry);
    const own = entry;
    entry.pending = read(path, cache, ctx).catch(() => null).finally(() => {
      if (inflight.get(path) === own) inflight.delete(path);
    });
  }
  // Another page may wait for this read after its own visitor has gone. Should
  // the runtime drop it anyway, that page goes on without this part.
  ctx?.waitUntil?.(entry.pending);
  let timer;
  const limit = new Promise(resolve => { timer = setTimeout(resolve, 2500, null); });
  return Promise.race([entry.pending, limit]).finally(() => clearTimeout(timer));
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
export async function playerStandings(tour, ctx) {
  if (!validId(tour)) return '';
  const page = await broadcast(tour + '/players', ctx);
  if (!Array.isArray(page?.items)) return null;
  const rows = page.items.filter(row => row?.name && row.rank > 0 && Number.isFinite(row.score));
  if (!rows.some(row => row.played > 0 || row.score > 0)) return '';
  return table(['Rank', 'Player', 'Team', 'Score'],
    rows.map(row => [row.rank, row.name, row.team, row.score]));
}

// A match has a board or two per round, so every game fits on one page. One
// read of the catalog instead of a dozen from the live server.
async function matchGames(tour, rounds, env) {
  const limit = 80;
  if (!env || rounds.length > limit / 2) return null;
  try {
    const games = await broadcastRows(env, 'games', {
      select: 'round_id,board_nr,status,opening_name,players', tour_id: 'eq.' + tour,
      order: 'board_nr,id', limit: String(limit),
    }, READ_TIMEOUT_MS, 200_000);
    if (!Array.isArray(games) || games.length >= limit) return null;
    return rounds.map(round => games.filter(game => game.round_id === round.id).map(game =>
      ({ players: game.players, status: game.status, boardNr: game.board_nr, opening: game.opening_name })));
  } catch {
    return null;
  }
}

function roundTable(round, games, tour, bracket) {
  const rows = [];
  for (const game of games) {
    if (!Array.isArray(game?.players)) continue;
    const [white, black] = game.players;
    if (!white?.name || !black?.name || (game.tourId && game.tourId !== tour) ||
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
}

export async function pairings(data, event, ctx, env) {
  if (!validId(data.tour) || !Array.isArray(data.rounds) || event.combined) return '';
  const selection = event.endpoint.searchParams.get('round');
  const rounds = data.rounds.filter(round => validId(round?.id) &&
    (!selection || selection === round.id || selection === round.slug));
  // Bound the preview even for long tournaments. Include the opening draw
  // when later stages have been scheduled but have no pairings yet.
  const sample = rounds.length <= 3 ? rounds : [rounds[0], ...rounds.slice(-2)];
  const bracket = event.view === 'bracket';
  const reads = await Promise.all(sample.map(async round => {
    const result = await broadcast('round/' + round.id, ctx);
    return result?.tour?.id === data.tour && result.round?.id === round.id && Array.isArray(result.games)
      ? result.games : null;
  }));
  const match = !bracket && sample.length < rounds.length && reads[0]?.length > 0 && reads[0].length <= 2 &&
    await matchGames(data.tour, rounds, env);
  const parts = match
    ? rounds.map((round, i) => roundTable(round, match[i], data.tour, bracket))
    : sample.map((round, i) => reads[i] && roundTable(round, reads[i], data.tour, bracket));
  return parts.join('') || (parts.includes(null) || sample.length < rounds.length ? null : '');
}
