import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { brotliDecompressSync } from 'node:zlib';

import { BR_PREFIX, isBootAsset } from '../../web_worker/boot_assets.js';
import worker from '../../web_worker/index.js';

const wasm = '/main.dart.1a2b3c4d.wasm';
const sidecar = path => BR_PREFIX + path.slice(1);
const ctx = { waitUntil() {} };
const request = (path, headers = {}, method = 'GET') =>
  new Request('https://chessever.com' + path, { method, headers: { 'Accept-Encoding': 'gzip, br', ...headers } });
const env = fetch => ({
  WEB_APEX_CUTOVER: '1',
  ASSETS: { fetch },
  RANKINGS_SITE: { fetch: async () => assert.fail('Static assets must not reach the backend') },
});

test('build keeps the public files and encodes only hashed startup assets', t => {
  const parent = realpathSync(tmpdir());
  const root = mkdtempSync(join(parent, 'ce-boot-'));
  t.after(() => {
    assert.equal(dirname(realpathSync(root)), parent);
    rmSync(root, { recursive: true });
  });
  const startup = [wasm, '/main.dart.00001111.mjs', '/assets/packages/Inter-Bold.09876543.ttf',
    '/assets/fonts/Icons.123abcde.otf', '/assets/FontManifest.11111111.json',
    '/assets/AssetManifest.bin.22222222.json'];
  const other = ['/main.dart.00001111.js', '/main.dart.wasm', '/assets/font.ttf',
    '/assets/photo.09876543.png', '/stockfish/engine.12345678.wasm', '/assets/other.01234567.json'];
  const entries = [...startup, ...other].map(path => ({ url: path.slice(1), urlHashed: true }));
  const original = Buffer.from('startup bytes'.repeat(500));
  for (const { url } of entries) {
    mkdirSync(dirname(join(root, url)), { recursive: true });
    writeFileSync(join(root, url), original);
  }
  const manifest = join(root, 'precache_manifest.json');
  writeFileSync(manifest, JSON.stringify({ entries }));
  const run = () => execFileSync(process.execPath, [
    fileURLToPath(new URL('../../scripts/precompress_web.mjs', import.meta.url)), root,
  ]);
  run();
  assert.deepEqual(JSON.parse(readFileSync(manifest)), { entries });
  for (const path of startup) {
    assert.deepEqual(readFileSync(join(root, path)), original);
    assert.deepEqual(brotliDecompressSync(readFileSync(join(root, sidecar(path)))), original);
    assert.equal(isBootAsset(sidecar(path)), false);
  }
  for (const path of other) assert.equal(existsSync(join(root, sidecar(path))), false);

  writeFileSync(manifest, JSON.stringify({ entries: entries.slice(0, 1) }));
  run();
  assert.equal(existsSync(join(root, sidecar(startup[1]))), false);
});

for (const [method, status] of [['GET', 200], ['HEAD', 200], ['GET', 304]]) {
  test(method + ' keeps the Brotli representation headers for ' + status, async () => {
    const headers = status === 304 ? { 'If-None-Match': '"br-etag"' } : {};
    const body = method === 'GET' && status === 200 ? 'encoded' : null;
    const seen = [];
    const res = await worker.fetch(request(wasm, headers, method), env(async req => {
      seen.push(new URL(req.url).pathname);
      assert.equal(req.method, method);
      assert.equal(req.headers.get('Accept-Encoding'), 'identity');
      assert.equal(req.headers.get('If-None-Match'), status === 304 ? '"br-etag"' : null);
      return new Response(body, { status, headers: {
        'Content-Type': 'application/wasm', ETag: '"br-etag"', Vary: 'Origin',
      } });
    }), ctx);
    assert.deepEqual(seen, [sidecar(wasm)]);
    assert.equal(res.status, status);
    assert.equal(res.headers.get('Content-Encoding'), 'br');
    assert.equal(res.headers.get('Content-Type'), 'application/wasm');
    assert.equal(res.headers.get('ETag'), '"br-etag"');
    assert.match(res.headers.get('Vary'), /Origin, Accept-Encoding/i);
    assert.match(res.headers.get('Cache-Control'), /immutable, no-transform/);
    assert.equal(res.headers.get('Document-Isolation-Policy'), 'isolate-and-credentialless');
    assert.equal(await res.text(), body ?? '');
  });
}

test('use the original client preferences and leave ranges to ASSETS', async () => {
  for (const [accepted, expected, extra] of [
    ['', false], ['gzip', false], ['*', false], ['br;q=0, *;q=1', false],
    ['gzip, BR; q=0.000', false], ['br;q=0.01', true], ['gzip, br', true],
    ['br', false, { Range: 'bytes=1-4' }], ['br', false, { 'If-Range': '"raw"' }],
  ]) {
    const req = request(wasm, extra);
    req.cf = { clientAcceptEncoding: accepted };
    const seen = [];
    const response = await worker.fetch(req, env(async r => {
      seen.push(new URL(r.url).pathname);
      return new Response('asset');
    }), ctx);
    assert.deepEqual(seen, [expected ? sidecar(wasm) : wasm]);
    assert.equal(response.headers.get('Content-Encoding'), expected ? 'br' : null);
    assert.equal(response.headers.get('Vary'), 'Accept-Encoding');
  }
});

test('missing variants never substitute an HTML fallback or hide the original file', async () => {
  for (const status of [200, 404, 500]) {
    const seen = [];
    const response = await worker.fetch(request(wasm), env(async req => {
      const path = new URL(req.url).pathname;
      seen.push(path);
      if (path === wasm) return new Response('original');
      return new Response('<html>', { status, headers: { 'Content-Type': 'text/html' } });
    }), ctx);
    assert.deepEqual(seen, [sidecar(wasm), wasm]);
    assert.equal(await response.text(), 'original');
    assert.equal(response.headers.get('Content-Encoding'), null);
    assert.equal(response.headers.get('Vary'), 'Accept-Encoding');
  }
});

test('raw representations are internal and existing compatibility mounts still work', async () => {
  const seen = [];
  const config = env(async req => {
    seen.push(new URL(req.url).pathname);
    return new Response('encoded');
  });
  assert.equal((await worker.fetch(request(sidecar(wasm)), config, ctx)).status, 404);
  assert.equal((await worker.fetch(request(sidecar(wasm), { Accept: 'text/html' }), config, ctx)).status, 404);
  assert.deepEqual(seen, []);
  delete config.WEB_APEX_CUTOVER;
  const mounted = await worker.fetch(request('/webapp' + wasm), config, ctx);
  assert.equal(mounted.headers.get('Content-Encoding'), 'br');
  assert.deepEqual(seen, [sidecar(wasm)]);
});

test('a partial response preserves the range and never reads compressed bytes', async () => {
  const res = await worker.fetch(request(wasm, { Range: 'bytes=1-4' }), env(async req => {
    assert.equal(new URL(req.url).pathname, wasm);
    assert.equal(req.headers.get('Range'), 'bytes=1-4');
    return new Response('data', { status: 206, headers: { 'Content-Range': 'bytes 1-4/6' } });
  }), ctx);
  assert.equal(res.status, 206);
  assert.equal(res.headers.get('Content-Encoding'), null);
  assert.equal(res.headers.get('Content-Range'), 'bytes 1-4/6');
  assert.equal(res.headers.get('Vary'), 'Accept-Encoding');
  assert.equal(await res.text(), 'data');
});

test('the shader preparation can be switched off without a build', async () => {
  const files = env(async () => Response.json({ id: 'list1' }));
  const list = (extra) => worker.fetch(request('/shader-prep/list.json'), { ...files, ...extra }, ctx);
  assert.deepEqual(await (await list()).json(), { id: 'list1' });
  assert.equal((await list({ SHADER_PREP: 'off' })).status, 204);
});

test('the database worker is asked for once a day, its engine never again', async () => {
  const engine = '/assets/sqlite3.0123abcd.wasm';
  const files = env(async req => {
    const path = new URL(req.url).pathname;
    if (path === engine) return new Response('engine', { headers: { 'Content-Type': 'application/wasm' } });
    if (path === '/sqflite_sw.js') return new Response('worker', { headers: { 'Content-Type': 'text/javascript' } });
    return new Response('<html>', { headers: { 'Content-Type': 'text/html' } });
  });
  const cache = async path => (await worker.fetch(request(path), files, ctx)).headers.get('Cache-Control');
  assert.equal(await cache('/sqflite_sw.js'), 'public, max-age=86400');
  assert.match(await cache(engine), /max-age=31536000, immutable/);
  // An engine of another build is a 404 nobody stores: the app then opens the
  // same database on the main thread.
  const missing = await worker.fetch(request('/assets/sqlite3.99999999.wasm'), files, ctx);
  assert.equal(missing.status, 404);
  assert.equal(missing.headers.get('Cache-Control'), 'no-store');
  // A page sent in the worker's place must not stay for a day.
  const page = env(async () => new Response('<html>', { headers: { 'Content-Type': 'text/html' } }));
  assert.equal((await worker.fetch(request('/sqflite_sw.js'), page, ctx)).headers.get('Cache-Control'), null);
});

test('both web workers run for the database worker script', () => {
  for (const config of ['wrangler.web.jsonc', 'wrangler.web.uat.jsonc']) {
    const text = readFileSync(fileURLToPath(new URL('../../' + config, import.meta.url)), 'utf8');
    const json = text.replace(/^\s*\/\/.*$/gm, '');
    const parsed = JSON.parse(json);
    assert.ok(parsed.assets.run_worker_first.includes('/sqflite_sw.js'),
      config + ' must run the Worker for /sqflite_sw.js');
  }
});
