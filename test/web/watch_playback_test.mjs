import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';
import worker from '../../web_worker/index.js';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const site = 'https://chessever.com';
const html = { headers: { 'Content-Type': 'text/html' } };

// Feed the Worker's HTMLRewriter handlers the fields from a public broadcast.
function upstream(t, graph) {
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
