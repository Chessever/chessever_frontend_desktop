export const playerProfilePath = /^\/player\/(?:[a-z\d][a-z\d-]*\/)?(?:[1-9]\d{0,15}(?:-reused)?|memorial-[a-f0-9]{16}|[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12})(?:\/(?:overview|about|games|events|news))?$/i;

// Keep in sync with player_games_location.dart. Load-more and local
// table ordering don't identify separate player Games documents.
export function playerGamesQuery(query) {
  const result = new URLSearchParams();
  for (const [key, values] of [
    ['time', ['classical', 'rapid', 'blitz']],
    ['result', ['win', 'draw', 'loss']],
    ['color', ['white', 'black']],
  ]) {
    const value = query.getAll(key).at(-1)?.toLowerCase();
    if (values.includes(value)) result.set(key, value);
  }
  const eco = query.getAll('eco').at(-1)?.toUpperCase();
  if (/^[A-E][0-9]{2}$/.test(eco)) result.set('eco', eco);
  return result.toString();
}
