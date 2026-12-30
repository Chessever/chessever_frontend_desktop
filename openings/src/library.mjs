import {
  icon,
  escape as h,
  miniBoard,
  refPath,
  guidePath,
  moveText,
  words,
  shortTitle,
  lastName,
  positionTitle,
  moveKey,
  searchFold,
  tip,
  fmtInt,
  marker,
  sideInks,
} from './format.mjs';

export const featured = [
  'sicilian-defense/najdorf-variation',
  'ruy-lopez',
  'queens-gambit',
  'italian-game',
  'sicilian-defense',
  'caro-kann-defense',
  'french-defense',
  'kings-indian-defense',
  'london-system',
  'english-opening',
  'sicilian-defense/dragon-variation',
  'scotch-game',
  'kings-gambit',
  'nimzo-indian-defense',
  'slav-defense',
  'grunfeld-defense',
  'vienna-game',
  'catalan-opening',
  'dutch-defense',
  'scandinavian-defense',
  'queens-gambit-declined',
  'pirc-defense',
  'queens-gambit-accepted',
  'alekhine-defense',
];
// The sections of "All openings", the best known first. An opening belongs to
// the section of its root; tools/audit.mjs checks that none is left over.
export const families = [
  ['Sicilian Defense', 'sicilian-defense'],
  ['Ruy Lopez', 'ruy-lopez'],
  [
    "Queen's Gambit",
    'queens-gambit queens-gambit-declined queens-gambit-accepted tarrasch-defense',
  ],
  ['French Defense', 'french-defense'],
  ['Caro-Kann Defense', 'caro-kann-defense'],
  ['Italian Game', 'italian-game'],
  ["King's Indian Defense", 'kings-indian-defense'],
  ['English Opening', 'english-opening'],
  ['Nimzo-Indian Defense', 'nimzo-indian-defense'],
  ['Slav and Semi-Slav', 'slav-defense semi-slav-defense'],
  [
    "London and Queen's Pawn",
    'queens-pawn-game london-system trompowsky-attack torre-attack colle-system rubinstein-opening ' +
      'yusupov-rubinstein-system rapport-jobava-system richter-veresov-attack blackmar-diemer-gambit',
  ],
  ['Gr\u00fcnfeld Defense', 'grunfeld-defense neo-grunfeld-defense'],
  ["Queen's Indian and Bogo-Indian", 'queens-indian-defense bogo-indian-defense'],
  ['Scotch Game', 'scotch-game'],
  ["King's Gambit", 'kings-gambit kings-gambit-accepted kings-gambit-declined'],
  ['Pirc and Modern', 'pirc-defense modern-defense czech-defense lion-defense hippopotamus-defense rat-defense'],
  [
    'Benoni and Benko',
    'benoni-defense benko-gambit benko-gambit-accepted benko-gambit-declined blumenfeld-countergambit',
  ],
  ['Scandinavian Defense', 'scandinavian-defense'],
  ["Petrov's Defense", 'petrovs-defense'],
  ['Four Knights and Three Knights', 'four-knights-game three-knights-opening'],
  ['Dutch Defense', 'dutch-defense'],
  ["Alekhine's Defense", 'alekhine-defense'],
  ['Catalan Opening', 'catalan-opening'],
  ["Vienna and Bishop's Opening", 'vienna-game bishops-opening'],
  ['Philidor Defense', 'philidor-defense'],
  [
    'R\u00e9ti and other first moves',
    'zukertort-opening reti-opening kings-indian-attack nimzo-larsen-attack bird-opening hungarian-opening ' +
      'polish-opening van-geet-opening vant-kruijs-opening grob-opening anderssens-opening mieses-opening ' +
      'saragossa-opening barnes-opening kadas-opening clemenz-opening ware-opening amar-opening sodium-attack',
  ],
  [
    'Other 1.e4 openings',
    'kings-pawn-game center-game danish-gambit ponziani-opening elephant-gambit latvian-gambit bongcloud-attack ' +
      'nimzowitsch-defense owen-defense st-george-defense borg-defense',
  ],
  [
    'Other 1.d4 openings',
    'indian-defense old-indian-defense english-defense englund-gambit mexican-defense kangaroo-defense ' +
      'mikenas-defense polish-defense wade-defense',
  ],
];
const familyOf = new Map(families.flatMap(([name, roots]) => roots.split(' ').map((r) => [r, name])));
// The guides by section: the opening itself first, then its best known lines.
export function openingGroups(list) {
  const groups = new Map(families.map(([name]) => [name, []]));
  for (const o of list) groups.get(familyOf.get(o.id.split('/')[0]))?.push(o);
  const deep = (o) => (o.id.includes('/') ? 1 : 0);
  return [...groups]
    .filter(([, all]) => all.length)
    .map(([name, all]) => [
      name,
      all.sort((a, b) => deep(a) - deep(b) || (b.pop || 0) - (a.pop || 0)),
    ]);
}
export function openingSections(groups, most, mode = '') {
  return groups
    .map(([name, all]) => [name, all, sectionNames(all)])
    .map(
      ([name, all, names]) => `<section><h2>${h(name)} <small>${all.length}</small></h2>
      <div class="cards">${all
        .slice(0, most)
        .map((o, i) => catalogCard(o, mode, names[i]))
        .join('')}</div>${
        all.length > most
          ? `<button type="button" class="text-link" data-family="${h(name)}">All ${all.length} guides ${icon('arrow-right', 15)}</button>`
          : ''
      }</section>`,
    )
    .join('');
}
export const levels = ['Beginner', 'Club', 'Advanced'];
export const styles = ['Attacking', 'Solid', 'Positional', 'Gambit'];
export function tags(o, a) {
  const style = [];
  if (
    /tactic|(?<!counter)attack|sharp|combina|aggress|danger|forc|trap|violent|explosive|wild|ambitious|active play|dynamic|romantic/i.test(
      a.character,
    )
  )
    style.push('Attacking');
  if (
    /solid|resilien|compact|safe|stable|sound|reliable|sturdy|quiet|endgame|patient|defensive/i.test(
      a.character,
    )
  )
    style.push('Solid');
  if (
    /strateg|position|structur|maneuver|manoeuv|slow|quiet|control|endgame|technical|long.term|pressure|space|closed|patient/i.test(
      a.character,
    )
  )
    style.push('Positional');
  if (/gambit/i.test(o.title + ' ' + a.character)) style.push('Gambit');
  const level =
    /^all levels|beginner|new player|learner|any level|every level/i.test(a.level) &&
    !/not.*beginner/i.test(a.level)
      ? 0
      : /advanced|expert|master|strong|experienced|ambitious|higher|specialist/i.test(a.level)
        ? 2
        : 1;
  return { level, style };
}
// Totals for a position with saved results, for the tiles on the library page.
export function totals(snapshot) {
  const sum = { w: 0, d: 0, b: 0, n: 0 };
  for (const row of snapshot?.rows || []) for (const k of Object.keys(sum)) sum[k] += row[k];
  return sum;
}
// The board shows the moment before the mistake.
export const trapLink = (t) => `/openings/${t.home}#traps=${t.id}`;
const winner = (t) =>
  `<i class="side ${t.win === 'w' ? 'white' : 'black'}"></i>${t.win === 'w' ? 'White' : 'Black'} wins`;
export function dailyTrap(t) {
  return `<a class="daily" href="${trapLink(t)}/play"><span class="daily-board">${miniBoard(t.k, t.u)}
    <svg class="arrows" viewBox="0 0 800 800" aria-hidden="true">${marker(t.slip, false, sideInks[t.win === 'w' ? 'b' : 'w'])}</svg></span>
    <span class="daily-text"><small>${h(t.opening)}</small><strong>${h(t.name)}</strong><span>${h(t.hook)}</span>
    <b>${icon('play', 17)} Watch the trap</b></span></a>`;
}
export function trapTile(t, name = t.opening) {
  return `<a class="trap-tile" href="${trapLink(t)}">${miniBoard(t.k, t.u)}<span><strong>${h(t.name)}</strong>
    <span class="trap-hook">${h(t.hook)}</span><small>${winner(t)}${name ? ' · ' + h(name) : ''}</small></span></a>`;
}
// All traps, by opening. The biggest groups first.
export function trapGroups(list) {
  const groups = new Map();
  for (const t of list) groups.set(t.group, [...(groups.get(t.group) || []), t]);
  return [...groups].sort((a, b) => b[1].length - a[1].length || a[0].localeCompare(b[0]));
}
export function trapGallery(list) {
  return trapGroups(list)
    .map(
      ([name, traps]) =>
        `<section><h2>${h(name)} <small>${traps.length}</small></h2><div class="trap-tiles">${traps.map((t) => trapTile(t, t.line)).join('')}</div></section>`,
    )
    .join('');
}
function cardName(o) {
  const title = shortTitle(o.title);
  const pre = o.title.includes(': ') ? o.title.split(': ')[0] : '';
  const moves = moveText(o.lines[0].s);
  // Lead with the name when the rest of the title is only moves. The second
  // name in brackets, "Ruy Lopez (Spanish Opening)", waits on the page itself.
  if (pre && /^\d/.test(title)) return [pre, title];
  return [title.replace(/ \([^)]*\)$/, ''), pre && title.length < 27 ? pre : moves];
}
// Inside its section a card needs no family name, unless two would be the same.
function sectionNames(all) {
  const names = all.map((o) => {
    const title = shortTitle(o.title);
    if (/^(Open|Closed|Classical)\b(?: \(|$)/.test(title)) return lastName(o.title);
    return title.match(/^\d.*\(([^\d)][^)]*)\)$/)?.[1] || (/^(\d|Main Line)/.test(title) ? o.title : cardName(o)[0]);
  });
  return names.map((name, i) => (names.indexOf(name) === names.lastIndexOf(name) ? name : all[i].title));
}
// The list beside the board on the page that starts from move one.
export const starterCard = (o) =>
  `<a class="starter" href="${refPath(o)}">${miniBoard(o.lines[0].k, o.lines[0].u)}<span><strong>${h(o.title.replace(/ \(.*\)$/, ''))}</strong><small>${h(moveText(o.lines[0].s))}</small></span></a>`;
export function catalogCard(o, mode = '', name = '') {
  let target = '',
    prefix = '';
  let detail = `<span class="card-detail">${h(o.count || 1)} ${o.count === 1 ? 'line' : 'lines'}</span>`;
  const action = (image, label) =>
    `<span class="card-detail learn-now">${icon(image, 14)} ${label}</span>`;
  if (mode === 'traps') {
    target = '#traps';
    prefix = 'Traps in ';
    detail = action('play', o.traps + (o.traps === 1 ? ' trap' : ' traps'));
  }
  const line = o.lines[0];
  const [title, label] = name ? [name, moveText(line.s)] : cardName(o);
  return `<article class="opening-card">
    <a href="${refPath(o)}${target}" class="card-link" aria-label="${prefix}${h(o.title)}">
      ${miniBoard(line.k, line.u)}
      <div class="card-text">
        <span class="code">${h(o.eco)}</span>
        <h3>${h(title)}</h3><span class="card-path" title="${h(moveText(line.s))}">${h(label)}</span>
        ${detail}
      </div>
    </a><button type="button" class="card-save icon-button" data-save="${o.id}" ${tip('Save ' + o.title)}>${icon('heart', 17)}</button>
  </article>`;
}
const joined = (s) => s.replaceAll(' ', '');
// "kingsindian" starts King's Indian Defense. Three letters of the next word
// have to be there, so "siciliana" is not "Sicilian, Anhanguera".
function startsJoined(names, together, q) {
  return together.some((s, i) => {
    if (!s.startsWith(q)) return false;
    let left = q.length;
    for (const w of names[i].split(' ')) {
      if (left <= w.length) return left >= Math.min(3, w.length);
      left -= w.length;
    }
    return false;
  });
}
// "french winawer" is the French Defense: Winawer Variation.
const core = (s) => s.replace(/\b(?:the|defense|opening|game|variations?)\b/g, '').replace(/ +/g, ' ').trim();
export function searchIndex(data) {
  return data.items.map((o, k) => {
    const title = searchFold(o.title);
    const short = searchFold(shortTitle(o.title));
    // "Ruy Lopez: Berlin Defense, Rio Gambit" also goes by its last name.
    const last = searchFold(o.title.split(/[:,] /).at(-1));
    const second = searchFold(o.title.match(/\(([^)]*)\)$/)?.[1] || '');
    // "Sicilian Defense: Open" is the Open Sicilian.
    const spoken = /: (?:Open|Closed|Classical)\b(?=$|,)/.test(o.title) ? searchFold(lastName(o.title)) : '';
    const own = [title, short, last, second, spoken].filter(Boolean);
    const names = Array.from(new Set([...own, ...o.alias.map(searchFold)]));
    return {
      o,
      k,
      own,
      cores: own.map(core).filter(Boolean),
      ownWords: ' ' + title,
      names,
      joined: names.map(joined),
      all: ' ' + names.join(' '),
      moves: o.lines.map((l) => [moveKey(l.s), moveKey(l.u)]).flat(),
    };
  });
}
// One slip in a short word and two in a long one: a letter wrong, missing,
// extra or swapped with its neighbor.
function slips(a, b, most) {
  if (Math.abs(a.length - b.length) > most) return most + 1;
  let before = [],
    row = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const next = [i];
    for (let j = 1; j <= b.length; j++) {
      const same = a[i - 1] === b[j - 1];
      next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (same ? 0 : 1));
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1])
        next[j] = Math.min(next[j], before[j - 2] + 1);
    }
    before = row;
    row = next;
  }
  return row[b.length];
}
const vocabularies = new WeakMap();
// The words of the names, and the names written as one word, with the
// popularity of the best known opening that has them.
function vocabulary(items) {
  let known = vocabularies.get(items);
  if (known) return known;
  known = new Map();
  const add = (w, n) => w.length > 3 && !/\d/.test(w) && n >= (known.get(w) ?? -1) && known.set(w, n);
  for (const { names, o } of items)
    for (const name of names) {
      const parts = name.split(' ');
      for (const w of parts) add(w, o.pop || 0);
      if (o.article && parts.length > 1) {
        add(joined(name), o.pop || 0);
        add(joined(parts.slice(0, -1).join(' ')), o.pop || 0);
      }
    }
  vocabularies.set(items, known);
  return known;
}
// "sicilain" to "sicilian". Empty when nothing in the names is close.
export function correction(items, text) {
  const known = vocabulary(items);
  const parts = searchFold(text).split(' ');
  let changed = false;
  const out = parts.map((word) => {
    if (word.length < 4 || known.has(word) || /\d/.test(word)) return word;
    const most = word.length < 7 ? 1 : 2;
    let best = null;
    for (const [w, n] of known) {
      if (w[0] !== word[0] && w[1] !== word[1]) continue;
      // Someone may still be typing: compare with the start of a longer word too.
      const d = Math.min(slips(word, w, most), w.length > word.length ? slips(word, w.slice(0, word.length), most) + 0.5 : 9);
      if (d > most || (best && (d > best.d || (d === best.d && n <= best.n)))) continue;
      best = { w, d, n };
    }
    if (!best) return word;
    changed = true;
    return best.w;
  });
  return changed ? out.join(' ') : '';
}
export function codeResult(item, eco, line) {
  // Resolve the name before a bookmark uses the ECO code as its storage key.
  // B00 (1.e4) and C20 (1.e4 e5) have the same parent guide.
  return {
    ...item,
    title: positionTitle(item, line),
    eco,
    lines: [line],
    href: guidePath(eco),
    codeHit: true,
  };
}
const shorthand = {
  nid: 'nimzo indian',
  kia: 'kings indian attack',
  kga: 'kings gambit accepted',
  kgd: 'kings gambit declined',
  bdg: 'blackmar diemer gambit',
};
// "e4", "1.d4 d5" and "Nf3" are moves, not the start of a name.
const isMove = (s) =>
  /^(?:\d+\.*)?(?:(?:[nbrqk][a-h]?[1-8]?x?|[a-h]x)?[a-h][1-8](?:=?[qrbn])?|[o0]-?[o0](?:-?[o0])?)[+#!?]*$/i.test(s);
export function findMatches(data, items, text, limit = 12) {
  const typed = searchFold(text),
    q = Object.hasOwn(shorthand, typed) ? shorthand[typed] : typed,
    moves = moveKey(text),
    typedWords = words(text.replace(/(^|\s)\d+\.*(?=\s)/g, ' ').replaceAll(',', ' ')),
    isLine = typedWords.length > 0 && typedWords.every(isMove);
  // "c3 sicilian": a name with a move of the line.
  const named = typedWords.filter((w) => !isMove(w)).map(searchFold).filter(Boolean),
    within = named.length < typedWords.length ? typedWords.filter(isMove).map(moveKey) : [];
  if (!q)
    return items
      .filter((x) => x.o.article)
      .slice(0, limit)
      .map((x) => x.o);
  const keys = q.split(' '),
    eco = q.toUpperCase();
  const result = [];
  if (/^[A-E]\d{2}$/.test(eco) && data.codes[eco]) {
    const match = data.codes[eco];
    const item = items.find((x) => x.o.id === match.id)?.o;
    if (item) result.push(codeResult(item, eco, match.line));
  }
  const candidates = [];
  const q1 = joined(q),
    bare = words(core(q));
  for (const item of items) {
    const { o, all, names, own, cores, ownWords } = item;
    if (result.some((m) => m.id === o.id)) continue;
    // The better the name fits, the higher. Among equal fits a guide goes
    // before a line, and an opening many people play before a rare one.
    let score = 0;
    const called =
      !isLine && !!core(q) && (o.article ? cores.includes(core(q)) : cores[0] === core(q));
    if (isLine) score = 0;
    else if (names.includes(q) || called) score = 125;
    else if (names.some((n) => n.startsWith(q + ' '))) score = 112;
    else if (names.some((n) => n.startsWith(q))) score = 108;
    else if (q1.length > 3 && startsJoined(names, item.joined, q1)) score = 104;
    else if (keys.every((k) => ownWords.includes(' ' + k))) score = 101;
    else if (keys.every((k) => all.includes(' ' + k))) score = 88;
    // "king pawn opening" is the King's Pawn Game.
    else if (o.article && bare.length && bare.length < keys.length && bare.every((k) => ownWords.includes(' ' + k)))
      score = 87;
    else if (q.length > 3 && keys.every((k) => all.includes(k))) score = 66;
    else if (/^[A-E]\d{1,2}$/.test(eco) && o.lines.some((l) => l.e?.startsWith(eco))) score = 66;
    if (score < 99 && named.length && within.length && named.every((k) => all.includes(' ' + k)))
      for (const l of o.lines) {
        const played = words(l.s).map(moveKey);
        if (within.every((m) => played.includes(m)))
          score = Math.max(score, within.at(-1) === played.at(-1) ? 99 : 68);
      }
    // Its own name before another name it goes by, a family before its lines.
    if (score > 100 && (called || score === 101 || own.some((n) => n.startsWith(q) || joined(n).startsWith(q1))))
      score += o.id.includes('/') ? 5 : 11;
    const exact = item.moves.indexOf(moves);
    const path = exact >= 0 ? exact : !!moves && item.moves.findIndex((l) => l.startsWith(moves));
    let choice = o;
    if (path !== false && path >= 0) {
      const idx = Math.floor(path / 2);
      const line = o.lines[idx];
      if (exact >= 0) {
        score = Math.max(score, 200);
        const codeRoute = data.codes[line.e];
        const href =
          idx === 0
            ? refPath(o)
            : codeRoute?.line.u === line.u
              ? guidePath(line.e)
              : guidePath(o.guide) + '#line=' + line.u.replaceAll(' ', '.');
        choice = { ...o, eco: line.e, lines: [line], href };
      } else score = Math.max(score, 66);
    }
    if (score) candidates.push({ o: choice, score: score + (o.article ? 14 : 0) + (o.pop || 0), k: item.k });
  }
  // "B5" on the way to "B50" is a code after all.
  if (!candidates.length && /^[A-E]\d$/.test(eco))
    for (const { o, k } of items)
      if (o.lines.some((l) => l.e?.startsWith(eco)))
        candidates.push({ o, score: (o.article ? 14 : 0) + (o.pop || 0), k });
  // Traps have names people look for: "elephant", "stafford", "smothered".
  for (const [i, t] of (data.traps || []).entries()) {
    const name = searchFold(t.name);
    if (!keys.every((k) => name.includes(k)) || q.length < 3) continue;
    const o = { trap: true, id: 'trap:' + t.id, title: t.name, eco: t.eco, lines: [{ u: t.u, s: t.s }] };
    candidates.push({ o: { ...o, href: trapLink(t) }, score: name.startsWith(q) ? 138 : 108, k: 1e5 + i });
  }
  candidates.sort((a, b) => b.score - a.score || a.k - b.k);
  return [...result, ...candidates.slice(0, limit - result.length).map((x) => x.o)];
}
export function resultType(o) {
  if (o.kind) return o.kind;
  if (o.codeHit) return 'ECO';
  if (o.position) return 'Position';
  if (o.trap) return 'Trap';
  return o.article ? 'Guide' : o.group ? 'Family' : 'Line';
}
export function resultLink(o, index, extra = '') {
  const primary = o.lines[0];
  return `<a class="search-item ${extra}" href="${o.href || refPath(o)}" data-result="${index}">
    <span class="code">${h(o.eco)}</span><span class="res-txt"><strong>${h(positionTitle(o, primary))}</strong>
    <span>${h(moveText(primary.s))}</span></span>
    <span class="res-type">${resultType(o)}</span>${icon('chevron-right', 15)}</a>`;
}
export function filtered(items, form) {
  return items
    .filter((o) => {
      if (!o.article) return false;
      const first = words(o.lines[0].s)[0];
      if (
        form.move &&
        (form.move === 'other' ? ['e4', 'd4', 'c4', 'Nf3'].includes(first) : first !== form.move)
      )
        return false;
      if (form.level !== '' && String(o.level) !== form.level) return false;
      if (form.style && !o.style.includes(form.style)) return false;
      if (form.tactics && !o.traps) return false;
      return true;
    })
    .sort((a, b) =>
      form.sort === 'name'
        ? a.title.localeCompare(b.title, 'en')
        : form.sort === 'eco'
          ? a.eco.localeCompare(b.eco)
          : form.sort === 'lines'
            ? b.count - a.count
            : 0,
    );
}
export function activeFilters(f) {
  return [
    f.level !== '' ? levels[Number(f.level)] : '',
    f.style,
    f.tactics ? 'With traps' : '',
  ].filter(Boolean);
}
export function renderCards(list, n, mode = '') {
  return list.length
    ? list
        .slice(0, n)
        .map((o) => catalogCard(o, mode))
        .join('')
    : `<div class="no-results">${icon('list-filter', 26)}<strong>No guides match those filters</strong><button data-clear-filters class="link-button">Clear filters</button></div>`;
}
export function resultCount(count) {
  return fmtInt(count) + (count === 1 ? ' guide' : ' guides');
}
