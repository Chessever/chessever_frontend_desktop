// The reader's ChessEver account, as the rest of chessever.com shows it: the
// sign-in lives in cookies that the app writes, and the Worker reads them
// (server/account.mjs). What is kept here is only for the first paint. The
// lists past move 10 are checked by the Worker every time.
import { escape as h, icon, fileMode } from './format.mjs';
import { $, $$, read, save, readJSON } from './ui.mjs';

const NAME = 'chessever-app-session';
// The app's own copy of the session in this browser.
const COPY = /^flutter\.sb-[a-z\d]+-auth-token$/;
export const me = { signedIn: false, premium: false, name: '', avatar: '', known: false };
const watchers = new Set();
export const onAccount = (fn) => watchers.add(fn);

const cookies = () =>
  document.cookie
    .split('; ')
    .filter((c) => c.startsWith(NAME))
    .sort()
    .join();
const cookie = () => cookies().match(new RegExp(`(?:^|,)${NAME}=(\\d)`))?.[1];
function copy() {
  try {
    const key = Object.keys(localStorage).find((k) => COPY.test(k));
    const session = key && JSON.parse(localStorage.getItem(key));
    return typeof session === 'string' && session ? { key, session } : null;
  } catch {
    return null;
  }
}
// Someone signed in on ChessEver in this browser, as far as it can tell. After a
// sign-out the cookie says 0.
const hasSession = () => (cookie() === undefined ? !!copy() : cookie() !== '0');

const initials = (name) => {
  const parts = name.trim().split(/\s+/);
  return (parts.length > 1 ? parts[0][0] + parts.at(-1)[0] : name.slice(0, 2)).toUpperCase();
};
// Nobody knows yet: the row and the offer keep their place, empty.
const waiting = () => !me.known && !me.signedIn && hasSession();
const face = () =>
  `<i class="avatar${me.premium ? ' member' : ''}"><b>${h(initials(me.name))}</b>${me.avatar ? `<img alt="" src="${h(me.avatar)}" referrerpolicy="no-referrer">` : ''}</i><span>${h(me.name)}</span>`;
let painted;
function paintAccount() {
  const wait = waiting();
  // The photo would blink when it is put there again.
  if (painted === (painted = JSON.stringify([me, wait]))) return;
  for (const row of $$('[data-account]')) {
    const text = me.signedIn ? 'Open my player profile' : 'Sign in';
    row.title = text;
    row.setAttribute('aria-label', text);
    row.classList.toggle('visitor', !me.signedIn);
    row.classList.toggle('asking', wait);
    row.innerHTML = me.signedIn ? face() : `${icon('log-in', 18)}<span>Sign in</span>`;
    // Without the photo the initials show.
    $('img', row)?.addEventListener('error', (e) => e.target.remove());
  }
  for (const row of $$('[data-premium]')) {
    const text = me.premium ? 'Premium' : 'Get Premium';
    row.classList.toggle('site-offer', !me.premium);
    row.classList.toggle('asking', wait);
    row.title = text;
    row.setAttribute('aria-label', text);
    $('span', row).textContent = text;
  }
}
// What this reader may see past move 10. While the answer is on its way nobody
// is shown a lock that may not be theirs.
export const access = () => (me.premium ? 'open' : waiting() ? 'asking' : 'locked');
function become(next) {
  const { signedIn = false, premium = false, name = '', avatar = '', id = '' } = next;
  Object.assign(me, { signedIn, premium, name, avatar, id, known: true });
  paintAccount();
  for (const fn of watchers) fn();
}

let asked = '';
let pending;
async function ask() {
  const seen = cookies();
  if (!hasSession()) {
    asked = seen;
    save('account', null);
    become({});
    return;
  }
  const own = cookie() === undefined ? copy() : null;
  const answer = await fetch('/openings/api/account', own ? { method: 'POST', body: own.session } : {});
  const data = await answer.json();
  if (data.session) {
    const held = copy();
    try {
      if (held) localStorage.setItem(held.key, JSON.stringify(JSON.stringify(data.session)));
    } catch {
      /* The cookie is what the app reads first. */
    }
  }
  if (!answer.ok) throw Error('Account lookup failed (' + answer.status + ')');
  asked = cookies();
  const { signedIn, id, name, avatar, premium } = data;
  const next = signedIn ? { signedIn, id, name, avatar, premium } : null;
  save('account', next);
  become(next || {});
}
// One question at a time, in this tab and in the others: a sign-in that is
// being renewed must not be renewed twice.
export function refreshAccount() {
  const run = () => ask().catch(() => become(me));
  return (pending ??= (navigator.locks ? navigator.locks.request('chess.openings.account', run) : run()).finally(
    () => (pending = null),
  ));
}
// A list that is Premium. The Worker says 401 when it does not know the reader
// (yet), so the sign-in is looked at once more before giving up.
export async function readMember(path, options) {
  try {
    return await readJSON(path, options);
  } catch (error) {
    if (error.status !== 401 && error.status !== 403) throw error;
    await refreshAccount();
    if (!me.premium || options?.signal?.aborted) throw error;
    return readJSON(path, options);
  }
}

export function startAccount() {
  if (fileMode) {
    me.known = true;
    paintAccount();
    return;
  }
  const last = hasSession() && read('account', null);
  const text = (value) => (typeof value === 'string' ? value : '');
  if (last?.signedIn) Object.assign(me, last, { name: text(last.name), avatar: text(last.avatar) });
  paintAccount();
  refreshAccount();
  // Signed in or out, or bought Premium, in another tab.
  const back = () => {
    if (document.visibilityState !== 'visible') return;
    if (cookies() !== asked || (me.signedIn && !me.premium)) refreshAccount();
  };
  document.addEventListener('visibilitychange', back);
  window.addEventListener('focus', back);
  window.addEventListener('pageshow', back);
  window.addEventListener('online', back);
}
