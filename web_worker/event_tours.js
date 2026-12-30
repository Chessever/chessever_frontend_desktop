// Which sections (tours) an event has right now, for pages that are already
// open: a knockout added in the middle of an event has to reach them without
// a reload.
//
//   /api/event-tours?group=<id>          {"ids": [...]}    about 200 bytes
//   /api/event-tours?group=<id>&ids=a,b  {"tours": [...]}  full rows of those
//
// A section's row can be 250 KB of players and standings, so a page asks for
// the ids first and only for the rows it does not have. However many people
// watch, a data center reads the database about once in FRESH_MS: an older
// answer goes out at once while one read replaces it, and first readers
// share one read.

const site = 'https://chessever.com';
const FRESH_MS = 15_000;
// An answer this old is still given while one read replaces it, or while the
// database does not answer.
const USABLE_MS = 60_000;
const READ_MS = 5000;
const MAX_BODY = 4_000_000;
const MAX_IDS = 20;
const AT = 'X-ChessEver-Read-At';
const groupId = /^[\w-]{1,200}$/;
const tourId = /^[\w-]{1,64}$/;

export const EVENT_TOURS_PATH = '/api/event-tours';

// Reads under way in this isolate. They resolve to plain text, so another
// request may wait for one; waitUntil keeps it alive if its own caller leaves.
const reading = new Map();

function answer(body, status = 200) {
  return new Response(body, { status, headers: {
    'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store',
  } });
}

const unavailable = () => answer('{"error":"Sections unavailable"}', 503);

async function read(env, group, ids) {
  const origin = env.CATALOG_SUPABASE_URL;
  const key = env.CATALOG_ANON_KEY;
  if (!key || !/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) throw Error('No broadcast source');
  const url = new URL('/rest/v1/tours', origin);
  url.search = new URLSearchParams({
    select: ids ? '*' : 'id', group_broadcast_id: 'eq.' + group,
    ...(ids && { id: `in.(${ids.join(',')})` }), order: 'id.asc',
  });
  const response = await fetch(url, {
    headers: { apikey: key, Authorization: 'Bearer ' + key },
    redirect: 'manual', signal: AbortSignal.timeout(READ_MS),
  });
  if (!response.ok) throw Error('Sections unavailable');
  const rows = await response.text();
  if (!rows.startsWith('[') || rows.length > MAX_BODY) throw Error('Sections unavailable');
  return ids ? `{"tours":${rows}}` : JSON.stringify({ ids: JSON.parse(rows).map((row) => row.id) });
}

function refresh(env, group, ids, key, cache) {
  let pending = reading.get(key);
  if (pending) return pending;
  pending = (async () => {
    const at = Date.now();
    const body = await read(env, group, ids);
    await cache?.put(key, new Response(body, { headers: {
      'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=60', [AT]: String(at),
    } })).catch(() => {});
    return body;
  })().finally(() => reading.delete(key));
  reading.set(key, pending);
  return pending;
}

export async function eventTours(env, ctx, url) {
  const group = url.searchParams.get('group') ?? '';
  const asked = url.searchParams.get('ids');
  const ids = asked === null ? null : [...new Set(asked.split(','))].sort();
  if (!groupId.test(group) || ids && (ids.length > MAX_IDS || !ids.every((id) => tourId.test(id)))) {
    return answer('{"error":"No such event"}', 404);
  }
  // Off switch (docs/agents/web.md): open pages then stop looking.
  if (env.EVENT_TOURS === 'off') return answer('{"off":true}');
  const path = group + (ids ? '/' + ids.join(',') : '');
  // Compatibility hosts have no catalog binding (live.js).
  if (!env.CATALOG_ANON_KEY && env.WEB_APEX_CUTOVER !== '1') {
    const query = new URLSearchParams({ group, ...(ids && { ids: ids.join(',') }) });
    const response = await fetch(`${site}${EVENT_TOURS_PATH}?${query}`, {
      redirect: 'manual', signal: AbortSignal.timeout(READ_MS + 1000),
    }).catch(() => null);
    return response?.ok ? answer(response.body) : unavailable();
  }

  const cache = globalThis.caches?.default;
  const key = site + '/.chessever-apex-cache/event-tours/v1/' + path;
  const hit = await cache?.match(key).catch(() => null);
  const age = hit ? Date.now() - Number(hit.headers.get(AT)) : Infinity;
  if (age < FRESH_MS) return answer(hit.body);
  const next = refresh(env, group, ids, key, cache);
  ctx.waitUntil(next.catch(() => {}));
  if (age < USABLE_MS) return answer(hit.body);
  try {
    return answer(await next);
  } catch {
    return unavailable();
  }
}
