import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import worker from '../../web_worker/index.js';
import { eventDocument, eventSummary } from '../../web_worker/events_ssr.js';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const ctx = { waitUntil() {} };

// Model the existing mounted base rewrite for Node.
globalThis.HTMLRewriter = class {
  on(selector, handler) {
    assert.equal(selector, 'base');
    this.handler = handler;
    return this;
  }

  transform(response) {
    const { handler } = this;
    return new Response(new ReadableStream({
      async start(controller) {
        let html = await response.text();
        handler.element({ setAttribute: (_, href) => {
          html = html.replace(/<base href="[^"]*">/, `<base href="${href}">`);
        } });
        controller.enqueue(new TextEncoder().encode(html));
        controller.close();
      },
    }), response);
  }
};

function fixture(upstream, apex = false, website = () => new Response(null, { status: 503 })) {
  const calls = { assets: [], api: [] };
  return { calls, env: {
    WEB_APEX_CUTOVER: apex ? '1' : '0',
    ASSETS: { fetch: (request) => {
      calls.assets.push(request);
      return new Response(shell, { headers: { 'Content-Type': 'text/html', ETag: '"shell"' } });
    } },
    RANKINGS_SITE: { fetch: (request) => {
      if (request.headers.get('Accept') === 'text/html') return website(request);
      calls.api.push(request);
      return upstream(request);
    } },
  } };
}

const detail = {
  card: { slug: 'world-championship', title: 'World <Championship>', state: 'live', location: 'City & Hall' },
  sections: ['about', 'games', 'players', 'schedule'], initialSection: 'games', coverage: ['standings'],
  entries: [{ title: '</script><script>alert(1)</script>', description: 'Event summary' }],
};

for (const [panel, tab] of [
  ['bracket', 'bracket'], ['board-prizes', 'board-prizes'], ['player-standings', 'players'],
]) {
  test(`the ${panel} path loads Games coverage and keeps its canonical URL`, async () => {
    const { calls, env } = fixture(() => Response.json(detail), true);
    const path = `https://chessever.com/events/world-championship/${panel}`;
    const response = await worker.fetch(new Request(path + '?tour=open&round=R1', {
      headers: { Accept: 'text/html' },
    }), env, ctx);
    assert.equal(response.headers.get('Link'), `<${path}?tour=open>; rel="canonical"`);
    assert.equal(calls.api[0].url, `https://chessever.com/api/events/detail?slug=world-championship&section=games&tour=open&round=R1&tab=${tab}`);
  });
}

function breadcrumbs(html) {
  return JSON.parse(html.match(/<script type="application\/ld\+json">([^<]+)<\/script>/)[1]);
}

for (const [name, origin, mount, apex] of [
  ['app', 'https://app.chessever.com', '', false],
  ['legacy mount', 'https://chessever.com', '/webapp', false],
  ['apex', 'https://chessever.com', '', true],
]) {
  test(`renders a direct event document on the ${name}`, async () => {
    const { calls, env } = fixture(() => Response.json(detail), apex);
    const response = await worker.fetch(new Request(
      `${origin}${mount}/events/world-championship/standings?edition=2026&tour=qfkdt8mn&round=Rd2`, {
        headers: { Accept: 'text/html', Cookie: 'session=private', 'If-None-Match': '"shell"' },
      }), env, ctx);
    const html = await response.text();
    assert.equal(response.headers.get('Cache-Control'), 'no-store, no-transform');
    assert.equal(response.headers.get('ETag'), null);
    assert.equal(response.headers.get('Document-Isolation-Policy'), 'isolate-and-credentialless');
    assert.equal(calls.assets[0].headers.get('If-None-Match'), null);
    assert.equal(calls.api.length, 1);
    assert.equal(calls.api[0].headers.get('Cookie'), null);
    assert.equal(calls.api[0].url, 'https://chessever.com/api/events/detail?slug=world-championship&section=games&edition=2026&tour=qfkdt8mn&round=Rd2&tab=standings');
    if (mount) assert.match(html, /<base href="\/webapp\/">/);
    assert.match(html, /<h1>World &lt;Championship&gt;<\/h1>/);
    assert.match(html, /Live · City &amp; Hall/);
    assert.equal(response.headers.get('Link'), '<https://chessever.com/events/world-championship/standings?edition=2026&tour=qfkdt8mn>; rel="canonical"');
    assert.deepEqual(breadcrumbs(html), {
      '@context': 'https://schema.org',
      '@type': 'BreadcrumbList',
      itemListElement: [
        { '@type': 'ListItem', position: 1, name: 'ChessEver', item: 'https://chessever.com/' },
        { '@type': 'ListItem', position: 2, name: 'Chess Events', item: 'https://chessever.com/events' },
        { '@type': 'ListItem', position: 3, name: detail.card.title, item: 'https://chessever.com/events/world-championship?edition=2026&tour=qfkdt8mn' },
        { '@type': 'ListItem', position: 4, name: 'Standings', item: 'https://chessever.com/events/world-championship/standings?edition=2026&tour=qfkdt8mn' },
      ],
    });
    assert.match(html, /href="events\/world-championship\/standings\?edition=2026&amp;tour=qfkdt8mn" aria-current="page">Standings/);
    assert.doesNotMatch(html, />Players<\/a>|<script>alert\(1\)/);
    assert.ok(html.indexOf('{{flutter_bootstrap_js}}') < html.indexOf('<h1>World'));
    assert.deepEqual(JSON.parse(html.match(/id="events-bootstrap"[^>]*>([^<]+)<\/script>/)[1]), detail);
  });

  test(`the ${name} links public event records and renders scores and round links without Flutter`, async () => {
    const { calls, env } = fixture((request) => {
      const section = new URL(request.url).searchParams.get('section');
      const entries = {
        players: [{ title: 'A & B', group: 'roster', description: '2580' }],
        results: [{ title: 'A & B', group: 'standings', cells: ['1', 'A & B', '7½'] }],
        schedule: [{ title: 'Round 2', group: 'schedule', round: 'R2', cells: ['2026-12-15', '12:00 UTC', 'Round 2'] }],
      };
      return Response.json({ ...detail, sections: [...detail.sections, 'results'],
        coverage: section === 'games' ? ['bracket'] : [], tour: 'Open', rounds: [{ id: 'R2' }], hasPlayerRoster: true,
        entries: entries[section] ?? [], initialSection: 'about' });
    }, apex);
    const base = `${origin}${mount}/events/world-championship`;
    const read = async (suffix) => {
      const response = await worker.fetch(new Request(`${base}${suffix}?edition=2026&tour=Open`), env, ctx);
      const canonical = suffix === '/results' ? '/standings' : suffix;
      assert.equal(response.headers.get('Link'), `<https://chessever.com/events/world-championship${canonical}?edition=2026&tour=Open>; rel="canonical"`);
      return (await response.text()).match(/<main>([\s\S]*?)<\/main>/)[1];
    };
    const html = await read('');
    const tabs = html.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
    assert.match(tabs, />Standings</);
    assert.doesNotMatch(tabs, />Players<|\/results/);
    assert.match(html, /\/players\?edition=2026&amp;tour=Open">View roster/);
    assert.match(html, /\/results\?edition=2026&amp;tour=Open">View results/);
    assert.match(await read('/players'), /2580/);
    assert.match(await read('/results'), /<td>1<\/td><td>A &amp; B<\/td><td>7½/);
    assert.match(await read('/schedule'), /2026-12-15<\/td><td>12:00 UTC<\/td>.*\/games\?edition=2026&amp;tour=Open&amp;round=R2">Round 2<\/a>/);
    assert.match(html, /\/bracket\?edition=2026&amp;tour=Open">Bracket/);
    assert.deepEqual(calls.api.map(r => new URL(r.url).searchParams.get('section')),
      [null, 'games', 'players', 'games', 'results', 'games', 'schedule', 'games']);
  });
}

test('live and past events keep one crawlable player list outside the Standings tab', async () => {
  for (const state of ['live', 'past']) {
    for (const [section, roster] of [[true, false], [false, true], [true, true], [false, false]]) {
      const { env } = fixture(() => Response.json({
        ...detail, card: { ...detail.card, state }, hasPlayerRoster: roster,
        sections: section ? detail.sections : ['about', 'games'],
        coverage: ['standings', 'players'],
      }), true);
      const response = await worker.fetch(new Request(championship + '?edition=2026&tour=Open',
        { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
      const main = (await response.text()).match(/<main>([\s\S]*?)<\/main>/)[1];
      const tabs = main.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
      assert.match(tabs, /\/standings\?.*?>Standings</);
      assert.doesNotMatch(tabs, /\/players/);
      const href = 'href="events/world-championship/players?edition=2026&amp;tour=Open"';
      assert.equal(main.split(href).length - 1, section || roster ? 1 : 0);
      assert.match(main, /\/player-standings\?.*?>Player Standings</);
    }
  }
});

test('event records link only supported Games panels and leave navigation unchanged', async () => {
  const panels = [['bracket', 'bracket'], ['board-prizes', 'board-prizes'], ['player-standings', 'players']];
  for (const coverage of [[], ['bracket'], ['board-prizes', 'players'], ['standings', 'unknown']]) {
    const { calls, env } = fixture(() => Response.json({ ...detail, coverage }), true);
    const response = await worker.fetch(new Request(championship + '/games?edition=2026&tour=Open&round=R1',
      { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
    const html = await response.text();
    const main = html.match(/<main>([\s\S]*?)<\/main>/)[1];
    const tabs = main.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
    for (const [view, tab] of panels) {
      const href = `href="events/world-championship/${view}?edition=2026&amp;tour=Open"`;
      assert.equal(main.split(href).length - 1, coverage.includes(tab) ? 1 : 0, view);
      assert.ok(!tabs.includes(href));
    }
    assert.doesNotMatch(main, /tab=|\/unknown/);
    assert.equal(calls.api.length, 1);
  }
});

test('partial event pages link each supported destination once across event stages', async () => {
  for (const state of ['upcoming', 'current', 'live', 'past']) {
    const page = {
      ...detail, card: { ...detail.card, state }, initialSection: 'about',
      sections: ['about', 'games', 'schedule', 'news'],
      edition: '2026', tour: 'Open', rounds: [], hasPlayerRoster: true,
      coverage: ['bracket'],
    };
    const { env, calls } = fixture(request => Response.json(
      request.url.includes('section=games')
        ? { ...page, sections: [...page.sections, 'results'], coverage: ['standings', 'board-prizes', 'players'] } : page
    ), true);
    const response = await worker.fetch(new Request(championship + '?edition=2026&tour=Open',
      { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
    const html = await response.text();
    const main = html.match(/<main>([\s\S]*?)<\/main>/)[1];
    const tabs = main.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
    assert.doesNotMatch(tabs, /\/(players|standings|bracket|board-prizes|player-standings)\?/);
    for (const view of [...page.sections, 'results', 'players', 'standings', 'bracket', 'board-prizes', 'player-standings']) {
      const href = `href="events/world-championship/${view}?edition=2026&amp;tour=Open"`;
      assert.equal(main.split(href).length - 1, 1, `${state} /${view}`);
    }
    assert.equal(calls.api.length, 2);
    assert.deepEqual(JSON.parse(html.match(/id="events-bootstrap"[^>]*>([^<]+)<\/script>/)[1]), page);
  }
});

test('a failed coverage lookup keeps known links without inventing panels', async () => {
  const { env } = fixture(request => request.url.includes('section=games')
    ? new Response(null, { status: 503 })
    : Response.json({ ...detail, coverage: ['board-prizes'], sections: ['about', 'games'] }), true);
  const html = await (await worker.fetch(new Request(championship,
    { headers: { 'User-Agent': 'Googlebot' } }), env, ctx)).text();
  const main = html.match(/<main>([\s\S]*?)<\/main>/)[1];
  assert.match(main, /\/board-prizes"/);
  assert.match(main, /\/standings"/);
  assert.doesNotMatch(main, /\/(players|results|bracket|player-standings)"/);
});

test('event landing pages use only matching Games coverage and keep the original bootstrap', async () => {
  const page = { ...detail, initialSection: 'about', coverage: [], tour: 'Open', edition: '2026' };
  for (const change of [{}, { tour: 'Other' }, { edition: '2025' }, { card: { slug: 'other' } }, null]) {
    const { calls, env } = fixture(request => {
      if (!request.url.includes('section=games')) return Response.json(page);
      if (!change) return new Response(null, { status: 503 });
      return Response.json({ ...page, coverage: ['bracket', 'board-prizes', 'players'], ...change });
    }, true);
    const response = await worker.fetch(new Request(championship,
      { headers: { 'User-Agent': 'Googlebot', Cookie: 'session=private' } }), env, ctx);
    const html = await response.text();
    assert.equal(calls.api.length, 2);
    assert.equal(calls.api[1].headers.get('Cookie'), null);
    assert.equal(calls.api[1].url, 'https://chessever.com/api/events/detail?slug=world-championship&section=games&tour=Open&edition=2026');
    assert.deepEqual(JSON.parse(html.match(/id="events-bootstrap"[^>]*>([^<]+)<\/script>/)[1]), page);
    for (const view of ['bracket', 'board-prizes', 'player-standings']) {
      assert.equal(html.includes(`href="events/world-championship/${view}"`), !!change && !Object.keys(change).length);
    }
  }
});

test('player lists and coverage links keep their own canonical when Games supplies the metadata', async t => {
  modelMetadata(t, championship + '/games', []);
  const { env } = fixture(() => Response.json(detail), true, publicHtml);
  for (const view of ['players', 'bracket', 'board-prizes', 'player-standings']) {
    const url = championship + '/' + view;
    const response = await worker.fetch(new Request(url, { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
    assert.equal(response.headers.get('Link'), `<${url}>; rel="canonical"`);
    assert.ok((await response.text()).includes(`<link rel="canonical" href="${url}">`));
  }
});

test('renders filtered directory links and pagination', async () => {
  const { calls, env } = fixture(() => Response.json({
    groups: [{ title: 'Past', cards: [detail.card] }], nextPage: 3,
  }));
  const response = await worker.fetch(new Request(
    'https://app.chessever.com/events?filter=major&status=past&q=Open+Championship&date=2026-12-15&page=02'), env, ctx);
  assert.equal(calls.api[0].url, 'https://chessever.com/api/events/directory?filter=all&view=timeline&q=Open+Championship&date=2026-12-15&status=past&page=2');
  const html = await response.text();
  assert.match(html, /<h1>Events<\/h1>/);
  assert.match(html, /href="events\/world-championship"/);
  assert.match(html, /page=3">Next page/);
  assert.match(html, /page=1">Previous page/);
  assert.equal(response.headers.get('Link'), '<https://chessever.com/events>; rel="canonical"');
  assert.deepEqual(breadcrumbs(html).itemListElement.map(({ name }) => name), ['ChessEver', 'Chess Events']);
});

test('directory bootstrap matches Flutter and keeps API switches out of visitor links', async () => {
  for (const query of ['', '?filter=hubs', '?filter=fide&status=upcoming&month=2027-02']) {
    const { calls, env } = fixture(() => Response.json({ groups: [] }));
    const response = await worker.fetch(new Request('https://app.chessever.com/events' + query), env, ctx);
    const html = await response.text();
    const full = query.includes('fide');
    assert.deepEqual(Object.fromEntries(new URL(calls.api[0].url).searchParams), {
      filter: full ? 'fide' : 'all', view: 'timeline', page: '0',
      status: full ? 'upcoming' : 'current',
      ...(full ? { include: 'broadcasts', month: '2027-02' } : {}),
    });
    assert.match(html, /Major Events/);
    assert.match(html, /All Events/);
    assert.match(html, /Upcoming/);
    assert.doesNotMatch(html, /Event Hub|Full FIDE Calendar|href="events[^"]*(?:include=|view=)/);
  }
});

test('the upcoming directory links directly to broadcast standings', async () => {
  const { env } = fixture(() => Response.json({
    view: 'timeline', groups: [{ title: 'Upcoming', cards: [
      { ...detail.card, state: 'upcoming', groupIds: ['cup'] },
    ] }],
  }), true);
  const response = await worker.fetch(new Request('https://chessever.com/events?status=upcoming',
    { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
  assert.match(await response.text(), /href="events\/world-championship\/standings">Event standings</);
});

test('a scheduled broadcast links Results and Standings outside the tab strip', async () => {
  const { env } = fixture(() => Response.json({
    ...detail, card: { ...detail.card, state: 'upcoming' },
    sections: [...detail.sections, 'results'], entries: [],
  }), true);
  const url = 'https://chessever.com/events/world-championship';
  const response = await worker.fetch(new Request(url), env, ctx);
  const html = await response.text();
  assert.match(html, /href="events\/world-championship\/players">Players/);
  const tabs = html.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
  assert.doesNotMatch(tabs, /\/standings|\/results/);
  assert.match(html, /href="events\/world-championship\/results">View results</);
  assert.match(html, /href="events\/world-championship\/standings">Event standings</);
  const direct = await worker.fetch(new Request(url + '/results'), env, ctx);
  assert.equal(direct.status, 200);
  assert.equal(direct.headers.get('Link'), `<${url}/results>; rel="canonical"`);
});

test('published Results stay in navigation across sections with or without Standings', async () => {
  for (const standings of [false, true]) {
    const { env } = fixture(() => Response.json({
      ...detail, sections: [...detail.sections, 'results'], coverage: standings ? ['standings'] : [],
      hasPublishedResults: true, entries: [],
    }), true);
    for (const page of ['about', 'schedule', 'games', 'results']) {
      const html = await (await worker.fetch(new Request(championship + '/' + page), env, ctx)).text();
      const tabs = html.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
      assert.ok(tabs.includes('/results"'));
      assert.equal(tabs.includes('aria-current="page">Results'), page === 'results');
    }
  }
});

test('upcoming standings are discoverable before rounds and keep their own canonical', async t => {
  modelMetadata(t, championship + '/games', []);
  const { env, calls } = fixture(() => Response.json({
    ...detail, card: { ...detail.card, state: 'upcoming' }, coverage: [], rounds: [],
    entries: [{ title: 'Unrelated row' }],
  }), true, publicHtml);
  const get = suffix => worker.fetch(new Request(championship + suffix,
    { headers: { 'User-Agent': 'Googlebot' } }), env, ctx);
  const about = await (await get('/about?edition=2026&tour=Open')).text();
  assert.match(about, /href="events\/world-championship\/standings\?edition=2026&amp;tour=Open"/);
  const response = await get('/standings');
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Link'), `<${championship}/standings>; rel="canonical"`);
  const html = await response.text();
  assert.ok(html.includes(`<link rel="canonical" href="${championship}/standings">`));
  const main = html.match(/<main>([\s\S]*?)<\/main>/)[1];
  assert.match(main, /Standings will be available after the event starts[.]/);
  assert.match(main, /<svg aria-hidden="true"/);
  assert.doesNotMatch(main, /Unrelated row/);
  assert.deepEqual(calls.api.map(r => new URL(r.url).searchParams.get('section')), ['about', 'games', 'games', 'about', 'players', 'schedule']);
});

test('direct player lists stay separate from live and past standings', async () => {
  const url = 'https://chessever.com/events/world-championship';
  for (const [state, view, mismatch, label] of [
    ['upcoming', 'players', false, 'Players'],
    ['current', 'players', false, 'Players'],
    ['live', 'players', false, 'Players'],
    ['past', 'players', false, 'Players'],
    ['live', 'standings', false, 'Standings'],
    ['past', 'standings', false, 'Standings'],
    ['live', 'standings', true, 'Standings'],
  ]) {
    const { env, calls } = fixture((request) => {
      const results = new URL(request.url).searchParams.get('section') === 'results';
      return Response.json({
        ...detail, card: { ...detail.card, state }, sections: [...detail.sections, 'results'],
        edition: '2026', tour: results && mismatch ? 'Challengers' : 'Open',
        rounds: [{ id: 'R1' }], coverage: [], hasPlayerRoster: true,
        entries: results ? [{ title: 'A', group: 'standings', cells: ['1', 'A', '1½'] }]
          : [{ title: 'A', group: 'roster', description: '2500' }],
      });
    }, true);
    const target = url + '/' + view;
    const response = await worker.fetch(new Request(target + '?edition=2026&tour=Open'), env, ctx);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Link'), '<' + target + '?edition=2026&tour=Open' + '>; rel="canonical"');
    const html = await response.text();
    const main = html.match(/<main>([\s\S]*?)<\/main>/)[1];
    assert.equal(breadcrumbs(html).itemListElement.at(-1).name, label);
    const tabs = main.match(/<nav aria-label="Event sections">(.*?)<\/nav>/)[1];
    if (view === 'players' && ['live', 'past'].includes(state)) {
      assert.match(main, /\/players\?edition=2026&amp;tour=Open" aria-current="page">View roster/);
      assert.doesNotMatch(tabs, /aria-current="page"/);
      assert.match(tabs, /\/standings\?.*?>Standings</);
    } else {
      assert.match(tabs, new RegExp(`aria-current="page">${label}<`));
    }
    assert.deepEqual(calls.api.map(r => new URL(r.url).searchParams.get('section')),
      view === 'standings' ? ['games', 'results'] : ['players', 'games']);
    if (label === 'Standings' && !mismatch) assert.match(main, /<td>1<\/td><td>A<\/td><td>1½/);
    else {
      if (mismatch) assert.doesNotMatch(main, /2500/);
      else assert.match(main, /2500/);
      assert.doesNotMatch(main, /<td>1<\/td>/);
    }
  }
});

test('keeps the Flutter shell when the event API fails', async () => {
  const { env } = fixture(() => new Response('Unavailable', { status: 503 }));
  const response = await worker.fetch(new Request('https://app.chessever.com/events'), env, ctx);
  const html = await response.text();
  assert.match(html, /property="og:title" content="Chess Events"/);
  assert.equal(html.split('</head>')[1].replace(/ data-directory-api="[^"]+"/, ''), shell.split('</head>')[1]);
});

test('streams the Flutter loader while the catalog is still responding', { timeout: 2000 }, async () => {
  const { promise, resolve } = Promise.withResolvers();
  const { env } = fixture(() => promise);
  const response = await worker.fetch(new Request('https://app.chessever.com/events/world-championship'), env, ctx);
  const reader = response.body.getReader();
  const decode = new TextDecoder();
  const first = await reader.read();
  assert.match(decode.decode(first.value), /\{\{flutter_bootstrap_js\}\}/);
  resolve(Response.json(detail));
  const second = await reader.read();
  assert.match(decode.decode(second.value), /<h1>World &lt;Championship&gt;<\/h1>/);
  assert.equal((await reader.read()).done, true);
});

// Home's largest text needs no data: it ships with the loader, and only the
// event cards wait for the directory (Lighthouse LCP 8.6 s while it waited).
test('Home streams its heading and description before the event cards', { timeout: 2000 }, async () => {
  const { promise, resolve } = Promise.withResolvers();
  const { env } = fixture(() => promise, true);
  const response = await worker.fetch(new Request('https://chessever.com/'), env, ctx);
  const reader = response.body.getReader();
  const decode = new TextDecoder();
  const first = decode.decode((await reader.read()).value);
  assert.match(first, /\{\{flutter_bootstrap_js\}\}/);
  assert.match(first, /<div id="public-page-preview"><link rel="stylesheet" href="ssr\.css"><main>/);
  assert.match(first, /<h1>Live Chess, Tournaments &amp; Results<\/h1><p>Watch live chess games/);
  assert.doesNotMatch(first, /<\/main>/);
  resolve(new Response('Unavailable', { status: 503 }));
  let rest = '';
  for (let chunk = await reader.read(); !chunk.done; chunk = await reader.read()) {
    rest += decode.decode(chunk.value);
  }
  assert.match(rest, /<p><a href="events">Browse chess events<\/a><\/p><\/div><\/div><\/main><\/div>/);
  assert.match(rest, /<\/html>/);
});

test('ignores background API requests, website-only archives and unsupported routes', () => {
  for (const [path, init] of [
    ['/events', { headers: { Accept: 'application/json' } }],
    ['/events', { method: 'HEAD' }], ['/events/chesscom'], ['/events/a/games/b'], ['/events/a.png'],
  ]) {
    const request = new Request(`https://app.chessever.com${path}`, init);
    assert.equal(eventDocument(request, new URL(request.url)), null);
  }
});

test('Flutter can reuse the exact initial public response once', async () => {
  const bootstrap = [...shell.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .find(([, script]) => script.includes('var relayHosts'))[1];
  const api = 'https://chessever.com/api/events/detail?slug=world-championship&section=games';
  let preload = {
    dataset: { api, renderedAt: Date.now() }, textContent: JSON.stringify(detail),
    remove: () => { preload = null; },
  };
  const window = { fetch: (target) => target };
  class XMLHttpRequest { open() {} }
  runInNewContext(bootstrap, { window, location: new URL('https://app.chessever.com/events/world-championship/games'),
    XMLHttpRequest, URL, Response, document: { getElementById: () => preload },
  });
  assert.equal(window.fetch(`${api}&tour=another`), `${api}&tour=another`);
  assert.equal(window.fetch(api, { method: 'POST' }), api);
  const response = await window.fetch(new Request(`${api.split('?')[0]}?section=games&slug=world-championship`));
  assert.deepEqual(await response.json(), detail);
  assert.equal(window.fetch(api), api);
});

// Start the real fetch hook using only the first chunk. The second chunk
// becomes visible to Flutter when the browser finishes parsing the document.
async function currentDirectory(fetch = async () => Response.json({ source: 'network' })) {
  const upstream = Promise.withResolvers();
  const { calls, env } = fixture(() => upstream.promise, true);
  const location = new URL('https://chessever.com/events?filter=all');
  const reader = (await worker.fetch(new Request(location), env, ctx)).body.getReader();
  const decode = new TextDecoder();
  const first = decode.decode((await reader.read()).value);
  assert.match(first, /\{\{flutter_bootstrap_js\}\}/);
  const directoryApi = first.match(/ data-directory-api="([^"]+)"/)[1].replaceAll('&amp;', '&');
  assert.equal(directoryApi, calls.api[0].url);
  const bootstrap = [...first.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .find(([, script]) => script.includes('var relayHosts'))[1];
  const document = new EventTarget();
  const preview = { dataset: { directoryApi } };
  let preload, timer;
  document.readyState = 'loading';
  document.getElementById = id => id === 'public-page-preview' ? preview : preload;
  const network = [];
  const window = { fetch(input, init) { network.push({ input, init }); return fetch(input, init); } };
  class XMLHttpRequest { open() {} }
  runInNewContext(bootstrap, { window, location, document, XMLHttpRequest, URL, Response, AbortController, AbortSignal,
    setTimeout(fn, ms) { assert.ok(ms > 0 && ms <= 2000); timer = fn; },
    clearTimeout() { timer = null; },
  });
  return {
    api: directoryApi, fetch: window.fetch, network, expire: () => timer(),
    async finish(response = Response.json({ view: 'timeline', groups: [] })) {
      upstream.resolve(response);
      const last = decode.decode((await reader.read()).value);
      const match = last.match(/id="events-bootstrap" data-api="([^"]+)" data-rendered-at="(\d+)">([^<]+)<\/script>/);
      if (match) preload = {
        dataset: { api: match[1].replaceAll('&amp;', '&'), renderedAt: match[2] },
        textContent: match[3], remove: () => { preload = null; },
      };
      document.readyState = 'interactive';
      document.dispatchEvent(new Event('readystatechange'));
    },
  };
}

test('Current shares the in-flight first page once, without delaying unrelated requests', async () => {
  const page = await currentDirectory();
  await page.fetch(page.api + '&q=other');
  await page.fetch(page.api, { method: 'POST' });
  await page.fetch('https://chessever.com/api/events/detail?slug=open');
  assert.equal(page.network.length, 3);
  const first = page.fetch(new Request('https://chessever.com/api/events/directory?page=0&status=current&view=timeline&filter=all'));
  assert.equal(page.network.length, 3);
  await page.finish();
  assert.deepEqual(await (await first).json(), { view: 'timeline', groups: [] });
  assert.deepEqual(await (await page.fetch(page.api)).json(), { source: 'network' });
  assert.equal(page.network.length, 4);
});

test('an unavailable Current preview falls back as soon as the shell finishes', async () => {
  const page = await currentDirectory();
  const first = page.fetch(page.api);
  await page.finish(new Response(null, { status: 503 }));
  assert.equal(page.network.length, 1);
  assert.deepEqual(await (await first).json(), { source: 'network' });
});

test('a stalled Current preview cannot block the app or shadow a later refresh', async () => {
  const page = await currentDirectory();
  const first = page.fetch(page.api);
  page.expire();
  assert.deepEqual(await (await first).json(), { source: 'network' });
  await page.finish();
  assert.deepEqual(await (await page.fetch(page.api)).json(), { source: 'network' });
  assert.equal(page.network.length, 2);
});

test('a pending fallback is cancelled if Current arrives first', async () => {
  const page = await currentDirectory(() => new Promise(() => {}));
  const first = page.fetch(new Request(page.api));
  page.expire();
  await page.finish();
  assert.deepEqual(await (await first).json(), { view: 'timeline', groups: [] });
  assert.equal(page.network[0].init.signal.aborted, true);
});

test('aborting the first request while parsing does not send a fallback', async () => {
  const page = await currentDirectory();
  const controller = new AbortController();
  const first = page.fetch(page.api, { signal: controller.signal });
  controller.abort();
  await assert.rejects(first, { name: 'AbortError' });
  await page.finish();
  assert.equal(page.network.length, 0);
});

test('renders the same timeline query as Flutter and keeps view out of navigation', async () => {
  const { calls, env } = fixture(() => Response.json({
    groups: [{ title: 'Upcoming', cards: [{ ...detail.card, image: 'javascript:bad()' }] }], view: 'timeline',
  }));
  const html = await (await worker.fetch(new Request('https://app.chessever.com/events?status=upcoming&month=2027-01'), env, ctx)).text();
  assert.equal(calls.api[0].url, 'https://chessever.com/api/events/directory?filter=all&view=timeline&status=upcoming&month=2027-01&page=0');
  assert.match(html, /aria-current="page">Upcoming/);
  assert.match(html, /aria-current="page">Major Events/);
  assert.doesNotMatch(html.split('</main>')[0], /href="events\?[^"]*view=timeline|javascript:bad/);
});

test('shows only current public positions for the selected live round', async () => {
  const data = { ...detail, entries: [], tour: 'tourid', tours: [{ id: 'tourid', slug: 'public', title: 'Main' }],
    canCombine: true, rounds: [{ id: 'one', title: 'Round 1' }, { id: 'two', title: 'Round 2' }] };
  const live = { id: 'game1', status: '*', fen: '7k/8/8/8/8/8/8/K7 w - - 0 1', tour_id: 'tourid',
    round_id: 'one', player_white: 'White <player>', player_black: 'Black', pgn: 'hidden moves' };
  const { calls, env } = fixture(request => Response.json(request.url.includes('directory-boards') ? {
    liveGameIds: ['game1', 'game2', 'game3'], roundId: 'one', games: [
      live, { ...live, id: 'game2', status: '1-0' }, { ...live, id: 'game3', round_id: 'two' },
      { ...live, id: 'game4' },
    ],
  } : data));
  const url = 'https://app.chessever.com/events/world-championship/games?round=';
  const html = await (await worker.fetch(new Request(url + 'one', { headers: { Cookie: 'private' } }), env, ctx)).text();
  assert.equal(calls.api[1].headers.get('Cookie'), null);
  assert.match(html, /games\/game1"/);
  assert.match(html, /White &lt;player&gt;/);
  assert.match(html, /class="bK"/);
  assert.match(html, /class="wK"/);
  assert.match(html, /aria-label="Section"><a [^>]*>Combined/);
  assert.doesNotMatch(html, /game[234]|hidden moves|7k\/8/);
  const other = await (await worker.fetch(new Request(url + 'two'), env, ctx)).text();
  assert.doesNotMatch(other, /games\/game1"/);
});

test('standings use the public results of the same tour without changing the Games preload', async () => {
  const data = { ...detail, sections: ['games', 'results'], tour: 'tourid', edition: '2026', entries: [] };
  const { calls, env } = fixture(req => Response.json(req.url.includes('section=results')
    ? { ...data, entries: [{ group: 'standings', title: 'Player', cells: ['1', 'Player', '5.5'] }] } : data));
  const url = 'https://app.chessever.com/events/world-championship/standings';
  const html = await (await worker.fetch(new Request(url), env, ctx)).text();
  assert.match(calls.api[1].url, /section=results&tour=tourid&edition=2026/);
  assert.match(html, /<td>1<\/td><td>Player<\/td><td>5.5<\/td>/);
  assert.deepEqual(JSON.parse(html.match(/id="events-bootstrap"[^>]*>([^<]+)<\/script>/)[1]), data);
});

test('World Rapid & Blitz HEAD matches the rendered canonical without loading the catalog', async () => {
  const slug = 'fide-world-rapid-blitz-2026';
  const { calls, env } = fixture(() => Response.json({
    ...detail, card: { ...detail.card, slug, title: 'FIDE World Rapid & Blitz 2026' },
  }), true);
  for (const section of ['about', 'games']) {
    const url = 'https://chessever.com/events/' + slug + '/' + section + '?edition=2026';
    const get = await worker.fetch(new Request(url), env, ctx);
    assert.match(await get.text(), /FIDE World Rapid &amp; Blitz 2026/);
    const count = calls.api.length;
    const head = await worker.fetch(new Request(url, { method: 'HEAD' }), env, ctx);
    assert.equal(head.status, 200);
    assert.equal(calls.api.length, count);
    assert.ok(get.headers.get('Link'));
    assert.equal(head.headers.get('Link'), get.headers.get('Link'));
    assert.equal(head.headers.get('ETag'), null);
    assert.equal(head.body, null);
  }
});

// Exercise the same selector callbacks as the Cloudflare HTML parser without
// requiring a Workers runtime in the Node test suite.
function modelMetadata(t, canonical, graph, robots = 'index, follow', title = 'Rapid &amp; Blitz | ChessEver') {
  const original = globalThis.HTMLRewriter;
  t.after(() => { globalThis.HTMLRewriter = original; });
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      function element(attrs, text) {
        let end;
        handler.element({ tagName: selector.split('[')[0], getAttribute: key => attrs[key] ?? null,
          onEndTag: fn => { end = fn; } });
        if (text) {
          handler.text({ text: text.slice(0, 3) });
          handler.text({ text: text.slice(3), lastInTextNode: true });
        }
        end?.();
      }
      if (selector === 'title') element({}, title);
      if (selector === 'link[rel="canonical"]' && canonical) element({ href: canonical });
      if (selector === 'meta[content]') {
        element({ name: 'description', content: 'Istanbul &quot;2026&quot; $&amp; &lt;script&gt;' });
        element({ name: 'robots', content: robots });
        element({ name: 'googlebot', content: 'index, follow, max-image-preview:large' });
        element({ property: 'og:title', content: 'Rapid &amp; Blitz' });
        element({ property: 'og:image', content: 'https://chessever.com/api/og/card?x=1&amp;y=2' });
        element({ name: 'twitter:card', content: 'summary_large_image' });
        element({ name: 'twitter:site', content: '@chesseverapp' });
        element({ name: 'twitter:image', content: 'cover.jpg' });
        element({ name: 'unrelated', content: 'discard-me' });
      }
      if (selector === 'script[type="application/ld+json"]') {
        element({}, JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }));
      }
      return this;
    }
    transform(response) { return response; }
  };
}

const publicHtml = () => new Response('<html></html>', { headers: { 'Content-Type': 'text/html' } });

const championship = 'https://chessever.com/events/world-championship';
const tournament = {
  '@type': 'SportsEvent', '@id': championship + '#event', url: championship, sport: 'Chess',
  name: 'World $& <Open>', startDate: '2026-11-22', endDate: '2026-12-13',
  location: { '@type': 'Place', name: 'Geneva & <Hall>' },
  description: 'Final score 1-0', winner: 'Winner', eventStatus: 'https://schema.org/EventScheduled',
  image: 'https://example.org/photo.jpg', subEvent: [{ name: 'Round 17' }],
};

test('browser tournament header uses only the matching public event and keeps the existing API preload', async t => {
  const direct = t.mock.method(globalThis, 'fetch', async () => { throw new Error('unexpected fetch'); });
  const graph = [{ '@type': 'BreadcrumbList' }, tournament];
  for (const section of ['about', 'players', 'games']) {
    const canonical = section === 'about' ? championship : championship + '/' + section;
    const tour = section === 'games' ? '?tour=qfkdt8mn' : '';
    modelMetadata(t, canonical, graph);
    const reads = [];
    const { calls, env } = fixture(() => Response.json(detail), true, input => {
      reads.push(input);
      return publicHtml();
    });
    const url = championship + '/' + section + tour;
    const response = await worker.fetch(new Request(url, {
      headers: { 'User-Agent': 'Mozilla/5.0', Cookie: 'session=private', Authorization: 'private' },
    }), env, ctx);
    const html = await response.text();
    assert.deepEqual(reads.map(input => input.url), [url]);
    assert.equal(reads[0].headers.has('Authorization'), false);
    assert.equal(reads[0].headers.has('Cookie'), false);
    assert.equal(calls.api.length, 0);
    assert.equal(response.headers.get('Link'), '<' + canonical + tour + '>; rel="canonical"');
    assert.deepEqual(breadcrumbs(html)['@graph'], graph);
    const api = 'https://chessever.com/api/events/detail?slug=world-championship&amp;section=' + section +
      (tour ? '&amp;tour=qfkdt8mn' : '');
    assert.ok(html.includes('<meta name="chessever-events-api" content="' + api + '">'));
    const preview = html.split('<div id="public-page-preview">')[1];
    assert.match(html, /<link rel="preload" href="ssr\.css" as="style">/);
    assert.match(preview, /^<link rel="stylesheet" href="ssr\.css"><main>/);
    assert.match(preview, /<h1>World \$&amp; &lt;Open&gt;<\/h1>/);
    assert.match(preview, /<p>Nov 22–Dec 13, 2026 · Geneva &amp; &lt;Hall&gt;<\/p>/);
    assert.match(preview, /href="events">All events<\/a>/);
    assert.doesNotMatch(preview, /events-bootstrap|Round 17|1-0|Winner|EventScheduled|photo\.jpg|<Open>|<Hall>/);
  }
  assert.equal(direct.mock.calls.length, 0);
});

test('tournament header rejects mismatched metadata, invalid dates and unsupported queries', () => {
  const summary = (suffix, schema = [tournament], override = {}) => {
    const url = new URL(championship + suffix);
    const event = eventDocument(new Request(url), url);
    return eventSummary(event, url.searchParams, { head: '<title>Event</title>', canonical: event.canonical, schema, ...override });
  };
  for (const patch of [
    { '@type': 'EventSeries' }, { sport: 'Tennis' }, { url: championship + '-other' },
    { '@id': 'https://example.org/#event' }, { name: ' ' }, { name: {} },
    { eventStatus: 'https://schema.org/EventPostponed' },
    { startDate: '2026-02-30' }, { endDate: '2025-01-01' }, { endDate: '<script>' },
  ]) assert.equal(summary('/about', [{ ...tournament, ...patch }]), '');
  assert.equal(summary('/about', [tournament, tournament]), '');
  assert.equal(summary('/players', [tournament], { canonical: championship }), '');
  assert.equal(summary('/about', [tournament], { missing: true }), '');
  for (const suffix of [
    '/about?code=secret', '/players?tour=qfkdt8mn', '/results', '/games?tab=standings',
    '/games?tour=qfkdt8mn&code=private', '/games?tour=qfkdt8mn&tour=qfkdt8mn', '/games?tour=bad',
  ]) assert.equal(summary(suffix), '', suffix);
  const single = summary('/about', [{ ...tournament, endDate: null, location: { name: 'Unverified' } }]);
  assert.match(single, /<p>Nov 22, 2026<\/p>/);
  assert.doesNotMatch(single, /Unverified/);
});

test('event pages use Next metadata for browsers and crawlers with one escaped schema graph', async t => {
  for (const tab of ['', 'about', 'schedule', 'players', 'news', 'games', 'results']) {
    const root = 'https://chessever.com/events/world-championship';
    const canonical = root + (tab && tab !== 'about' ? '/' + tab : '');
    const graph = [{ '@type': 'BreadcrumbList' }, { '@type': tab ? 'SportsEvent' : 'EventSeries',
      name: '</script><script>alert(1)</script>', location: { name: 'Istanbul' } }];
    modelMetadata(t, canonical, graph);
    const preferred = canonical + '?edition=2026';
    for (const ua of ['Mozilla/5.0', 'Googlebot']) {
      const reads = [];
      const { calls, env } = fixture(() => Response.json(detail), true, input => {
        reads.push(input);
        return publicHtml();
      });
      const response = await worker.fetch(new Request(root + (tab ? '/' + tab : '') + '?edition=2026&token=private', {
        headers: { 'User-Agent': ua, Cookie: 'session=private' },
      }), env, ctx);
      const html = await response.text();
      const head = html.split('</head>')[0];
      assert.equal(reads.length, 1);
      assert.equal(reads[0].url, root + '/' + (tab || 'about') + '?edition=2026');
      assert.equal(reads[0].headers.get('Cookie'), null);
      const sections = calls.api.map(r => new URL(r.url).searchParams.get('section'));
      assert.deepEqual(sections, ua !== 'Googlebot' ? [] : tab === 'games' ? ['games'] : [tab || null, 'games']);
      assert.equal(response.headers.get('Link'), '<' + preferred + '>; rel="canonical"');
      assert.ok(head.includes('<link rel="canonical" href="' + preferred + '">'));
      assert.equal(head.match(/<title>/g).length, 1);
      if (tab) {
        const name = ua === 'Googlebot' ? 'World &lt;Championship&gt;' : 'World Championship';
        const title = name + ' – ' + tab[0].toUpperCase() + tab.slice(1);
        assert.ok(head.includes('<title>' + title + ' | ChessEver</title>'));
        assert.ok(head.includes('property="og:title" content="' + title + '"'));
        assert.ok(head.includes('name="twitter:title" content="' + title + '"'));
        assert.equal(head.match(/name="description"/g).length, 1);
        // About is the event page itself. It keeps the approved description everywhere.
        for (const key of ['name="description"', 'property="og:description"', 'name="twitter:description"']) {
          assert.equal(head.includes(key + ' content="Istanbul &quot;2026&quot; $&amp; &lt;script&gt;"'), tab === 'about', tab + key);
        }
      } else {
        assert.ok(head.includes('<title>Rapid &amp; Blitz | ChessEver</title>'));
        assert.ok(head.includes('Istanbul &quot;2026&quot; $&amp; &lt;script&gt;'));
        assert.ok(head.includes('property="og:title" content="Rapid &amp; Blitz"'));
      }
      assert.ok(head.includes('property="og:image" content="https://chessever.com/api/og/card?x=1&amp;y=2"'));
      assert.ok(head.includes('name="twitter:card" content="summary_large_image"'));
      assert.ok(head.includes('name="twitter:site" content="@chesseverapp"'));
      assert.ok(head.includes('name="twitter:image" content="https://chessever.com/cover.jpg"'));
      assert.equal(response.headers.get('X-Robots-Tag'), null);
      assert.ok(head.includes('name="googlebot" content="index, follow, max-image-preview:large"'));
      assert.doesNotMatch(html, /discard-me|<script>alert|ChessEver in your browser/);
      assert.equal(html.match(/"@type":"BreadcrumbList"/g).length, 1);
      assert.deepEqual(breadcrumbs(head)['@graph'], graph);
    }
  }
});

test('directory and Chess.com archive share the website head and CollectionPage', async t => {
  for (const path of ['/events', '/events/chesscom/results']) {
    const canonical = 'https://chessever.com' + path;
    const graph = [{ '@type': 'CollectionPage', mainEntity: { '@type': 'ItemList' } }];
    modelMetadata(t, canonical, graph);
    const reads = [];
    const { env } = fixture(() => Response.json({ groups: [] }), true, input => {
      reads.push(input.url);
      return publicHtml();
    });
    const html = await (await worker.fetch(new Request(canonical), env, ctx)).text();
    assert.deepEqual(reads, [canonical]);
    assert.deepEqual(breadcrumbs(html)['@graph'], graph);
    assert.ok(html.includes('<link rel="canonical" href="' + canonical + '">'));
  }
});

test('named event pages with inherited noindex and no canonical use the public route', async t => {
  modelMetadata(t, null, [], 'noindex, nofollow');
  const { env } = fixture(() => Response.json({ ...detail, entries: [] }), true, publicHtml);
  for (const suffix of ['', '/players?tour=c0vDVGfo', '/results', '/games']) {
    for (const agent of ['Googlebot', 'Mozilla/5.0']) {
      const response = await worker.fetch(new Request(championship + suffix, { headers: { 'User-Agent': agent } }), env, ctx);
      assert.equal(response.headers.get('X-Robots-Tag'), null);
      assert.equal(response.headers.get('Link'), '<' + championship + suffix + '>; rel="canonical"');
      assert.doesNotMatch(await response.text(), /noindex/i);
    }
  }
});

test('a confirmed catalog event survives a soft metadata error but respects HTTP removal', async t => {
  modelMetadata(t, null, [], 'noindex', 'ChessEver');
  for (const status of [200, 404, 410]) {
    const { env } = fixture(() => Response.json(detail), true,
      () => status === 200 ? publicHtml() : new Response(null, { status }));
    for (const agent of ['Googlebot', 'Mozilla/5.0']) {
      const { robots, head } = await readTab(env, 'players', agent);
      assert.equal(robots, status === 200 ? null : 'noindex, nofollow');
      assert.equal(head.includes('noindex'), status !== 200);
    }
  }
});

test('missing event pages are noindex, transient website failures leave Flutter available', async t => {
  modelMetadata(t, null, [], 'noindex', 'Event not found');
  for (const status of [404, 200, 503]) {
    const { env } = fixture(() => new Response(null, { status: 404 }), true,
      () => status === 200 ? publicHtml() : new Response(null, { status }));
    const response = await worker.fetch(new Request('https://chessever.com/events/missing'), env, ctx);
    const html = await response.text();
    assert.equal(response.headers.get('X-Robots-Tag'), status === 503 ? null : 'noindex, nofollow');
    assert.equal(html.includes('<meta name="robots" content="noindex, nofollow">'), status !== 503);
    assert.ok(html.includes('{{flutter_bootstrap_js}}'));
  }
});

test('directory pagination and event selections agree across HTML, GET and HEAD', async t => {
  for (const [path, expected] of [
    ['/events?page=0&filter=all&status=current', '/events'],
    ['/events?page=01', '/events?page=1'],
    ['/events?tab=past&page=002&filter=fide&utm_source=x', '/events?filter=fide&status=past&page=2'],
    ['/events?month=2026-01&status=past&page=3', '/events?status=past&month=2026-01&page=3'],
    ['/events?page=10000', '/events'],
    ['/events?page=3&q=private', '/events'],
    ['/events/cup/about?edition=tt-2026-12-01', '/events/cup?edition=tt-2026-12-01'],
    ['/events/cup/games?tour=Open&round=R2&edition=2025', '/events/cup/games?edition=2025&tour=Open'],
    ...['players', 'standings', 'player-standings', 'bracket', 'board-prizes'].map(view => [
      '/events/cup/' + view + '?tour=Open&round=R2&edition=2025',
      '/events/cup/' + view + '?edition=2025&tour=Open',
    ]),
    ['/events/cup/games?edition=current&tour=bad%2Fid', '/events/cup/games'],
    ['/events/cup/results?edition=2024', '/events/cup/results?edition=2024'],
  ]) {
    const site = 'https://chessever.com';
    modelMetadata(t, site + path.split('?')[0], []);
    const { env } = fixture(() => Response.json({ groups: [] }), true, publicHtml);
    const canonical = site + expected;
    for (const method of ['GET', 'HEAD']) {
      const response = await worker.fetch(new Request(site + path, {
        method, headers: { 'User-Agent': 'Mozilla/5.0' },
      }), env, ctx);
      assert.equal(response.headers.get('Link'), '<' + canonical + '>; rel="canonical"', path);
      if (method === 'GET') {
        const html = await response.text();
        assert.ok(html.includes('<link rel="canonical" href="' + canonical.replaceAll('&', '&amp;') + '">'), path);
      }
    }
  }
});

const eventSections = ['about', 'games', 'players', 'results', 'schedule', 'news'];
const eventViews = [...eventSections, 'standings', 'bracket', 'player-standings', 'board-prizes'];
const publishedEvent = {
  ...detail, sections: eventSections, tour: 'Open', edition: '2026',
  card: { ...detail.card, start: '2026-11-22' },
  rounds: [{ id: 'R1', title: 'Round 1' }],
  coverage: ['standings', 'bracket', 'players', 'board-prizes'],
  entries: [],
};

async function readTab(env, view, agent = 'Googlebot', context = ctx) {
  const response = await worker.fetch(new Request(championship + '/' + view, {
    headers: { 'User-Agent': agent, Cookie: 'session=private' },
  }), env, context);
  const html = await response.text();
  return {
    head: html.split('</head>')[0], main: html.match(/<main>([\s\S]*?)<\/main>/)?.[1],
    robots: response.headers.get('X-Robots-Tag'), canonical: response.headers.get('Link'),
  };
}

test('public event tabs remain indexable before rows are published', async t => {
  t.mock.method(globalThis, 'fetch', async url => Response.json(url.endsWith('/players')
    ? { items: [] } : { tour: { id: 'Open' }, round: { id: 'R1' }, games: [] }));
  const { env } = fixture(() => Response.json(publishedEvent), true);
  for (const view of eventViews) {
    const { head, main, robots, canonical } = await readTab(env, view);
    assert.equal(robots, null, view);
    assert.doesNotMatch(head, /noindex/);
    assert.match(main, /href="events\/world-championship\/games"/);
    assert.equal(canonical, '<' + championship + (view === 'about' ? '' : '/' + view) + '>; rel="canonical"');
  }
});

test('published event tabs render distinct searchable content, descriptions and social titles', async t => {
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(options.headers.Accept, 'application/json');
    assert.match(options.headers['User-Agent'], /^chessever-web-worker/);
    assert.equal(options.redirect, 'manual');
    assert.match(url, /^https:\/\/api\.broadcast\.chessever\.com\/api\/broadcast\/(Open\/players|round\/R1)$/);
    return Response.json(url.endsWith('/players')
      ? { items: [{ rank: 1, name: 'Individual <leader>', score: 4, played: 5 }] }
      : { tour: { id: 'Open' }, round: { id: 'R1' }, games: [
        { players: [{ name: 'White & Co' }, { name: 'Black' }], status: '1-0', pgn: 'private moves' },
        { tourId: 'Other', players: [{ name: 'Wrong tour' }, { name: 'Black' }] },
      ] });
  });
  const { env } = fixture(request => {
    const section = new URL(request.url).searchParams.get('section');
    const entries = {
      about: [{ title: 'Format', description: 'Swiss', group: 'facts' }],
      news: [{ title: 'Round report', href: '/news/report', group: 'news' }],
      results: [{ title: 'Team A', cells: ['1', 'Team A', '10'], group: 'standings' },
        { title: 'Final result', description: 'Team A wins' }],
      schedule: [{ title: 'Round 1', group: 'schedule', cells: ['2026-11-22', '14:00 UTC', 'Round 1'] }],
    };
    return Response.json({ ...publishedEvent, hasPublishedResults: true, entries: entries[section] ?? [],
      players: { sections: [{ players: [{ name: 'Announced player', rating: 2500 }] }] },
      boardPrizes: { boards: [[{ name: 'Board leader', rank: 1, team: 'A', performance: 2800 }]] },
    });
  }, true);
  const content = {
    about: 'Swiss', news: 'Round report', results: 'Team A wins', schedule: '14:00 UTC',
    standings: 'Team A', players: 'Announced player', games: 'White &amp; Co', bracket: 'White &amp; Co',
    'player-standings': 'Individual &lt;leader&gt;', 'board-prizes': 'Board leader',
  };
  const descriptions = new Set();
  for (const view of eventViews) {
    const { head, main, robots, canonical } = await readTab(env, view);
    assert.equal(robots, null, view);
    assert.ok(main.includes(content[view]), view);
    assert.doesNotMatch(main, /Wrong tour|private moves/);
    if (view === 'standings') assert.doesNotMatch(main, /Team A wins/);
    if (view === 'results') assert.doesNotMatch(main, /<td>Team A<\/td>/);
    if (view === 'bracket') assert.match(main, /White &amp; Co vs Black/);
    if (view === 'games') assert.match(main, /<th>White<\/th><th>Black<\/th>/);
    const label = view.split('-').map(part => part[0].toUpperCase() + part.slice(1)).join(' ');
    const title = 'World &lt;Championship&gt; – ' + label;
    assert.ok(head.includes('<title>' + title + ' | ChessEver</title>'));
    assert.ok(head.includes('property="og:title" content="' + title + '"'));
    descriptions.add(head.match(/name="description" content="([^"]+)"/)[1]);
    assert.equal(canonical, '<' + championship + (view === 'about' ? '' : '/' + view) + '>; rel="canonical"');
  }
  assert.equal(descriptions.size, eventViews.length);
});

test('pre-event standings require context, and later-only panels wait for play', async t => {
  const direct = t.mock.method(globalThis, 'fetch', async () => { throw new Error('unexpected request'); });
  let announced = false;
  const { env } = fixture(request => {
    const section = new URL(request.url).searchParams.get('section');
    const entries = {
      about: [{ group: 'facts', title: 'Format', description: 'Round robin' }],
      schedule: [{ group: 'schedule', title: 'Round 1', cells: ['12:00 UTC', 'Round 1'] }],
      results: [{ title: 'Winner', description: 'Old winner' }],
    };
    return Response.json({ ...publishedEvent, card: { ...publishedEvent.card, state: 'upcoming' },
      edition: announced || section === 'games' ? '2026' : '2025',
      players: section === 'players' ? { named: 'Announced field' } : null,
      entries: entries[section] ?? [], boardPrizes: { boards: [[{ name: 'Old winner', rank: 1 }]] },
    });
  }, true);
  const empty = await readTab(env, 'standings');
  assert.equal(empty.robots, null);
  assert.doesNotMatch(empty.main, /Announced field|Round robin|12:00 UTC/);
  announced = true;
  const preview = await readTab(env, 'standings');
  assert.equal(preview.robots, null);
  assert.match(preview.main, /Nov 22, 2026.*Standings will be available.*Round robin.*Announced field.*12:00 UTC/s);
  assert.match(preview.head, /starts on Nov 22, 2026/);
  for (const view of ['results', 'player-standings', 'board-prizes']) {
    const tab = await readTab(env, view);
    assert.equal(tab.robots, null);
    assert.doesNotMatch(tab.main, /Old winner/);
  }
  assert.equal(direct.mock.calls.length, 0);
});

// Seven of eight events under way told search engines "Upcoming", with their
// times as raw timestamps and every player as plain text (December 2026).
test('an event between two rounds is in progress, and its players lead to their profiles', async t => {
  const now = Date.parse('2026-12-28T09:00:00Z');
  t.mock.method(Date, 'now', () => now);
  const RealDate = Date;
  t.mock.method(globalThis, 'Date', class extends RealDate {
    constructor(...args) { super(...(args.length ? args : [now])); }
  });
  const card = { slug: 'world-championship', title: 'Karlstad Open', state: 'upcoming', location: 'Karlstad',
    start: '2026-12-27T14:00:00.000Z', end: '2026-12-30T09:00:00.000Z' };
  const { calls, env } = fixture(request => Response.json({ ...publishedEvent, card, entries: {
    results: [
      { title: 'Carlsen, Magnus', group: 'standings', cells: ['1', 'Carlsen, Magnus', '2'], profile: '/player/magnus-carlsen/1503014' },
      { title: 'Removed', group: 'standings', cells: ['2', 'Removed', '1'] },
      { title: 'Bad', group: 'standings', cells: ['3', 'Bad', '0'], profile: 'javascript:bad()' },
    ],
  }[new URL(request.url).searchParams.get('section')] ?? [
    { title: 'Winner', description: 'GM Magnus Carlsen · 2/2', group: 'facts', profile: '/player/magnus-carlsen/1503014' },
  ] }), true);
  const standings = (await readTab(env, 'standings')).main;
  assert.match(standings, /<p>In progress · Dec 27–30, 2026 · Karlstad<\/p>/);
  assert.match(standings, /<td><a href="player\/magnus-carlsen\/1503014">Carlsen, Magnus<\/a><\/td>/);
  assert.match(standings, /<td>Removed<\/td>.*<td>Bad<\/td>/s);
  assert.doesNotMatch(standings, /will be available|T14:00|javascript/);
  assert.match((await readTab(env, 'about')).main, /<a href="player\/magnus-carlsen\/1503014">GM Magnus Carlsen · 2\/2<\/a>/);
  assert.match(calls.api.at(-1).url, /&wait=1$/, 'the winner may still have to be worked out');
  card.start = '2026-12-28T14:00:00.000Z';
  assert.match((await readTab(env, 'standings')).main, /<p>Upcoming · .*will be available/s);
});

// One in five Standings pages went to search engines without their table (December 2026).
test('a slow standings table still reaches the search engine page', async t => {
  const timeout = AbortSignal.timeout;
  t.mock.method(AbortSignal, 'timeout', ms => timeout.call(AbortSignal, ms / 50));
  const { env } = fixture(async request => {
    const results = new URL(request.url).searchParams.get('section') === 'results';
    if (results) await new Promise((resolve, reject) => {
      setTimeout(resolve, 60);
      request.signal.addEventListener('abort', () => reject(request.signal.reason));
    });
    return Response.json({ ...publishedEvent, card: { ...publishedEvent.card, state: 'past' },
      entries: results ? [{ title: 'Carlsen, Magnus', group: 'standings', cells: ['1', 'Carlsen, Magnus', '9'] }] : [] });
  }, true);
  assert.match((await readTab(env, 'standings')).main, /<td>Carlsen, Magnus<\/td><td>9<\/td>/);
});

test('a match shows every game, a tournament keeps to three rounds', async t => {
  const rounds = Array.from({ length: 13 }, (_, i) => ({ id: 'G' + i, title: 'Game ' + (i + 1) }));
  const pair = [{ name: 'Sindarov' }, { name: 'Gukesh' }];
  let boards = 1;
  const catalog = [];
  t.mock.method(globalThis, 'fetch', async url => {
    if (String(url).includes('/rest/v1/games')) {
      catalog.push(new URL(url).searchParams.get('tour_id'));
      return Response.json(rounds.map(round => ({ round_id: round.id, board_nr: 1, status: '1/2-1/2', players: pair })));
    }
    const id = String(url).split('/').at(-1);
    return Response.json({ tour: { id: 'Open' }, round: { id }, games: Array(boards).fill({ players: pair, status: '1-0', boardNr: 1 }) });
  });
  const { env } = fixture(() => Response.json({ ...publishedEvent, card: { ...publishedEvent.card, state: 'past' }, rounds }), true);
  env.CATALOG_SUPABASE_URL = 'https://catalog.supabase.co';
  env.CATALOG_ANON_KEY = 'public';
  const count = async () => (await readTab(env, 'games')).main.match(/<h3>Game \d+<\/h3>/g).length;
  assert.equal(await count(), 13);
  boards = 5;
  assert.equal(await count(), 3);
  assert.deepEqual(catalog, ['eq.Open']);
});

test('unavailable rankings and news do not trigger a new noindex decision', async t => {
  t.mock.method(globalThis, 'fetch', async () => new Response(null, { status: 503 }));
  const { env } = fixture(request => request.url.includes('section=results')
    ? new Response(null, { status: 503 })
    : Response.json({ ...publishedEvent, partnerNewsUnavailable: true }), true);
  for (const view of ['standings', 'news', 'player-standings', 'bracket', 'games']) {
    assert.equal((await readTab(env, view)).robots, null, view);
  }
});

test('a round is read from the live server once in ten seconds, and a lost read holds no page back', async t => {
  const previous = globalThis.caches;
  const store = new Map();
  globalThis.caches = { default: {
    async put(key, response) { store.set(key, response.clone()); },
    async match(key) { return store.get(key)?.clone(); },
  } };
  t.after(() => { globalThis.caches = previous; });
  const start = Date.parse('2026-12-27T12:00:00Z');
  let now = start;
  t.mock.method(Date, 'now', () => now);
  const at = seconds => { now = start + seconds * 1000; };
  const round = { status: '*', finished: false, failing: false, games: 1 };
  const asked = [];
  t.mock.method(globalThis, 'fetch', async url => {
    asked.push(url);
    if (round.failing) return new Response(null, { status: 503 });
    if (round.lost) return new Promise(() => {});
    return Response.json({ tour: { id: 'Open' },
      round: { id: 'R1', finished: round.finished, ongoing: !round.finished, liveCount: round.finished ? 0 : 1 },
      games: Array(round.games).fill({ players: [{ name: 'White' }, { name: 'Black' }], status: round.status }) });
  });
  const { env } = fixture(() => Response.json(publishedEvent), true);
  const page = async (view = 'games') => (await readTab(env, view)).main;

  // Several search engines at the same moment, and the next tab: one read.
  await Promise.all([page(), page(), page('bracket')]);
  await page('bracket');
  assert.equal(asked.length, 1);
  // The game ends: its result is there ten seconds after the question.
  round.status = '1-0';
  round.finished = true;
  at(9);
  assert.doesNotMatch(await page(), /1-0/);
  at(10);
  assert.match(await page(), /1-0/);
  assert.equal(asked.length, 2);
  // Neither an error nor an answer without games is kept.
  at(30);
  round.failing = true;
  await page();
  round.failing = false;
  round.games = 0;
  await page();
  round.games = 1;
  assert.match(await page(), /1-0/);
  assert.equal(asked.length, 5);
  // A read whose request the runtime dropped never answers. The next page after
  // it asks again.
  at(60);
  round.lost = true;
  const lost = page();
  while (asked.length < 6) await new Promise(resolve => setImmediate(resolve));
  round.lost = false;
  at(63);
  assert.match(await page(), /1-0/);
  assert.equal(asked.length, 7);
  await lost;
});

for (const selection of ['', '?edition=2026&tour=Open']) {
  test('browser and HEAD reuse the latest tab verdict without loading event data' + selection, async t => {
    const previous = globalThis.caches;
    const store = new Map();
    globalThis.caches = { default: {
      async put(key, response) { store.set(key, response.clone()); },
      async match(key) { return store.get(key)?.clone(); },
    } };
    t.after(() => { globalThis.caches = previous; });
    const pending = [];
    const context = { waitUntil(task) { pending.push(task); } };
    let entries = [];
    const { env, calls } = fixture(() => Response.json({ ...publishedEvent, entries }), true);
    for (const published of [false, true]) {
      if (published) entries = [{ title: 'Team A', group: 'standings', cells: ['1', 'Team A', '6'] }];
      const bot = await readTab(env, 'results' + selection, 'Googlebot', context);
      await Promise.all(pending);
      const reads = calls.api.length;
      const browser = await readTab(env, 'results' + selection, 'Mozilla/5.0', context);
      const head = await worker.fetch(new Request(championship + '/results' + selection, { method: 'HEAD' }), env, context);
      assert.equal(calls.api.length, reads);
      assert.equal(bot.robots, null);
      assert.equal(bot.canonical, '<' + championship + (published ? '/standings' : '/results') + selection + '>; rel="canonical"');
      assert.equal(browser.robots, bot.robots);
      assert.equal(browser.canonical, bot.canonical);
      assert.equal(head.headers.get('Link'), bot.canonical);
      assert.equal(head.headers.get('X-Robots-Tag'), bot.robots);
      assert.equal(browser.main, undefined);
    }
  });
}
