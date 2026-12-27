import { boundedJson, escape } from './app_shell.js';
import { WATCH_PLAYBACK } from './public_routes.js';

const SITE = 'https://chessever.com';

// Twitch's live preview can become a transparent placeholder when a channel
// goes offline. The site's existing broadcast card renders an opaque 1200x630
// PNG and never switches to a different session on that channel.
function poster(path, title) {
  const stream = path.split('/').pop();
  const url = new URL('/api/og/broadcast', SITE);
  url.searchParams.set('title', title || 'Chess broadcast');
  url.searchParams.set('label', stream.replace(/^twitch-/i, 'Twitch · '));
  return url.href;
}

function twitch(path, embed) {
  return /\/twitch-[\w-]+$/i.test(path) || URL.parse(embed)?.origin === 'https://player.twitch.tv';
}

// The publisher omits the entire VideoObject when just the thumbnail is
// missing. Recover only verified publication facts from the public playlist.
async function publication(path) {
  const [, , scope, id, key] = path.split('/');
  try {
    const response = await fetch('https://api.broadcast.chessever.com/api/broadcast/watch/' + scope + '/' + id, {
      redirect: 'error', signal: AbortSignal.timeout(1500), headers: { Accept: 'application/json' },
    });
    if (!response.ok) {
      await response.body?.cancel();
      return;
    }
    const data = await boundedJson(response, 1_000_000);
    if (data.source?.scope !== scope || data.source.id !== id) return;
    const stream = data.streams.find(item => item?.id === key);
    if (stream?.provider !== 'twitch' || (stream.platforms !== undefined &&
        !(Array.isArray(stream.platforms) && stream.platforms.includes('web')))) return null;
    const facts = stream.publication;
    if (facts?.sessionMismatch) return null;
    if (!facts?.title || typeof facts.title !== 'string' || typeof facts.uploadDate !== 'string' ||
        !Number.isFinite(Date.parse(facts.uploadDate))) return;
    return {
      '@type': 'VideoObject', '@id': SITE + path + '#video', url: SITE + path,
      name: facts.title, uploadDate: facts.uploadDate,
      description: typeof facts.description === 'string' ? facts.description : facts.title,
    };
  } catch {
    // The page can still supply a poster without claiming an upload date.
  }
}

export async function watchMetadata(page, content, head) {
  const videos = content.schema.filter(node => node['@type'] === 'VideoObject');
  if (videos.length > 1) return head;
  let video = videos[0];
  const isTwitch = twitch(page.path, video?.embedUrl);
  if (!video && isTwitch) {
    video = await publication(page.path);
    if (video === null) return head;
    if (video) content.schema.push(video);
  }
  if (video) {
    video.embedUrl ||= page.watchEmbed;
    video.mainEntityOfPage ||= content.seo.canonical || page.canonical;
  }
  const existing = [video?.thumbnailUrl].flat().some(value => URL.parse(value)?.protocol === 'https:');
  if (!isTwitch && (!video || existing)) return head;

  const image = poster(page.path, video?.name || content.heading || page.title);
  if (video) video.thumbnailUrl = [image];
  // Replace the complete image family, including stale secure URLs and sizes.
  let clean = head.replace(/<meta (?:property|name)="(?:og|twitter):image(?::[\w:-]+)?" content="[^"]*">/g, '');
  if (!clean.includes('property="og:video"')) {
    clean += `<meta property="og:video" content="${escape(page.watchEmbed)}">`;
  }
  return clean + `<meta property="og:image" content="${escape(image)}">` +
    '<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">' +
    `<meta name="twitter:image" content="${escape(image)}">`;
}

// The upstream serializer emits one escaped title and one player per URL.
// Keep its inventory, session availability checks and all other fields intact.
function rewriteEntry(entry) {
  const loc = entry.match(/<loc>([^<]+)<\/loc>/)?.[1];
  const url = URL.parse(loc);
  if (url?.origin !== SITE || !WATCH_PLAYBACK.test(url.pathname)) return entry;
  const player = entry.match(/<video:player_loc>([^<]+)<\/video:player_loc>/)?.[1];
  if (!twitch(url.pathname, player)) return entry;
  const title = entry.match(/<video:title>([^<]+)<\/video:title>/)?.[1];
  if (!title) return entry;
  const decoded = title.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'").replaceAll('&amp;', '&');
  const thumbnail = `<video:thumbnail_loc>${escape(poster(url.pathname, decoded))}</video:thumbnail_loc>`;
  if (!entry.includes('<video:thumbnail_loc>')) {
    return entry.replace('<video:video>', '<video:video>' + thumbnail);
  }
  return entry.replace(/<video:thumbnail_loc>[^<]*<\/video:thumbnail_loc>/, thumbnail);
}

export function videoSitemap(response) {
  if (response.status !== 200 || !response.body || !response.headers.get('Content-Type')?.includes('xml')) return response;
  const headers = new Headers(response.headers);
  for (const key of ['ETag', 'Last-Modified', 'Content-Length', 'Content-Encoding']) headers.delete(key);
  // Process complete entries across arbitrary UTF-8 and transport boundaries.
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  const encoder = new TextEncoder();
  let pending = '';
  return new Response(new ReadableStream({
    async pull(controller) {
      while (true) {
        const { done, value } = await reader.read();
        pending += decoder.decode(value, { stream: !done });
        const end = pending.lastIndexOf('</url>');
        if (end >= 0) {
          const xml = pending.slice(0, end + 6);
          controller.enqueue(encoder.encode(xml.replace(/<url>[\s\S]*?<\/url>/g, rewriteEntry)));
          pending = pending.slice(end + 6);
          return;
        }
        if (done || pending.length > 128_000) {
          if (pending) controller.enqueue(encoder.encode(pending));
          pending = '';
          if (done) controller.close();
          return;
        }
      }
    },
    cancel(reason) { return reader.cancel(reason); },
  }), { headers });
}
