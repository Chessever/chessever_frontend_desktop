// Run the actual inline script before Flutter starts.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { installHomeMetadata } from '../../web/home_seo.js';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const match = html.match(/<script id="chessever-appearance">([\s\S]*?)<\/script>/);
assert.ok(match);
assert.ok(match.index > html.indexOf('<title>ChessEver</title>'));

function boot({ mode, legacy, systemLight, blocked, missingColor } = {}) {
  const stored = {
    'flutter.appearance.mode.v1': mode,
    'flutter.appearance.light.v1': legacy,
  };
  const tags = {
    'color-scheme': { content: 'dark' },
    'apple-mobile-web-app-status-bar-style': { content: 'black' },
  };
  if (!missingColor) tags['theme-color'] = { content: '#141416' };
  const dataset = {};
  vm.runInNewContext(match[1], {
    localStorage: { getItem(key) {
      if (blocked) throw new Error('Storage unavailable');
      return stored[key] ?? null;
    } },
    matchMedia: query => ({ matches: systemLight && query === '(prefers-color-scheme: light)' }),
    document: {
      documentElement: { dataset },
      querySelector: s => tags[s.match(/^meta\[name="([^"]+)"\]$/)[1]] ?? null,
    },
  });
  return [
    dataset.theme ?? 'dark',
    tags['color-scheme'].content,
    tags['theme-color']?.content,
    tags['apple-mobile-web-app-status-bar-style'].content,
  ];
}

const dark = ['dark', 'dark', '#141416', 'black'];
const light = ['light', 'light', '#f5f5f7', 'default'];

test('first paint follows the device by default and respects fixed themes', () => {
  assert.deepEqual(boot({ systemLight: true }), light);
  assert.deepEqual(boot({ systemLight: false }), dark);
  assert.deepEqual(boot({ mode: '"light"', systemLight: false }), light);
  assert.deepEqual(boot({ mode: '"dark"', systemLight: true, legacy: 'true' }), dark);
  assert.deepEqual(boot({ mode: '"system"', systemLight: true }), light);
  assert.deepEqual(boot({ mode: '"system"', systemLight: false }), dark);
});

test('legacy, invalid and inaccessible preferences match Flutter defaults', () => {
  assert.deepEqual(boot({ legacy: 'true', systemLight: false }), light);
  assert.deepEqual(boot({ legacy: 'false', systemLight: true }), dark);
  assert.deepEqual(boot({ legacy: '"true"' }), dark);
  assert.deepEqual(boot({ mode: '"other"', legacy: 'true' }), dark);
  assert.deepEqual(boot({ mode: '{' }), dark);
  for (const prefs of [{ blocked: true }, { mode: '{' }, { mode: '"other"' }, { legacy: '"true"' }]) {
    assert.deepEqual(boot({ ...prefs, systemLight: true }), light);
    assert.deepEqual(boot({ ...prefs, systemLight: false }), dark);
  }
  assert.deepEqual(boot({ mode: '"light"', missingColor: true }),
    ['light', 'light', undefined, 'default']);
});

test('navigation drops the old SEO tags and keeps the browser theme color', t => {
  // The Worker can supply theme-color inside its replaceable head fragment.
  const removed = [];
  const title = { nodeType: 1 };
  const meta = name => ({ nodeType: 1, name, remove: () => removed.push(name) });
  const head = {
    childNodes: [
      { nodeType: 8, data: 'public-seo-start' }, title,
      meta('description'), meta('theme-color'),
      { nodeType: 8, data: 'public-seo-end' },
    ],
    append() {},
  };
  const location = new URL('https://chessever.com/rankings');
  const events = new EventTarget();
  Object.assign(globalThis, {
    document: {
      title: 'Rankings', head, baseURI: location.origin + '/',
      querySelector: selector => selector === 'title' ? title : null,
      createElement: () => ({}),
    },
    window: events, location,
    MutationObserver: class { observe() {} disconnect() {} },
  });
  t.after(() => {
    for (const name of ['document', 'window', 'location', 'MutationObserver']) {
      delete globalThis[name];
    }
  });
  installHomeMetadata();
  assert.deepEqual(removed, []);
  location.pathname = '/events';
  events.dispatchEvent(new Event('chessever-location'));
  assert.deepEqual(removed, ['description']);
});

test('a filter that only rewrites the address keeps the page title', t => {
  const title = { nodeType: 1 };
  const head = {
    childNodes: [
      { nodeType: 8, data: 'public-seo-start' }, title,
      { nodeType: 1, name: 'description', remove() {} },
      { nodeType: 8, data: 'public-seo-end' },
    ],
    append() {},
  };
  const location = new URL('https://chessever.com/reports');
  const events = new EventTarget();
  Object.assign(globalThis, {
    document: {
      title: 'Reports | ChessEver', head, baseURI: location.origin + '/',
      querySelector: selector => selector === 'title' ? title : null,
      createElement: () => ({}),
    },
    window: events, location,
    MutationObserver: class { observe() {} disconnect() {} },
  });
  t.after(() => {
    for (const name of ['document', 'window', 'location', 'MutationObserver']) {
      delete globalThis[name];
    }
  });
  installHomeMetadata();
  location.search = '?eco=B90';
  events.dispatchEvent(new CustomEvent('chessever-location', { detail: 'Reports | ChessEver' }));
  assert.equal(document.title, 'Reports | ChessEver');
});
