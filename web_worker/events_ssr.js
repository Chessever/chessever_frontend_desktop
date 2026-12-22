import { liveBoards } from './board_ssr.js';
import { appShell, boundedJson, cover, escape, sized } from './app_shell.js';

const IDENTITY = /^[a-z\d_~-]{1,200}$/i;
const SECTIONS = {
  about: 'About', games: 'Games', players: 'Players', results: 'Results',
  schedule: 'Schedule', news: 'News',
};
const GAME_PANELS = new Map([
  ['bracket', 'Bracket'], ['board-prizes', 'Board Prizes'],
  ['standings', 'Standings'], ['player-standings', 'Player Standings'],
]);
const coverageTab = view => view === 'player-standings' ? 'players' : view;
const FILTERS = { all: 'Major Events', fide: 'All Events' };
const STATES = { live: 'Live', upcoming: 'Upcoming', past: 'Past' };
const PUBLIC_SITE = 'https://chessever.com';

export function eventDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept))) return null;

  const query = url.searchParams;
  const path = url.pathname.replace(/\/$/, '');
  if (path === '/events') {
    const endpoint = new URL('/api/events/directory', PUBLIC_SITE);
    const full = query.get('filter') === 'fide';
    endpoint.searchParams.set('filter', full ? 'fide' : 'all');
    endpoint.searchParams.set('view', 'timeline');
    if (full) endpoint.searchParams.set('include', 'broadcasts');
    const search = Array.from((query.get('q') ?? '').trim()).slice(0, 100).join('');
    if (search) endpoint.searchParams.set('q', search);
    const date = query.get('date') ?? '';
    if (/^[1-9]\d{3}-\d{2}-\d{2}$/.test(date) && Number.isFinite(Date.parse(date)) &&
        new Date(date).toISOString().startsWith(date)) endpoint.searchParams.set('date', date);
    const day = endpoint.searchParams.get('date');
    const month = query.get('month') ?? '';
    const validMonth = !day && /^[1-9]\d{3}-(0[1-9]|1[0-2])$/.test(month);
    const today = new Date().toISOString().slice(0, 10);
    let status = query.get('status') ?? query.get('tab');
    if (status == null && day && day !== today) status = day < today ? 'past' : 'upcoming';
    if (status == null && validMonth) status = month < today.slice(0, 7) ? 'past' : 'upcoming';
    if (status !== 'past' && status !== 'upcoming') status = 'current';
    endpoint.searchParams.set('status', status);
    if (validMonth && status !== 'current') endpoint.searchParams.set('month', month);
    const page = query.get('page') ?? '';
    endpoint.searchParams.set('page', /^\d{1,4}$/.test(page) ? String(Number(page)) : '0');
    return { endpoint, section: null, canonical: `${PUBLIC_SITE}/events` };
  }

  const match = /^\/events\/([^/]+)(?:\/([a-z-]+))?$/.exec(path);
  if (!match) return null;
  const [, slug, requested] = match;
  const view = requested === 'roster' ? 'players' : requested;
  const section = GAME_PANELS.has(view) ? 'games' : view;
  if (slug === 'chesscom' || !IDENTITY.test(slug) || (section && !Object.hasOwn(SECTIONS, section))) return null;
  const endpoint = new URL('/api/events/detail', PUBLIC_SITE);
  endpoint.searchParams.set('slug', slug);
  if (section) endpoint.searchParams.set('section', section);
  for (const key of ['edition', 'tour', ...(section === 'games' ? ['round', 'tab'] : section === 'players' ? ['round'] : [])]) {
    const value = query.get(key);
    if (value !== null && value.length <= 200) endpoint.searchParams.set(key, value);
  }
  if (GAME_PANELS.has(view)) endpoint.searchParams.set('tab', coverageTab(view));
  const suffix = view && view !== 'about' ? `/${view}` : '';
  return { endpoint, section, view, combined: query.get('combined') === '1',
    canonical: `${PUBLIC_SITE}/events/${slug}${suffix}` };
}

const list = (value) => Array.isArray(value) ? value : [];
const eventPath = (slug) => typeof slug === 'string' && IDENTITY.test(slug) && slug !== 'chesscom'
  ? `events/${slug}` : '';
const link = (href, title, selected = false) =>
  `<a href="${escape(href)}"${selected ? ' aria-current="page"' : ''}>${escape(title)}</a>`;
const scriptJson = (value) => JSON.stringify(value).replaceAll('<', '\\u003c');

function hasStandings(data) {
  return list(data.sections).includes('games') && (list(data.coverage).includes('standings') ||
    Boolean(data.tour && list(data.rounds).length));
}

function participantsLabel(data) {
  return hasStandings(data) && ['live', 'past'].includes(data.card.state) ? 'Standings' : 'Players';
}

function eventBreadcrumbs(data, event) {
  const trail = [
    { name: 'ChessEver', item: `${PUBLIC_SITE}/` },
    { name: 'Chess Events', item: `${PUBLIC_SITE}/events` },
  ];
  // Use the catalog's canonical slug, including when a broadcast alias was read.
  if (data.card) {
    const item = `${PUBLIC_SITE}/${eventPath(data.card.slug)}`;
    trail.push({ name: data.card.title, item });
    if (event.section && event.section !== 'about' && (data.sections.includes(event.section) ||
        (event.section === 'players' && hasStandings(data)))) {
      const name = GAME_PANELS.get(event.view) ?? SECTIONS[event.section];
      trail.push({ name, item: `${item}/${event.view}` });
    }
  }
  const schema = {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: trail.map((entry, index) => ({
      '@type': 'ListItem', position: index + 1, ...entry,
    })),
  };
  return `<script type="application/ld+json">${scriptJson(schema)}</script>`;
}

export function eventCards(data, period) {
  return data.groups.map((group) => {
    const cards = list(group?.cards).map((card) => {
      if (!card) return '';
      if (data.view !== 'timeline' && period !== 'past') {
        const today = new Date().toISOString().slice(0, 10);
        const starts = Date.parse(card.startsAt);
        const ongoing = ['live', 'current'].includes(card.state) || ((!card.end || card.end >= today) &&
          (Number.isFinite(starts) ? starts <= Date.now() : card.start?.slice(0, 10) <= today));
        if (ongoing !== (period === 'current')) return '';
      }
      const path = eventPath(card?.slug);
      return path ? `<li>${cover(sized(card.image, 216), card.title?.slice(0, 1))}<div>${link(path, card.title)}${eventFacts(card, false)}` +
        (card.round ? `<p>${escape(card.round)}</p>` : '') +
        (card.state === 'upcoming' && list(card.groupIds).length
          ? link(`${path}/standings`, 'Event standings') : '') + '</div></li>' : '';
    }).join('');
    return cards ? `<section><h2>${escape(group.title === 'Playing later today' ? 'Scheduled rounds' : group.title)}</h2><ul class="grid">${cards}</ul></section>` : '';
  }).join('');
}

function directory(data, query) {
  if (!Array.isArray(data?.groups)) return '';
  const href = (key, value) => {
    const next = new URLSearchParams(query);
    next.delete('page');
    next.delete('view');
    next.delete('include');
    if (key === 'status') {
      next.delete('date');
      next.delete('month');
    }
    if (value) next.set(key, value);
    else next.delete(key);
    return next.size ? `events?${next}` : 'events';
  };
  const filter = query.get('filter') ?? 'all';
  const period = query.get('status');
  const filters = Object.entries(FILTERS).map(([key, label]) =>
    link(href('filter', key), label, filter === key)).join('');
  const groups = eventCards(data, period);
  const pages = [Number(query.get('page')) - 1, data.nextPage];
  const pagination = pages.map((page, index) => Number.isInteger(page) && page >= 0 && page <= 9999
    ? link(href('page', page), index === 0 ? 'Previous page' : 'Next page') : '').join('');
  const hidden = ['filter', 'status'].filter(key => query.has(key)).map(key =>
    `<input type="hidden" name="${key}" value="${escape(query.get(key))}">`).join('');
  const search = `<form action="events" method="get">${hidden}` +
    `<input type="search" name="q" aria-label="Search events" placeholder="Search events" value="${escape(query.get('q'))}">` +
    `<input type="date" name="date" aria-label="Date" value="${escape(query.get('date'))}"><button>Search</button></form>`;
  return `<h1>Events</h1><nav aria-label="Event directories">${filters}</nav>` +
    `<div class="toolbar"><nav aria-label="Event status">${['past', 'current', 'upcoming'].map(key =>
      link(href('status', key), key[0].toUpperCase() + key.slice(1), period === key)).join('')}</nav>${search}</div>${groups || '<p>No events found.</p>'}` +
    (pagination ? `<nav aria-label="Event pages">${pagination}</nav>` : '');
}

function eventFacts(card, showState = true) {
  const dates = card.end && card.end !== card.start ? [card.start, card.end].filter(Boolean).join(' – ') : card.start;
  const facts = [showState && Object.hasOwn(STATES, card.state) && STATES[card.state], dates, card.location].filter(Boolean);
  return facts.length ? `<p>${facts.map(escape).join(' · ')}</p>` : '';
}

// Interactive visitors already receive the public head. Use only the stable
// facts from its exact tournament, never a board, a result or a live badge.
export function eventSummary(event, query, metadata) {
  if (!['about', 'players', 'games'].includes(event.section) || !metadata.head ||
      metadata.missing || metadata.robots || metadata.canonical !== event.canonical) return '';
  // Broadcast redirects can name a tour. Leave auth callbacks, filters,
  // editions and round selections to the normal Flutter deep-link handler.
  if (query.size && !(event.section === 'games' && query.size === 1 &&
      /^[a-z0-9]{8}$/i.test(query.get('tour') ?? ''))) return '';

  const root = PUBLIC_SITE + '/events/' + event.endpoint.searchParams.get('slug');
  const events = list(metadata.schema).filter(node => node?.['@type'] === 'SportsEvent');
  if (events.length !== 1) return '';
  const [item] = events;
  if (item.sport !== 'Chess' || item.url !== root || item['@id'] !== root + '#event') return '';

  // A cancelled or postponed event may still carry its original dates.
  if (item.eventStatus !== 'https://schema.org/EventScheduled') return '';
  const text = value => typeof value === 'string' && value.length <= 300 ? value.trim() : '';
  const date = value => typeof value === 'string' && /^[1-9]\d{3}-\d{2}-\d{2}$/.test(value) &&
    Number.isFinite(Date.parse(value)) && new Date(value).toISOString().startsWith(value);
  const title = text(item.name);
  const { startDate: start, endDate: end } = item;
  if (!title || !date(start) || (end != null && (!date(end) || end < start))) return '';
  const location = item.location?.['@type'] === 'Place' ? text(item.location.name) : '';
  return appShell('/events', title, '<div class="toolbar"><div><h1>' + escape(title) + '</h1>' +
    eventFacts({ start, end, location }, false) + '</div>' + link('events', 'All events') + '</div>');
}

function picker(label, options, selected, href) {
  if (options.length < 2) return '';
  const current = options.find(item => item.id === selected || item.slug === selected) ?? options[0];
  return `<details><summary><small>${label}</small>${escape(current.title)}</summary><nav aria-label="${label}">` +
    options.map(item => link(href(item.id), item.title, current === item)).join('') + '</nav></details>';
}

function eventRows(entries, path, query) {
  let body = '';
  let rows = '';
  function flush() {
    if (rows) body += `<div class="scroll"><table>${rows}</table></div>`;
    rows = '';
  }
  for (const item of list(entries)) {
    if (typeof item?.title !== 'string') continue;
    if (list(item.cells).length) {
      rows += '<tr>' + item.cells.map(cell => {
        if (cell !== item.title || !IDENTITY.test(item.round ?? '')) return `<td>${escape(cell)}</td>`;
        const next = new URLSearchParams(query);
        next.set('round', item.round);
        return `<td>${link(`${path}/games?${next}`, cell)}</td>`;
      }).join('') + '</tr>';
      continue;
    }
    flush();
    const url = item.href && URL.parse(item.href, PUBLIC_SITE);
    const title = url?.protocol === 'https:' && !url.username && !url.password
      ? link(url.origin === PUBLIC_SITE && url.pathname.startsWith('/news/') ? url.pathname.slice(1) : url.href, item.title)
      : escape(item.title);
    body += `<section class="panel"><strong>${title}</strong>` +
      (item.description ? `<p>${escape(item.description)}</p>` : '') + '</section>';
  }
  flush();
  return body;
}

// Other sections may omit coverage. Read the matching Games or Results
// document without changing the payload used to start the app.
async function relatedSection(site, event, data, section) {
  const endpoint = new URL(event.endpoint);
  const query = endpoint.searchParams;
  query.set('section', section);
  if (data.tour) query.set('tour', data.tour);
  if (data.edition) query.set('edition', data.edition);
  query.delete('tab');
  query.delete('round');
  try {
    const response = await site.fetch(new Request(endpoint, {
      headers: { Accept: 'application/json' }, redirect: 'manual',
      signal: AbortSignal.timeout(section === 'games' ? 5000 : 1500),
    }));
    if (!response.ok) {
      await response.body?.cancel();
      return null;
    }
    const related = await boundedJson(response, section === 'games' ? 4_000_000 : 1_000_000);
    if (related.card?.slug !== data.card.slug || related.tour !== data.tour ||
        related.edition !== data.edition) return null;
    return { data: related, query };
  } catch {
    return null;
  }
}

async function standings(site, event, data) {
  if (event.combined || !data.tour || !data.sections.includes('results')) return '';
  const results = await relatedSection(site, event, data, 'results');
  if (!results) return '';
  const rows = list(results.data.entries).filter(row => row?.group === 'standings');
  return eventRows(rows, eventPath(data.card.slug), results.query);
}

async function detail(data, event, site) {
  const path = eventPath(data?.card?.slug);
  if (!path || typeof data.card.title !== 'string' || !Array.isArray(data.sections)) return '';
  const sections = data.sections.filter(key => Object.hasOwn(SECTIONS, key));
  const selected = sections.includes(event.section) ? event.section : data.initialSection;
  const query = event.endpoint.searchParams;
  const selection = new URLSearchParams(query);
  for (const key of ['slug', 'section', 'round', 'tab']) selection.delete(key);
  const route = (section, params) => `${path}/${section}${params.size ? `?${params}` : ''}`;
  const games = event.section !== 'players' && selected === 'games';
  const combined = games && data.canCombine && event.combined;
  const coverage = list(data.coverage);
  const href = key => route(key, selection);
  // Coverage is only populated on Games. Other sections still carry the
  // tour and rounds. Keep the public records linked outside the tab strip.
  const participants = hasStandings(data);
  const label = participantsLabel(data);
  const active = participants && selected === 'games' && query.get('tab') === 'standings'
    ? 'standings' : selected;
  const participantView = label === 'Standings' ? 'standings' : 'players';
  const records = [];
  const upcoming = !['live', 'past'].includes(data.card.state);
  const pendingStandings = event.view === 'standings' && upcoming;
  const hasGames = sections.includes('games');
  // The landing page can name just some panels. Supplement those links
  // from the same edition and tour without changing the visible tabs.
  const available = new Set(coverage);
  let gamesData;
  if (hasGames && event.section !== 'games' &&
      [...GAME_PANELS.keys()].some(view => view !== 'standings' && !available.has(coverageTab(view)))) {
    gamesData = (await relatedSection(site, event, data, 'games'))?.data;
    for (const tab of list(gamesData?.coverage)) available.add(tab);
  }
  if (hasGames) {
    for (const [view, title] of GAME_PANELS) {
      if (view !== 'standings' && available.has(coverageTab(view))) {
        records.push(link(href(view), title, event.view === view));
      }
    }
  }
  // A broadcast can omit round data even after play starts. Keep its
  // standings linked whenever the participant tab doesn't already do so.
  const standingsTab = participants && participantView === 'standings';
  if (!standingsTab && !pendingStandings && (hasGames || (upcoming && sections.includes('players')))) {
    records.push(link(href('standings'), 'Event standings'));
  }
  const gamesSections = list(gamesData?.sections);
  const playersTab = participants ? participantView === 'players' : sections.includes('players');
  if (!playersTab && (sections.includes('players') || data.hasPlayerRoster ||
      gamesData?.hasPlayerRoster || gamesSections.includes('players'))) {
    records.push(link(href('players'), 'View roster', active === 'players'));
  }
  if (!sections.includes('results') && gamesSections.includes('results')) {
    records.push(link(href('results'), 'View results'));
  }
  const tabs = sections.map((key) => {
    if (participants && key === 'players') return '';
    if (key === 'results' && (participants || (hasGames && data.card.state !== 'past'))) {
      records.push(link(href(key), 'View results', selected === key));
      return '';
    }
    const tab = link(href(key), SECTIONS[key], key === active);
    return key === 'games' && participants
      ? tab + link(href(participantView), label, active === participantView) : tab;
  }).join('');
  const editions = picker('Edition', list(data.editions), data.edition, id => route(selected, new URLSearchParams({ edition: id })));
  const tours = [...list(data.tours)];
  if (games && data.canCombine) tours.unshift({ id: '', title: 'Combined' });
  const tour = picker('Section', tours, combined ? '' : data.tour, id => {
    const next = new URLSearchParams(selection);
    if (id) next.set('tour', id);
    else next.set('combined', '1');
    return route(selected, next);
  });
  const rounds = games && !combined ? picker('Round', [{ id: '', title: 'All rounds' }, ...list(data.rounds)], query.get('round') ?? '', id => {
    const next = new URLSearchParams(selection);
    if (id) next.set('round', id);
    if (GAME_PANELS.has(event.view)) return route(event.view, next);
    if (coverage.includes(query.get('tab'))) next.set('tab', query.get('tab'));
    return route('games', next);
  }) : '';
  const showStandings = active === 'standings' && label === 'Standings';
  const boards = pendingStandings
    ? '<section class="panel"><h2>Standings</h2><p>' +
      '<svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round">' +
      '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg> ' +
      'Standings will be available after the event starts.</p></section>'
    : showStandings ? await standings(site, event, data)
    : games ? await liveBoards(site, data, event) : '';
  const tools = editions + tour + rounds;
  return `<div class="toolbar"><div><h1>${escape(data.card.title)}</h1>${eventFacts(data.card)}</div>` +
    `${link('events', 'All events')}</div>` +
    (tabs ? `<nav aria-label="Event sections">${tabs}</nav>` : '') +
    (tools ? `<div class="toolbar">${tools}</div>` : '') +
    (boards || (games && !data.entries?.length && !query.has('tab') ? `<ul>${list(data.rounds).map(round => {
      const next = new URLSearchParams(selection);
      next.set('round', round.id);
      return `<li>${link(route('games', next), round.title, query.get('round') === round.id)}</li>`;
    }).join('')}</ul>` : '')) +
    (pendingStandings || (showStandings && boards) ? '' : eventRows(data.entries, path, selection)) +
    (records.length ? `<p>${records.join(' · ')}</p>` : '');
}

export async function loadEventDocument(site, event, document) {
  try {
    const response = await site.fetch(new Request(event.endpoint, {
      headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(8000),
    }));
    if (!response.ok) {
      await response.body?.cancel();
      return '';
    }
    const data = await boundedJson(response, 4_000_000);
    const markup = event.endpoint.pathname.endsWith('/directory')
      ? directory(data, event.endpoint.searchParams) : await detail(data, event, site);
    if (!markup) return '';

    // Filtered directories intentionally omit JSON-LD. Only synthesize
    // breadcrumbs when the website preview itself was unavailable.
    const seo = await document;
    const breadcrumbs = seo?.head || seo?.schema?.length ? '' : eventBreadcrumbs(data, event);
    return appShell('/events', data.card?.title ?? 'Events', markup) + breadcrumbs +
      `<script type="application/json" id="events-bootstrap" data-api="${escape(event.endpoint.href)}"` +
      ` data-rendered-at="${Date.now()}">${scriptJson(data)}</script>`;
  } catch {
    // A missing event or failed API leaves the normal Flutter startup intact.
    return '';
  }
}
