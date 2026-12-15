const IDENTITY = /^[a-z\d_~-]{1,200}$/i;
const SECTIONS = {
  about: 'About', games: 'Games', players: 'Players', results: 'Results',
  schedule: 'Schedule', news: 'News',
};
const FILTERS = { hubs: 'Event Hub', all: 'Major Events', fide: 'Full FIDE Calendar' };
const STATES = { live: 'Live', upcoming: 'Upcoming', past: 'Past' };

export function eventDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept))) return null;

  const query = url.searchParams;
  const path = url.pathname.replace(/\/$/, '');
  if (path === '/events') {
    const endpoint = new URL('https://chessever.com/api/events/directory');
    const filter = query.get('filter');
    if (filter === 'all' || filter === 'major') endpoint.searchParams.set('filter', 'all');
    if (filter === 'fide') endpoint.searchParams.set('filter', 'fide');
    if (query.get('status') === 'past') endpoint.searchParams.set('status', 'past');
    const search = Array.from((query.get('q') ?? '').trim()).slice(0, 100).join('');
    if (search) endpoint.searchParams.set('q', search);
    const date = query.get('date') ?? '';
    if (/^[1-9]\d{3}-\d{2}-\d{2}$/.test(date) && Number.isFinite(Date.parse(date)) &&
        new Date(date).toISOString().startsWith(date)) endpoint.searchParams.set('date', date);
    const page = query.get('page') ?? '';
    endpoint.searchParams.set('page', /^\d{1,4}$/.test(page) ? String(Number(page)) : '0');
    return { endpoint, section: null };
  }

  const match = /^\/events\/([^/]+)(?:\/([a-z]+))?$/.exec(path);
  if (!match) return null;
  const [, slug, section] = match;
  if (slug === 'chesscom' || !IDENTITY.test(slug) || (section && !Object.hasOwn(SECTIONS, section))) return null;
  const endpoint = new URL('https://chessever.com/api/events/detail');
  endpoint.searchParams.set('slug', slug);
  if (section) endpoint.searchParams.set('section', section);
  for (const key of ['edition', 'tour', ...(section === 'games' ? ['round', 'tab'] : [])]) {
    const value = query.get(key);
    if (value !== null && value.length <= 200) endpoint.searchParams.set(key, value);
  }
  return { endpoint, section };
}

const escape = (value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]);
const list = (value) => Array.isArray(value) ? value : [];
const eventPath = (slug) => typeof slug === 'string' && IDENTITY.test(slug) && slug !== 'chesscom'
  ? `events/${slug}` : '';
const link = (href, title, selected = false) =>
  `<a href="${escape(href)}"${selected ? ' aria-current="page"' : ''}>${escape(title)}</a>`;

function directory(data, query) {
  if (!Array.isArray(data?.groups)) return '';
  const href = (key, value) => {
    const next = new URLSearchParams(query);
    next.delete('page');
    if (value) next.set(key, value);
    else next.delete(key);
    return next.size ? `events?${next}` : 'events';
  };
  const filter = query.get('filter') ?? 'hubs';
  const past = query.get('status') === 'past';
  const filters = Object.entries(FILTERS).map(([key, label]) =>
    link(href('filter', key === 'hubs' ? '' : key), label, filter === key)).join('');
  const groups = data.groups.map((group) => {
    const cards = list(group?.cards).map((card) => {
      const path = eventPath(card?.slug);
      return path ? `<li>${link(path, card.title)}${eventFacts(card, false)}</li>` : '';
    }).join('');
    return cards ? `<section><h2>${escape(group.title)}</h2><ul>${cards}</ul></section>` : '';
  }).join('');
  const pages = [Number(query.get('page')) - 1, data.nextPage];
  const pagination = pages.map((page, index) => Number.isInteger(page) && page >= 0 && page <= 9999
    ? link(href('page', page), index === 0 ? 'Previous page' : 'Next page') : '').join('');
  return `<h1>Events</h1><nav aria-label="Event directories">${filters}</nav>` +
    `<nav aria-label="Event status">${link(href('status', ''), 'Live and upcoming', !past)}` +
    `${link(href('status', 'past'), 'Past', past)}</nav>${groups || '<p>No events found.</p>'}` +
    (pagination ? `<nav aria-label="Event pages">${pagination}</nav>` : '');
}

function eventFacts(card, showState = true) {
  const dates = card.end && card.end !== card.start ? [card.start, card.end].filter(Boolean).join(' – ') : card.start;
  const facts = [showState && Object.hasOwn(STATES, card.state) && STATES[card.state], dates, card.location].filter(Boolean);
  return facts.length ? `<p>${facts.map(escape).join(' · ')}</p>` : '';
}

function detail(data, event) {
  const path = eventPath(data?.card?.slug);
  if (!path || typeof data.card.title !== 'string' || !Array.isArray(data.sections)) return '';
  const sections = data.sections.filter((key) => Object.hasOwn(SECTIONS, key));
  const selected = sections.includes(event.section) ? event.section : data.initialSection;
  const selection = new URLSearchParams(event.endpoint.searchParams);
  for (const key of ['slug', 'section', 'round', 'tab']) selection.delete(key);
  const tabs = sections.filter((key) => key !== 'players' || !list(data.coverage).includes('standings'))
    .map((key) => link(`${path}/${key}${selection.size ? `?${selection}` : ''}`, SECTIONS[key], key === selected))
    .join('');
  const entries = list(data.entries).map((item) => typeof item?.title === 'string'
    ? `<li><strong>${escape(item.title)}</strong>${item.description ? `<p>${escape(item.description)}</p>` : ''}</li>` : '').join('');
  return `<nav aria-label="Events">${link('events', 'All events')}</nav>` +
    `<h1>${escape(data.card.title)}</h1>${eventFacts(data.card)}` +
    `${data.selectedEditionLabel ? `<p>${escape(data.selectedEditionLabel)}</p>` : ''}` +
    (tabs ? `<nav aria-label="Event sections">${tabs}</nav>` : '') +
    (entries ? `<ul>${entries}</ul>` : '');
}

export async function loadEventDocument(site, event) {
  try {
    const response = await site.fetch(new Request(event.endpoint, {
      headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(5000),
    }));
    if (!response.ok) {
      await response.body?.cancel();
      return '';
    }
    const data = await response.json();
    const markup = event.endpoint.pathname.endsWith('/directory')
      ? directory(data, event.endpoint.searchParams) : detail(data, event);
    if (!markup) return '';

    // JSON is public API data. Prevent it from closing the inert script tag.
    const json = JSON.stringify(data).replaceAll('<', '\\u003c');
    return `<main>${markup}</main><script type="application/json" id="events-bootstrap"` +
      ` data-api="${escape(event.endpoint.href)}" data-rendered-at="${Date.now()}">${json}</script>`;
  } catch {
    // A missing event or failed API leaves the normal Flutter startup intact.
    return '';
  }
}
