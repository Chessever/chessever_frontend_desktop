import {
  icon,
  art,
  boardInner,
  notation,
  verdictIcon,
  verdictNames,
  uciArray,
  decodeBoard,
  pieceName,
  pieceAlt,
  sqAt,
  sqIndex,
  marker,
  point,
  sideInks,
  inks,
  bestInk,
} from './format.mjs';
import { Line } from './chess.mjs';
import { OwnLines, moveTree, branches, treeHtml } from './own-lines.mjs';
import {
  $$,
  $,
  on,
  dialog,
  modal,
  page,
  read,
  save,
  isTyping,
  isInteractive,
  label,
  reduceMotion,
  toast,
  hash,
} from './ui.mjs';
import { boardTools } from './tools.mjs';

// Someone who studies Black's side turns the board once. It stays that way on the
// next guide, until this browser tab is closed.
function turned(state) {
  try {
    if (state === undefined) return sessionStorage.getItem('chess.openings.flip') === '1';
    sessionStorage.setItem('chess.openings.flip', state ? '1' : '');
  } catch {
    /* Without storage every page starts with White at the bottom. */
  }
  return false;
}
export class Board {
  constructor() {
    this.root = $('#board');
    this.stage = $('.stage');
    this.line = new Line(page.line.u);
    this.seed = page.line.u;
    this.own = new OwnLines(page.id, { read, save });
    this.flip = false;
    this.prefs = {
      theme: '',
      speed: 1050,
      coords: true,
      targets: true,
      last: true,
      arrows: true,
      engineArrow: false,
      symbols: true,
      ...read('board', {}),
    };
    this.watchers = [];
    // The symbol of each move, by the moves that lead to it.
    this.verdicts = new Map();
    this.manual = new Map();
    this.history = [];
    this.best = '';
    this.marks = [];
    this.plan = null;
    this.previewMarks = [];
    this.selected = '';
    this.targets = new Map();
    this.bind();
    $('#notation').addEventListener('scroll', () => this.fadeNotation(), { passive: true });
    boardTools(this);
    this.render();
    const dock = () =>
      document.documentElement.style.setProperty('--dock', this.stage.offsetHeight + 'px');
    new ResizeObserver(() => {
      dock();
      this.syncPly();
    }).observe(this.stage);
    dock();
    this.setFlip(turned());
    // Moves played on this opening in another tab.
    window.addEventListener('storage', (e) => {
      if (e.key && e.key !== 'chess.openings.own-lines') return;
      this.own.refresh();
      this.paintSymbols();
    });
    document.fonts.ready.then(() => this.syncPly());
  }
  get fen() {
    return this.line.now;
  }
  get u() {
    return this.line.u;
  }
  get playing() {
    return !!this.timer;
  }
  watch(fn) {
    this.watchers.push(fn);
  }
  reset() {
    if (this.onReset?.()) return;
    if (location.hash.startsWith('#line=') || location.hash === '#start') hash('');
    this.load(this.seed);
  }
  // `mine` marks moves someone played or asked for. They stay on the board until
  // it is reset. See Study.paintMine.
  load(moves, ply = Infinity, marks = '', mine = false) {
    this.stop();
    try {
      this.line.load(moves, ply);
    } catch {
      toast('That move order couldn’t be played.');
      return false;
    }
    this.mine = mine;
    this.changed(marks);
    return true;
  }
  // Where forward leads once the moves on the board run out.
  get ahead() {
    return (this.line.end && this.onAhead?.(this.u)) || '';
  }
  go(where, stop = true) {
    if (stop) this.stop();
    const prev = this.line.ply;
    const { ahead } = this;
    if (ahead && where > prev) this.line.load(ahead, prev);
    this.line.seek(where);
    if (prev !== this.line.ply) this.changed();
  }
  play(u) {
    this.stop();
    this.unselect();
    try {
      this.line.add(u);
    } catch {
      this.note('That move isn’t legal here');
      return;
    }
    this.mine = true;
    if (this.keeps && !(this.seed + ' ').startsWith(this.u + ' ')) this.own.add(this.u);
    this.changed();
  }
  // A game or a trap has its own list of moves.
  get keeps() {
    return !this.elsewhere?.();
  }
  // A move in the notation that is not on the line on the board.
  visit(u) {
    const line = [this.line.moves.join(' '), ...this.own.lines].find((l) => (l + ' ').startsWith(u + ' '));
    this.load(line || u, uciArray(u).length, '', true);
  }
  // The opening, the moves someone played and the line on the board, as one tree.
  get tree() {
    return moveTree([this.seed, ...this.own.lines, this.line.moves.join(' ')]);
  }
  removeMove() {
    const { u } = this;
    this.own.remove(u, this.seed);
    this.load(uciArray(u).slice(0, -1), Infinity, '', true);
  }
  clearOwn() {
    this.own.clear();
    this.load(this.seed);
  }
  changed(marks = '') {
    this.note();
    if (this.restored) {
      const url = new URL(location.href);
      url.searchParams.delete('marks');
      history.replaceState(history.state, '', url);
      this.restored = false;
    }
    this.unselect();
    this.finishDrag();
    this.manual.clear();
    this.history = [];
    this.best = '';
    this.previewMarks = [];
    this.plan = null;
    this.marks = uciArray(marks);
    this.render();
    for (const fn of this.watchers) fn(this);
  }
  setFlip(state) {
    if (state === this.flip) return;
    this.flip = state;
    this.onFlip?.();
    this.stage.classList.toggle('flipped', state);
    this.unselect();
    this.finishDrag();
    this.root.innerHTML =
      boardInner(this.fen, this.u, state) +
      '<svg id="arrows" class="arrows" viewBox="0 0 800 800" aria-hidden="true"></svg>';
    this.render();
  }
  // Arrows for a plan, each written as the side and the two squares (wc1e3).
  // White's plans and Black's plans keep one color each across the guide.
  setPlan(list) {
    this.plan = new Map(list.map((v) => [v.slice(1), v[0]]));
    this.marks = [...this.plan.keys()];
    this.previewMarks = [];
    this.draw();
  }
  setMarks(marks = '') {
    this.plan = null;
    this.marks = uciArray(marks);
    this.previewMarks = [];
    this.draw();
  }
  preview(marks = '') {
    this.previewMarks = uciArray(marks);
    this.draw();
  }
  get annotations() {
    return Array.from(this.manual, ([s, ink]) => ink + s);
  }
  restoreMarks() {
    const values = new URL(location.href).searchParams.get('marks');
    if (!values || values.length > 200) return;
    for (const v of values.split('.').slice(0, 24)) {
      if (/^[RGBY](?:[a-h][1-8]){1,2}$/.test(v)) this.manual.set(v.slice(1), v[0]);
    }
    this.restored = true;
    this.draw();
  }
  remember() {
    this.history.push(new Map(this.manual));
    if (this.history.length > 32) this.history.shift();
  }
  markSquare(from, to, ink = 'G') {
    const k = from === to ? from : from + to;
    this.remember();
    if (this.manual.get(k) === ink) this.manual.delete(k);
    else {
      if (this.manual.size >= 24 && !this.manual.has(k))
        this.manual.delete(this.manual.keys().next().value);
      this.manual.set(k, ink);
    }
    this.draw();
  }
  undoMark() {
    if (this.history.length) this.manual = this.history.pop();
    this.draw();
  }
  get symbols() {
    return this.prefs.symbols;
  }
  verdictAt(ply) {
    return (
      (this.symbols && this.verdicts.get(this.line.moves.slice(0, ply).join(' '))) || ''
    );
  }
  setVerdict(path, code) {
    if ((this.verdicts.get(path) || '') === code) return;
    this.verdicts.set(path, code);
    if ((this.line.moves.join(' ') + ' ').startsWith(path + ' ')) this.paintSymbols();
  }
  // The symbol sits on the corner of the square the piece landed on, as in the
  // app. The square lights up once, when the move has just been played.
  paintSymbols() {
    const { line } = this;
    const codes = line.moves.map((_, i) => this.verdictAt(i + 1));
    const kept = this.keeps && this.own.lines.length;
    const sequence =
      line.moves.map((m, i) => m + codes[i]).join(' ') + (kept ? '|' + this.seed + this.own.lines : '');
    // Symbols of the other lines come and go with this one.
    if (this.shown !== sequence) {
      this.shown = sequence;
      const strip = $('#notation');
      const root = kept && this.tree;
      strip.classList.toggle('tree', !!root && branches(root));
      strip.innerHTML = root
        ? treeHtml(root, line.moves.join(' '), (u) => (this.symbols && this.verdicts.get(u)) || '')
        : notation(line.san, line.ply, (ply) => codes[ply - 1]);
      this.fit();
      this.syncPly();
      this.navigation();
      this.onSymbols?.();
    }
    const code = codes[line.ply - 1] || '';
    const at = code && line.last.slice(2, 4) + code + line.ply + this.flip;
    if (this.symbolAt === at && (!at || $('.verdict', this.root))) return;
    this.symbolAt = at;
    for (const el of $$('.verdict,.verdict-flash', this.root)) el.remove();
    if (!code) return;
    const [x, y] = point(line.last.slice(2, 4), this.flip).map((v) => (v - 50) / 100);
    const place = `style="--x:${x};--y:${y}"`;
    this.root.insertAdjacentHTML(
      'beforeend',
      `<span class="verdict-flash v-${code}" ${place}></span><span class="verdict" ${place}>${verdictIcon(code, '')}</span>`,
    );
  }
  bestMove(move) {
    const next = move?.slice(0, 4) || '';
    if (next === this.best) return;
    this.best = next;
    this.draw();
  }
  // White's arrows and Black's arrows keep one color each on every screen.
  // A square on its own, or an arrow from an empty square, stays green.
  sideInk(mark) {
    if (mark.length < 4) return inks.G;
    const [rows] = this.fen.split(' ');
    const row = rows.split('/')[8 - mark[1]].replace(/\d/g, (n) => ' '.repeat(n));
    const piece = row['abcdefgh'.indexOf(mark[0])];
    return !piece || piece === ' ' ? inks.G : sideInks[piece < 'a' ? 'w' : 'b'];
  }
  draw() {
    const auto = this.previewMarks.length
      ? this.previewMarks
      : this.prefs.arrows
        ? this.marks
        : [];
    const showBest =
      this.best &&
      this.prefs.engineArrow &&
      !this.manual.size &&
      !auto.length;
    const drag = this.pointer?.mark && this.pointer.to;
    $('#arrows').innerHTML =
      (showBest ? marker(this.best, this.flip, bestInk, 0.88) : '') +
      auto
        .map((v) =>
          this.manual.has(v) ? '' : marker(
                v,
                this.flip,
                this.plan && !this.previewMarks.length
                  ? sideInks[this.plan.get(v)]
                  : this.sideInk(v),
              ),
        )
        .join('') +
      Array.from(this.manual, ([s, ink]) => marker(s, this.flip, inks[ink])).join('') +
      (drag
        ? marker(this.pointer.from + drag, this.flip, inks[this.pointer.ink])
        : '');
  }
  note(text = '') {
    const el = $('#board-note');
    clearTimeout(this.noteTimer);
    if (!text) {
      el.hidden = true;
      return;
    }
    el.textContent = text;
    el.hidden = false;
    this.noteTimer = setTimeout(() => {
      el.hidden = true;
    }, 1750);
  }
  render() {
    const { game, turn, ply, last, san } = this.line;
    const array = decodeBoard(this.fen);
    const cells = $$('.square', this.root);
    const old = new Map(cells.map((c) => [c.dataset.sq, c.dataset.piece]));
    const newPieces = [],
      oldPieces = [];
    for (const c of cells) {
      const sq = c.dataset.sq;
      const sprite = pieceName(array[sqIndex(sq)]);
      if (old.get(sq) !== sprite) {
        if (old.get(sq)) oldPieces.push({ sq, sprite: old.get(sq) });
        if (sprite) newPieces.push({ sq, sprite, el: c });
        c.dataset.piece = sprite;
        c.setAttribute('aria-label', sq + ', ' + pieceAlt(sprite));
        $('.piece', c)?.remove();
        if (sprite) c.insertAdjacentHTML('beforeend', art(sprite));
      }
      c.classList.toggle('last', last.includes(sq));
      c.classList.toggle('friendly', sprite[0] === turn);
      c.classList.toggle('check', sprite === turn + 'K' && game.inCheck());
    }
    if (!this.ignoreAnimation && !reduceMotion.matches && newPieces.length <= 3) {
      for (const piece of newPieces) {
        const from = oldPieces.filter((o) => piece.sprite === o.sprite);
        if (from.length !== 1) continue;
        const [x, y] = point(from[0].sq, this.flip),
          [a, b] = point(piece.sq, this.flip);
        const el = $('.piece', piece.el);
        el.animate(
          [
            { transform: `translate(${(x - a) / 0.96}%,${(y - b) / 0.96}%)`, zIndex: 3 },
            { transform: 'translate(0,0)', zIndex: 3 },
          ],
          { duration: 165, easing: 'cubic-bezier(.2,.65,.35,1)' },
        );
      }
    }
    this.ignoreAnimation = false;
    const { text: turnText, detail } = this.line.status;
    const symbol = this.verdictAt(ply);
    const description = [symbol && san[ply - 1] + ', ' + verdictNames[symbol], turnText, detail]
      .filter(Boolean)
      .join('. ');
    $('#turn').textContent = description;
    this.root.setAttribute(
      'aria-label',
      'Chessboard. ' +
        description +
        '. Click or drag to move. Arrow keys move focus, Enter selects.',
    );
    this.paintSymbols();
    this.syncPly();
    this.navigation();
    this.draw();
  }
  // Lines next to each other need rows. The board gives them up to three, two on
  // a phone, and after that they scroll.
  fit() {
    const strip = $('#notation');
    const root = document.documentElement.style;
    const most = matchMedia('(max-width: 860px)').matches ? 2 : 3;
    let rows = 1;
    root.setProperty('--rows', rows);
    if (!strip.classList.contains('tree')) return;
    while (rows < most && strip.scrollHeight > strip.clientHeight + 6) root.setProperty('--rows', ++rows);
  }
  fadeNotation() {
    const strip = $('#notation');
    strip.classList.toggle('has-before', strip.scrollLeft > 1);
    strip.classList.toggle(
      'has-after',
      strip.scrollWidth - strip.clientWidth - strip.scrollLeft > 1,
    );
  }
  syncPly() {
    const strip = $('#notation');
    $('[aria-current]', strip)?.removeAttribute('aria-current');
    const active = $(`[data-ply="${this.line.ply}"]`, strip);
    if (!active) {
      strip.scrollLeft = 0;
      this.fadeNotation();
      return;
    }
    active.setAttribute('aria-current', 'step');
    const outer = strip.getBoundingClientRect(),
      inner = active.getBoundingClientRect();
    if (strip.classList.contains('tree')) {
      // Whole rows. The first line stays where it is when there is room for it.
      const row = parseFloat(getComputedStyle(strip).lineHeight);
      const first = strip.firstElementChild;
      const held = first.offsetHeight + row <= strip.clientHeight + 1 ? first.offsetHeight : 0;
      strip.classList.toggle('held', !!held);
      if (held && first.contains(active)) return;
      if (inner.top < outer.top + held || inner.bottom > outer.bottom) {
        const at = Math.floor((inner.top - outer.top + strip.scrollTop) / row);
        strip.scrollTop = (at + 1) * row - strip.clientHeight;
      }
      return;
    }
    if (inner.left < outer.left + 14 || inner.right > outer.right - 14) {
      strip.scrollLeft += inner.left - outer.left - outer.width * 0.55;
    }
    this.fadeNotation();
  }
  navigation() {
    const { line, ahead } = this;
    for (const b of $$('[data-action]', this.stage)) {
      const key = b.dataset.action;
      if (key === 'flip') continue;
      if (key === 'reset') {
        label(b, 'Return to the opening (R)');
        continue;
      }
      b.disabled =
        key === 'play'
          ? !line.moves.length && !ahead
          : ['first', 'prev'].includes(key)
            ? line.first
            : line.end && !ahead;
      if (key === 'play') {
        b.innerHTML = icon(this.playing ? 'pause' : 'play', 19);
        label(b, this.playing ? 'Pause playback (Space)' : 'Replay line (Space)');
      }
    }
    $('#notation').tabIndex = -1;
  }
  stop() {
    if (!this.playing) return;
    clearTimeout(this.timer);
    this.timer = null;
    this.navigation();
    this.onPlay?.(false);
    this.onPlayState?.();
  }
  toggle() {
    if (this.playing) {
      this.stop();
      return;
    }
    if (this.line.end && !this.ahead) this.go(0);
    this.run();
  }
  replay(moves, from = 0) {
    if (this.load(moves, from)) this.run();
  }
  run() {
    if ((this.line.end && !this.ahead) || this.playing) return;
    const step = () => {
      this.go(this.line.ply + 1, false);
      if (this.line.end) {
        this.stop();
        return;
      }
      this.timer = setTimeout(step, this.pace?.() || this.prefs.speed);
    };
    // The first move answers the click.
    this.timer = setTimeout(step, 350);
    this.navigation();
    this.onPlay?.(true);
    this.onPlayState?.();
  }
  action(key) {
    switch (key) {
      case 'first':
        this.go(0);
        break;
      case 'prev':
        this.go(this.line.ply - 1);
        break;
      case 'next':
        this.go(this.line.ply + 1);
        break;
      case 'last':
        this.go(Infinity);
        break;
      case 'play':
        this.toggle();
        break;
      case 'flip':
        this.setFlip(!this.flip);
        turned(this.flip);
        break;
      case 'reset':
        this.reset();
        break;
    }
  }
  cell(sq) {
    return $(`[data-sq="${sq}"]`, this.root);
  }
  unselect() {
    this.selected = '';
    this.targets.clear();
    for (const c of $$('.target,.selected,.drag-over', this.root)) {
      c.classList.remove('target', 'selected', 'drag-over');
      c.removeAttribute('aria-pressed');
    }
  }
  select(sq) {
    this.unselect();
    const cell = this.cell(sq);
    if (!cell?.classList.contains('friendly')) return;
    this.selected = sq;
    cell.classList.add('selected');
    cell.setAttribute('aria-pressed', 'true');
    for (const m of this.line.game.moves({ square: sq, verbose: true })) {
      const tos = [m.to];
      if (m.isKingsideCastle()) tos.push('h' + sq[1]);
      if (m.isQueensideCastle()) tos.push('a' + sq[1]);
      for (const to of tos) {
        this.cell(to).classList.add('target');
        if (!this.targets.has(to)) this.targets.set(to, []);
        this.targets.get(to).push(m.lan);
      }
    }
  }
  choose(sq) {
    if (!sq) {
      this.unselect();
      return;
    }
    if (this.targets.has(sq)) {
      const list = this.targets.get(sq);
      if (list.length === 1) this.play(list[0]);
      else {
        this.unselect();
        const boxes = list
          .slice()
          .reverse()
          .map((u) => {
            const piece = this.line.turn + u[4].toUpperCase();
            return `<button aria-label="Promote to ${pieceAlt(piece)}" data-promote="${u}">${art(piece)}</button>`;
          });
        const dialogBox = modal('Promote pawn', `<div class="promote">${boxes.join('')}</div>`);
        on(
          '[data-promote]',
          (b) => {
            dialog.close();
            this.play(b.dataset.promote);
          },
          'click',
          $('.promote', dialogBox),
        );
      }
    } else if (this.selected === sq) this.unselect();
    else this.select(sq);
  }
  pointerSquare(e) {
    const r = this.root.getBoundingClientRect();
    const x = Math.floor((8 * (e.clientX - r.left)) / r.width),
      y = Math.floor((8 * (e.clientY - r.top)) / r.height);
    return x >= 0 && x < 8 && y >= 0 && y < 8 ? sqAt(x + 8 * y, this.flip) : '';
  }
  finishDrag() {
    if (!this.pointer) return;
    this.pointer.ghost?.remove();
    $('.dragging', this.root)?.classList.remove('dragging');
    $('.drag-over', this.root)?.classList.remove('drag-over');
    this.pointer = null;
    this.draw();
  }
  pointerDown(e) {
    const cell = e.target.closest('.square');
    if (!cell || !e.isPrimary || ![0, 2].includes(e.button) || this.pointer) return;
    this.note();
    const from = cell.dataset.sq,
      mark = e.button === 2;
    this.stop();
    if (!mark) {
      if (this.manual.size) {
        this.remember();
        this.manual.clear();
        this.draw();
      }
      this.setMarks();
    }
    const piece = cell.classList.contains('friendly') && !this.targets.has(from) && !mark;
    // A mouse leaves no focus behind, on a square or on a button used before, so
    // the arrow keys go through the moves again.
    if (piece || mark || e.pointerType === 'mouse') e.preventDefault();
    if (e.pointerType === 'mouse' && document.activeElement !== document.body)
      document.activeElement?.blur();
    this.root.setPointerCapture(e.pointerId);
    this.pointer = {
      id: e.pointerId,
      x: e.clientX,
      y: e.clientY,
      from,
      piece,
      mark,
      right: e.button === 2,
      ink: e.shiftKey ? 'R' : e.altKey ? 'B' : e.ctrlKey ? 'Y' : 'G',
      cell,
      wasSelected: this.selected === from,
    };
    if (piece) this.select(from);
    if (mark) this.unselect();
  }
  pointerMove(e) {
    const p = this.pointer;
    if (!p || e.pointerId !== p.id) return;
    if (!p.drag && Math.hypot(e.clientX - p.x, e.clientY - p.y) < 5) return;
    p.drag = true;
    const target = this.pointerSquare(e);
    if (p.to !== target) {
      p.to = target;
      $('.drag-over', this.root)?.classList.remove('drag-over');
      if (target && p.piece) this.cell(target).classList.add('drag-over');
      if (p.mark) this.draw();
    }
    if (!p.piece) return;
    if (!p.ghost) {
      const ghost = $('img', p.cell).cloneNode();
      ghost.className = 'drag-piece';
      ghost.style.width = p.cell.offsetWidth * (e.pointerType === 'touch' ? 1.42 : 1) + 'px';
      p.ghost = ghost;
      p.cell.classList.add('dragging');
      document.body.append(ghost);
    }
    p.ghost.style.left = e.clientX + 'px';
    p.ghost.style.top = e.clientY - (e.pointerType === 'touch' ? 14 : 0) + 'px';
  }
  pointerUp(e) {
    const p = this.pointer;
    if (!p || e.pointerId !== p.id) return;
    const to = this.pointerSquare(e);
    this.finishDrag();
    if (!to) {
      this.unselect();
      return;
    }
    if (p.mark) {
      this.markSquare(p.from, to, p.ink);
    } else if (p.piece) {
      if (to !== p.from && this.targets.has(to)) {
        this.ignoreAnimation = true;
        this.choose(to);
        this.ignoreAnimation = false;
      } else if ((p.wasSelected && !p.drag) || to !== p.from) this.unselect();
    } else if (!p.drag) this.choose(to);
  }
  bind() {
    const root = this.root;
    // Suppress the compatibility click after a piece gesture. Some mobile
    // browsers fold a fast subsequent tap into that gesture otherwise.
    root.addEventListener(
      'touchstart',
      (e) => {
        if (
          e.touches.length === 1 &&
          e.target.closest('.friendly,.target') &&
          e.cancelable
        )
          e.preventDefault();
      },
      { passive: false },
    );
    root.addEventListener('contextmenu', (e) => e.preventDefault());
    root.addEventListener('pointerdown', (e) => this.pointerDown(e));
    root.addEventListener('pointermove', (e) => this.pointerMove(e));
    root.addEventListener('pointerup', (e) => this.pointerUp(e));
    root.addEventListener('pointercancel', () => {
      this.finishDrag();
      this.unselect();
    });
    root.addEventListener('lostpointercapture', () => this.finishDrag());
    on(
      '.square',
      (el, e) => {
        if (e.detail === 0) {
          this.stop();
          this.note();
          this.choose(el.dataset.sq);
        }
      },
      'click',
      root,
    );
    on(
      '.square',
      (el, e) => {
        const i = sqIndex(el.dataset.sq, this.flip);
        const n = { ArrowLeft: -1, ArrowRight: 1, ArrowDown: 8, ArrowUp: -8 }[e.key];
        if (!n) return;
        e.preventDefault();
        e.stopPropagation();
        if (
          i + n < 0 ||
          i + n > 63 ||
          (Math.abs(n) === 1 && Math.floor(i / 8) !== Math.floor((i + n) / 8))
        )
          return;
        const target = this.cell(sqAt(i + n, this.flip));
        $('.square[tabindex="0"]', root).tabIndex = -1;
        target.tabIndex = 0;
        target.focus({ preventScroll: true });
      },
      'keydown',
      root,
    );
    on('[data-action]', (b) => this.action(b.dataset.action));
    on('[data-ply]', (b) => this.go(Number(b.dataset.ply)));
    on('[data-node]:not([data-ply])', (b) => this.visit(b.dataset.node));
    on(
      '[data-action],[data-ply],[data-node]',
      (b, e) => {
        if (e.pointerType === 'mouse') e.preventDefault();
      },
      'pointerdown',
    );
    document.addEventListener('keydown', (e) => {
      if (
        e.defaultPrevented ||
        e.metaKey ||
        e.ctrlKey ||
        e.altKey ||
        isTyping(e.target) ||
        dialog.open
      )
        return;
      if (e.key === 'Escape') {
        this.unselect();
        this.manual.clear();
        this.history = [];
        this.setMarks();
        this.stop();
        return;
      }
      if (this.manual.size && e.key.toLowerCase() === 'z') {
        this.undoMark();
        return;
      }
      if (e.key === ' ' && isInteractive(e.target)) return;
      const key = {
        ArrowLeft: 'prev',
        ArrowRight: 'next',
        Home: 'first',
        End: 'last',
        ' ': 'play',
        f: 'flip',
        F: 'flip',
        r: 'reset',
        R: 'reset',
      }[e.key];
      if (!key) return;
      e.preventDefault();
      // Held down, the arrows go on. The others would switch back and forth.
      if (!e.repeat || ['prev', 'next'].includes(key)) this.action(key);
    });
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) this.stop();
    });
  }
}
