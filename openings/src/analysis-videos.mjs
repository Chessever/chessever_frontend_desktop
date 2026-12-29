import { $, $$, on, modal, close, dialog, page, catalog, toast, empty, failed } from './ui.mjs';
import { icon, ib, escape as h, fileMode, moveText } from './format.mjs';
import { videoSource, videoFile, videoId, mergeVideos } from './video-links.mjs';
import { videoList, destinations, saveVideo, importVideos } from './video-store.mjs';
import { editVideo, linkTitle, linkDetail, targetName } from './video-editor.mjs';
import { findMatches, searchIndex } from './library.mjs';

const button = (attr, ico, label, cls = 'text-link') =>
  `<button type="button" class="${cls}" ${attr}>${icon(ico, 16)} ${label}</button>`;
const myButton = button('data-my-videos', 'video', 'My videos');
const addButton = button('data-pick-opening', 'plus', 'Add video', 'primary');
const providerLink = (s, label) =>
  `<a class="text-link" href="${h(s.href)}" target="_blank" rel="noopener noreferrer">${h(label)} ${icon('arrow-up-right', 15)}</a>`;
const scope = (target, name) => ({ target, name });
const visibleName = (item) => targetName(item.target) + ' · ' + item.name;
let board, study, player, selection;
const state = () => videoList();
const stop = () => {
  player?.remove();
  player = null;
  selection = null;
  const dock = $('#video-dock');
  if (dock) dock.hidden = true;
};
function play(row, source) {
  const s = videoSource(row.url);
  const dock = $('#video-dock');
  if ((!s.embed || fileMode) && !dock) return;
  stop();
  close();
  board?.stop();
  const name = linkTitle(row);
  const mount =
    $('#video-collection') || $('.study .panels') || $('.simple-page h1');
  if (!dock && !mount) return;
  selection = { row, source, tab: study?.tab, dock: !!dock };
  player = document.createElement('section');
  player.className = 'attached-viewer';
  player.setAttribute('aria-label', 'Video analysis');
  const own = state().privateLinks.some((v) => videoId(v) === videoId(row));
  player.innerHTML = `<div class="viewer-top"><strong title="${h(name)}">${h(name)}</strong>${
    own
      ? ib('pencil', 'Edit video', 'data-edit-now', 16) +
        ib('trash-2', 'Remove video', 'data-remove-now', 16)
      : ''
  }${ib('x', 'Close video', 'data-stop-analysis', 17)}</div>`;
  if (dock) {
    dock.replaceChildren(player);
    dock.hidden = false;
  } else mount.before(player);
  $('[data-stop-analysis]', player).onclick = () => {
    stop();
    paintBar();
    (source?.isConnected ? source : $('[data-add-video],[data-saved]'))?.focus({
      preventScroll: true,
    });
  };
  if (own) {
    const item = { target: row.target, name: page.title };
    $('[data-edit-now]', player).onclick = () => editor([item], row);
    $('[data-remove-now]', player).onclick = () => removeVideo(row, close);
  }
  if (s.embed && !fileMode) {
    const frame = document.createElement('iframe');
    frame.title = s.platform + ' · ' + name;
    frame.referrerPolicy = 'strict-origin-when-cross-origin';
    frame.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen';
    frame.allowFullscreen = true;
    frame.src = s.embed;
    player.append(frame);
  } else
    player.insertAdjacentHTML(
      'beforeend',
      `<a class="viewer-link" href="${h(s.href)}" target="_blank" rel="noopener noreferrer">${icon('circle-play', 40)}<span>Watch on ${h(s.platform)} ${icon('arrow-up-right', 15)}</span></a>`,
    );
  paintBar();
  $('[data-stop-analysis]', player).focus({ preventScroll: true });
}
// The video line on top of the left pane: the videos of the game on the
// board, or of this opening and its lines.
let barRows = [];
function barTarget() {
  return study.games.target || chosenOpening() || line();
}
function paintBar() {
  const box = $('#video-circles');
  if (!box || !study) return;
  const game = study.games.target;
  const targets = new Set(game ? [game.target] : openingOptions().map((o) => o.target));
  barRows = state().all.filter((v) => targets.has(v.target));
  const now = selection && videoId(selection.row);
  $('#video-bar').classList.toggle('has-videos', barRows.length > 0);
  $('[data-add-video]').title = game
    ? 'Add a stream or an analysis of this game'
    : 'Add a stream or an analysis of this opening';
  box.innerHTML = barRows
    .map((row, i) => {
      const s = videoSource(row.url);
      const name = linkTitle(row, s);
      const face = row.title ? row.title.trim()[0].toUpperCase() : '';
      return `<button type="button" class="video-circle" data-bar-video="${i}" aria-pressed="${videoId(row) === now}" aria-label="${h(name)}" title="${h(name)}">${face ? h(face) : icon('circle-play', 20)}</button>`;
    })
    .join('');
}
// Without room for the left pane, the line stands under the engine, and on a
// phone under the tabs.
const roomy = matchMedia('(min-width:1180px)');
const phone = matchMedia('(max-width:860px)');
function placeBar() {
  const bar = $('#video-bar'),
    dock = $('#video-dock');
  if (!bar) return;
  if (roomy.matches) $('.side-pane').prepend(bar, dock);
  else if (phone.matches) $('.sticky-study').after(bar, dock);
  else {
    $('.stage').append(bar);
    $('.intro').prepend(dock);
  }
}
function chosenOpening() {
  if (!page.seedId) return;
  const item = study?.reference;
  if (item && board.u === item.lines[0].u) return scope('opening:' + item.id, item.title);
  return scope('opening:' + page.seedId, page.title);
}
function line() {
  return board?.u
    ? scope('line:' + board.u, moveText(board.line.san.slice(0, board.line.ply)))
    : null;
}
function openingOptions() {
  const choices = [
    chosenOpening(),
    line(),
    ...(page.main || []).map((l) => scope('line:' + l.u, l.label)),
  ];
  // A guide and a named variation can share a page but have separate videos.
  if (page.id) choices.push(scope('opening:' + page.id, page.guideTitle));
  const targets = new Map();
  for (const option of choices)
    if (option && !targets.has(option.target)) targets.set(option.target, option);
  return [...targets.values()];
}

function editor(options, prior, back = close) {
  const targets = options.filter(Boolean);
  // Before the first move there is nothing on the board to add a video to.
  if (!targets.length) {
    chooseOpening(back);
    return;
  }
  stop();
  board?.stop();
  editVideo({
    targets,
    prior,
    stored: state().privateLinks,
    cancel: back,
    submit(previous, next) {
      saveVideo(previous, next);
      back();
      toast(previous ? 'Video updated' : 'Video added');
      if (study && back === close) play(next);
    },
  });
}
function removeVideo(row, back) {
  const body = modal(
    'Remove video?',
    `<p>Remove <strong>${h(linkTitle(row))}</strong> from your saved links for this ${targetName(row.target).toLowerCase()}?</p>
    <div class="video-warning" role="alert" hidden></div>
    <div class="dialog-actions"><button class="secondary" type="button" data-cancel autofocus>Cancel</button>
      ${button('data-confirm-removal', 'trash-2', 'Remove', 'secondary danger')}</div>`,
  );
  $('[data-cancel]', body).onclick = back;
  $('[data-confirm-removal]', body).onclick = () => {
    try {
      saveVideo(row, null);
      back();
      toast('Video removed');
    } catch (e) {
      report(body, e.message);
    }
  };
}
function report(root, message) {
  const label = $('.video-warning', root);
  if (label) {
    label.textContent = message;
    label.hidden = false;
  } else toast(message);
}
function renderRows(
  root,
  rows,
  { source, resolve, back = close, saved = state().privateLinks, showTargets = false } = {},
) {
  const yours = new Set(saved.map(videoId));
  root.innerHTML = rows
    .map((row, i) => {
      const own = yours.has(videoId(row));
      const s = videoSource(row.url);
      const canPlay = !!s.embed && !fileMode;
      const item = resolve?.(row.target);
      const title = linkTitle(row, s);
      const label = `<span class="analysis-symbol">${icon(canPlay ? 'circle-play' : 'square-arrow-out-up-right', 22)}</span>
      <span><strong>${h(title)}</strong><small>${h(linkDetail(s, row.language))}${own ? ' · Private' : ''}</small></span>`;
      const action = canPlay
        ? `<button type="button" class="play-analysis" aria-label="Watch ${h(title)} on YouTube" data-play-link="${i}">${label}</button>`
        : `<a class="play-analysis" href="${h(s.href)}" target="_blank" rel="noopener noreferrer">${label}</a>`;
      const caption = item
        ? item.path
          ? `<a class="text-link" href="${h(item.path)}">${h(item.name)} ${icon('arrow-right', 14)}</a>`
          : h(item.name)
        : '';
      return `<article class="analysis-row">${action}
      ${own ? `<div class="analysis-options">${ib('pencil', 'Edit ' + title, 'data-edit-link="' + i + '"', 16)}${ib('trash-2', 'Remove ' + title, 'data-remove-link="' + i + '"', 16)}</div>` : ''}
      <div class="attached-links">${showTargets && caption ? `<span>${caption}</span>` : ''}${canPlay ? providerLink(s, 'YouTube') : ''}</div></article>`;
    })
    .join('');
  for (const b of $$('[data-edit-link]', root))
    b.onclick = () => {
      const row = rows[b.dataset.editLink];
      editor([scope(row.target, resolve?.(row.target)?.name || 'My videos')], row, back);
    };
  for (const b of $$('[data-remove-link]', root))
    b.onclick = () => removeVideo(rows[b.dataset.removeLink], back);
  for (const b of $$('[data-play-link]', root))
    b.onclick = () => play(rows[b.dataset.playLink], source || b);
}
function showAttached(item, b) {
  const rows = state().all.filter((v) => v.target === item.target);
  if (!rows.length) {
    editor([item]);
    return;
  }
  const back = () =>
    state().all.some((r) => r.target === item.target) ? showAttached(item, b) : close();
  const root = modal(
    'Videos',
    `<p>${h(visibleName(item))}</p><div data-video-rows></div>
    <div class="analysis-library">${myButton} ${button('data-another', 'plus', 'Add video', 'control')}</div>`,
    'video-dialog',
  );
  renderRows($('[data-video-rows]', root), rows, { source: b, back, resolve: () => item });
  $('[data-another]', root).onclick = () => editor([item], null, back);
}
function refreshLabels(root = document) {
  const counts = new Map();
  for (const v of state().all) counts.set(v.target, (counts.get(v.target) || 0) + 1);
  for (const b of $$('[data-analysis]', root)) {
    const n = counts.get(b.dataset.analysis) || 0;
    const text = n ? n + (n === 1 ? ' video' : ' videos') : 'Add video';
    $('span', b).textContent = text;
    b.classList.toggle('has-videos', n > 0);
    const accessible = text + ' · ' + b.dataset.subject;
    b.setAttribute('aria-label', accessible);
    b.title = accessible;
  }
}

async function chooseOpening(back) {
  const root = modal(
    'Choose an opening',
    `<label class="video-pick">Opening, ECO or moves<input class="field" autofocus type="search" placeholder="Try Najdorf, B90 or 1.e4 c5" maxlength="300"></label>
    <div class="video-picks"><p class="loading">Loading openings…</p></div>`,
    'video-dialog',
  );
  const input = $('.video-pick input', root);
  const results = $('.video-picks', root);
  try {
    const data = await catalog();
    if (!results.isConnected) return;
    const index = searchIndex(data);
    function update() {
      const matches = findMatches(data, index, input.value.trim(), 24);
      results.innerHTML =
        matches
          .map(
            (o, index) =>
              `<button class="menu-link" data-destination="${index}"><span class="code">${h(o.eco)}</span> <span>${h(o.title)}</span> ${icon('chevron-right', 16)}</button>`,
          )
          .join('') || '<p>No matching opening. Try a different name or move order.</p>';
      for (const b of $$('[data-destination]', results))
        b.onclick = () => {
          const item = matches[b.dataset.destination];
          const original = data.byId.get(item.id);
          const other = original.lines[0].u !== item.lines[0].u;
          const isCode = other && data.codes[item.eco]?.line.u === item.lines[0].u;
          const target =
            other && !isCode
              ? 'line:' + item.lines[0].u
              : 'opening:' + (isCode ? item.eco : item.covered || item.id);
          editor([scope(target, item.title)], null, back);
        };
    }
    input.oninput = update;
    input.onkeydown = (e) => {
      if (e.key === 'Enter' && !e.isComposing) $('[data-destination]', results)?.click();
    };
    update();
  } catch {
    failed(results, 'The opening list couldn’t load.', () => chooseOpening(back));
  }
}

function exportLinks(rows) {
  const file = new Blob([JSON.stringify({ version: 1, videos: rows }, null, 2) + '\n'], {
    type: 'application/json',
  });
  const link = document.createElement('a');
  link.href = URL.createObjectURL(file);
  link.download = 'analysis-videos.json';
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 3000);
}
async function previewImport(file, root) {
  try {
    if (file.size > 4 * 1024 * 1024) throw Error('Choose a file smaller than 4 MB.');
    const rows = videoFile(JSON.parse(await file.text()));
    const resolve = await destinations(rows);
    if (!root.isConnected || !dialog.open) return;
    if (rows.some((r) => !resolve(r.target)))
      throw Error('A destination in this file is missing or illegal. No videos were imported.');
    const existing = state().privateLinks;
    const count = mergeVideos(existing, rows).length - existing.length;
    if (!count) throw Error('No new links to import.');
    const view = modal(
      'Import video links',
      `<p>Add ${count} ${count === 1 ? 'video' : 'videos'} to this browser? Existing links and their timings stay unchanged.</p>
      <div class="video-warning" role="alert" hidden></div><div class="dialog-actions">
      <button type="button" class="secondary" data-cancel>Cancel</button>${button('data-accept-import', 'plus', 'Import', 'primary')}</div>`,
    );
    $('[data-cancel]', view).onclick = myVideos;
    $('[data-accept-import]', view).onclick = () => {
      try {
        const n = importVideos(rows);
        myVideos();
        toast(n + (n === 1 ? ' link imported' : ' links imported'));
      } catch (e) {
        report(view, e.message);
      }
    };
  } catch (e) {
    report(
      root,
      e instanceof SyntaxError ? 'Choose a ChessEver video links JSON file.' : e.message,
    );
  }
}
async function myVideos() {
  stop();
  board?.stop();
  const rows = state().privateLinks;
  const root = modal(
    'My videos',
    `<div id="personal-video-list">
    <p class="private-note">${icon('lock-keyhole', 16)} Private to this browser. Export links to keep a copy or import them on another device.</p>
    <div class="my-video-tools">
      ${button('data-choose-opening', 'plus', 'Add video', 'control')}
      ${button('data-import-links', 'book-open', 'Import')}
      ${rows.length ? button('data-export-links', 'download', 'Export links') : ''}
      <input type="file" hidden accept=".json,application/json" aria-label="Video links file">
    </div><div class="video-warning" role="alert" hidden></div>
    <div data-video-rows></div></div>`,
    'video-dialog',
  );
  const list = $('#personal-video-list', root);
  $('[data-choose-opening]', list).onclick = () => chooseOpening(myVideos);
  const upload = $('input[type=file]', list);
  $('[data-import-links]', list).onclick = () => upload.click();
  upload.onchange = () => {
    if (upload.files[0]) previewImport(upload.files[0], list);
    upload.value = '';
  };
  if (!rows.length) {
    $('[data-video-rows]', list).innerHTML = empty(
      'No saved videos yet. Choose an opening or attach a link from its board.',
      '',
      'video',
    );
    return;
  }
  $('[data-export-links]', list).onclick = () => exportLinks(state().privateLinks);
  let resolve;
  try {
    resolve = await destinations(rows);
  } catch {
    report(list, 'Some opening names could not load. Your videos are still saved.');
  }
  if (list.isConnected)
    renderRows($('[data-video-rows]', list), rows, { back: myVideos, resolve, showTargets: true });
}

export async function renderLibraryVideos(container) {
  stop();
  if (container.hidden) return;
  const rows = state().all;
  if (!rows.length) {
    container.innerHTML = `<div class="first-video">
      <span class="video-emblem">${icon('video', 23)}</span>
      <div><h3>No videos attached yet</h3>
      <p>Choose an opening and paste a video link. You can also add one directly to a line or game.</p>
      <div>${addButton}${myButton}</div></div></div>`;
    return;
  }
  container.innerHTML = `<div class="analysis-library"><h3>Attached videos</h3>${myButton}${button('data-pick-opening', 'plus', 'Add video', 'control')}</div>
    <div data-video-rows><p class="loading">Loading videos…</p></div>`;
  const list = $('[data-video-rows]', container);
  let resolve;
  try {
    resolve = await destinations(rows);
  } catch {
    toast('Some opening names could not load.');
  }
  if (list.isConnected) renderRows(list, rows, { resolve, showTargets: true });
}
function renderOpening() {
  const root = $('[data-opening-videos]');
  if (!root || !study) return;
  const choices = openingOptions();
  const lookup = new Map(choices.map((o) => [o.target, o]));
  const rows = state().all.filter((r) => lookup.has(r.target));
  // The video line shows them. The tab is only for a link that names it.
  $('[data-tab="videos"]').hidden = study.tab !== 'videos';
  if (study.tab !== 'videos') return;
  const c = choices[0];
  if (!rows.length) {
    root.innerHTML = `<div class="first-video compact"><span class="video-emblem">${icon('video', 21)}</span>
      <div><h3>No videos attached yet</h3><p>${c ? `Add a link to ${h(c.name)} or choose one of its lines.` : 'Play a move or choose an opening to add a link.'} Your links stay in this browser.</p></div></div>`;
    return;
  }
  renderRows(root, rows, {
    source: $('[data-add-analysis]'),
    resolve: (key) => lookup.get(key),
    showTargets: true,
  });
}
function updateBoardVideos() {
  paintBar();
  if (player && selection.dock) {
    // A game's own video closes with the game.
    const { target } = selection.row;
    if (target.startsWith('game:') && study.games.target?.target !== target) stop();
  } else if (player) {
    const b = selection.source;
    if (selection.tab !== study?.tab || !b?.isConnected || b.closest('[hidden]')) stop();
  }
  renderOpening();
}
export function setupVideoLinks(boardInstance, studyInstance) {
  board = boardInstance;
  study = studyInstance;
  placeBar();
  for (const query of [roomy, phone]) query.addEventListener('change', placeBar);
  on('[data-add-video]', () => editor([barTarget()]));
  on('[data-bar-video]', (b) => {
    const row = barRows[b.dataset.barVideo];
    if (selection && videoId(selection.row) === videoId(row)) {
      stop();
      paintBar();
    } else play(row, b);
  });
  on('[data-my-videos]', myVideos);
  on('[data-pick-opening]', () => chooseOpening(close));
  on('[data-add-analysis]', () => editor(openingOptions()));
  on('[data-analysis]', (b) => {
    board?.stop();
    showAttached(scope(b.dataset.analysis, b.dataset.subject), b);
  });
  window.addEventListener('videoschanged', () => {
    stop();
    refreshLabels();
    paintBar();
    renderOpening();
    const container = $('#video-collection');
    if (container && !container.hidden) renderLibraryVideos(container);
    if (dialog.open && $('#personal-video-list')) myVideos();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) stop();
  });
  window.addEventListener('pagehide', stop);
  window.addEventListener('hashchange', stop);
  // Board changes and tab switches may replace the selected game.
  // Never keep a hidden player running on the previous selection.
  if (!board) return;
  refreshLabels();
  if (study) {
    study.onVideoContext = updateBoardVideos;
    board.watch(() => queueMicrotask(updateBoardVideos));
    updateBoardVideos();
  }
}
