import {
  icon,
  escape as h,
  miniBoard,
  refPath,
  guidePath,
  moveText,
  words,
  shortTitle,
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
export const levels = ['Beginner', 'Club', 'Advanced'];
export const styles = ['Attacking', 'Solid', 'Positional', 'Gambit'];
export function tags(o, a) {
  const style = [];
  if (
    /tactic|attack|sharp|combina|aggress|danger|forc|trap|violent|explosive|wild|ambitious|active play|dynamic|romantic/i.test(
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
export function catalogCard(o, mode = '') {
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
  let title = shortTitle(o.title);
  const pre = o.title.includes(': ') ? o.title.split(': ')[0] : '';
  let label = pre && title.length < 27 ? pre : moveText(line.s);
  // Lead with the name when the rest of the title is only moves. The second
  // name in brackets, "Ruy Lopez (Spanish Opening)", waits on the page itself.
  if (pre && /^\d/.test(title)) [title, label] = [pre, title];
  else title = title.replace(/ \([^)]*\)$/, '');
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
export function searchIndex(data) {
  return data.items.map((o, k) => {
    const normalize = searchFold(o.title);
    const short = searchFold(shortTitle(o.title));
    const names = [normalize, short, ...o.alias.map(searchFold)];
    return {
      o,
      k,
      short,
      names,
      all: names.join(' '),
      moves: o.lines.map((l) => [moveKey(l.s), moveKey(l.u)]).flat(),
    };
  });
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
export function findMatches(data, items, text, limit = 12) {
  const q = searchFold(text),
    moves = moveKey(text);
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
  for (const item of items) {
    const { o, all, names, short } = item;
    if (result.some((m) => m.id === o.id)) continue;
    let score = 0;
    if (names.includes(q)) score = 130;
    else if (short.startsWith(q)) score = 108;
    else if (names.some((n) => n.startsWith(q))) score = 95;
    else if (keys.every((k) => all.includes(k))) score = 75;
    else if (/^[A-E]\d{1,2}$/.test(eco) && o.lines.some((l) => l.e?.startsWith(eco))) score = 68;
    const exact = item.moves.indexOf(moves);
    const path = exact >= 0 ? exact : !!moves && item.moves.findIndex((l) => l.startsWith(moves));
    let choice = o;
    if (path !== false && path >= 0) {
      const idx = Math.floor(path / 2);
      const line = o.lines[idx];
      if (exact >= 0) {
        score = Math.max(score, 140);
        const codeRoute = data.codes[line.e];
        const href =
          idx === 0
            ? refPath(o)
            : codeRoute?.line.u === line.u
              ? guidePath(line.e)
              : guidePath(o.guide) + '#line=' + line.u.replaceAll(' ', '.');
        choice = { ...o, eco: line.e, lines: [line], href };
      } else score = Math.max(score, 90 - Math.min(42, words(line.s).length));
    }
    if (score) candidates.push({ o: choice, score: score + (o.article ? 10 : 0), k: item.k });
  }
  // Traps have names people look for: "elephant", "stafford", "smothered".
  for (const [i, t] of (data.traps || []).entries()) {
    const name = searchFold(t.name);
    if (!keys.every((k) => name.includes(k)) || q.length < 3) continue;
    const o = { trap: true, id: 'trap:' + t.id, title: t.name, eco: t.eco, lines: [{ u: t.u, s: t.s }] };
    candidates.push({ o: { ...o, href: trapLink(t) }, score: name.startsWith(q) ? 112 : 88, k: 1e5 + i });
  }
  candidates.sort((a, b) => b.score - a.score || a.k - b.k);
  return [...result, ...candidates.slice(0, limit - result.length).map((x) => x.o)];
}
export function resultType(o) {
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
