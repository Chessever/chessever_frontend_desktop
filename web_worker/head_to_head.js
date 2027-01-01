// Head to Head for search engines: the page, and one page for each famous
// matchup (head_to_head.json, the app's featured_matchups.dart). The app shows
// everyone the same score and the same latest games on these addresses.
import { headToHeadPath, matchups, ROOT } from './head_to_head_paths.js';
import { appShell, boundedJson, escape } from './app_shell.js';
import { fallbackHead } from './public_seo.js';

const SITE = 'https://chessever.com';
const LATEST = 10;

export function headToHeadPage(path) {
  if (headToHeadPath(path) !== path) return null;
  const canonical = SITE + path;
  const page = { path, canonical, source: new URL(canonical), headToHead: true };
  if (path === ROOT) {
    return { ...page, title: 'Chess Head to Head: Compare Two Players',
      description: 'Compare two chess players: who is ahead, their score in classical, rapid and blitz, and the games they played against each other.' };
  }
  const pair = matchups.get(path.slice(ROOT.length + 1));
  const [a, b] = pair;
  return { ...page, pair, title: `${a.name} vs ${b.name}: Head-to-Head Record`,
    description: `${a.name} against ${b.name}: who is ahead, their score in classical, rapid and blitz chess, and their latest games.` };
}

// What the app counts (versus_models.dart, online_play.dart), for the rows of
// the games archive. Keep them in step; the tests read one archive with both.
const CHESS960 = /free[\s-]?x?style|fis[cs]?h?er[\s-]*r?andom|fischer(?:schach|sjakk)|(?<!\d)960\b|9lx\b|\bfrc\b|\brandom chess\b|clutch chess:? the legends/i;
const RAPID = /\brapid|\bcct\b|champions chess tour|\bclutch\b/i;
const BLITZ = /blitz|armageddon|bullet/i;
const SCREENS = /\be-?sports\b|speed chess|\bftx\b|meltwater/i;
const ONLINE = new RegExp([
  'titled (?:tue|arena)', '\\bonline\\b', 'chess\\.com', '\\bchesscom\\b', '\\blichess\\b', '\\binternet\\b',
  '\\bvirtual\\b', '\\btornelo\\b', '\\bchess24\\b', '\\bbullet\\b', '\\bbrawl\\b', 'champions chess tour', '\\bcct\\b',
  'freestyle friday', '\\d\\s*\\+?\\s*\\d thursday', 'collegiate chess league', 'chessable masters', 'aimchess rapid',
  'airthings masters', 'julius b(?:ae|ä)r', 'chesskid cup', 'charity cup \\(', 'indian chess tour',
  'challengers chess tour', 'mrdodgy', '\\bfrc world championship qualifier',
  'freestyle chess world championship.*(?:qualifier|play[ -]in)',
].join('|'), 'i');
const BOARD = /champions chess tour finals 2023|\bcct final.*2023/i;
const ONLINE_PLACE = /\bonline\b|\binternet\b|\bvirtual\b|\bchess24|\btornelo|\bplaychess|\bchesskid/i;
const TWIC_PLACE = /\s(?!INT$)[A-Z]{3}$/;
const PLATFORMS = new Set(['chess.com', 'lichess.org', 'lichess', 'tcec-chess.com', 'tcec', 'chess24.com', 'chess24', 'chessbase.com', 'playchess.com', 'iccf.com']);

const text = value => {
  const clean = value == null ? '' : String(value).trim();
  return clean === '?' ? '' : clean;
};

function namesPlatform(location) {
  const value = location.toLowerCase();
  if (!value) return false;
  if (value === 'int' || value.startsWith('www.') || value.includes('chess.com') || value.includes('lichess') ||
      /^https?:\/\//.test(value)) return true;
  const host = value.split('/')[0];
  return PLATFORMS.has(host) || (!/[, ]/.test(host) && host.includes('.'));
}

function playedOnline(location, names) {
  const all = names.filter(Boolean).map(name => `${name} ${name.replace(/[-_]+/g, ' ')}`).join(' | ');
  if (SCREENS.test(all)) return true;
  if (BOARD.test(all) || TWIC_PLACE.test(location)) return false;
  return namesPlatform(location) || ONLINE_PLACE.test(location) || ONLINE.test(all);
}

function readGame(row) {
  const id = text(row?.id);
  if (!id || !['win', 'draw', 'loss'].includes(row.outcome)) return null;
  const event = text(row.event);
  const name = text(row.canonicalEvent) || event;
  const site = text(row.site);
  const slug = /^https?:\/\/(?:www\.)?(?:lichess\.org\/broadcast|chess\.com\/events)\/([^/?#]+)/i.exec(site)?.[1] ?? '';
  const online = row.isOnline === true || playedOnline(slug ? '' : site, [event, name, slug]);
  const control = text(row.timeControl).toUpperCase();
  const names = `${event} | ${name}`;
  const format = row.variant === 'chess960' || (row.variant == null && !text(row.eco) && CHESS960.test(names)) ? 'chess960'
    : control === 'RAPID' ? 'rapid'
    : control === 'BLITZ' || control === 'BULLET' ? 'blitz'
    : BLITZ.test(names) ? 'blitz'
    : online || RAPID.test(names) ? 'rapid' : 'classical';
  const day = /^\d{4}-\d{2}-\d{2}/.exec(text(row.date))?.[0] ?? '';
  return { id, event: name, online, format, day, white: row.color === 'white', outcome: row.outcome };
}

const tally = games => {
  const count = outcome => games.filter(game => game.outcome === outcome).length;
  const [wins, draws, losses] = [count('win'), count('draw'), count('loss')];
  return { games: games.length, wins, draws, losses, a: wins + draws / 2, b: losses + draws / 2 };
};

// Chess960 stands apart, as in the app.
export function headToHeadScore(rows) {
  const seen = new Set();
  const all = [];
  for (const row of rows) {
    const game = readGame(row);
    if (!game || seen.has(game.id)) continue;
    seen.add(game.id);
    all.push(game);
  }
  const games = all.filter(game => game.format !== 'chess960');
  const of = format => tally(games.filter(game => game.format === format));
  const dated = games.filter(game => game.day).sort((x, y) => x.day < y.day ? 1 : x.day > y.day ? -1 : 0);
  return {
    total: tally(games), classical: of('classical'), rapid: of('rapid'), blitz: of('blitz'),
    board: tally(games.filter(game => !game.online)), online: tally(games.filter(game => game.online)),
    chess960: tally(all.filter(game => game.format === 'chess960')),
    latest: dated.slice(0, LATEST),
  };
}

// Anonymous reads of the public archive, as a signed-out visitor's app makes
// them. Never a viewer's credentials.
async function archive(env, path, query, signal) {
  const origin = env.CATALOG_SUPABASE_URL;
  const key = env.CATALOG_ANON_KEY;
  if (!key || !/^https:\/\/[a-z0-9]+\.supabase\.co\/?$/.test(origin)) throw new Error('No archive');
  const url = new URL('/functions/v1/gamebase-proxy/api/player' + path, origin);
  url.search = new URLSearchParams(query);
  const response = await fetch(url, {
    headers: { Accept: 'application/json', apikey: key, Authorization: 'Bearer ' + key },
    redirect: 'manual', signal,
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error('Archive unavailable');
  }
  return boundedJson(response, 4_000_000);
}

async function playerId(env, fide, signal) {
  const answer = await archive(env, '', { fideId: String(fide), pageSize: '100' }, signal);
  const rows = Array.isArray(answer) ? answer : answer?.data;
  const id = rows?.find?.(row => String(row?.fideId ?? '').trim() === String(fide))?.id;
  if (!/^[0-9a-f-]{36}$/i.test(id ?? '')) throw new Error('Unknown player');
  return id;
}

async function readScore(env, [a, b]) {
  const signal = AbortSignal.timeout(12_000);
  const [left, right] = await Promise.all([playerId(env, a.fide, signal), playerId(env, b.fide, signal)]);
  const rows = [];
  for (let page = 0; page < 10; page++) {
    const answer = await archive(env, `/${left}/games`, { opponentId: right, color: 'all', pageNumber: String(page), pageSize: '500' }, signal);
    if (!Array.isArray(answer?.data)) throw new Error('Invalid archive');
    rows.push(...answer.data);
    if (!answer.data.length || answer.metadata?.hasMore !== true) break;
  }
  const score = headToHeadScore(rows);
  if (!score.total.games) throw new Error('No games');
  return score;
}

const FRESH = 3 * 3600_000;
const KEPT = 7 * 86_400;

// A score is read at most every three hours in a data center. When the
// archive does not answer, the last one stands.
async function cachedScore(env, page, ctx, cache = globalThis.caches?.default) {
  const key = `${SITE}/.chessever-apex-cache/head-to-head/v1${page.path}`;
  let kept;
  try {
    const hit = await cache?.match(key);
    if (hit) kept = { at: Number(hit.headers.get('X-ChessEver-Apex-Stored-At')), score: await hit.json() };
  } catch { /* Read it again. */ }
  if (kept && Date.now() - kept.at < FRESH) return kept.score;
  try {
    const score = await readScore(env, page.pair);
    const store = cache?.put(key, Response.json(score, { headers: {
      'Cache-Control': `public, max-age=${KEPT}`, 'X-ChessEver-Apex-Stored-At': String(Date.now()),
    } }))?.catch(() => {});
    if (store) ctx?.waitUntil ? ctx.waitUntil(store) : await store;
    return score;
  } catch (error) {
    if (kept) return kept.score;
    throw error;
  }
}

const score = (row, a = row.a, b = row.b) => `${a}–${b}`;
const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`;
// The archive dates an old game with its year alone, as 1 January.
const date = day => day.endsWith('-01-01') ? day.slice(0, 4)
  : new Date(day + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });

const ahead = ([a, b], row) => row.a === row.b ? null : row.a > row.b ? a : b;
const best = row => row.a > row.b ? score(row) : score(row, row.b, row.a);

// "Magnus Carlsen leads Hikaru Nakamura 238–176 after 414 games, and 30–17 in
// classical chess."
function standing(pair, { total, classical }) {
  const [a, b] = pair;
  const leader = ahead(pair, total);
  const other = leader === a ? b : a;
  const first = leader ? `${leader.name} leads ${other.name} ${best(total)}`
    : `${a.name} and ${b.name} are level at ${score(total)}`;
  const classic = ahead(pair, classical);
  const second = !classical.games || classical.games === total.games ? ''
    : !classic ? `. In classical chess they are level at ${score(classical)}`
    : classic === leader ? `, and ${best(classical)} in classical chess`
    : `. In classical chess ${classic.short} leads ${best(classical)}`;
  return `${first} after ${plural(total.games, 'game')}${second}.`;
}

const profile = player => `<a href="player/${player.page}/${player.fide}">${escape(player.name)}</a>`;
const link = ([slug, [a, b]]) => `<li><a href="head-to-head/${slug}">${escape(a.name)} vs ${escape(b.name)}</a></li>`;
const crumbs = (...steps) => ({ '@type': 'BreadcrumbList', itemListElement: steps.map(([name, path], i) =>
  ({ '@type': 'ListItem', position: i + 1, name, item: SITE + path })) });

function matchupMarkup(page, games) {
  const [a, b] = page.pair;
  const rows = [['All games', games.total], ['Classical', games.classical], ['Rapid', games.rapid], ['Blitz', games.blitz],
    ['Over the board', games.board], ['Online', games.online]].filter(([, row]) => row.games);
  const table = '<div class="scroll"><table><tr><th>Games</th><th>Played</th>' +
    `<th>${escape(a.short)} won</th><th>Drawn</th><th>${escape(b.short)} won</th><th>${escape(a.short)}–${escape(b.short)}</th></tr>` +
    rows.map(([label, row]) => `<tr><th>${label}</th><td>${row.games}</td><td>${row.wins}</td><td>${row.draws}</td>` +
      `<td>${row.losses}</td><td>${score(row)}</td></tr>`).join('') + '</table></div>';
  const latest = '<div class="scroll"><table><tr><th>Date</th><th>White</th><th>Black</th><th>Result</th><th>Event</th><th>Time control</th></tr>' +
    games.latest.map(game => {
      const [white, black] = game.white ? [a, b] : [b, a];
      const result = game.outcome === 'draw' ? '½–½' : (game.outcome === 'win') === game.white ? '1–0' : '0–1';
      return `<tr><td>${date(game.day)}</td><td>${escape(white.name)}</td><td>${escape(black.name)}</td><td>${result}</td>` +
        `<td>${escape(game.event)}</td><td>${game.format[0].toUpperCase() + game.format.slice(1)}${game.online ? ', online' : ''}</td></tr>`;
    }).join('') + '</table></div>';
  const others = [...matchups].filter(([slug, pair]) =>
    page.path !== `${ROOT}/${slug}` && (pair.includes(a) || pair.includes(b))).slice(0, 24).map(link).join('');
  return appShell(ROOT, `${a.name} vs ${b.name}`, `<article><h1>${escape(a.name)} vs ${escape(b.name)}: head-to-head record</h1>` +
    `<p>${escape(standing(page.pair, games))} ` +
    `${escape(a.short)} won ${plural(games.total.wins, 'game')}, ${escape(b.short)} won ${games.total.losses}, and ${games.total.draws} ${games.total.draws === 1 ? 'was' : 'were'} drawn.</p>` +
    `<h2>Score by time control</h2>${table}` +
    (games.chess960.games ? `<p>${plural(games.chess960.games, 'Chess960 game')} between them ${games.chess960.games === 1 ? 'is' : 'are'} not counted here: ${score(games.chess960)}.</p>` : '') +
    `<h2>Latest games</h2>${latest}` +
    `<h2>The players</h2><p>${profile(a)}</p><p>${profile(b)}</p>` +
    (others ? `<h2>More matchups</h2><ul>${others}</ul>` : '') +
    `<p><a href="head-to-head">Compare any two players</a></p></article>`);
}

function hubMarkup(page) {
  return appShell(ROOT, 'Head to Head', '<article><h1>Chess head to head</h1>' +
    '<p>See who is ahead between two chess players. Pick both, and read their score in classical, rapid and blitz, with White and with Black, online and over the board.</p>' +
    '<p>The famous matchups below are free to read. ChessEver Premium shows the score of any other two players and every game behind it.</p>' +
    `<h2>Famous matchups</h2><ul>${[...matchups].map(link).join('')}</ul></article>`);
}

export async function loadHeadToHeadDocument(env, page, ctx, metadataOnly) {
  if (!page.pair) {
    return { head: fallbackHead(page), markup: metadataOnly ? '' : hubMarkup(page), schema: [
      { '@type': 'CollectionPage', name: page.title, description: page.description, url: page.canonical,
        mainEntity: { '@type': 'ItemList', itemListElement: [...matchups].map(([slug, [a, b]], i) =>
          ({ '@type': 'ListItem', position: i + 1, name: `${a.name} vs ${b.name}`, url: `${SITE}${ROOT}/${slug}` })) } },
      crumbs(['ChessEver', '/'], ['Head to Head', ROOT])] };
  }
  const [a, b] = page.pair;
  const schema = description => [
    { '@type': 'WebPage', name: page.title, description, url: page.canonical,
      about: page.pair.map(player => ({ '@type': 'Person', name: player.name, url: `${SITE}/player/${player.page}/${player.fide}` })) },
    crumbs(['ChessEver', '/'], ['Head to Head', ROOT], [`${a.name} vs ${b.name}`, page.path])];
  // A browser never waits for the score: the app reads its own.
  if (metadataOnly) return { head: fallbackHead(page), markup: '', schema: schema(page.description) };
  let games;
  try {
    games = await cachedScore(env, page, ctx);
  } catch {
    // Ask the crawler back later rather than offer a page without its score.
    return { status: 503, markup: '' };
  }
  const description = `${standing(page.pair, games)} See their score in rapid and blitz, and their latest games.`;
  return { head: fallbackHead({ ...page, description }), markup: matchupMarkup(page, games), schema: schema(description) };
}
