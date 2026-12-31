import { relayRankings, validRankingSummary } from './rankings_relay.js';
import { appShell, boundedJson, escape } from './app_shell.js';
import { countryScreen } from './phone_screen.js';
import historyPages from './rankings_history.json' with { type: 'json' };
import { historyProfile } from '../web/rankings-history/profile-links.js';

export function rankingHistoryPage(path, site) {
  const history = historyPages[path];
  if (!history) return null;
  const source = new URL(path, site);
  return { path, source, canonical: source.href, title: history.title, history };
}

export function rankingHistoryDocument(page) {
  const { title, description, image, html } = page.history;
  const picture = new URL(image, page.canonical).href;
  const head = `<title>${escape(title)}</title><link rel="canonical" href="${page.canonical}">` +
    `<meta name="description" content="${escape(description)}">` +
    `<meta property="og:type" content="website"><meta property="og:url" content="${page.canonical}">` +
    '<meta name="twitter:card" content="summary_large_image">' +
    ['og', 'twitter'].map(prefix => Object.entries({ title, description, image: picture })
      .map(([key, value]) => `<meta ${prefix === 'og' ? 'property' : 'name'}="${prefix}:${key}" content="${escape(value)}">`)
      .join('')).join('');
  const game = page.path === '/rankings/game';
  const link = game ? '' : '<p><a href="rankings/game">Play the game</a></p>';
  if (page.metadataOnly) return { head, markup: '' };
  const body = game ? html : html.replace(/<td>([^<]+)<\/td>/g, (cell, name) => {
    const path = historyProfile(name);
    return path ? `<td><a href="${escape(path.slice(1))}">${escape(name)}</a></td>` : cell;
  });
  return { head, markup: appShell(page.path,
    game ? 'Rankings game' : 'Time Machine', rankingNav(page.path) + '<section>' + body + link + '</section>') };
}

export function rankingNav(path) {
  const routes = [
    ['/rankings', 'Rankings'], ['/chess-players', 'Players'],
    ['/chess-players/countries', 'Countries'], ['/rankings/time-machine', 'Time Machine'], ['/memorial', 'Memorial'],
  ];
  const active = path === '/rankings/game' ? '/rankings/time-machine' :
    path.startsWith('/chess-players/country/') ? '/chess-players/countries' :
    path.startsWith('/chess-players/') && path !== '/chess-players/countries' ? '/chess-players' : path;
  if (!routes.some(([url]) => url === active)) return '';
  return '<nav class="tabs">' + routes.map(([url, label]) =>
    `<a href="${url.slice(1)}"${url === active ? ' aria-current="page"' : ''}>${label}</a>`).join('') + '</nav>';
}

function countryProfilePath(player) {
  const path = player.profilePath;
  const id = player.fideid ?? player.fideId;
  const match = typeof path === 'string' && /^\/player\/[a-z0-9][a-z0-9-]{0,119}\/([1-9]\d{0,15})(?:\/overview)?$/.exec(path);
  return Number.isSafeInteger(id) && match?.[1] === String(id) ? path : null;
}

function playerName(player, country = false) {
  const name = [player.title, player.name].filter(Boolean).map(escape).join(' ');
  // A missing path can mean a suppressed profile. Never infer one from the name.
  const path = country ? countryProfilePath(player) : player.profilePath;
  if (typeof path !== 'string') return name;
  if (!country && !/^\/player\/[a-z0-9-]+\/(?:\d+(?:-reused)?|memorial-[a-f0-9]{16})(?:\/overview)?$/.test(path)) {
    return name;
  }
  return `<a href="${path.slice(1)}">${name}</a>`;
}

function table(headings, rows) {
  if (!rows.length) return '';
  return '<div class="scroll"><table><thead><tr>' + headings.map(h => `<th>${h}</th>`).join('') +
    '</tr></thead><tbody>' + rows.map(row => '<tr>' + row.map(value =>
      `<td>${value || '–'}</td>`).join('') + '</tr>').join('') + '</tbody></table></div>';
}

// Mirror RankingsReader for listings that the website hydrates client-side.
export async function rankingTable(site, page) {
  const memorial = page.path === '/memorial';
  const countries = page.path === '/chess-players/countries';
  const category = /^\/chess-players\/([a-z0-9-]{1,64})$/.exec(page.path)?.[1];
  if (!memorial && !countries && !category && page.path !== '/rankings') return '';
  const resource = memorial ? 'memorial' : countries ? 'federations' : 'category/' + (category || 'classical-rating-leaders');
  const url = new URL('/api/chess-players/' + resource, page.source);
  if (!memorial && !countries) {
    if (page.source.searchParams.get('scope') === 'all') url.searchParams.set('scope', 'all');
    url.searchParams.set('limit', '50');
    // Without this the rows have no address: the app opens a player itself.
    url.searchParams.set('profiles', '1');
  }
  const response = await site.fetch(new Request(url, {
    headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(1800), redirect: 'manual',
  }));
  if (!response.ok || !response.headers.get('Content-Type')?.startsWith('application/json')) {
    await response.body?.cancel();
    return '';
  }
  const data = await boundedJson(response, 1_000_000);
  if (countries) return table(['Rank', 'Federation', 'Code', 'Top 10 average'], data.federations.map(f => [
    escape(f.rank), /^[a-z0-9-]+$/.test(f.slug) ? `<a href="chess-players/country/${f.slug}">${escape(f.name)}</a>` : escape(f.name),
    escape(f.code), escape(f.topTenAverage),
  ]));
  if (memorial) return table(['Rank', 'Player', 'Federation', 'Born', 'Died', 'Peak rating', 'Peak date'],
    data.players.map(p => [escape(p.rank), playerName(p), ...[p.lastFederationCode, p.born, p.died, p.peakRating, p.peakDate].map(escape)]));
  const players = playerTable(data.players);
  return players && page.path === '/rankings' ? '<h2>Classical rating leaders</h2>' + players : players;
}

function playerTable(players, country = false) {
  return table(['Rank', 'Player', 'Federation', 'Classical', 'Rapid', 'Blitz'],
    players.map((p, i) => [escape(p.rank ?? i + 1), playerName(p, country), ...[p.country, p.rating, p.rapid_rating, p.blitz_rating].map(escape)]));
}

// Only names that cannot be recovered by title-casing the release slug.
// The directory parity test covers every entry without enlarging index.html.
const displayNames = {
  ANT: 'Antigua and Barbuda',
  BIH: 'Bosnia and Herzegovina',
  CIV: 'Cote d’Ivoire',
  COD: 'Democratic Republic of the Congo',
  HKG: 'Hong Kong, China',
  IOM: 'Isle of Man',
  MAC: 'Macau, China',
  SKN: 'Saint Kitts and Nevis',
  VIN: 'Saint Vincent and the Grenadines',
  STP: 'Sao Tome and Principe',
  TLS: 'Timor-Leste',
  TTO: 'Trinidad and Tobago',
  ISV: 'US Virgin Islands',
  USA: 'United States of America',
};
const withArticle = new Set([
  'BAH', 'CAF', 'CAY', 'COD', 'COM', 'CZE', 'DOM', 'FAI', 'GAM', 'IOM', 'ISV', 'IVB', 'MDV', 'NED', 'PHI', 'SEY', 'SOL', 'UAE', 'USA',
]);

// Read the same release map as preloadRankings. Unknown slugs still go
// through the live federation directory in Flutter.
export function countryPage(page, shell) {
  const slug = /^\/chess-players\/country\/([a-z0-9-]+)$/.exec(page?.path)?.[1];
  if (!slug) return;
  const map = /var codes = (\{[^{}]+\});/.exec(shell)?.[1];
  let code;
  try { code = JSON.parse(map)[slug]; } catch { return; }
  if (!/^[A-Z]{3}$/.test(code)) return;
  const source = new URL(page.canonical);
  const list = source.searchParams.get('list') ?? 'classical';
  const country = displayNames[code] ?? slug.split('-').map(word => word.charAt(0).toUpperCase() + word.slice(1)).join(' ');
  const label = list.charAt(0).toUpperCase() + list.slice(1);
  const place = withArticle.has(code) ? 'the ' + country : country;
  const all = source.searchParams.get('scope') === 'all';
  const heading = all ? `${country} Chess Rankings` : `Top Chess Players in ${place}`;
  const title = all ? `${heading} – FIDE ${label} (All Players)` : `${heading} – FIDE ${label} Rankings`;
  // The first browser chunk cannot wait for the player API.
  const description = `Explore FIDE ${list} ratings for ${all ? '' : 'active '}chess players representing ${place}.`;
  return { source, title, heading, description, resource: 'country/' + code + source.search, name: country, code, list, all };
}

// The separately cached Next head can contain 100 players or older profile
// URLs. Build the collection from the visible portion of this exact batch.
function countryCollection(country, description, rows) {
  const url = country.source.href;
  const collection = {
    '@context': 'https://schema.org', '@type': 'CollectionPage',
    '@id': url + '#webpage', url, name: country.title, description,
    publisher: { '@id': country.source.origin + '/#organization' },
    mainEntity: {
      '@type': 'ItemList', numberOfItems: rows.length,
      itemListOrder: 'https://schema.org/ItemListOrderDescending',
      itemListElement: rows.map((player, i) => {
        const path = countryProfilePath(player);
        return { '@type': 'ListItem', position: i + 1,
          ...(path ? { url: country.source.origin + path } : { name: player.name }) };
      }),
    },
  };
  return '<script type="application/ld+json">' + JSON.stringify(collection).replaceAll('<', '\\u003c') + '</script>';
}

export async function countryPreview(country, page, origin, site, ctx, crawler, phone) {
  let markup = '';
  let description = country.description;
  let payload = null;
  try {
    const url = new URL('/_rankings/api/chess-players/' + country.resource, origin);
    const response = await relayRankings(new Request(url), url, site, null, ctx);
    if (!response.ok) throw new Error('Country rankings unavailable');
    const data = await boundedJson(response, 1_000_000);
    if (!Array.isArray(data.players) || data.error || !data.players.every(p =>
      typeof p?.name === 'string' && Number.isInteger(p.fideid ?? p.fideId))) throw new Error('Invalid players');
    const rows = data.players.slice(0, 50);
    const tableHtml = playerTable(rows, true);
    const summary = data.rankingSummary;
    if (country.description && validRankingSummary(summary) && summary.title === country.title) {
      description = summary.description;
    }
    if (tableHtml || description) markup = appShell(page.path, country.title, rankingNav(page.path) +
      '<section><h1>' + escape(country.heading ?? country.title) + '</h1>' +
      (description ? '<p>' + escape(description) + '</p>' : '') + tableHtml + '</section>');
    // A phone sees the app's own first screen (phone_screen.js).
    if (phone && rows.length) markup = countryScreen(country, rows.map(row => ({ ...row, path: countryProfilePath(row) })), description);
    if (description && rows.length) markup += countryCollection(country, description, rows);
    // Keep the complete API page and cursor for Flutter pagination.
    const headers = { 'Content-Type': 'application/json' };
    for (const name of ['Cache-Control', 'X-Ranking-Revision']) {
      const value = response.headers.get(name);
      if (value) headers[name] = value;
    }
    payload = { bytes: JSON.stringify(data), headers };
  } catch {
    // Resolve with null so the browser retries through its ordinary GET.
  }
  if (crawler) return { markup, description };
  // A JSON data block avoids escaping every quote in 100 rows a second
  // time. This pays for the visible list schema even on a cold visit.
  let rows = '';
  let ready;
  if (country.description && payload) {
    rows = '<script type="application/json" id="country-rows">' +
      payload.bytes.replaceAll('<', '\\u003c') + '</script>';
    ready = `{bytes:document.getElementById('country-rows').textContent,headers:` +
      JSON.stringify(payload.headers).replaceAll('<', '\\u003c') + '}';
  } else {
    ready = JSON.stringify(payload).replaceAll('<', '\\u003c');
  }
  // Resolve the read before the preview stylesheet can block scripts.
  // On a cold browser request the head has already streamed.
  const update = description ? `;document.querySelector('meta[name="description"]')?.setAttribute("content",` +
    JSON.stringify(description).replaceAll('<', '\\u003c') + ')' : '';
  return { markup: rows + '<script>window.chessEverCountryReady?.(' + ready + ')' + update + '</script>' + markup, description };
}
