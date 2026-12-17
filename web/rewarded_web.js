// Imported only after an explicit opt-in. Use Google's limited-ads build
// without changing the site's analytics or advertising consent defaults.
const source = 'https://pagead2.googlesyndication.com/tag/js/gpt.js';
const unit = '/23394476328/chessever_rewarded_web_10min';
let loading;
let active = false;

function loadTag() {
  if (loading) return loading;
  if (window.googletag?.apiReady) throw new Error('Unexpected GPT configuration');
  const tag = window.googletag ??= {cmd: []};
  loading = new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.async = true;
    script.crossOrigin = 'anonymous';
    script.src = source;
    script.onerror = () => {
      loading = undefined;
      script.remove();
      reject(new Error('Ad service unavailable'));
    };
    tag.cmd.push(() => resolve(tag));
    document.head.append(script);
  });
  return loading;
}

export function watchRewarded(stillEligible, grant) {
  if (active) return Promise.resolve('unavailable');
  active = true;
  return new Promise(resolve => {
    let tag, slot, ads, showing = false, granted = false, done = false;
    const handlers = {};
    const finish = result => {
      if (done) return;
      done = true;
      clearTimeout(timeout);
      active = false;
      resolve(result);
      for (const [name, fn] of Object.entries(handlers)) {
        ads.removeEventListener(name, fn);
      }
      if (slot) tag.destroySlots([slot]);
    };
    const timeout = setTimeout(() => finish('unavailable'), 15000);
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
      if (!slot) return finish('unavailable');
      ads = tag.pubads();
      ads.setPrivacySettings({limitedAds: true});
      slot.addService(ads);
      listen('slotRenderEnded', event => {
        if (event.isEmpty) finish('unavailable');
      });
      listen('rewardedSlotReady', event => {
        if (showing) return;
        if (!stillEligible() || document.hidden) return finish('closed');
        showing = true;
        try {
          if (event.makeRewardedVisible() === false) return finish('unavailable');
          clearTimeout(timeout);
        } catch {
          finish('unavailable');
        }
      });
      listen('rewardedSlotGranted', () => {
        if (showing && !granted) {
          granted = true;
          grant();
        }
      });
      listen('rewardedSlotClosed', () => finish(granted ? 'earned' : 'closed'));
      tag.enableServices();
      tag.display(slot);
    }).catch(() => finish('unavailable'));
  });
}
