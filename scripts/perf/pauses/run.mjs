// Finds what makes the web app pause. Start Chrome with web_frames.mjs launch, then, in a scratch folder:
//   node run.mjs <tag> <url> [home|tour|boot]
// SALT=1 makes every shader one no store has seen (a first visit); WARM=<list.json> compiles that list in a worker of its own.
// Then: python3 sum.py 40 <tag>.json, and python3 mklist.py <list.json> <tag>.json ... to collect the shaders.
import { spawn, execSync } from 'node:child_process'; import { writeFileSync } from 'node:fs'; import * as H from './hooks.mjs';
const [tag, url, steps='home'] = process.argv.slice(2); const PORT = 9333; const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const salt = process.env.SALT ? (Math.random() * 9e5 + 1e5).toFixed(3) : '';
const src = (await import('node:fs')).readFileSync(new URL('../web_frames.mjs', import.meta.url), 'utf8');
const HOOK = eval('`' + src.split('const HOOK = `')[1].split('})();`;')[0] + '})();`');
const list = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json(); const target = list.find((t) => t.type === 'page');
const ws = new WebSocket(target.webSocketDebuggerUrl); await new Promise((ok) => (ws.onopen = ok));
let id = 0; const wait = new Map(), workers = [], chunks = []; let traced;
const send = (method, params = {}, sessionId) => new Promise((ok, no) => { const i = ++id; wait.set(i, { ok, no }); ws.send(JSON.stringify({ id: i, method, params, sessionId })); });
ws.onmessage = async (m) => { const d = JSON.parse(m.data);
  if (d.method === 'Target.attachedToTarget') { const s = d.params.sessionId; if (d.params.targetInfo.type === 'worker') { workers.push(s); send('Runtime.evaluate', { expression: H.worker(salt) }, s).catch(() => {}); } send('Runtime.runIfWaitingForDebugger', {}, s).catch(() => {}); return; }
  if (d.method === 'Tracing.dataCollected') { for (const e of d.params.value) if (e.ph === 'M' || (e.dur ?? 0) > 3000 || e.cat?.includes('user_timing')) chunks.push(e); return; }
  if (d.method === 'Tracing.tracingComplete') return traced?.();
  if (d.id) { const w = wait.get(d.id); wait.delete(d.id); d.error ? w.no(new Error(d.error.message)) : w.ok(d.result); } };
const ev = async (e, s) => { const r = await send('Runtime.evaluate', { expression: e, awaitPromise: true, returnByValue: true }, s); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value; };
for (const m of ['Page.enable', 'Runtime.enable', 'Network.enable']) await send(m);
await send('Network.setBlockedURLs', { urls: ['*googletagmanager.com*', '*google-analytics.com*'] });
await send('Page.addScriptToEvaluateOnNewDocument', { source: HOOK });
if (process.env.WARM) { const L = JSON.parse((await import('node:fs')).readFileSync(process.env.WARM, 'utf8')); await send('Page.addScriptToEvaluateOnNewDocument', { source: `window.__w = new Worker(URL.createObjectURL(new Blob([${JSON.stringify(H.warmWorker(L, Number(process.env.FLIGHT ?? 4)))}], { type: 'text/javascript' })));` }); }
await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
// What else the Mac does, once a second.
const os = []; const top = spawn('top', ['-l', '0', '-s', '1', '-n', '9', '-stats', 'command,cpu']); let buf = '';
top.stdout.on('data', (b) => { buf += b; const p = buf.split(/(?=Processes:)/); buf = p.pop(); for (const s of p) { const idle = +(s.match(/([\d.]+)% idle/)?.[1] ?? NaN); const rows = s.split(/COMMAND.*\n/)[1]?.trim().split('\n').map((l) => l.trim().replace(/\s+/g, ' ')) ?? []; os.push({ t: Date.now(), idle, rows }); } });
const gpu = []; const g = setInterval(() => { try { const o = execSync(`ioreg -r -d 1 -c IOAccelerator | grep -o '"Device Utilization %"=[0-9]*'`, { encoding: 'utf8' }); gpu.push([Date.now(), +o.match(/=(\d+)/)[1]]); } catch {} }, 1000);
const wheel = (ms, v) => ev(`new Promise((done)=>{const w=document.querySelector('flutter-view')??document.body;const t0=performance.now();let l=t0;const i=setInterval(()=>{const n=performance.now();const dy=${v}*(n-l)/1000;l=n;w.dispatchEvent(new WheelEvent('wheel',{deltaY:dy,clientX:900,clientY:600,bubbles:true,cancelable:true}));if(n-t0>${ms}){clearInterval(i);done();}},8);})`);
const click = async (x, y) => { await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y }); await sleep(60); for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 }); };
await send('Page.navigate', { url }); await sleep(2500); await ev(H.beat);
await send('Tracing.start', { transferMode: 'ReportEvents', options: 'record-until-full', categories: '-*,toplevel,gpu,v8,devtools.timeline,cc,viz,blink.user_timing,disabled-by-default-v8.gc,__metadata' });
const marks = []; const mark = async (n) => marks.push([n, await ev(`performance.mark('pz:${n}'), performance.timeOrigin+performance.now()`)]);
await ev('__pf.start()'); await mark('boot'); await sleep(steps === 'boot' ? 2500 : 8000);
await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 900, y: 600 });
const side = [171,219,268,315,363,420,467,516,563];
const go = async (n, x, y, w) => { await mark(n); await click(x, y); await sleep(w); await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 900, y: 600 }); };
if (steps === 'tour') { await mark('scroll1'); await wheel(2500, 1800); await wheel(1500, -3000); await go('rankings', 120, side[4], 2500); await wheel(1200, 1800); await go('creators', 120, side[3], 2500); await wheel(1200, 1800); await go('search', 120, side[0], 1800); for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 }); await go('events', 120, side[2], 3000); await wheel(1200, 1800); await wheel(800, -4000); await go('event', 700, 304, 6000); await wheel(2000, 1800); await wheel(1200, -3500); await go('board', 980, 440, 6000); await go('settings', 120, 870, 2500); }
else if (steps === 'home') for (let r = 1; r <= 2; r++) { await mark('scroll' + r); await wheel(3000, 1800); await sleep(300); await wheel(3000, -1800); await mark('idle' + r); await sleep(4000); }
await mark('end');
const raw = JSON.parse(await ev('__pf.stop()')); const origin = await ev('performance.timeOrigin'); const beat = JSON.parse(await ev('__beat()'));
const done = new Promise((ok) => (traced = ok)); await send('Tracing.end'); await done; clearInterval(g); top.kill();
let warm = null; const gl = []; for (const s of workers) { const v = await ev('JSON.stringify([self.__warm?1:0,self.__done??null,(self.__pz??[]).splice(0)])', s).catch(() => null); if (!v) continue; const [w, dn, l] = JSON.parse(v); if (w) { warm = { done: dn, bad: l.filter((g) => g.k === 'COMPILE FAILED').length, links: l.filter((g) => g.k === 'link').length }; } else gl.push(...l); }
const { data } = await send('Page.captureScreenshot', { format: 'jpeg', quality: 55 }); writeFileSync(tag + '.jpg', Buffer.from(data, 'base64'));
writeFileSync(tag + '.json', JSON.stringify({ tag, url, salt, warm, origin, raw, gl, beat, marks, os, gpu, trace: chunks, load: (await import('node:os')).loadavg() })); ws.close(); process.exit(0);
