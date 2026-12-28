// Optional PGN study files for chess software. Re-import each record before
// writing it. A partial game or variation always ends with '*'.
import { mkdirSync, readFileSync as read, writeFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { Chess } from 'chess.js';
import { makeMove } from '../src/chess.mjs';
import { words } from '../src/format.mjs';
import { traps as rows } from '../data/traps.mjs';
import { diagramComment } from '../src/model-game.mjs';
process.chdir(fileURLToPath(new URL('../', import.meta.url)));
const { entries, guides } = JSON.parse(gunzipSync(read('data/book.json.gz')));
const ideas = JSON.parse(read('data/ideas.json', 'utf8'));
const directory = 'dist/study/';
mkdirSync(directory, { recursive: true });
const diagrams = [],
  lines = [],
  traps = [];
const clean = (v) =>
  String(v || '?')
    .replace(/[\\\r\n"{}]/g, ' ')
    .trim();
function save(array, pgn, expected, result = '*') {
  const b = new Chess();
  b.loadPgn(pgn);
  assert.equal(
    b
      .history({ verbose: true })
      .map((m) => m.lan)
      .join(' '),
    expected,
  );
  assert.equal(b.getHeaders().Result, result);
  array.push(pgn.trim());
}
function header(game, title, name) {
  game.setHeader('Event', clean(title));
  game.setHeader('Site', 'ChessEver Openings');
  game.setHeader('Opening', clean(name));
}
// Each chapter has its own path. Adjacent steps can follow different
// branches, so concatenating them would sometimes invent a continuation.
function diagram(target, opening, title, moves, marks, comment) {
  const b = new Chess();
  header(b, title, opening);
  const expected = words(moves)
    .map((m) => b.move(m, { strict: true }).lan)
    .join(' ');
  const drawing = diagramComment(marks);
  assert.ok(drawing);
  b.setComment(drawing + ' ' + clean(comment));
  const pgn = b.pgn();
  assert.ok(pgn.includes(drawing));
  save(target, pgn, expected);
}
for (const [id, guide] of Object.entries(guides)) {
  const title = entries[id].title;
  const [marks, text] = ideas[id];
  diagram(diagrams, title, 'Opening idea', entries[id].lines[0].s, marks, text);
  for (const line of guide.main) {
    const b = new Chess();
    header(b, line.label, title);
    for (const u of words(line.u)) makeMove(b, u);
    b.setComment(clean(line.note));
    save(lines, b.pgn(), line.u);
  }
}
// Each trap with its slip, the punishment and the move to play instead.
for (const [id, name, , san, safe, hook, before, after, end, why] of rows) {
  const b = new Chess();
  header(b, name, name);
  b.setComment(clean(hook));
  for (const token of words(san)) {
    if (token.endsWith('?')) b.setComment(clean(before));
    b.move(token.replace('?', ''), { strict: true });
    if (token.endsWith('?')) b.setComment(clean(`${after} Play ${safe} instead. ${why}`));
  }
  b.setComment(clean(end));
  const path = b.history({ verbose: true }).map((m) => m.lan);
  if (!path.length) throw Error('Empty trap ' + id);
  save(traps, b.pgn(), path.join(' '), b.getHeaders().Result);
}
for (const [name, records] of [
  ['opening-ideas', diagrams],
  ['main-lines', lines],
  ['traps', traps],
]) {
  writeFileSync(directory + name + '.pgn', records.join('\n\n') + '\n');
  console.log('Exported and checked ' + records.length + ' records in ' + name + '.pgn');
}
