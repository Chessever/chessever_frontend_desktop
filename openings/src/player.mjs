// Source names may be initials, alternate transliterations or old PGN spellings.
// Only a confirmed directory entry or an ID on that game's player is a profile.
import identities from '../data/players.json' with { type: 'json' };
import modelNames from '../data/model-names.json' with { type: 'json' };
import { escape as h, host, words, searchFold } from './format.mjs';

export function identity(name) {
  return Object.hasOwn(identities, name) ? identities[name] : [name, null];
}
// Broadcast headers can include club names, handles and reversed name
// order. Use the game's identity, never an approximate surname match.
// Preserve the original name for the PGN, attribution and typed searches.
export function modelPlayer([raw, id]) {
  const preferred = id && modelNames[id];
  const parts = raw.split(',').map((p) => p.trim().replace(/\s+/g, ' '));
  const short = preferred ? preferred[1] : parts[0];
  const full = preferred ? preferred[0] : parts.length === 2 ? parts[1] + ' ' + parts[0] : raw;
  const normalized = preferred && words(searchFold(full));
  const alias = preferred && words(searchFold(raw)).some((s) => !normalized.includes(s)) ? raw : '';
  return { short, full, alias, search: alias ? full + ' ' + alias : full };
}
export function profile(path, name, inside, classes = 'player-link') {
  return `<a class="${classes}" href="${host}/player/${h(path)}" title="${h(name)} · ChessEver profile" aria-label="${h(name)} · ChessEver profile" target="_blank" rel="noopener">${inside}</a>`;
}
export function person(name, short = name) {
  const [full, path] = identity(name);
  const inside = `<bdi>${h(short)}</bdi>`;
  return path
    ? profile(path, full, inside)
    : inside;
}
const names = Object.keys(identities)
  .filter((n) => n.includes(' ') && !n.includes(','))
  .sort((a, b) => b.length - a.length);
const fullNames = new RegExp(
  '(?<![\\p{L}])(' +
    names.map((n) => n.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|') +
    ')(?![\\p{L}])',
  'gu',
);
export function linkNames(text) {
  return String(text)
    .split(fullNames)
    .map((s, i) => (i % 2 ? person(s) : h(s)))
    .join('');
}
