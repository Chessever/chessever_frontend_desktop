// Shared scores only for explicit two-player invitations. Solo games and
// public Share result links never contact the match service.
window.FriendMatch = (() => {
  const prefix = 'rankings-match:';
  const hour = 60 * 60 * 1000;
  const random = () => crypto.randomUUID().replaceAll('-', '');
  const recent = new Map();
  const expiryTimers = new Map();

  function forget(room) {
    clearTimeout(expiryTimers.get(room));
    expiryTimers.delete(room);
    recent.delete(room);
    try { localStorage.removeItem(prefix + room); } catch {}
    if (active?.room === room) {
      clearTimeout(timer);
      active.closed = 'expired';
      delete active.other;
      update('expired');
    }
    dispatchEvent(new Event('friendmatchend'));
  }
  function expireAt(match) {
    const {room, expires} = match;
    clearTimeout(expiryTimers.get(room));
    expiryTimers.set(room, setTimeout(() => forget(room), Math.max(0, expires - Date.now())));
  }

  // Private browsing may deny storage. The open tab can still compare scores.
  function remember(match) {
    if (match.expires <= Date.now() || match.closed === 'expired') return forget(match.room);
    recent.set(match.room, match);
    expireAt(match);
    try { localStorage.setItem(prefix + match.room, JSON.stringify(match)); } catch {}
  }
  function recall(room) {
    let match = recent.get(room);
    try { match = JSON.parse(localStorage.getItem(prefix + room)) ?? match; } catch {}
    if (!match) return null;
    if (match.expires > Date.now()) {
      if (!expiryTimers.has(room)) expireAt(match);
      return match;
    }
    forget(room);
    return null;
  }
  function latest() {
    const rooms = new Set(recent.keys());
    try {
      for (const key of Object.keys(localStorage)) {
        if (key.startsWith(prefix)) rooms.add(key.slice(prefix.length));
      }
    } catch {}
    let last;
    for (const room of rooms) {
      const match = recall(room);
      if (match?.result && (!last || match.finished > last.finished)) last = match;
    }
    return last;
  }

  async function send(body) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 7000);
    try {
      const response = await fetch('/rankings-history/match', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        credentials: 'omit', cache: 'no-store', keepalive: true,
        body: JSON.stringify(body), signal: controller.signal,
      });
      if (!response.ok) throw Object.assign(new Error('Match unavailable'), { status: response.status });
      return await response.json();
    } finally {
      clearTimeout(timeout);
    }
  }

  async function create(game, score) {
    const seat = random();
    const { room, expires } = await send({ game, seat, score });
    if (!/^[a-f0-9]{32}$/.test(room) || !Number.isFinite(expires)) throw new Error('Missing match');
    const match = { game, room, seat, expires, host: true, target: score };
    remember(match);
    return match;
  }

  function join(game, room, expires) {
    const old = recall(room);
    if (old) return old.game === game ? old : null;
    const match = { game, room, seat: random(), expires: Math.min(expires, Date.now() + hour) };
    remember(match);
    return match;
  }

  function preview({ game, room, seat }) {
    return send({ game, room, seat });
  }

  let active, timer, attempts, update;
  function stop() {
    clearTimeout(timer);
    active = update = null;
  }
  function watch(match, result, onChange) {
    stop();
    if (!match.result) {
      match.result = result;
      match.finished = Date.now();
      remember(match);
    }
    active = match;
    attempts = 0;
    update = onChange;
    if (match.expires <= Date.now()) return forget(match.room);
    if (match.closed) return update(match.closed);
    if (match.other != null) return update('complete', match.other);
    update('sending');
    check(match);
  }

  async function check(match) {
    if (active !== match || match.pending || match.other != null || match.closed) return;
    clearTimeout(timer);
    if (Date.now() >= match.expires) return forget(match.room);
    const { game, room, seat, result } = match;
    match.pending = true;
    let state;
    try {
      // A repeat of the exact same finish is a read, not another attempt.
      const { other, expires } = await send({ game, room, seat, score: result.score });
      if (!(other === null || Number.isSafeInteger(other)) || !Number.isFinite(expires)) throw new Error();
      match.expires = expires;
      match.other = other;
      state = other == null ? 'waiting' : 'complete';
    } catch (error) {
      state = error.status === 410 ? 'expired' : error.status === 409 ? 'full' : 'offline';
    } finally {
      delete match.pending;
    }
    if (state === 'expired' || match.closed === 'expired' || Date.now() >= match.expires) return forget(room);
    match.closed = state === 'full' ? state : undefined;
    remember(match);
    if (active !== match) return;
    update(state, match.other);
    if (match.closed || match.other != null || document.hidden) return;
    const delay = ++attempts < 20 ? 3000 : attempts < 60 ? 8000 : 30000;
    timer = setTimeout(() => check(match), state === 'offline' ? Math.max(8000, delay) : delay);
  }

  function resume() {
    if (document.hidden) clearTimeout(timer);
    else if (active && active.expires <= Date.now()) forget(active.room);
    else if (active) check(active);
  }
  document.addEventListener('visibilitychange', resume);
  addEventListener('online', resume);
  addEventListener('pageshow', resume);
  latest();
  return { create, join, latest, watch, stop, preview };
})();
