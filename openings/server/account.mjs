// The reader's ChessEver account on the opening pages.
//
// The app keeps its sign-in in cookies for chessever.com (lib/web/
// shared_auth_session.dart): `chessever-app-session` holds the number of parts,
// 0 after a sign-out, and the parts hold the session as gzip in base64url. The
// browser sends them here with every request, so the pages know the reader
// without a sign-in of their own. Whether an account has Premium is only ever
// decided by the same `entitlement` function that the app asks.
const NAME = 'chessever-app-session';
const SIZE = 3600;
const MOST = 8;
const YEAR = 400 * 24 * 60 * 60;
// A session is a few kB. Anything far larger is not one.
const LARGEST = 200000;
const HOSTS = new Set(['chessever.com', 'www.chessever.com']);
const ACCESS = /^[\w-]+\.[\w-]+\.[\w-]+$/;

const refused = (code, message) => Object.assign(Error(message), { code });

// The encoded session: null without the cookie, '' after a sign-out.
export function sessionCookie(header) {
  const jar = new Map();
  for (const pair of (header || '').split(';')) {
    const i = pair.indexOf('=');
    const name = pair.slice(0, i).trim();
    if (i > 0 && name.startsWith(NAME) && !jar.has(name)) jar.set(name, pair.slice(i + 1).trim());
  }
  const count = jar.get(NAME);
  if (!/^\d$/.test(count ?? '') || +count > MOST) return null;
  let text = '';
  for (let i = 0; i < +count; i++) {
    const part = jar.get(`${NAME}.${i}`);
    if (!part) return null;
    text += part;
  }
  return text;
}
async function unzip(bytes) {
  const reader = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip')).getReader();
  const decoder = new TextDecoder();
  let text = '';
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return text + decoder.decode();
    text += decoder.decode(value, { stream: true });
    if (text.length > LARGEST) {
      await reader.cancel();
      throw Error('Not a session');
    }
  }
}
function parseSession(text) {
  try {
    const session = JSON.parse(text);
    return ACCESS.test(session?.access_token) && session.user?.id ? session : null;
  } catch {
    return null;
  }
}
const fromBase64 = (text) =>
  Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), (c) => c.charCodeAt(0));
export async function readSession(encoded) {
  if (!encoded) return null;
  try {
    return parseSession(await unzip(fromBase64(encoded)));
  } catch {
    return null;
  }
}
// The cookies for a session, as the app writes them. Null when it is too large
// for them.
export async function sessionCookies(session, before, host) {
  const zipped = new Blob([JSON.stringify(session)]).stream().pipeThrough(new CompressionStream('gzip'));
  const bytes = new Uint8Array(await new Response(zipped).arrayBuffer());
  const text = btoa(Array.from(bytes, (b) => String.fromCharCode(b)).join(''))
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replace(/=+$/, '');
  const parts = text.match(new RegExp(`.{1,${SIZE}}`, 'g'));
  if (parts.length > MOST) return null;
  const scope = HOSTS.has(host) ? '; Domain=chessever.com; Path=/; Secure; SameSite=Lax' : '; Path=/; SameSite=Lax';
  const old = Math.ceil((before?.length || 0) / SIZE);
  return [
    ...parts.map((part, i) => `${NAME}.${i}=${part}; Max-Age=${YEAR}${scope}`),
    ...Array.from({ length: Math.max(old - parts.length, 0) }, (_, i) => `${NAME}.${parts.length + i}=; Max-Age=0${scope}`),
    `${NAME}=${parts.length}; Max-Age=${YEAR}${scope}`,
  ];
}

const expiry = (token) => {
  try {
    return JSON.parse(new TextDecoder().decode(fromBase64(token.split('.')[1]))).exp * 1000 || 0;
  } catch {
    return 0;
  }
};
const expired = (session) => expiry(session.access_token) - Date.now() < 15000;

// Who has Premium, by the whole token, so that a changed token is never known.
const members = new Map();
const KNOWN = 5 * 60000;
// Someone who has just bought Premium should not wait for it.
const KNOWN_FREE = 20000;
export async function hasPremium(token, { url, anon }, call = fetch) {
  const known = members.get(token);
  if (known?.until > Date.now()) return known.answer;
  if (members.size > 500) members.clear();
  const answer = (async () => {
    const response = await call(url.replace(/\/$/, '') + '/functions/v1/entitlement', {
      redirect: 'manual',
      headers: { Accept: 'application/json', apikey: anon, Authorization: 'Bearer ' + token },
      signal: AbortSignal.timeout(12000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw refused(response.status === 403 ? 401 : response.status, 'Membership lookup failed');
    }
    return (await response.json())?.is_premium === true;
  })();
  const entry = { answer, until: Date.now() + KNOWN };
  members.set(token, entry);
  try {
    if (!(await answer)) entry.until = Date.now() + KNOWN_FREE;
  } catch (error) {
    if (members.get(token) === entry) members.delete(token);
    throw error;
  }
  return answer;
}

// Throws unless the request comes from a member: 401 when the reader has to be
// recognized first (signed out, or the hour of the token is over), 403 without
// Premium.
export async function requirePremium(request, config, call) {
  const session = await readSession(sessionCookie(request.headers.get('Cookie')));
  if (!session || session.user.is_anonymous || expired(session)) throw refused(401, 'Not signed in');
  if (!(await hasPremium(session.access_token, config, call))) throw refused(403, 'Premium');
}

async function renew(session, { url, anon }, call) {
  const response = await call(url.replace(/\/$/, '') + '/auth/v1/token?grant_type=refresh_token', {
    method: 'POST',
    redirect: 'manual',
    headers: { 'Content-Type': 'application/json', apikey: anon, Authorization: 'Bearer ' + anon },
    body: JSON.stringify({ refresh_token: session.refresh_token }),
    signal: AbortSignal.timeout(12000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw refused(response.status < 500 && response.status !== 429 ? 401 : 503, 'Sign-in not renewed');
  }
  const next = parseSession(await response.text());
  if (!next?.refresh_token || next.user.id !== session.user.id) throw refused(503, 'Unexpected session');
  return next;
}
// The name on the reader's playing profile, which the app shows first.
async function playName(session, { url, anon }, call) {
  try {
    const query = new URLSearchParams({ select: 'display_name', user_id: 'eq.' + session.user.id, limit: '1' });
    const response = await call(url.replace(/\/$/, '') + '/rest/v1/user_play_profiles?' + query, {
      redirect: 'manual',
      headers: { Accept: 'application/json', apikey: anon, Authorization: 'Bearer ' + session.access_token },
      signal: AbortSignal.timeout(6000),
    });
    if (response.ok) return (await response.json())?.[0]?.display_name;
    await response.body?.cancel();
  } catch {
    /* The name of the account does as well. */
  }
}
const clean = (text) => (typeof text === 'string' ? text.trim().slice(0, 80) : '');
export const AVATARS = ['https://lh3.googleusercontent.com', 'https://oelbsuggrzyqwzmvidju.supabase.co'];
function avatar({ avatar_url, picture } = {}) {
  try {
    const url = new URL(avatar_url || picture);
    return AVATARS.includes(url.origin) ? url.href : '';
  } catch {
    return '';
  }
}

// GET answers for the cookies. A browser that has dropped them (Safari does so
// after a week) still holds the app's own copy of the session: the page posts
// it, and the cookies come back.
export async function account(request, url, config, call = fetch) {
  const headers = new Headers({
    'Cache-Control': 'private, no-store',
    'X-Robots-Tag': 'noindex',
    'X-Content-Type-Options': 'nosniff',
  });
  const reply = (body, status = 200) => Response.json(body, { status, headers });
  if (!['same-origin', null].includes(request.headers.get('Sec-Fetch-Site'))) return reply({ error: 'Not allowed' }, 403);
  const cookie = sessionCookie(request.headers.get('Cookie'));
  let session = await readSession(cookie);
  let own = false;
  if (request.method === 'POST' && cookie === null) {
    if (request.headers.get('Origin') !== url.origin) return reply({ error: 'Not allowed' }, 403);
    const text = await request.text();
    session = text.length > LARGEST ? null : parseSession(text);
    own = true;
  }
  if (!session || session.user.is_anonymous) return reply({ signedIn: false });
  let renewed = false;
  try {
    if (expired(session)) {
      session = await renew(session, config, call);
      renewed = true;
    }
    if (renewed || own)
      for (const line of (await sessionCookies(session, cookie, url.hostname)) || []) headers.append('Set-Cookie', line);
    const [premium, played] = await Promise.all([
      hasPremium(session.access_token, config, call),
      playName(session, config, call),
    ]);
    const { user_metadata: meta = {}, email } = session.user;
    return reply({
      signedIn: true,
      id: session.user.id,
      name:
        clean(played) || clean(meta.full_name) || clean(meta.name) || clean(email).split('@')[0] || 'ChessEver Player',
      avatar: avatar(meta),
      premium,
      // The app's own copy in this browser has to follow.
      ...(renewed ? { session } : {}),
    });
  } catch (error) {
    // The renewed cookies are in the headers of this answer too.
    if (error.code === 401) return reply({ signedIn: false, ended: true });
    return reply({ error: 'The account could not be read', ...(renewed ? { session } : {}) }, 503);
  }
}
