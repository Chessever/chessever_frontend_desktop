import { moveText } from './format.mjs';

// The source collection sometimes uses an ordinal and an internal match
// code (e.g. "32th-KK2"). Players, year and round identify the game.
export function modelEvent(event) {
  return event
    .replace(/^World Championship \d+(?:th|rd|nd|st)(?:-KK\d+)?$/, 'World Championship')
    .replace(
      /^CCT[_-]Event(\d+)[_-]Div(\d+)[_-]KO$/i,
      'Champions Chess Tour · Event $1 · Division $2 knockout',
    )
    .replace(/^Olymp (\d{4}) Open$/, 'Chess Olympiad $1 · Open')
    .replace(/\s*\|\s*(Game \d+(?:\.\d+)?|Tiebreak)\s*:.*$/, ' · $1')
    .replace(/\s*\|\s*/g, ' · ')
    .replace(/_+/g, ' ');
}

// These are playable opening excerpts. A decisive result on the last move
// would imply that the game ended at the excerpt boundary.
export function modelPgn(game, opening) {
  const clean = (value) =>
    String(value || '?')
      .replace(/[\\\r\n"]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
  const tag = (k, v) => `[${k} "${clean(v)}"]`;
  const fields = {
    Event: modelEvent(game.event),
    Site: game.site,
    Date: game.date || game.year + '.??.??',
    Round: game.round,
    White: game.white,
    Black: game.black,
    Result: '*',
    Opening: opening,
    OriginalResult: game.result,
    Annotator: 'ChessEver Openings',
  };
  const headers = Object.entries(fields)
    .map(([name, value]) => tag(name, value))
    .join('\n');
  const comment = game.why.replace(/[{}\r\n]/g, ' ').trim();
  return headers + '\n\n' + moveText(game.s) + ' {Opening excerpt. ' + comment + '} *\n';
}

// Official broadcast score sheets are separate from the historical excerpts.
// The source travels with the score sheet on screen and in every export.
export const broadcastUrl = (g) =>
  'https://lichess.org/' + (g.online ? '' : 'broadcast/') + g.source;
export const scoreText = (result) => result.replaceAll('1/2', '½').replace('-', '–');
// The colors follow the order in Board.draw. Preserve squares and arrows
// separately so standard PGN viewers can display the teaching diagrams.
export function diagramComment(marks = '') {
  const items = marks
    .split(' ')
    .filter(Boolean)
    .map((value, i) => 'GBYR'[i % 4] + value);
  return [
    ['cal', 5],
    ['csl', 3],
  ]
    .map(([tag, size]) => {
      const values = items.filter((s) => s.length === size);
      return values.length ? '[%' + tag + ' ' + values.join(',') + ']' : '';
    })
    .filter(Boolean)
    .join(' ');
}
export function fullPgn(g, opening) {
  const tags = {
    Event: g.e,
    Site: broadcastUrl(g),
    Date: g.d,
    Round: g.round,
    White: g.w[0],
    Black: g.b[0],
    Result: g.res,
    WhiteElo: g.w[2],
    BlackElo: g.b[2],
    WhiteFideId: g.w[1],
    BlackFideId: g.b[1],
    Opening: opening,
    Annotator: 'ChessEver Openings',
    Source:
      (g.online ? 'Lichess rated standard games · CC0 · ' : 'Lichess official broadcasts · ') +
      g.month,
    License: 'CC BY-SA 4.0 https://creativecommons.org/licenses/by-sa/4.0/',
    Modifications: 'Selected and normalized. Opening reference and study notes added.',
  };
  if (g.online) {
    delete tags.WhiteFideId;
    delete tags.BlackFideId;
    tags.RatingSystem = 'Lichess Glicko-2';
  }
  const headers = Object.entries(tags)
    .map(([k, v]) => `[${k} "${String(v || '?').replace(/[\r\n"\\]/g, ' ')}"]`)
    .join('\n');
  const san = g.s.split(' ');
  const body = san
    .map((s, i) => {
      const note = g.points.find((pt) => pt[0] === i + 1);
      const follow = g.points.find((pt) => pt[4]?.[0] === i + 1)?.[4];
      const text = note
        ? [diagramComment(note[3]), note[1] + '.', note[2]].filter(Boolean).join(' ')
        : follow
          ? diagramComment(follow[2]) + ' ' + follow[1] + '.'
          : i + 1 === g.from
            ? 'Opening position.'
            : '';
      return (
        (i % 2 === 0 ? Math.floor(i / 2) + 1 + '.' : '') +
        s +
        (text ? ' {' + text.replace(/[\r\n{}]/g, ' ') + '}' : '')
      );
    })
    .join(' ');
  return headers + '\n\n' + body + ' ' + g.res + '\n';
}
