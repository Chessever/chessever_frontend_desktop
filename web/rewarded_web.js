// Imported only after an explicit opt-in. Use Google's limited-ads build
// without changing the site's analytics or advertising consent defaults.
const source = 'https://pagead2.googlesyndication.com/tag/js/gpt.js';
const mixedUnit = '/23394476328/chessever_rewarded_web_10min';
// Ad Manager protection 28804241 blocks display ads only on this child.
const videoUnit = mixedUnit + '/chessever_rewarded_video_10min';
let loader;
let active = false;

// A script error alone cannot distinguish filtering from connection trouble.
// Give extension content scripts time to apply cosmetic rules after insertion.
async function adFailure(fallback = 'load_failed') {
  if (window.navigator?.onLine === false) return 'offline';
  if (!document.body) return fallback;
  const probe = document.createElement('div');
  probe.className = 'adsbox ad-banner adsbygoogle ad-placement pub_300x250';
  probe.style.cssText = 'position:absolute;left:-10000px;width:1px;height:1px;pointer-events:none';
  try {
    document.body.append(probe);
    await new Promise(resolve => setTimeout(resolve, 100));
    const style = window.getComputedStyle(probe);
    if (!probe.isConnected || style.display === 'none' || style.visibility === 'hidden' ||
        probe.offsetWidth === 0 || probe.offsetHeight === 0) {
      return 'blocked';
    }
  } catch {
    // Failure to inspect the page is inconclusive.
  } finally {
    probe.remove();
  }
  return fallback;
}

function loadTag() {
  const tag = window.googletag ??= {cmd: []};
  // GPT can finish initializing after the deadline. Reuse only the tag
  // we loaded in limited-ads mode, never another script's configuration.
  if (loader?.tag === tag && (loader.ready || tag.apiReady)) return tag;
  if (tag.apiReady) throw new Error('Unexpected GPT configuration');
  const load = {tag, ready: false};
  loader = load;
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.async = true;
    script.crossOrigin = 'anonymous';
    script.src = source;
    const ready = () => {
      if (!load.cancel) return;
      load.cancel = script.onerror = null;
      load.ready = true;
      resolve(tag);
    };
    // If GPT never runs its command queue, a new click must be able to
    // start a fresh load. A late callback must not touch the new request.
    load.cancel = script.onerror = () => {
      if (!load.cancel) return;
      load.cancel = script.onerror = null;
      if (Array.isArray(tag.cmd)) {
        const index = tag.cmd.indexOf(ready);
        if (index !== -1) tag.cmd.splice(index, 1);
      }
      script.remove();
      reject(new Error('Ad service unavailable'));
    };
    tag.cmd.push(ready);
    document.head.append(script);
  });
}

export async function watchRewarded(stillEligible, grant, prepare) {
  if (active || typeof prepare !== 'function' || !stillEligible()) return 'unavailable';
  active = true;
  const deadline = Date.now() + 15000;
  try {
    const failure = await adFailure(null);
    if (failure) return failure;
    if (!stillEligible() || document.hidden) return 'closed';
    const video = await requestSlot(videoUnit, stillEligible, grant, deadline, prepare);
    // Never show another ad after a dismissal, presentation error or timeout.
    if (video !== 'empty') return video;
    if (!stillEligible() || document.hidden) return 'closed';
    if (Date.now() >= deadline) return 'timeout';
    const result = await requestSlot(mixedUnit, stillEligible, grant, deadline, prepare);
    return result === 'empty' ? await adFailure('no_fill') : result;
  } finally {
    active = false;
  }
}

function requestSlot(unit, stillEligible, grant, deadline, prepare) {
  return new Promise(resolve => {
    let tag, slot, ads, preparing = false, showing = false, granted = false, done = false;
    let completed = false, verifying = false;
    let closeTimer;
    const handlers = {};
    const finish = result => {
      if (done) return;
      done = true;
      clearTimeout(timeout);
      clearTimeout(closeTimer);
      resolve(result);
      for (const [name, fn] of Object.entries(handlers)) {
        ads.removeEventListener(name, fn);
      }
      if (slot) tag.destroySlots([slot]);
    };
    const timeout = setTimeout(() => {
      if (!tag) loader?.cancel?.();
      finish(preparing ? 'prepare_failed' : adFailure('timeout'));
    }, Math.max(0, deadline - Date.now()));
    function listen(name, fn) {
      handlers[name] = event => {
        if (!done && event.slot === slot) fn(event);
      };
      ads.addEventListener(name, handlers[name]);
    }
    Promise.resolve().then(loadTag).then(api => {
      if (done || !stillEligible()) return finish('closed');
      tag = api;
      slot = tag.defineOutOfPageSlot(unit, tag.enums.OutOfPageFormat.REWARDED);
      if (!slot) return finish(adFailure('unsupported'));
      ads = tag.pubads();
      ads.setPrivacySettings({limitedAds: true});
      slot.addService(ads);
      listen('slotRenderEnded', event => {
        if (event.isEmpty && !preparing && !showing) finish('empty');
      });
      listen('rewardedSlotReady', async event => {
        if (showing || preparing) return;
        if (!stillEligible() || document.hidden) return finish('closed');
        preparing = true;
        try {
          // Prepare only the filled slot. Neither a bearer token nor the
          // tab's capability may ever be passed to the ad frame.
          const id = await prepare(unit);
          if (done) return;
          if (!stillEligible() || document.hidden) return finish('closed');
          if (!id) return finish('prepare_failed');
          showing = true;
          verifying = Boolean(id && id !== 'local-tool');
          const visible = verifying
            ? event.makeRewardedVisible({userId: id, customData: id})
            : event.makeRewardedVisible();
          if (visible === false) return finish('show_failed');
          clearTimeout(timeout);
        } catch {
          finish(showing ? 'show_failed' : 'prepare_failed');
        }
      });
      listen('rewardedSlotGranted', () => {
        if (showing && !granted) {
          granted = true;
          grant();
          if (closeTimer != null) finish('earned');
        }
      });
      // Completion can start a server check. It cannot grant any access.
      listen('rewardedSlotVideoCompleted', () => {
        if (showing && verifying) completed = true;
      });
      listen('rewardedSlotClosed', () => {
        if (granted) return finish('earned');
        if (!verifying) return finish('closed');
        // Closing and completion are independent GPT messages. Keep the
        // slot alive briefly for queued events, then consult the server
        // even if the frame sent only a close.
        closeTimer ??= setTimeout(() => finish(completed ? 'completed' : 'dismissed'), 750);
      });
      if (!tag.pubadsReady) tag.enableServices();
      tag.display(slot);
    }).catch(() => finish(done ? 'unavailable' : adFailure()));
  });
}
