// One short-lived object per invite. A game seed by itself is neither unique
// nor private. Only the room goes in the link, never either browser's seat.
const HOUR = 60 * 60 * 1000;
const token = value => typeof value === 'string' && /^[a-f0-9]{32}$/.test(value);
const maximum = { year: 5000, ten: 1860, higher: 9999 };

function reply(body, status = 200) {
  return Response.json(body, { status, headers: {
    'Cache-Control': 'private, no-store',
    'Cross-Origin-Resource-Policy': 'same-origin',
    'X-Content-Type-Options': 'nosniff',
  } });
}

export async function friendMatch(request, env) {
  if (request.method !== 'POST') return reply({}, 405);
  if (request.headers.get('Origin') !== new URL(request.url).origin) return reply({}, 403);
  if (!/^application\/json(?:;|$)/i.test(request.headers.get('Content-Type'))) return reply({}, 415);
  if (!env.RANKINGS_MATCHES || !env.MATCH_LIMITER) return reply({}, 503);
  const key = request.headers.get('CF-Connecting-IP') || 'unknown';
  if (!(await env.MATCH_LIMITER.limit({ key })).success) return reply({}, 429);

  let data;
  try {
    const chunks = [];
    let length = 0;
    for await (const chunk of request.body) {
      if ((length += chunk.length) > 512) return reply({}, 413);
      chunks.push(chunk);
    }
    data = await new Response(new Blob(chunks)).json();
  } catch {
    return reply({}, 400);
  }
  const { game, room, seat, score } = data ?? {};
  if (typeof game !== 'string' || !/^(year|ten|higher)-(open|women|countries)-\d{5,8}$/.test(game)
      || !token(seat) || (room !== undefined && !token(room))) return reply({}, 400);
  const create = room === undefined;
  if (score !== undefined) {
    if (!Number.isSafeInteger(score) || score < 0 || score > maximum[game.split('-')[0]]) {
      return reply({}, 400);
    }
  }

  const id = room ?? crypto.randomUUID().replaceAll('-', '');
  const matches = env.RANKINGS_MATCHES;
  const match = matches.get(matches.idFromName(id));
  return match.fetch('https://match.internal/', {
    method: 'POST', body: JSON.stringify({ create, room: id, game, seat, score }),
  });
}

export class RankingsMatch {
  constructor(state) {
    this.state = state;
  }

  async fetch(request) {
    const { create, room, game, seat, score } = await request.json();
    // Serialize the two finishes, including simultaneous mobile retries.
    return this.state.blockConcurrencyWhile(async () => {
      const storage = this.state.storage;
      const match = await storage.get('match');
      if (create) {
        if (match) return reply({}, 409);
        const expires = Date.now() + HOUR;
        await storage.setAlarm(expires);
        await storage.put('match', { game, expires, target: score ?? null, host: { seat, score: score ?? null } });
        return reply({ room, expires });
      }
      if (!match || Date.now() >= match.expires) return reply({}, 410);
      if (match.game !== game) return reply({}, 400);
      // Only a score deliberately offered as a challenge is visible before
      // play. Keep it out of the URL so the one-hour cutoff applies to it.
      if (score === undefined) return reply({ target: match.target, expires: match.expires });

      // Opening an invitation (including by a link preview) consumes no seat.
      // The first other browser to finish claims it. Scores are write-once.
      const host = seat === match.host.seat;
      if (!host && match.guest && match.guest.seat !== seat) return reply({}, 409);
      const me = host ? match.host : (match.guest ??= { seat, score: null });
      if (me.score === null) {
        me.score = score;
        await storage.put('match', match);
      } else if (me.score !== score) {
        return reply({}, 409);
      }
      const friend = host ? match.guest : match.host;
      return reply({ other: friend?.score ?? null, expires: match.expires });
    });
  }

  async alarm() {
    await this.state.storage.deleteAll();
  }
}
