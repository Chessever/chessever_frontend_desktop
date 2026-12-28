import published from '../data/analysis-videos.json' with { type: 'json' };
import { videoFile, mergeVideos, changeVideo } from './video-links.mjs';
import { videoTargets } from './video-targets.mjs';
import { catalog } from './ui.mjs';

const key = 'chess.openings.analysis-videos.v1';
const approved = videoFile(published);
function local() {
  const content = localStorage.getItem(key);
  return content === null ? [] : videoFile(JSON.parse(content));
}
export function videoList() {
  const shared = approved;
  let privateLinks = [];
  try {
    privateLinks = local();
  } catch {
    // Use reviewed videos if storage is unavailable. Never overwrite unreadable data.
  }
  const all = mergeVideos(privateLinks, shared);
  return { privateLinks, all };
}
function commit(update) {
  let stored;
  try {
    stored = local();
  } catch {
    throw Error('Could not read saved videos in this browser. Your previous links are unchanged.');
  }
  const videos = update(stored);
  try {
    localStorage.setItem(key, JSON.stringify({ version: 1, videos }));
  } catch {
    throw Error('Could not save in this browser. Check storage access and free space.');
  }
  window.dispatchEvent(new Event('videoschanged'));
  return videos.length - stored.length;
}
export const saveVideo = (prior, next) => commit((stored) => changeVideo(stored, prior, next));
export const importVideos = (rows) => commit((stored) => mergeVideos(stored, rows));
window.addEventListener('storage', (e) => {
  if (!e.key || e.key === key) window.dispatchEvent(new Event('videoschanged'));
});
window.addEventListener('pageshow', (e) => {
  if (e.persisted) window.dispatchEvent(new Event('videoschanged'));
});

// The catalog is only needed when a link points at an opening.
export async function destinations(rows) {
  return videoTargets(rows.some((r) => r.target.startsWith('opening:')) ? await catalog() : undefined);
}
