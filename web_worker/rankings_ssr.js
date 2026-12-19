import { relayRankings } from './rankings_relay.js';
import { appShell, boundedJson, escape } from './app_shell.js';

export function rankingNav(path) {
  const routes = [
    ['/rankings', 'Rankings'], ['/chess-players', 'Players'],
    ['/chess-players/countries', 'Countries'], ['/memorial', 'Memorial'],
  ];
  const active = path.startsWith('/chess-players/country/') ? '/chess-players/countries' :
    path.startsWith('/chess-players/') && path !== '/chess-players/countries' ? '/chess-players' : path;
  if (!routes.some(([url]) => url === active)) return '';
  return '<nav class="tabs">' + routes.map(([url, label]) =>
    `<a href="${url.slice(1)}"${url === active ? ' aria-current="page"' : ''}>${label}</a>`).join('') + '</nav>';
}

function playerName(player, country = false) {
  const name = [player.title, player.name].filter(Boolean).map(escape).join(' ');
  const path = player.profilePath;
  // A missing path can mean a suppressed profile. Never infer one from the name.
  if (typeof path !== 'string') return name;
  if (country) {
    const id = player.fideid ?? player.fideId;
    const match = /^\/player\/[a-z0-9][a-z0-9-]{0,119}\/([1-9]\d{0,15})(?:\/overview)?$/.exec(path);
    if (!Number.isSafeInteger(id) || match?.[1] !== String(id)) return name;
  } else if (!/^\/player\/[a-z0-9-]+\/(?:\d+(?:-reused)?|memorial-[a-f0-9]{16})(?:\/overview)?$/.test(path)) {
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
  const country = slug.split('-').map(word => word.charAt(0).toUpperCase() + word.slice(1)).join(' ');
  const title = country + ' · ' + list + ' rankings' + (source.searchParams.has('scope') ? ' (all players)' : '');
  return { source, title, resource: 'country/' + code + source.search };
}

export async function countryPreview(country, page, origin, site, ctx, crawler) {
  let markup = '';
  let payload = null;
  try {
    const url = new URL('/_rankings/api/chess-players/' + country.resource, origin);
    const response = await relayRankings(new Request(url), url, site, null, ctx);
    if (!response.ok) throw new Error('Country rankings unavailable');
    const data = await boundedJson(response, 1_000_000);
    if (!Array.isArray(data.players) || data.error || !data.players.every(p =>
      typeof p?.name === 'string' && Number.isInteger(p.fideid ?? p.fideId))) throw new Error('Invalid players');
    const tableHtml = playerTable(data.players.slice(0, 50), true);
    if (tableHtml) markup = appShell(page.path, country.title, rankingNav(page.path) +
      '<section><h1>' + escape(country.title) + '</h1>' + tableHtml + '</section>');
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
  if (crawler) return markup;
  const safe = JSON.stringify(payload).replaceAll('<', '\\u003c');
  // Resolve the read before the preview stylesheet can block scripts.
  return '<script>window.chessEverCountryReady?.(' + safe + ')</script>' + markup;
}
