import { storiesFor } from '../src/stories.mjs';
import {
  icon,
  ib,
  escape as h,
  host,
  assets,
  initial,
  guidePath,
  shortTitle,
  headline,
  positionTitle,
  refPath,
  moveText,
  miniBoard,
} from '../src/format.mjs';
import { shell, stage, crumbs, breadSchema, footer } from './shell.mjs';
import { videoPanel, videoBar } from './videos.mjs';
import {
  annotated,
  suits,
  scoreline,
  guideContent,
  linePanel,
  storyPanel,
  gamePanel,
  explorerPanel,
} from './sections.mjs';

const labels = {
  guide: 'Guide',
  explorer: 'Moves',
  lines: 'Lines',
  traps: 'Traps',
  games: 'Games',
  videos: 'Videos',
};
// These two sit in their own pane beside the board when there is room.
const beside = ['explorer', 'games'];
const starters = [
  ['e4', 'King’s Pawn', 'kings-pawn-game'],
  ['d4', 'Queen’s Pawn', 'queens-pawn-game'],
  ['Nf3', 'Réti & Zukertort', 'zukertort-opening'],
  ['c4', 'English Opening', 'english-opening'],
];
function starterPanel(data) {
  const list = [
    ...starters.map(([, , id]) => data.entries[id]),
    ...data.items.filter((o) => o.article).slice(0, 16),
  ];
  return `<section class="starters"><h2 class="sr-only">Popular openings</h2>${list
    .map(
      (o) =>
        `<a class="starter" href="${refPath(o)}">${miniBoard(o.lines[0].k, o.lines[0].u)}<span><strong>${h(o.title.replace(/ \(.*\)$/, ''))}</strong><small>${h(moveText(o.lines[0].s))}</small></span></a>`,
    )
    .join('')}</section>`;
}

export function study(book, opts, params = {}) {
  const { id, code, videos = false } = params;
  const route = code ? book.codes[code] : undefined;
  const node = book.entries[route?.id || id];
  const entry = node ? book.entries[node.guide] : undefined;
  const article = book.guides[entry?.id];
  const models = book.models?.[entry?.id];
  const stories = article && storiesFor(book.traps, entry.id);
  const line = route?.line || node?.lines[0] || { k: initial, u: '', s: '', e: '' };
  const snapshot = book.snapshots[line.u];
  const isRef = !!node && node.id !== entry?.id;
  const actual = route?.context ? entry : node;
  // Show the guide's range on the guide and the exact requested code on
  // an ECO route. The opening family can start before its defining move.
  const badge = code || actual?.eco;
  const saveId = code && line.u !== actual.lines[0].u ? code : actual?.id;
  const title = actual ? positionTitle(actual, line) : 'Opening explorer';
  const parent = actual?.parent ? book.entries[actual.parent] : null;
  const contextTitle = actual?.title.includes(': ') ? actual.title.split(': ')[0] : '';
  // "Two Knights Defense: 4.d3" is a line of the Two Knights and keeps its
  // moves as the heading. The name is above it.
  let above = parent;
  while (above && !above.title.replace(/ \([^)]*\)/g, '').split(': ').includes(contextTitle)) above = book.entries[above.parent];
  const heading = above ? shortTitle(title) : headline(title);
  const named = heading === contextTitle;
  const path = [{ name: 'Openings', url: '/openings' }];
  if (parent) {
    let anchor = headline(parent.title);
    if (contextTitle && !named && !title.toLowerCase().startsWith(anchor.toLowerCase()))
      anchor = contextTitle;
    path.push({ name: anchor, url: refPath(parent) });
  }
  const canonical = guidePath(entry?.id || 'explore');
  const actionLink = `<a href="${guidePath(entry?.id)}">${h(entry?.title)}</a>`;
  const codeOnly = route && (isRef || line.u !== entry.lines[0].u);
  const desc = codeOnly
    ? `Explore ${code} after ${moveText(line.s)}. Compare replies, replay model games and analyze continuations with Stockfish.`
    : article?.seo.description ||
      'Play a move, check the results in ChessEver’s database and see which openings you reach. Analyze any continuation with Stockfish 19.';
  const tabs = article
    ? [
        'guide',
        'explorer',
        'lines',
        ...(stories?.length ? ['traps'] : []),
        'games',
        'videos',
      ]
    : ['explorer', 'lines', 'games'];
  const sub = article
    ? code === 'B00'
      ? 'White opens with 1.e4. Compare Black’s replies here or open the <a href="/openings/kings-pawn-game">1.e4 e5 guide</a> to study the open games.'
      : isRef
        ? `This ${code} line is part of ${actionLink}. Explore the position here or open the guide for the plans behind it.`
        : annotated(article.summary)
    : 'Play moves on the board and see which opening you reach and how it scores in ChessEver games.';
  const first = article ? 'guide' : 'lines';
  const tab = (t, current, extra = '') => {
    const label = t === 'lines' && !article ? 'Openings' : labels[t];
    return `<a href="#${t}" data-tab="${t}" ${extra} ${current ? 'aria-current="page"' : ''}>${label}</a>`;
  };
  const tabBar = `<nav class="tabs" aria-label="Study sections">${tabs
    .map((t) =>
      tab(
        t,
        t === first,
        beside.includes(t) ? 'class="pane-tab"' : t === 'videos' && !videos ? 'hidden' : '',
      ),
    )
    .join('')}${
    article
      ? `<span class="tab-tools"><button type="button" role="switch" aria-checked="true" class="icon-button follow" data-follow aria-label="Board follows the text" title="Board follows the text">${icon('sync', 19)}</button>
      <button type="button" class="icon-button" data-contents aria-label="Guide contents" title="Guide contents" aria-haspopup="dialog">${icon('list', 19)}</button></span>`
      : ''
  }</nav>`;
  const main = article?.main.map((l) => ({ u: l.u, label: l.label }));
  const linked = entry ? book.under[entry.id] || [] : [];
  const alternative = route?.alternate;
  const sameBoard = alternative?.k === line.k;
  const altEntry = alternative && book.entries[route.altId];
  const altTitle = sameBoard
    ? `Another ${code} move order`
    : `${code} · ${altEntry?.title || 'Another line'}`;
  const altAction = alternative
    ? `<button type="button" data-line="${alternative.u}" class="text-link">Play line ${icon('arrow-right', 14)}</button>`
    : '';
  const panel = {
    explorer:
      explorerPanel(line, snapshot, badge, actual ? heading : 'Starting position', models) +
      (alternative
        ? `<div class="extra-order"><div><strong>${h(altTitle)}</strong>${altAction}</div>${scoreline(alternative)}</div>`
        : ''),
    guide: article ? guideContent(article, entry, book, isRef) : '',
    lines: article ? linePanel(article, entry, linked, book, route) : starterPanel(book),
    traps: stories?.length ? storyPanel(stories, book.traps.all.length) : '',
    games: gamePanel(models),
    videos: article ? videoPanel() : '',
  };
  const section = (t) =>
    `<section class="panel" data-panel="${t}" aria-label="${labels[t]}" ${t === first || t === 'explorer' ? '' : 'hidden'}><div id="${t}" class="tab-anchor"></div>${panel[t]}</section>`;
  const content = `<main id="content" class="workspace study-page">
    <section class="side-pane" aria-label="Moves and games">
      <nav class="tabs" aria-label="Moves and games">${beside.map((t) => tab(t, t === 'explorer')).join('')}</nav>
      <div class="side-body">${beside.map(section).join('')}</div>
    </section>
    ${stage(line)}
    ${videoBar()}
    <div class="intro">
      <div class="intro-top">
        ${crumbs(path)}
        <div class="intro-actions">
          ${ib('search', 'Search openings', 'data-search', 19)}
          ${entry ? ib('heart', 'Save opening', `data-save="${saveId}"`, 19) : ''}
          ${ib('share-2', 'Share position', 'data-share', 18)}
        </div>
      </div>
      <div class="intro-heading">
        <h1 class="${heading.length > 30 ? 'long' : ''}">${contextTitle && !named ? `<span class="sr-only">${h(contextTitle)}: </span>` : ''}${h(heading)}${named ? `<span class="sr-only">: ${h(shortTitle(title))}</span>` : ''}</h1>
        ${badge ? `<span class="code" title="ECO ${h(badge)}">${h(badge)}</span>` : ''}
      </div>
      ${article && !isRef ? suits(article) : ''}
      <p class="intro-deck">${sub}</p>
    </div>
    <div class="study">
      <div class="sticky-study">${tabBar}<div class="own-moves" id="own-moves" hidden></div></div>
      <div class="panels">${tabs
        .filter((t) => !beside.includes(t))
        .map(section)
        .join('')}</div>
      ${footer}
    </div></main>`;
  const schema = [breadSchema([...path, { name: title, url: canonical }])];
  if (article && !codeOnly)
    schema.push({
      '@type': 'Article',
      headline: title,
      description: desc,
      mainEntityOfPage: host + canonical,
      image: host + assets + 'cover.webp',
      author: { '@type': 'Organization', name: 'ChessEver', url: host + '/' },
      publisher: { '@type': 'Organization', name: 'ChessEver', url: host + '/' },
      inLanguage: 'en',
    });
  const metaTitle = codeOnly ? `${code} · ${title}` : article?.seo.title || title;
  return shell({
    ...opts,
    title: metaTitle + ' | ChessEver',
    description: desc,
    body: content,
    canonical,
    robots: codeOnly || isRef || !node ? 'noindex, follow' : '',
    schema,
    type: article ? 'article' : 'website',
    data: {
      view: 'study',
      id: entry?.id,
      seedId: saveId,
      // Direct names resolve on the first render, even while the global
      // search catalog is still being fetched or is unavailable.
      references: id
        ? book.items
            .filter((o) => o.guide === id && !o.article && !o.covered)
            .map((o) => ({
              id: o.id,
              title: o.title,
              guide: id,
              group: o.group,
              lines: [{ u: o.lines[0].u, e: o.lines[0].e || o.eco }],
            }))
        : undefined,
      title,
      code,
      line,
      snapshot,
      defaultGuide: entry?.lines[0].u,
      idea: article?.idea,
      main,
      models,
      stories,
      guideTitle: entry?.title,
    },
  });
}
