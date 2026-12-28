import { analysisButton } from '../src/video-targets.mjs';
import { icon, escape as h, refPath, fmtInt, words, num, rowsHtml } from '../src/format.mjs';
import { lineGuides } from './line-guides.mjs';
import { person, linkNames } from '../src/player.mjs';

// A named square that is really a planned move ("f3", "...Bb7") takes the color
// of the arrow it has on the board.
export function annotated(parts, scene) {
  const plan = words(scene?.a);
  return parts
    .map((p, i) => {
      if (typeof p === 'string') return linkNames(p);
      const side = p.u ? (words(p.u).length % 2 ? 'by-white' : 'by-black')
        : plan.some(
              (v) =>
                v[0] === (p.t.startsWith('...') ? 'b' : 'w') &&
                (v.endsWith(p.sq) || (parts[i + 1] === '-' && v.slice(1, 3) === p.sq)),
            )
          ? p.t.startsWith('...')
            ? 'by-black'
            : 'by-white'
          : '';
      const attr = p.u
        ? `data-line="${p.u}" title="Play ${h(p.t)} on the board"`
        : `data-square="${p.sq}" title="Highlight ${p.sq} on the board"`;
      return `<button type="button" class="inline-move ${p.sq ? 'inline-square ' + side : side}" ${attr}>${h(p.t)}</button>`;
    })
    .join('')
    .replace(
      /(\(?)(<button type="button" class="inline-move[^>]*>[^<]*<\/button>)([.,;:!?)]*)/g,
      (all, open, _, close) => (open || close ? `<span class="unbroken">${all}</span>` : all),
    );
}
export function scoreline(line, base = '') {
  const path = words(line.u),
    parent = words(base),
    san = words(line.s);
  const n =
    base && path.length > parent.length && parent.every((u, i) => path[i] === u)
      ? parent.length
      : 0;
  return `<span class="scoreline">${san
    .slice(n)
    .map((s, i) => {
      const ply = i + n;
      return `<button class="line-step" data-line="${line.u}" data-step="${ply + 1}" aria-label="Play ${num(ply)}${h(s)}">${ply % 2 === 0 || i === 0 ? `<span>${num(ply)}</span>` : ''}${h(s)}</button>`;
    })
    .join(' ')}</span>`;
}
export function entriesList(list, limit = Infinity, more = 'more variations') {
  const links = list.map(
    (entry) => `<a href="${refPath(entry)}" class="relative-link">
      <span class="code">${h(entry.eco)}</span><span>${h(entry.title)}</span>${icon('chevron-right', 16)}</a>`,
  );
  return (
    links.slice(0, limit).join('') +
    (list.length > limit
      ? `<details class="expand-inline"><summary>${list.length - limit} ${more} ${icon('chevron-down', 14)}</summary>${links.slice(limit).join('')}</details>`
      : '')
  );
}

// The board follows the text. See src/reading.mjs.
function sceneAttributes(scene) {
  return (
    'data-scene' +
    (scene?.a ? ` data-arrows="${scene.a}"` : '') +
    (scene?.s ? ` data-squares="${scene.s}"` : '') +
    (scene?.l ? ` data-scene-line="${scene.l}"` : '')
  );
}
export function guideContent(article, entry, data, context, eco = entry.eco, more = {}) {
  const sources = new Map();
  const history = article.history
    .map((s) => {
      const notes = s.source_ids
        .map((key) => {
          if (!sources.has(key)) sources.set(key, sources.size + 1);
          return `<a class="citation" href="#sources" data-citation="${h(key)}" title="${h(data.sources[key]?.title)}">[${sources.get(key)}]</a>`;
        })
        .join('');
      // The word joiner keeps the number on the line of the last word.
      return `<p>${linkNames(s.claim)}&#8288;${notes}</p>`;
    })
    .join('');
  const references = Array.from(sources.keys())
    .map((key) => {
      const source = data.sources[key];
      return `<li id="source-${h(key)}"><a href="${h(source.url)}" target="_blank" rel="noopener noreferrer">${h(source.title)} ${icon('arrow-up-right', 13)}</a> <span>${h(source.publisher)}</span></li>`;
    })
    .join('');
  const sections = article.sections
    .map((s) => {
      const color = s.heading.includes('White')
        ? 'white'
        : s.heading.includes('Black')
          ? 'black'
          : '';
      return `<section class="prose ${s.kind}" data-section id="${s.heading.toLowerCase().replaceAll(' ', '-')}">
      <h2>${color ? `<i class="key ${color}" title="${color === 'white' ? 'White' : 'Black'}’s moves and arrows"></i>` : ''}${h(s.heading)}${s.kind === 'assessment' ? ' · Editorial opinion' : ''}</h2>
      ${s.paragraphs.map((p, i) => `<p ${sceneAttributes(s.scenes?.[i])}>${annotated(p, s.scenes?.[i])}</p>`).join('')}
    </section>`;
    })
    .join('');
  const people = article.players
    .map(
      (p) =>
        `<li><i class="side ${p.color}"></i>${person(p.name)} <span>as ${p.color === 'white' ? 'White' : 'Black'}</span></li>`,
    )
    .join('');
  const questions = article.faq
    .map(
      (f) =>
        `<h3>${h(f.q)}</h3><p>${annotated(f.a)}</p>`,
    )
    .join('');
  const relatives = Array.from(
    new Set([entry.parent, ...article.see_also].filter((i) => i && i !== entry.id)),
  )
    .map((i) => data.entries[i])
    .filter(Boolean);
  return `<div class="guide-reading">
    ${context ? `<div class="context-head"><span>Opening guide</span><h2><a href="${refPath(entry)}">${h(entry.title)}</a></h2></div>` : ''}
    <div class="summary-repeat ${context ? 'always' : ''}">${suits(article, eco)}<p>${annotated(article.summary)}</p></div>
    ${sections}
    ${history ? `<section class="prose" data-section id="history"><h2>History</h2>${history}</section>` : ''}
    ${people ? `<section class="prose" data-section id="players"><h2>Notable players</h2><ul class="players">${people}</ul></section>` : ''}
    ${questions ? `<section class="prose faq" data-section id="questions"><h2>Common questions</h2>${questions}</section>` : ''}
    ${article.alternative_names.length ? `<section class="prose" data-section id="also-called"><h2>Also called</h2><p>${h(article.alternative_names.join(', '))}</p></section>` : ''}
    ${keepGoing(more)}
    ${relatives.length ? `<section class="prose" data-section id="related"><h2>Related openings</h2>${entriesList(relatives)}</section>` : ''}
    <details class="references" id="sources">
      <summary>Sources${sources.size ? ` <span>${sources.size}</span>` : ''}${icon('chevron-down', 14)}</summary>
      ${references ? `<ol>${references}</ol>` : ''}
      ${article.history.some((a) => !a.source_ids.length) ? '<p>Unnumbered history notes draw on the game records used to prepare this guide.</p>' : ''}
      <p>Opening names and move orders from <a href="https://github.com/lichess-org/chess-openings">Lichess chess-openings</a> (CC0). Game statistics from ChessEver.</p>
    </details>
  </div>`;
}

// What to do with the opening after reading about it.
function keepGoing({ lines, traps, games }) {
  const step = (tab, image, title, text) =>
    `<button type="button" data-next="${tab}">${icon(image, 20)}<span><strong>${title}</strong><small>${text}</small></span>${icon('chevron-right', 16)}</button>`;
  const steps = [
    lines && step('lines', 'play', `Play through the ${lines === 1 ? 'main line' : lines + ' main lines'}`, 'Move by move on the board'),
    traps && step('traps', 'swords', traps === 1 ? 'Watch the trap' : `Watch ${traps} traps`, 'What tempts, and how it ends'),
    games && step('games', 'chess-knight', games === 1 ? 'See the model game' : `See ${games} model games`, 'How strong players handled it'),
  ].filter(Boolean);
  return steps.length ? `<section class="prose keep-going"><h2>Keep going</h2>${steps.join('')}</section>` : '';
}
// The code of the opening, who it is for and how it plays, right under its name.
export const suits = (article, eco) =>
  `<p class="suits"><span><i>ECO</i> <b class="eco">${h(eco)}</b></span>${
    article ? `<span><i>Level</i> ${h(article.level)}</span><span><i>Style</i> ${h(article.character)}</span>` : ''
  }</p>`;

let guides;
export function linePanel(article, entry, linked, data, route) {
  const base = entry.lines[0].u;
  const guideOf = (guides ??= lineGuides(data));
  const lines = article.main
    .map((l, i) => {
      const guide = guideOf(entry, l);
      const replay = `data-replay="${l.u}" data-from="${l.u.startsWith(base + ' ') ? words(base).length : 0}"`;
      // The whole card opens the guide of the line, or plays the line when it
      // has no guide of its own. The moves and buttons on it stay their own.
      const name = guide
        ? `<a class="line-open" href="${refPath(guide)}">${h(l.label)}${icon('chevron-right', 17)}</a>`
        : `<button type="button" class="line-open" ${replay} aria-label="Replay ${h(l.label)}">${h(l.label)}</button>`;
      return `<li class="chapter line-row" id="variation-${i + 1}">
        <span class="line-board" data-line-board="${i}"></span>
        <div class="line-text"><div class="chapter-top"><h3>${name}</h3><span class="status-${l.status} classification">${h(l.status)}</span></div>
        <p>${h(l.note)}</p>${scoreline(l, base)}
        <div class="chapter-footer">
          <button class="text-link" ${replay}>${icon('play', 14)} Replay</button>
          ${analysisButton('line:' + l.u, l.label)}
          <button type="button" class="text-link" data-line-games="${i}">${icon('chess-knight', 15)} Games</button>
          ${guide ? `<a class="text-link more-link" href="${refPath(guide)}" title="${h(guide.title)}">${icon('book-open', 15)} Guide</a>` : ''}
        </div></div>
      </li>`;
    })
    .join('');
  const variations = linked
    .filter((o) => o.id !== entry.id && !o.covered)
    .sort((a, b) => Number(b.article) - Number(a.article) || a.title.localeCompare(b.title, 'en'));
  const alts = [...(route?.alternate ? [route.alternate] : []), ...entry.lines.slice(1)].filter(
    (l, i, arr) => arr.findIndex((q) => q.u === l.u) === i && l.u !== base,
  );
  const orders = alts
    .map((l) => `<div class="move-order"><span class="code">${h(l.e)}</span>${scoreline(l)}</div>`)
    .join('');
  const transposes = (data.relations[entry.id] || [])
    .map(
      (l) =>
        `<div class="move-order"><a href="${refPath(data.entries[l.to])}">${h(data.entries[l.to].title)} ${icon('arrow-up-right', 14)}</a>${scoreline(l)}</div>`,
    )
    .join('');
  return `<div class="block-title"><h2>Main lines</h2></div>
    <ol class="chapter-list">${lines}</ol>
    ${orders ? `<section class="prose"><h2>Other move orders and ECO lines</h2>${orders}</section>` : ''}
    ${transposes ? `<section class="prose"><h2>Transpositions</h2>${transposes}</section>` : ''}
    ${
      variations.length
        ? `<section class="prose"><h2>All variations <small>${variations.length}</small></h2>
       ${entriesList(variations, 8)}</section>`
        : ''
    }`;
}

// Traps to watch: what tempts, why it fails and what to play instead.
export function storyPanel(stories, total) {
  const card = (t, i) => `<li><button type="button" class="trap-card" data-story="${i}">
      <span class="task-board" data-story-board="${i}"></span>
      <span><strong>${h(t.name)}</strong><span class="trap-hook">${h(t.hook)}</span>
      <small><i class="side ${t.win === 'w' ? 'white' : 'black'}"></i>${t.win === 'w' ? 'White' : 'Black'} wins${t.own ? '' : ' · ' + h(t.opening)}</small></span></button></li>`;
  const list = (own) => stories.map((t, i) => (!!t.own === own ? card(t, i) : '')).join('');
  const own = list(true),
    others = list(false);
  return `<div id="trap-list">
      ${own ? `<ol class="trap-cards">${own}</ol>` : ''}
      ${others ? `<h2 class="trap-more">${own ? 'More traps nearby' : 'Traps nearby'}</h2><ol class="trap-cards">${others}</ol>` : ''}
      <a class="text-link" href="/openings?show=traps">All ${total} traps ${icon('arrow-right', 15)}</a>
    </div>
    <div id="trap-view" hidden></div>`;
}

// Model games first, then every game in the ChessEver database that reached
// the position on the board.
export function gamePanel(models) {
  return `<div id="game-list">
      ${
        models
          ? `<div class="segmented" role="group" aria-label="Games to show">
        <button type="button" data-games="model" aria-pressed="true">Model games</button><button type="button" data-games="all" aria-pressed="false">All games</button></div>`
          : ''
      }
      <div id="model-list"></div>
      <div id="all-games" ${models ? 'hidden' : ''}>
        <div class="games-tools">
          <label class="control sort-menu"><span id="game-sort-name">Top games</span>${icon('chevron-down', 14)}
          <select id="game-sort" aria-label="Game order"><option value="top">Top games</option><option value="date">Latest, all players</option></select></label>
          <button class="control filter" data-filters>${icon('sliders-horizontal', 15)} Filters</button></div>
        <div id="db-games"></div>
      </div>
    </div>
    <div id="game-view" hidden></div>`;
}
export const hereLine = (code, name) =>
  `${code ? `<span class="code">${h(code)}</span>` : ''}<strong title="${h(name)}">${h(name)}</strong>`;

export function explorerPanel(line, snapshot, code, name, models) {
  const n = words(line.u).length;
  const count = snapshot?.rows.reduce((sum, r) => sum + r.n, 0);
  return `<div class="here"><div id="here">${hereLine(code, name)}</div>
      <button type="button" class="icon-button filter" data-filters aria-label="Game filters" title="Game filters">${icon('sliders-horizontal', 17)}</button></div>
    <button type="button" class="here-count" id="total-games" data-breakdown ${count ? '' : 'disabled'}>${count ? fmtInt(count) + ' games' : ''}</button>
    <div id="filters-used" hidden></div>
    <div id="stats-rows">${snapshot ? rowsHtml(snapshot.rows.slice(0, 6), n) : '<div class="loading">Looking up this position…</div>'}</div>
    <button type="button" class="pane-more" id="all-moves" ${snapshot && snapshot.rows.length > 6 ? '' : 'hidden'}>All ${snapshot?.rows.length || 0} moves</button>
    <div id="stats-message" hidden></div>
    <section id="recent" class="pane-games">
      <div class="pane-title"><h2>${models ? 'Model games' : 'Top games'}</h2><button type="button" data-all-games>View all</button></div>
      <div id="recent-games"></div>
    </section>`;
}
