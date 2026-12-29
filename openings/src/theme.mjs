import { read } from './ui.mjs';

// The boards of ChessEver's own settings (lib/utils/board_customization_utils.dart
// and lib/theme/app_theme.dart in the app): the light and dark squares, and the
// last move on each. Grey and Purple are pictures there, these are their colors.
export const themes = {
  Blue: ['#dee3e6', '#8ca2ad', '#9fe2ef', '#65bfd3'],
  Brown: ['#f0d9b6', '#b58863', '#ffe391', '#e4ad50'],
  Green: ['#ffffdd', '#86a666', '#eaf58e', '#b7d568'],
  Grey: ['#a8a8a8', '#888888', '#adb9cf', '#9daac2'],
  Purple: ['#9f90b0', '#7d4a8d', '#adb9cf', '#9daac2'],
};
// Names from before the boards were the app's own. "Slate" was never picked, it
// was what everyone started with.
const renamed = { Walnut: 'Brown', Olive: 'Green', Iris: 'Purple' };
const picked = (name) => (themes[name] ? name : renamed[name] || '');
// Without a choice the board is the app's: blue, and grey on a phone. That is in
// styles/base.css, so the first paint already has it.
export const themeOf = (name) =>
  picked(name) || (matchMedia('(max-width: 699.98px)').matches ? 'Grey' : 'Blue');
// The colors live on the page, not on the main board, so that the small
// boards in lists, cards and search follow the same choice.
export function applyTheme(name = read('board', {}).theme) {
  const palette = themes[picked(name)];
  ['pale', 'deep', 'hl1', 'hl2'].forEach((key, i) => {
    const { style } = document.documentElement;
    if (palette) style.setProperty('--' + key, palette[i]);
    else style.removeProperty('--' + key);
  });
}
