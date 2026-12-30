import { $, page } from './ui.mjs';
import { navigation, library } from './navigation.mjs';
import { startAccount } from './account.mjs';
import { Board } from './board.mjs';
import { engine } from './engine.mjs';
import { Study } from './study.mjs';
import { playFromHere } from './tools.mjs';
import { applyTheme } from './theme.mjs';
import { setupVideoLinks } from './analysis-videos.mjs';

applyTheme();
startAccount();
navigation();
if (page.view === 'library') library();
if ($('#board')) {
  const board = new Board();
  const study = page.view === 'study' ? new Study(board) : null;
  playFromHere(board);
  setupVideoLinks(board, study);
  study?.route().then(() => board.restoreMarks());
  engine(board);
} else setupVideoLinks();
// Another tab picked a different board color.
window.addEventListener('storage', (e) => {
  if (e.key === 'chess.openings.board') applyTheme();
});
