// Optional, bounded name-free snapshots for instant first paint and offline use.
// No bulk crawl, historical game details, predictions or logged-in information.
import { readGamebase, requestFor } from '../server/gamebase.mjs';
import { publicSettings } from './config.mjs';
import { readFileSync, writeFileSync } from 'node:fs';
import { setTimeout as delay } from 'node:timers/promises';
import { resolve } from 'node:path';
const source = resolve(process.argv[2] || '../../chessever-openings-handoff');
const articles = readFileSync(source + '/data/articles.jsonl', 'utf8')
  .trim()
  .split('\n')
  .map((l) => JSON.parse(l));
const index = new Map(articles.map((a) => [a.opening_id, a.uci]));
const najdorf = 'sicilian-defense/najdorf-variation';
const ids = [
  najdorf,
  'sicilian-defense',
  'queens-gambit',
  'ruy-lopez',
  'italian-game',
  'caro-kann-defense',
  'london-system',
  'kings-indian-defense',
  'french-defense',
  'english-opening',
  'scotch-game',
  'kings-gambit',
  'pirc-defense',
  'nimzo-indian-defense',
  'sicilian-defense/dragon-variation',
  'grunfeld-defense',
  'slav-defense',
  'queens-gambit-declined',
  'vienna-game',
  'scandinavian-defense',
  'ruy-lopez/berlin-defense',
  'dutch-defense',
  'sicilian-defense/najdorf-variation/english-attack',
];
const lines = new Set([
  '',
  'e2e4',
  'd2d4',
  'g1f3',
  'c2c4',
  'e2e4 e7e5',
  'd2d4 d7d5',
  'd2d4 g8f6',
  ...ids.map((id) => index.get(id)),
  index.get(najdorf) + ' c1g5',
  index.get(najdorf) + ' c1e3',
]);
const config = publicSettings();
const results = {};
for (const line of lines) {
  if (line == null) continue;
  const body = requestFor('moves', new URLSearchParams({ line: line.replaceAll(' ', '.') }));
  if (!body) throw new Error('Invalid line');
  try {
    const { rows } = await readGamebase('moves', body, config);
    results[line] = { rows, asOf: new Date().toISOString().slice(0, 10) };
    console.log(
      Object.keys(results).length,
      line,
      rows.length,
      rows.reduce((s, r) => s + r.n, 0),
    );
  } catch (error) {
    if ([401, 403, 429].includes(error.code)) throw error;
    console.log(error.message);
  }
  await delay(900);
}
if (Object.keys(results).length > 0) writeFileSync('data/snapshots.json', JSON.stringify(results));
