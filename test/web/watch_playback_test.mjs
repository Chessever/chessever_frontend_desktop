import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import worker from '../../web_worker/index.js';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const site = 'https://chessever.com';
const html = { headers: { 'Content-Type': 'text/html' } };

// Feed the Worker's HTMLRewriter handlers the fields from a public broadcast.
function upstream(t, graph, oldImage) {
  const previous = globalThis.HTMLRewriter;
  t.after(() => { globalThis.HTMLRewriter = previous; });
  globalThis.HTMLRewriter = class {
    on(selector, handler) {
      const value = {
        title: 'Final | ChessEver',
        h1: 'Final &amp; &quot;commentary&quot;',
        'script[type="application/ld+json"]': JSON.stringify({
          '@context': 'https://schema.org', '@graph': graph,
        }),
      }[selector];
      if (value) {
        let end;
        handler.element({ tagName: selector, onEndTag: fn => { end = fn; } });
        handler.text({ text: value });
        end();
      }
      if (selector === 'meta[content]' && oldImage) {
        for (const key of ['og:image', 'og:image:secure_url', 'twitter:image']) {
          handler.element({ getAttribute: name => ({ property: key, content: oldImage })[name] });
        }
      }
      if (selector === 'meta[name="description"]') {
        handler.element({ getAttribute: () => 'Watch the final' });
      }
      return this;
    }
    transform(response) { return response; }
  };
}

async function render(path, agent, fetch = () => new Response('broadcast', html)) {
  const response = await worker.fetch(new Request(site + path, {
    headers: { 'User-Agent': agent },
  }), {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(shell, html) },
    RANKINGS_SITE: { fetch },
  });
  return response.text();
}

test('browser and Googlebot see the same primary player on every Watch scope', async t => {
  upstream(t, [{ '@type': 'VideoObject', uploadDate: '2026-12-01' }]);
  for (const key of [
    'tour/TXOB6NBB/youtube-9hqpMJEqnqc', 'round/PFCfnZhN/twitch-ingoscarardila',
    'group/gb_nKADDSF2/yt-xL-j4UXDb08', 'round/abc/kick-example', 'group/cup/en',
  ]) {
    for (const agent of ['Mozilla/5.0 Chrome/130.0', 'Googlebot/2.1']) {
      const body = await render('/watch/' + key + '?utm_source=test', agent);
      const embed = site + '/embed/video/' + key + '?autoplay=0';
      assert.equal(body.match(/<iframe /g)?.length, 1, key);
      assert.ok(body.includes('title="Final &amp; &quot;commentary&quot;" src="' + embed + '"'));
      assert.match(body, /<\/h1><iframe [^>]+><\/iframe><p>Watch the final/);
      assert.ok(body.includes('"embedUrl":"' + embed + '"'));
      assert.ok(body.includes('"mainEntityOfPage":"' + site + '/watch/' + key + '"'));
      assert.ok(body.includes('"uploadDate":"2026-12-01"'));
    }
  }
});

test('directories, missing streams and redirects to a listing get no player', async t => {
  upstream(t, []);
  for (const path of ['/watch', '/watch/about', '/watch/creators', '/watch/creators/language/en']) {
    assert.doesNotMatch(await render(path, 'Googlebot'), /<iframe /);
  }
  for (const response of [new Response(null, { status: 404 }), Response.redirect(site + '/watch')]) {
    assert.doesNotMatch(await render('/watch/tour/cup/old', 'Googlebot', () => response), /<iframe /);
  }
});

test('first Flutter frame disposes of the preview player', () => {
  const script = [...shell.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .find(([, source]) => source.includes("getElementById('watch-preview')"))[1];
  const removed = [];
  let ready;
  runInNewContext(script, {
    setTimeout() {},
    window: { addEventListener(name, fn) { if (name === 'flutter-first-frame') ready = fn; } },
    document: {
      documentElement: { classList: { add() {} } },
      getElementById: id => ({ remove: () => removed.push(id) }),
    },
  });
  ready();
  assert.ok(removed.includes('watch-preview'));
});

test('a legacy redirect uses the resolved player and preserves provider metadata', async t => {
  const provider = 'https://www.youtube.com/embed/xL-j4UXDb08';
  upstream(t, [{ '@type': 'VideoObject', embedUrl: provider }]);
  const target = '/watch/group/cup/youtube-xL-j4UXDb08';
  const body = await render('/watch/group/cup/yt-xL-j4UXDb08', 'Googlebot', request =>
    request.url === site + target ? new Response('broadcast', html) : Response.redirect(site + target));
  assert.ok(body.includes('/embed/video/group/cup/youtube-xL-j4UXDb08?autoplay=0'));
  assert.ok(body.includes('"embedUrl":"' + provider + '"'));
  assert.ok(body.includes('"mainEntityOfPage":"' + site + target + '"'));
});

function videoGraph(body) {
  const json = body.match(/<script type="application\/ld\+json">([^<]+)<\/script>/);
  return json && JSON.parse(json[1])['@graph'].find(node => node['@type'] === 'VideoObject');
}

test('BlitzStream uses the same opaque title card in the page and streamed sitemap', async t => {
  const path = '/watch/tour/TXOB6NBB/twitch-blitzstream';
  const original = 'https://static-cdn.jtvnw.net/transparent.png';
  const embedUrl = 'https://player.twitch.tv/?channel=blitzstream&parent=chessever.com';
  upstream(t, [{ '@type': 'VideoObject', name: 'Échecs & Blitz', thumbnailUrl: [original], embedUrl }], original);
  const body = await render(path, 'Googlebot');
  const video = videoGraph(body);
  const [image] = video.thumbnailUrl;
  assert.equal(video.embedUrl, embedUrl);
  assert.equal(new URL(image).pathname, '/api/og/broadcast');
  assert.equal(new URL(image).searchParams.get('title'), 'Échecs & Blitz');
  assert.equal(new URL(image).searchParams.get('label'), 'Twitch · blitzstream');
  assert.ok(!body.includes(original));
  const escaped = image.replaceAll('&', '&amp;');
  assert.ok(body.includes('property="og:image" content="' + escaped + '"'));
  assert.ok(body.includes('name="twitter:image" content="' + escaped + '"'));
  const entry = '<url><loc>' + site + path + '</loc><video:video><video:thumbnail_loc>' + original +
    '</video:thumbnail_loc><video:title>Échecs &amp; Blitz</video:title></video:video></url>';
  const other = entry.replace('twitch-blitzstream', 'youtube-9hqpMJEqnqc');
  const xml = '<urlset>' + entry + other + '</urlset>';
  const bytes = new TextEncoder().encode(xml);
  let pos = 0;
  const sitemap = await worker.fetch(new Request(site + '/video-sitemap.xml'), {
    WEB_APEX_CUTOVER: '1',
    ASSETS: { fetch: () => new Response(null, { status: 404 }) },
    RANKINGS_SITE: { fetch: () => new Response(new ReadableStream({
      pull(controller) {
        if (pos === bytes.length) controller.close();
        else controller.enqueue(bytes.slice(pos, ++pos));
      },
    }), { headers: { 'Content-Type': 'application/xml', ETag: 'stale' } }) },
  });
  assert.equal(sitemap.headers.get('ETag'), null);
  assert.equal(await sitemap.text(), xml.replace(original, escaped));
});

test('Miterryble recovers missing metadata only for the matching public session', async t => {
  upstream(t, []);
  const path = '/watch/tour/yz0P6dLd/twitch-miterryble';
  const publication = { title: 'Tournament commentary', uploadDate: '2026-12-18T12:00:00Z' };
  const stream = { id: 'twitch-miterryble', provider: 'twitch', platforms: ['web'], publication };
  const data = { source: { scope: 'tour', id: 'yz0P6dLd' }, streams: [stream] };
  const api = t.mock.method(globalThis, 'fetch', async () => Response.json(data));
  const body = await render(path, 'Mozilla/5.0');
  assert.equal(api.mock.calls[0].arguments[0], 'https://api.broadcast.chessever.com/api/broadcast/watch/tour/yz0P6dLd');
  const video = videoGraph(body);
  assert.equal(video.uploadDate, publication.uploadDate);
  assert.equal(video.name, publication.title);
  assert.equal(video.mainEntityOfPage, site + path);
  assert.ok(video.thumbnailUrl[0].startsWith(site + '/api/og/broadcast?'));
  delete publication.uploadDate;
  const incomplete = await render(path, 'Googlebot');
  assert.match(incomplete, /property="og:image"/);
  assert.match(incomplete, /property="og:video"/);
  assert.equal(videoGraph(incomplete), null);
  publication.sessionMismatch = true;
  assert.doesNotMatch(await render(path, 'Googlebot'), /api\/og\/broadcast|VideoObject/);
});

test('existing YouTube publication thumbnails are retained', async t => {
  const thumbnailUrl = ['https://i.ytimg.com/vi/9hqpMJEqnqc/hqdefault.jpg'];
  upstream(t, [{ '@type': 'VideoObject', thumbnailUrl }]);
  const body = await render('/watch/tour/TXOB6NBB/youtube-9hqpMJEqnqc', 'Googlebot');
  assert.deepEqual(videoGraph(body).thumbnailUrl, thumbnailUrl);
});
