import { read } from './ui.mjs';

export const themes = {
  Slate: ['#e0e8ed', '#889fac', '#85d6e3', '#52b4cb'],
  Walnut: ['#f0dec2', '#b18468', '#f3df84', '#d2ab51'],
  Olive: ['#eeeed2', '#82a068', '#d4e16e', '#a9be46'],
  Iris: ['#ece7f8', '#9991bc', '#dcbaf8', '#b78ddc'],
};
// The colors live on the page, not on the main board, so that the small
// boards in lists, cards and search follow the same choice.
export function applyTheme(name = read('board', {}).theme) {
  const palette = themes[name] || themes.Slate;
  ['pale', 'deep', 'hl1', 'hl2'].forEach((key, i) =>
    document.documentElement.style.setProperty('--' + key, palette[i]),
  );
}
