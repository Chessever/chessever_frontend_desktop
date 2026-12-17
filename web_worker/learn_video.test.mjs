import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import worker from './index.js';

test('Learn tutorial uses a first-party MP4 and preserves range requests', async () => {
  const guides = JSON.parse(readFileSync(new URL('../assets/site_pages/learn_guides.json', import.meta.url)));
  const video = new URL(guides.find(guide => guide.title === 'Get news about your favorite players').video);
  assert.equal(video.origin, 'https://chessever.com');
  const bytes = readFileSync(new URL('../web' + video.pathname, import.meta.url));
  assert.equal(bytes.toString('ascii', 4, 8), 'ftyp');

  const range = 'bytes=0-255';
  const contentRange = `bytes 0-255/${bytes.length}`;
  const env = {
    WEB_APEX_CUTOVER: '1',
    RANKINGS_SITE: { fetch: () => assert.fail('tutorial should not hit the legacy worker') },
    ASSETS: { fetch(request) {
      assert.equal(request.url, video.href);
      assert.equal(request.headers.get('range'), range);
      return new Response(bytes.subarray(0, 256), {
        status: 206,
        headers: { 'Content-Type': 'video/mp4', 'Content-Range': contentRange },
      });
    } },
  };
  const response = await worker.fetch(new Request(video, { headers: { range } }), env, {});
  assert.equal(response.status, 206);
  assert.equal(response.headers.get('content-type'), 'video/mp4');
  assert.equal(response.headers.get('content-range'), contentRange);
  assert.equal((await response.arrayBuffer()).byteLength, 256);
});
