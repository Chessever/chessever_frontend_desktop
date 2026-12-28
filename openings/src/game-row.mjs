import { escape as h, flag, icon } from './format.mjs';

// One game in a list, the way chessever.com shows it: flag, title, name and
// rating, White above Black, with each player's score on the right.
const marks = { '1-0': ['1', '0'], '0-1': ['0', '1'], '1/2-1/2': ['½', '½'] };
const kind = { 1: 'won', 0: 'lost', '½': 'drew' };
export function playerLine(p, score = '') {
  return `<span class="gl-player ${kind[score] || ''}">${flag(p.fed)}${p.title ? `<b>${h(p.title)}</b>` : ''}${
    p.link || `<strong dir="auto">${h(p.name)}</strong>`
  }${p.elo ? `<small>${h(p.elo)}</small>` : ''}<em>${score}</em></span>`;
}
export function players(white, black, result) {
  const score = marks[result] || ['', ''];
  return playerLine(white, score[0]) + playerLine(black, score[1]);
}
// A model game also says why it is worth opening. A row with an address is a
// link that opens beside this page.
export function gameLine(g, meta, attributes, why = '', notes = '') {
  const name = (p) => [p.title, p.name].filter(Boolean).join(' ');
  const link = attributes.startsWith('href');
  const [open, close] = link ? ['a target="_blank" rel="noopener"', 'a'] : ['button type="button"', 'button'];
  return `<${open} class="game-line" ${attributes} aria-label="${h(name(g.white))} against ${h(name(g.black))}, ${h((marks[g.result] || ['', '']).join('–'))}. ${h(meta)}${why ? '. ' + h(why.replace(/\.$/, '')) : ''}${notes ? '. Notes by ' + h(notes) : ''}${link ? '. Opens on ChessEver' : ''}">
    ${players(g.white, g.black, g.result)}<span class="gl-meta">${h(meta)}${link ? icon('arrow-up-right', 13) : ''}</span>${why ? `<span class="gl-why">${h(why)}</span>` : ''}${
      notes ? `<span class="gl-notes">${icon('file-text', 14)}Notes by ${h(notes)}</span>` : ''
    }</${close}>`;
}
