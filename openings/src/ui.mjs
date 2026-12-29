import { assets, escape as h, icon, ib, fileMode } from './format.mjs';

export const $ = (query, root = document) => root.querySelector(query);
export const $$ = (query, root = document) => Array.from(root.querySelectorAll(query));
export const page = JSON.parse($('#page-data').textContent);
export const dialog = $('#modal');
export const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
export const on = (selector, fn, event = 'click', root = document) => {
  root.addEventListener(event, (e) => {
    const el = e.target.closest?.(selector);
    if (el && root.contains(el)) fn(el, e);
  });
};
export function label(el, name) {
  el.setAttribute('aria-label', name);
  el.title = name;
}
export function toast(text) {
  const tag = $('#toast');
  tag.hidden = false;
  tag.textContent = text;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => {
    tag.hidden = true;
  }, 2600);
}
export function read(key, defaultValue) {
  try {
    const value = JSON.parse(localStorage.getItem('chess.openings.' + key));
    if (Array.isArray(defaultValue))
      return Array.isArray(value) ? value.filter((x) => typeof x === 'string') : defaultValue;
    return value ?? defaultValue;
  } catch {
    return defaultValue;
  }
}
export function save(key, value) {
  try {
    localStorage.setItem('chess.openings.' + key, JSON.stringify(value));
    return true;
  } catch {
    return false;
  }
}
export function close() {
  if (dialog.open) dialog.close();
}
export function modal(title, body, cls = '') {
  dialog.className = 'modal ' + cls;
  dialog.innerHTML = title
    ? `<div class="dialog-top"><h2 id="modal-label">${h(title)}</h2>${ib('x', 'Close', 'data-close')}</div><div class="dialog-body">${body}</div>`
    : body;
  if (!dialog.open) dialog.showModal();
  dialog.scrollTop = 0;
  $('input[autofocus],button[autofocus]', dialog)?.focus();
  return dialog;
}
on('[data-close]', close);
on('dialog a[href]:not([download])', close);
function backdrop(event) {
  if (event.target !== dialog) return false;
  const r = dialog.getBoundingClientRect();
  return (
    event.clientX < r.left ||
    event.clientX > r.right ||
    event.clientY < r.top ||
    event.clientY > r.bottom
  );
}
// A release on the eighth rank may have just created the promotion dialog.
let downOutside = false;
dialog.addEventListener('pointerdown', (e) => {
  downOutside = backdrop(e);
});
dialog.addEventListener('click', (e) => {
  if (downOutside && backdrop(e)) close();
  downOutside = false;
});
export function choices(name, title, list, value) {
  return `<fieldset><legend>${h(title)}</legend><div class="choice-grid">${list
    .map((o) => {
      const [id, text] = Array.isArray(o) ? o : [o, o];
      return `<label><input type="radio" name="${name}" value="${h(id)}" ${String(id) === String(value) ? 'checked' : ''}>${h(text)}</label>`;
    })
    .join('')}</div></fieldset>`;
}
export function selector(name, title, options, value) {
  return `<label class="option">${h(title)}<select name="${name}">${options.map(([v, k]) => `<option value="${h(v)}" ${String(v) === String(value) ? 'selected' : ''}>${h(k)}</option>`).join('')}</select></label>`;
}
export async function copy(text, success = 'Copied') {
  try {
    await navigator.clipboard.writeText(text);
    toast(success);
  } catch {
    modal(
      'Copy manually',
      `<p>Select the text and copy it to your clipboard.</p><textarea readonly aria-label="Text to copy" class="field" rows="5">${h(text)}</textarea>`,
    );
    const area = $('textarea', dialog);
    area.focus();
    area.select();
  }
}
let bookRequest, positionRequest;
export function positions() {
  if (!positionRequest)
    positionRequest = readJSON(assets + 'positions.json').catch((err) => {
      positionRequest = null;
      throw err;
    });
  return positionRequest;
}
export async function readJSON(path, options) {
  if (fileMode) return window.localBook.json(path);
  const res = await fetch(path, options);
  if (!res.ok) throw Object.assign(new Error('Lookup failed (' + res.status + ')'), { status: res.status });
  return res.json();
}
export function catalog() {
  if (!bookRequest)
    bookRequest = readJSON(assets + 'catalog.json')
      .then((data) => {
        data.byId = new Map(data.items.map((item) => [item.id, item]));
        data.boards = new Map();
        for (const item of data.items)
          if (!item.group)
            for (const line of item.lines) {
              if (!data.boards.has(line.k)) data.boards.set(line.k, []);
              data.boards.get(line.k).push({ item, line });
            }
        return data;
      })
      .catch((err) => {
        bookRequest = null;
        throw err;
      });
  return bookRequest;
}
export function hash(value) {
  const next = value ? '#' + value : '';
  if (location.hash !== next)
    history.replaceState(history.state, '', location.pathname + location.search + next);
}
// A game or a trap opens on top of the page. It gets its own step in the
// history, so Back closes it and stays on the guide. Returns the place below.
export function stack() {
  const below = location.hash;
  history.pushState({ over: true }, '', location.pathname + location.search + below);
  return below;
}
export function activeGroup(selector, key, value) {
  for (const el of $$(selector)) el.setAttribute('aria-pressed', String(el.dataset[key] === value));
}
export function empty(message, action = '', name = 'info') {
  return `<div class="empty">${icon(name, 23)}${h(message)}${action ? '<div>' + action + '</div>' : ''}</div>`;
}
export function isTyping(target) {
  return target.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName);
}
export function isInteractive(target) {
  return !!target.closest('button,summary,a,[role=button]');
}
export function relativeTime(tag, iso, text) {
  if (!iso) {
    tag.title = text;
    return;
  }
  const date = new Date(iso);
  tag.title =
    text +
    ' · ' +
    date.toLocaleString('en-US', {
      month: 'short',
      day: 'numeric',
      year: 'numeric',
      hour: 'numeric',
      minute: 'numeric',
    });
}
