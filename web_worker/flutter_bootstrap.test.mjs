// Run: node --test web_worker/flutter_bootstrap.test.mjs
// web/flutter_bootstrap.js: a failed boot waits for the files
// and reloads, at most twice, then shows a fallback with a Reload button; an unsupported browser gets its notice.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const source = readFileSync(new URL('../web/flutter_bootstrap.js', import.meta.url), 'utf8')
  .replace('{{flutter_js}}', '');

class Element {
  constructor(tag) {
    this.tag = tag;
    this.children = [];
    this.attributes = {};
    this.listeners = {};
    this.innerHTML = '';
    this.className = '';
  }
  get firstChild() { return this.children[0] ?? this; }
  appendChild(child) { this.children.push(child); return child; }
  setAttribute(name, value) { this.attributes[name] = value; }
  removeAttribute(name) { delete this.attributes[name]; }
  addEventListener(type, listener) { this.listeners[type] = listener; }
  focus() { this.focused = true; }
}

function boot({ error, storage = new Map(), bootPresent = true, storageThrows = false, fetchHangs = false,
  blockedWasm = false, initializer, pages = [], missing = () => false }) {
  const bootEl = new Element('div');
  const reloads = [];
  const fetches = [];
  const windowListeners = {};
  const timers = [];
  const sessionStorage = {
    getItem(key) { if (storageThrows) throw new Error('blocked'); return storage.get(key) ?? null; },
    setItem(key, value) { if (storageThrows) throw new Error('blocked'); storage.set(key, value); },
    removeItem(key) { if (storageThrows) throw new Error('blocked'); storage.delete(key); },
  };
  const window = {
    sessionStorage,
    location: { href: 'https://chessever.com/events', reload: () => reloads.push(1) },
    addEventListener(type, listener) { windowListeners[type] = listener; },
    setTimeout(callback, ms) { return timers.push({ callback, ms }); },
    clearTimeout(id) { if (timers[id - 1]) timers[id - 1].cleared = true; },
  };
  const document = {
    getElementById: (id) => (id === 'boot' && bootPresent ? bootEl : null),
    createElement: (tag) => new Element(tag),
  };
  const _flutter = {
    buildConfig: { builds: [{ compileTarget: 'dart2wasm' }, { compileTarget: 'dart2js' }] },
    loader: { load: ({ onEntrypointLoaded }) => {
      if (!initializer) return Promise.reject(error);
      onEntrypointLoaded(initializer);
      return Promise.resolve();
    } },
  };
  const errors = [];
  window._flutter = _flutter;
  const script = source.replace('{{flutter_build_config}}',
    blockedWasm ? '_flutter.supportsDart2Wasm = WebAssembly.validate([]);' : '');
  runInNewContext(script, {
    WebAssembly: blockedWasm ? undefined : WebAssembly,
    window, document, _flutter, Date,
    console: { error: (e) => errors.push(e) },
    fetch: (url, init) => {
      fetches.push({ url, init });
      if (fetchHangs) return new Promise(() => {});
      const page = url.startsWith('https:');
      return Promise.resolve({
        ok: page || !missing(url),
        text: () => Promise.resolve((pages.length > 1 ? pages.shift() : pages[0]) ?? '<!doctype html>'),
        arrayBuffer: () => Promise.resolve(new ArrayBuffer(0)),
      });
    },
  });
  return { bootEl, reloads, fetches, storage, windowListeners, timers, _flutter,
    settle: () => new Promise((resolve) => setTimeout(resolve, 0)) };
}

const missingWasm = new Error('Failed to load main.dart.f0dbeaca.wasm: 404');

test('async entry failure offers one manual retry without replaying the landing URL', async () => {
  for (const initializer of [
    { async initializeEngine() { throw new Error('unavailable renderer'); } },
    { async initializeEngine() { return { async runApp() { throw new Error('startup failed'); } }; } },
  ]) {
    for (const bootPresent of [true, false]) {
      const run = boot({ initializer, bootPresent });
      await run.settle();
      assert.equal(run.fetches.length, 0);
      assert.equal(run.reloads.length, 0);
      assert.equal(run.bootEl.className, bootPresent ? 'message' : '');
      if (!bootPresent) continue;
      assert.equal(run.bootEl.attributes.role, 'alert');
      const reload = run.bootEl.firstChild.firstChild;
      assert.equal(reload.textContent, 'Reload');
      reload.listeners.click();
      assert.equal(run.reloads.length, 1);
    }
  }
});

test('only the Wasm build is a candidate', () => {
  const { _flutter } = boot({ error: missingWasm });
  assert.deepEqual(_flutter.buildConfig.builds.map((b) => b.compileTarget), ['dart2wasm']);
});

test('a failed boot reloads after refetching the page past the cache', async () => {
  const run = boot({ error: missingWasm });
  await run.settle();
  assert.equal(run.fetches.length, 1);
  assert.equal(run.fetches[0].url, 'https://chessever.com/events');
  assert.equal(run.fetches[0].init.cache, 'reload');
  assert.equal(run.reloads.length, 1);
  assert.match(run.storage.get('chessever.boot.retry'), /^\d+\/1$/);
  // No message while the reload is on its way.
  assert.equal(run.bootEl.className, '');
  // The stall timer firing afterwards does not reload a second time.
  run.timers.forEach((timer) => timer.callback());
  assert.equal(run.reloads.length, 1);
});

test('during a rollout the reload waits until the files the page names download', async () => {
  // The first page read still comes from the old version, whose file is gone.
  const pages = ['"main.dart.00000001.wasm"',
    '"main.dart.aa37b5ab.mjs" "main.dart.999df7ba.wasm" "main.dart.999df7ba.wasm"'];
  const live = new Set(['main.dart.aa37b5ab.mjs']);
  const run = boot({ error: missingWasm, pages, missing: (name) => !live.has(name) });
  const poll = async () => {
    const timer = run.timers.findLast((t) => t.ms === 2000);
    timer.callback();
    await run.settle();
  };
  await run.settle();
  await poll();
  assert.equal(run.reloads.length, 0);
  assert.equal(run.bootEl.className, '');
  live.add('main.dart.999df7ba.wasm');
  await poll();
  assert.equal(run.reloads.length, 1);
  assert.deepEqual(run.fetches.slice(-2).map((f) => f.url),
    ['main.dart.aa37b5ab.mjs', 'main.dart.999df7ba.wasm']);

  // A file that never arrives: the wait is bounded and the retry is spent.
  const never = boot({ error: missingWasm, pages: ['"main.dart.999df7ba.wasm"'], missing: () => true });
  await never.settle();
  const wait = never.timers.find((t) => t.ms > 2000 && !t.cleared);
  assert.ok(wait.ms <= 30000);
  wait.callback();
  assert.equal(never.reloads.length, 1);
  assert.match(never.storage.get('chessever.boot.retry'), /^\d+\/1$/);
});

test('a refetch that never answers still reloads once its timer fires', async () => {
  const run = boot({ error: missingWasm, fetchHangs: true });
  await run.settle();
  assert.equal(run.reloads.length, 0);
  assert.equal(run.timers.length, 1);
  assert.ok(run.timers[0].ms > 0 && run.timers[0].ms <= 10000);
  run.timers[0].callback();
  assert.equal(run.reloads.length, 1);
});

test('a second failure retries once more, a third shows the branded fallback with Reload', async () => {
  // The bare time is what the build before the retry count stored.
  const storage = new Map([['chessever.boot.retry', String(Date.now() - 5000)]]);
  const second = boot({ error: missingWasm, storage });
  await second.settle();
  assert.equal(second.reloads.length, 1);
  assert.match(storage.get('chessever.boot.retry'), /^\d+\/2$/);
  const run = boot({ error: missingWasm, storage });
  await run.settle();
  assert.equal(run.reloads.length, 0);
  assert.equal(run.bootEl.className, 'message');
  assert.match(run.bootEl.innerHTML, /ChessEver/);
  assert.doesNotMatch(run.bootEl.innerHTML, /connection/i);
  const actions = run.bootEl.children[0];
  assert.equal(actions.className, 'boot-actions');
  const [reload, download] = actions.children;
  assert.equal(reload.textContent, 'Reload');
  assert.ok(reload.focused);
  assert.equal(download.href, 'https://chessever.com/download');
  reload.listeners.click();
  assert.equal(run.reloads.length, 1);
  assert.equal(run.storage.has('chessever.boot.retry'), false);
});

test('a failure long after an earlier retry gets its own retry', async () => {
  const storage = new Map([['chessever.boot.retry', String(Date.now() - 10 * 60 * 1000)]]);
  const run = boot({ error: missingWasm, storage });
  await run.settle();
  assert.equal(run.reloads.length, 1);
});

test('without session storage there is no retry loop, only the fallback', async () => {
  const run = boot({ error: missingWasm, storageThrows: true });
  await run.settle();
  assert.equal(run.reloads.length, 0);
  assert.equal(run.bootEl.className, 'message');
});

test('a failure after the app drew is left alone', async () => {
  const run = boot({ error: missingWasm, bootPresent: false });
  await run.settle();
  assert.equal(run.reloads.length, 0);
  assert.equal(run.fetches.length, 0);
});

test('the first frame clears the retry guard', async () => {
  const storage = new Map([['chessever.boot.retry', '123']]);
  const run = boot({ error: missingWasm, storage, bootPresent: false });
  await run.settle();
  run.windowListeners['flutter-first-frame']();
  assert.equal(storage.has('chessever.boot.retry'), false);
});

test('an unsupported browser gets its notice naming chessever.com, with no retry', async () => {
  const run = boot({ error: new Error('FlutterLoader could not find a build compatible with configuration and environment.') });
  await run.settle();
  assert.equal(run.reloads.length, 0);
  assert.match(run.bootEl.innerHTML, /This browser cannot run ChessEver/);
  assert.match(run.bootEl.innerHTML, /Chrome or Edge 137\+, Firefox 147\+, or Safari 26\.2\+/);
  assert.match(run.bootEl.innerHTML, /href="https:\/\/chessever\.com\/download"/);
  assert.match(run.bootEl.innerHTML, /iOS or iPadOS 26\.2/);
  assert.doesNotMatch(run.bootEl.innerHTML, /app\.chessever\.com/);
  assert.equal(run.bootEl.children.length, 0);
});

test('a disabled WebAssembly API reaches build selection and the accessible unsupported notice', async () => {
  const run = boot({ blockedWasm: true, error: new Error('could not find a build compatible') });
  await run.settle();
  assert.equal(run._flutter.supportsDart2Wasm, false);
  assert.equal(run.reloads.length, 0);
  assert.equal(run.bootEl.attributes.role, 'alert');
  assert.match(run.bootEl.innerHTML, /This browser cannot run ChessEver/);
});
