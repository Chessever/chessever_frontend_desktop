// Positions, clocks and results of one round's games: what the cards show
// while the live feed (Supabase Realtime) runs late. No moves and no players,
// so a round of 130 boards stays small.
//
// The live stream's own snapshot answers first (live.chessever.com, contract
// live-durable-objects-v1) and costs the database nothing. A round it does not
// have complete and fresh is read from the database.
//
// Everybody who watches a round asks here every few seconds, and a data
// center reads its source at most about once in FRESH_MS. Whoever comes
// while that read is under way gets the last answer.

const site = 'https://chessever.com';
const identity = /^[\w-]{1,64}$/;
const FRESH_MS = 2000;
const FRESH_STREAM_MS = 1000;
const SNAPSHOT_MS = 2000;
const snapshots = 'https://live.chessever.com/v1/round/';
// The database trails the stream: for so long after a switch to it, no game
// goes back to fewer moves than the stream has already shown.
const CLAMP_MS = 60_000;
// A failed read leaves the last answer standing for so long.
const STALE_MS = 20_000;
const READ_MS = 5000;
const MAX_BODY = 2_000_000;
const AT = 'X-ChessEver-Read-At';
const SOURCE = 'X-ChessEver-Source';
const columns = 'id,board_nr,fen,last_move,last_move_time,last_clock_white,last_clock_black,status';

export const LIVE_ROUND_PREFIX = '/api/live-round/';

// The last answer of the stream by round, for the clamp: { at, games }.
const streamed = new Map();

// Reads under way in this isolate, by round, and when they began. Only a
// time: a promise of another request must not be waited for in a Worker.
const reading = new Map();

function answer(body, status = 200) {
  return new Response(body, { status, headers: {
    'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store',
  } });
}

async function read(env, id) {
  const origin = env.CATALOG_SUPABASE_URL;
  const key = env.CATALOG_ANON_KEY;
  if (!key || !/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) throw Error('No broadcast source');
  const url = new URL('/rest/v1/games', origin);
  url.search = new URLSearchParams({ select: columns, round_id: 'eq.' + id, order: 'board_nr.asc.nullslast,id.asc' });
  const response = await fetch(url, {
    headers: { apikey: key, Authorization: 'Bearer ' + key },
    redirect: 'manual', signal: AbortSignal.timeout(READ_MS),
  });
  if (!response.ok) throw Error('Round unavailable');
  const games = await response.text();
  if (!games.startsWith('[') || games.length > MAX_BODY) throw Error('Round unavailable');
  return games;
}

// The stream's snapshot, or null when it has none that is complete and fresh.
async function snapshot(env, id) {
  if (env.LIVE_ROUND_SOURCE === 'supabase') return null;
  try {
    const response = await fetch(snapshots + id + '/snapshot', {
      redirect: 'manual', signal: AbortSignal.timeout(SNAPSHOT_MS),
    });
    if (response.status !== 200) {
      await response.body?.cancel();
      return null;
    }
    const body = await response.text();
    if (body.length > MAX_BODY) return null;
    const { at, games } = JSON.parse(body);
    return Number.isFinite(at) && Array.isArray(games) && games.length ? { body, games } : null;
  } catch {
    return null;
  }
}

function plyOf(game) {
  if (Number.isInteger(game.ply)) return game.ply;
  const [, turn, , , , move] = (game.fen ?? '').trim().split(/\s+/);
  return move > 0 ? (move - 1) * 2 + (turn === 'b' ? 1 : 0) : 0;
}

// The rows of the database, with the stream's row for every game in which
// they are behind it.
function clamped(rows, last) {
  const ahead = new Map(last.games.map((game) => [game.id, game]));
  return JSON.stringify(JSON.parse(rows).map((game) => {
    const shown = ahead.get(game.id);
    return shown && plyOf(game) < plyOf(shown) ? shown : game;
  }));
}

// The stream's last answer as the data center has it, when another isolate
// gave it.
async function lastStreamed(cache, key) {
  try {
    const kept = await cache?.match(key);
    return kept ? { at: Number(kept.headers.get(AT)), games: (await kept.json()).games } : null;
  } catch {
    return null;
  }
}

export async function liveRound(env, ctx, path) {
  const id = path.slice(LIVE_ROUND_PREFIX.length);
  if (!identity.test(id)) return answer('{"error":"No such round"}', 404);
  // Off switch (docs/agents/web.md): the pages then live on the feed alone.
  if (env.LIVE_ROUND === 'off') return answer('{"off":true}');
  // Compatibility hosts have no catalog binding (live.js).
  if (!env.CATALOG_ANON_KEY && env.WEB_APEX_CUTOVER !== '1') {
    const response = await fetch(site + LIVE_ROUND_PREFIX + id, {
      redirect: 'manual', signal: AbortSignal.timeout(READ_MS),
    }).catch(() => null);
    return response?.ok ? answer(response.body) : answer('{"error":"Round unavailable"}', 503);
  }

  const cache = globalThis.caches?.default;
  const key = new Request(site + '/.chessever-apex-cache/live-round/v2/' + id);
  const streamKey = new Request(site + '/.chessever-apex-cache/live-round-stream/v1/' + id);
  const hit = await cache?.match(key).catch(() => null);
  const now = Date.now();
  const age = hit ? now - Number(hit.headers.get(AT)) : Infinity;
  const usable = age < STALE_MS;
  const fresh = hit?.headers.get(SOURCE) === 'do' ? FRESH_STREAM_MS : FRESH_MS;
  if (age < fresh || (usable && now - (reading.get(id) ?? 0) < READ_MS)) return answer(hit.body);

  reading.set(id, now);
  try {
    const keep = (at, body, source) => {
      if (!cache) return;
      ctx.waitUntil(cache.put(at, new Response(body, { headers: {
        'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=60',
        [AT]: String(now), [SOURCE]: source,
      } })).catch(() => {}));
    };
    const live = await snapshot(env, id);
    if (live) {
      for (const [round, { at }] of streamed) if (now - at > CLAMP_MS) streamed.delete(round);
      streamed.set(id, { at: now, games: live.games });
      keep(key, live.body, 'do');
      // A copy of its own: the database's next answer replaces the one above.
      keep(streamKey, live.body, 'do');
      return answer(live.body);
    }

    let rows = await read(env, id);
    const seen = [streamed.get(id), await lastStreamed(cache, streamKey)].filter(Boolean);
    const last = seen.sort((a, b) => b.at - a.at)[0];
    if (last && now - last.at < CLAMP_MS) rows = clamped(rows, last);
    const body = `{"at":${now},"games":${rows}}`;
    keep(key, body, 'supabase');
    return answer(body);
  } catch {
    return usable ? answer(hit.body) : answer('{"error":"Round unavailable"}', 503);
  } finally {
    reading.delete(id);
  }
}
