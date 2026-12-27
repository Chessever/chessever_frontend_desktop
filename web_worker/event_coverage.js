import { boundedJson, escape } from './app_shell.js';

const validId = id => typeof id === 'string' && /^[a-z0-9_-]{1,160}$/i.test(id);

// A search engine asks for an event's tabs one after another, and several of
// them do so at once. Each page needs up to three rounds from the live server,
// which also answers everybody watching. So an answer is kept: a finished
// round for ten minutes, everything that can still change for 30 seconds. The
// page's other half, /api/events/detail, may itself be older than that
// (staleSeconds in event_api_cache.js). A failed or an empty answer is not kept.
const KEY_PREFIX = 'https://chessever.com/.chessever-apex-cache/broadcast/v1/';
const STORED_AT = 'X-ChessEver-Apex-Stored-At';
const TTL = 'X-ChessEver-Apex-TTL';
const FINISHED_SECONDS = 600;
const RUNNING_SECONDS = 30;

// One read per path per isolate.
const inflight = new Map();

async function stored(cache, key) {
  try {
    const response = await cache?.match(key);
    if (!response) return null;
    const age = (Date.now() - Number(response.headers.get(STORED_AT))) / 1000;
    if (age >= 0 && age < Number(response.headers.get(TTL))) return await response.json();
    response.body?.cancel().catch(() => {});
  } catch {
    // An unavailable cache has nothing to give.
  }
  return null;
}

async function read(path, seconds, cache) {
  const response = await fetch('https://api.broadcast.chessever.com/api/broadcast/' + path, {
    // The name lets the live server's log tell these reads from the rest.
    headers: { Accept: 'application/json', 'User-Agent': 'chessever-web-worker (+https://chessever.com)' },
    redirect: 'manual', signal: AbortSignal.timeout(1800),
  });
  if (!response.ok) {
    await response.body?.cancel();
    return null;
  }
  const value = await boundedJson(response, 2_000_000);
  const ttl = seconds(value);
  if (cache && ttl) {
    try {
      await cache.put(KEY_PREFIX + path, Response.json(value, { headers: {
        'Cache-Control': `public, max-age=${ttl}`, [STORED_AT]: String(Date.now()), [TTL]: String(ttl),
      } }));
    } catch {
      // The read still answers this page.
    }
  }
  return value;
}

// Use only public broadcast IDs from the catalog. Never include moves,
// credentials, or the supplemental response in the app's bootstrap.
async function broadcast(path, seconds, ctx) {
  const cache = globalThis.caches?.default;
  const kept = await stored(cache, KEY_PREFIX + path);
  if (kept) return kept;
  let pending = inflight.get(path);
  if (!pending) {
    pending = read(path, seconds, cache).catch(() => null).finally(() => inflight.delete(path));
    inflight.set(path, pending);
  }
  // Another page may wait for this read after its own visitor has gone. Should
  // the runtime drop it anyway, that page goes on without this part.
  ctx?.waitUntil?.(pending);
  let timer;
  const limit = new Promise(resolve => { timer = setTimeout(resolve, 2500, null); });
  return Promise.race([pending, limit]).finally(() => clearTimeout(timer));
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
export async function playerStandings(tour, over, ctx) {
  if (!validId(tour)) return '';
  const page = await broadcast(tour + '/players',
    page => page?.items?.length ? (over ? FINISHED_SECONDS : RUNNING_SECONDS) : 0, ctx);
  if (!Array.isArray(page?.items)) return null;
  const rows = page.items.filter(row => row?.name && row.rank > 0 && Number.isFinite(row.score));
  if (!rows.some(row => row.played > 0 || row.score > 0)) return '';
  return table(['Rank', 'Player', 'Team', 'Score'],
    rows.map(row => [row.rank, row.name, row.team, row.score]));
}

// Every game of a finished round has its result. Until the feed says so, a
// result or a late pairing can come any second.
function roundSeconds({ round, games }) {
  if (!Array.isArray(games) || !games.length) return 0;
  return round?.finished === true && !round.ongoing && !round.liveCount ? FINISHED_SECONDS : RUNNING_SECONDS;
}

export async function pairings(data, event, ctx) {
  if (!validId(data.tour) || !Array.isArray(data.rounds) || event.combined) return '';
  const selection = event.endpoint.searchParams.get('round');
  const rounds = data.rounds.filter(round => validId(round?.id) &&
    (!selection || selection === round.id || selection === round.slug));
  // Bound the preview even for long tournaments. Include the opening draw
  // when later stages have been scheduled but have no pairings yet.
  const sample = rounds.length <= 3 ? rounds : [rounds[0], ...rounds.slice(-2)];
  const bracket = event.view === 'bracket';
  const parts = await Promise.all(sample.map(async round => {
    const result = await broadcast('round/' + round.id, roundSeconds, ctx);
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
