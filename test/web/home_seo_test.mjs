import assert from 'node:assert/strict';
import test from 'node:test';
import { installHomeMetadata } from '../../web/home_seo.js';

test('Back restores the original public metadata once, only for the same URL', t => {
  const listeners = {};
  const location = new URL('https://chessever.com/news/42/final?language=en');
  const nodes = new Set();
  function element(name) {
    return { name, nodeType: 1, remove() { nodes.delete(this); } };
  }
  const title = element('title');
  const tags = [element('canonical'), element('robots'), element('schema')];
  const head = {
    childNodes: [{ nodeType: 8, data: 'public-seo-start' }, title, ...tags,
      { nodeType: 8, data: 'public-seo-end' }],
    append(...items) { items.forEach(item => nodes.add(item)); },
    querySelector() { return null; },
    querySelectorAll(selector) {
      assert.equal(selector, '[data-home-seo]');
      return [...nodes].filter(node => node.name === 'home');
    },
    insertAdjacentHTML() { nodes.add(element('home')); },
  };
  head.append(...tags);
  const document = {
    title: 'Chess final', baseURI: location.origin + '/', head,
    querySelector: () => title, createElement: element,
  };
  const globals = {
    location, document, window: { addEventListener: (name, fn) => { listeners[name] = fn; } },
    MutationObserver: class { observe() {} disconnect() {} },
  };
  for (const [key, value] of Object.entries(globals)) {
    const old = Object.getOwnPropertyDescriptor(globalThis, key);
    t.after(() => old ? Object.defineProperty(globalThis, key, old) : delete globalThis[key]);
    globalThis[key] = value;
  }
  installHomeMetadata();
  const original = location.href;
  const games = '/player/magnus-carlsen/1503014/games';
  for (const path of [games + '?eco=b90&color=WHITE&private=x', games, '/', '/app/home', '/app/home/today', '/news/42/final?language=fr', '/app/settings']) {
    location.href = new URL(path, original);
    listeners['chessever-location']();
    assert.equal(tags.some(node => nodes.has(node)), false);
    assert.equal([...nodes].some(node => node.name === 'home'), ['/', '/app/home', '/app/home/today'].includes(path));
    const links = [...nodes].filter(node => node.rel === 'canonical');
    assert.deepEqual(links.map(node => node.href), path.startsWith(games)
      ? [location.origin + games + (path === games ? '' : '?color=white&eco=B90')] : []);
    location.href = original;
    listeners.popstate();
    listeners['chessever-location']();
    assert.equal(document.title, 'Chess final');
    assert.deepEqual([...nodes], tags);
  }
});
