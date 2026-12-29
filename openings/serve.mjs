// Node's built-in libraries are sufficient to run the pre-built copy.
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import fs from 'node:fs/promises';
import { Readable } from 'node:stream';
import { gzipSync } from 'node:zlib';
import { publicSettings } from './tools/config.mjs';
import { openings } from './server/worker.mjs';

const root = fileURLToPath(new URL('./dist/', import.meta.url));
const port = Number(process.env.PORT || 3000);
const types = {
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.html': 'text/html',
  '.xml': 'application/xml',
  '.webp': 'image/webp',
  '.png': 'image/png',
  '.woff2': 'font/woff2',
  '.txt': 'text/plain',
  '.md': 'text/plain',
  '.svg': 'image/svg+xml',
  '.json': 'application/json',
  '.wasm': 'application/wasm',
};
const config = publicSettings();
const memory = new Map();
const cache = {
  async match(req) {
    const value = memory.get(req.url);
    if (!value || value.expires < Date.now()) return undefined;
    return new Response(value.data, { headers: value.headers });
  },
  async put(req, res) {
    if (memory.size >= 350) memory.delete(memory.keys().next().value);
    memory.set(req.url, {
      data: await res.arrayBuffer(),
      headers: res.headers,
      expires: Date.now() + (req.url.includes('/api/moves') ? 3600 : 240) * 1000,
    });
  },
};
export const localAssets = {
  async fetch(req) {
    const name = new URL(req.url).pathname;
    const file = path.resolve(root, '.' + name);
    if (!file.startsWith(root)) return new Response(null, { status: 404 });
    try {
      const value = await fs.readFile(file);
      const type = types[path.extname(name)] || 'application/octet-stream';
      return new Response(req.method === 'HEAD' ? null : value, {
        headers: {
          'Content-Type': type + (type.startsWith('text/') ? '; charset=utf-8' : ''),
          'Content-Length': value.byteLength,
        },
      });
    } catch {
      return new Response(null, { status: 404 });
    }
  },
};
const env = {
  SUPABASE_URL: config.url,
  SUPABASE_ANON_KEY: config.anon,
  BOOK_CACHE: cache,
  ASSETS: localAssets,
};
const ctx = {
  waitUntil(work) {
    void work.catch(() => {});
  },
};
const inflight = new Map();
async function responseFor(req) {
  const url = new URL(req.url);
  const p = url.pathname;
  if (p === '/' && ['GET', 'HEAD'].includes(req.method))
    return new Response(null, { status: 302, headers: { Location: '/openings' } });
  if (p === '/favicon.ico')
    return new Response(null, { status: 302, headers: { Location: '/opening-assets/mark.png' } });
  if (p === '/robots.txt')
    return new Response('User-agent: *\nDisallow: /\n', {
      headers: { 'Content-Type': 'text/plain' },
    });
  if (p === '/sitemap.xml')
    return openings(new Request(url.origin + '/openings/sitemap.xml', req), env, ctx);
  if (p.startsWith('/openings/api/') && req.method === 'GET' && !req.headers.has('cookie')) {
    if (!inflight.has(req.url)) {
      inflight.set(
        req.url,
        openings(req, env, ctx).finally(() => inflight.delete(req.url)),
      );
    }
    return (await inflight.get(req.url)).clone();
  }
  return openings(req, env, ctx);
}
export function start() {
  const server = http.createServer(async (req, res) => {
    try {
      const request = new Request('http://localhost:' + port + req.url, {
        headers: req.headers,
        method: req.method,
        ...(req.method === 'POST' ? { body: Readable.toWeb(req), duplex: 'half' } : {}),
      });
      const answer = await responseFor(request);
      const headers = Object.fromEntries(answer.headers);
      const cookies = answer.headers.getSetCookie();
      if (cookies.length) headers['set-cookie'] = cookies;
      let buffer = Buffer.from(await answer.arrayBuffer());
      if (
        buffer.length > 800 &&
        /\bgzip\b/.test(req.headers['accept-encoding'] || '') &&
        /^(text|application\/(?:json|xml|wasm)|image\/svg)/.test(headers['content-type'] || '')
      ) {
        buffer = gzipSync(buffer, { level: 5 });
        headers['content-encoding'] = 'gzip';
        headers.vary = 'Accept-Encoding';
      }
      if (req.method !== 'HEAD') headers['content-length'] = buffer.length;
      res.writeHead(answer.status, headers);
      res.end(buffer);
    } catch (err) {
      console.error('Preview request failed:', err.name, err.message);
      res.writeHead(500, { 'Cache-Control': 'no-store' });
      res.end('Unable to load this page.');
    }
  });
  server.listen(port, process.env.HOST || '0.0.0.0', () => {
    console.log(
      'ChessEver openings · http://localhost:' +
        port +
        '/openings · ' +
        (config.anon ? 'Gamebase connected client' : 'local snapshot mode'),
    );
  });
  return server;
}
if (path.resolve(process.argv[1] || '') === fileURLToPath(import.meta.url)) start();
