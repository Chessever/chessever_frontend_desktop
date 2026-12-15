const IDENTITY = /^[a-z\d_~-]{1,200}$/i;
const SECTIONS = {
  about: 'About', games: 'Games', players: 'Players', results: 'Results',
  schedule: 'Schedule', news: 'News',
};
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

  const match = /^\/events\/([^/]+)(?:\/([a-z]+))?$/.exec(path);
  if (!match) return null;
  const [, slug, section] = match;
  if (slug === 'chesscom' || !IDENTITY.test(slug) || (section && !Object.hasOwn(SECTIONS, section))) return null;
  const endpoint = new URL('/api/events/detail', PUBLIC_SITE);
  endpoint.searchParams.set('slug', slug);
  if (section) endpoint.searchParams.set('section', section);
  for (const key of ['edition', 'tour', ...(section === 'games' ? ['round', 'tab'] : section === 'players' ? ['round'] : [])]) {
    const value = query.get(key);
    if (value !== null && value.length <= 200) endpoint.searchParams.set(key, value);
  }
  const suffix = section && section !== 'about' ? `/${section}` : '';
  return { endpoint, section, roster: section === 'players' && query.get('tab') === 'roster',
    canonical: `${PUBLIC_SITE}/events/${slug}${suffix}` };
}

const escape = (value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]);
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
      const name = event.section === 'players' && !event.roster ? participantsLabel(data) : SECTIONS[event.section];
      trail.push({ name, item: `${item}/${event.section}` });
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

function directory(data, query) {
  if (!Array.isArray(data?.groups)) return '';
  const href = (key, value) => {
    const next = new URLSearchParams(query);
    for (const param of ['view', 'include', 'page']) next.delete(param);
    if (key === 'status') {
      next.delete('date');
      next.delete('month');
    }
    if (value) next.set(key, value);
    else next.delete(key);
    return next.size ? `events?${next}` : 'events';
  };
  const filter = query.get('filter');
  const status = query.get('status');
  const periods = ['past', 'current', 'upcoming'].map(key =>
    link(href('status', key), key[0].toUpperCase() + key.slice(1), key === status)).join('');
  const filters = Object.entries(FILTERS).map(([key, label]) =>
    link(href('filter', key), label, filter === key)).join('');
  const groups = data.groups.map((group) => {
    const cards = list(group?.cards).map((card) => {
      const path = eventPath(card?.slug);
      return path ? `<li>${link(path, card.title)}${eventFacts(card, false)}</li>` : '';
    }).join('');
    // Only the browser can determine the visitor's day.
    const heading = group.title === 'Playing later today' ? 'Scheduled rounds' : group.title;
    return cards ? `<section><h2>${escape(heading)}</h2><ul>${cards}</ul></section>` : '';
  }).join('');
  const pages = [Number(query.get('page')) - 1, data.nextPage];
  const pagination = pages.map((page, index) => Number.isInteger(page) && page >= 0 && page <= 9999
    ? link(href('page', page), index === 0 ? 'Previous page' : 'Next page') : '').join('');
  return `<h1>Events</h1><nav aria-label="Event directories">${filters}</nav>` +
    `<nav aria-label="Event status">${periods}</nav>${groups || '<p>No events found.</p>'}` +
    (pagination ? `<nav aria-label="Event pages">${pagination}</nav>` : '');
}

function eventFacts(card, showState = true) {
  const dates = card.end && card.end !== card.start ? [card.start, card.end].filter(Boolean).join(' – ') : card.start;
  const facts = [showState && Object.hasOwn(STATES, card.state) && STATES[card.state], dates, card.location].filter(Boolean);
  return facts.length ? `<p>${facts.map(escape).join(' · ')}</p>` : '';
}

function detail(data, event, scores) {
  const path = eventPath(data?.card?.slug);
  if (!path || typeof data.card.title !== 'string' || !Array.isArray(data.sections)) return '';
  const sections = data.sections.filter((key) => Object.hasOwn(SECTIONS, key));
  const selected = sections.includes(event.section) ? event.section : data.initialSection;
  const selection = new URLSearchParams(event.endpoint.searchParams);
  for (const key of ['slug', 'section', 'round', 'tab']) selection.delete(key);
  const href = (key, extra = {}) => {
    const query = new URLSearchParams(selection);
    for (const [name, value] of Object.entries(extra)) query.set(name, value);
    return `${path}/${key}${query.size ? `?${query}` : ''}`;
  };
  // Coverage is only populated on Games. Other sections still carry the
  // tour and rounds. Keep the public records linked outside the tab strip.
  const standings = hasStandings(data);
  const label = participantsLabel(data);
  const active = standings && (event.section === 'players' || (selected === 'games' && event.endpoint.searchParams.get('tab') === 'standings'))
    ? 'standings' : selected;
  const records = [];
  const tabs = sections.map((key) => {
    if (standings && key === 'players') {
      if (data.hasPlayerRoster && label === 'Standings') records.push(link(href(key, { tab: 'roster' }), 'View roster', event.roster));
      return '';
    }
    if (key === 'results' && (standings || (sections.includes('games') && data.card.state !== 'past'))) {
      if (data.card.state !== 'upcoming' || data.isSeries) records.push(link(href(key), 'View results', selected === key));
      return '';
    }
    const tab = link(href(key), SECTIONS[key], key === active);
    return key === 'games' && standings
      ? tab + link(href('players'), label, active === 'standings' && !event.roster) : tab;
  }).join('');
  const entries = (scores?.length ? scores : list(data.entries)).map((item) => {
    if (typeof item?.title !== 'string') return '';
    const title = item.group === 'schedule' && item.round && sections.includes('games')
      ? link(href('games', { round: item.round }), item.title) : escape(item.title);
    const cells = list(item.cells);
    const summary = item.group === 'standings' && cells.length === 3
      ? `Rank ${cells[0]} · Points ${cells[2]}`
      : cells.filter((value) => value !== item.title && value !== '').join(' · ');
    const description = item.description || summary;
    return `<li><strong>${title}</strong>${description ? `<p>${escape(description)}</p>` : ''}</li>`;
  }).join('');
  return `<nav aria-label="Events">${link('events', 'All events')}</nav>` +
    `<h1>${escape(data.card.title)}</h1>${eventFacts(data.card)}` +
    `${data.selectedEditionLabel ? `<p>${escape(data.selectedEditionLabel)}</p>` : ''}` +
    (tabs ? `<nav aria-label="Event sections">${tabs}</nav>` : '') +
    (records.length ? `<p>${records.join(' · ')}</p>` : '') +
    (entries ? `<ul>${entries}</ul>` : '');
}

export async function loadEventDocument(site, event) {
  try {
    const response = await site.fetch(new Request(event.endpoint, {
      headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(8000),
    }));
    if (!response.ok) {
      await response.body?.cancel();
      return '';
    }
    const data = await response.json();
    // The public API keeps the roster and scores in separate sections. Only
    // a direct visit to the running event's participant page needs scores.
    // Leave the original bootstrap intact for Flutter and fall back to the
    // published field when the results feed is late.
    let scores;
    if (event.section === 'players' && !event.roster && participantsLabel(data) === 'Standings' &&
        data.sections.includes('results')) {
      const url = new URL(event.endpoint);
      url.searchParams.set('section', 'results');
      if (data.tour) url.searchParams.set('tour', data.tour);
      try {
        const result = await site.fetch(new Request(url, {
          headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(1200),
        }));
        if (result.ok) {
          const table = await result.json();
          if (table.card?.slug === data.card.slug && table.tour === data.tour && table.edition === data.edition) {
            scores = list(table.entries).filter((row) => row?.group === 'standings');
          }
        } else await result.body?.cancel();
      } catch { /* The roster is still useful. */ }
    }
    const markup = event.endpoint.pathname.endsWith('/directory')
      ? directory(data, event.endpoint.searchParams) : detail(data, event, scores);
    if (!markup) return '';

    // JSON is public API data. Prevent it from closing the inert script tag.
    return `<main>${markup}</main>${eventBreadcrumbs(data, event)}` +
      `<script type="application/json" id="events-bootstrap" data-api="${escape(event.endpoint.href)}"` +
      ` data-rendered-at="${Date.now()}">${scriptJson(data)}</script>`;
  } catch {
    // A missing event or failed API leaves the normal Flutter startup intact.
    return '';
  }
}
