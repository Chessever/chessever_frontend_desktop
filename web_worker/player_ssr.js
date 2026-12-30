import { fallbackHead, gonePage } from './public_seo.js';
import { appShell, boundedJson, profileHeader, escape } from './app_shell.js';
import { publicContent, readPublicPage } from './page_ssr.js';

const SITE = 'https://chessever.com';
const PROFILE = /^\/player\/([a-z\d][a-z\d-]{0,199})\/([1-9]\d{0,15}(?:-reused)?|memorial-[a-f0-9]{16})(?:\/overview)?\/?$/;

export function playerDocument(request, url) {
  const accept = request.headers.get('Accept');
  if (request.method !== 'GET' || (accept && !/text\/html|\*\/\*/i.test(accept))) return null;
  const match = PROFILE.exec(url.pathname);
  if (!match) return null;
  const [, slug, identity] = match;
  return { canonical: `${SITE}/player/${slug}/${identity}`, identity };
}

function hasType(node, type) {
  return node?.['@type'] === type || (Array.isArray(node?.['@type']) && node['@type'].includes(type));
}

function profileGraph(raw, identity) {
  let schema;
  try { schema = JSON.parse(raw); } catch { return null; }
  if (!Array.isArray(schema?.['@graph'])) return null;
  const nodes = schema['@graph'];
  const page = nodes.find((node) => hasType(node, 'ProfilePage'));
  if (!page || typeof page.mainEntity?.['@id'] !== 'string') return null;
  const person = nodes.find((node) => node?.['@id'] === page.mainEntity['@id'] && hasType(node, 'Person'));
  const canonical = URL.parse(typeof person?.url === 'string' ? person.url : '');
  if (canonical?.origin !== SITE || PROFILE.exec(canonical.pathname)?.[2] !== identity ||
      typeof person.name !== 'string' || !person.name.trim()) return null;
  const publisherId = page.publisher?.['@id'];
  const publisher = publisherId && nodes.find((node) => node?.['@id'] === publisherId && hasType(node, 'Organization'));
  return { person, page, publisher, breadcrumb: nodes.find((node) => hasType(node, 'BreadcrumbList')), canonical };
}

// Same public series as FideRatingHistoryService. A slow or unavailable
// chart must not prevent the rest of the profile being rendered.
async function historyChart(id) {
  try {
    const response = await fetch(`https://fideratings.com/api/player/${id}/history?type=standard`, {
      redirect: 'manual', signal: AbortSignal.timeout(850), headers: { Accept: 'application/json' },
    });
    if (!response.ok) {
      await response.body?.cancel();
      return '';
    }
    const { history } = await boundedJson(response, 256_000);
    const months = new Map();
    for (const point of history) {
      const rating = Number(point?.rating);
      if (/^\d{4}-(0[1-9]|1[0-2])$/.test(point?.date) && Number.isInteger(rating) && rating > 0 && rating < 4000) {
        months.set(point.date, rating);
      }
    }
    const dates = [...months.keys()].sort().slice(-60);
    if (dates.length < 2) return '';
    const values = dates.map(date => months.get(date));
    const low = Math.min(...values) - 10;
    const high = Math.max(...values) + 10;
    const points = values.map((value, i) =>
      `${48 + Math.round(536 * i / (dates.length - 1))},${12 + Math.round(180 * (high - value) / (high - low))}`).join(' ');
    const ticks = [0, 1, 2, 3, 4].map(i =>
      `<text x="0" y="${16 + i * 45}">${Math.round(high - (high - low) * i / 4)}</text>` +
      `<path d="M48 ${12 + i * 45}h536" stroke="#343438"/>`).join('');
    return '<section class="panel"><h2>Rating history</h2><p>Classical</p>' +
      '<svg class="chart" role="img" aria-label="Classical FIDE rating history" viewBox="0 0 600 225">' +
      `${ticks}<polyline points="${points}" stroke="currentColor" stroke-width="2.5" fill="none"/>` +
      `<text x="48" y="218">${dates[0]}</text><text x="584" text-anchor="end" y="218">${dates.at(-1)}</text></svg></section>`;
  } catch {
    return '';
  }
}

function performance(content, description) {
  const rates = ['win', 'draw', 'loss'].map(key => {
    const rate = content.rates.get(key);
    return rate ? `<span>${key[0].toUpperCase() + key.slice(1)}<b>${rate}</b></span>` : '';
  }).join('');
  const colors = Array.from(content.colors.values(), label => `<p>${escape(label)}</p>`).join('');
  const total = content.blocks.find(([, text]) => /^Across [\d,]+ .*games/i.test(text))?.[1];
  return '<section class="panel">' + (rates ? `<h2>Overall performance</h2><div class="stats">${rates}</div>` : '') +
    (total ? `<p>${escape(total)}</p>` : '') +
    (colors ? `<h3>Performance by color</h3>${colors}` : '') +
    (description && !total ? `<p>${escape(description)}</p>` : '') + '</section>';
}

export async function loadPlayerDocument(site, profile, metadataOnly) {
  try {
    const signal = AbortSignal.timeout(8000);
    const fetchProfile = (url) => site.fetch(new Request(url, {
      headers: { Accept: 'text/html', 'User-Agent': 'ChessEver-Preview (compatible; Twitterbot/1.0)' }, redirect: 'manual', signal,
    }));
    let response = await fetchProfile(profile.canonical);
    if ([301, 302, 307, 308].includes(response.status)) {
      const location = response.headers.get('Location');
      const next = location && URL.parse(location, profile.canonical);
      await response.body?.cancel();
      if (next?.origin !== SITE || PROFILE.exec(next.pathname)?.[2] !== profile.identity) return { markup: '' };
      response = await fetchProfile(next);
    }
    if (response.status === 404 || response.status === 410) {
      await response.body?.cancel();
      return gonePage(response.status);
    }
    if (!response.ok || !response.headers.get('Content-Type')?.startsWith('text/html')) {
      await response.body?.cancel();
      return { markup: '' };
    }
    let data;
    let chart;
    const content = await readPublicPage(response, new URL(profile.canonical), false, raw => {
      if (data) return;
      data = profileGraph(raw, profile.identity);
      if (!metadataOnly && /^\d+$/.test(profile.identity) && data?.person.additionalProperty?.some?.(p => p?.name === 'classicalRating')) {
        chart = historyChart(profile.identity);
      }
    }, metadataOnly);
    // A verified profile graph can arrive with an otherwise bare noindex head.
    // HTTP 404 and 410 responses have already returned above.
    if (content.seo.missing && data) content.seo = {};
    if (!data) return { ...content.seo, markup: '' };
    const { person, page, publisher, breadcrumb, canonical } = data;
    const name = [person.honorificPrefix, person.name].filter((value) => typeof value === 'string' && value).join(' ');
    const description = typeof page.description === 'string' ? page.description : '';
    if (!content.seo.head) {
      content.seo.canonical = canonical.origin + canonical.pathname;
      content.seo.head = fallbackHead({
        source: canonical, title: name, canonical: content.seo.canonical, description, type: 'profile',
      });
    }
    const schema = { '@context': 'https://schema.org', '@graph': [publisher, person, page, breadcrumb].filter(Boolean) };
    if (metadataOnly) {
      // The verified graph already has the identity and FIDE ratings. Leave
      // the photo, history and recent games to Flutter on interactive visits.
      const result = { ...content.seo, schema: schema['@graph'], markup: '' };
      try {
        const header = profileHeader(person, canonical, 'overview', content.links, { showPhoto: false });
        result.markup = appShell(canonical.pathname, name, header);
      } catch {
        // A malformed optional field must not discard a valid SEO head.
      }
      return result;
    }
    // A legend's profile opens on the biography, for readers as well.
    const about = content.blocks.findIndex(([, copy]) => copy === 'Player biography') + 1;
    if (about) {
      return { ...content.seo, schema: schema['@graph'], markup: appShell(canonical.pathname, name,
        profileHeader(person, canonical, 'about', content.links) + (description ? `<p>${escape(description)}</p>` : '') +
        '<section class="panel"><h2>Player biography</h2>' +
        publicContent({ blocks: content.blocks.slice(about), sources: content.sources }) + '</section>') };
    }
    const header = profileHeader(person, canonical, 'overview', content.links);
    const history = await chart;
    const stats = performance(content, description);
    const dashboard = history ? `<div class="dashboard">${history}${stats}</div>` : stats;
    const cards = (title, prefix) => {
      const links = new Map([...content.links].filter(([path]) => prefix.test(path)));
      return links.size ? `<section><h2>${title}</h2>${publicContent({ links, images: content.images })}</section>` : '';
    };
    const openings = Array.from(content.openings.values(), label => `<li>${escape(label)}</li>`).join('');
    const rest = cards('Recent events', /^\/(?:broadcast|events)\//) +
      (openings ? `<section class="panel"><h2>Opening repertoire</h2><ul>${openings}</ul></section>` : '') +
      cards('Recent games', /^\/games\//) + cards('News', /^\/news\//);
    return { ...content.seo, schema: schema['@graph'],
      markup: appShell(canonical.pathname, name, header + dashboard + rest) };
  } catch {
    // An unavailable website profile leaves Flutter's normal startup intact.
    return { markup: '' };
  }
}
