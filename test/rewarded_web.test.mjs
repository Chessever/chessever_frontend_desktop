import { test } from 'node:test';
import assert from 'node:assert/strict';
import { watchRewarded } from '../web/rewarded_web.js';

test('only a grant for the visible slot unlocks access, once per attempt', async () => {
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
          assert.equal(path, '/23394476328/chessever_rewarded_web_10min');
          assert.equal(format, 'rewarded');
          return slot = {addService() {}};
        },
        enableServices() {},
        display() {},
        destroySlots() { destroyed++; },
      });
      g.cmd.forEach(fn => fn());
    }},
  };
  const start = () => watchRewarded(() => true, () => grants++);
  const tick = () => new Promise(resolve => setImmediate(resolve));
  const ready = () => handlers.get('rewardedSlotReady')({slot, makeRewardedVisible() { displays++; }});
  const close = () => handlers.get('rewardedSlotClosed')({slot});
  const first = start();
  await tick();
  assert.equal(await start(), 'unavailable');
  handlers.get('rewardedSlotGranted')({slot});
  ready();
  handlers.get('rewardedSlotGranted')({slot: {}});
  close();
  assert.equal(await first, 'closed');
  assert.equal(grants, 0);
  const empty = start();
  await tick();
  handlers.get('slotRenderEnded')({slot, isEmpty:true});
  assert.equal(await empty, 'unavailable');
  const last = start();
  await tick();
  ready();
  ready();
  handlers.get('rewardedSlotGranted')({slot});
  handlers.get('rewardedSlotGranted')({slot});
  close();
  assert.equal(await last, 'earned');
  assert.equal(displays, 2);
  assert.equal(grants, 1);
  assert.equal(destroyed, 3);
  assert.equal(handlers.size, 0);
});
