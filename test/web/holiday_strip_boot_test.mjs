import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const shell = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const script = (marker) => [...shell.matchAll(/<script(?: id="[^"]*")?>([\s\S]*?)<\/script>/g)]
  .find(([, body]) => body.includes(marker))[1];

function runHead(now, stored = {}) {
  const classes = new Set();
  const window = {};
  const clock = { now: () => now, UTC: Date.UTC };
  runInNewContext(script("window.__chesseverHolidayPhase = phase"), {
    window,
    Date: clock,
    localStorage: { getItem: (key) => stored[key] ?? null },
    document: { documentElement: { classList: { add: (name) => classes.add(name) } } },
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
