// Records the shaders the web app draws with into web/shader-prep/list.json.
// Needed after a Flutter upgrade; docs/agents/web.md. Takes about 3 minutes on a Mac:
//
//   node scripts/perf/web_frames.mjs launch
//   node scripts/shader_list.mjs            (or: ... <address of another copy of the site>)
//   node scripts/perf/web_frames.mjs quit
//
// Shaders are added to the list while the engine stays the same, and replace
// it once the site runs a new one.
import { readFileSync, writeFileSync } from 'node:fs';
import { worker as watch } from './perf/pauses/hooks.mjs';

const site = process.argv[2] ?? 'https://chessever.com';
const port = Number(process.env.PERF_PORT ?? 9333);
const file = new URL('../web/shader-prep/list.json', import.meta.url);
const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));

const targets = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
const socket = new WebSocket(targets.find((t) => t.type === 'page').webSocketDebuggerUrl);
await new Promise((ok) => { socket.onopen = ok; });
let last = 0;
let workers = [];
const waiting = new Map();
const send = (method, params = {}, sessionId) => new Promise((ok, no) => {
  waiting.set(++last, { ok, no });
  socket.send(JSON.stringify({ id: last, method, params, sessionId }));
});
socket.onmessage = ({ data }) => {
  const message = JSON.parse(data);
  if (message.method === 'Target.attachedToTarget') {
    const { sessionId, targetInfo } = message.params;
    if (targetInfo.type === 'worker') {
      workers.push(sessionId);
      send('Runtime.evaluate', { expression: watch('') }, sessionId).catch(() => {});
    }
    send('Runtime.runIfWaitingForDebugger', {}, sessionId).catch(() => {});
    return;
  }
  const call = waiting.get(message.id);
  waiting.delete(message.id);
  if (message.error) call?.no(new Error(message.error.message)); else call?.ok(message.result);
};
const run = async (expression, sessionId) =>
  (await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }, sessionId)).result.value;

const recorded = new Map();
let extensions = [];
async function collect(label) {
  const before = recorded.size;
  for (const worker of workers) {
    const text = await run('JSON.stringify((self.__pz ?? []).splice(0).filter((e) => e.k === "recipe"))', worker).catch(() => null);
    for (const entry of JSON.parse(text ?? '[]')) {
      // The renderer names its inputs in order; anything else would need more than list.json holds.
      if (entry.calls.some(([call, at], i) => call !== 'bindAttribLocation' || at !== i)) throw new Error('Unknown program set-up: ' + JSON.stringify(entry.calls));
      const program = { sources: entry.src, attributes: entry.calls.map((c) => c[2]) };
      recorded.set(JSON.stringify(program), program);
      extensions = entry.ext;
    }
  }
  console.log(`${label.padEnd(28)} +${recorded.size - before} (${recorded.size})`);
}
const wheel = (dy) => run(`new Promise((done) => { let n = 0; const view = document.querySelector('flutter-view'); const t = setInterval(() => {
  view.dispatchEvent(new WheelEvent('wheel', { deltaY: ${dy}, clientX: innerWidth / 2, clientY: innerHeight / 2, bubbles: true, cancelable: true })); if (++n > 90) { clearInterval(t); done(); } }, 16); })`);
const mouse = (type, x, y) => send('Input.dispatchMouseEvent', { type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: 1 });
async function click(x, y) { await mouse('mouseMoved', x, y); await sleep(150); await mouse('mousePressed', x, y); await mouse('mouseReleased', x, y); }
async function open(path) {
  workers = [];
  await send('Page.navigate', { url: site + path });
  await sleep(7000);
}

await send('Page.enable');
await send('Runtime.enable');
await send('Network.enable');
// Recording visits stay out of analytics.
await send('Network.setBlockedURLs', { urls: ['*googletagmanager.com*', '*google-analytics.com*'] });
await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
let event = '/events';
let board = '/board';
// The first pass finds the event and board addresses. The others add what a light page,
// an external 1x screen and a narrow window draw differently.
for (const [name, width, height, scale, scheme, pages] of [
  ['wide dark', 1728, 940, 2, 'dark', ['/home', '/events', 'event', 'board', '/rankings', '/watch/creators', '/library', '/settings']],
  ['wide light', 1728, 940, 2, 'light', ['/home', '/rankings']],
  ['1x screen', 1728, 940, 1, 'dark', ['/home', '/events', 'event', 'board']],
  ['narrow window', 500, 844, 2, 'dark', ['/home', 'event']],
]) {
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile: false });
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: scheme }] });
  for (const page of pages) {
    await open(page === 'event' ? event : page === 'board' ? board : page);
    await wheel(30); await wheel(-60);
    // Hover states, menus and tooltips along the page.
    for (let i = 0; i < 12; i++) { await mouse('mouseMoved', width * (0.1 + 0.07 * i), height * (0.12 + 0.06 * i)); await sleep(90); }
    if (name === 'wide dark' && page === '/events') { await click(700, 340); await sleep(6000); event = await run('location.pathname'); }
    if (name === 'wide dark' && page === 'event') {
      // The first board sits lower on a page with few games.
      for (const y of [600, 440]) {
        await click(980, y);
        await sleep(6000);
        board = await run('location.pathname + location.search');
        if (board !== event) break;
      }
    }
    if (name === 'wide dark' && page === 'board') for (let i = 0; i < 6; i++) { for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: 'ArrowLeft', code: 'ArrowLeft', windowsVirtualKeyCode: 37 }); await sleep(250); }
    await collect(`${name} ${page}`);
  }
}
const engineRevision = await run('_flutter.buildConfig.engineRevision');
socket.close();

const old = JSON.parse(readFileSync(file, 'utf8'));
const shaders = [];
const programs = [];
const seen = new Set();
const add = ({ sources, attributes }) => {
  const key = JSON.stringify([sources, attributes]);
  if (seen.has(key)) return;
  seen.add(key);
  programs.push({ shaders: sources.map((source) => {
    if (!shaders.includes(source)) shaders.push(source);
    return shaders.indexOf(source);
  }), attributes });
};
if (old.engineRevision === engineRevision) for (const p of old.programs) add({ sources: p.shaders.map((i) => old.shaders[i]), attributes: p.attributes });
for (const program of recorded.values()) add(program);
writeFileSync(file, JSON.stringify({ engineRevision, extensions, programs, shaders }, null, 0) + '\n');
console.log(`${programs.length} programs for engine ${engineRevision} (${old.programs.length} before)`);
