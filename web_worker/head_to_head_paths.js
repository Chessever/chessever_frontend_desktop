// Every address of Head to Head and of its famous matchups.
import list from './head_to_head.json' with { type: 'json' };

export const ROOT = '/head-to-head';

const players = new Map(list.players.map(player => [player.slug, player]));
export const matchups = new Map(list.matchups.map(([a, b]) => [`${a}-vs-${b}`, [players.get(a), players.get(b)]]));
const reversed = new Map(list.matchups.map(([a, b]) => [`${b}-vs-${a}`, `${a}-vs-${b}`]));

export const headToHeadPaths = () => [ROOT, ...[...matchups.keys()].map(slug => `${ROOT}/${slug}`)];

// The one address of a page that has several: the phone's, the old ones, and
// a matchup with its players the other way round. Null for any other path.
export function headToHeadPath(path) {
  const inner = path.replace(/^\/app(?=\/)/, '').replace(/^\/versus(?=\/|$)/, ROOT);
  if (inner === ROOT || inner === ROOT + '/players' || inner === ROOT + '/countries') return ROOT;
  if (!inner.startsWith(ROOT + '/')) return null;
  const slug = inner.slice(ROOT.length + 1).toLowerCase();
  const known = matchups.has(slug) ? slug : reversed.get(slug);
  return known ? `${ROOT}/${known}` : null;
}
