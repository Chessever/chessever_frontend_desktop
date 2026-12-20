// Run after build_web.sh has finalized the hashed assets and their manifest.
// These are HTTP representations, not additional entries to preload.
import { existsSync, mkdirSync, readdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, sep } from 'node:path';
import { brotliCompressSync, brotliDecompressSync, constants } from 'node:zlib';

import { BR_PREFIX, isBootAsset } from '../web_worker/boot_assets.js';

const web = process.argv[2];
const { entries } = JSON.parse(readFileSync(join(web, 'precache_manifest.json'), 'utf8'));
const boot = entries.filter(({ url, urlHashed }) => urlHashed && isBootAsset('/' + url));
if (!boot.some(({ url }) => url.endsWith('.wasm'))) {
  throw new Error('Missing hashed Flutter Wasm entry in precache manifest');
}

// Local incremental builds can reuse the output directory. Don't leave
// representations for hashes that have disappeared from this build.
const root = join(realpathSync(web), BR_PREFIX, '.');
if (existsSync(root)) {
  if (realpathSync(root) !== root) throw new Error('Unexpected link in Brotli output path');
  for (const entry of readdirSync(root, { recursive: true, withFileTypes: true })) {
    const url = relative(root, join(entry.parentPath, entry.name)).split(sep).join('/');
    if (!entry.isDirectory() && !(entry.isFile() && isBootAsset('/' + url))) {
      throw new Error('Unexpected file in Brotli output path');
    }
  }
  rmSync(root, { recursive: true });
}
let total = 0;
for (const { url } of boot) {
  const data = readFileSync(join(web, url));
  const compressed = brotliCompressSync(data, { params: {
    [constants.BROTLI_PARAM_QUALITY]: 11,
    [constants.BROTLI_PARAM_LGWIN]: Math.min(24, Math.max(10, Math.ceil(Math.log2(data.length + 16)))),
    [constants.BROTLI_PARAM_SIZE_HINT]: data.length,
  } });
  if (!brotliDecompressSync(compressed).equals(data)) {
    throw new Error('Brotli round trip failed for ' + url);
  }
  const file = join(root, url);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, compressed);
  total += compressed.length;
}
console.log('Brotli startup assets:', boot.length, 'files,', total, 'bytes');
