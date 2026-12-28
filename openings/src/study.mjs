import {
  icon,
  escape as h,
  words,
  refPath,
  guidePath,
  positionKey,
  fileMode,
  splitTitle,
  lastName,
} from './format.mjs';
import { refreshSaved } from './navigation.mjs';
import { $$, $, on, page, catalog, hash, toast, modal, close } from './ui.mjs';
import { Explorer } from './explorer.mjs';
import { GameView, played } from './games.mjs';
import { TrapView } from './traps.mjs';
import { Reading } from './reading.mjs';
import { lineBoards } from './line-boards.mjs';
import { starterCard } from './library.mjs';
import { Line, knownPosition } from './chess.mjs';

// Wide screens show three panes, like a game on chessever.com: moves and
// games on the left, the board, and the guide on the right. Narrower screens
// put the left pane's sections in the same tabs as the guide.
const roomy = matchMedia('(min-width:1180px)');
const pane = $('.side-body');
const inPane = new Set(['explorer', 'games']);
const stage = $('.stage');
const tabs = $('.sticky-study');
const mast = $('.mast');
const headerHeight = () =>
  stage && getComputedStyle(stage).position === 'sticky' && matchMedia('(max-width:860px)').matches
    ? stage.offsetHeight
    : mast && getComputedStyle(mast).position === 'sticky'
      ? mast.offsetHeight
      : 0;
// What stays above the text: the tabs, and in a game its players or, on a
// phone, the way back.
const pinned = () => {
  const bar = $('.game-top .game-bar');
  const game = bar?.offsetParent ? bar.parentElement.offsetHeight || bar.offsetHeight : 0;
  return (tabs?.offsetHeight || 0) + game;
};
const obstruction = () => headerHeight() + pinned();
export function reveal(element, force = false) {
  if (!element) return;
  if (pane?.contains(element)) {
    const box = pane.getBoundingClientRect(),
      at = element.getBoundingClientRect();
    if (force || at.top < box.top || at.bottom > box.bottom) pane.scrollTop += at.top - box.top - 8;
    return;
  }
  const r = element.getBoundingClientRect();
  const offset = obstruction() + 11;
  if (force || r.top < offset - 2 || r.bottom > innerHeight - 8) {
    const where = r.top + scrollY - offset;
    scrollTo({ top: Math.max(0, where), behavior: 'instant' });
  }
}
export class Study {
  constructor(board) {
    this.board = board;
    this.explorer = new Explorer(board);
    this.games = new GameView(this);
    this.traps = new TrapView(this);
    this.split = roomy.matches && !!pane;
    this.side = 'explorer';
    this.placePanels();
    roomy.addEventListener('change', () => {
      const { split, tab, side } = this;
      this.split = roomy.matches && !!pane;
      if (split === this.split) return;
      this.placePanels();
      if (this.split) {
        // Whatever was open keeps its place in the pane it belongs to.
        if (inPane.has(tab)) this.side = tab;
        this.tab = inPane.has(tab) ? this.home : tab;
      } else if (this.last === side || this.games.origin) this.tab = this.games.origin ? 'games' : side;
      this.paintPanels();
      this.explorer.setTab(this.listTab());
    });
    this.explorer.onPageTop = (name = 'explorer') => this.showTop(false, name);
    // At the end of a line, forward goes on with the guide's main line.
    board.onAhead = (u) => {
      if (this.games.origin || this.traps.active) return '';
      const main = page.main || [];
      const exact = main.find((l) => l.u.startsWith(u ? u + ' ' : '') && l.u !== u);
      if (exact || !u) return exact?.u || '';
      // The same position by another move order, or one that gets there when
      // both sides play the moves of the line that are still missing.
      const played = words(u);
      for (const l of main) {
        const line = (l.line ??= new Line(l.u));
        const keys = (l.keys ??= line.states.map(positionKey));
        const left = [0, 1].map((side) =>
          line.moves.filter((m, i) => i % 2 === side && !played.includes(m)),
        );
        const path = [...played];
        for (let extra = 0; extra < 5; extra++) {
          let state;
          try {
            state = new Line(path).now;
          } catch {
            break;
          }
          const at = keys.indexOf(positionKey(state));
          if (at >= 0) {
            if (at < line.moves.length) return path.concat(line.moves.slice(at)).join(' ');
            break;
          }
          const move = left[path.length % 2].shift();
          if (!move) break;
          path.push(move);
        }
      }
      return '';
    };
    board.navigation();
    this.bind();
    if ($('[data-scene]')) this.reading = new Reading(this);
  }
  // The section on the right when nothing else is asked for.
  get home() {
    return $('[data-panel="guide"]') ? 'guide' : 'lines';
  }
  shows(name) {
    return this.tab === name || (this.split && this.side === name);
  }
  listTab() {
    return this.split ? this.side : this.tab;
  }
  placePanels() {
    if (!pane) return;
    const main = $('.panels');
    for (const name of ['games', 'explorer'])
      (this.split ? pane : main).prepend($('[data-panel="' + name + '"]'));
    document.body.classList.toggle('three-panes', this.split);
    this.games.place();
  }
  paintPanels() {
    for (const el of $$('[data-panel]')) el.hidden = !this.shows(el.dataset.panel);
    for (const link of $$('[data-tab]')) {
      if (this.shows(link.dataset.tab)) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
    const tools = $('.tab-tools');
    if (tools) tools.hidden = this.tab !== 'guide';
    this.paintMine();
  }
  keepInView(element) {
    reveal(element);
  }
  offset(name) {
    return this.split && inPane.has(name) ? pane.scrollTop : scrollY;
  }
  scrollBack(name, top) {
    if (this.split && inPane.has(name)) pane.scrollTop = top;
    else scrollTo({ top, behavior: 'instant' });
  }
  showTop(force = false, name = this.last) {
    if (this.split && inPane.has(name)) {
      pane.scrollTop = 0;
      return;
    }
    const content = $('.panels');
    const rect = content.getBoundingClientRect();
    const y = obstruction();
    if (force || rect.top < y - 4 || rect.top > innerHeight - 165)
      scrollTo({ top: scrollY + rect.top - y, behavior: 'instant' });
  }
  writeTab() {
    const tab = this.last;
    if (tab === 'explorer') {
      const u = this.board.u;
      if (this.reference && u === this.board.seed) hash('ref=' + this.reference.id);
      else hash(u === page.line.u ? (this.split || !page.id ? '' : 'explorer') : u ? 'line=' + u.replaceAll(' ', '.') : 'start');
      return;
    }
    if (tab === 'games') {
      const u = this.board.u;
      hash(u === page.line.u ? 'games' : 'games=' + (u ? u.replaceAll(' ', '.') : 'start'));
    } else hash(tab === 'guide' ? '' : tab);
  }
  setReference(item = null) {
    this.board.reference = this.reference = item;
    this.board.seed = item?.lines[0].u ?? page.line.u;
    this.paintReference();
  }
  paintReference() {
    const item = this.shows('explorer') ? this.reference : null;
    if (!item && !this.refHeader) return;
    const heading = $('.intro-heading');
    const deck = $('.intro-deck'),
      facts = $('.intro .suits'),
      badge = facts && $('.eco', facts);
    if (item) {
      this.refHeader ??= {
        original: heading.innerHTML,
        code: badge?.textContent,
        title: document.title,
      };
      const name = splitTitle(item.title);
      const code = item.lines[0].e || item.eco;
      heading.innerHTML = `<h1 class="${name.length > 30 ? 'long' : ''}" title="${h(item.title)}">${h(name)}</h1>`;
      if (badge) badge.textContent = code;
      facts?.classList.add('of-line');
      document.title = item.title + ' | ChessEver' + (fileMode ? ' · Offline' : '');
      deck.hidden = true;
    } else {
      heading.innerHTML = this.refHeader.original;
      if (badge) badge.textContent = this.refHeader.code;
      facts?.classList.remove('of-line');
      document.title = this.refHeader.title;
      deck.hidden = false;
      this.refHeader = null;
    }
    const button = $('.intro-actions [data-save]');
    if (button) {
      button.dataset.save = item?.id || page.seedId;
      button.dataset.saveName = item?.title || page.title;
      refreshSaved();
    }
  }
  select(name, options = {}) {
    if (!$('[data-panel="' + name + '"]')) return;
    const aside = this.split && inPane.has(name);
    if (!options.keep && (!this.split || options.initial))
      this.games.close(false, options.initial);
    if (!aside) this.traps.close();
    if ((aside ? this.side : this.tab) !== name) {
      this.board.stop();
      if (this.tab === 'guide') {
        this.reading?.release(!this.board.mine);
      }
    }
    if (aside) this.side = name;
    else this.tab = name;
    if (this.split && inPane.has(this.tab ?? 'explorer')) this.tab = this.home;
    this.last = name;
    this.paintReference();
    this.paintPanels();
    if (options.keep) {
      this.explorer.tab = name;
      return;
    }
    if (aside || !this.split || options.initial) this.explorer.setTab(this.listTab());
    if (!options.initial && !this.games.origin) this.writeTab();
    if (['lines', 'traps'].includes(name)) lineBoards(name);
    this.sync();
    this.onVideoContext?.();
    if (!options.initial) this.showTop();
  }
  async route() {
    const fragment = location.hash.slice(1);
    const [type, token] = fragment.split('=');
    const section = $$('[data-section]').find((el) => el.id === fragment);
    // A hash navigation can replace a game or position without
    // reloading the page. Clear the old state before applying the target.
    const onPage = !!this.tab;
    if (onPage) {
      this.board.stop();
      this.games.close(false, true);
      this.traps.close();
      if (this.reference) this.setReference();
    }
    const tab =
      ['guide', 'lines', 'traps', 'games', 'videos'].includes(type) &&
      $('[data-tab="' + type + '"]')
        ? type
        : ['game', 'games'].includes(type)
          ? 'games'
          : (section || !type) && $('[data-panel="guide"]')
            ? 'guide'
            : 'explorer';
    if (onPage && (!token || section) && this.board.u !== page.line.u) this.board.load(page.line.u);
    this.select(tab, { initial: true });
    if (type === 'traps' && token) {
      this.traps.route(token);
    } else if (type === 'game' && token) {
      await this.games.route(token);
    } else if (type === 'games' && token && token.length < 3200) {
      this.board.load(token === 'start' ? '' : token.split('.'), Infinity, '', true);
    } else if (type === 'ref' && token) {
      try {
        const item =
          page.references?.find((o) => o.id === token) ?? (await catalog()).byId.get(token);
        if (location.hash !== '#' + fragment) return;
        if (!item || item.article) return;
        if (item.guide !== page.id) {
          location.assign(refPath(item));
          return;
        }
        this.setReference(item);
        this.board.stage.classList.remove('compact');
        this.board.load(this.board.seed);
        this.sync();
      } catch {
        toast('This variation couldn’t be loaded.');
      }
    } else if (type === 'line' && token && token.length < 3200) {
      this.board.stage.classList.remove('compact');
      this.board.load(token.split('.'), Infinity, '', true);
    } else if (type === 'start') this.board.load('', 0, '', true);
    else if (section) this.openSection(section);
    if (['explorer', 'guide', 'lines', 'traps', 'games', 'videos'].includes(type)) {
      requestAnimationFrame(() => {
        if (location.hash !== `#${fragment}`) return;
        if (matchMedia('(min-width:861px) and (min-height:680px)').matches)
          scrollTo({ top: 0, behavior: 'instant' });
        else this.showTop(true);
      });
    }
  }
  showChapter(item) {
    if (!item) return;
    item.focus({ preventScroll: true });
    reveal(item.closest('.chapter'), true);
  }
  contents() {
    const current = obstruction() + 35;
    const items = $$('[data-section]');
    const active = items.filter((node) => node.getBoundingClientRect().top <= current).at(-1);
    const option = (id, title, selected) =>
      `<a href="#${id}" data-jump ${selected ? 'aria-current="location"' : ''}>${h(title)}${icon('chevron-right', 16)}</a>`;
    const list = items
      .map((node) => option(node.id, $('h2', node).textContent, node === active))
      .join('');
    modal(
      'Guide contents',
      `<nav class="contents-list" aria-label="On this page">${option('guide', 'Introduction', !active)}${list}</nav>`,
      'toc-dialog',
    );
  }
  openSection(node) {
    const heading = $('h2', node);
    heading.tabIndex = -1;
    heading.focus({ preventScroll: true });
    reveal(node, true);
  }
  sync() {
    const board = this.board;
    if (page.idea) {
      const home =
        this.tab === 'guide' &&
        !this.reading?.active &&
        !this.games.origin &&
        positionKey(board.fen) === page.idea.key;
      if (home && !board.marks.length) board.setMarks(page.idea.marks);
      if (
        this.showingIdea &&
        !home &&
        board.marks.join(' ') === page.idea.marks
      )
        board.setMarks();
      this.showingIdea = home;
    }
    for (const el of $$('.line-step.active[data-line],.inline-move.active'))
      el.classList.remove('active');
    if (board.u) {
      for (const b of $$('[data-line]')) {
        if (!b.classList.contains('line-step') && !b.classList.contains('inline-move')) continue;
        const u = b.dataset.line;
        const match = b.dataset.step
          ? +b.dataset.step === board.line.ply && (u === board.u || u.startsWith(board.u + ' '))
          : u === board.u;
        b.classList.toggle('active', match);
      }
    }
    const session = $('#session');
    const item = this.reference;
    if (item && board.u === item.lines[0].u && !this.shows('explorer')) {
      session.innerHTML = `<div><span>${h(item.title)}</span><button class="link-button" data-clear-ref>Reset</button></div>`;
      session.hidden = false;
    } else if (!session.hidden) {
      session.hidden = true;
      session.replaceChildren();
    }
  }
  // The guide of the opening that the moves on the board reached, when it is
  // another one than this page.
  reachedGuide() {
    const { line } = this.board;
    for (let ply = line.ply; ply > 0; ply--) {
      const hit = knownPosition(this.book, line.states[ply], line.moves.slice(0, ply).join(' '));
      if (!hit) continue;
      const { item } = hit;
      const guide = this.book.byId.get(item.article ? item.id : item.covered || item.guide);
      return guide?.article && guide.id !== page.id ? guide : null;
    }
    return null;
  }
  // A bar under the tabs when someone's own moves reached another opening, with
  // its guide and the way back. While the board follows the guide it also says
  // that these moves stay.
  paintMine() {
    const box = $('#own-moves');
    const mine = !!this.board.mine && !this.games.origin && !this.traps.active;
    if (mine && !this.book)
      catalog()
        .then((book) => {
          this.book = book;
          this.paintMine();
        })
        .catch(() => {});
    const guide = mine && this.book && this.reachedGuide();
    box.hidden =
      !mine || ['lines', 'traps'].includes(this.tab) || (!guide && !(page.id && this.reading?.on));
    if (box.hidden) {
      box.replaceChildren();
      return;
    }
    box.innerHTML =
      (guide
        ? `<a class="primary" href="${guidePath(guide.id)}">${icon('book-open', 16)}Open the <span>${h(lastName(guide.title).replace(/ Variation$/, ''))}</span> guide</a>`
        : '<span>Your moves stay on the board</span>') +
      (page.id
        ? `<button type="button" class="link-button" data-action="reset">${icon('rotate-ccw', 15)}Reset board</button>`
        : '');
  }
  // From move one: the openings that the moves on the board can still become.
  async paintStarters() {
    const box = $('#starters');
    if (!box) return;
    const { board } = this;
    this.popular ??= box.innerHTML;
    if (!board.u) {
      box.innerHTML = this.popular;
      return;
    }
    const { u, fen } = board;
    let book;
    try {
      book = await catalog();
    } catch {
      return;
    }
    if (board.u !== u) return;
    // Another move order of a known position counts as that position.
    const paths = [u, knownPosition(book, fen, u)?.line.u].filter(Boolean);
    const list = book.items
      .filter((o) => o.article && o.lines.some((l) => paths.some((p) => (l.u + ' ').startsWith(p + ' '))))
      .sort((a, b) => (b.pop || 0) - (a.pop || 0))
      .slice(0, 20);
    // Past the last guide the list stays with the openings on the way here.
    if (list.length) box.innerHTML = `<h2>Openings from here</h2>` + list.map(starterCard).join('');
  }
  bind() {
    const board = this.board;
    board.watch(() => {
      this.sync();
      this.paintMine();
      this.paintStarters();
      // Reading moves the board too. Only a move someone made is a link.
      if (this.reading?.busy) return;
      if (
        this.shows('explorer') &&
        !this.games.origin &&
        /^(?:#(?:line=|ref=|start$|explorer$)|$)/.test(location.hash)
      ) {
        this.last = 'explorer';
        this.writeTab();
      }
      if (
        this.shows('games') &&
        !this.games.origin &&
        /^#games(?:=|$)/.test(location.hash)
      ) {
        this.last = 'games';
        this.writeTab();
      }
    });
    on('[data-contents]', () => this.contents());
    on('[data-idea]', () => {
      this.games.leave();
      board.stage.classList.remove('compact');
      if (positionKey(board.fen) !== page.idea.key) board.load(page.defaultGuide);
      board.setMarks(page.idea.marks);
      // A direct request can preview a diagram even with automatic
      // teaching arrows switched off. Keep the reader's preference.
      if (!board.prefs.arrows) board.preview(page.idea.marks);
    });
    on('[data-line-games]', async (link) => {
      // The database answers for the first ten moves of a line.
      const u = await played(words(page.main[link.dataset.lineGames].u).slice(0, 20).join(' '));
      this.explorer.showKind('all');
      this.select('games');
      board.load(u, Infinity, '', true);
      this.showTop(true, 'games');
    });
    on('[data-jump]', (link, e) => {
      if (e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
      e.preventDefault();
      close();
      const id = link.hash.split('#').at(-1);
      hash(id);
      if (id === 'guide') this.showTop(true);
      else this.openSection(document.getElementById(id));
    });
    on('[data-tab]', (link, e) => {
      if (e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
      e.preventDefault();
      if (this.shows(link.dataset.tab)) {
        if (link.dataset.tab === 'games' && this.games.origin && !this.split) {
          this.games.back();
          return;
        }
        if (link.dataset.tab === 'traps' && this.traps.active) {
          this.traps.back();
          return;
        }
      }
      this.select(link.dataset.tab);
    });
    // "Keep going" at the end of a guide.
    on('[data-next]', (b) => {
      if (b.dataset.next === 'games') this.explorer.showKind('model');
      this.select(b.dataset.next);
      this.showTop(true);
    });
    on('[data-all-games]', (b) => {
      this.explorer.showKind(b.dataset.kind);
      this.select('games');
      this.showTop(true);
    });
    on('[data-clear-ref]', () => {
      this.setReference();
      board.reset();
      this.writeTab();
    });
    on('[data-citation]', (link, e) => {
      e.preventDefault();
      const item = document.getElementById('source-' + link.dataset.citation);
      if (item) {
        item.closest('details').open = true;
        item.classList.add('cited');
        reveal(item, true);
        $('a', item)?.focus({ preventScroll: true });
        setTimeout(() => item.classList.remove('cited'), 2400);
      }
    });
    on('[data-line]', (b) => {
      this.games.leave();
      this.traps.leave();
      const ply = b.dataset.step ? +b.dataset.step : Infinity;
      board.stage.classList.remove('compact');
      // A move in a sentence brings the rest of its line along, so forward
      // plays on from it.
      const full = b.classList.contains('inline-move')
        ? $$('[data-line]', b.closest('p,li,dd') || b.parentElement)
            .map((el) => el.dataset.line)
            .filter((u) => u.startsWith(b.dataset.line + ' '))
            .sort((x, y) => y.length - x.length)[0]
        : '';
      if (full) board.load(full, words(b.dataset.line).length);
      else board.load(b.dataset.line, ply, b.dataset.visual || '');
      if (b.classList.contains('inline-move')) board.setMarks(board.line.last.slice(0, 4));
      if (b.closest('.starter-choice')) this.select('explorer');
    });
    on('[data-square]', (b) => {
      board.stage.classList.remove('compact');
      board.setMarks(b.dataset.square);
      for (const el of $$('.inline-square.active')) el.classList.remove('active');
      b.classList.add('active');
    });
    on(
      '[data-line],[data-square]',
      (b, e) => {
        if (e.pointerType === 'touch') return;
        if (b.dataset.square) {
          board.preview(b.dataset.square);
          return;
        }
        const path = words(b.dataset.line);
        const index = b.dataset.step ? +b.dataset.step - 1 : path.length - 1;
        if (index === board.line.ply && path.slice(0, index).join(' ') === board.u)
          board.preview(path[index].slice(0, 4));
      },
      'pointerover',
    );
    on('[data-line],[data-square]', () => board.preview(), 'pointerout');
    on('[data-replay]', (b) => {
      this.games.leave();
      this.traps.leave();
      board.stage.classList.remove('compact');
      if (board.playing && board.line.moves.join(' ') === b.dataset.replay) {
        board.stop();
        return;
      }
      board.replay(b.dataset.replay, Number(b.dataset.from) || 0);
    });
    window.addEventListener('hashchange', () => {
      // Back to the place where a game or a trap was opened.
      const { hash } = location;
      if (this.games.origin && this.games.below === hash) this.games.return();
      else if (this.traps.active && !this.games.origin && this.traps.below === hash)
        this.traps.close(true);
      else this.route();
    });
  }
}
