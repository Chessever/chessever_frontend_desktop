import { $, $$, on, read, save, reduceMotion } from './ui.mjs';
import { page } from './ui.mjs';

// While someone reads the guide, arrows show the plan of the paragraph. The
// scene data is built from the article text (data/scenes.json) and sits on each
// paragraph. Scrolling never moves a piece: the board, its moves and the list
// beside it stay until someone picks another move. Only with "Board follows the
// guide" in the board settings does the board go to the line a paragraph names.
export class Reading {
  constructor(study) {
    this.study = study;
    this.board = study.board;
    this.on = read('follow-board', false);
    this.active = null;
    this.held = null;
    // In the board settings.
    this.board.reading = this;
    let frame = 0;
    const queue = () => {
      frame ||= requestAnimationFrame(() => {
        frame = 0;
        this.update();
      });
    };
    window.addEventListener('scroll', queue, { passive: true });
    window.addEventListener('resize', queue);
    // Following the guide, a tapped line or a drawing stays on the board until
    // the reader scrolls on, and moves someone played until the board is reset.
    this.board.watch(() => {
      if (this.busy) return;
      if (this.on) this.hold();
      else {
        this.release();
        queue();
      }
    });
  }
  hold() {
    this.held = scrollY;
  }
  follow(on) {
    this.on = on;
    save('follow-board', on);
    this.release(!this.board.mine);
    if (on) this.update();
  }
  release(reset = false) {
    this.active?.classList.remove('reading');
    const had = this.active;
    this.active = null;
    this.held = null;
    if (reset && had) this.show(null);
  }
  // The position the arrows were drawn for.
  get home() {
    return page.defaultGuide || page.line.u;
  }
  get ready() {
    const { study, board } = this;
    return (
      (this.on || board.u === this.home) &&
      study.tab === 'guide' &&
      !study.games.origin &&
      !study.reference &&
      !board.mine &&
      !board.playing
    );
  }
  update() {
    if (!this.ready) return;
    if (this.held !== null) {
      if (Math.abs(scrollY - this.held) < 150) return;
      this.held = null;
    }
    const small = matchMedia('(max-width:860px)').matches;
    const top = $('.sticky-study').getBoundingClientRect().bottom;
    const focus = small ? top + (innerHeight - top) * 0.42 : innerHeight * 0.46;
    let next = null;
    for (const p of $$('[data-scene]', $('[data-panel="guide"]'))) {
      const r = p.getBoundingClientRect();
      if (r.top > focus) break;
      if (r.bottom > top + 8) next = p;
    }
    if (next === this.active) return;
    const had = this.active;
    had?.classList.remove('reading');
    next?.classList.add('reading');
    this.active = next;
    if (next || had) this.show(next);
  }
  show(p) {
    const { board } = this;
    this.busy = true;
    const line = p?.dataset.sceneLine || this.home;
    if (this.on && board.u !== line) board.load(line);
    if (board.u === line) {
      if (p?.dataset.arrows) board.setPlan(p.dataset.arrows.split(' '));
      else board.setMarks(p?.dataset.squares || '');
    } else if (board.u === this.home) board.setMarks();
    if (!p) this.study.sync();
    this.busy = false;
  }
}
export const smooth = () => (reduceMotion.matches ? 'instant' : 'smooth');
