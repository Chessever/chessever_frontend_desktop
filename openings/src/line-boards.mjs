import { miniBoard, words } from './format.mjs';
import { $$, page } from './ui.mjs';
import { Line } from './chess.mjs';

// Pictures for the lists. Lines show the position they lead to, traps the
// moment before the slip. They are drawn when the tab opens, not on page load.
export function lineBoards(tab) {
  const board = (path) => {
    const line = new Line(path);
    return miniBoard(line.now.split(' ').slice(0, 4).join(' '), line.u);
  };
  if (tab === 'traps') {
    for (const el of $$('[data-story-board]:empty')) {
      const t = page.stories[+el.dataset.storyBoard];
      el.innerHTML = board(words(t.u).slice(0, t.slip));
    }
  } else
    for (const el of $$('[data-line-board]:empty'))
      el.innerHTML = board(page.main[+el.dataset.lineBoard].u);
}
