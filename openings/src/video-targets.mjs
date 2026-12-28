import { Line } from './chess.mjs';
import { guidePath, refPath, moveText, positionTitle, escape as h, icon } from './format.mjs';
import { validTarget } from './video-links.mjs';

// Resolve IDs against this edition, including during import and build.
// Never take a navigation path, rendered label or frame URL from a draft.
export function videoTargets({ items = [], codes = {} } = {}) {
  const table = new Map();
  const byId = new Map(items.map((o) => [o.id, o]));
  for (const o of items)
    if (!o.covered)
      table.set('opening:' + o.id, {
        name: o.title,
        path: refPath(o) + (o.article ? '#videos' : ''),
      });
  for (const [id, r] of Object.entries(codes)) {
    const o = byId.get(r.id);
    if (!o || o.lines[0].u === r.line.u) continue;
    table.set('opening:' + id, {
      name: id + ' · ' + positionTitle(o, r.line),
      path: guidePath(id) + '#videos',
    });
  }
  return (key) => {
    if (!validTarget(key)) return;
    if (key.startsWith('game:') && !table.has(key))
      table.set(key, { name: 'Game', path: guidePath('explore') + '#game=' + key.slice(5) });
    if (key.startsWith('line:') && !table.has(key)) {
      try {
        const line = new Line(key.slice(5));
        table.set(key, {
          name: moveText(line.san),
          path: guidePath('explore') + '#line=' + line.u.replaceAll(' ', '.'),
        });
      } catch {
        return;
      }
    }
    return table.get(key);
  };
}

export function analysisButton(key, name) {
  return `<button type="button" class="text-link analysis-action" data-analysis="${h(key)}" data-subject="${h(name)}" aria-haspopup="dialog">${icon('video', 15)}<span>Add video</span></button>`;
}
