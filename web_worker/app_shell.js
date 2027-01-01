import photoCredits from '../assets/data/player-photo-credits.json' with { type: 'json' };

// Keep the order and breakpoints aligned with desktop_main_routes.dart,
// desktop_shell.dart and PhoneDock. Links resolve against the mount's <base>.
const routes = [
  ['search', 'Search', 'M20 20l-5-5 M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0'],
  ['home', 'Home', 'M3 10l9-8 9 8v11h-7v-7h-4v7H3Z'],
  ['library', 'Library', 'M12 6Q7 3 2 5v14q5-2 10 1 5-3 10-1V5Q17 3 12 6v14'],
  ['players', 'Prep', 'M13 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M2 20v-2q0-5 8-5 M20 15a4 4 0 1 1-8 0 4 4 0 1 1 8 0m-1 3 3 3'],
  ['analysis', 'Board', 'M3 3h18v18H3ZM9 3v18M15 3v18M3 9h18M3 15h18'],
  ['play', 'Play', 'M7 6h10q3 0 4 5l1 6q0 4-5-1H7q-5 5-5 1l1-6q1-5 4-5M6 11h4m-2-2v4m7-1h.3m2-2h.3'],
  ['events', 'Events', 'M3 5h18v16H3ZM7 3v4m10-4v4M3 10h18M7 14h2m3 0h2m-7 3h2'],
  ['rankings', 'Rankings', 'M15 7a3 3 0 1 1-6 0 3 3 0 1 1 6 0 M5 19q0-6 7-6t7 6ZM5 7a3 3 0 0 0 0 6M19 7a3 3 0 0 1 0 6'],
  ['head-to-head', 'Head to Head', 'M8 4 4 8l4 4M4 8h13M16 12l4 4-4 4M20 16H7'],
  ['news', 'News', 'M4 4h16v16H4ZM8 8h8m-8 4h8m-8 4h5'],
  ['watch', 'Watch', 'M2 4h20v14H2ZM9 8l6 3-6 3ZM8 21h8'],
  ['inbox', 'Inbox', 'M3 3h18v18H3ZM3 13h5q4 7 8 0h5'],
  ['settings', 'Settings', 'M3 6h5m4 0h9M3 12h11m4 0h3M3 18h5m4 0h9M9 4v4m7 2v4m-7 2v4'],
];

export function escape(value) {
  return String(value ?? '').replace(/[&<>"']/g, c => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[c]);
}

// A Supabase Storage image at the size a cover draws it (2x for sharp
// screens), through Storage's render endpoint: the same picture, a fraction
// of the bytes. Other hosts are left exactly as they are (lichess signs its
// thumbnail URLs, size included).
const STORAGE = 'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/';
export function sized(src, width, height = Math.round(width * 0.8)) {
  const url = typeof src === 'string' && src.startsWith(STORAGE) ? URL.parse(src) : null;
  // Vector and animated images keep their original form.
  if (!url || /\.(svg|gif)$/i.test(url.pathname)) return src;
  url.pathname = url.pathname.replace('/storage/v1/object/public/', '/storage/v1/render/image/public/');
  if (!url.pathname.startsWith('/storage/v1/render/image/public/')) return src;
  url.searchParams.set('width', String(width));
  url.searchParams.set('height', String(height));
  url.searchParams.set('resize', 'cover');
  return url.href;
}

export function cover(src, initials = '', alt = '') {
  const url = typeof src === 'string' && src ? URL.parse(src, 'https://chessever.com') : null;
  const safe = url?.protocol === 'https:' && !url.username && !url.password &&
    ['chessever.com', 'image.lichess.org', 'image.lichess1.org', 'oelbsuggrzyqwzmvidju.supabase.co',
      'images.chesscomfiles.com', 'i.ytimg.com', 'marketing.chess.com'].includes(url.hostname);
  if (!safe && !initials) return '';
  const image = safe ? `<img src="${escape(url.href)}" alt="${escape(alt)}" decoding="async"${alt ? '' : ' loading="lazy"'}>` : escape(initials);
  return `<span class="cover">${image}</span>`;
}

export function appShell(path, title, body) {
  const root = path.replace(/^\/app\//, '/').split('/')[1] || 'home';
  const active = new Map([
    ['player', 'rankings'], ['chess-players', 'rankings'], ['memorial', 'rankings'],
    ['games', 'analysis'], ['broadcast', 'events'], ['calendar', 'events'],
    ['books', 'library'], ['collections', 'library'], ['databases', 'library'], ['folders', 'library'],
  ]).get(root) ?? root;
  const destinations = { home: './', inbox: 'app/inbox', library: 'databases', settings: 'app/settings' };
  const nav = routes.map(([href, label, icon]) =>
    `<a href="${destinations[href] ?? href}" title="${label}" aria-label="${label}"${active === href ? ' aria-current="page"' : ''}>` +
    `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${icon}"/></svg><span>${label}</span></a>`).join('');
  return `<link rel="stylesheet" href="ssr.css"><main><aside><a class="brand" href="./" aria-label="ChessEver"><img src="icons/Icon-192.png" alt=""><span>ChessEver</span></a>` +
    `<nav aria-label="ChessEver">${nav}</nav></aside><div class="workspace">` +
    `<div class="tabbar"><span>${escape(title)}</span><a href="./" aria-label="Home">+</a></div>` +
    `<div class="pane">${body}</div></div></main>`;
}

function photoCaption(row) {
  if (!row) return '';
  const { credit, license, licenseUrl, source, cropped } = row;
  function link(href, label) {
    const url = URL.parse(href);
    return url?.protocol === 'https:' && !url.username && !url.password
      ? `<a href="${escape(url.href)}" rel="external">${escape(label)}</a>`
      : escape(label);
  }
  const text = credit.startsWith('Photo:') ? credit : 'Photo: ' + credit;
  const index = text.indexOf(license);
  const byline = index < 0 ? escape(text) + ' · ' + link(licenseUrl, license)
    : escape(text.slice(0, index)) + link(licenseUrl, license) + escape(text.slice(index + license.length));
  return `<p class="photo-credit">${byline}${cropped ? ' · Cropped' : ''} · ${link(source, 'Source')}</p>`;
}

export function profileHeader(person, canonical, active, links, { showPhoto = true } = {}) {
  const base = canonical.pathname.slice(1).replace(/\/(?:overview|about|games|events|news)\/?$/, '').replace(/\/$/, '');
  const id = base.split('/')[2];
  const fide = /^\d+$/.test(id);
  // Drawn as a 68 px circle: ask for 136 px, not the 300 px source.
  const memorial = base === 'player/eva-karakas/704660' || base === 'player/eva-karakas/704660-reused'
    ? '/images/memorial/players/eva-karakas.webp' : null;
  // Legends have their own pictures, with the credit in the same record.
  const legend = String(person.image?.url).startsWith('https://chessever.com/images/memorial/players/') ? person.image : null;
  const photo = !showPhoto ? null : memorial ? 'https://chessever.com' + memorial : legend ? legend.url : fide && !person.deathDate ? `https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/render/image/public/player-photos/fide/${id}.jpg?width=136&height=136&resize=cover&quality=80` : null;
  const initials = person.name.trim().split(/\s+/).slice(0, 2).map(word => word[0]).join('');
  const meta = [typeof person.nationality === 'string' && person.nationality,
    fide && `FIDE ${id}`, person.birthDate && `Born ${person.birthDate}`].filter(Boolean);
  const name = [person.honorificPrefix, person.name].filter(Boolean).join(' ');
  const props = Array.isArray(person.additionalProperty) ? person.additionalProperty : [];
  const ratings = ['Classical', 'Rapid', 'Blitz'].map(label => {
    const value = props.find(item => item?.name === label.toLowerCase() + 'Rating')?.value;
    return /^\d{1,4}$/.test(value) ? `<a href="${base}/games">${label}<b>${escape(value)}</b></a>` : '';
  }).join('');
  const tabs = ['About', 'Overview', 'Games', 'Events', 'News'].map(label => {
    const key = label.toLowerCase();
    const path = base + '/' + key;
    const available = links.has('/' + path) || key === active || key === 'overview' || (fide && ['games', 'events'].includes(key));
    links.delete('/' + path);
    return available ? `<a href="${path}"${key === active ? ' aria-current="page"' : ''}>${label}</a>` : '';
  }).join('');
  links.delete('/' + base);
  const credit = photo && (memorial || !legend ? photoCredits[memorial ?? id] : {
    credit: String(legend.creditText), license: String(legend.copyrightNotice), licenseUrl: legend.license, source: legend.acquireLicensePage,
  });
  const avatar = cover(photo, initials);
  const portrait = credit
    ? `<button type="button" class="photo-open" popovertarget="portrait-${id}" aria-label="Enlarge photo of ${escape(name)}">${avatar}</button>` +
      `<div popover class="photo-viewer" id="portrait-${id}">` +
      `<button type="button" popovertarget="portrait-${id}" popovertargetaction="hide" aria-label="Close photo">×</button>` +
      `<img loading="lazy" alt="${escape(name)}" src="${escape(photo.split('?')[0].replace('/render/image/', '/object/'))}">` +
      `<h2>${escape(name)}</h2>${photoCaption(credit)}</div>`
    : avatar;
  return `<header class="profile">${portrait}<div class="identity"><h1>${escape(name)}</h1>` +
    `<p>${meta.map(escape).join(' · ')}</p></div><div class="ratings">${ratings}</div></header>` +
    `<nav class="tabs" aria-label="Player sections">${tabs}</nav>`;
}

export async function boundedJson(response, limit) {
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let text = '';
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) return JSON.parse(text + decoder.decode());
      limit -= value.length;
      if (limit < 0) throw new Error('Public response exceeded size limit');
      text += decoder.decode(value, { stream: true });
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
}
