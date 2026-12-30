import { escape as h, icon, ib, host, moveText, words, fileMode } from './format.mjs';
import {
  searchIndex,
  codeResult,
  findMatches,
  correction,
  resultLink,
  resultType,
  levels,
  styles,
  filtered,
  activeFilters,
  renderCards,
  resultCount,
  dailyTrap,
  trapGallery,
  trapGroups,
  openingGroups,
  openingSections,
} from './library.mjs';
import { answer } from './questions.mjs';
import {
  $,
  $$,
  on,
  modal,
  dialog,
  toast,
  read,
  save,
  catalog,
  page,
  positions,
  choices,
  empty,
  failed,
  activeGroup,
  label,
  isTyping,
} from './ui.mjs';

import { asKey, parseMoves, searchPosition, positionResult } from './position-search.mjs';
import { scopes, records, findStudies, studyResults } from './study-search.mjs';
import { renderLibraryVideos } from './analysis-videos.mjs';

let bookmarks = new Set(read('saved', []));
let lookup;
export function refreshSaved() {
  for (const b of $$('.saved-trigger')) {
    const count = $('b', b);
    count.hidden = !bookmarks.size;
    count.textContent = bookmarks.size;
    b.classList.toggle('filled', bookmarks.size > 0);
  }
  for (const b of $$('[data-save]')) {
    const saved = bookmarks.has(b.dataset.save);
    b.setAttribute('aria-pressed', String(saved));
    const name =
      (b.matches('.card-save')
        ? (b.dataset.saveName ??= b.title.replace(/^Save /, ''))
        : page.title) || 'opening';
    label(b, (saved ? 'Unsave ' : 'Save ') + name);
  }
}
function savedList(data) {
  const nodes = Array.from(bookmarks, (id) => {
    if (!Object.hasOwn(data.codes, id)) return data.byId.get(id);
    const match = data.codes[id];
    return { ...codeResult(data.byId.get(match.id), id, match.line), id };
  })
    .filter(Boolean)
    .reverse();
  if (!nodes.length)
    return empty(
      'Save an opening with the heart beside its name.',
      `<a class="text-link" href="/openings">Browse openings ${icon('arrow-right', 16)}</a>`,
      'heart',
    );
  return (
    `<p>Saved in this browser</p>` +
    nodes
      .map((o, i) => {
        const remove = `Remove ${resultType(o)} ${o.eco} · ${o.title}`;
        return `<div class="saved-row">${resultLink(o, i)}${ib('x', remove, `data-remove="${o.id}"`, 16)}</div>`;
      })
      .join('')
  );
}
function drawSaved(content, data) {
  const focus = document.activeElement;
  const row = focus?.closest('.saved-row');
  const held = row && content.contains(row);
  const index = held ? $$('.saved-row', content).indexOf(row) : -1;
  const key = held && $('[data-remove]', row).dataset.remove;
  content.innerHTML = savedList(data);
  if (!held) return;
  // Keep focus on the same opening on a tab sync. If the row was removed,
  // choose the next link, so a second key press cannot remove another item.
  const rows = $$('.saved-row', content);
  const same = rows.find((r) => $('[data-remove]', r).dataset.remove === key);
  const target = same || rows[Math.min(index, rows.length - 1)];
  const selector = same && focus.matches('[data-remove]') ? '[data-remove]' : 'a';
  $(selector, target || content)?.focus();
}
async function showSaved() {
  modal(
    'Saved openings',
    `<button type="button" class="menu-link saved-videos" data-my-videos>${icon('video', 18)} My videos ${icon('chevron-right', 16)}</button>
    <div id="saved-list" class="loading">Looking up your openings…</div>`,
  );
  const content = $('#saved-list');
  try {
    const data = await catalog();
    if (!content.isConnected) return;
    content.classList.remove('loading');
    drawSaved(content, data);
    on(
      '[data-remove]',
      (b) => {
        toggleSaved(b.dataset.remove);
        drawSaved(content, data);
      },
      'click',
      content,
    );
  } catch {
    content.classList.remove('loading');
    failed(content, 'Your openings are still saved, but the list couldn’t load.', showSaved);
  }
}
function toggleSaved(id) {
  bookmarks = new Set(read('saved', [...bookmarks]));
  const action = bookmarks.has(id) ? 'Removed from saved' : 'Opening saved';
  if (bookmarks.has(id)) bookmarks.delete(id);
  else bookmarks.add(id);
  const stored = save('saved', Array.from(bookmarks));
  refreshSaved();
  toast(stored ? action : action + ' for this visit only');
}
function finder(value = '', scope = 'openings') {
  modal(
    '',
    `<div class="finder-field">${icon('search', 22)}
    <label class="sr-only" id="modal-label" for="finder-input">Search openings</label>
    <input id="finder-input" type="text" autofocus autocomplete="off" autocapitalize="off" spellcheck="false" maxlength="20000" placeholder="Name, ECO, moves or FEN" value="${h(value)}" aria-controls="results">
    ${ib('x', 'Close search', 'data-close', 19)}</div>
    <div class="search-scopes" role="group" aria-label="Search in">
      ${Object.entries(scopes)
        .map(([key, [label]]) => `<button type="button" data-find="${key}">${label}</button>`)
        .join('')}
    </div>
    <div id="results" class="finder-options"><div class="loading">Loading openings…</div></div>
    <div class="finder-footer"><span><kbd>↑</kbd><kbd>↓</kbd> Navigate</span><span><kbd>Enter</kbd> Open</span><span><kbd>Esc</kbd> Close</span></div>`,
    'finder',
  );
  const results = $('#results'),
    input = $('#finder-input');
  let data,
    entered = false,
    generation = 0,
    limit = 30,
    selected = 0;
  function changeScope(next) {
    scope = next;
    input.placeholder = scopes[scope][1];
    $('#modal-label').textContent = 'Search ' + scopes[scope][0].toLowerCase();
    activeGroup('[data-find]', 'find', next);
  }
  changeScope(scope);
  const display = async (append = false) => {
    const ticket = ++generation;
    selected = 0;
    if (!append) limit = 30;
    if (!data) return;
    // A whole game can be pasted. Nobody types a name this long.
    const pasted = input.value.trim();
    const query = pasted.slice(0, 512);
    const played = parseMoves(pasted);
    if (scope !== 'openings') {
      const y = append ? results.scrollTop : 0;
      try {
        if (!append) results.innerHTML = '<div class="loading">Searching…</div>';
        const items = await records(data);
        if (ticket !== generation || !results.isConnected) return;
        results.innerHTML = studyResults(findStudies(items, query), limit);
        results.scrollTop = y;
        if (append) {
          select(limit - 30);
          $('[data-result].on', results)?.focus({ preventScroll: true });
        }
      } catch {
        if (ticket === generation)
          failed(results, 'The search list couldn’t load.', () => display());
      }
      return;
    }
    const fen = /^[prnbqk1-8]+\/[prnbqk1-8/]+/i.test(query);
    const key = fen ? asKey(query) : '';
    // "How to beat the London" and "best opening for black" are questions.
    const asked = fen || played ? null : answer(data, lookup, query, 30);
    // "???" has no letter to look for.
    const blank = query && !played && !/[\p{L}\p{N}]/u.test(query);
    let list = fen || blank ? [] : asked?.list || findMatches(data, lookup, query, 30);
    // A slip of the keyboard, "sicilain", still finds what was meant.
    const meant = !fen && !blank && !list.length && !played ? correction(lookup, query) : '';
    if (meant) list = findMatches(data, lookup, meant, 30);
    if (fen) {
      if (!key) {
        results.innerHTML = empty(
          'Paste a complete FEN with the side to move and castling rights.',
        );
        return;
      }
      results.innerHTML = '<div class="loading">Looking up this position…</div>';
      try {
        const table = await positions();
        if (ticket !== generation || !results.isConnected) return;
        const hit = positionResult(data, table, key);
        if (hit) list.push(hit);
        else {
          results.innerHTML = empty(
            'This position is outside the opening library. Try a position from earlier in the game.',
          );
          return;
        }
      } catch {
        if (ticket !== generation) return;
        failed(results, 'The position index couldn’t load. You can search by name or moves.', () => display());
        return;
      }
    } else {
      if (played && list[0]?.lines[0].u !== played.u) {
        const hit = searchPosition(data, played.k, played);
        const duplicate = list.findIndex((o) => o.id === hit.id);
        if (duplicate >= 0) list.splice(duplicate, 1);
        list.unshift(hit);
        // Past the last name: the opening that the game came from goes first.
        const known = !hit.id && played.path.findLast((p) => data.boards.has(p.k));
        if (known) list.unshift(searchPosition(data, known.k, known));
      }
    }
    selected = 0;
    const caption = fen
      ? 'Exact position'
      : asked
      ? h(asked.caption)
      : meant && list.length
        ? `Results for “${h(meant)}”`
        : query
        ? list.length >= 30
          ? 'Top matches'
          : list.length + (list.length === 1 ? ' match' : ' matches')
        : 'Popular openings';
    results.innerHTML = list.length
      ? `<div class="finder-caption" role="status">${caption}</div>` +
        list.map((o, i) => resultLink(o, i, i === 0 ? 'on' : '')).join('')
      : empty(
          'No openings found. Try “Sicilian”, “B90” or “1.e4 c5”.',
          `<a class="text-link" href="${host}/search">Search players and games on ChessEver ${icon('arrow-right', 16)}</a>`,
          'search',
        );
    results.scrollTop = 0;
    // Enter was quicker than the list.
    if (entered) $('[data-result].on', results)?.click();
  };
  function select(index, scroll = false) {
    const nodes = $$('[data-result]', results);
    if (!nodes.length) return;
    nodes[selected]?.classList.remove('on');
    selected = (index + nodes.length) % nodes.length;
    nodes[selected].classList.add('on');
    if (scroll) nodes[selected].scrollIntoView({ block: 'nearest' });
  }
  on('[data-result]', (b) => select(+b.dataset.result), 'pointermove', results);
  const switchTo = (next) => {
    changeScope(next);
    input.focus();
    display();
  };
  on('[data-find]', (b) => switchTo(b.dataset.find), 'click', $('.search-scopes'));
  on(
    '[data-more-hits]',
    () => {
      limit += 30;
      display(true);
    },
    'click',
    results,
  );
  on(
    '[data-empty-query]',
    () => {
      input.value = '';
      input.focus();
      display();
    },
    'click',
    results,
  );
  // A game from a file: only its moves go into the field.
  input.addEventListener('paste', (e) => {
    const text = e.clipboardData?.getData('text') || '';
    const game = /[\n[{(;]/.test(text) && parseMoves(text);
    if (!game) return;
    e.preventDefault();
    input.value = moveText(words(game.s));
    display();
  });
  input.addEventListener('input', () => display());
  input.addEventListener('keydown', (e) => {
    if (e.isComposing) return;
    entered = e.key === 'Enter' && !data;
    if (e.key === 'Enter') {
      e.preventDefault();
      $('[data-result].on', results)?.click();
    } else if (['ArrowDown', 'ArrowUp'].includes(e.key)) {
      e.preventDefault();
      select(selected + (e.key === 'ArrowDown' ? 1 : -1), true);
    }
  });
  const load = () =>
    catalog()
      .then((book) => {
        if (!results.isConnected) return;
        data = book;
        if (!lookup) lookup = searchIndex(data);
        return display();
      })
      .catch(() => failed(results, 'The search couldn’t load.', load));
  load();
}
function shortcuts() {
  const list = [
    ['Search openings', '/', 'Ctrl K'],
    ['Keyboard shortcuts', '?'],
    ['Previous or next move', '←', '→'],
    ['First or last position', 'Home', 'End'],
    ['Play or pause', 'Space'],
    ['Flip board', 'F'],
    ['Return to the opening', 'R'],
    ['Toggle analysis', 'E'],
    ['Undo drawing', 'Z'],
    ['Clear selection or close', 'Esc'],
  ];
  modal(
    'Keyboard shortcuts',
    list
      .map(
        ([action, ...keys]) =>
          `<div class="option"><span>${action}</span><span>${keys.map((k) => `<kbd>${k}</kbd>`).join('')}</span></div>`,
      )
      .join('') +
      `<p class="help-note">Use arrow keys to move between squares and Enter to select. Hold the right mouse button and drag to draw an arrow, or right-click a square to circle it. A left click clears them. Use Shift for red, Alt for blue or Ctrl for amber.</p>`,
  );
}
export function navigation() {
  const rail = $('[data-rail]');
  const room = matchMedia('(min-width: 1130px)'),
    wide = matchMedia('(min-width: 1500px)');
  function resizeRail() {
    // As on the rest of the site: open on a wide window, until someone picks.
    const expanded = room.matches && read('sidebar', wide.matches);
    const narrow = !room.matches;
    document.documentElement.classList.toggle('rail-wide', expanded);
    rail.setAttribute('aria-expanded', String(expanded));
    label(rail, narrow ? 'Open site navigation' : expanded ? 'Collapse sidebar' : 'Expand sidebar');
    rail.innerHTML = icon(expanded ? 'menu-open' : 'menu', 19);
  }
  function siteMenu(mobile) {
    const row = (a) =>
      `<a href="${a.getAttribute('href')}" class="menu-link">${a.innerHTML} ${icon('chevron-right', 17)}</a>`;
    const account = $('[data-account]');
    const links = $$('.site-link').filter((a) => a !== account);
    const here = links.find((a) => a.hasAttribute('aria-current'));
    modal(
      'ChessEver',
      row(account) +
        (mobile
          ? `${row(here)}<a href="/openings/explore" class="menu-link">${icon('board', 19)}<span>Start from move one</span> ${icon('chevron-right', 17)}</a>
      <button class="menu-link" data-saved>${icon('heart', 19)}<span>Saved openings</span> ${icon('chevron-right', 17)}</button>
      <div class="menu-site">${links
        .filter((a) => a !== here)
        .map((a) => a.outerHTML)
        .join('')}</div>`
          : links.map(row).join('')),
    );
  }
  function toggleRail() {
    if (!room.matches) return siteMenu(false);
    save('sidebar', !document.documentElement.classList.contains('rail-wide'));
    resizeRail();
  }
  resizeRail();
  room.addEventListener('change', resizeRail);
  wide.addEventListener('change', resizeRail);
  on('[data-rail]', toggleRail);
  refreshSaved();
  on('[data-save]', (b) => toggleSaved(b.dataset.save));
  on('[data-search]', (b) => finder(b.dataset.search, b.dataset.scope));
  on('[data-saved]', showSaved);
  on('[data-shortcuts]', shortcuts);
  on('[data-menu]', () => siteMenu(true));
  document.addEventListener('keydown', (e) => {
    if (e.defaultPrevented || isTyping(e.target) || dialog.open || e.altKey || e.isComposing)
      return;
    if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === 'f') {
      e.preventDefault();
      window.location.assign('https://chessever.com/search');
    } else if (
      (e.ctrlKey || e.metaKey) &&
      e.key.toLowerCase() === 'b' &&
      matchMedia('(min-width:861px)').matches
    ) {
      e.preventDefault();
      toggleRail();
    } else if (e.key === '/' || ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k')) {
      e.preventDefault();
      finder();
    } else if (e.key === '?') {
      e.preventDefault();
      shortcuts();
    }
  });
  function sync(e) {
    if (e.key && e.key !== 'chess.openings.saved') return;
    bookmarks = new Set(read('saved', e.type === 'storage' ? [] : [...bookmarks]));
    refreshSaved();
    const list = $('#saved-list');
    if (list && dialog.open)
      catalog()
        .then((data) => {
          if (list.isConnected && dialog.open) drawSaved(list, data);
        })
        .catch(() => {});
  }
  window.addEventListener('storage', sync);
  window.addEventListener('pageshow', sync);
  const warm = () => catalog().catch(() => {});
  $('[data-search]').addEventListener('pointerenter', warm, { once: true });
  if (!navigator.connection?.saveData)
    (window.requestIdleCallback || ((cb) => setTimeout(cb, 180)))(warm);
}
export function library() {
  const sort = $('#sort-by');
  let params;
  // Anything else in the address comes from a newsletter or an advert.
  const own = ['show', 'move', 'sort', 'level', 'style', 'wins', 'group', 'traps', 'videos'];
  const param = (q, values, def = '') => (values.includes(params.get(q)) ? params.get(q) : def);
  const state = {};
  // Popular shows a few picks. The other choices show the full list.
  let showing, limit;
  // The address holds the view, also when Back returns to it.
  function restore() {
    params = new URLSearchParams(location.search);
    limit = Math.max(24, Math.min(495, Number(history.state?.limit) || 24));
    showing =
      params.get('show') === 'traps'
        ? 'traps'
        : own.some((key) => params.has(key)) || location.hash === '#directory'
          ? 'all'
          : 'popular';
    Object.assign(state, {
      move: param(
        'move',
        $$('[data-first]').map((b) => b.dataset.first),
      ),
      sort: param(
        'sort',
        $$('option', sort).map((o) => o.value),
        'start',
      ),
      level: param('level', ['0', '1', '2']),
      style: param('style', styles),
      wins: param('wins', ['w', 'b']),
      group: params.get('group') || '',
      tactics: params.get('traps') === '1',
      videos: params.get('videos') === '1',
    });
  }
  restore();
  const grid = $('#cards'),
    sections = $('#opening-sections'),
    chips = $('#families');
  function sync() {
    const url = new URL(location.href);
    for (const [k, v] of Object.entries({
      ...state,
      tactics: undefined,
      show: showing === 'popular' ? '' : showing,
      wins: showing === 'traps' ? state.wins : '',
      group: state.group,
      lessons: '',
      videos: state.videos ? '1' : '',
      traps: state.tactics ? '1' : '',
    })) {
      if (!v || v === 'start') url.searchParams.delete(k);
      else url.searchParams.set(k, v);
    }
    history.replaceState({ limit }, '', url);
  }
  const main = $('.library');
  // Another view is a new step in the history, with the place in this one.
  function step() {
    history.replaceState({ limit, y: Math.round(scrollY) }, '', location.href);
    history.pushState({ limit: 24 }, '', location.href);
  }
  function paintShowing() {
    main.dataset.showing = showing;
    activeGroup('.segmented [data-show]', 'show', showing);
  }
  async function paint(reset = true) {
    if (reset) limit = 24;
    sync();
    paintShowing();
    activeGroup('[data-first]', 'first', state.videos ? null : state.move);
    if (showing === 'traps') {
      const found = page.traps.filter(
        (t) =>
          (!state.move || t.first === state.move) && (!state.wins || t.win === state.wins),
      );
      const groups = trapGroups(found);
      if (!groups.some(([name]) => name === state.group)) state.group = '';
      const list = state.group ? found.filter((t) => t.group === state.group) : found;
      const chip = (name, label, n) =>
        `<button type="button" class="chip" data-trap-group="${h(name)}" aria-pressed="${name === state.group}">${h(label)} <small>${n}</small></button>`;
      $('#trap-groups').innerHTML =
        chip('', 'All traps', found.length) +
        groups.map(([name, traps]) => chip(name, name, traps.length)).join('');
      $('#trap-tiles').innerHTML = trapGallery(list);
      activeGroup('[data-wins]', 'wins', state.wins);
      $('#trap-total').textContent = list.length + (list.length === 1 ? ' trap' : ' traps');
      return;
    }
    if (showing !== 'all') return;
    $('[data-videos]').setAttribute('aria-pressed', String(state.videos));
    $('[data-videos]').classList.toggle('on', state.videos);
    sort.value = state.sort;
    $('#sort-text').textContent = sort.selectedOptions[0].textContent;
    sort.closest('label').title = 'Sort by ' + sort.selectedOptions[0].textContent;
    const filters = activeFilters(state),
      chosen = $('#chosen-filters');
    chosen.hidden = !filters.length;
    chosen.innerHTML = `<span>${filters.map(h).join(' · ')}</span><button class="link-button" data-clear-filters>Clear filters ${icon('x', 14)}</button>`;
    $('[data-lib-filters]').classList.toggle('on', !!filters.length);
    const videos = $('#video-collection');
    videos.hidden = !state.videos;
    for (const el of [grid, sections, chips]) el.hidden = state.videos;
    $('.more-guides').hidden = state.videos;
    $('.library-body').classList.toggle('video-view', state.videos);
    renderLibraryVideos(videos);
    if (state.videos) return;
    try {
      const book = await catalog(),
        found = filtered(book.items, state),
        action = state.tactics ? 'traps' : '';
      const groups = openingGroups(found);
      if (!groups.some(([name]) => name === state.group)) state.group = '';
      sync();
      const chip = (name, label, n) =>
        `<button type="button" class="chip" data-family="${h(name)}" aria-pressed="${name === state.group}">${h(label)} <small>${n}</small></button>`;
      chips.innerHTML =
        chip('', 'All openings', found.length) +
        groups.map(([name, all]) => chip(name, name, all.length)).join('');
      const chosen = groups.filter(([name]) => name === state.group);
      const list = state.group ? filtered(chosen[0][1], state) : found;
      // By opening: a first look at each one, or all of the one that is chosen.
      const byOpening = state.sort === 'start' && list.length > 0;
      sections.hidden = !byOpening;
      grid.hidden = byOpening;
      const across = Math.max(1, Math.floor((main.clientWidth - 48) / 314));
      sections.innerHTML = byOpening
        ? openingSections(
            state.group ? chosen : groups,
            state.group ? Infinity : across === 1 ? 4 : across === 2 || across === 3 ? 6 : across * 2,
            action,
          )
        : '';
      grid.innerHTML = byOpening ? '' : renderCards(list, limit, action);
      refreshSaved();
      $('#lib-total').textContent = byOpening
        ? resultCount(list.length)
        : Math.min(limit, list.length) + ' of ' + resultCount(list.length);
      $('.more-guides').hidden = false;
      $('.more-guides').classList.toggle('sr-only', byOpening || !list.length);
      chips.hidden = !found.length;
      $('[data-more-guides]').hidden = byOpening || limit >= list.length;
    } catch {
      sections.hidden = false;
      grid.hidden = $('.more-guides').hidden = true;
      failed(sections, 'The openings couldn’t load. The A to Z list below still works.', () => paint(false));
    }
  }
  function filters() {
    const current = {
      level: state.level,
      style: state.style,
      tactics: state.tactics,
    };
    const form = modal(
      'Filter openings',
      `<form id="filters">
      ${choices('level', 'Recommended level', [['', 'Any'], ...levels.map((l, i) => [i, l])], current.level)}
      ${choices('style', 'Playing style', [['', 'Any'], ...styles], current.style)}
      <label class="option check-option">Includes an opening trap<input type="checkbox" name="tactics" ${current.tactics ? 'checked' : ''}></label>
      <div class="dialog-actions"><button type="button" class="link-button" data-clear-filters>Reset</button>
      <button class="primary" type="submit" id="apply-library">Apply filters</button></div>
      </form>`,
    ).querySelector('form');
    function fields() {
      const values = new FormData(form);
      return {
        style: values.get('style'),
        level: values.get('level'),
        tactics: !!values.get('tactics'),
        videos: false,
      };
    }
    const count = async () => {
      try {
        const book = await catalog();
        $('#apply-library', form).textContent =
          'Show ' + resultCount(filtered(book.items, { ...state, ...fields() }).length);
      } catch {}
    };
    count();
    form.addEventListener('change', count);
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      Object.assign(state, fields());
      dialog.close();
      paint();
    });
  }
  // A different trap each day. The page itself is static.
  if (page.traps?.length) {
    const today = Math.floor((Date.now() - new Date().getTimezoneOffset() * 60000) / 864e5);
    // Short ones only, so the text always fits beside the board.
    const traps = page.traps.filter((t) => t.name.length < 23 && t.hook.length < 58);
    $('#daily-traps').innerHTML = [0, 1, 2]
      .map((n) => dailyTrap(traps[(today + n * Math.floor(traps.length / 3)) % traps.length]))
      .join('');
  }
  on('[data-show]', (b) => {
    if (showing !== b.dataset.show) step();
    showing = b.dataset.show;
    Object.assign(state, {
      sort: 'start',
      move: '',
      wins: '',
      group: '',
      videos: false,
      level: '',
      style: '',
      tactics: false,
    });
    paint();
    scrollTo({ top: 0, behavior: 'instant' });
  });
  on('[data-wins]', (b) => {
    state.wins = b.dataset.wins;
    paint();
  });
  on('[data-family]', async (b) => {
    const chip = b.matches('.chip');
    if (state.group !== b.dataset.family) step();
    state.group = b.dataset.family;
    await paint();
    if (chip) $('[aria-pressed="true"]', chips)?.focus({ preventScroll: true });
    else {
      const heading = $('h2', sections);
      heading.tabIndex = -1;
      heading.focus({ preventScroll: true });
      scrollTo({ top: 0, behavior: 'instant' });
    }
  });
  on('[data-trap-group]', (b) => {
    if (state.group !== b.dataset.trapGroup) step();
    state.group = b.dataset.trapGroup;
    paint();
    $('#trap-groups [aria-pressed="true"]')?.focus({ preventScroll: true });
  });
  on('[data-first]', (b) => {
    state.move = b.dataset.first;
    state.videos = false;
    paint();
  });
  on('[data-lib-filters]', filters);
  on('[data-videos]', () => {
    state.videos = !state.videos;
    paint();
  });
  on('[data-more-guides]', async (b) => {
    const prev = limit;
    limit += 48;
    await paint(false);
    if (b.matches(':focus-visible') || b.hidden)
      grid.children[prev]?.querySelector('a')?.focus({ preventScroll: true });
  });
  on('[data-clear-filters]', (b) => {
    if (b.closest('.no-results')) state.move = '';
    Object.assign(state, {
      level: '',
      style: '',
      tactics: false,
      videos: false,
    });
    dialog.close();
    paint();
  });
  sort.addEventListener('change', () => {
    state.sort = sort.value;
    paint();
  });
  // Back from an opening returns to the same place in a list that is built here.
  addEventListener(
    'click',
    (e) => {
      if (e.target.closest?.('.library a[href]'))
        history.replaceState({ limit, y: Math.round(scrollY) }, '', location.href);
    },
    true,
  );
  function open() {
    const place = Number(history.state?.y) || 0;
    const ready = own.some((key) => params.has(key)) || limit > 24 ? paint(false) : paintShowing();
    Promise.resolve(ready).then(() => {
      if (!place) return;
      scrollTo({ top: place, behavior: 'instant' });
      history.replaceState({ limit }, '', location.href);
    });
  }
  open();
  if (!fileMode)
    window.addEventListener('popstate', () => {
      if (location.hash === '#directory') return;
      restore();
      open();
    });
  const openDirectory = () => {
    if (location.hash !== '#directory') return;
    showing = 'all';
    paintShowing();
    $('#directory').open = true;
  };
  openDirectory();
  window.addEventListener('hashchange', openDirectory);
}
