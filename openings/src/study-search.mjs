import { escape as h, icon, searchFold as fold, words } from './format.mjs';
import { empty } from './ui.mjs';
import { videoList, destinations } from './video-store.mjs';
import { videoSource, videoId } from './video-links.mjs';
import { linkTitle, targetName } from './video-editor.mjs';

export const scopes = {
  openings: ['Openings', 'Name, ECO, moves or FEN'],
  videos: ['Videos', 'Opening, video title or channel'],
};
export async function records(book) {
  const rows = videoList().all;
  const resolve = await destinations(rows);
  return rows.map((row) => {
    const source = videoSource(row.url);
    const item = resolve(row.target);
    const kind = targetName(row.target);
    const title = linkTitle(row, source);
    const tag = book.byId.get(row.target.slice(8))?.eco || kind;
    const text = fold(
      [title, item?.name, kind, tag, source.platform, source.id, row.language].join(' '),
    );
    return { id: videoId(row), text, title, item, source, kind };
  });
}
export function findStudies(records, query) {
  const terms = words(fold(query)).filter((t) => t !== 'vs');
  const phrase = terms.join(' ');
  const matches = records.filter((item) => terms.every((t) => item.text.includes(t)));
  const exact = (item) => terms.length > 1 && item.text.includes(phrase);
  return [...matches.filter(exact), ...matches.filter((item) => !exact(item))];
}
function card({ source, item, title, kind }, i) {
  const detail = (item?.name || kind) + ' · ' + source.platform;
  return `<a class="search-item media-result ${i === 0 ? 'on' : ''}" href="${h(item?.path || source.href)}" ${item ? '' : 'target="_blank" rel="noopener noreferrer"'} data-result="${i}" title="${h(detail)}">
    ${icon('video', 17)}<span class="res-txt"><strong>${h(title)}</strong><span>${h(detail)}</span></span>
    <span class="res-type">${h(kind)}</span>${icon(item ? 'chevron-right' : 'arrow-up-right', 15)}</a>`;
}
export function studyResults(matches, limit) {
  const count = matches.length;
  if (!count && !videoList().all.length)
    return empty(
      'No videos attached yet. Choose an opening to add your first link.',
      `<button type="button" class="text-link" data-pick-opening>${icon('plus', 16)} Add video</button>`,
      'video',
    );
  if (!count)
    return empty(
      'No matching videos. Try an opening or video title.',
      '<button type="button" class="text-link" data-empty-query>Clear search</button>',
      'search',
    );
  return (
    `<div class="finder-caption" role="status">${count.toLocaleString('en')} video${count === 1 ? '' : 's'}${count > limit ? ' · Showing ' + limit : ''}</div>` +
    matches.slice(0, limit).map(card).join('') +
    (count > limit
      ? `<button type="button" class="text-link more-results" data-more-hits>Show more ${icon('chevron-down', 15)}</button>`
      : '')
  );
}
