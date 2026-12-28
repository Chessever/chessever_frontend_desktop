import { escape as h, icon, fileMode, shortTitle } from './format.mjs';
import { $, modal } from './ui.mjs';
import { attachment, videoSource, videoId, flags, languages, timeText } from './video-links.mjs';

const field = (name, label, placeholder = '', size = 48) =>
  `<label>${label}<input class="field" name="${name}" placeholder="${placeholder}" maxlength="${size}" autocorrect="off" spellcheck="false"></label>`;
export const targetName = (target) =>
  ({
    opening: 'Opening',
    game: 'Game',
    line: 'Line',
  })[target.split(':')[0]];
const subject = (item) => targetName(item.target) + ' · ' + item.name;
const optionName = (item) =>
  item.target.startsWith('opening:') ? 'Opening · ' + shortTitle(item.name) : subject(item);
export const linkTitle = (row, s = videoSource(row.url)) =>
  row.title || (s.platform === 'YouTube' ? 'YouTube · ' + s.id : s.id);
export const linkDetail = (s, language) =>
  [
    s.platform,
    language,
    s.start || s.end ? timeText(s.start) + (s.end ? ' – ' + timeText(s.end) : ' onwards') : '',
  ]
    .filter(Boolean)
    .join(' · ');

export function editVideo({ targets, prior, stored, submit, cancel }) {
  const editing = !!prior;
  const action = editing ? 'Save changes' : 'Add';
  const kind = targetName(targets[0].target).toLowerCase();
  const choose = targets.length > 1;
  const root = modal(
    editing ? 'Edit video' : 'Add analysis',
    `<p>A live stream or an analysis of this ${kind}, from YouTube, Twitch or Kick.</p>
    <form id="video-editor" class="stack" autocomplete="off" novalidate>
    ${
      choose
        ? `<label>Attach to<select class="field" name="target">${targets.map((t) => `<option value="${h(t.target)}" title="${h(subject(t))}">${h(optionName(t))}</option>`).join('')}</select></label>`
        : `<div class="attach-where">${icon('link', 16)}<span>${h(subject(targets[0]))}</span></div>`
    }
    <div><label for="analysis-url">Video link</label><span class="paste-field">
      <input class="field" type="text" inputmode="url" name="url" id="analysis-url" maxlength="4096" autocapitalize="none" autofocus spellcheck="false" placeholder="Paste a video link" required>
      <button type="button" class="control" data-paste-video>${icon('clipboard', 15)} Paste</button>
    </span></div>
    <div class="video-recognized" role="status" hidden></div>
    <details class="playback-options more-options" ${editing ? 'open' : ''}><summary>More options ${icon('chevron-down', 16)}</summary>
    ${field('title', 'Title', 'Name this video', 140)}
    <section data-yt-options hidden>
    <div class="time-fields">${field('start', 'Start time', '0:00', 12)}${field('end', 'End time <small>Optional</small>', 'End of video', 12)}</div>
    <p class="time-hint">Use seconds, mm:ss or hh:mm:ss.${fileMode ? ' The file opens YouTube at the start time. The end time and player options apply on the website.' : ''}</p>
      <div class="flag-fields">${Object.entries(flags)
        .map(([key, label]) => `<label><input type="checkbox" name="${key}"> ${label}</label>`)
        .join('')}</div>
      <div class="time-fields">${Object.entries(languages)
        .map(([key, label]) => field(key, label, 'e.g. en'))
        .join('')}</div>
    </section>
    ${field('language', 'Spoken language', 'e.g. en or pt-BR')}
    </details>
    <div class="video-warning" role="alert" hidden></div>
    <p class="private-note">${icon('lock-keyhole', 15)} It is here for you right away. It stays in this browser.</p>
    <div class="dialog-actions"><button class="secondary" type="button" data-cancel-video>Cancel</button>
    <button class="primary" type="submit">${action}</button></div>
    </form>`,
    'video-dialog',
  );
  const form = $('#video-editor', root);
  const el = (k) => form.elements.namedItem(k);
  const box = $('[data-yt-options]', form);
  const preview = $('.video-recognized', form);
  const error = $('.video-warning', form);
  const button = $('[type=submit]', form);
  const warn = (message = '') => {
    error.hidden = !message;
    error.textContent = message;
  };
  function readSource() {
    const src = videoSource(el('url').value);
    // Only the canonical link, including playback settings, is stored.
    if (src.platform !== 'YouTube') return src;
    const settings = { start: el('start').value.trim() || '0' };
    if (el('end').value.trim()) settings.end = el('end').value.trim();
    for (const k of Object.keys(flags)) if (el(k).checked) settings[k] = '1';
    for (const k of Object.keys(languages)) settings[k] = el(k).value.trim();
    return videoSource(src.url, settings);
  }
  const target = () => (choose ? el('target').value : targets[0].target);
  function fill(src) {
    box.hidden = src?.platform !== 'YouTube';
    if (box.hidden) return;
    el('start').value = timeText(src.start);
    el('end').value = src.end ? timeText(src.end) : '';
    for (const k of Object.keys(flags)) el(k).checked = !!src.options[k];
    for (const k of Object.keys(languages)) el(k).value = src.options[k] || '';
  }
  function refresh(fromUrl) {
    warn();
    preview.hidden = true;
    button.textContent = action;
    if (fromUrl) box.hidden = true;
    if (!el('url').value.trim()) return;
    try {
      if (fromUrl) fill(videoSource(el('url').value));
      const src = readSource();
      const id = videoId({ target: target(), url: src.url });
      const existing = stored.find((row) => videoId(row) === id);
      const replacing = !prior && !!existing;
      const description = replacing
        ? 'Already attached. Saving updates this link.'
        : linkDetail(src);
      preview.innerHTML =
        icon('circle-check', 16) + `<span>${h(description)} · ${h(src.id)}</span>`;
      preview.hidden = false;
      if (replacing) button.textContent = 'Update video';
      if (!fromUrl && src.platform === 'YouTube') el('url').value = src.url;
    } catch (e) {
      warn(e.message);
    }
  }
  if (prior) {
    el('url').value = prior.url;
    el('title').value = prior.title || '';
    el('language').value = prior.language || '';
    refresh(true);
  }
  form.oninput = (e) => refresh(e.target === el('url'));
  $('[data-paste-video]', form).onclick = async () => {
    try {
      const text = await navigator.clipboard.readText();
      if (!text.trim()) throw Error();
      el('url').value = text.trim();
      refresh(true);
    } catch {
      warn('Paste the link into the video link field.');
      el('url').focus();
    }
  };
  $('[data-cancel-video]', form).onclick = cancel;
  form.onsubmit = (event) => {
    event.preventDefault();
    try {
      const source = readSource();
      const raw = {
        target: target(),
        url: source.url,
        title: el('title').value,
        language: el('language').value,
      };
      const previous = prior || stored.find((v) => videoId(v) === videoId(raw));
      if (!prior && previous) {
        raw.title = raw.title.trim() || previous.title;
        raw.language = raw.language.trim() || previous.language;
      }
      submit(previous, attachment(raw));
    } catch (e) {
      warn(e.message);
      error.scrollIntoView({ block: 'nearest' });
    }
  };
  el('url').focus({ preventScroll: true });
}
