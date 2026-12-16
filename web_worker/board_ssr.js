import { boundedJson, escape } from './app_shell.js';

// Public first paint only. Flutter owns moves, analysis, and access checks.
export function board(fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR') {
  if (typeof fen !== 'string' || fen.length > 200) return '';
  const ranks = fen.split(' ')[0].split('/');
  if (ranks.length !== 8) return '';
  let squares = '';
  for (const rank of ranks) {
    if (!/^[1-8pbnrqkPBNRQK]{1,8}$/.test(rank)) return '';
    const cells = rank.replace(/[1-8]/g, n => ' '.repeat(Number(n)));
    if (cells.length !== 8) return '';
    for (const piece of cells) {
      const color = piece === piece.toUpperCase() ? 'w' : 'b';
      squares += piece === ' ' ? '<i></i>' : `<i class="${color}${piece.toUpperCase()}"></i>`;
    }
  }
  return `<div class="chessboard" role="img" aria-label="Chess position">${squares}</div>`;
}

// The website lobby may also return finished games. Only publish positions
// in its explicitly live set, for the selected tour and matching round.
export async function liveBoards(site, data, event) {
  const query = event.endpoint.searchParams;
  const tour = data.tours?.find(item => item.id === data.tour);
  const valid = /^[a-z0-9_-]{1,160}$/i;
  const gameIdValid = /^[a-z0-9_.:-]{1,160}$/i;
  if (!tour || data.card.state !== 'live' || event.combined || query.has('tab') ||
      !valid.test(tour.id) || !valid.test(tour.slug) || !tour.slug || !tour.id) return '';
  try {
    const endpoint = new URL('/api/broadcast/directory-boards', event.endpoint);
    endpoint.searchParams.set('id', tour.id);
    endpoint.searchParams.set('slug', tour.slug);
    const response = await site.fetch(new Request(endpoint, {
      headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(1200), redirect: 'manual',
    }));
    if (!response.ok || !response.headers.get('Content-Type')?.startsWith('application/json')) {
      await response.body?.cancel();
      return '';
    }
    const lobby = await boundedJson(response, 2_000_000);
    const round = data.rounds.find(item => item.id === lobby.roundId);
    if (!round || (query.has('round') && ![round.id, round.slug].includes(query.get('round')))) return '';
    const ids = new Set(lobby.liveGameIds);
    const cards = [];
    for (const game of lobby.games) {
      if (game.status !== '*' || !ids.has(game.id) || !gameIdValid.test(game.id) ||
          game.tour_id !== tour.id || game.round_id !== round.id || !game.fen) continue;
      const position = board(game.fen);
      if (!position) continue;
      cards.push(`<a class="panel" href="games/${encodeURIComponent(game.id)}">${escape(game.player_black || 'Black')}` +
        `${position}${escape(game.player_white || 'White')}</a>`);
      if (cards.length === 12) break;
    }
    return cards.length ? `<h2>${escape(round.title)}</h2><div class="boards">${cards.join('')}</div>` : '';
  } catch {
    return '';
  }
}
