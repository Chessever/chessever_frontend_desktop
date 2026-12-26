// Run: node --test test/web/analytics_bootstrap_test.mjs
// Executes the actual shipped inline script. No Google requests or test hits.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const blocks = [...html.matchAll(/<script id="chessever-web-analytics">([\s\S]*?)<\/script>/g)];
assert.equal(blocks.length, 1);
const source = blocks[0][1].replace('{/* ranking-federation-codes */}',
  JSON.stringify({uzbekistan: 'UZB', scotland: 'SCO', wales: 'WLS'}));
const id = 'G-06TRX0SNEF';
const page = {
  page_location: 'https://chessever.com/',
  page_referrer: '',
  page_title: 'ChessEver Web App',
};
function boot(url = 'https://chessever.com/', options = {}) {
  const location = new URL(url);
  const scripts = [];
  const listeners = [];
  const timers = [];
  const window = {
    addEventListener: (name, callback) => listeners.push([name, callback]),
    setTimeout: (callback, ms) => timers.push([callback, ms]),
    ...options.window,
  };
  // index.html's arrival-ready event (lib/web/web_boot.dart).
  const arrive = () => listeners.filter(([name]) => name === 'chessever-arrival-ready')
    .forEach(([, callback]) => callback());
  const navigator = { ...options.navigator };
  const document = {
    title: 'PRIVATE PLAYER NAME / Personal database',
    referrer: 'https://example.org/private-person?token=PRIVATE_TOKEN#PRIVATE_HASH',
    createElement: (name) => { assert.equal(name, 'script'); return {}; },
    head: { appendChild: (script) => scripts.push(script) },
    ...options.document,
  };
  const context = vm.createContext({ window, location, navigator, document });
  vm.runInContext(source, context);
  const commands = () => JSON.parse(JSON.stringify((window.dataLayer || []).map(x => Array.from(x))));
  return { location, scripts, window, navigator, document, commands, arrive, timers,
    rerun: () => vm.runInContext(source, context) };
}

test('a slow public detail read reports only numeric timings on direct arrivals', () => {
  let sample, visibility;
  let now = 100;
  const b = boot('https://chessever.com/events/PRIVATE/about', {
    window: {
      PerformanceObserver: class {
        constructor(observe) { sample = entries => observe({ getEntries: () => entries }); }
        observe(config) { assert.equal(config.entryTypes.join(), 'resource'); }
      },
      performance: { now: () => now },
    },
    document: {
      addEventListener: (name, callback) => {
        if (name === 'visibilitychange') visibility = callback;
      },
    },
  });
  const slow = {
    initiatorType: 'fetch', name: 'https://chessever.com/api/events/detail?slug=PRIVATE&section=about',
    startTime: 130, duration: 43500.3, responseStart: 43550.2, responseEnd: 43630.3,
    serverTiming: [{ name: 'PRIVATE', duration: 1000 }, { name: 'event-api', duration: 678.7 }],
  };
  const start = b.commands().length;
  sample([slow]);
  const hit = b.commands().at(-1);
  assert.equal(hit[1], 'event_detail_slow');
  assert.equal(hit[2].event_api_ms, 678);
  assert.equal(hit[2].elapsed_ms, 43500);
  assert.equal(hit[2].first_byte_ms, 43420);
  assert.ok(!JSON.stringify(hit).includes('PRIVATE'));
  sample([{ ...slow, serverTiming: undefined }, { ...slow, serverTiming: [{ name: 'event-api', duration: 'PRIVATE' }] }]);
  for (const [, name, fields] of b.commands().slice(-2)) {
    assert.equal(name, 'event_detail_slow');
    assert.equal(Object.hasOwn(fields, 'event_api_ms'), false);
  }
  sample([
    { ...slow, startTime: 20 }, { ...slow, duration: 2999 }, { ...slow, duration: 60000 },
    { ...slow, initiatorType: 'img' }, { ...slow, responseStart: 0 },
    { ...slow, name: 'https://chessever.com/api/events/directory?slug=PRIVATE' },
    { ...slow, name: 'https://example.org/api/events/detail?slug=PRIVATE' },
  ]);
  b.document.hidden = true;
  sample([slow]);
  b.document.hidden = false;
  now = 300;
  visibility();
  sample([slow]);
  b.navigator.doNotTrack = '1';
  sample([{ ...slow, startTime: 400 }]);
  assert.equal(b.commands().length, start + 3);
});

test('foreground first-byte waits outside the event service have a separate, bounded signal', () => {
  let sample;
  const b = boot('https://chessever.com/events', {
    window: {
      performance: { now: () => 100 },
      PerformanceObserver: class {
        constructor(cb) { sample = (...entries) => cb({ getEntries: () => entries }); }
        observe() {}
      },
    },
  });
  const api = { name: 'event-api', duration: 10.5 };
  const cached = {
    initiatorType: 'fetch', name: 'https://chessever.com/api/events/detail?slug=PRIVATE',
    startTime: 200, duration: 1400, responseStart: 1500, responseEnd: 1600,
    serverTiming: [api, { name: 'edge-cache', description: 'hit' }],
  };
  const start = b.commands().length;
  sample(cached,
    { ...cached, serverTiming: [api, { name: 'edge-cache', description: 'PRIVATE' }] },
    { ...cached, responseStart: 1210.5 },
    { ...cached, responseStart: 1210.4 },
    { ...cached, serverTiming: [] },
    { ...cached, serverTiming: [{ name: 'event-api', duration: '10' }] },
    { ...cached, duration: 3000, responseEnd: 3200,
      serverTiming: [api, { name: 'edge-cache', description: 'miss' }] });
  const events = b.commands().slice(start);
  assert.deepEqual(events.map(([, name, fields]) => [name, fields.edge_cache]), [
    ['event_detail_wait', 'hit'], ['event_detail_wait', undefined],
    ['event_detail_wait', 'hit'], ['event_detail_slow', 'miss'],
  ]);
  assert.equal(events[0][2].first_byte_ms, 1300);
  assert.equal(events[0][2].event_api_ms, 10);
  assert.ok(!JSON.stringify(events).includes('PRIVATE'));
  b.document.hidden = true;
  sample(cached);
  b.document.hidden = false;
  b.navigator.doNotTrack = '1';
  sample(cached);
  assert.equal(b.commands().length, start + 4);
});

test('unsupported resource timing leaves the rest of analytics active', () => {
  const b = boot('https://chessever.com/events', {
    window: { performance: { now: () => 50 }, PerformanceObserver: class {
      observe() { throw new Error('unsupported'); }
    } },
  });
  b.window.chesseverWebEvent('event_select', 'event');
  assert.equal(b.commands().at(-1)[1], 'event_select');
});

test('one async loader, one explicit page view, exact new stream only', () => {
  const b = boot();
  // gtag.js waits for the arrival page, or for its fallback timer.
  assert.deepEqual(b.scripts, []);
  assert.deepEqual(b.timers.map(([, ms]) => ms), [15000]);
  b.arrive();
  b.timers[0][0]();
  assert.deepEqual(b.scripts, [{ async: true, referrerPolicy: 'no-referrer',
    src: 'https://www.googletagmanager.com/gtag/js?id=' + id }]);
  const c = b.commands();
  assert.deepEqual(c.map(x => x[0]), ['consent', 'set', 'js', 'config', 'event']);
  assert.equal(c[3][1], id);
  assert.equal(c[1][1].send_page_view, false);
  assert.equal(c[3][2].send_page_view, false);
  assert.deepEqual(c[4], ['event', 'page_view', {
    send_to: id, page_name: 'home', device_layout: 'wide', page_referrer: '',
    page_title: 'ChessEver | home', page_location: page.page_location + 'home',
  }]);
  b.rerun();
  b.arrive();
  b.arrive();
  assert.equal(b.scripts.length, 1);
  assert.equal(b.commands().length, 5);
});

test('fixed fields cannot leak arrival path, dynamic title, or referrer', () => {
  const b = boot('https://chessever.com/player/private-person/123456789');
  const c = b.commands();
  for (const command of [c[1], c[3]]) {
    for (const [key, value] of Object.entries(page)) assert.equal(command.at(-1)[key], value);
  }
  assert.equal(c[4][2].page_name, 'player_overview');
  const payload = JSON.stringify(c);
  for (const sensitive of ['private-person', '123456789', 'PRIVATE', 'Personal database']) {
    assert.equal(payload.includes(sensitive), false);
  }
  assert.equal(b.location.pathname, '/player/private-person/123456789');
});

for (const root of ['https://chessever.com/', 'https://chessever.com/webapp/']) {
  test('phone app invitation sends only fixed labels and sanitized page fields on ' + root, () => {
    const b = boot(root + 'player/private-person/123456789');
    const send = b.window.chesseverAppOffer;
    const expected = [];
    for (const variant of ['better_in_app', 'favorite_alerts', 'smoother_live_chess', 'never_miss_move']) {
      for (const platform of ['ios', 'android']) {
        for (const event of ['impression', 'click', 'dismiss']) {
          send(event, variant, platform, { user_id: 'PRIVATE', context_type: 'playerProfile' });
          expected.push(['event', 'app_cta_' + event, {
            send_to: id, placement: 'phone_dock', variant_id: variant, platform,
            ...page, page_location: root,
          }]);
        }
      }
    }
    assert.deepEqual(b.commands().slice(5), expected);
    b.arrive();
    assert.equal(b.scripts.length, 1);
  });

  test('phone app invitation rejects unknown labels, URL data and later opt-outs on ' + root, () => {
    const b = boot(root);
    const send = b.window.chesseverAppOffer;
    const valid = ['click', 'better_in_app', 'ios'];
    const initial = b.commands();
    for (const [index, value] of valid.entries()) {
      for (const invalid of [null, undefined, 'private-person', [value], { toString: () => value }]) {
        const args = [...valid];
        args[index] = invalid;
        send(...args);
      }
    }
    for (const url of [root + '?q=private', root + '#access_token=PRIVATE', 'https://app.chessever.com/outside']) {
      b.location.href = url;
      send(...valid);
      assert.equal(b.location.href, url);
    }
    b.location.href = root;
    for (const [target, key, value] of [
      [b.navigator, 'globalPrivacyControl', true], [b.navigator, 'doNotTrack', '1'],
      [b.window, 'doNotTrack', '1'], [b.window, 'ga-disable-' + id, true],
    ]) {
      target[key] = value;
      send(...valid);
      delete target[key];
    }
    assert.deepEqual(b.commands(), initial);
    b.arrive();
    assert.equal(b.scripts.length, 1);
  });
}

for (const suffix of [
  '?code=OAUTH_SECRET&state=PRIVATE_STATE',
  '#access_token=ACCESS_SECRET&refresh_token=REFRESH_SECRET',
  '?error_description=private%40example.org',
  '/auth/callback?token_hash=TOKEN_SECRET&type=recovery',
  '/analysis?fen=PRIVATE_FEN&pgn=PRIVATE_PGN',
  '?utm_source=PRIVATE_CAMPAIGN&code=OAUTH_SECRET',
  '?tour=wUgQa6Qd&contact=private@example.org',
  '?ref=%70rivate%40example.org',
  '?sb_access_token=ACCESS_SECRET',
  '?broken=%E0%A4%A',
  '/app/profile?friend=11111111-1111-4111-8111-111111111111',
  '/databases/twic?player=PRIVATE_ID&event=my+typed+text&eco=Najdorf',
  '/databases/twic?eco=B90',
  '/player/PRIVATE/1234/games?eco=Najdorf',
  '?utm_source=mail&contact=private%2540example.org',
  '?utm_source=private%2540example.org',
  '/signin?next=%252Faccount%253Fcode%253DOAUTH_SECRET',
  '?code%5B%5D=OAUTH_SECRET',
  '?code[]=OAUTH_SECRET',
  '?oobCode=OAUTH_SECRET',
  '?tour=wUgQa6Qd&unknown=1',
  '?__proto__=PRIVATE',
  '#/player/private-person',
]) {
  test('no third-party script or command on data-bearing arrival ' + suffix, () => {
    const url = 'https://chessever.com/' + suffix;
    const b = boot(url);
    assert.equal(b.scripts.length, 0);
    assert.equal(b.window.chesseverAppOffer, undefined);
    assert.deepEqual(b.commands(), []);
    assert.equal(b.location.href, new URL(url).href, 'auth URL must remain untouched');
  });
}

for (const url of ['http://localhost:8080/', 'https://preview.example.org/',
  'http://app.chessever.com/', 'https://app.chessever.com.evil.example/']) {
  test('nonproduction origin disabled: ' + url, () => {
    const b = boot(url);
    assert.equal(b.scripts.length, 0);
    assert.equal(b.window.chesseverAppOffer, undefined);
    assert.deepEqual(b.commands(), []);
  });
}

for (const options of [
  { navigator: { globalPrivacyControl: true } },
  { navigator: { doNotTrack: '1' } },
  { window: { doNotTrack: '1' } },
  { window: { ['ga-disable-' + id]: true } },
]) {
  test('privacy opt-out prevents even loading Google: ' + JSON.stringify(options), () => {
    const b = boot(undefined, options);
    assert.equal(b.scripts.length, 0);
    assert.equal(b.window.chesseverAppOffer, undefined);
    assert.deepEqual(b.commands(), []);
  });
}

test('ads denied first and no fabricated consent or general analytics bridge', () => {
  const c = boot().commands();
  assert.deepEqual(c[0], ['consent', 'default', {
    ad_storage: 'denied', ad_user_data: 'denied', ad_personalization: 'denied',
  }]);
  const settings = c[1][1];
  assert.equal(settings.allow_google_signals, false);
  assert.equal(settings.allow_ad_personalization_signals, false);
  assert.equal(settings.ads_data_redaction, true);
  assert.equal(settings.url_passthrough, false);
  assert.equal(settings.ignore_referrer, true);
  for (const key of ['id', 'source', 'medium', 'name', 'term', 'content']) {
    assert.equal(settings['campaign_' + key], '');
  }
  assert.equal(c[3][2].cookie_domain, 'none');
  assert.equal(c[3][2].cookie_prefix, 'ce_web');
  assert.equal(c[3][2].cookie_flags, 'SameSite=Lax;Secure');
  assert.deepEqual(c.filter(x => x[0] === 'event').map(x => x[1]), ['page_view']);
  for (const forbidden of ['user_id', 'user_properties', 'email', 'pgn', 'fen', 'analytics_storage']) {
    assert.equal(JSON.stringify(c).includes('"' + forbidden + '"'), false);
  }
  // The sole listener drops background timings. No SPA/history observers,
  // account storage, global gtag bridge or native calls.
  assert.deepEqual(source.match(/.*addEventListener[^\n]*/g)?.map(s => s.trim()),
    ["document.addEventListener('visibilitychange', function () {",
      "window.addEventListener('chessever-arrival-ready', loadTag, { once: true });"]);
  assert.doesNotMatch(source, /pushState|replaceState|localStorage|sessionStorage|window\.gtag|AnalyticsService\./);
});

test('stream prerequisites are documented, not simulated as a client setting', () => {
  const doc = readFileSync(new URL('../../docs/web_analytics.md', import.meta.url), 'utf8');
  for (const flag of ['streamEnabled', 'scrollsEnabled', 'outboundClicksEnabled',
    'siteSearchEnabled', 'videoEngagementEnabled', 'fileDownloadsEnabled',
    'pageChangesEnabled', 'formInteractionsEnabled']) {
    assert.ok(doc.includes('`' + flag + ': false`'));
  }
});

test('the chessever.com/webapp mount reports as itself, scoped to its path', () => {
  const b = boot('https://chessever.com/webapp/broadcast/private-event');
  b.arrive();
  assert.equal(b.scripts.length, 1);
  const c = b.commands();
  assert.equal(c[3][2].page_location, 'https://chessever.com/webapp/');
  assert.equal(c[3][2].cookie_domain, 'none');
  assert.equal(c[3][2].cookie_path, '/webapp/');
  assert.equal(JSON.stringify(c).includes('private-event'), false);
});

const hits = b => b.commands().filter(x => x[0] === 'event');
const views = b => hits(b).filter(x => x[1] === 'page_view').map(x => x[2].page_name);

test('directory to first board measures one elapsed duration with fixed labels only', () => {
  for (const [elapsed, bucket] of [
    [0, 'under_1s'], [999.9, 'under_1s'], [1000, '1_to_2s'], [2000, '2_to_3s'],
    [3000, '3_to_5s'], [5000, '5_to_10s'], [10000, '10_to_20s'], [59999, '20_to_60s'],
  ]) {
    let clock = 0;
    const b = boot('https://chessever.com/events?filter=all', {
      window: { innerWidth: 390, performance: { now: () => clock } },
    });
    const send = b.window.chesseverEventBoard;
    assert.equal(send('ready'), false);
    assert.equal(send('start'), true);
    b.location.href = 'https://chessever.com/events/PRIVATE/games';
    b.window.chesseverWebEvent('page_view', 'navigate');
    clock = elapsed;
    assert.equal(send('ready', { slug:'PRIVATE', board_ms:123 }), true);
    assert.equal(send('ready'), false);
    b.window.chesseverWebEvent('event_first_board', 'event');
    assert.deepEqual(hits(b).slice(2), [['event', 'event_first_board', {
      send_to: id, page_name: 'event_games', device_layout: 'compact',
      page_title: 'ChessEver | event_games', page_referrer: '',
      page_location: 'https://chessever.com/event_games',
      placement: 'event', board_ms: Math.floor(elapsed), board_delay: bucket, board_order: 'board_first',
    }]]);
  }
});

test('first board cancels stale, hidden, blocked and abandoned attempts', () => {
  let clock = 100;
  const b = boot('https://chessever.com/webapp/events', {
    window: { performance: { now: () => clock } },
  });
  const send = b.window.chesseverEventBoard;
  const initial = hits(b);
  for (const invalid of [null, ['start'], {}, 'unknown', 'ready', 'cancel']) {
    assert.equal(send(invalid), false);
  }
  for (const delay of [60000, -1, Infinity, NaN]) {
    clock = 100;
    assert.equal(send('start'), true);
    clock += delay;
    assert.equal(send('ready'), false);
  }
  clock = 100;
  for (const [object, field, blocked, restored] of [
    [b.navigator, 'globalPrivacyControl', true, false],
    [b.navigator, 'doNotTrack', '1', '0'],
    [b.window, 'ga-disable-' + id, true, false],
    [b.document, 'hidden', true, false],
    [b.location, 'search', '?q=PRIVATE', ''],
  ]) {
    assert.equal(send('start'), true);
    object[field] = blocked;
    assert.equal(send('ready'), false);
    assert.equal(send('start'), false);
    object[field] = restored;
    assert.equal(send('ready'), false);
  }
  assert.equal(send('start'), true);
  send('cancel');
  assert.equal(send('ready'), false);
  assert.deepEqual(hits(b), initial);
  assert.equal(boot('https://chessever.com/events?q=PRIVATE').window.chesseverEventBoard, undefined);
  assert.equal(boot('https://uat.app.chessever.com/events').window.chesseverEventBoard, undefined);
});

test('first board includes the initial detail time and never sends partial data', () => {
  let clock = 1700;
  const b = boot('https://chessever.com/events', { window: { performance: { now: () => clock } } });
  const send = b.window.chesseverEventBoard;
  send('start');
  clock += 390;
  send('details');
  clock += 250;
  send('details');
  assert.equal(hits(b).length, 1);
  clock += 170;
  send('ready');
  const first = hits(b).at(-1);
  assert.equal(first[1], 'event_first_board');
  assert.equal(first[2].board_ms, 810);
  assert.equal(first[2].detail_ms, 390);
  assert.equal(first[2].board_order, 'details_first');
  send('start');
  clock += 100;
  send('ready');
  assert.equal(hits(b).at(-1)[2].detail_ms, undefined);
  assert.equal(hits(b).at(-1)[2].board_order, 'board_first');
  assert.equal(send('details'), false);
  send('start');
  b.navigator.doNotTrack = '1';
  send('details');
  b.navigator.doNotTrack = '0';
  send('ready');
  assert.equal(hits(b).length, 3);
});

test('detail failures record only fixed outcomes and bounded elapsed time', () => {
  let clock = 210;
  const b = boot('https://chessever.com/events', { window: { performance: { now: () => clock } } });
  const send = b.window.chesseverEventBoard;
  for (const [signal, outcome] of [['detailError', 'detail_error'], ['detailTimeout', 'detail_timeout']]) {
    send('start');
    clock += 48000;
    send(signal, { error: 'PRIVATE' });
    assert.equal(send(signal), false);
    assert.equal(send('ready'), false);
    assert.deepEqual(hits(b).at(-1), ['event', 'event_board_failed', {
      send_to: id, page_name: 'events', device_layout: 'wide',
      page_title: 'ChessEver | events', page_referrer: '',
      page_location: 'https://chessever.com/events',
      placement: 'event', elapsed_ms: 48000, failure_kind: outcome,
    }]);
  }
  send('start');
  b.navigator.globalPrivacyControl = true;
  assert.equal(send('detailTimeout'), false);
  b.navigator.globalPrivacyControl = false;
  send('start');
  clock += 60000;
  assert.equal(send('detailError'), false);
  assert.equal(hits(b).length, 3);
});

for (const root of ['https://chessever.com/', 'https://chessever.com/webapp/']) {
  test('Flutter document, SPA transitions and Back on ' + root, () => {
    const b = boot(root + '?tab=current');
    const send = b.window.chesseverWebEvent;
    function go(path, mode = 'navigate') {
      b.location.href = root + path;
      send('page_view', mode);
    }
    go('?tab=current', 'sync');
    go('?tab=current');
    go('events/PRIVATE/games');
    go('games/PRIVATE_A');
    go('games/PRIVATE_A?flip=1', 'sync');
    go('analysis?fen=PRIVATE', 'sync');
    go('games/PRIVATE_A', 'sync');
    go('games/PRIVATE_B');
    go('player/PRIVATE_OLD/1234');
    go('player/PRIVATE_NEW/1234/overview');
    go('player/PRIVATE_OTHER/5678');
    go('games/PRIVATE_B');
    go('games/PRIVATE_B', 'new');
    go('news/1234/PRIVATE');
    go('news/1234/PRIVATE_OTHER');
    go('analysis?explorer=1');
    go('analysis?editor=1');
    assert.deepEqual(views(b), ['home_current', 'event_games', 'game', 'game',
      'player_overview', 'player_overview', 'game', 'game', 'article', 'opening_explorer', 'board_editor']);
    assert.equal(hits(b)[1][2].source_page, 'home_current');
    assert.equal(hits(b).filter(x => x[1] === 'article_open').length, 1);
    assert.equal(hits(b).filter(x => x[1] === 'explorer_open').length, 1);
    for (const [, , fields] of hits(b)) {
      assert.equal(fields.page_location, root + fields.page_name);
      assert.equal(fields.page_referrer, '');
      assert.equal(fields.send_to, id);
    }
    assert.doesNotMatch(JSON.stringify(b.commands()), /PRIVATE|1234|5678/);
  });

  test('blocked arrivals stay disabled after cleanup on ' + root, () => {
    for (const part of ['auth/callback', 'checkout/return', '?tab=current&code=PRIVATE',
      'events?q=PRIVATE', 'analysis?fen=PRIVATE', 'analysis?explorer=1#PRIVATE',
      '?utm_campaign=PRIVATE&email=PRIVATE']) {
      const b = boot(root + part);
      b.location.href = root;
      assert.equal(b.window.chesseverWebEvent, undefined, part);
      assert.equal(b.scripts.length, 0);
      assert.deepEqual(b.commands(), []);
    }
  });
}

test('campaign tags and other harmless address parts are dropped, the visit is counted', () => {
  for (const [part, name] of [
    ['?utm_source=PRIVATE&utm_campaign=PRIVATE&fbclid=PRIVATE&gclid=PRIVATE', 'home'],
    ['?tab=past&utm_source=PRIVATE', 'home_past'],
    ['?tab=PRIVATE', 'home'],
    ['?tab=past&tab=past', 'home'],
    ['events/PRIVATE/games?tour=PRIVATE', 'event_games'],
    ['events/PRIVATE/games?tab=standings&tour=PRIVATE&round=PRIVATE', 'event_standings'],
    ['?utm_source=PRIVATE&utm_campaign=PRIVATE%20PRIVATE', 'home'],
    ['games/PRIVATE?tour=PRIVATE&round=PRIVATE&ply=12', 'game'],
    ['player/PRIVATE/1234/games?color=white&eco=B90&result=win&time=blitz', 'player_games'],
    ['chess-players/country/PRIVATE?scope=all&page=2', 'country'],
    ['premium?view=plans', 'premium'],
  ]) {
    const b = boot('https://chessever.com/' + part);
    assert.deepEqual(views(b), [name], part);
    b.window.chesseverWebEvent('game_select', 'event');
    assert.equal(hits(b).at(-1)[1], 'game_select', part);
    b.arrive();
    assert.equal(b.scripts.length, 1);
    assert.equal(b.scripts[0].referrerPolicy, 'no-referrer');
    assert.doesNotMatch(JSON.stringify([b.commands(), b.scripts]), /PRIVATE|utm|clid|tour=|B90/, part);
  }
});

test('country views, selections and checkout use only public FIDE codes, with no receipt inferred', () => {
  const b = boot('https://chessever.com/chess-players/country/uzbekistan');
  const send = b.window.chesseverWebEvent;
  send('page_view', 'sync');
  send('tab_select', 'countryRankings', 'UZB');
  b.location.pathname += '/games';
  send('page_view', 'navigate');
  send('page_view', 'navigate');
  for (const event of ['game_select', 'paywall_view', 'begin_checkout', 'purchase']) {
    send(event, 'countryRankings', 'UZB');
  }
  assert.deepEqual(views(b), ['country', 'country_games']);
  assert.deepEqual(hits(b).map(hit => hit[1]),
    ['page_view', 'tab_select', 'page_view', 'game_select', 'paywall_view', 'begin_checkout']);
  for (const [, , fields] of hits(b)) {
    assert.equal(fields.entry_source, 'country_rankings');
    assert.equal(fields.federation_code, 'UZB');
  }
  assert.equal(hits(b)[2][2].source_page, 'country');
  for (const [slug, code] of [['scotland', 'SCO'], ['wales', 'WLS'], ['PRIVATE', undefined]]) {
    const arrival = boot('https://chessever.com/chess-players/country/' + slug + '/games');
    assert.deepEqual(views(arrival), ['country_games']);
    assert.equal(hits(arrival)[0][2].federation_code, code);
  }
  for (const bad of ['PRIVATE', 'ZZZ', {code: 'SCO'}, ['SCO']]) {
    send('game_select', 'countryRankings', bad);
    assert.equal(hits(b).at(-1)[2].federation_code, undefined);
  }
  send('paywall_view', 'premium', 'UZB');
  assert.equal(hits(b).at(-1)[2].entry_source, undefined);
  const count = hits(b).length;
  b.navigator.doNotTrack = '1';
  send('begin_checkout', 'countryRankings', 'UZB');
  assert.equal(hits(b).length, count);
});

test('only fixed Dart event and placement labels and responsive context reach GA', () => {
  const b = boot('https://chessever.com/', { window: {innerWidth: 390, innerHeight: 780} });
  const send = b.window.chesseverWebEvent;
  const dart = readFileSync(new URL('../../lib/web/web_analytics.dart', import.meta.url), 'utf8');
  const labels = Array.from(dart.matchAll(/\w+\('([a-z_]+)'\)/g), m => m[1]);
  assert.ok(labels.length >= 50);
  for (const name of labels) send(name, 'board', { user_id: 'PRIVATE' });
  assert.deepEqual(hits(b).slice(1).map(x => x[1]), labels);
  for (const [, , fields] of hits(b).slice(1)) {
    assert.deepEqual(fields, { send_to: id, page_name: 'home', page_referrer: '',
      page_title: 'ChessEver | home', page_location: 'https://chessever.com/home',
      placement: 'board', device_layout: 'compact' });
  }
  const initial = b.commands();
  send('web_app_ready', 'shell');
  send('page_view', 'PRIVATE');
  for (const bad of ['PRIVATE', null, ['board'], { toString: () => 'board' }]) {
    send('game_select', bad);
    send(bad, 'board');
  }
  b.location.search = '?q=PRIVATE';
  send('game_select', 'board');
  b.location.search = '';
  b.navigator.globalPrivacyControl = true;
  send('game_select', 'board');
  assert.deepEqual(b.commands(), initial);
  b.navigator.globalPrivacyControl = false;
  b.window.innerWidth = 850;
  b.window.innerHeight = 420;
  send('search_open', 'dock');
  assert.equal(hits(b).at(-1)[2].device_layout, 'compact');
  b.window.innerWidth = 1440;
  send('search_open', 'sidebar');
  assert.equal(hits(b).at(-1)[2].device_layout, 'wide');
  assert.equal(b.commands()[3][2].cookie_domain, 'none');
});

test('all migrated site pages have fixed virtual names', () => {
  const model = readFileSync(new URL('../../lib/desktop/site_pages/site_page_model.dart', import.meta.url), 'utf8');
  const paths = [...model.split('enum SitePage {')[1].split(';')[0].matchAll(/'(\/[^']+)'/g)];
  assert.ok(paths.length >= 20);
  for (const [, path] of paths) {
    assert.deepEqual(views(boot('https://chessever.com' + path)), [path.slice(1).replace(/[-/]/g, '_')]);
  }
});

for (const host of ['app.chessever.com', 'legacy-app.chessever.com', 'uat.app.chessever.com']) {
  test('Access-protected ' + host + ' never installs any GA hooks', () => {
    for (const path of ['/', '/?tab=current', '/games/PRIVATE', '/webapp/']) {
      const b = boot('https://' + host + path);
      assert.deepEqual(b.scripts, []);
      assert.deepEqual(b.commands(), []);
      assert.equal(b.window.chesseverAppOffer, undefined);
      assert.equal(b.window.chesseverWebEvent, undefined);
      assert.equal(b.window.__chesseverWebAnalyticsStarted, undefined);
    }
  });
}

test('other origins remain disabled', () => {
  assert.deepEqual(boot('https://www.chessever.com/webapp/').commands(), []);
});

test('event panels, game rounds and collection sections are distinct from opens', () => {
  const b = boot('https://chessever.com/events/PRIVATE/games');
  for (const route of ['events/PRIVATE/games?tab=standings', 'events/PRIVATE/players?tab=roster',
    'events/PRIVATE/player-standings', 'events/PRIVATE/bracket', 'events/PRIVATE/board-prizes', 'events/PRIVATE/roster', 'events/PRIVATE/standings',
    'broadcast/PRIVATE/123', 'broadcast/PRIVATE/123/round/XYZ',
    'collections/PRIVATE', 'collections/PRIVATE?tab=games', 'collections/SECOND?tab=games']) {
    b.location.href = 'https://chessever.com/' + route;
    b.window.chesseverWebEvent('page_view', 'navigate');
  }
  assert.deepEqual(views(b), ['event_games', 'event_standings', 'event_roster',
    'event_player_standings', 'event_bracket', 'event_board_prizes', 'event_roster', 'event_standings',
    'event_games', 'collection', 'collection_games', 'collection_games']);
  assert.equal(hits(b).filter(x => x[1] === 'collection_open').length, 2);
  assert.doesNotMatch(JSON.stringify(b.commands()), /PRIVATE|123|XYZ|SECOND/);
});

test('account changes update GA before subsequent hits without replaying page views', () => {
  const b = boot();
  const set = b.window.chesseverWebAccount;
  const send = b.window.chesseverWebEvent;
  const a = 'a'.repeat(64), other = 'b'.repeat(64);
  for (const bad of [null, undefined, 'guest', 'test@example.org',
    '12345678-1234-4123-8123-123456789abc', 'x'.repeat(64), [a]]) set(bad);
  assert.equal(b.commands().length, 5);
  set(a);
  set(a);
  send('web_app_ready', 'shell');
  set(other);
  send('navigation_click', 'sidebar');
  set(null);
  set(null);
  send('logout', 'account');
  assert.deepEqual(b.commands().slice(5).map(c => c.slice(0,2)), [
    ['set', {user_id:a}], ['event','web_app_ready'], ['set', {user_id:other}],
    ['event','navigation_click'], ['set', {user_id:null}], ['event','logout'],
  ]);
  for (const c of b.commands().filter(c => c[0] === 'event')) {
    assert.equal('user_id' in c[2], false);
  }
});

test('suppressed navigation can clear identity but cannot assign a new ID', () => {
  const b = boot();
  const first = '1'.repeat(64), next = '2'.repeat(64);
  b.window.chesseverWebAccount(first);
  b.location.search = '?q=private';
  b.window.chesseverWebAccount(null);
  b.window.chesseverWebAccount(next);
  assert.deepEqual(b.commands().slice(5), [['set',{user_id:first}],['set',{user_id:null}]]);
  b.location.search = '';
  b.window.chesseverWebEvent('navigation_click','sidebar');
  assert.deepEqual(b.commands().at(-2), ['set',{user_id:next}]);
  for (const b of [boot('https://chessever.com/auth'), boot('https://legacy-app.chessever.com/'),
    boot(undefined,{navigator:{globalPrivacyControl:true}})]) {
    assert.equal(b.window.chesseverWebAccount, undefined);
  }
});

test('web_app_ready carries only fixed boot-timing buckets', () => {
  const b = boot('https://chessever.com/', {
    window: {
      __chesseverFirstFrameAt: 2400.7,
      __chesseverBootTimings: { fs: 120, sqlite: 640, supabase: 70000, extra: 5 },
      performance: {
        now: () => 3100,
        getEntriesByType: type => type === 'navigation' ? [{ responseStart: 180 }]
          : [{ name: 'https://chessever.com/main.dart.5daeaa89.wasm', transferSize: 0, decodedBodySize: 9 }],
      },
    },
  });
  b.window.chesseverWebEvent('web_app_ready', 'shell');
  const [, name, fields] = b.commands().at(-1);
  assert.equal(name, 'web_app_ready');
  assert.equal(fields.boot_ttfb, 'under_250ms');
  assert.equal(fields.boot_first_frame, '2_to_3s');
  assert.equal(fields.boot_routed, '3_to_5s');
  assert.equal(fields.boot_fs, 'under_250ms');
  assert.equal(fields.boot_sqlite, '500ms_to_1s');
  assert.equal(fields.boot_cache, 'warm');
  // Out of range and unknown keys are dropped; nothing raw is sent.
  assert.equal(Object.hasOwn(fields, 'boot_supabase'), false);
  assert.equal(Object.hasOwn(fields, 'extra'), false);
  const buckets = new Set(['under_250ms', '250_to_500ms', '500ms_to_1s', '1_to_2s', '2_to_3s', '3_to_5s',
    '5_to_10s', '10_to_20s', '20_to_60s', 'warm', 'cold']);
  for (const [key, value] of Object.entries(fields)) {
    if (key.startsWith('boot_')) assert.ok(buckets.has(value), key + '=' + value);
  }
});

test('a boot that started hidden reports no timings', () => {
  const b = boot('https://chessever.com/', {
    document: { hidden: true },
    window: { performance: { now: () => 100, getEntriesByType: () => [] } },
  });
  b.window.chesseverWebEvent('web_app_ready', 'shell');
  const fields = b.commands().at(-1)[2];
  assert.deepEqual(Object.keys(fields).filter(key => key.startsWith('boot_')), []);
});
