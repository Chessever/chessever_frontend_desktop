import { $, $$, on, read, save, reduceMotion } from './ui.mjs';
import { page } from './ui.mjs';

// While someone reads the guide, the board shows what the paragraph is
// about: the line it names, or arrows for the plan. The scene data is built
// from the article text (data/scenes.json) and sits on each paragraph.
export class Reading {
  constructor(study) {
    this.study = study;
    this.board = study.board;
    this.on = read('follow', true);
    this.active = null;
    this.held = null;
    this.paint();
    on('[data-follow]', () => {
      this.on = !this.on;
      save('follow', this.on);
      this.paint();
      if (this.on) this.board.mine = false;
      this.release(!this.board.mine);
      if (this.on) this.update();
    });
    let frame = 0;
    const queue = () => {
      frame ||= requestAnimationFrame(() => {
        frame = 0;
        this.update();
      });
    };
    window.addEventListener('scroll', queue, { passive: true });
    window.addEventListener('resize', queue);
    // A tapped line or a drawing stays on the board until the reader scrolls
    // on, and moves someone played until the board is reset.
    this.board.watch(() => {
      if (!this.busy) this.hold();
    });
  }
  hold() {
    this.held = scrollY;
  }
  paint() {
    const button = $('[data-follow]');
    if (button) button.setAttribute('aria-checked', String(this.on));
  }
  release(reset = false) {
    this.active?.classList.remove('reading');
    const had = this.active;
    this.active = null;
    this.held = null;
    if (reset && had) this.show(null);
  }
  get ready() {
    const { study, board } = this;
    return (
      this.on &&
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
    const line = p?.dataset.sceneLine || page.defaultGuide || page.line.u;
    if (board.u !== line) board.load(line);
    if (p?.dataset.arrows) board.setPlan(p.dataset.arrows.split(' '));
    else board.setMarks(p?.dataset.squares || '');
    if (!p) this.study.sync();
    this.busy = false;
  }
}
export const smooth = () => (reduceMotion.matches ? 'instant' : 'smooth');
