// Runtime of the optional single-file export. It runs the normal page
// templates and client in one tab, with a fragment for the current route.
import { study } from './article.mjs';
import { home } from './shell.mjs';
import { assets, host, refPath } from '../src/format.mjs';

function decode(value) {
  if (Uint8Array.fromBase64) return Uint8Array.fromBase64(value);
  const raw = atob(value);
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes;
}
async function readBook() {
  const data = document.getElementById('offline-data');
  const bytes = decode(data.textContent);
  data.remove();
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  return new Response(stream).json();
}
function localRoutes() {
  const route = window.location.hash.slice(1);
  const path = /^\/openings(?:$|[/?#])/.test(route) ? route : '/openings';
  const url = new URL(path, host);
  url.assign = (path) => {
    window.location.hash = path;
  };
  const historyFacade = {
    get state() {
      return window.history.state;
    },
    back() {
      window.history.back();
    },
    pushState(state, _, value) {
      const next = new URL(value, url);
      window.history.pushState(state, '', '#' + next.pathname + next.search + next.hash);
      url.href = next.href;
    },
    replaceState(state, _, value) {
      const next = new URL(value, url);
      const target = next.pathname + next.search + next.hash;
      window.history.replaceState(state, '', '#' + target);
      url.href = next.href;
    },
  };
  // Keep the current study alive when following a game to its exercise,
  // or using Back to return to it. Another article needs new controllers.
  window.addEventListener('hashchange', (event) => {
    const target = window.location.hash.slice(1);
    if (target.startsWith('/openings/')) {
      const next = new URL(target, host);
      if (
        next.pathname === url.pathname &&
        next.search === url.search &&
        document.getElementById('board')
      ) {
        url.href = next.href;
        return;
      }
    }
    event.stopImmediatePropagation();
    window.location.reload();
  });
  const selector =
    'a[href^="/openings"],a[href^="#trap="],a[data-tab],a[data-jump],a[data-citation]';
  function localLink(a) {
    const dest = a.getAttribute('href');
    if (dest.startsWith('/openings')) a.setAttribute('href', '#' + dest);
    else if (dest.startsWith('#') && !dest.startsWith('#/openings'))
      a.setAttribute('href', '#' + url.pathname + url.search + dest);
  }
  const localize = (node) => {
    if (node.nodeType !== 1) return;
    if (node.matches(selector)) localLink(node);
    for (const a of node.querySelectorAll(selector)) localLink(a);
  };
  const watcher = new MutationObserver((list) => {
    for (const item of list) for (const node of item.addedNodes) localize(node);
  });
  return {
    url,
    history: historyFacade,
    observe() {
      localize(document.body);
      watcher.observe(document.body, { childList: true, subtree: true });
    },
  };
}
async function start() {
  const source = await readBook();
  const { items, codes, snapshots, positions, relationsByParent, files, sprite, style } =
    source;
  const entries = Object.fromEntries(items.map((node) => [node.id, node]));
  const under = Object.fromEntries(
    Object.entries(relationsByParent).map(([id, children]) => [
      id,
      children.map((k) => entries[k]),
    ]),
  );
  const book = { ...source, entries, under };
  const resources = {
    'saved-games.json': source.savedGames,
    'catalog.json': { items, codes },
    'positions.json': positions,
    'game-notes.json': source.gameNotes,
    'sample.json': snapshots,
  };
  const blobs = new Map();
  function asset(file) {
    if (!files[file]) throw Error('Missing local file ' + file);
    if (!blobs.has(file)) {
      const [type, data] = files[file];
      if (file.endsWith('.js')) {
        // On file:// a WebKit worker cannot fetch a second blob created by
        // the document. Supply the WASM response inside the worker instead.
        // Only the engine script sees this loader. Its UCI channel is unchanged.
        const [, wasm] = files[file.replace(/\.js$/, '.wasm')];
        const parts = [
          '(function(fetch){\n',
          decode(data),
          '\n})(async function(path){\n' +
            'if(path!=="stockfish.wasm")throw Error("Unknown offline engine asset");\n' +
            'const bytes=(' +
            decode.toString() +
            ')("' +
            wasm +
            '");\n' +
            'return new Response(bytes,{headers:{"Content-Type":"application/wasm"}});\n' +
            '});',
        ];
        blobs.set(file, URL.createObjectURL(new Blob(parts, { type })) + '#stockfish.wasm');
      } else {
        blobs.set(file, URL.createObjectURL(new Blob([decode(data)], { type })));
      }
    }
    return blobs.get(file);
  }
  const routes = localRoutes();
  window.localBook = {
    ...routes,
    asset,
    json(path) {
      const name = path.slice(assets.length);
      if (!Object.hasOwn(resources, name)) throw Error('Available in the online explorer');
      return resources[name];
    },
  };
  const currentSlug = () => routes.url.pathname.slice('/openings/'.length).replace(/\/$/, '');
  let slug = currentSlug();
  // An alias is a redirect, not another page in the browser's history.
  // Resolve it before rendering so Back cannot loop through the same alias
  // and the local file needs to unpack the book only once.
  if (Object.hasOwn(entries, slug) && !Object.hasOwn(book.guides, slug)) {
    const target = new URL(refPath(entries[slug]), host);
    target.search = routes.url.search;
    routes.history.replaceState(routes.history.state, '', target);
    slug = currentSlug();
  }
  const options = { css: 'book.css', js: 'book.js' };
  const render = () => {
    if (!slug) return home(book, options);
    if (slug === 'credits') return source.credits;
    if (slug === 'explore') return study(book, options);
    if (Object.hasOwn(codes, slug.toUpperCase()))
      return study(book, options, { code: slug.toUpperCase() });
    if (Object.hasOwn(book.guides, slug)) return study(book, options, { id: slug });
    return source.missing;
  };
  const html = render();
  const title = new DOMParser().parseFromString(
    html.match(/<title>.*?<\/title>/s)[0],
    'text/html',
  ).title;
  document.title = title + ' · Offline';
  const css = document.createElement('style');
  css.textContent =
    style.replace(/\/opening-assets\/([a-z0-9./_-]+)/gi, (_, file) => asset(file)) +
    '.offline-label{color:var(--muted);font-size:12px}[data-filters]{display:none!important}';
  document.head.appendChild(css);
  document.getElementById('preload').remove();
  const holder = document.createElement('div');
  holder.style.display = 'none';
  holder.innerHTML = sprite.replaceAll('id="', 'id="local-icon-');
  const match = html.match(/<body data-view="([^"]+)">([\s\S]*?)<\/body>/);
  document.body.dataset.view = match[1];
  document.body.innerHTML = match[2].replace(
    /(src|href)="\/opening-assets\/([^"]+)"/g,
    (_, attr, file) => {
      if (file.startsWith('icons.svg#')) return 'href="#local-icon-' + file.split('#')[1] + '"';
      return attr + '="' + asset(file) + '"';
    },
  );
  document.body.prepend(holder);
  document
    .querySelector('.site-footer')
    ?.insertAdjacentHTML('afterbegin', '<span class="offline-label">Offline edition</span>');
  routes.observe();
  document.querySelector('.skip').addEventListener('click', (e) => {
    e.preventDefault();
    const main = document.querySelector('main');
    main.tabIndex = -1;
    main.focus();
    main.scrollIntoView();
  });
  await import('../src/app.mjs');
  if (routes.url.hash === '#directory') document.getElementById('directory')?.scrollIntoView();
}
start().catch((error) => {
  console.error('Could not open the local library.', error);
  const tag = document.getElementById('message');
  if (tag)
    tag.textContent =
      'Open the downloaded HTML file in a current version of Chrome, Edge, Firefox or Safari. Some document previewers disable local scripts.';
});
