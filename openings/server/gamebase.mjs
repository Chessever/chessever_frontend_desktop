// Only the same public opening reads offered to guests by the desktop client.
// A replay from the initial position owns every FEN and every move counter.
import { Chess } from './rules.mjs';
import { country, playerCountry } from './countries.mjs';

export const FREE_PLIES = 20;
// With Premium the lists go on to here. The Worker checks the membership.
export const PLIES = 100;
export const NORMAL_SIZE = 10;
// Classical games of strong players: by rating (`top`) or the newest ones
// (`recent`). The database answers the first quickly in all but the most
// common positions and the second only there. `src/explorer.mjs` picks.
const TOP = { size: 20, minRating: 2500, maxRating: 2870 };
// Gamebase has counts by year and rating ready for positions up to here.
const COUNTED_PLIES = 19;
const UCI = /^[a-h][1-8][a-h][1-8][qrbn]?$/;
const ID = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i;
// Games from broadcasts keep a short ID in the public games table.
const SHORT = /^(?![a-f\d]{8}-)(?=.{6,80}$)[A-Za-z\d][\w-]*(?:(?:\.[\w-]+)*:[\w-]+)?$/i;
const DAY = /^\d{4}-\d\d-\d\d/;
const fields = new Set(['line', 'timeControl', 'minRating', 'yearFrom', 'page', 'sort']);

export function requestFor(kind, params) {
  if (kind === 'game') {
    const id = params.get('id') || '';
    return [...params.keys()].join() !== 'id'
      ? null
      : SHORT.test(id)
      ? { id, broadcast: true }
      : ID.test(id)
        ? { id: id.toLowerCase() }
        : null;
  }
  if (!['moves', 'games'].includes(kind)) return null;
  const seen = new Set();
  for (const [k, v] of params) {
    if (!fields.has(k) || seen.has(k) || v.length > (k === 'line' ? PLIES * 6 : 140)) return null;
    seen.add(k);
  }
  const line = params.get('line') || '';
  const moves = line ? line.split('.') : [];
  if (moves.length > PLIES || moves.some((m) => !UCI.test(m))) return null;
  const b = new Chess();
  try {
    // Do not let a promotion suffix on a normal move through.
    for (const u of moves) {
      if (b.move({ from: u.slice(0, 2), to: u.slice(2, 4), promotion: u[4] }).lan !== u)
        return null;
    }
  } catch {
    return null;
  }
  const body = { fen: b.fen(), moves };
  if (seen.has('timeControl')) {
    const tc = params.get('timeControl');
    if (!['RAPID', 'CLASSICAL', 'BLITZ'].includes(tc)) return null;
    body.timeControl = tc;
  }
  if (seen.has('minRating')) {
    const elo = params.get('minRating');
    if (!['1800', '2000', '2200', '2400', '2500', '2600', '2700'].includes(elo)) return null;
    body.minRating = Number(elo);
  }
  if (seen.has('yearFrom')) {
    const year = params.get('yearFrom');
    if (!/^\d{4}$/.test(year) || +year < 1900 || +year > new Date().getUTCFullYear()) return null;
    body.yearFrom = Number(year);
  }
  if (kind === 'moves') {
    if (seen.has('page') || seen.has('sort')) return null;
    body.prewarmGames = false;
  } else {
    const page = params.get('page') ?? '0';
    const sortBy = params.get('sort') ?? 'date';
    if (!/^([0-9]|1[0-9])$/.test(page) || !['top', 'recent', 'date', 'avgElo'].includes(sortBy)) return null;
    const top = sortBy === 'top' || sortBy === 'recent';
    if (top) {
      body.minRating ??= TOP.minRating;
      body.timeControl ??= 'CLASSICAL';
      body.isOnline = false;
    }
    const field = { top: 'avgElo', recent: 'date' }[sortBy] || sortBy;
    Object.assign(body, {
      pageNumber: +page,
      pageSize: top ? TOP.size : NORMAL_SIZE,
      // Above every human rating, so most games between computers stay out.
      maxRating: top ? TOP.maxRating : 3000,
      notationPlies: 16,
      orderBy: [{ field, direction: 'desc' }],
      sortBy: field,
      sortDirection: 'desc',
    });
  }
  return body;
}

function formatDate(value) {
  return typeof value === 'string' && DAY.test(value) ? value.slice(0, 10) : null;
}
function label(value, limit = 110) {
  if (typeof value !== 'string') return '';
  return value
    .replace(/[\u0000-\u001f\u007f]/g, ' ')
    .trim()
    .slice(0, limit);
}
function player(g, side) {
  // Some initials arrive with two dots: "Carlsen, M..", or close to the comma.
  const name = (label(g[side + 'CanonicalName']) || label(g[side]))
    .replace(/\.{2,}/g, '.')
    .replace(/,(?=\S)/g, ', ');
  const id = String(g[side + 'FideId'] ?? '');
  const elo = g[side + 'Elo'];
  return {
    name,
    ...(/^[1-9]\d{5,9}$/.test(id) ? { fide: id } : {}),
    elo: Number.isInteger(elo) && elo > 0 && elo < 4000 ? elo : null,
    title: label(g[side + 'Title'], 5),
    fed: country(g[side + 'FedCode']) || country(g[side + 'Fed']) || playerCountry(id, name),
  };
}
export function normalize(kind, data, fen, top = false) {
  if (kind === 'moves') {
    if (!Array.isArray(data?.data?.moves)) throw Error('Unexpected move data');
    const valid = new Map(new Chess(fen).moves({ verbose: true }).map((m) => [m.lan, m.san]));
    const rows = [];
    const castle = { e1h1: 'e1g1', e1a1: 'e1c1', e8h8: 'e8g8', e8a8: 'e8c8' };
    for (const m of data.data.moves) {
      const u = valid.has(m?.uci) ? m.uci : castle[m?.uci];
      const values = [m?.white, m?.draws, m?.black];
      if (!valid.has(u) || !values.every((n) => Number.isSafeInteger(n) && n >= 0)) continue;
      const n = values[0] + values[1] + values[2];
      if (!n) continue;
      rows.push({
        u,
        s: valid.get(u),
        w: values[0],
        d: values[1],
        b: values[2],
        n,
        last: formatDate(m.lastPlayed),
      });
      valid.delete(u);
    }
    if (data.data.moves.length && !rows.length) throw Error('No valid moves');
    return { rows: rows.sort((a, b) => b.n - a.n) };
  }
  if (!Array.isArray(data?.data)) throw Error('Unexpected game data');
  const games = [];
  for (const g of data.data.slice(0, top ? TOP.size : NORMAL_SIZE)) {
    if (!ID.test(g?.id) || !['W', 'D', 'B'].includes(g.result)) continue;
    if ([g.whiteTitle, g.blackTitle].includes('BOT')) continue;
    // The database takes the only known rating for both, as in a simul.
    if (top && !(g.whiteElo && g.blackElo)) continue;
    const continuation = Array.isArray(g.continuation) ? g.continuation.slice(0, 16) : [];
    games.push({
      id: g.id,
      date: formatDate(g.date),
      event: label(g.canonicalEvent) || label(g.event),
      w: player(g, 'white'),
      b: player(g, 'black'),
      result: g.result,
      tc: label(g.timeControl, 12),
      moves: continuation.every((t) => typeof t === 'string' && UCI.test(t))
        ? continuation.join(' ')
        : '',
    });
  }
  return { games, more: data?.metadata?.hasMore === true };
}

// The score sheet of one game, from the PGN that the app itself opens.
export function normalizeGame(data) {
  const g = data?.data;
  if (!(ID.test(g?.id) || SHORT.test(g?.id)) || !['W', 'D', 'B'].includes(g.result)) throw Error('Unexpected game');
  if (typeof g.pgn !== 'string' || !g.pgn || g.pgn.length > 250000) throw Error('Game has no moves');
  const b = new Chess();
  b.loadPgn(g.pgn);
  const history = b.history({ verbose: true });
  if (!history.length || history.length > 512) throw Error('Game has no moves');
  // Only games from the normal starting position can be replayed here.
  if (history[0].before !== new Chess().fen()) throw Error('Game has its own starting position');
  const tags = b.getHeaders();
  const known = (v) => (/^[?.\s-]*$/.test(v || '') ? '' : label(v));
  const side = (s, S) => ({
    ...player(
      {
        [s]: g[s + 'Name'] || tags[S],
        [s + 'FideId']: g[s + 'FideId'] ?? tags[S + 'FideId'],
        [s + 'Elo']: g[s + 'Elo'] ?? Number(tags[S + 'Elo']),
        [s + 'Title']: g[s + 'Title'] || tags[S + 'Title'],
        [s + 'FedCode']: g[s + 'FedCode'],
        [s + 'Fed']: g[s + 'Fed'] || tags[S + 'Fed'],
      },
      s,
    ),
  });
  return {
    id: g.id,
    date: formatDate(g.date),
    event: label(g.event) || known(tags.BroadcastName).replace(/\s*\|\s*/g, ' · ') || known(tags.Event),
    round: known(tags.Round),
    w: side('white', 'White'),
    b: side('black', 'Black'),
    result: g.result,
    tc: label(g.timeControl, 12),
    u: history.map((m) => m.lan).join(' '),
  };
}

// With the moves and a year or rating, Gamebase opens every game that reached
// the position, for a minute and more. Without them it reads its ready counts,
// which include other move orders, as those without a filter do. Deeper it
// needs the moves.
export const question = (kind, body) =>
  kind === 'moves' && (body.minRating || body.yearFrom) && body.moves.length <= COUNTED_PLIES
    ? { ...body, moves: [] }
    : body;

export async function readGamebase(kind, body, config, call = fetch) {
  const { url, anon } = config;
  if (!anon || !url || !url.startsWith('https://'))
    throw Error('Public client configuration unavailable');
  const api = url.replace(/\/$/, '') + '/functions/v1/gamebase-proxy/api/';
  const headers = {
    Accept: 'application/json',
    apikey: anon,
    Authorization: 'Bearer ' + anon,
    'x-chessever-source': 'openings',
  };
  if (kind === 'game' && body.broadcast) {
    const query = new URLSearchParams({
      id: 'eq.' + body.id,
      select: 'id,status,pgn,game_day,players',
      limit: '1',
    });
    const response = await call(url.replace(/\/$/, '') + '/rest/v1/games?' + query, {
      redirect: 'manual',
      headers,
      signal: AbortSignal.timeout(20000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      const error = new Error('Games returned ' + response.status);
      error.code = response.status;
      error.retry = response.headers.get('retry-after');
      throw error;
    }
    const [row] = await response.json();
    if (row?.id !== body.id) throw Error('Unexpected game');
    const fed = (i) => row.players?.[i]?.fed;
    return {
      game: normalizeGame({
        data: {
          id: row.id,
          result: { '1-0': 'W', '0-1': 'B', '1/2-1/2': 'D' }[row.status],
          date: row.game_day,
          pgn: row.pgn,
          whiteFed: fed(0),
          blackFed: fed(1),
        },
      }),
    };
  }
  if (kind === 'game') {
    const response = await call(api + 'game/' + body.id + '?includePgn=true', {
      redirect: 'manual',
      headers,
      signal: AbortSignal.timeout(20000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      const error = new Error('Gamebase returned ' + response.status);
      error.code = response.status;
      error.retry = response.headers.get('retry-after');
      throw error;
    }
    const game = normalizeGame(await response.json());
    if (game.id.toLowerCase() !== body.id) throw Error('Unexpected game');
    return { game };
  }
  const method = kind === 'moves' ? 'aggregates' : 'games';
  const endpoint = api + 'game-position/' + method + '/query';
  // Match the desktop guest client. A rating or year filter can require
  // counting through a cold position even when the first games arrive fast.
  // The apex compatibility date supports "manual". Every redirect then
  // reaches the non-OK branch below without forwarding client headers.
  const response = await call(endpoint, {
    method: 'POST',
    redirect: 'manual',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(question(kind, body)),
    signal: AbortSignal.timeout(
      kind === 'moves'
        ? body.minRating || body.yearFrom || body.timeControl
          ? 95000
          : 75000
        : 30000,
    ),
  });
  if (!response.ok) {
    await response.body?.cancel();
    if (response.status === 404)
      return kind === 'moves' ? { rows: [] } : { games: [], more: false };
    const error = new Error('Gamebase returned ' + response.status);
    error.code = response.status;
    error.retry = response.headers.get('retry-after');
    throw error;
  }
  // Decode UTF-8 here, before any name reaches the client or a shared cache.
  try {
    return normalize(kind, await response.json(), body.fen, body.pageSize === TOP.size);
  } catch (error) {
    // An answer that cannot be read is an answer; a timeout has its own code.
    error.code ||= 500;
    throw error;
  }
}
