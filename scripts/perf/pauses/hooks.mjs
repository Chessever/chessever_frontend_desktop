// Worker side: every GL call over 1 ms, canvas resizes, bitmap hand-overs, and per-frame time split.
export const worker = (salt) => `(() => {
  const P = self.WebGL2RenderingContext?.prototype; if (!P || self.__pz) return;
  const log = self.__pz = []; const now = () => performance.timeOrigin + performance.now();
  let inGl = 0, calls = 0, first = 0, links = 0, tex = 0;
  const slow = (k, t, d, x) => { if (d > 1) log.push({ k, t, d, x }); };
  const salt = ${JSON.stringify(salt)};
  const srcs = new WeakMap(), parts = new WeakMap(), calls_ = new WeakMap(), ext = new Set();
  for (const n of Object.getOwnPropertyNames(P)) {
    const desc = Object.getOwnPropertyDescriptor(P, n); if (typeof desc.value !== 'function' || n === 'constructor') continue;
    const f = desc.value;
    P[n] = function (...a) {
      if (n === 'shaderSource') {
        srcs.set(a[0], a[1]);
        if (salt) { const i = a[1].lastIndexOf('}'); const frag = !a[1].includes('gl_Position');
          a[1] = a[1].slice(0, i) + (frag ? ' if (gl_FragCoord.x == -' + salt + ') discard; ' : ' if (gl_Position.x == -' + salt + ') gl_Position.y = 0.0; ') + a[1].slice(i); }
      }
      if (n === 'attachShader') { const l = parts.get(a[0]) ?? []; l.push(srcs.get(a[1])); parts.set(a[0], l); }
      if (/^(bindAttribLocation|programParameteri|transformFeedbackVaryings)$/.test(n)) { const l = calls_.get(a[0]) ?? []; l.push([n, ...a.slice(1)]); calls_.set(a[0], l); }
      if (n === 'getExtension') ext.add(a[0]);
      if (n === 'linkProgram' && !self.location.pathname.includes('/shader-prep/')) log.push({ k: 'recipe', t: now(), d: 0, src: parts.get(a[0]), calls: calls_.get(a[0]) ?? [], ext: [...ext], attrs: self.__attrs });
      const t = now(); if (!first) first = t; const r = f.apply(this, a); const d = now() - t; inGl += d; calls++;
      if (n === 'getShaderParameter' && a[1] === 0x8B81 && r === false) log.push({ k: 'COMPILE FAILED', t, d, x: this.getShaderInfoLog(a[0]) });
      if (n === 'getProgramParameter' && a[1] === 0x8B82) { links++; log.push({ k: 'link', t, d, x: (parts.get(a[0]) ?? []).map((s) => s?.length) }); }
      else if (/^tex|Mipmap/.test(n)) { tex++; slow(n, t, d, a.length > 6 ? [a[3], a[4], a[5]] : null); }
      else slow(n, t, d, null);
      return r;
    };
  }
  const O = self.OffscreenCanvas?.prototype;
  if (O) {
    const gc = O.getContext; O.getContext = function (k, at) { self.__attrs = [k, at ? { ...at } : null]; return gc.call(this, k, at); };
    const f = O.transferToImageBitmap; O.transferToImageBitmap = function () { const t = now(); const r = f.call(this); const d = now() - t;
      log.push({ k: 'frame', t: first || t, d: t + d - (first || t), x: { gl: Math.round(inGl * 10) / 10, calls, links, tex, hand: Math.round(d * 10) / 10, w: this.width, h: this.height } }); inGl = calls = first = links = tex = 0; return r; };
    for (const n of ['width', 'height']) { const d = Object.getOwnPropertyDescriptor(O, n); Object.defineProperty(O, n, { ...d, set(v) { if (v !== this[n]) log.push({ k: 'resize', t: now(), d: 0, x: [n, this[n], v] }); d.set.call(this, v); } }); }
  }
  if (self.createImageBitmap) { const f = self.createImageBitmap; self.createImageBitmap = function (...a) { log.push({ k: 'createImageBitmap', t: now(), d: 0 }); return f.apply(self, a); }; }
})();`;
// Page side: a worker that only watches the clock. A gap there means the Mac did not run us.
export const beat = `(() => { if (window.__beat) return; const src = 'let g=[],l=performance.now();setInterval(()=>{const n=performance.now();if(n-l>16)g.push([performance.timeOrigin+l,n-l]);l=n;},4);onmessage=()=>{postMessage(g);g=[]}';
  const w = new Worker(URL.createObjectURL(new Blob([src], { type: 'text/javascript' }))); window.__beat = () => new Promise((ok) => { w.onmessage = (e) => ok(JSON.stringify(e.data)); w.postMessage(0); }); })()`;
