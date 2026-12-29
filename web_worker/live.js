import { appShell, boundedJson, escape } from './app_shell.js';
import { board } from './board_ssr.js';
import { cachedEventSite } from './event_api_cache.js';
import { fallbackHead } from './public_seo.js';

const site = 'https://chessever.com';
const identity = /^[\w-]{1,160}$/;
const fresh = 2 * 60 * 60 * 1000; // Same window as the broadcast lobby.

async function directory(env, ctx, status) {
  const url = site + '/api/events/directory?filter=all&view=timeline&status=' + status + '&page=0';
  const response = await cachedEventSite(env.RANKINGS_SITE, ctx).fetch(new Request(url, {
    headers: { Accept: 'application/json' },
  }));
  if (!response.ok) throw Error('Directory unavailable');
  const data = await boundedJson(response, 4000000);
  return data.groups.flatMap(group => group.cards).filter(card =>
    card.state === (status === 'current' ? 'live' : status) && /^[\w~.-]+$/.test(card.slug) && !['.', '..'].includes(card.slug));
}

// Only anonymous reads. Keep the full move texts out of large tournament lists.
async function rows(env, table, params) {
  const origin = env.CATALOG_SUPABASE_URL;
  const key = env.CATALOG_ANON_KEY;
  if (!key || !/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) throw Error('No broadcast source');
  const url = new URL('/rest/v1/' + table, origin);
  url.search = new URLSearchParams(params);
  const response = await fetch(url, {
    headers: { apikey: key, Authorization: 'Bearer ' + key },
    redirect: 'manual', signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) throw Error('Broadcast unavailable');
  return boundedJson(response, 5000000);
}

async function load(env, ctx) {
  const cards = await directory(env, ctx, 'current');
  const events = [];
  const groups = card => card.groupIds ?? (card.openingTourId ? [card.openingTourId] : []);
  const ids = [...new Set(cards.flatMap(groups).filter(id => identity.test(id)))];
  const cutoff = new Date(Date.now() - fresh).toISOString();
  const tours = [];
  for (let i = 0; i < ids.length; i += 80) {
    const batch = ids.slice(i, i + 80).join(',');
    tours.push(...await rows(env, 'tours', {
      select: 'id,group_broadcast_id,group_broadcasts(broadcast_writer),games!games_tour_id_fkey(id,board_nr,player_white,player_black,round_id,last_move_time,fen,last_clock_white,last_clock_black)',
      or: '(group_broadcast_id.in.(' + batch + '),id.in.(' + batch + '))',
      is_mirror: 'eq.false', 'games.status': 'eq.*', 'games.last_move_time': 'gte.' + cutoff,
      'games.last_move': 'not.is.null', 'games.fen': 'not.is.null',
      'games.order': 'board_nr.asc.nullslast,id.asc',
    }));
  }
  const tourWriter = t => {
    const gb = t.group_broadcasts;
    return Array.isArray(gb)
      ? gb[0]?.broadcast_writer ?? null
      : gb?.broadcast_writer ?? null;
  };
  for (const card of cards) {
    // A hub can carry multiple sections. Follow the latest round of each,
    // keeping board order stable even as moves arrive on adjacent boards.
    const matchingTours = tours.filter(t => groups(card).includes(t.group_broadcast_id ?? t.id) ||
        (card.openingTourId && card.openingTourId === t.id))
      .sort((a, b) => Number(b.id === card.openingTourId) - Number(a.id === card.openingTourId) ||
        String(a.id).localeCompare(String(b.id)));
    const roundWriters = {};
    const games = matchingTours
      .flatMap(tour => {
        const current = tour.games.filter(g => /^[\w.:-]{1,160}$/.test(g.id) && !['.', '..'].includes(g.id));
        if (!current.length) return [];
        const latest = current.reduce((a, b) => Date.parse(a.last_move_time) > Date.parse(b.last_move_time) ? a : b);
        const w = tourWriter(tour);
        if (w && latest.round_id) roundWriters[latest.round_id] = w;
        return current.filter(g => g.round_id === latest.round_id);
      });
    const writer = matchingTours.map(tourWriter).find(Boolean) ?? null;
    if (games.length) {
      events.push({
        slug: card.slug,
        title: card.title,
        round: card.round,
        round_id: games[0].round_id ?? null,
        broadcast_writer: writer,
        round_writers: roundWriters,
        games,
      });
    }
  }
  // A game can end between the roster and PGN reads. Give the next
  // board a chance without fetching the PGNs of an entire open tournament.
  let pending = events;
  for (let attempt = 0; pending.length && attempt < 2; attempt++) {
    const first = await rows(env, 'games', {
      select: 'id,fen,pgn,last_move,last_clock_white,last_clock_black,status',
      id: 'in.(' + pending.map(e => e.games[0].id).join(',') + ')',
    });
    pending = pending.filter(event => {
      const game = event.games[0];
      const detail = first.find(g => g.id === game.id);
      if (detail?.status === '*' && board(detail.fen ?? '')) {
        Object.assign(game, detail);
        return false;
      }
      event.games.shift();
      return event.games.length > 0;
    });
  }
  const live = events.filter(e => e.games[0]?.status === '*');
  if (live.length) return { events: live };
  const upcoming = await directory(env, ctx, 'upcoming');
  return { events: upcoming.slice(0, 4).map(({ slug, title, startsAt, start }) =>
    ({ slug, title, start: startsAt || start, games: [] })) };
}

function withDirectStreamFlag(response, env) {
  if (env.DIRECT_STREAM !== 'off' || !response.ok) return response;
  return response.text().then(text => {
    const body = text.startsWith('{"')
      ? '{"directStream":false,' + text.slice(1)
      : text;
    const patched = new Response(body, response);
    patched.headers.delete('Content-Length');
    return patched;
  });
}

export async function liveFeed(env, ctx) {
  const cache = globalThis.caches?.default;
  const key = new Request(site + '/api/live');
  try {
    // Compatibility hosts have no catalog binding. Read only the public
    // snapshot, without forwarding cookies or browser request headers.
    if (!env.CATALOG_ANON_KEY && env.WEB_APEX_CUTOVER !== '1') {
      const feed = await fetch(key, { redirect: 'manual', signal: AbortSignal.timeout(8000) });
      if (!feed.ok || !feed.headers.get('Content-Type')?.startsWith('application/json')) {
        throw Error('Live feed unavailable');
      }
      return await withDirectStreamFlag(feed, env);
    }
    const hit = await cache?.match(key).catch(() => null);
    if (hit) return await withDirectStreamFlag(hit, env);
    const response = Response.json(await load(env, ctx), {
      headers: { 'Cache-Control': 'public, max-age=5' },
    });
    if (cache) ctx.waitUntil(cache.put(key, response.clone()));
    return await withDirectStreamFlag(response, env);
  } catch {
    return Response.json({ error: 'Live games unavailable' }, { status: 503 });
  }
}

function player(name, seconds) {
  if (!Number.isInteger(seconds)) return escape(name);
  return escape(name) + ' · ' + Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
}

function notation(pgn) {
  return (pgn || '').replace(/^\s*\[.*$/gm, '').replace(/\{[^}]*\}|;[^\n]*/g, ' ')
    .replace(/\s+/g, ' ').trim();
}

export async function liveDocument(env, ctx, page) {
  const feed = await liveFeed(env, ctx);
  const { events = [] } = await feed.json();
  const playing = events.some(e => e.games.length);
  const heading = '<div class="toolbar"><h1>Live Chess Games</h1><a href="events">All events</a></div>';
  const notice = !feed.ok ? '<p>Live games are temporarily unavailable.</p>'
    : playing ? '' : '<p>No games are live right now.</p><h2>Upcoming events</h2>';
  const content = events.map(event => {
    const game = event.games[0];
    const title = `<h2><a href="events/${event.slug}">${escape(event.title)}</a></h2>`;
    if (!game) return title + '<p>' + escape(event.start) + '</p>';
    const links = event.games.map((g, index) =>
      `<li><a href="games/${encodeURIComponent(g.id)}"${index ? '' : ' aria-current="true"'}>` +
      `<b>${escape(g.board_nr ?? index + 1)}</b><span>${player(g.player_white, g.last_clock_white)}</span>` +
      `<span>${player(g.player_black, g.last_clock_black)}</span></a></li>`).join('');
    return title + `<p>${event.round ? escape(event.round) + ' · ' : ''}<a href="events/${event.slug}/games">Open event</a> · ` +
      `<a href="games/${encodeURIComponent(game.id)}">Open board</a></p>` +
      `<div class="live-game"><strong>Boards (${event.games.length})</strong>` +
      `<strong>${player(game.player_black, game.last_clock_black)}</strong>` +
      `<ol aria-label="Live boards">${links}</ol>${board(game.fen)}` +
      `<strong>${player(game.player_white, game.last_clock_white)}</strong>` +
      `<div class="live-notation"><h3>Stockfish &amp; Toby Predicts</h3>` +
      `<h3>Notation</h3><p>${escape(notation(game.pgn) || game.last_move)}</p></div></div>`;
  }).join('');
  const schema = { '@type': 'CollectionPage', name: page.title, url: page.canonical,
    mainEntity: { '@type': 'ItemList', itemListElement: events.map((event, i) => ({
      '@type': 'ListItem', position: i + 1, name: event.title, url: site + '/events/' + event.slug,
    })) } };
  return { head: fallbackHead(page).replace(' | ChessEver</title>', '</title>'),
    schema: [schema], markup: appShell('/live', page.title, heading + notice + content) };
}
