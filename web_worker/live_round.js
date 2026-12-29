// Positions, clocks and results of one round's games, straight from the
// database: what the cards show while the live feed (Supabase Realtime) runs
// late. No moves and no players, so a round of 130 boards stays small.
//
// Everybody who watches a round asks here every few seconds, and a data
// center reads the database at most about once in FRESH_MS. Whoever comes
// while that read is under way gets the last answer.

const site = 'https://chessever.com';
const identity = /^[\w-]{1,64}$/;
const FRESH_MS = 2000;
// A failed read leaves the last answer standing for so long.
const STALE_MS = 20_000;
const READ_MS = 5000;
const MAX_BODY = 2_000_000;
const AT = 'X-ChessEver-Read-At';
const columns = 'id,board_nr,fen,last_move,last_move_time,last_clock_white,last_clock_black,status';

export const LIVE_ROUND_PREFIX = '/api/live-round/';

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
  const key = new Request(site + '/.chessever-apex-cache/live-round/v1/' + id);
  const hit = await cache?.match(key).catch(() => null);
  const now = Date.now();
  const age = hit ? now - Number(hit.headers.get(AT)) : Infinity;
  const usable = age < STALE_MS;
  if (age < FRESH_MS || (usable && now - (reading.get(id) ?? 0) < READ_MS)) return answer(hit.body);

  reading.set(id, now);
  try {
    const body = `{"at":${now},"games":${await read(env, id)}}`;
    if (cache) {
      ctx.waitUntil(cache.put(key, new Response(body, { headers: {
        'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=60', [AT]: String(now),
      } })).catch(() => {}));
    }
    return answer(body);
  } catch {
    return usable ? answer(hit.body) : answer('{"error":"Round unavailable"}', 503);
  } finally {
    reading.delete(id);
  }
}
