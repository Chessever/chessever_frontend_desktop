// Four paths through a web build in a Chrome without a window, with live data.
// Run it once before a release, never on a push.
//
//   node --env-file=<file with E2E_EMAIL and E2E_PASSWORD> scripts/e2e.mjs <web build folder>
//
// The folder is the `web-build` artifact of a "Web deploy" run, or the output of
// scripts/build_web.sh. Needs Node 22 and Chrome, nothing else. It buys and
// writes nothing: only reads leave the browser (see `allowed`). Prices are not
// checked, because they come from the website, which a local build cannot reach.
//
// The app signs in with Google or Apple only, so the test account's session is
// put where the app keeps it. What is checked is that the app takes it up.
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import os from 'node:os';
import path from 'node:path';

const LIMIT = 30_000; // ms for one path
const build = path.resolve(process.argv[2] ?? '');
if (!existsSync(path.join(build, 'flutter_bootstrap.js'))) throw new Error('usage: scripts/e2e.mjs <web build folder>');
const { E2E_EMAIL: email, E2E_PASSWORD: password } = process.env;
if (!email || !password) throw new Error('E2E_EMAIL and E2E_PASSWORD are not set');
const chrome = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
// Public values that ship in the app.
const env = Object.fromEntries([...readFileSync(new URL('../.env.example', import.meta.url), 'utf8')
  .matchAll(/^(\w+)=(.+)$/gm)].map((m) => [m[1], m[2].trim()]));
const api = env.SUPABASE_URL, key = env.SUPABASE_ANON_KEY;
const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));

const supabase = async (where, options = {}, token = key) => {
  const response = await fetch(api + where, { ...options, signal: AbortSignal.timeout(20_000),
    headers: { apikey: key, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' } });
  if (!response.ok) throw new Error(`${where.split('?')[0]} answered ${response.status}`);
  return response.status === 204 ? null : response.json();
};

function allowed(method, url) {
  if (/stripe\.com$|google-analytics|googletagmanager|sentry\.io$/.test(url.hostname)) return false;
  if (['GET', 'HEAD', 'OPTIONS'].includes(method)) return true;
  return method === 'POST' && (url.pathname.includes('/gamebase-proxy/')
    || /^\/rest\/v1\/rpc\/((get|search|list|read|find|count)_|\w+_summary$)/.test(url.pathname));
}

const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.wasm': 'application/wasm', '.json': 'application/json', '.css': 'text/css', '.svg': 'image/svg+xml' };
const server = createServer((request, response) => {
  const name = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
  let file = path.join(build, name);
  if (!path.extname(name)) file = path.join(build, 'index.html');
  if (!file.startsWith(build) || !existsSync(file) || !statSync(file).isFile()) return response.writeHead(404).end();
  response.writeHead(200, { 'Content-Type': types[path.extname(file)] ?? 'application/octet-stream',
    'Document-Isolation-Policy': 'isolate-and-credentialless' }).end(readFileSync(file));
});

class Browser {
  static async connect(address) {
    const browser = new Browser();
    browser.socket = new WebSocket(address);
    browser.calls = new Map();
    browser.sessions = new Map();
    browser.next = 0;
    browser.socket.onmessage = ({ data }) => {
      const message = JSON.parse(data);
      const call = browser.calls.get(message.id);
      if (!call) return browser.sessions.get(message.sessionId)?.(message);
      browser.calls.delete(message.id);
      message.error ? call.no(new Error(message.error.message)) : call.ok(message.result);
    };
    await new Promise((ok, no) => { browser.socket.onopen = ok; browser.socket.onerror = no; });
    return browser;
  }

  send(method, params = {}, sessionId) {
    return new Promise((ok, no) => {
      this.calls.set(++this.next, { ok, no });
      this.socket.send(JSON.stringify({ id: this.next, method, params, sessionId }));
    });
  }

  // A tab with its own storage. `stored` is written to localStorage first.
  async page(url, stored = {}) {
    const { browserContextId } = await this.send('Target.createBrowserContext');
    const { targetId } = await this.send('Target.createTarget', { url: 'about:blank', browserContextId, width: 1440, height: 900 });
    const { sessionId } = await this.send('Target.attachToTarget', { targetId, flatten: true });
    const send = (method, params) => this.send(method, params, sessionId);
    const trouble = new Set();
    this.sessions.set(sessionId, ({ method, params }) => {
      if (method === 'Runtime.exceptionThrown') trouble.add(params.exceptionDetails.exception?.description ?? params.exceptionDetails.text);
      if (method === 'Network.responseReceived' && params.response.status >= 400) trouble.add(`${params.response.status} ${params.response.url.split('?')[0]}`);
      if (method !== 'Fetch.requestPaused') return;
      const pass = allowed(params.request.method, new URL(params.request.url));
      if (!pass) trouble.add(`refused ${params.request.method} ${params.request.url.split('?')[0]}`);
      send(pass ? 'Fetch.continueRequest' : 'Fetch.failRequest',
        { requestId: params.requestId, ...(pass ? {} : { errorReason: 'BlockedByClient' }) }).catch(() => {});
    });
    await send('Fetch.enable', { patterns: [{ urlPattern: 'https://*' }] });
    await Promise.all(['Page.enable', 'Network.enable', 'Runtime.enable'].map((name) => send(name)));
    await send('Page.addScriptToEvaluateOnNewDocument', {
      source: `for (const [k, v] of Object.entries(${JSON.stringify(stored)})) localStorage.setItem(k, v);` });
    await send('Page.navigate', { url });
    // Without it only the newest tab draws, and a tab that does not draw has no text.
    await send('Emulation.setFocusEmulationEnabled', { enabled: true });
    return {
      trouble,
      // Everything the app says to a screen reader, which is all its text.
      text: async () => (await send('Runtime.evaluate', { returnByValue: true, expression: `(() => {
        document.querySelector('flt-semantics-placeholder')?.click();
        return [...document.querySelectorAll('flt-semantics, flt-semantics *')]
          .map((e) => (e.getAttribute('aria-label') ?? '') + ' ' + [...e.childNodes].filter((n) => n.nodeType === 3).map((n) => n.data).join(' '))
          .join('\\n').replace(/[ \\t]+/g, ' ').trim();
      })()` })).result.value ?? '',
      picture: async (file) => writeFileSync(file, Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64')),
    };
  }
}

const folder = mkdtempSync(path.join(os.tmpdir(), 'chessever-e2e-'));
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const site = `http://localhost:${server.address().port}`;
const browserProcess = spawn(chrome, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${folder}/profile`,
  '--no-first-run', '--no-default-browser-check', '--disable-sync', '--mute-audio', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
let session, failed = 0;
try {
  const address = await new Promise((ok, no) => {
    let output = '';
    browserProcess.stderr.on('data', (data) => { const m = (output += data).match(/ws:\/\/\S+/); if (m) ok(m[0]); });
    browserProcess.on('exit', () => no(new Error(`Chrome did not start: ${output}`)));
  });
  const browser = await Browser.connect(address);
  session = await supabase('/auth/v1/token?grant_type=password', { method: 'POST', body: JSON.stringify({ email, password }) });
  const games = await supabase('/rest/v1/games?select=id,status,players&last_move=not.is.null&status=eq.*&order=last_move_time.desc.nullslast&limit=1');
  const game = games[0];
  const surnames = (game?.players ?? []).map((p) => p.name.split(',')[0]);
  const stored = { [`flutter.sb-${new URL(api).hostname.split('.')[0]}-auth-token`]: JSON.stringify(JSON.stringify(session)) };

  const paths = {
    'the site opens': ['/', {}, (text) => /Events/.test(text) && /Sign in/i.test(text)],
    'a signed-in account is taken up': ['/settings', stored, (text) => text.includes(email)],
    'a live game opens': [`/games/${game?.id}`, {}, (text) => surnames.length === 2 && surnames.every((name) => text.includes(name))],
    'the Premium page shows its plans': ['/premium', {}, (text) => ['Annual', 'Monthly', 'Lifetime', 'Get Annual'].every((word) => text.includes(word))],
  };
  await Promise.all(Object.entries(paths).map(async ([name, [where, storage, done]], index) => {
    const begun = Date.now();
    const page = await browser.page(site + where, storage);
    let text = '';
    while (!done(text) && Date.now() - begun < LIMIT) {
      await sleep(500);
      text = await page.text();
    }
    const good = done(text);
    console.log(`${good ? 'PASS' : 'FAIL'} ${name}, ${Math.round((Date.now() - begun) / 1000)} s`);
    const picture = path.join(os.tmpdir(), `chessever-e2e-${index + 1}.png`);
    await page.picture(picture);
    if (good) return;
    failed++;
    console.log(`  ${picture}\n  ${text.slice(0, 600).replaceAll(email, '<account>').replace(/\n+/g, ' | ')}\n  ${[...page.trouble].slice(0, 12).join('\n  ').slice(0, 1500)}`);
  }));
} finally {
  if (session) await supabase('/auth/v1/logout?scope=local', { method: 'POST' }, session.access_token).catch(() => {});
  const gone = new Promise((ok) => browserProcess.once('exit', ok));
  browserProcess.kill();
  await Promise.race([gone, sleep(5000)]);
  rmSync(folder, { recursive: true, force: true, maxRetries: 5 });
  server.close();
}
process.exit(failed ? 1 : 0);
