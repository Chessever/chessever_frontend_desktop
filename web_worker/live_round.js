// Positions, clocks and results of one round's games: what the cards show
// while the live feed (Supabase Realtime) runs late. No moves and no players,
// so a round of 130 boards stays small.
//
// With LIVE_ROUND_SOURCE=do the live stream's own snapshot answers first
// (live.chessever.com, contract live-durable-objects-v1) and costs the database
// nothing. A round it does not have complete and fresh is read from the
// database. With any other value nothing here knows of the stream, not even
// what it has said before.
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
// goes back behind what the stream has already shown.
const CLAMP_MS = 60_000;
// What the stream said longer ago than this before a switch holds nothing
// back; it calls its own snapshot stale at the same age.
const CARRY_MS = 120_000;
// A failed read leaves the last answer standing for so long.
const STALE_MS = 20_000;
const READ_MS = 5000;
const MAX_BODY = 2_000_000;
const AT = 'X-ChessEver-Read-At';
const SOURCE = 'X-ChessEver-Source';
const SWITCHED = 'X-ChessEver-Switched-At';
// The stream counts moves, a FEN counts from its own start: `ply` is the count.
const columns = 'id,board_nr,fen,last_move,last_move_time,last_clock_white,last_clock_black,status,ply:live_ply_count';

export const LIVE_ROUND_PREFIX = '/api/live-round/';

// What the stream said last, by round: { body, games, epoch, seq, at } of its
// newest revision, `seenAt` when it last answered, and `switchedAt` when the
// database took over after that (null while the stream answers).
const streamed = new Map();

// Writes under way in this isolate, by cache address: one after the other.
const writing = new Map();

// Reads under way in this isolate, by cache address, and when they began. Only a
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

function parseSnapshot(body) {
  const { at, epoch, seq, games } = JSON.parse(body);
  return Number.isFinite(at) && Array.isArray(games) && games.length ? { body, at, epoch, seq, games } : null;
}

// The stream's snapshot, or null when it has none that is complete and fresh.
async function snapshot(id) {
  try {
    const response = await fetch(snapshots + encodeURIComponent(id) + '/snapshot', {
      redirect: 'manual', signal: AbortSignal.timeout(SNAPSHOT_MS),
    });
    if (response.status !== 200) {
      await response.body?.cancel();
      return null;
    }
    const body = await response.text();
    return body.length > MAX_BODY ? null : parseSnapshot(body);
  } catch {
    return null;
  }
}

function isNewer(a, b) {
  return a.epoch === b.epoch && Number.isFinite(a.seq) && Number.isFinite(b.seq) ? a.seq > b.seq : a.at > b.at;
}

// Two isolates' knowledge of one round: the newest revision, the latest answer
// of the stream, and the first moment of the database after that answer.
function merged(a, b) {
  if (!a || !b) return a ?? b;
  const seenAt = Math.max(a.seenAt, b.seenAt);
  const switches = [a.switchedAt, b.switchedAt].filter((at) => at && at >= seenAt);
  return { ...(isNewer(b, a) ? b : a), seenAt, switchedAt: switches.length ? Math.min(...switches) : null };
}

async function lastStreamed(cache, key) {
  try {
    const kept = await cache?.match(key);
    const last = kept && parseSnapshot(await kept.text());
    if (!last) return null;
    const time = (name) => Number(kept.headers.get(name)) || null;
    return { ...last, seenAt: time(AT) ?? 0, switchedAt: time(SWITCHED) };
  } catch {
    return null;
  }
}

function plyOfFen(game) {
  const [, turn, , , , move] = (game.fen ?? '').trim().split(/\s+/);
  return move > 0 ? (move - 1) * 2 + (turn === 'b' ? 1 : 0) : 0;
}

const isOver = (game) => Boolean(game.status) && game.status !== '*';

// The rows of the database, with the stream's row for every game in which they
// are behind it, and its result where they have only the last move.
function clamped(rows, last) {
  const ahead = new Map(last.games.map((game) => [game.id, game]));
  return JSON.stringify(JSON.parse(rows).map((game) => {
    const shown = ahead.get(game.id);
    if (!shown) return game;
    const counted = Number.isInteger(game.ply) && Number.isInteger(shown.ply);
    const by = counted ? game.ply - shown.ply : plyOfFen(game) - plyOfFen(shown);
    if (by < 0) return shown;
    return by === 0 && isOver(shown) && !isOver(game) ? { ...game, status: shown.status } : game;
  }));
}

// Puts what `next` makes of the cached entry, after the writes before it.
// Returning null leaves the entry alone.
function update(ctx, cache, key, next) {
  if (!cache) return;
  const work = (writing.get(key.url) ?? Promise.resolve())
    .then(next).then((response) => response && cache.put(key, response)).catch(() => {});
  writing.set(key.url, work);
  ctx.waitUntil(work.finally(() => {
    if (writing.get(key.url) === work) writing.delete(key.url);
  }));
}

function entry(body, seconds, headers) {
  return new Response(body, { headers: {
    'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=' + seconds, ...headers,
  } });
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
  const streams = env.LIVE_ROUND_SOURCE === 'do';
  // Answers that know of the stream live at an address of their own, so none
  // of them comes back once it is switched off.
  const key = new Request(site + '/.chessever-apex-cache/' + (streams ? 'live-round-do/v1/' : 'live-round/v2/') + id);
  const hit = await cache?.match(key).catch(() => null);
  const now = Date.now();
  const age = hit ? now - Number(hit.headers.get(AT)) : Infinity;
  const usable = age < STALE_MS;
  const fresh = hit?.headers.get(SOURCE) === 'do' ? FRESH_STREAM_MS : FRESH_MS;
  if (age < fresh || (usable && now - (reading.get(key.url) ?? 0) < READ_MS)) return answer(hit.body);

  reading.set(key.url, now);
  try {
    const { body, source } = streams
      ? await streamedRound(env, ctx, cache, id, now)
      : { body: `{"at":${now},"games":${await read(env, id)}}`, source: 'supabase' };
    update(ctx, cache, key, async () => {
      // Another isolate can have begun later and finished first.
      const held = await cache.match(key);
      return Number(held?.headers.get(AT)) > now ? null : entry(body, 60, { [AT]: String(now), [SOURCE]: source });
    });
    return answer(body);
  } catch {
    return usable ? answer(hit.body) : answer('{"error":"Round unavailable"}', 503);
  } finally {
    reading.delete(key.url);
  }
}

// The stream's round, or the database's held to what the stream has shown.
async function streamedRound(env, ctx, cache, id, now) {
  const key = new Request(site + '/.chessever-apex-cache/live-round-stream/v2/' + id);
  const kept = await lastStreamed(cache, key);
  // Read anew each time: another request can have learned more meanwhile.
  const known = () => merged(streamed.get(id), kept);
  const remember = (said) => {
    const last = merged(known(), said);
    streamed.set(id, last);
    update(ctx, cache, key, async () => {
      const { body, seenAt, switchedAt } = merged(await lastStreamed(cache, key), last);
      return entry(body, (CARRY_MS + 2 * CLAMP_MS) / 1000, {
        [AT]: String(seenAt), ...(switchedAt && { [SWITCHED]: String(switchedAt) }),
      });
    });
    return last;
  };

  const live = await snapshot(id);
  if (live) {
    for (const [round, { seenAt }] of streamed) if (now - seenAt > CARRY_MS + CLAMP_MS) streamed.delete(round);
    // An answer overtaken by a newer one is not shown any more.
    return { body: remember({ ...live, seenAt: now, switchedAt: null }).body, source: 'do' };
  }

  const rows = await read(env, id);
  let last = known();
  if (last && !last.switchedAt && now - last.seenAt < CARRY_MS) last = remember({ ...last, switchedAt: now });
  const holds = last?.switchedAt && now - last.switchedAt < CLAMP_MS;
  return { body: `{"at":${now},"games":${holds ? clamped(rows, last) : rows}}`, source: 'supabase' };
}
