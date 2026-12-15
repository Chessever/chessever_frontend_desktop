import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

test('the bootstrap leaves Events JSON requests on the site and relays artwork', () => {
  const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
  const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)];
  const bootstrap = scripts.find(([, script]) => script.includes('var relayHosts'))?.[1];
  assert.ok(bootstrap);
  const location = new URL('https://app.chessever.com/events');
  const window = { fetch: (target) => target };
  class XMLHttpRequest {
    open(_method, target) { return target; }
  }
  runInNewContext(bootstrap, { window, location, XMLHttpRequest, URL,
    document: { baseURI: 'https://app.chessever.com/' },
  });
  const api = 'https://chessever.com/api/events/directory?page=0';
  const article = new URL('/_rankings/api/news/858/events', location).href;
  assert.equal(window.fetch(article), article);
  assert.equal(new XMLHttpRequest().open('GET', article), article);
  const search = new URL('/_rankings/api/games/search?fen=8%2F8&page=1', location).href;
  assert.equal(window.fetch(search), search);
  assert.equal(new XMLHttpRequest().open('GET', search), search);
  const direct = 'https://chessever.com/api/games/search?fen=8%2F8&page=1';
  assert.equal(window.fetch(direct), direct);
  assert.equal(new XMLHttpRequest().open('GET', direct), direct);
  const other = 'https://chessever.com/api/games/search/image.png';
  assert.equal(window.fetch(other), '/_img?u=' + encodeURIComponent(other));
  const artwork = 'https://chessever.com/images/chesscom-events/titled-tuesday.png';
  assert.equal(window.fetch(api), api);
  assert.equal(new XMLHttpRequest().open('GET', api), api);
  assert.equal(window.fetch(artwork), '/_img?u=' + encodeURIComponent(artwork));
});
