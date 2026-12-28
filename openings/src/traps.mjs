import { escape as h, icon, words, num, verdictIcon } from './format.mjs';
import { $, $$, on, page, hash, stack, reduceMotion } from './ui.mjs';
import { sanFrom } from './chess.mjs';
import { modelRow } from './games.mjs';

// A trap is something to watch, not a puzzle: the tempting move, what goes
// wrong, how it ends, and what to play instead.
export class TrapView {
  constructor(study) {
    this.study = study;
    this.board = study.board;
    this.view = $('#trap-view');
    this.list = $('#trap-list');
    // Every move of every trap was graded beforehand (tools/grade_traps.mjs),
    // so the symbols are there without the engine, also when someone plays
    // into a trap by hand.
    for (const t of page.stories || []) this.learn(t);
    this.bind();
  }
  // Traps share their first moves. The one that is open goes by its own symbols.
  learn(t, own = false) {
    const { verdicts } = this.board;
    const moves = words(t.u);
    const set = (path, code) => {
      if (code || own || !verdicts.has(path)) verdicts.set(path, code);
    };
    for (const [i, code] of [...(t.marks || '')].entries())
      set(moves.slice(0, i + 1).join(' '), code === '.' ? '' : code);
    set(t.instead, t.safeMark || '');
  }
  get active() {
    return !!this.trap;
  }
  // "Watch the trap" on the openings page adds /play and starts it right away.
  route(token) {
    const [id, play] = token.split('/');
    const i = page.stories?.findIndex((t) => t.id === id) ?? -1;
    if (i < 0) return;
    this.below = null;
    this.open(i, play === 'play' && !reduceMotion.matches, true);
  }
  open(i, watch = false, routed = false) {
    const { board, study } = this;
    const t = page.stories[i];
    study.games.leave();
    if (!this.trap && !routed) this.below = stack();
    const from = this.trap ? this.scroll : scrollY;
    this.trap = null;
    board.stop();
    this.scroll = from;
    const san = sanFrom('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', t.u);
    this.trap = { ...t, i, san, moves: words(t.u) };
    this.list.hidden = true;
    document.body.classList.add('trap-open');
    this.view.hidden = false;
    this.paint();
    this.learn(t, true);
    board.stage.classList.remove('compact');
    board.pace = () => this.pace();
    board.load(t.u, t.slip);
    hash('traps=' + t.id);
    // Beside the board the short header fits above the trap. On a phone the
    // trap itself goes to the top.
    if (matchMedia('(min-width: 861px)').matches) scrollTo({ top: 0, behavior: 'instant' });
    else study.showTop(true, 'traps');
    $('h2', this.view).focus({ preventScroll: true });
    if (watch) setTimeout(() => this.trap?.i === i && board.line.ply === t.slip && board.run(), 600);
  }
  // The text stays beside the board, so nothing waits for it to be read. Only
  // the slip gets a moment longer.
  pace() {
    if (!this.trap) return 0;
    const { line, prefs } = this.board;
    return prefs.speed * (line.ply === this.trap.slip + 1 ? 2 : 0.95);
  }
  paint() {
    const t = this.trap;
    const at = (n) => num(n) + t.san[n];
    const side = (white) => (white ? 'White' : 'Black');
    const victim = side(t.slip % 2 === 0);
    const mark = (ply) => verdictIcon((t.marks?.[ply] || '.').replace('.', ''));
    const step = (n, ply, title, move, text) =>
      `<li><button type="button" class="trap-step" data-trap-ply="${ply}" data-beat="${n}"><b>${title}${move ? ` <span>${h(move)}</span>${mark(ply - 1)}` : ''}</b>${h(text)}</button></li>`;
    const next = page.stories[t.i + 1];
    this.view.innerHTML = `<div class="game-bar"><button type="button" class="text-link" data-traps-back>${icon('arrow-left', 16)} Traps in this opening</button>
        <small><i class="side ${t.win === 'w' ? 'white' : 'black'}"></i>${side(t.win === 'w')} wins</small></div>
      <h2 tabindex="-1">${h(t.name)}</h2>
      <p class="trap-lead">${h(t.hook)}</p>
      <button type="button" class="primary trap-watch" data-watch>${icon('play', 17)}<span>Watch it happen</span></button>
      <ol class="trap-steps">
        ${step(0, t.slip, victim + ' is tempted', '', t.before)}
        ${step(1, t.slip + 1, 'The slip', at(t.slip), t.after)}
        ${step(2, t.moves.length, 'How it ends', at(t.moves.length - 1), t.end)}
      </ol>
      <button type="button" class="trap-step trap-safe" data-beat="3" data-trap-safe><b>${icon('circle-check', 17)} Play this instead <span>${h(num(t.slip) + t.safe)}</span>${verdictIcon(t.safeMark)}</b>${h(t.why)}</button>
      ${
        t.games || t.classic
          ? `<section class="trap-game"><h3>It happened</h3>${t.games ? t.games.map(modelRow).join('') : `<p>${h(t.classic)}</p>`}</section>`
          : ''
      }
      ${next ? `<button type="button" class="text-link trap-next" data-story="${t.i + 1}">Next: ${h(next.name)} ${icon('arrow-right', 15)}</button>` : ''}`;
  }
  sync() {
    const t = this.trap;
    if (!t) return;
    const { board } = this;
    const { ply } = board.line;
    const inside = t.moves.slice(0, ply).join(' ') === board.u;
    const step =
      board.u === t.instead ? 3 : !inside ? -1 : ply <= t.slip ? 0 : ply < t.moves.length ? 1 : 2;
    for (const b of $$('[data-beat]', this.view)) {
      const now = +b.dataset.beat === step;
      b.classList.toggle('now', now);
      if (now) b.setAttribute('aria-current', 'step');
      else b.removeAttribute('aria-current');
    }
    // An arrow for the move that tempts, then for the one that punishes it.
    if (inside && (ply === t.slip || ply === t.slip + 1))
      board.setMarks((t.moves[ply] || '').slice(0, 4));
  }
  playing() {
    const b = this.trap && $('[data-watch]', this.view);
    if (!b) return;
    const on = this.board.playing;
    const done = this.board.u === this.trap?.u;
    b.innerHTML = `${icon(on ? 'pause' : 'play', 17)}<span>${on ? 'Pause' : done ? 'Watch it again' : 'Watch it happen'}</span>`;
  }
  // Another line takes over the board.
  leave() {
    if (!this.trap) return;
    this.trap = null;
    document.body.classList.remove('trap-open');
    this.board.pace = null;
    this.view.hidden = true;
    this.view.replaceChildren();
    this.list.hidden = false;
    if (location.hash.startsWith('#traps=')) hash('traps');
  }
  close(back = false) {
    if (!this.trap) return;
    this.leave();
    this.board.load(this.board.seed);
    if (back) scrollTo({ top: this.scroll, behavior: 'instant' });
  }
  // The way back in the page is the same step as Back in the browser.
  back() {
    if (history.state?.over && this.below !== null) history.back();
    else this.close(true);
  }
  bind() {
    const { board } = this;
    board.watch(() => this.sync());
    board.onPlayState = () => this.playing();
    const reset = board.onReset;
    board.onReset = () => {
      if (!this.trap) return reset?.();
      this.back();
      return true;
    };
    board.watch(() => this.playing());
    on('[data-story]', (b) => this.open(+b.dataset.story));
    on('[data-traps-back]', () => this.back());
    on('[data-watch]', () => {
      if (board.playing) {
        board.stop();
        return;
      }
      const { trap } = this;
      const inside = trap.moves.slice(0, board.line.ply).join(' ') === board.u;
      if (!inside || board.line.end || board.line.ply < trap.slip) board.load(trap.u, trap.slip);
      board.run();
    });
    on('[data-trap-ply]', (b) => board.load(this.trap.u, +b.dataset.trapPly));
    on('[data-trap-safe]', () => board.load(this.trap.instead));
  }
}
