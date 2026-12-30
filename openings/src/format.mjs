export const assets = '/opening-assets/';
// The optional file export replaces assets with local object URLs. The web
// build folds these branches away and uses the normal request paths.
export const fileMode = typeof __BOOK_FILE__ !== 'undefined' && __BOOK_FILE__;
export const resource = (path) => (fileMode ? window.localBook.asset(path) : assets + path);
export const host = 'https://chessever.com';
export const initial = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -';
export const escape = (v = '') =>
  String(v ?? '').replace(
    /[&<>"']/g,
    (c) =>
      ({
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#39;',
      })[c],
  );
export const words = (s) => (s?.trim() ? s.trim().split(/\s+/) : []);
export const positionKey = (fen) => fen.split(' ').slice(0, 4).join(' ');
export const icon = (name, size = 18, cls = '') =>
  `<svg width="${size}" height="${size}" viewBox="0 0 24 24" class="icon ${cls}" aria-hidden="true" focusable="false"><use href="${fileMode ? '#local-icon-' : assets + 'icons.svg#'}${name}"/></svg>`;
export const tip = (label) => `aria-label="${escape(label)}" title="${escape(label)}"`;
export const ib = (name, title, attrs = '', size = 18) =>
  `<button class="icon-button" type="button" ${attrs} ${tip(title)}>${icon(name, size)}</button>`;
// Flags sit in one picture (static/flags.webp), 16 to a row, in this order.
const federations = (
  'AFG ALB ALG AND ANG ANT ARG ARM ARU AUS AUT AZE BAH BAN BAR BDI BEL BER BHU BIH BIZ BLR ' +
  'BOL BOT BRA BRN BRU BUL BUR CAF CAM CAN CAY CHA CHI CHN CIV CMR COD COL COM CPV CRC CRO ' +
  'CUB CUR CYP CZE DEN DJI DMA DOM ECU EGY ENG ERI ESA ESP EST ETH FAI FIJ FIN FRA GAB GAM ' +
  'GCI GEO GEQ GER GHA GRE GRN GUA GUM GUY HAI HKG HON HUN INA IND IOM IRI IRL IRQ ISL ISR ' +
  'ISV ITA IVB JAM JCI JOR JPN KAZ KEN KGZ KOR KOS KSA KUW LAO LAT LBA LBN LBR LCA LES LIE ' +
  'LTU LUX MAC MAD MAR MAS MAW MDA MDV MEX MGL MKD MLI MLT MNC MNE MOZ MRI MTN MYA NAM NCA ' +
  'NED NEP NGR NIG NOR NRU NZL OMA PAK PAN PAR PER PHI PLE PLW PNG POL POR PUR QAT ROU RSA ' +
  'RUS RWA SCO SEN SEY SGP SKN SLE SLO SMR SOL SOM SRB SRI SSD STP SUD SUI SUR SVK SWE SWZ ' +
  'SYR TAN THA TJK TKM TLS TOG TPE TTO TUN TUR UAE UGA UKR URU USA UZB VAN VEN VIE VIN WLS ' +
  'YEM ZAM ZIM FID'
).split(' ');
export function flag(fed) {
  const n = federations.indexOf(fed);
  if (n < 0) return '<i class="flag" aria-hidden="true"></i>';
  const x = ((n % 16) / 15) * 100,
    y = (Math.floor(n / 16) / 12) * 100;
  return `<i class="flag on" title="${fed}" style="background-position:${+x.toFixed(3)}% ${+y.toFixed(3)}%"></i>`;
}
export const uciArray = (u) => (typeof u === 'string' ? words(u) : u);
export const fmtInt = (n) => Intl.NumberFormat('en-US').format(n);
export const compact = (n) =>
  n < 10000
    ? fmtInt(n)
    : n < 1e6
      ? (n / 1e3).toFixed(1).replace(/\.0$/, '') + 'k'
      : (n / 1e6).toFixed(2).replace(/0?0$/, '').replace(/\.$/, '') + 'M';
export const num = (ply) => `${Math.floor(ply / 2) + 1}${ply % 2 ? '...' : '.'}`;
export const moveText = (s, offset = 0) =>
  uciArray(s)
    .map((m, i) => (i === 0 || (offset + i) % 2 === 0 ? num(i + offset) : '') + m)
    .join(' ');
export const indexPath = '/openings';
export const guidePath = (id) => (id ? indexPath + '/' + id : indexPath);
export const refPath = (e) => {
  if (!e) return indexPath;
  if (e.covered) return guidePath(e.covered);
  if (e.article) return guidePath(e.id);
  return guidePath(e.guide || 'explore') + '#ref=' + e.id;
};
export const positionTitle = (item, line) =>
  item.id === 'kings-pawn-game' && line.u === 'e2e4' ? 'King’s Pawn Opening (1.e4)' : item.title;
export const shortTitle = (title) => title.split(': ').slice(-1)[0];
// "Baltic Defense: 1.d4 d5 2.c4 Bf5" goes by its name, not by its moves.
export const headline = (title) => {
  const short = shortTitle(title);
  return /^\d+\.[^(]*$/.test(short) ? title.split(': ')[0] : short;
};
export function searchFold(input) {
  return String(input)
    .normalize('NFD')
    .replace(/\p{M}+/gu, '')
    .toLowerCase()
    .replaceAll('ø', 'o')
    .replaceAll('ł', 'l')
    .replaceAll('đ', 'd')
    .replaceAll('ß', 'ss')
    .replaceAll('defence', 'defense')
    .replace(/[’'´`]/g, '')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}
export const moveKey = (s) =>
  s
    .replace(/(?:^|\s)\d+(?:\.(?:\.\.)?|(?=\s))/g, '')
    .replace(/[\s,.+#?!…]+/g, '')
    .replaceAll('0', 'o')
    .toLowerCase();
export const splitTitle = (t) => (t.includes(': ') ? t.split(': ').slice(1).join(': ') : t);
export const decodeBoard = (fen) =>
  fen
    .split(' ')[0]
    .replaceAll('/', '')
    .replace(/[1-8]/g, (n) => ' '.repeat(+n))
    .split('');
export const pieceName = (p) =>
  p === ' ' ? '' : (p === p.toLowerCase() ? 'b' : 'w') + p.toUpperCase();
export const art = (p) =>
  p
    ? `<img class="piece" draggable="false" alt="" src="${resource('pieces/' + p + '.webp')}">`
    : '';
export const sqAt = (i, flip = false) => {
  const k = flip ? 63 - i : i;
  return 'abcdefgh'[k % 8] + (8 - (k >> 3));
};
export const sqIndex = (s, flip = false) => {
  const k = 8 * (8 - Number(s[1])) + 'abcdefgh'.indexOf(s[0]);
  return flip ? 63 - k : k;
};
export function pieceAlt(p) {
  return !p
    ? 'empty'
    : (p[0] === 'w' ? 'white ' : 'black ') +
        { R: 'rook', N: 'knight', B: 'bishop', Q: 'queen', K: 'king', P: 'pawn' }[p[1]];
}
export function boardInner(fen, u, flip = false) {
  const list = decodeBoard(fen);
  const last = uciArray(u).at(-1) || '';
  return (flip ? list.reverse() : list)
    .map((p, i) => {
      const sq = sqAt(i, flip),
        sprite = pieceName(p);
      return `<button type="button" class="square ${((i % 8) + (i >> 3)) % 2 ? 'dark' : 'light'}${last.includes(sq) ? ' last' : ''}" data-sq="${sq}" data-piece="${sprite}" tabindex="${i === 0 ? '0' : '-1'}" aria-label="${sq}, ${pieceAlt(sprite)}">${i % 8 === 7 ? `<span class="rank">${sq[1]}</span>` : ''}${i >= 56 ? `<span class="file">${sq[0]}</span>` : ''}${art(sprite)}</button>`;
    })
    .join('');
}
export const point = (sq, flip) => {
  const i = sqIndex(sq, flip);
  return [50 + (i % 8) * 100, 50 + Math.floor(i / 8) * 100];
};
// The colors someone can draw with on ChessEver's board
// (lib/desktop/state/board_annotations.dart), and the engine's first arrow there.
export const inks = { G: '#15781b', R: '#b72217', B: '#0044cc', Y: '#e6a100' };
export const bestInk = '#98b39a';
// White's arrows and Black's.
export const sideInks = { w: inks.Y, b: inks.B };
export function marker(value, flip, color = inks.G, opacity = 0.8) {
  if (!/^([a-h][1-8]){1,2}$/.test(value)) return '';
  const [x, y] = point(value.slice(0, 2), flip);
  if (value.length === 2 || value.slice(2) === value.slice(0, 2))
    return `<circle cx="${x}" cy="${y}" r="44" fill="${color}" fill-opacity=".1" stroke="${color}" stroke-width="6" stroke-opacity="${opacity}"/>`;
  const [a, b] = point(value.slice(2), flip);
  const angle = (Math.atan2(b - y, a - x) * 180) / Math.PI;
  const d = Math.hypot(b - y, a - x) - 13;
  return `<g transform="translate(${x} ${y}) rotate(${angle})"><path d="M 36 -6 H ${d - 32} V -20 L ${d} 0 L ${d - 32} 20 V 6 H 36 A 6 6 0 0 1 36 -6Z" fill="${color}" fill-opacity="${opacity}"/></g>`;
}
export function miniBoard(fen, u, cls = '') {
  const last = (typeof u === 'string' ? u.split(' ') : u).at(-1) || '';
  const cells = decodeBoard(fen)
    .map((p, i) => {
      const hi = last.includes(sqAt(i));
      if (p === ' ' && !hi) return '';
      return `<span class="mb-piece${hi ? ' recent' : ''}" style="--x:${i % 8};--y:${i >> 3}">${art(pieceName(p))}</span>`;
    })
    .join('');
  return `<span class="mini-board ${cls}" aria-hidden="true">${cells}</span>`;
}
// ChessEver's symbols for a move, given by src/verdict.mjs. The files are the
// ones of the app (assets/svgs).
export const verdictNames = {
  x: 'Brilliant',
  t: 'Top move',
  g: 'Great',
  i: 'Inaccuracy',
  m: 'Mistake',
  b: 'Blunder',
  w: 'Missed win',
};
export const verdictFiles = {
  x: 'brilliant',
  t: 'best',
  g: 'good',
  i: 'inaccuracy',
  m: 'mistake',
  b: 'blunder',
  w: 'missed-win',
};
export const verdictIcon = (code, cls = 'mark') =>
  code
    ? `<img class="${cls}" src="${resource('marks/' + verdictFiles[code] + '.svg')}" alt="${verdictNames[code]}" title="${verdictNames[code]}" draggable="false">`
    : '';
export function notation(san, ply, code = () => '') {
  const a = uciArray(san);
  let out = '';
  for (let i = 0; i < a.length; i += 2) {
    out += `<span class="pair"><span>${1 + i / 2}.</span>`;
    for (let j = i; j < Math.min(i + 2, a.length); j++) {
      out += `<button type="button" data-ply="${j + 1}" ${j + 1 === ply ? 'aria-current="step"' : ''} aria-label="${num(j) + escape(a[j]) + (code(j + 1) ? ', ' + verdictNames[code(j + 1)] : '')}">${escape(a[j])}${verdictIcon(code(j + 1))}</button>`;
    }
    out += '</span>';
  }
  return out || '<span class="initial-caption">Starting position</span>';
}
export function percentages(r) {
  const values = [r.w, r.d, r.b].map((x) => (100 * x) / (r.w + r.d + r.b));
  const percents = values.map(Math.floor);
  const rank = values.map((x, i) => [i, x - percents[i]]).sort((a, b) => b[1] - a[1]);
  const leftovers = 100 - percents.reduce((a, b) => a + b, 0);
  for (let i = 0; i < leftovers; i++) percents[rank[i][0]]++;
  return percents;
}
export function results(row, sign = '%') {
  const values = percentages(row);
  const title = `White ${fmtInt(row.w)} (${values[0]}%) · Draw ${fmtInt(row.d)} (${values[1]}%) · Black ${fmtInt(row.b)} (${values[2]}%)`;
  return `<span class="wdl" role="img" data-white="${values[0]}" data-black="${values[2]}" ${tip(title)}>${values.map((v, i) => `<span class="r${i} ${v < 18 ? 'thin' : ''}" style="width:${v}%">${v >= 12 ? v + sign : ''}</span>`).join('')}</span>`;
}
export const humanDate = (d) =>
  d
    ? new Date(d + 'T00:00:00Z').toLocaleString('en-US', {
        month: 'short',
        year: 'numeric',
        timeZone: 'UTC',
      })
    : '—';
export const longDate = (d) =>
  d
    ? new Date(d + 'T00:00:00Z').toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        year: 'numeric',
        timeZone: 'UTC',
      })
    : '—';
// "Ruy Lopez: Morphy Defense, Open Variation" is "Open Variation" to
// someone who is already looking at the Ruy Lopez. A title that ends in bare
// moves goes by the name before them, or by the one in brackets.
const bareMove = /^(?:with |\.\.|\d+\.|(?:[KQRBN][a-h]?[1-8]?x?|[a-h]x)?[a-h][1-8]\b|O-O|main line)/i;
export function lastName(title) {
  const family = title.split(': ')[0],
    short = shortTitle(title);
  if (/^\d+\./.test(short)) return short.match(/\(([^\d)][^)]*)\)$/)?.[1] || family;
  const parts = short.split(', ');
  while (parts.length && (bareMove.test(parts.at(-1)) || /^(?:(?:Normal|Standard|Traditional)\b.*|Early Deviations|Modern Variations)$/.test(parts.at(-1))))
    parts.pop();
  // "Sicilian Defense: Open" is the Open Sicilian.
  if (/^(?:Open|Closed|Classical)$/.test(parts.at(-1)))
    return parts.length > 1
      ? parts.at(-2)
      : parts[0] + ' ' + family.replace(/ (?:Defense|Opening|Game)$/, '');
  // The moves in brackets are on the board already.
  return (parts.at(-1) || family).replace(/ \((?=.*(?:\d|\.\.|Main))[^)]*\)$/, '');
}
// One row per reply: the move, its name, how often it was played and how it
// scored. A reply from the book alone has no numbers.
export function rowsHtml(rows, ply, names = {}) {
  return rows
    .map((r) => {
      const name = names[r.u] || '';
      const known = r.n
        ? `, ${fmtInt(r.n)} games, ${percentages(r).join('%, ')}% white, draw, black`
        : '';
      return `<button type="button" class="reply${r.n ? '' : ' bare'}" data-move="${r.u}" aria-label="Play ${num(ply)}${escape(r.s)}${name ? ', ' + escape(name) : ''}${known}">
      <b>${escape(r.s)}</b><span class="reply-name">${escape(name)}</span>${
        r.n
          ? `<span class="reply-count" title="Last played ${longDate(r.last)}">${compact(r.n)}</span>${results(r, '')}`
          : icon('chevron-right', 17)
      }</button>`;
    })
    .join('');
}
