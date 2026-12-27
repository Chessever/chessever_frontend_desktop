// Frame timing for the Flutter web app in a real, visible Chrome window.
//
//   node scripts/perf/web_frames.mjs launch            start Chrome (own profile, port 9333)
//   node scripts/perf/web_frames.mjs run <file> [out]  run a scenario module
//   node scripts/perf/web_frames.mjs quit              close that Chrome
//
// A scenario module exports `default async (p) => {}` and uses the page
// helpers below. No dependencies: Node 22+ and Chrome only.
//
// What is recorded, per frame, on any build (release included):
//   build   the app's requestAnimationFrame callback: Dart build, layout,
//           paint and scene recording on the main thread
//   raster  from the end of that callback until the worker's bitmap is put on
//           screen (transferFromImageBitmap)
//   shown   the times of those bitmap swaps: what the eye gets
// `blank` measures an empty page the same way, to prove the window gets the
// screen's full rate before any number is believed.
import { spawn, execSync } from 'node:child_process';
import { existsSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import os from 'node:os';

const PORT = Number(process.env.PERF_PORT ?? 9333);
const PROFILE = process.env.PERF_PROFILE ?? `${os.homedir()}/.cache/chessever-smooth/chrome`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const HOOK = `(() => {
  if (window.__pf) return;
  const pf = window.__pf = { on: false, cb: [], shown: [], long: [], tick: [], platform: 0 };
  const raf = window.requestAnimationFrame.bind(window);
  window.requestAnimationFrame = (f) => { const q = performance.now(); return raf((t) => {
    if (!pf.on) return f(t);
    const a = performance.now();
    try { return f(t); } finally { pf.cb.push([t, a, performance.now(), q]); }
  }); };
  const proto = window.ImageBitmapRenderingContext?.prototype;
  if (proto) {
    const swap = proto.transferFromImageBitmap;
    proto.transferFromImageBitmap = function (b) {
      if (pf.on && b) pf.shown.push([performance.now(), b.width, b.height]);
      return swap.call(this, b);
    };
  }
  try { new PerformanceObserver((l) => { if (pf.on) for (const e of l.getEntries()) pf.long.push([e.startTime, e.duration]); }).observe({ entryTypes: ['longtask'] }); } catch (_) {}
  pf.start = () => {
    pf.cb = []; pf.shown = []; pf.long = []; pf.tick = []; pf.on = true; pf.t0 = performance.now();
    if (pf.ticker) { const loop = (t) => { if (!pf.on) return; pf.tick.push(t); raf(loop); }; raf(loop); }
  };
  pf.stop = () => { pf.on = false; return JSON.stringify({ cb: pf.cb, shown: pf.shown, long: pf.long, tick: pf.tick, ms: performance.now() - pf.t0, canvases: document.querySelectorAll('flt-canvas-container').length }); };
})();`;

// Runs in every worker before its own code. Times the calls in which the
// drawing worker waits for the GPU process: shader compiles above all, which
// no main-thread profile shows.
const WORKER_HOOK = `(() => {
  const P = self.WebGL2RenderingContext?.prototype; if (!P || self.__gl) return;
  const log = self.__gl = []; const src = new WeakMap(); const parts = new WeakMap();
  const now = () => performance.timeOrigin + performance.now();
  const wrap = (name, note) => { const f = P[name]; P[name] = function (...a) { const t = now(); const r = f.apply(this, a); const d = now() - t; note(a, d, t); return r; }; };
  wrap('shaderSource', (a) => src.set(a[0], a[1]));
  wrap('attachShader', (a) => { const l = parts.get(a[0]) ?? []; l.push(src.get(a[1])); parts.set(a[0], l); });
  wrap('getShaderParameter', (a, d, t) => log.push({ k: 'shader', t, d }));
  wrap('getProgramParameter', (a, d, t) => { if (a[1] === 0x8B82) log.push({ k: 'link', t, d, src: parts.get(a[0]) }); });
  for (const n of ['readPixels', 'finish', 'clientWaitSync', 'getError', 'checkFramebufferStatus']) wrap(n, (a, d, t) => { if (d > 2) log.push({ k: n, t, d }); });
  for (const n of ['texImage2D', 'texSubImage2D', 'generateMipmap', 'bufferData']) wrap(n, (a, d, t) => { if (d > 2) log.push({ k: n, t, d, size: a.length > 6 ? [a[3], a[4], a[5]] : null }); });
})();`;

export function pct(sorted, p) {
  if (!sorted.length) return null;
  return sorted[Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1))];
}
const r1 = (x) => (x == null ? null : Math.round(x * 10) / 10);
const stats = (xs) => {
  const s = [...xs].sort((a, b) => a - b);
  return { p50: r1(pct(s, 50)), p95: r1(pct(s, 95)), p99: r1(pct(s, 99)), max: r1(s.at(-1)) };
};

// One line per scenario. `motion` limits the gaps to the time things moved.
export function summarize(name, raw, budget = 1000 / 120) {
  // Several canvases of one frame are swapped in the same task.
  const shown = [];
  let layers = 0;
  for (const [t] of raw.shown) {
    if (shown.length && t - shown.at(-1) < 1) continue;
    shown.push(t);
  }
  layers = shown.length ? raw.shown.length / shown.length : 0;
  // Callbacks of one browser frame share its timestamp.
  const frames = new Map();
  for (const [t, a, b, q] of raw.cb) {
    const f = frames.get(t) ?? { build: 0, end: 0, asked: q };
    f.build += b - a; f.end = b; f.asked = Math.min(f.asked, q);
    frames.set(t, f);
  }
  const built = [...frames.values()].filter((f) => f.build > 0.15);
  // A pause in which the app asked for no frame is rest, not a missed frame:
  // such a gap starts when the next frame was asked for.
  const raster = [], gaps = [];
  let before = 0, rests = 0;
  shown.forEach((t, i) => {
    const mine = built.filter((f) => f.end <= t && f.end > before);
    // One frame is drawn at a time and only the newest waiting one is kept, so
    // the worker's time for this bitmap starts at the previous swap or at the
    // oldest build since, whichever is later.
    if (mine.length) raster.push(t - Math.max(mine[0].end, i ? shown[i - 1] : 0));
    if (i) {
      const asked = mine.length ? mine[0].asked : shown[i - 1];
      if (asked - shown[i - 1] > budget) { rests++; gaps.push(t - asked); } else gaps.push(t - shown[i - 1]);
    }
    before = mine.length ? mine.at(-1).end : before;
  });
  const moving = gaps.reduce((a, b) => a + b, 0);
  const missed = gaps.reduce((a, g) => a + Math.max(0, Math.round(g / budget) - 1), 0);
  return {
    name,
    seconds: r1(raw.ms / 1000),
    shown: shown.length,
    fps: r1(moving ? (gaps.length * 1000) / moving : 0),
    gap: stats(gaps),
    missedPct: r1((100 * missed) / Math.max(1, missed + gaps.length)),
    over50: gaps.filter((g) => g > 50).length,
    build: stats(built.map((f) => f.build)),
    raster: stats(raster),
    longTasks: raw.long.length,
    longest: r1(Math.max(0, ...raw.long.map((l) => l[1]))),
    layers: r1(layers), rests,
    callbacks: raw.cb.length,
  };
}

export function machine() {
  const sh = (c) => { try { return execSync(c, { encoding: 'utf8' }).trim(); } catch { return ''; } };
  return {
    at: new Date().toISOString(),
    load: os.loadavg().map((x) => Math.round(x * 10) / 10),
    power: sh('pmset -g batt | head -1').replace(/.*'(.*)'.*/, '$1'),
    // Chromium's Energy Saver caps every page near 30 frames a second at 20%
    // or less on battery, so a number without the charge says little.
    charge: Number(sh('pmset -g batt').match(/(\d+)%/)?.[1] ?? NaN),
  };
}

class Page {
  constructor(ws) { this.ws = ws; this.id = 0; this.wait = new Map(); this.on = new Map(); }
  static async open(url = 'about:blank') {
    const list = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json();
    let target = list.find((t) => t.type === 'page');
    if (!target) target = await (await fetch(`http://127.0.0.1:${PORT}/json/new?${url}`, { method: 'PUT' })).json();
    const ws = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no; });
    const p = new Page(ws);
    p.targetId = target.id;
    ws.onmessage = (m) => {
      const d = JSON.parse(m.data);
      if (d.method === 'Target.attachedToTarget') { p.worker(d.params); return; }
      if (d.id) { const w = p.wait.get(d.id); p.wait.delete(d.id); d.error ? w.no(new Error(d.error.message)) : w.ok(d.result); }
      else p.on.get(d.method)?.(d.params);
    };
    await p.send('Page.enable');
    await p.send('Runtime.enable');
    await p.send('Page.addScriptToEvaluateOnNewDocument', { source: HOOK });
    // Test traffic stays out of analytics.
    await p.send('Network.enable');
    await p.send('Network.setBlockedURLs', { urls: ['*googletagmanager.com*', '*google-analytics.com*'] });
    if (process.env.PERF_WEB) await p.serve(process.env.PERF_WEB);
    if (process.env.PERF_GL) await p.send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
    return p;
  }
  send(method, params = {}, sessionId) {
    return new Promise((ok, no) => { const id = ++this.id; this.wait.set(id, { ok, no }); this.ws.send(JSON.stringify({ id, method, params, sessionId })); });
  }
  async worker({ sessionId, targetInfo }) {
    try {
      if (targetInfo.type === 'worker') { (this.workers ??= []).push(sessionId); await this.send('Runtime.evaluate', { expression: WORKER_HOOK }, sessionId); }
    } finally { this.send('Runtime.runIfWaitingForDebugger', {}, sessionId).catch(() => {}); }
  }
  // Shader compiles and other waits on the GPU process since the last call.
  async gl() {
    const all = [];
    for (const s of this.workers ?? []) {
      const r = await this.send('Runtime.evaluate', { expression: 'JSON.stringify((self.__gl ?? []).splice(0))', returnByValue: true }, s).catch(() => null);
      if (r?.result?.value) all.push(...JSON.parse(r.result.value));
    }
    return all;
  }
  async serve(dir) {
    const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml' };
    this.on.set('Fetch.requestPaused', (e) => {
      const url = new URL(e.request.url);
      let file = path.join(dir, decodeURIComponent(url.pathname));
      if (e.resourceType === 'Document' && url.pathname !== '/version.json') file = path.join(dir, 'index.html');
      if (/^\/(api|_|cdn-cgi)/.test(url.pathname) || !existsSync(file) || !statSync(file).isFile()) {
        this.send('Fetch.continueRequest', { requestId: e.requestId }).catch(() => {});
        return;
      }
      this.send('Fetch.fulfillRequest', {
        requestId: e.requestId, responseCode: 200, body: readFileSync(file).toString('base64'),
        responseHeaders: [
          { name: 'Content-Type', value: types[path.extname(file)] ?? 'application/octet-stream' },
          { name: 'Document-Isolation-Policy', value: 'isolate-and-credentialless' },
          { name: 'Cross-Origin-Resource-Policy', value: 'same-origin' },
          { name: 'Cache-Control', value: 'no-store' },
        ],
      }).catch(() => {});
    });
    await this.send('Fetch.enable', { patterns: [{ urlPattern: 'https://chessever.com/*' }] });
  }
  async eval(expression) {
    const r = await this.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
    return r.result.value;
  }
  sleep(ms) { return sleep(ms); }
  async goto(url, settle = 8000) { await this.send('Page.navigate', { url }); await sleep(settle); }
  async shot(file) {
    const { data } = await this.send('Page.captureScreenshot', { format: 'jpeg', quality: 60 });
    writeFileSync(file, Buffer.from(data, 'base64'));
  }
  move(x, y) { return this.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y }); }
  async click(x, y) {
    await this.move(x, y);
    await sleep(60);
    for (const type of ['mousePressed', 'mouseReleased']) await this.send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
  }
  // Trackpad-like: small deltas at the screen's rate, sent from inside the
  // page so that the DevTools connection adds no jitter.
  scroll(x, y, { ms = 3000, speed = 1800 } = {}) {
    return this.eval(`new Promise((done) => {
      const view = document.querySelector('flutter-view') ?? document.body;
      const t0 = performance.now(); let last = t0;
      const timer = setInterval(() => {
        const now = performance.now(); const dy = ${speed} * (now - last) / 1000; last = now;
        view.dispatchEvent(new WheelEvent('wheel', { deltaY: dy, clientX: ${x}, clientY: ${y}, bubbles: true, cancelable: true }));
        if (now - t0 > ${ms}) { clearInterval(timer); done(); }
      }, 8);
    })`);
  }
  // Mouse wheel: 120 px notches, 12 a second.
  notches(x, y, { count = 24, every = 80, dy = 120 } = {}) {
    return this.eval(`new Promise((done) => {
      const view = document.querySelector('flutter-view') ?? document.body; let n = 0;
      const timer = setInterval(() => {
        view.dispatchEvent(new WheelEvent('wheel', { deltaY: ${dy}, clientX: ${x}, clientY: ${y}, bubbles: true, cancelable: true }));
        if (++n >= ${count}) { clearInterval(timer); done(); }
      }, ${every});
    })`);
  }
  async sweep(points, { ms = 3000 } = {}) {
    const t0 = Date.now(); let i = 0;
    while (Date.now() - t0 < ms) {
      const f = ((Date.now() - t0) / ms) * (points.length - 1);
      const k = Math.min(points.length - 2, Math.floor(f)); const u = f - k;
      await this.move(points[k][0] + (points[k + 1][0] - points[k][0]) * u, points[k][1] + (points[k + 1][1] - points[k][1]) * u);
      i++; await sleep(6);
    }
    return i;
  }
  async measure(name, action, { after = 300 } = {}) {
    await this.eval('__pf.start()');
    await action();
    await sleep(after);
    const raw = JSON.parse(await this.eval('__pf.stop()'));
    const s = { ...summarize(name, raw), ...machine() };
    if (process.env.PERF_GL) {
      const gl = await this.gl();
      const links = gl.filter((e) => e.k === 'link');
      s.shaders = { compiled: links.length, waitedMs: r1(gl.filter((e) => e.k === 'link' || e.k === 'shader').reduce((a, e) => a + e.d, 0)), worstMs: r1(Math.max(0, ...links.map((e) => e.d))) };
      s.gpuWaits = gl.filter((e) => e.k !== 'link' && e.k !== 'shader').map((e) => [e.k, r1(e.d), e.size]);
      (this.shaderLog ??= []).push(...links.map((e) => ({ name, d: e.d, src: e.src })));
    }
    (this.results ??= []).push(s);
    (this.raws ??= {})[name] = raw;
    print(s);
    return s;
  }
  // Chrome trace of an action, saved for Perfetto.
  async trace(file, categories, action) {
    const chunks = [];
    this.on.set('Tracing.dataCollected', (e) => chunks.push(...e.value));
    const done = new Promise((ok) => this.on.set('Tracing.tracingComplete', ok));
    await this.send('Tracing.start', { categories, transferMode: 'ReportEvents', options: 'record-as-much-as-possible' });
    await action();
    await this.send('Tracing.end');
    await done;
    writeFileSync(file, JSON.stringify({ traceEvents: chunks }));
    return chunks;
  }
  // CPU profile of the main thread: self time by function.
  async cpu(action, top = 40) {
    await this.send('Profiler.enable');
    await this.send('Profiler.setSamplingInterval', { interval: 200 });
    await this.send('Profiler.start');
    await action();
    const { profile } = await this.send('Profiler.stop');
    this.lastProfile = profile;
    return profile;
  }
}

function print(s) {
  const c = (o) => `${o.p50}/${o.p95}/${o.p99}/${o.max}`;
  console.log(`${s.name.padEnd(26)} fps ${String(s.fps).padStart(5)} shown ${String(s.shown).padStart(4)} gap ${c(s.gap).padEnd(24)} missed ${String(s.missedPct).padStart(4)}% >50ms ${s.over50} | build ${c(s.build).padEnd(22)} raster ${c(s.raster).padEnd(22)} long ${s.longTasks} (${s.longest}) layers ${s.layers} rests ${s.rests} | load ${s.load[0]} ${s.power} ${s.charge}%${s.shaders ? ` | shaders ${s.shaders.compiled}, waited ${s.shaders.waitedMs} ms, worst ${s.shaders.worstMs}` : ''}${s.gpuWaits?.length ? ` waits ${JSON.stringify(s.gpuWaits.slice(0, 6))}` : ''}`);
}

async function main() {
  const [cmd, file, out] = process.argv.slice(2);
  if (cmd === 'launch') {
    const [w, h] = (process.env.PERF_SIZE ?? '1728,1080').split(',');
    spawn('open', ['-g', '-n', '-a', process.env.PERF_APP ?? 'Google Chrome', '--args', `--remote-debugging-port=${PORT}`, `--user-data-dir=${PROFILE}`,
      `--window-size=${w},${h}`, '--window-position=0,0', '--no-first-run', '--no-default-browser-check', '--disable-sync', '--mute-audio',
      '--disable-backgrounding-occluded-windows', '--disable-renderer-backgrounding', '--disable-background-timer-throttling',
      '--autoplay-policy=no-user-gesture-required', 'about:blank'], { stdio: 'ignore' });
    for (let i = 0; i < 60; i++) { try { console.log(await (await fetch(`http://127.0.0.1:${PORT}/json/version`)).text()); return; } catch { await sleep(500); } }
    throw new Error('Chrome did not start');
  }
  if (cmd === 'quit') {
    const v = await (await fetch(`http://127.0.0.1:${PORT}/json/version`)).json();
    const ws = new WebSocket(v.webSocketDebuggerUrl);
    await new Promise((ok) => { ws.onopen = ok; });
    ws.send(JSON.stringify({ id: 1, method: 'Browser.close' }));
    await sleep(500);
    return;
  }
  if (cmd !== 'run') throw new Error('launch | run <scenario.mjs> [out.json] | quit');
  const p = await Page.open();
  const scenario = await import(pathToFileURL(file).href);
  try { await scenario.default(p); } finally {
    if (out && p.results) writeFileSync(out, JSON.stringify(p.results, null, 1));
    if (process.env.PERF_GL && p.shaderLog) writeFileSync(process.env.PERF_GL, JSON.stringify(p.shaderLog));
    if (process.env.PERF_RAW && p.raws) writeFileSync(process.env.PERF_RAW, JSON.stringify(p.raws));
    p.ws.close();
  }
}
await main();
