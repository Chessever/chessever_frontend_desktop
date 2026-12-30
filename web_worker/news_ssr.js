import { board, broadcastRows, notation } from './board_ssr.js';
import { boundedJson, escape } from './app_shell.js';

const SITE = 'https://chessever.com';
export const NEWS_STORY = /^\/news\/(partners\/rookreview\/)?([1-9]\d{0,15})(?:\/[^/]+)?$/;
const eventRoot = path => typeof path === 'string' && path !== '/events/chesscom' &&
  /^\/events\/[\w~-]{1,200}$/.test(path);

// The reader's tournament links are keyed by first-party article ID only.
// A failed lookup must never hide a published story.
export async function newsEvents(site, path) {
  const match = NEWS_STORY.exec(path);
  if (!match || match[1]) return [];
  const response = await site.fetch(new Request(SITE + '/api/news/' + match[2] + '/events', {
    headers: { Accept: 'application/json' }, redirect: 'manual', signal: AbortSignal.timeout(2000),
  }));
  if (!response.ok || !response.headers.get('Content-Type')?.startsWith('application/json')) {
    await response.body?.cancel();
    return [];
  }
  const data = await boundedJson(response, 64000);
  return Array.isArray(data?.events) ? data.events : [];
}

const list = value => value == null ? [] : Array.isArray(value) ? value : [value];

export function completeNewsArticle(content, events) {
  const { schema, links, seo } = content;
  const fields = seo.news;
  const article = schema.find(node => list(node['@type']).includes('NewsArticle')) ??
    schema.find(node => list(node['@type']).some(type => ['Article', 'BlogPosting'].includes(type)));
  const story = article ?? {};
  story['@type'] = 'NewsArticle';
  for (const [key, value] of Object.entries(fields)) {
    if (value && !story[key]) story[key] = value;
  }
  if (!article) schema.push(story);
  content.heading ||= typeof story.headline === 'string' ? story.headline : fields.headline;

  const topics = [...list(story.about)];
  const names = new Set(topics.map(topic => topic?.name ?? topic));
  const urls = new Set(topics.map(topic => topic?.url ?? topic?.['@id']));
  for (const row of events) {
    if (!eventRoot(row?.href) || typeof row.title !== 'string' || !row.title.trim()) continue;
    links.set(row.href, row.title.trim().slice(0, 300));
  }
  for (const [path, name] of links) {
    if (!eventRoot(path) || !name || urls.has(SITE + path) || names.has(name)) continue;
    // A link alone doesn't establish the dates and venue of a SportsEvent.
    topics.push({ '@type': 'Thing', name, url: SITE + path });
    names.add(name);
  }
  const headings = content.blocks.filter(([tag]) => /^h[2-4]$/.test(tag)).map(([, text]) => text);
  const labels = [content.heading, ...headings].join('\n');
  for (const match of labels.matchAll(/\b(round|day)\s+(\d{1,2})\b/gi)) {
    const name = (/^round$/i.test(match[1]) ? 'Round ' : 'Day ') + match[2];
    if (!names.has(name)) topics.push({ '@type': 'Thing', name });
    names.add(name);
  }
  if (topics.length) story.about = topics;
}

// One anonymous read per story. The stored FEN is the game's latest
// position, which may differ from the move or variation linked in the text.
export async function newsBoards(env, moveLinks) {
  const rows = await broadcastRows(env, 'games', {
    select: 'id,player_white,player_black,fen,pgn',
    id: 'in.(' + [...moveLinks.keys()].join(',') + ')',
  }, 2000, 512000);
  const figures = new Map();
  for (const [id, index] of moveLinks) {
    const game = rows.find(row => row?.id === id);
    if (typeof game?.pgn !== 'string') continue;
    // Broadcast PGNs include numeric annotation glyphs such as $247.
    // Keep familiar move assessments and omit engine-specific codes.
    const marks = ['', '!', '?', '!!', '??', '!?', '?!'];
    const moves = notation(game.pgn).replace(/ ?\$(\d+)/g, (_, n) => marks[Number(n)] ?? '').trim();
    if (!moves) continue;
    const position = board(game.fen ?? '');
    const players = escape(game.player_white || 'White') + ' vs ' + escape(game.player_black || 'Black');
    const figure = '<figure class="news-game">' + position +
      `<figcaption><a href="games/${id}">${players}</a>` +
      (position ? ' · Latest position' : '') +
      `<p><strong>Notation</strong> ${escape(moves)}</p></figcaption></figure>`;
    figures.set(index, (figures.get(index) || '') + figure);
  }
  return figures;
}
