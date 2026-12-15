import { boundedJson, escape } from './app_shell.js';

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

function playerName(player) {
  const name = [player.title, player.name].filter(Boolean).map(escape).join(' ');
  const path = player.profilePath;
  return typeof path === 'string' && /^\/player\/[a-z0-9-]+\/(?:\d+(?:-reused)?|memorial-[a-f0-9]{16})(?:\/overview)?$/.test(path)
    ? `<a href="${path.slice(1)}">${name}</a>` : name;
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
  const players = table(['Rank', 'Player', 'Federation', 'Classical', 'Rapid', 'Blitz'],
    data.players.map((p, i) => [escape(p.rank ?? i + 1), playerName(p), ...[p.country, p.rating, p.rapid_rating, p.blitz_rating].map(escape)]));
  return players && page.path === '/rankings' ? '<h2>Classical rating leaders</h2>' + players : players;
}
