import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const script = (marker) => [...shell.matchAll(/<script(?: id="[^"]*")?>([\s\S]*?)<\/script>/g)]
  .find(([, body]) => body.includes(marker))[1];

function runHead(now, stored = {}, season = 'on', pathname = '/') {
  const classes = new Set();
  const window = {};
  const clock = { now: () => now, UTC: Date.UTC };
  runInNewContext(script("window.__chesseverHolidayPhase = phase"), {
    window,
    Date: clock,
    location: { pathname },
    localStorage: { getItem: (key) => stored[key] ?? null },
    document: {
      documentElement: { classList: { add: (name) => classes.add(name) } },
      querySelector: () => ({ content: season }),
    },
  });
  return { phase: window.__chesseverHolidayPhase, reserved: classes.has('holiday-preview') };
}

test('the strip is decided before the first paint, so a preview starts below it', () => {
  assert.deepEqual(runHead(Date.UTC(2026, 11, 21)), { phase: 'sale', reserved: true });
  assert.deepEqual(runHead(Date.UTC(2027, 0, 3)), { phase: 'gift', reserved: true });
  assert.deepEqual(runHead(Date.UTC(2026, 10, 30)), { phase: null, reserved: false });
  assert.deepEqual(runHead(Date.UTC(2027, 0, 9)), { phase: null, reserved: false });
  assert.deepEqual(runHead(Date.UTC(2026, 11, 21), { 'chessever:holiday-strip:2026:dismissed': '1' }),
    { phase: null, reserved: false });
  // One switch turns the season off.
  assert.deepEqual(runHead(Date.UTC(2026, 11, 21), {}, 'off'), { phase: null, reserved: false });
  // The legal pages carry no offer and reserve no space for one.
  for (const path of ['/privacy-policy', '/terms-of-use', '/terms-of-use/', '/app/privacy-policy']) {
    assert.deepEqual(runHead(Date.UTC(2026, 11, 21), {}, 'on', path), { phase: null, reserved: false }, path);
  }
  assert.equal(runHead(Date.UTC(2026, 11, 21), {}, 'on', '/about').phase, 'sale');
  // The reserved space is where the preview starts.
  assert.match(shell, /\.holiday-preview #public-page-preview \{ top: 36px; \}/);
  // The preview's own mount uses the same decision.
  assert.match(script('function mount()'), /var phase = window\.__chesseverHolidayPhase;/);
});

test('the strip stays out of the layout until its stylesheet has loaded', () => {
  const defined = new Map();
  const node = (name) => ({ name, hidden: false, listeners: {},
    addEventListener(type, fn) { this.listeners[type] = fn; } });
  const document = {
    getElementById: (id) => ({ content: { cloneNode: () => id } }),
  };
  class HTMLElement {
    attachShadow() {
      const sheet = node('link');
      const close = node('close');
      const season = node('season');
      this.parts = { sheet, close, season };
      return {
        children: [sheet, close, season],
        append() {},
        querySelector: (selector) => selector === 'link[rel="stylesheet"]' ? sheet
          : selector === '.site-season' ? { prepend() {} } : null,
      };
    }
  }
  runInNewContext(script("customElements.define(name"), {
    document, HTMLElement, customElements: { define: (name, type) => defined.set(name, type) },
  });
  assert.deepEqual([...defined.keys()], ['holiday-sale', 'holiday-gift']);
  for (const [event, Strip] of [['load', defined.get('holiday-sale')], ['error', defined.get('holiday-gift')]]) {
    const strip = new Strip();
    const { sheet, close, season } = strip.parts;
    assert.equal(close.hidden, true);
    assert.equal(season.hidden, true);
    assert.equal(sheet.hidden, false);
    sheet.listeners[event]();
    assert.equal(close.hidden, false);
    assert.equal(season.hidden, false);
  }
});

test('the strip runs out the old year on the visitor\'s own clock', () => {
  const context = { document: {}, HTMLElement: class {}, customElements: { define() {} } };
  runInNewContext(script('customElements.define(name'), context);
  const at = (...local) => context.seasonMoment(+new Date(...local));

  assert.equal(at(2026, 11, 28, 23, 59, 59).greeting, 'Happy Holidays');
  assert.equal(at(2026, 11, 28, 23, 59, 59).next, 1000);
  assert.equal(at(2026, 11, 29).greeting, 'Happy New Year');
  // A page left open wakes up for the last minute, then once a second.
  assert.equal(at(2026, 11, 31, 23, 0, 0).next, 59 * 60000);
  assert.equal(at(2026, 11, 31, 23, 59, 0).clock, '2026  1:00');
  assert.equal(at(2026, 11, 31, 23, 59, 58, 400).clock, '2026  0:02');
  assert.equal(at(2026, 11, 31, 23, 59, 58, 400).next, 600);
  assert.match(at(2027, 0, 1).news, /Happy New Year/);
  // A minute later the strip is itself again, with nothing left to wait for.
  const later = at(2027, 0, 1, 0, 1, 0);
  assert.deepEqual([later.news, later.clock, later.next], [undefined, undefined, undefined]);
});
