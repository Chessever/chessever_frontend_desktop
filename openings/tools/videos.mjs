import { icon } from '../src/format.mjs';

// Public attachments and any private additions are resolved in the reader.
// The initial page never requests metadata or loads a third-party player.
export function videoPanel() {
  return `<div class="block-title analysis-title">
      <h2>Videos</h2>
      <button type="button" class="control" data-add-analysis aria-haspopup="dialog">${icon('plus', 16)} Add video</button>
    </div>
    <div data-opening-videos></div>
    <div class="analysis-library">
      <button type="button" class="text-link" data-my-videos>${icon('video', 15)} My videos</button>
      <a class="text-link" href="/openings?videos=1">All videos ${icon('arrow-right', 15)}</a>
    </div>`;
}

// The video line of ChessEver's board: add a stream or an analysis, then one
// circle for each video. It sits on top of the pane on the left.
export function videoBar() {
  return `<div class="video-bar" id="video-bar">
      <button type="button" class="video-add" data-add-video aria-haspopup="dialog" title="Add stream or analysis video">${icon('video', 18)}${icon('plus', 20)}<span>Add video</span></button>
      <div class="video-circles" id="video-circles"></div>
      <button type="button" class="icon-button" data-search aria-label="Search openings" title="Search openings">${icon('search', 19)}</button>
    </div>
    <div class="video-dock" id="video-dock" hidden></div>`;
}
