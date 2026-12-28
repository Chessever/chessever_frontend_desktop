// Optional, self-contained reader for file:// use. The web release never
// includes this export. It contains the same guides and local engine, with
// dated snapshots and saved games in place of the ChessEver database.
import { readFileSync as read, writeFileSync as write, readdirSync } from 'node:fs';
import { gzipSync, gunzipSync } from 'node:zlib';
import { build } from 'esbuild';

// This file cannot reach the ChessEver database. It carries a set of games
// from it, under the same IDs, so every screen can be tried out.
function savedGames() {
  const { games, more } = JSON.parse(gunzipSync(read('data/model-games.json.gz')));
  return Object.entries({ ...more, ...games }).map(([id, g]) => ({ id, ...g }));
}
export async function writePortable(book, opts) {
  const root = 'dist/opening-assets/';
  const types = {
    webp: 'image/webp',
    svg: 'image/svg+xml',
    png: 'image/png',
    js: 'text/javascript',
    wasm: 'application/wasm',
    woff2: 'font/woff2',
    txt: 'text/plain;charset=utf-8',
  };
  const files = {};
  for (const folder of ['', 'pieces/', 'marks/', 'stockfish/', 'legal/']) {
    for (const name of readdirSync(root + folder)) {
      const type = types[name.split('.').at(-1)];
      if (!type || name.startsWith('book.')) continue;
      const data = read(root + folder + name).toString('base64');
      files[folder + name] = [type, data];
    }
  }
  const { items, under, ...content } = book;
  delete content.entries;
  const source = {
    ...content,
    items,
    files,
    savedGames: savedGames(),
    positions: JSON.parse(read(root + 'positions.json', 'utf8')),
    gameNotes: JSON.parse(read(root + 'game-notes.json', 'utf8')),
    relationsByParent: Object.fromEntries(
      Object.entries(under).map(([id, children]) => [id, children.map((c) => c.id)]),
    ),
    style: read(root + opts.css, 'utf8'),
    sprite: read(root + 'icons.svg', 'utf8'),
    credits: read('dist/_book/credits.html', 'utf8'),
    missing: read('dist/_book/404.html', 'utf8'),
  };
  const data = gzipSync(Buffer.from(JSON.stringify(source)), { level: 9 }).toString('base64');
  const output = await build({
    entryPoints: ['tools/reader.mjs'],
    bundle: true,
    platform: 'browser',
    format: 'iife',
    write: false,
    minify: true,
    target: 'es2022',
    legalComments: 'none',
    define: {
      __BOOK_FILE__: 'true',
      location: 'window.localBook.url',
      history: 'window.localBook.history',
    },
  });
  const client = output.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="robots" content="noindex"><meta name="color-scheme" content="dark">
    <meta name="referrer" content="no-referrer"><title>ChessEver Openings · Offline</title>
    <style id="preload">body{background:#101215;color:#eceff3;margin:0;font:16px/1.6 system-ui}#boot{max-width:450px;padding:12vh 6vw;margin:auto}#boot p{color:#abbbcb}</style></head>
    <body><main id="boot"><img src="data:image/png;base64,${files['mark.png'][1]}" width="38" height="38" alt="">
    <h1>ChessEver Openings</h1><p id="message">Opening your local library…</p>
    <noscript>Open this file in a current web browser with JavaScript enabled to use the interactive board.</noscript></main>
    <script type="application/octet-stream" id="offline-data">${data}</script>
    <script>${client}</script></body></html>`;
  write('dist/ChessEver-Openings.html', html);
  console.log(
    'Saved the local reader in dist/ChessEver-Openings.html · ' +
      (Buffer.byteLength(html) / 1048576).toFixed(2) +
      ' MiB',
  );
}
