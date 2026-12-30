import { breakdown } from './breakdown.mjs';
import {
  assets,
  icon,
  escape as h,
  refPath,
  lastName,
  positionTitle,
  rowsHtml,
  num,
  words,
  fmtInt,
  fileMode,
} from './format.mjs';
import {
  $,
  $$,
  on,
  modal,
  dialog,
  page,
  catalog,
  readJSON,
  choices,
  selector,
  empty,
  relativeTime,
} from './ui.mjs';
import { knownPosition, nextPositions } from './chess.mjs';
import { gameTable, ghostRows, waiting, locked } from './game-list.mjs';
import { listGames, modelsFor, modelRow } from './games.mjs';
import { me, access, onAccount, readMember } from './account.mjs';

const speeds = { CLASSICAL: 'Classical', RAPID: 'Rapid', BLITZ: 'Blitz' };
const ratingOptions = [1800, 2000, 2200, 2400, 2500, 2600, 2700];
// The app's free limit, in half-moves. Past it the lists are Premium.
const free = 20;
const door = (seq) => (words(seq).length > free ? access() : 'open');
const countLabel = (n) => fmtInt(n) + ' game' + (n === 1 ? '' : 's');
const memo = new Map();
// A move that ten games or more have played is theory, as in the app. So are
// the guide's own lines and every position with a name.
const replies = new Map();
// Lists with fewer than ten games of strong players.
const rare = new Set();
const common = 200000;
export async function isTheory(line) {
  const path = line.u + ' ';
  if ([page.line, ...(page.main || [])].some((l) => l && (l.u + ' ').startsWith(path))) return true;
  const { last } = line;
  if (replies.get(line.prefix.slice(0, -1).join(' '))?.some((r) => r.u === last && r.n >= 10))
    return true;
  const { now } = line;
  return !!knownPosition(await catalog(), now);
}
async function read(path, signal) {
  const cached = memo.get(path);
  if (cached && cached.expires > Date.now()) return cached.data;
  const data = await readMember(path, { signal });
  if (memo.size > 70) memo.delete(memo.keys().next().value);
  memo.set(path, { data, expires: Date.now() + 90000 });
  return data;
}
// "6.Bg5 main line" beside the move Bg5 is just "Main line", and
// "1.d4 d5 2.c4 Nf6 (Marshall Defense)" is known by the name in brackets.
function shortLabel(label) {
  const text = label.replace(/^\d+\.+\S+\s*/, '').split(', ')[0];
  const short = (text.match(/^\d+\..*\((.*)\)$/)?.[1] || text).replace(/\s+\(.*?\)$/, '').trim();
  if (short === 'main line') return 'Main line';
  // A name that is only a move ("...d5", "Nb4") says nothing new.
  return /^(\d+\.|(\.\.\.)?([KQRBN][a-h1-8]?x?|[a-h]x)?[a-h][1-8]\+?$)/.test(short) ? '' : short;
}
// Named replies from here, the guide's own lines first.
function nextBook(board, data) {
  const children = {};
  const here = knownPosition(data, board.fen, board.u);
  const known = here ? lastName(positionTitle(here.item, here.line)) : '';
  for (const { k, u, s } of nextPositions(board.fen)) {
    const seq = (board.u + ' ' + u).trim();
    const hits = data.boards.get(k);
    const hit = hits?.find((m) => m.line.u === seq) || hits?.[0];
    const lines = (page.main || []).filter((row) => (row.u + ' ').startsWith(seq + ' '));
    if (!hit && !lines.length) continue;
    // Several of the guide's lines can start with the same move. Only a
    // name for the position itself, or for the one line, is right here.
    let name = hit ? lastName(positionTitle(hit.item, hit.line)) : '';
    // "Advance Variation, Main Line" is only "Main line" inside the Advance Variation.
    if (hit && /, main line$/i.test(hit.item.title)) {
      const parent = data.byId.get(hit.item.id.replace(/\/[^/]+$/, ''));
      if (parent?.lines?.some((l) => (board.u + ' ').startsWith(l.u + ' '))) name = '';
    }
    if (!name || name === known) {
      const label = lines.length === 1 ? shortLabel(lines[0].label) : '';
      const main = lines.length || /main line$/i.test(hit.item.title);
      name = label && label !== known ? label : main ? 'Main line' : '';
    }
    name = name.replace(/\s+\([^)]*\)$/, '');
    children[u] = { u, s, name, weight: lines.length ? 1 + lines.length : hit.item.article ? 1 : 0 };
  }
  return children;
}
function positionName(board, book) {
  if (board.u === page.line.u) {
    $('#here').innerHTML = $('#here').dataset.own ??= $('#here').innerHTML;
    return;
  }
  $('#here').dataset.own ??= $('#here').innerHTML;
  const ref = board.reference && board.u === board.seed ? board.reference : null;
  const hit = ref ? null : book && knownPosition(book, board.fen, board.u);
  const item = ref || hit?.item;
  const ply = board.line.ply;
  const last = ply ? num(ply - 1) + board.line.san[ply - 1] : '';
  const title = item && !item.group ? positionTitle(item, hit?.line || item.lines[0]) : '';
  const name = title ? lastName(title) : ply ? 'After ' + last : 'Starting position';
  const code = title ? (hit?.line.e ?? item.lines[0].e ?? item.eco) : '';
  const text = `<strong title="${h(title || name)}">${h(name)}</strong>`;
  $('#here').innerHTML =
    (code ? `<span class="code">${h(code)}</span>` : '') +
    (title && !ref && item.id !== page.id
      ? `<a href="${refPath(item)}" title="Open this guide">${text}${icon('arrow-up-right', 14)}</a>`
      : text);
}

export class Explorer {
  constructor(board) {
    this.board = board;
    this.filters = { timeControl: '', yearFrom: '', minRating: '' };
    this.tab = '';
    this.book = {};
    this.table = [];
    this.offset = 0;
    this.gameSort = 'top';
    this.kind = page.models ? 'model' : 'all';
    this.total = $('#total-games');
    this.rows = $('#stats-rows');
    this.pane = this.rows.parentElement;
    this.all = $('#all-moves');
    this.recent = $('#recent-games');
    this.full = $('#db-games');
    this.bind();
    this.samples = readJSON(assets + 'sample.json').catch(() => ({}));
    board.watch(() => {
      if (board.u !== this.seen && !document.body.classList.contains('game-open')) {
        this.offset = 0;
        this.expanded = false;
      }
      this.refresh();
    });
    // Signed in or out, or bought Premium: only what that changes is read again.
    const now = () => access() + me.signedIn;
    let state = now(),
      member = me.premium;
    onAccount(() => {
      const [before, was] = [state, member];
      [state, member] = [now(), me.premium];
      if ([board.u, this.seen || ''].some((u) => words(u).length > free)) {
        if (before !== state) this.refresh();
      } else if (was !== member) {
        // The games of the database open here for members.
        this.listed = '';
        if (this.tab === 'games') this.refresh();
        else if (this.tab === 'explorer' && this.request && !document.body.classList.contains('game-open'))
          this.preview(board.u, this.request.signal);
      }
    });
  }
  get narrowed() {
    return Object.values(this.filters).some(Boolean);
  }
  setTab(name) {
    this.tab = name;
    this.refresh(true);
  }
  cancel() {
    clearTimeout(this.timer);
    clearTimeout(this.slowQuery);
    clearTimeout(this.slowGames);
    clearTimeout(this.blankRows);
    clearTimeout(this.blankGames);
    this.request?.abort();
    this.retryMoves = null;
  }
  refresh(asked = false) {
    this.cancel();
    const { board } = this;
    const playing = document.body.classList.contains('game-open');
    const main = this.tab === 'explorer';
    if (!main && this.tab !== 'games') return;
    // The lists stay with the position where a game was opened.
    if (playing && !main && !asked) return;
    if (!playing) this.seen = board.u;
    const seq = main ? board.u : this.seen;
    const { signal } = (this.request = new AbortController());
    this.updateFilters();
    if (main) {
      this.moves(seq, signal);
      if (!playing) this.preview(seq, signal);
      return;
    }
    this.paintKind();
    if (this.list === 'model') {
      this.paintModels(seq);
      // The list behind "All games" can take a while, so it starts now.
      this.timer = setTimeout(() => this.warm(), 600);
      return;
    }
    const state = door(seq);
    $('.games-tools').hidden = state !== 'open';
    if (state !== 'open') {
      this.listed = '';
      this.full.innerHTML = state === 'asking' ? waiting(5) : locked('games');
      return;
    }
    // Coming back from a game: the list is still there, with its place.
    const list = JSON.stringify([seq, this.gameSort, this.offset, this.filters]);
    if (this.listed === list) return;
    this.listed = '';
    this.looking(seq);
    this.wait(() =>
      this.showGames(this.full, seq, { sort: this.gameSort, offset: this.offset }, signal).then(
        (ok) => {
          if (ok) this.listed = list;
        },
      ),
    );
  }
  // Rows in the shape of games while the database looks, and how much it looks
  // through. A position nobody asked about today can take it several seconds.
  looking(seq) {
    const n = this.known(seq);
    this.full.innerHTML = `<p class="looking" role="status">${n ? `Looking through ${fmtInt(n)} games…` : 'Looking up this position…'}</p>${waiting(5)}`;
    this.slowGames = setTimeout(() => {
      const text = $('.looking', this.full);
      if (text) text.textContent = 'Still looking. The first time can take up to 15 seconds.';
    }, 5000);
  }
  // Asks for the first page of all games before someone opens it.
  warm() {
    const seq = this.seen ?? this.board.u;
    if (fileMode || this.list !== 'model' || this.board.playing || door(seq) !== 'open') return;
    const key = JSON.stringify([seq, this.gameSort, this.filters]);
    if (this.early?.key === key) return;
    this.early?.stop.abort();
    const stop = new AbortController();
    const data = this.games(seq, this.gameSort, 0, stop.signal);
    data.catch(() => {
      if (this.early?.key === key) this.early = null;
    });
    this.early = { key, data, stop };
  }
  // Stepping through a line should not ask about every position on the way.
  wait(ask) {
    const { board } = this;
    const pause = board.playing ? Math.max(board.prefs.speed + 70, 680) : 180;
    this.timer = setTimeout(ask, fileMode ? 0 : pause);
  }
  query(seq) {
    const params = { line: seq.replaceAll(' ', '.') };
    for (const [key, v] of Object.entries(this.filters)) if (v) params[key] = v;
    return params;
  }
  // ---------- Games
  // Under the moves: a few model games that reached this position, or the
  // highest rated ones in the database when there are none.
  preview(seq, signal) {
    const box = $('#recent');
    const models = modelsFor(seq);
    const title = $('h2', box);
    title.textContent = models.length ? 'Model games' : this.known(seq) >= common ? 'Recent games' : 'Top games';
    const link = $('[data-all-games]', box);
    link.dataset.kind = models.length ? 'model' : 'all';
    link.textContent = models.length > 4 ? 'All ' + models.length : 'View all';
    box.hidden = false;
    this.recent.classList.remove('stale');
    if (models.length) {
      this.recent.innerHTML = models.slice(0, 4).map(modelRow).join('');
      return;
    }
    const state = door(seq);
    if (state !== 'open') {
      this.recent.innerHTML = state === 'asking' ? waiting(3) : ghostRows('games', 3);
      return;
    }
    const wait = () => {
      this.recent.classList.remove('stale');
      this.recent.innerHTML = waiting(3);
    };
    if ($('.game-line', this.recent)) {
      this.recent.classList.add('stale');
      this.blankGames = setTimeout(wait, 700);
    } else wait();
    this.wait(() =>
      this.showGames(this.recent, seq, { sort: 'top', offset: 0, few: true }, signal).then(
        (data) => {
          if (!data) return;
          title.textContent = data.recent ? 'Recent games' : 'Top games';
          box.hidden = !this.recent.querySelector('.game-line');
        },
      ),
    );
  }
  paintModels(seq) {
    $('#model-list').innerHTML = modelsFor(seq).map(modelRow).join('');
    this.onList?.();
  }
  showKind(kind) {
    this.kind = page.models ? kind : 'all';
    this.paintKind();
  }
  // Where no model game went, the whole database takes over. The model games
  // are back as soon as the board is.
  get list() {
    return this.kind === 'model' && !modelsFor(this.seen ?? this.board.u).length ? 'all' : this.kind;
  }
  paintKind() {
    const { list } = this;
    const none = !modelsFor(this.seen ?? this.board.u).length;
    for (const b of $$('.segmented [data-games]')) {
      b.setAttribute('aria-pressed', String(b.dataset.games === list));
      if (b.dataset.games !== 'model') continue;
      b.disabled = none;
      b.title = none ? 'No model game reached this position' : '';
    }
    $('#model-list').hidden = list !== 'model';
    $('#all-games').hidden = list === 'model';
  }
  // Top games are classical games of strong players, the highest rated first.
  // In the most common positions they are the newest ones: the database would
  // need up to half a minute to order those by rating. A position with only a
  // few of them shows its highest rated games, or with filters all that match.
  async games(seq, sort, offset, signal) {
    const params = this.query(seq);
    const ask = (order) => listGames(seq, { sort: order, offset, params }, signal);
    if (sort !== 'top' || fileMode) return ask(sort);
    const list = JSON.stringify(params);
    if (!rare.has(list)) {
      const recent = params.yearFrom || (await this.size(seq, signal)) >= common;
      const top = await ask(recent ? 'recent' : 'top');
      if (offset || top.games.length >= 10) return { ...top, recent: !!recent };
      rare.add(list);
    }
    return ask(this.narrowed ? 'date' : 'avgElo');
  }
  // The number of games from a position as far as this page knows it.
  known(seq) {
    const rows = replies.get(seq) || (seq === page.line.u && page.snapshot?.rows) || [];
    return rows.reduce((n, r) => n + r.n, 0);
  }
  // The number of games from a position, without filters.
  async size(seq, signal) {
    const line = new URLSearchParams({ line: seq.replaceAll(' ', '.') });
    const rows = replies.get(seq) || (await read('/openings/api/moves?' + line, signal)).rows;
    return rows.reduce((n, r) => n + r.n, 0);
  }
  async showGames(box, seq, { sort, offset, few }, signal) {
    try {
      const early = !few && !offset && this.early?.key === JSON.stringify([seq, sort, this.filters]);
      const data = await (early ? this.early.data : this.games(seq, sort, offset, signal));
      if (signal.aborted) return false;
      if (few) clearTimeout(this.blankGames);
      box.classList.remove('stale');
      box.innerHTML = gameTable(data, !few, offset, this.narrowed);
      if (!few && sort === 'top') this.nameSort(data.recent);
      this.onList?.();
      return data;
    } catch {
      if (signal.aborted) return false;
      if (few) clearTimeout(this.blankGames);
      box.classList.remove('stale');
      box.innerHTML = empty(
        'The games could not be loaded.',
        `<button class="text-link" data-retry>${icon('refresh-cw', 15)} Try again</button>`,
        'database',
      );
      return false;
    }
  }
  // In the most common positions "Top games" are the newest ones.
  nameSort(recent) {
    const option = $('#game-sort option[value="top"]');
    option.textContent = recent ? 'Recent top games' : 'Top games';
    if (this.gameSort === 'top') $('#game-sort-name').textContent = option.textContent;
  }
  // ---------- Moves
  moves(seq, signal) {
    const { board } = this;
    const loading = '<div class="loading" role="status">Looking up this position…</div>';
    const saved = !this.narrowed && seq === page.line.u ? page.snapshot : null;
    this.table = [];
    this.book = {};
    this.live = false;
    this.message();
    positionName(board);
    // The moves of the last position stay, dimmed, until the new ones are here.
    // Only a slow answer empties the list, so stepping through does not flicker.
    const blank = () => {
      this.fresh();
      this.count(0);
      this.rows.innerHTML = loading;
      this.all.hidden = true;
    };
    if (saved) this.display(saved);
    else if ($('.reply', this.rows)) {
      this.pane.classList.add('stale');
      this.blankRows = setTimeout(blank, 700);
    } else blank();
    const named = catalog()
      .then((data) => {
        if (signal.aborted) return;
        positionName(board, data);
        this.book = nextBook(board, data);
        if (this.table.length) this.paintTable();
      })
      .catch(() => {});
    const sample = this.narrowed
      ? named
      : this.samples.then((all) => {
          if (!signal.aborted && !this.live && all[seq]) this.display(all[seq]);
        });
    // The book's own replies, when there are no numbers to show.
    const book = (note) =>
      Promise.all([named, sample]).then(() => {
        if (signal.aborted || this.table.length) return;
        this.fresh();
        this.count(0);
        this.all.hidden = true;
        const rows = Object.values(this.book).sort((a, b) => b.weight - a.weight);
        this.rows.innerHTML = rowsHtml(rows.slice(0, 8), board.line.ply, this.names);
        this.message(note || (rows.length ? '' : 'No named move from here. The engine lines are under the board.'));
      });
    const state = door(seq);
    if (state !== 'open') {
      if (state === 'locked') book(locked('moves'));
      return;
    }
    if (fileMode) {
      book('');
      return;
    }
    const ask = () => {
      this.slowQuery = setTimeout(() => {
        const pending = !this.table.length && $('.loading', this.rows);
        if (pending) pending.textContent = 'Counting games from this position…';
      }, 3000);
      read('/openings/api/moves?' + new URLSearchParams(this.query(seq)), signal)
        .then((data) => {
          if (signal.aborted) return;
          clearTimeout(this.slowQuery);
          this.live = true;
          this.message();
          this.display(data);
          if (!data.rows.length)
            book(
              this.narrowed
                ? 'No games match these filters. <button data-clear-db class="text-link">Clear filters</button>'
                : 'No games from this position yet.',
            );
        })
        .catch(() => {
          if (signal.aborted) return;
          clearTimeout(this.slowQuery);
          const note = `The numbers could not be loaded. <button data-retry class="text-link">Try again</button>`;
          if (this.table.length) this.message(note);
          else book(note);
          this.retryMoves = () => {
            this.retryMoves = null;
            this.message();
            ask();
          };
        });
    };
    this.wait(ask);
  }
  // Only one reply is the main line: the most played one, or without numbers
  // the one with most of the guide's lines.
  get names() {
    const names = Object.fromEntries(Object.entries(this.book).map(([u, v]) => [u, v.name]));
    const played = (u) => this.table.find((r) => r.u === u)?.n || 0;
    Object.keys(names)
      .filter((u) => /^main line$/i.test(names[u]))
      .sort((a, b) => played(b) - played(a) || this.book[b].weight - this.book[a].weight)
      .slice(1)
      .forEach((u) => (names[u] = ''));
    return names;
  }
  message(html = '') {
    const box = $('#stats-message');
    box.hidden = !html;
    box.innerHTML = html;
  }
  count(n) {
    this.total.textContent = n ? countLabel(n) : '';
    this.total.disabled = !n;
  }
  fresh() {
    clearTimeout(this.blankRows);
    this.pane.classList.remove('stale');
  }
  display(data) {
    if (data.rows.length) this.fresh();
    this.asOf = data.asOf;
    this.table = data.rows;
    if (!this.narrowed) replies.set(this.board.u, data.rows);
    this.count(data.rows.reduce((n, r) => n + r.n, 0));
    relativeTime(this.total, data.retrievedAt, 'Games in the ChessEver database');
    if (data.rows.length) this.paintTable();
  }
  paintTable() {
    const { length } = this.table;
    this.rows.innerHTML = rowsHtml(
      this.expanded ? this.table : this.table.slice(0, 6),
      this.board.line.ply,
      this.names,
    );
    this.all.hidden = length <= 6;
    this.all.setAttribute('aria-expanded', String(!!this.expanded));
    this.all.textContent = this.expanded ? 'Fewer moves' : `All ${length} moves`;
  }
  updateFilters() {
    const { timeControl, minRating, yearFrom } = this.filters;
    const labels = [
      speeds[timeControl],
      minRating ? minRating + '+ Elo' : '',
      yearFrom ? 'Since ' + yearFrom : '',
    ].filter(Boolean);
    const active = labels.length > 0;
    for (const b of $$('[data-filters]')) b.classList.toggle('on', active);
    for (const el of [$('#filters-used'), $('#db-filters')]) {
      el.hidden = !active;
      el.innerHTML = `<div class="used-filters">${labels.join(' · ')}<button data-clear-db class="link-button">Clear ${icon('x', 14)}</button></div>`;
    }
  }
  apply(filters = {}) {
    this.filters = { timeControl: '', minRating: '', yearFrom: '', ...filters };
    this.offset = 0;
    this.expanded = false;
    this.refresh(true);
  }
  filterDialog() {
    const year = new Date().getUTCFullYear();
    const years = Array.from(
      new Set([year, year - 1, year - 2, 2020, 2015, 2010, 2000, 1990, 1980, 1970, 1950, 1900]),
    ).filter((y) => y <= year);
    const f = this.filters;
    const dialogBody = modal(
      'Game filters',
      `<form id="game-filters">
      ${choices('timeControl', 'Time control', [['', 'All speeds'], ...Object.entries(speeds)], f.timeControl)}
      ${selector('minRating', 'Minimum rating', [['', 'Any rating'], ...ratingOptions.map((v) => [v, v + '+'])], f.minRating)}
      ${selector('yearFrom', 'Played since', [['', 'All years'], ...years.map((v) => [v, v])], f.yearFrom)}
      <div class="dialog-actions"><button type="button" class="link-button" data-clear-db>Clear filters</button>
      <button class="primary" type="submit">Apply filters</button></div></form>`,
    );
    $('form', dialogBody).onsubmit = (e) => {
      e.preventDefault();
      this.apply(Object.fromEntries(new FormData(e.target)));
      dialog.close();
    };
  }
  bind() {
    $('.games-tools').insertAdjacentHTML('afterend', '<div hidden id="db-filters"></div>');
    on('[data-breakdown]', () => breakdown(this.board, this.table, this.asOf, this.filters));
    on('[data-retry]', (button) => {
      if (button.closest('#stats-message') && this.retryMoves) this.retryMoves();
      else this.refresh(true);
    });
    on('[data-filters]', () => this.filterDialog());
    on('[data-clear-db]', () => {
      dialog.close();
      this.apply();
    });
    on('[data-games]', (b) => {
      this.showKind(b.dataset.games);
      this.refresh(true);
    });
    for (const type of ['pointerover', 'pointerdown', 'focusin'])
      on('[data-games="all"]', () => this.warm(), type);
    on('#all-moves', () => {
      this.expanded = !this.expanded;
      this.paintTable();
      if (!this.expanded) this.onPageTop?.();
    });
    on('[data-move]', (b) => this.board.play(b.dataset.move));
    on('[data-move]', (b) => this.board.preview(b.dataset.move.slice(0, 4)), 'pointerover');
    on('[data-move]', () => this.board.preview(), 'pointerout');
    on('[data-move]', (b) => this.board.preview(b.dataset.move.slice(0, 4)), 'focusin');
    on('[data-move]', () => this.board.preview(), 'focusout');
    on(
      '#game-sort',
      (b) => {
        this.gameSort = b.value;
        this.offset = 0;
        $('#game-sort-name').textContent = b.selectedOptions[0].textContent;
        this.refresh(true);
      },
      'change',
    );
    on('[data-page]', (b) => {
      this.offset = Number(b.dataset.page);
      this.refresh(true);
      this.onPageTop?.('games');
    });
  }
}
