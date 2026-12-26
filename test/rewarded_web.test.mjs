import { test } from 'node:test';
import assert from 'node:assert/strict';
import { watchRewarded } from '../web/rewarded_web.js';

const tick = () => new Promise(resolve => setImmediate(resolve));

test('try video first, fall back only on empty and grant once for the visible slot', async () => {
  const mixed = '/23394476328/chessever_rewarded_web_10min';
  const video = mixed + '/chessever_rewarded_video_10min';
  const paths = [];
  const handlers = new Map();
  let slot, grants = 0, displays = 0, destroyed = 0;
  const ads = {
    setPrivacySettings(s) { assert.equal(s.limitedAds, true); },
    addEventListener(name, fn) { handlers.set(name, fn); },
    removeEventListener(name, fn) { assert.equal(handlers.get(name), fn); handlers.delete(name); },
  };
  globalThis.window = {};
  globalThis.document = {
    createElement: () => ({}),
    head: { append() {
      const g = window.googletag;
      Object.assign(g, {
        enums: {OutOfPageFormat: {REWARDED: 'rewarded'}},
        pubads: () => ads,
        defineOutOfPageSlot(path, format) {
          paths.push(path);
          assert.equal(format, 'rewarded');
          return slot = {addService() {}};
        },
        enableServices() { g.pubadsReady = true; },
        display() {},
        destroySlots() { destroyed++; },
      });
      g.cmd.forEach(fn => fn());
    }},
  };
  const prepare = async () => 'local-tool';
  const start = () => watchRewarded(() => true, () => grants++, prepare);
  assert.equal(await watchRewarded(() => true, () => grants++), 'unavailable');
  assert.equal(await watchRewarded(() => false, () => grants++, prepare), 'unavailable');
  assert.equal(window.googletag, undefined);
  const ready = () => handlers.get('rewardedSlotReady')({slot, makeRewardedVisible() { displays++; }});
  const present = async () => {
    ready();
    await tick();
  };
  const close = () => handlers.get('rewardedSlotClosed')({slot});
  const first = start();
  await tick();
  assert.equal(await start(), 'unavailable');
  handlers.get('rewardedSlotGranted')({slot});
  await present();
  handlers.get('rewardedSlotGranted')({slot: {}});
  close();
  assert.equal(await first, 'closed');
  assert.equal(grants, 0);
  const last = start();
  await tick();
  await present();
  await present();
  handlers.get('rewardedSlotGranted')({slot});
  handlers.get('rewardedSlotGranted')({slot});
  close();
  assert.equal(await last, 'earned');
  assert.equal(displays, 2);
  assert.equal(grants, 1);
  assert.equal(destroyed, 2);
  assert.equal(handlers.size, 0);
  assert.deepEqual(paths.splice(0), [video, video]);

  const noFill = () => handlers.get('slotRenderEnded')({slot, isEmpty: true});
  const earn = async () => {
    await present();
    handlers.get('rewardedSlotGranted')({slot});
    close();
  };

  const filled = start();
  await tick();
  await earn();
  assert.equal(await filled, 'earned');
  assert.deepEqual(paths.splice(0), [video]);

  const skipped = start();
  await tick();
  await present();
  noFill(); // A late event cannot start another request after presentation.
  close();
  assert.equal(await skipped, 'closed');
  assert.deepEqual(paths.splice(0), [video]);

  const fallback = start();
  await tick();
  const previousSlot = slot;
  noFill();
  await tick();
  assert.equal(await start(), 'unavailable');
  await present();
  handlers.get('rewardedSlotGranted')({slot: previousSlot});
  assert.equal(grants, 2);
  handlers.get('rewardedSlotGranted')({slot});
  close();
  assert.equal(await fallback, 'earned');
  assert.deepEqual(paths.splice(0), [video, mixed]);

  const neither = start();
  await tick();
  noFill();
  await tick();
  noFill();
  assert.equal(await neither, 'no_fill');
  assert.deepEqual(paths.splice(0), [video, mixed]);

  const hidden = start();
  await tick();
  document.hidden = true;
  noFill();
  assert.equal(await hidden, 'closed');
  assert.deepEqual(paths.splice(0), [video]);
  assert.equal(grants, 3);
  assert.equal(handlers.size, 0);
  assert.equal(destroyed, 9);

  document.hidden = false;
  const attempts = [];
  const verified = watchRewarded(() => true, () => {}, async unit => {
    attempts.push(unit);
    return 'opaque';
  });
  await tick();
  noFill();
  await tick();
  let options;
  handlers.get('rewardedSlotReady')({slot, makeRewardedVisible(value) { options = value; }});
  ready();
  await tick();
  assert.deepEqual(attempts, [mixed]);
  assert.deepEqual(options, {userId: 'opaque', customData: 'opaque'});
  handlers.get('rewardedSlotGranted')({slot});
  close();
  assert.equal(await verified, 'earned');
  assert.deepEqual(paths.splice(0), [video, mixed]);

  const before = displays;
  for (const denied of [async () => { throw Error('disabled'); }, async () => '']) {
    const failed = watchRewarded(() => true, () => grants++, denied);
    await tick();
    ready();
    noFill(); // A late empty notification during prepare must not start a second ad.
    await tick();
    assert.deepEqual(paths.splice(0), [video]);
    assert.equal(await failed, 'prepare_failed');
  }
  assert.equal(displays, before);
  for (const makeRewardedVisible of [() => false, () => { throw Error('cannot show'); }]) {
    const failed = start();
    await tick();
    handlers.get('rewardedSlotReady')({slot, makeRewardedVisible});
    assert.equal(await failed, 'show_failed');
    assert.deepEqual(paths.splice(0), [video]);
    assert.equal(handlers.size, 0);
  }
  assert.equal(grants, 3);

  let signedIn = true;
  const changed = watchRewarded(() => signedIn, () => grants++, async () => {
    signedIn = false;
    return 'opaque';
  });
  await tick();
  ready();
  assert.equal(await changed, 'closed');
  assert.equal(displays, before);
  assert.equal(grants, 3);

  const completed = watchRewarded(() => true, () => grants++, async () => 'opaque');
  await tick();
  ready();
  await tick();
  handlers.get('rewardedSlotVideoCompleted')({slot});
  close();
  assert.equal(await completed, 'completed');
  assert.equal(grants, 3);
  for (const lateGrant of [true, false]) {
    const closing = watchRewarded(() => true, () => {}, async () => 'opaque');
    await tick();
    ready();
    await tick();
    close();
    await tick();
    if (lateGrant) handlers.get('rewardedSlotGranted')({slot});
    assert.equal(await closing, lateGrant ? 'earned' : 'dismissed');
    assert.equal(handlers.size, 0);
  }
  const local = watchRewarded(() => true, () => grants++, async () => 'local-tool');
  await tick();
  handlers.get('rewardedSlotReady')({slot, makeRewardedVisible(value) { options = value; }});
  await tick();
  assert.equal(options, undefined);
  handlers.get('rewardedSlotGranted')({slot});
  close();
  assert.equal(await local, 'earned');
  assert.equal(grants, 4);
});

test('a stalled tag is retried on the next click and both slots share one deadline', async t => {
  const {watchRewarded: watch} = await import('../web/rewarded_web.js?stalled');
  t.mock.timers.enable({apis: ['Date', 'setTimeout']});
  const scripts = [], slots = [], handlers = new Map();
  let attempts = 0, grants = 0;
  globalThis.window = {};
  globalThis.document = {
    createElement: () => ({remove() {}}),
    head: {append(script) { scripts.push(script); }},
  };
  const run = () => watch(() => true, () => grants++, async () => ++attempts);
  const stalled = run();
  await tick();
  assert.equal(scripts.length, 1);
  t.mock.timers.tick(15000);
  assert.equal(await stalled, 'timeout');

  const retry = run();
  await tick();
  assert.equal(scripts.length, 2);
  assert.notEqual(scripts[0], scripts[1]);
  const tag = window.googletag;
  const ads = {
    setPrivacySettings() {},
    addEventListener(name, fn) { handlers.set(name, fn); },
    removeEventListener(name) { handlers.delete(name); },
  };
  Object.assign(tag, {
    enums: {OutOfPageFormat: {REWARDED: 'rewarded'}},
    defineOutOfPageSlot() { return {addService() {}}; },
    pubads: () => ads,
    enableServices() { tag.pubadsReady = true; },
    display(slot) { slots.push(slot); },
    destroySlots() {},
  });
  tag.cmd.forEach(fn => fn());
  await tick();
  assert.equal(slots.length, 1); // The expired request cannot display anything.
  t.mock.timers.tick(14000);
  handlers.get('slotRenderEnded')({slot: slots[0], isEmpty: true});
  await tick();
  assert.equal(slots.length, 2);
  t.mock.timers.tick(1000);
  assert.equal(await retry, 'timeout');
  assert.deepEqual([handlers.size, attempts, grants], [0, 0, 0]);
});

test('a late-ready tag can serve the next click, but a foreign tag cannot', async t => {
  const {watchRewarded: watch} = await import('../web/rewarded_web.js?late');
  t.mock.timers.enable({apis: ['Date', 'setTimeout']});
  let scripts = 0, slots = 0;
  globalThis.window = {};
  globalThis.document = {
    createElement: () => ({remove() {}}),
    head: {append() { scripts++; }},
  };
  const run = () => watch(() => true, assert.fail, assert.fail);
  const stalled = run();
  await tick();
  const tag = window.googletag;
  const late = tag.cmd[0];
  t.mock.timers.tick(15000);
  assert.equal(await stalled, 'timeout');
  Object.assign(tag, {
    apiReady: true,
    enums: {OutOfPageFormat: {REWARDED: 'rewarded'}},
    defineOutOfPageSlot() { slots++; return null; },
  });
  late();
  assert.equal(slots, 0);
  assert.equal(await run(), 'unsupported');
  window.googletag = {...tag};
  assert.equal(await run(), 'load_failed');
  assert.deepEqual([scripts, slots], [1, 1]);
});

test('failed tag load distinguishes filtering, network errors and offline without granting', async () => {
  const {watchRewarded: watch} = await import('../web/rewarded_web.js?failed-tag');
  let hidden = true, probes = 0, scripts = 0, grants = 0, attempts = 0;
  globalThis.window = {
    navigator: {onLine: true},
    getComputedStyle(node) {
      assert.match(node.className, /adsbox/);
      return {display: hidden ? 'none' : 'block'};
    },
  };
  globalThis.document = {
    createElement: () => ({style: {}}),
    head: {append(script) {
      scripts++;
      script.remove = () => scripts--;
      queueMicrotask(() => script.onerror());
    }},
    body: {append(node) {
      probes++;
      node.isConnected = true;
      node.remove = () => probes--;
    }},
  };
  const run = () => watch(() => true, () => grants++, async () => attempts++);
  assert.equal(await run(), 'blocked');
  hidden = false;
  assert.equal(await run(), 'load_failed');
  window.navigator.onLine = false;
  assert.equal(await run(), 'offline');
  assert.deepEqual([scripts, probes, grants, attempts], [0, 0, 0, 0]);
});

test('delayed cosmetic blocking stops the request before loading GPT and is rechecked on retry', async () => {
  const {watchRewarded: watch} = await import('../web/rewarded_web.js?delayed-block');
  let filter = true, scripts = 0, probes = 0, attempts = 0, grants = 0;
  globalThis.window = {getComputedStyle: () => ({display: 'block'})};
  globalThis.document = {
    createElement: () => ({style: {}, offsetWidth: 1, offsetHeight: 1}),
    body: {append(node) {
      probes++;
      node.isConnected = true;
      node.remove = () => probes--;
      if (filter) setTimeout(() => { node.offsetHeight = 0; }, 0);
    }},
    head: {append(script) {
      scripts++;
      script.remove = () => {};
      queueMicrotask(() => script.onerror());
    }},
  };
  const run = () => watch(() => true, () => grants++, async () => attempts++);
  assert.equal(await run(), 'blocked');
  assert.equal(scripts, 0);
  filter = false;
  assert.equal(await run(), 'load_failed');
  assert.deepEqual([scripts, probes, attempts, grants], [1, 0, 0, 0]);
});

test('a missing slot distinguishes unsupported pages from ad filtering', async () => {
  const {watchRewarded: watch} = await import('../web/rewarded_web.js?stub-tag');
  let hidden = false, requests = 0, attempts = 0, grants = 0;
  globalThis.window = {
    getComputedStyle: () => ({visibility: hidden ? 'hidden' : 'visible'}),
  };
  globalThis.document = {
    createElement: () => ({style: {}, remove() {}}),
    body: {append(node) { node.isConnected = true; }},
    head: {append() {
      const tag = window.googletag;
      tag.enums = {OutOfPageFormat: {REWARDED: 'rewarded'}};
      tag.defineOutOfPageSlot = () => {
        hidden = ++requests === 2;
        return null;
      };
      tag.cmd.forEach(fn => fn());
    }},
  };
  const run = () => watch(() => true, () => grants++, async () => attempts++);
  assert.equal(await run(), 'unsupported');
  assert.equal(await run(), 'blocked');
  assert.deepEqual([requests, attempts, grants], [2, 0, 0]);
});
