import { escape as h, icon, num, moveText, host, assets, longDate, words, fileMode, positionKey, headline, verdictIcon } from './format.mjs';
import { $, $$, on, page, hash, stack, unstack, readJSON, empty, failed } from './ui.mjs';
import { Line } from './chess.mjs';
import { profile } from './player.mjs';
import { me, readMember } from './account.mjs';
import { players, playerLine, gameLine } from './game-row.mjs';

export const results = { W: '1-0', B: '0-1', D: '1/2-1/2' };
const result = (g) => results[g.result].replaceAll('1/2', '½').replace('-', '–');

// Games come from the ChessEver database. The single-file copy cannot reach
// it, so that copy carries some games and answers the same questions.
// Older games often have only a year, which arrives as the first of January.
const dayOf = (d) => (d ? (d.endsWith('-01-01') ? d.slice(0, 4) : longDate(d)) : '');
const side = ([name, fide, elo, title, fed]) => ({ name, fide, elo, title, fed });
const full = (g) => ({
  id: g.id,
  date: g.d,
  event: g.e,
  round: g.o,
  w: side(g.w),
  b: side(g.b),
  result: g.r,
  u: g.u,
});
let saved;
const savedGames = () =>
  (saved ??= readJSON(assets + 'saved-games.json')
    .then((rows) => rows.map(full))
    .catch(() => []));

// The guide's model games that reached a position, whatever their move order.
// On the way to the opening and on its own position that is all of them.
const reached = new Map();
export function modelsFor(u) {
  const home = page.line.u;
  const all = page.models || [];
  if (u === home || (home + ' ').startsWith(u ? u + ' ' : '')) return all;
  if (!reached.has(u)) {
    const here = positionKey(new Line(u).now);
    reached.set(
      u,
      all.filter((g) => {
        g.seen ??= new Set(new Line(g.u).states.map(positionKey));
        return g.seen.has(here);
      }),
    );
  }
  return reached.get(u);
}
// Rows on this page, by ID. Their names and results are checked by hand, so
// they also count when the game itself is open.
const rows = new Map();
// Games from the lists of the big database. A game alone has shorter names.
const listed = new Map();
const checked = (game) => {
  const g = rows.get(game?.id) || page.models?.find((m) => m.id === game?.id);
  const row = !g && listed.get(game?.id);
  if (row) {
    const named = (s) => ({ ...game[s], name: row[s].name || game[s].name });
    return { ...game, event: row.event || game.event, w: named('w'), b: named('b') };
  }
  return g ? { ...game, date: g.d, event: g.e, w: side(g.w), b: side(g.b), result: g.r } : game;
};
// Model games are part of the guide and open here for everyone, any other game
// of the big database for members. For the others it opens on ChessEver's own
// board, which says what Premium is.
export const opensHere = (id) => me.premium || rows.has(id) || !!page.models?.some((m) => m.id === id);
export const onBoard = (id) => site(id) + (site(id).includes('?') ? '&from=openings' : '');
export function modelRow(g) {
  rows.set(g.id, g);
  const line = page.main?.[g.line]?.label.replace(/ Variation$/, '');
  const year = g.d.slice(0, 4);
  return gameLine(
    { white: side(g.w), black: side(g.b), result: results[g.r] },
    [line, g.e, g.e.includes(year) ? '' : year].filter(Boolean).join(' · '),
    `data-open-game="${h(g.id)}"`,
    g.why,
    g.notes,
  );
}
const PAGE = 10;
export async function listGames(line, { sort, offset, params }, signal) {
  if (!fileMode) {
    const query = new URLSearchParams(params);
    query.set('page', offset);
    query.set('sort', sort);
    const data = await readMember('/openings/api/games?' + query, { signal });
    for (const g of data.games) listed.set(g.id, g);
    return data;
  }
  const rating = (g) => (g.w.elo || 0) + (g.b.elo || 0);
  const found = (await savedGames())
    .filter((g) => !line || g.u === line || g.u.startsWith(line + ' '))
    .sort((a, b) => (sort === 'date' ? b.date.localeCompare(a.date) : rating(b) - rating(a)));
  return {
    games: found.slice(offset * PAGE, (offset + 1) * PAGE),
    more: found.length > (offset + 1) * PAGE,
  };
}
// How far along a line there are games to show. The preview carries only some,
// so it stops at the last position that one of them reached.
export async function played(u) {
  if (!fileMode) return u;
  const games = (await savedGames()).map((g) => g.u + ' ');
  const moves = words(u);
  while (moves.length && !games.some((g) => g.startsWith(moves.join(' ') + ' '))) moves.pop();
  return moves.join(' ');
}
async function fullGame(id) {
  if (fileMode) return (await savedGames()).find((g) => g.id === id);
  return (await readMember('/openings/api/game?id=' + id)).game;
}

// The notes a master wrote about a game, from old books and magazines:
// { from, at: Map(ply -> parts) }. A part is text, or a move [text, k, moves]
// that is played after the first k moves of the game.
let noteFile;
async function notesOf(id, u) {
  const all = await (noteFile ??= readJSON(assets + 'game-notes.json').catch(() => (noteFile = null)));
  const [key, ...list] = all?.games[id] || [];
  if (!key) return null;
  const main = words(u);
  const at = new Map();
  for (const [ply, ...parts] of list)
    at.set(
      ply,
      parts
        .map((p) =>
          typeof p === 'string'
            ? h(p)
            : `<button type="button" class="inline-move" data-note-move="${[...main.slice(0, p[1]), ...words(p[2])].join(' ')}" title="Show ${h(p[0])} on the board">${h(p[0])}</button>`,
        )
        .join('')
        .replace(/(\(?)(<button[^>]*>[^<]*<\/button>)([.,;:!?)]*)/g, (all, open, _, close) =>
          open || close ? `<span class="unbroken">${all}</span>` : all,
        ),
    );
  return { from: all.sources[key], at };
}

const person = (p) => ({
  ...p,
  link: p.fide ? profile(p.fide, p.name, `<bdi>${h(p.name)}</bdi>`) : '',
});

// A game from a broadcast has a short ID, one from the big database a UUID.
const site = (id) =>
  `${host}/games/${encodeURIComponent(id)}${/^[a-f\d]{8}-/.test(id) ? '?src=gamebase' : ''}`;

const credit = ({ by, title, year, url }) => `<details class="game-source">
    <summary>${icon('file-text', 15)}Notes by ${h(by || title)}${icon('chevron-down', 14)}</summary>
    <p>From <a href="${h(url)}" target="_blank" rel="noopener noreferrer">${h(title)}</a>, ${year}. Shortened, with the moves in today’s notation.</p>
  </details>`;

// A game on the board, as in ChessEver's own game view: the list on the left,
// the players around the board and the moves on the right. Without room for
// three panes the moves take the place of the list.
export class GameView {
  constructor(study) {
    this.study = study;
    this.board = study.board;
    this.view = $('#game-view');
    this.list = $('#game-list');
    this.plates = $$('.player-plate');
    this.bind();
    study.explorer.onList = () => this.mark(this.shown);
  }
  get target() {
    const g = this.game;
    return g && { target: 'game:' + g.id, name: g.w.name + ' vs ' + g.b.name };
  }
  // Called whenever the panes change place.
  place() {
    const { split } = this.study;
    if (split) $('.study').append(this.view);
    else this.list.after(this.view);
    if (this.origin) this.list.hidden = !split;
  }
  async route(token) {
    const [id, ply] = String(token).split('/');
    if (id.length < 81 && /^[A-Za-z\d][\w-]*(?:(?:\.[\w-]+)*:[\w-]+)?$/.test(id)) await this.open(id, /^\d{1,3}$/.test(ply) ? Number(ply) : undefined, true);
  }
  async open(id, ply, routed = false) {
    const { board, study } = this;
    const trap = study.traps?.trap?.i;
    study.traps?.leave();
    board.stop();
    const here = positionKey(board.fen);
    if (!this.origin) {
      this.below = routed ? null : stack();
      this.origin = {
        u: board.line.moves.join(' '),
        ply: board.line.ply,
        marks: [...board.marks],
        mine: board.mine,
        scroll: study.split ? scrollY : study.offset('games'),
        tab: study.tab,
        trap,
      };
    }
    const request = (this.request = Symbol());
    document.body.classList.add('game-open');
    if (!study.split) study.select('games', { keep: true });
    this.list.hidden = !study.split;
    this.view.hidden = false;
    this.view.innerHTML = `${this.bar()}<div class="loading" role="status">Opening the game…</div>`;
    this.mark((this.shown = id));
    if (study.split) scrollTo({ top: 0, behavior: 'instant' });
    else study.showTop(true, 'games');
    try {
      const game = checked(await fullGame(id));
      if (request !== this.request) return;
      if (!game) throw Error('Game not found');
      const line = new Line(game.u);
      // Stay on the position the reader came from, also after a transposition.
      ply ??= line.states.findIndex((fen) => positionKey(fen) === here);
      const notes = await notesOf(id, game.u);
      if (request !== this.request) return;
      this.game = { ...game, moves: words(game.u), san: line.san, notes };
    } catch (error) {
      if (request !== this.request) return;
      this.game = null;
      this.name();
      this.view.innerHTML = this.bar() + '<div></div>';
      const box = this.view.lastElementChild;
      const text = 'This game could not be opened.';
      const board = `<a class="text-link" target="_blank" rel="noopener" href="${h(site(id))}">Open it on the analysis board ${icon('arrow-up-right', 15)}</a>`;
      // There is no such game, or it is Premium: asking again changes nothing.
      if (fileMode || [400, 401, 403, 404].includes(error.status)) box.innerHTML = empty(text, board, 'swords');
      else failed(box, text, () => this.shown === id && this.open(id, ply), board, 'swords');
      return;
    }
    this.paint();
    board.stage.classList.remove('compact');
    board.load(this.game.u, Math.min(Math.max(ply, 0), this.game.moves.length));
    this.sync();
    this.symbols();
    $('h3', this.view).focus({ preventScroll: true });
    study.onVideoContext?.();
  }
  // The row of the open game keeps its color in every list.
  mark(id) {
    for (const row of $$('[data-open-game]'))
      row.classList.toggle('open-now', row.dataset.openGame === id);
  }
  bar(id) {
    const back = this.study.split ? headline(page.title) : 'All games';
    return `<div class="game-bar"><button type="button" class="text-link" data-games-back>${icon('arrow-left', 16)} <span>${h(back)}</span></button>${
      id
        ? `<a class="text-link subtle" target="_blank" rel="noopener" href="${h(site(id))}" title="Open this game on the analysis board">Advanced analysis ${icon('arrow-up-right', 14)}</a>
          <button type="button" class="primary" data-game-return hidden>${icon('rotate-ccw', 15)}Back to the game</button>`
        : ''
    }</div>`;
  }
  paint() {
    const g = this.game,
      { notes } = g;
    const rows = [];
    const cell = (n) =>
      g.san[n]
        ? `<button type="button" data-game-ply="${n + 1}" aria-label="${h(num(n) + g.san[n])}">${h(g.san[n])}</button>`
        : '<span></span>';
    const row = (i, white, black) =>
      rows.push(`<div class="mt-row"><i>${i / 2 + 1}.</i>${white}${black}</div>`);
    const note = (ply) => {
      const text = notes?.at.get(ply);
      if (text) rows.push(`<p class="mt-note" data-note="${ply}">${text}</p>`);
      return !!text;
    };
    // A note about White's move comes before Black's reply, as in print.
    for (let i = 0; i < g.san.length; i += 2) {
      if (notes?.at.has(i + 1)) {
        row(i, cell(i), '<span></span>');
        note(i + 1);
        if (g.san[i + 1]) row(i, '<span class="mt-gap">…</span>', cell(i + 1));
      } else row(i, cell(i), cell(i + 1));
      note(i + 2);
    }
    const facts = [g.event, g.round ? 'Round ' + g.round : '', dayOf(g.date)].filter(Boolean);
    this.view.innerHTML = `<div class="note-now" hidden></div><header class="game-top">${this.bar(g.id)}
      <h3 class="sr-only" tabindex="-1">${h(g.w.name)} against ${h(g.b.name)}</h3>
      <div class="game-line open">${players(person(g.w), person(g.b), results[g.result])}</div>
      <p class="game-facts">${facts.map((f) => `<span>${h(f)}</span>`).join(' ')}</p>
      <p class="game-facts own-line" role="status" hidden></p></header>
      ${notes ? credit(notes.from) : ''}
      <div class="move-table" role="group" aria-label="Moves of the game">
        <div class="mt-row mt-head"><i>#</i><span><i class="side white"></i>White</span><span><i class="side black"></i>Black</span></div>
        <div class="mt-body">${rows.join('')}<div class="mt-result">${result(g)}</div></div>
      </div>`;
    this.name();
  }
  // The symbols in the move table, as they are known.
  symbols() {
    const { board, game } = this;
    if (!game || board.line.moves.join(' ') !== game.u) return;
    for (const b of $$('[data-game-ply]', this.view)) {
      const code = board.verdictAt(+b.dataset.gamePly);
      if ((b.dataset.symbol || '') === code) continue;
      b.dataset.symbol = code;
      $('.mark', b)?.remove();
      b.insertAdjacentHTML('beforeend', verdictIcon(code));
    }
  }
  // Player names around the board, so it is plain which game is on it.
  name() {
    const g = this.game;
    const [w, b] = g ? (results[g.result] === '1/2-1/2' ? ['½', '½'] : results[g.result].split('-')) : [];
    const top = this.board.flip ? 'w' : 'b';
    for (const [i, el] of this.plates.entries()) {
      el.hidden = !g;
      if (!g) {
        el.replaceChildren();
        continue;
      }
      const s = i === 0 ? top : top === 'w' ? 'b' : 'w';
      el.innerHTML = playerLine(person(g[s]), s === 'w' ? w : b);
    }
  }
  sync() {
    const g = this.game;
    if (!g) return;
    const { board } = this,
      p = board.line.ply;
    const inGame = g.moves.slice(0, p).join(' ') === board.u;
    board.studyGame = inGame ? g.id + '/' + p : null;
    if (inGame) hash('game=' + board.studyGame);
    this.name();
    for (const el of $$('.mt-body .active,.now', this.view)) el.classList.remove('active', 'now');
    let noted = false;
    // While a move from a note is on the board, that note stays marked.
    if (!inGame)
      for (const b of $$('[data-note-move]', this.view))
        if (b.dataset.noteMove === board.u) {
          noted = true;
          b.classList.add('now');
          b.closest('.mt-note')?.classList.add('active');
        }
    this.away(!inGame, noted);
    if (!inGame) return;
    const now = $('.note-now', this.view);
    const text = g.notes?.at.get(p);
    now.hidden = !text;
    now.innerHTML = text ? `<b>${h(num(p - 1) + g.san[p - 1])}</b> ${text}` : '';
    $(`[data-note="${p}"]`, this.view)?.classList.add('active');
    const cell = p && $(`[data-game-ply="${p}"]`, this.view);
    if (!cell) return;
    cell.classList.add('active');
    // On a phone the board stays in view and shows the move itself.
    if (matchMedia('(min-width:861px)').matches) this.study.keepInView(cell.parentElement);
  }
  // Other moves than the game's are on the board: say which, and offer the way
  // back to where they left it.
  away(on, noted) {
    const { board, game } = this;
    const back = $('[data-game-return]', this.view);
    if (!back) return;
    back.hidden = !on;
    $('.game-bar a', this.view).hidden = on;
    const [facts, own] = $$('.game-facts', this.view);
    facts.hidden = on;
    own.hidden = !on;
    if (!on) return;
    const { moves, san, ply } = board.line;
    this.left = moves.findIndex((m, i) => m !== game.moves[i]);
    own.textContent =
      (noted ? 'From the notes: ' : 'Your moves: ') + moveText(san.slice(this.left, Math.max(ply, this.left + 1)), this.left);
  }
  close(restore = false, quiet = false, stay = false) {
    this.request = null;
    if (!this.origin) return;
    const { origin, board, study } = this;
    this.origin = this.game = null;
    board.studyGame = null;
    document.body.classList.remove('game-open');
    this.view.hidden = true;
    this.view.replaceChildren();
    this.list.hidden = false;
    this.mark((this.shown = null));
    this.name();
    if (!stay) board.load(origin.u, origin.ply, origin.marks, origin.mine);
    if (!quiet && location.hash.startsWith('#game=')) study.writeTab();
    if (restore && origin.trap !== undefined) {
      if (study.tab !== 'traps') study.select('traps', { keep: true });
      study.traps.open(origin.trap, false, true);
    } else if (restore) {
      if (study.split) scrollTo({ top: origin.scroll, behavior: 'instant' });
      else study.scrollBack('games', origin.scroll);
    }
    study.onVideoContext?.();
  }
  back() {
    if (history.state?.over && this.below !== null) unstack();
    else this.return();
  }
  return() {
    this.close(true);
    this.study.explorer.refresh(true);
  }
  // Another line takes over the board. Do not go back to where the game began.
  leave() {
    if (!this.origin) return;
    this.close(false, false, true);
    this.study.explorer.refresh();
  }
  bind() {
    this.board.watch(() => this.sync());
    this.board.onFlip = () => this.name();
    this.board.onSymbols = () => this.symbols();
    this.board.onReset = () => {
      if (!this.origin) return false;
      this.back();
      return true;
    };
    on('[data-games-back]', () => this.back());
    on('[data-game-return]', () => this.board.load(this.game.u, this.left));
    on('[data-game-ply]', (b) => {
      const ply = Number(b.dataset.gamePly);
      if (this.board.line.moves.join(' ') !== this.game.u) this.board.load(this.game.u, ply);
      else this.board.go(ply);
    });
    on('[data-open-game]', (b) => this.open(b.dataset.openGame));
    // A move in a note brings the rest of its line along, so forward plays on.
    on('[data-note-move]', (b) => {
      const u = b.dataset.noteMove;
      const full = $$('[data-note-move]', b.closest('.mt-note,.note-now'))
        .map((el) => el.dataset.noteMove)
        .filter((line) => line.startsWith(u + ' '))
        .sort((x, y) => y.length - x.length)[0];
      this.board.load(full || u, words(u).length);
    });
  }
}
