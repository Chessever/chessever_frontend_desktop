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

test('first paint follows the saved choice and only consults system brightness in System', () => {
  assert.deepEqual(boot({ systemLight: true }), dark);
  assert.deepEqual(boot({ mode: '"light"', systemLight: false }), light);
  assert.deepEqual(boot({ mode: '"dark"', systemLight: true, legacy: 'true' }), dark);
  assert.deepEqual(boot({ mode: '"system"', systemLight: true }), light);
  assert.deepEqual(boot({ mode: '"system"', systemLight: false }), dark);
});

test('legacy, invalid and inaccessible preferences match Flutter defaults', () => {
  assert.deepEqual(boot({ legacy: 'true' }), light);
  assert.deepEqual(boot({ legacy: '"true"' }), dark);
  assert.deepEqual(boot({ mode: '"other"', legacy: 'true' }), dark);
  assert.deepEqual(boot({ mode: '{' }), dark);
  assert.deepEqual(boot({ blocked: true }), dark);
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
