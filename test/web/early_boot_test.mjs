// Run: node --test test/web/early_boot_test.mjs
// Executes web/index.html's shipped early-boot script: the page's uncaught
// errors are kept until web_boot.dart sends them, and Google's sign-in script
// waits for Flutter's first frame.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const blocks = [...html.matchAll(/<script id="chessever-early-boot">([\s\S]*?)<\/script>/g)];
assert.equal(blocks.length, 1);
const source = blocks[0][1];

function boot() {
  const listeners = {};
  const timers = [];
  const appended = [];
  class Node {}
  Node.prototype.appendChild = function (node) { appended.push(node); return node; };
  const head = Object.create(Node.prototype);
  const window = {};
  const context = vm.createContext({
    window,
    Node,
    Error,
    document: { head },
    addEventListener: (type, listener) => (listeners[type] ??= []).push(listener),
    setTimeout: (fn, ms) => timers.push({ fn, ms }),
  });
  vm.runInContext(source, context);
  const fire = (type, event = {}) => (listeners[type] || []).splice(0).forEach(l => l(event));
  const emit = (type, event) => (listeners[type] || []).forEach(l => l(event));
  return { window, head, appended, timers, fire, emit, Error: vm.runInContext('Error', context) };
}

const gsi = () => ({ tagName: 'SCRIPT', src: 'https://accounts.google.com/gsi/client' });

test('Google sign-in waits for the arrival page; other head nodes do not', () => {
  const b = boot();
  const other = { tagName: 'SCRIPT', src: 'https://www.googletagmanager.com/gtag/js?id=x' };
  const style = { tagName: 'STYLE', src: undefined };
  const script = gsi();
  assert.equal(b.head.appendChild(other), other);
  assert.equal(b.head.appendChild(script), script);
  assert.equal(b.head.appendChild(style), style);
  assert.deepEqual(b.appended, [other, style]);
  // The first frame is not enough: the arrival page's reads come first.
  b.fire('flutter-first-frame');
  assert.deepEqual(b.appended, [other, style]);
  b.fire('chessever-arrival-ready');
  assert.deepEqual(b.appended, [other, style, script]);
  assert.ok(!Object.hasOwn(b.head, 'appendChild'));
  const later = gsi();
  b.head.appendChild(later);
  assert.equal(b.appended.at(-1), later);
});

test('a boot that never draws still gets the script', () => {
  const b = boot();
  const script = gsi();
  b.head.appendChild(script);
  assert.equal(b.timers.length, 1);
  b.timers[0].fn();
  assert.deepEqual(b.appended, [script]);
  b.fire('chessever-arrival-ready');
  assert.deepEqual(b.appended, [script]);
});

test('uncaught errors are kept, at most ten, until web_boot.dart takes them', () => {
  const b = boot();
  const first = new b.Error('boot failed');
  b.emit('error', { error: first, message: 'boot failed' });
  b.emit('error', { error: null, message: 'Script error.' });
  b.emit('unhandledrejection', { reason: 'not an Error' });
  const rejected = new b.Error('rejected');
  b.emit('unhandledrejection', { reason: rejected });
  assert.deepEqual(Array.from(b.window.__chesseverEarlyErrors), [first, rejected]);
  for (let i = 0; i < 20; i++) b.emit('error', { error: new b.Error(`e${i}`) });
  assert.equal(b.window.__chesseverEarlyErrors.length, 10);
  const kept = b.window.__chesseverEarlyErrors;
  b.window.__chesseverEarlyErrors = null;
  b.emit('error', { error: new b.Error('after Sentry') });
  assert.equal(kept.length, 10);
  assert.equal(b.window.__chesseverEarlyErrors, null);
});

test('shaders are prepared once per list and browser version, and only where storage works', async () => {
  const [, prep] = html.match(/<script id="chessever-shader-prep">([\s\S]*?)<\/script>/);
  const stored = new Map();
  // One visit: what the worker was asked for, if it was started at all.
  async function visit({ list = 'list1', browser = '159.0.1.1', answer = 'done', agent = {}, storage = true, day = 0, architecture = 'arm' } = {}) {
    const asked = [];
    const localStorage = storage ? {
      getItem: (key) => stored.get(key) ?? null,
      setItem: (key, value) => stored.set(key, value),
      removeItem: (key) => stored.delete(key),
    } : { getItem: () => null, setItem() { throw new Error('blocked'); } };
    class Worker {
      postMessage(id) { asked.push(id); this.onmessage({ data: answer }); }
    }
    const navigator = {
      hardwareConcurrency: 8, deviceMemory: 8,
      userAgentData: 'userAgentData' in agent ? agent.userAgentData : {
        mobile: false, platform: 'macOS', ...agent,
        getHighEntropyValues: async () => ({ architecture, fullVersionList: [
          { brand: 'Not)A;Brand', version: '8.0.0.0' }, { brand: 'Chromium', version: browser }] }),
      },
    };
    vm.runInNewContext(prep.replace('var list = "";', `var list = "${list}";`),
      { navigator, localStorage, Worker, Date: { now: () => day * 86400000 }, window: { Worker, OffscreenCanvas: class {} } });
    await new Promise(setImmediate);
    return asked;
  }

  assert.deepEqual(await visit({ list: '' }), [], 'a build without a list');
  assert.deepEqual(await visit({ storage: false }), [], 'blocked storage would mean every visit');
  assert.deepEqual(await visit({ agent: { mobile: true } }), []);
  assert.deepEqual(await visit({ agent: { userAgentData: undefined } }), [], 'Safari and Firefox');
  assert.deepEqual(await visit({ architecture: 'x86' }), []);
  // Switched off, or a deploy half way: not on every page, but again another day.
  assert.deepEqual(await visit({ answer: 'later' }), ['list1']);
  assert.deepEqual(await visit(), []);
  assert.deepEqual(await visit({ day: 2 }), ['list1']);
  assert.deepEqual(await visit({ day: 9 }), []);
  assert.deepEqual(await visit({ browser: '159.0.1.2' }), ['list1']);
  assert.deepEqual(await visit({ browser: '159.0.1.2', list: 'list2' }), ['list2']);
  assert.deepEqual(await visit({ browser: '159.0.1.2', list: 'list2' }), []);
});
