import { publishedAuthorIds } from './author_ssr.js';
import { escape } from './app_shell.js';
import { eventDocument } from './events_ssr.js';
import { legacySitemapPath } from './legacy_events_redirect.js';
import { pageDocument } from './page_ssr.js';
import { playerDocument } from './player_ssr.js';
import { chesscomArchivePath, isApexAppPage, publicRedirect, sitemapCandidates, WATCH_PLAYBACK } from './public_routes.js';
import { rewriteVideoEntry } from './watch_thumbnail.js';
import { isBookPath, openingSitemap, openingsOn } from '../openings/server/worker.mjs';

const SITE = 'https://chessever.com';

// Only the page location belongs to our router. Leave media URLs, title,
// lastmod and other publisher metadata alone.
function canonicalLocation(request, url) {
  for (let step = 0; step < 5; step++) {
    if (!url || url.origin !== SITE || url.username || url.password ||
        url.searchParams.has('code') || url.href.length > 2048) return null;
    url.hash = '';
    const path = url.pathname.replace(/\/$/, '') || '/';
    url.pathname = path;
    const redirect = publicRedirect(request, url, { apex: true });
    if (redirect) {
      url = URL.parse(redirect.headers.get('Location'), url);
      continue;
    }
    // The terminal has its own canonical host. Archive detail links open
    // other records and are no longer standalone documents.
    if (path === '/tui' || chesscomArchivePath(path)?.detail) return null;
    const legacy = legacySitemapPath(url);
    if (!legacy) return null;
    if (legacy !== path + url.search) {
      url = URL.parse(legacy, SITE);
      continue;
    }
    // The Olympiad team directory is published by the website directly.
    if (/^\/broadcast\/[\w~-]+\/teams$/.test(path)) {
      return SITE + path + '?section=' + (url.searchParams.get('section') === 'women' ? 'women' : 'open');
    }
    if (path === '/app/reports') return SITE + '/app/reports/all';
    if (!isApexAppPage(url)) return null;
    const page = eventDocument(request, url) || playerDocument(request, url) || pageDocument(request, url);
    if (!page?.canonical || page.noindex) return null;
    if (page.canonical === url.href) return url.href;
    url = URL.parse(page.canonical);
  }
  return null;
}

function xmlText(value) {
  return value.trim().replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'").replaceAll('&amp;', '&');
}

// Next emits a urlset, with one unprefixed loc per url. Keep only the
// current partial entry and a set of emitted locations, even for large feeds.
// [book] holds the opening pages' own entries. They replace the app's plain
// ECO addresses and its retired explorer.
function sitemap(body, video, book) {
  const request = new Request(SITE, { headers: { 'User-Agent': 'Googlebot' } });
  const seen = new Set();
  function replaced(canonical) {
    const path = new URL(canonical).pathname;
    return !!book && (path === '/explorer' || isBookPath(path));
  }
  function entry(xml) {
    const loc = /<loc>([^<]*)<\/loc>/.exec(xml);
    if (!loc) return '';
    const url = URL.parse(xmlText(loc[1]));
    const canonical = canonicalLocation(request, url);
    if (!canonical || seen.has(canonical) || replaced(canonical) ||
        (video && !WATCH_PLAYBACK.test(new URL(canonical).pathname))) return '';
    seen.add(canonical);
    const clean = xml.replace(loc[0], () => '<loc>' + escape(canonical) + '</loc>');
    return video ? rewriteVideoEntry(clean) : clean;
  }
  function supplement() {
    const extra = [];
    for (const path of sitemapCandidates()) {
      const canonical = canonicalLocation(request, new URL(path, SITE));
      if (canonical && !seen.has(canonical) && !replaced(canonical)) {
        seen.add(canonical);
        extra.push('<url><loc>' + escape(canonical) + '</loc></url>');
      }
    }
    if (book) extra.push(book);
    return extra.join('\n');
  }
  const reader = body.getReader();
  const decoder = new TextDecoder();
  const encoder = new TextEncoder();
  let pending = '';
  return new ReadableStream({
    async pull(controller) {
      while (true) {
        const { done, value } = await reader.read();
        pending += decoder.decode(value, { stream: !done });
        const end = pending.lastIndexOf('</url>');
        if (done) {
          const tail = video ? pending : pending.replace('</urlset>', () => supplement() + '</urlset>');
          if (tail) controller.enqueue(encoder.encode(tail));
          controller.close();
          return;
        }
        if (end >= 0) {
          const chunk = pending.slice(0, end + 6);
          pending = pending.slice(end + 6);
          const clean = chunk.replace(/<url(?:\s[^>]*)?>[\s\S]*?<\/url>/g, entry);
          if (clean) {
            controller.enqueue(encoder.encode(clean));
            return;
          }
        } else if (pending.length > 1_000_000) {
          await reader.cancel();
          throw new Error('Unexpected sitemap entry size');
        }
      }
    },
    cancel(reason) { return reader.cancel(reason); },
  });
}

// Keep the backend's per-agent access rules and content signals. The
// download directory contains binaries, but this one exact path is HTML.
function robots(text, authors) {
  const lines = text.split(/\r?\n/);
  if (!lines.some(line => /^user-agent:/i.test(line))) return text;
  const output = [];
  for (const line of lines) {
    if (/^sitemap:\s*https:\/\/chessever\.com\/(?:(?:video|author)-)?sitemap\.xml\s*$/i.test(line)) continue;
    if (/^disallow:\s*\/download\/\s*$/i.test(line)) output.push('Allow: /download/app$');
    output.push(line);
  }
  const files = ['sitemap.xml', 'video-sitemap.xml'];
  if (authors) files.push('author-sitemap.xml');
  return output.join('\n').trimEnd() + '\n\n' + files.map(file => 'Sitemap: ' + SITE + '/' + file).join('\n') + '\n';
}

async function authorSitemap(request, env) {
  try {
    const ids = await publishedAuthorIds(env);
    const entries = [...ids].map(id => '<url><loc>' + SITE + '/app/collection-authors/' + id + '</loc></url>');
    return new Response(request.method === 'HEAD' ? null :
      '<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' +
      entries.join('') + '</urlset>', { headers: {
        'Content-Type': 'application/xml; charset=utf-8', 'Cache-Control': 'public, max-age=900',
      } });
  } catch {
    return new Response(null, { status: 503, headers: { 'Retry-After': '300', 'Cache-Control': 'no-store' } });
  }
}

export async function discoveryFile(request, url, env) {
  if (url.pathname === '/author-sitemap.xml') return authorSitemap(request, env);
  const site = env.RANKINGS_SITE;
  const headers = new Headers(request.headers);
  for (const key of ['If-None-Match', 'If-Modified-Since', 'Range', 'If-Range']) headers.delete(key);
  const response = await site.fetch(new Request(request, { headers }));
  const policy = url.pathname === '/robots.txt';
  if (response.status !== 200 || (!policy && !response.headers.get('Content-Type')?.includes('xml'))) return response;
  const outgoing = new Headers(response.headers);
  for (const key of ['ETag', 'Last-Modified', 'Content-Length', 'Content-Encoding']) outgoing.delete(key);
  if (request.method === 'HEAD' || !response.body) return new Response(null, { headers: outgoing });
  const body = policy
    ? robots(await response.text(), env.CATALOG_SUPABASE_URL && env.CATALOG_ANON_KEY)
    : url.pathname === '/video-sitemap.xml' ? sitemap(response.body, true)
    : sitemap(response.body, false, openingsOn(env) ? await openingSitemap(env, url).catch(() => '') : '');
  return new Response(body, { headers: outgoing });
}
