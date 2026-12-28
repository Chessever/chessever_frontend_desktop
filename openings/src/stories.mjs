// The traps shown with an opening: the ones that pass through it, then others.
export const storiesFor = ({ all, pages }, id) =>
  (pages[id] || []).map(([i, own]) => {
    const { home, opening, ...t } = all[i];
    return own ? { ...t, own: true } : { ...t, opening };
  });
