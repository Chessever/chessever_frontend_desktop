// The first screen of a public page on a phone.
//
// A phone downloads about 7 MB before the app can draw: 10-15 s on an
// ordinary connection, with only a spinner on the page. So its document
// carries the top of the page as plain HTML, laid out like the app's own
// screen, and the app replaces it when it has drawn (chessever-arrival-ready
// in web/index.html). Only public data, through broadcastRows.
//
// It draws what the app shows first and leaves the rest as grey blocks. When
// a read fails or is late, the page keeps the spinner it always had.
// Off switch: docs/agents/web.md.
import { escape, sized } from './app_shell.js';
import { board, broadcastRows } from './board_ssr.js';

const SITE = 'https://chessever.com';
const STORAGE = 'https://oelbsuggrzyqwzmvidju.supabase.co/storage/v1/';
const READ_MS = 4000;

const PLAYER = /^\/player\/([a-z\d][a-z\d-]{0,199})\/([1-9]\d{0,11})(?:\/(about|overview|games|events|news))?$/;
const SCORECARD = /^\/broadcast\/[\w~.-]+\/([\w-]{1,64})\/player\/([1-9]\d{0,11})$/;
const GAME = /^\/games\/([\w-]{8,64})$/;
const STORY = /^\/news\/(partners\/rookreview\/)?([1-9]\d{0,15})(?:\/[^/]+)?$/;

/** A phone, as the app's compact layout has it. Tablets say no "Mobile". */
export function isPhone(request) {
  return /\bMobi/i.test(request.headers.get('User-Agent') ?? '');
}

const list = value => Array.isArray(value) ? value : [];
const icon = (paths, size = 24, extra = '') =>
  `<svg viewBox="0 0 24 24" width="${size}" height="${size}" aria-hidden="true"${extra}>${paths}</svg>`;
const BACK = icon('<path d="M15 5l-7 7 7 7"/>');
const HEART = icon('<path d="M12 20.5C5 15.5 3 12 3 8.7A4.7 4.7 0 0 1 12 6.6a4.7 4.7 0 0 1 9 2.1c0 3.3-2 6.8-9 11.8Z"/>');
const MORE = icon('<path d="M12 5h.01M12 12h.01M12 19h.01" stroke-width="3.4"/>');
const SEARCH = icon('<path d="M20 20l-4.5-4.5M17 10.5a6.5 6.5 0 1 1-13 0 6.5 6.5 0 0 1 13 0"/>');
const MENU = '<path d="M4 6.5h16M4 12h16M4 17.5h16"/>';
// The dock's drawings: assets/svgs/*_nav.svg and the house and menu icons.
const DOCK = [
  ['./', 'Home', icon('<path d="M3 10a2 2 0 0 1 .7-1.5l7-6a2 2 0 0 1 2.6 0l7 6A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/><path d="M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8"/>', 32)],
  ['events', 'Events', icon('<path d="M6.6 2.8h10.8V8a5.4 5.4 0 0 1-10.8 0ZM6.6 4.8H5a1.8 1.8 0 0 0-1.8 1.8c0 1.95 1.45 3.5 3.55 3.75M17.4 4.8H19a1.8 1.8 0 0 1 1.8 1.8c0 1.95-1.45 3.5-3.55 3.75M12 13.4v3.2c0 1.2-1.1 1.6-2.1 2-1.2.45-1.9 1.4-1.9 2.6h8c0-1.2-.7-2.15-1.9-2.6-1-.4-2.1-.8-2.1-2"/>', 28)],
  ['', 'Botvinnik', icon('<path d="M6.4 7.4l-1-4L9 5.3l3-2.9 3 2.9 3.6-1.9-1 4Z" stroke-width="1.6"/><path d="M6.2 9.6h11.6a3 3 0 0 1 3 3v4.2a3 3 0 0 1-3 3H9.6L6 22.4v-2.6a3 3 0 0 1-2.8-3v-4.2a3 3 0 0 1 3-3Z"/><path d="M9.3 14.4h.01M14.7 14.4h.01" stroke-width="3.1"/>', 28)],
  ['app/settings', 'Menu', icon(MENU, 30)],
];

function dock(active) {
  return '<nav class="dock" aria-label="ChessEver">' + DOCK.map(([href, label, drawing]) =>
    // Botvinnik lives in the app alone.
    href ? `<a href="${href}" aria-label="${label}"${label === active ? ' aria-current="page"' : ''}>${drawing}</a>` : `<span>${drawing}</span>`).join('') + '</nav>';
}

// Same names, order and shades as ChessColors (lib/theme/app_theme.dart).
const STYLE = `<style>
#public-page-preview .phone{--accent:#0fb4e5;--line:#2c2c2e;--panel:#1a1a1c;--soft:#252527;--muted:#b0b0b6;--ink:#fff;
min-height:100%;padding:0 12px 96px;box-sizing:border-box;color:var(--ink);font:400 13px/1.4 Inter,Roboto,system-ui,-apple-system,sans-serif;overflow-wrap:anywhere}
html[data-theme="light"] #public-page-preview .phone{--accent:#006987;--line:#e4e4e7;--panel:#fff;--soft:#ebebef;--muted:#52525b;--ink:#18181b}
.phone *{box-sizing:border-box;margin:0;min-width:0}.phone a{color:inherit;text-decoration:none}
.phone svg{fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round;flex:none}
.phone .bar{display:flex;align-items:center;gap:10px;height:46px}.phone .bar>:last-child:not(:only-child){margin-left:auto}
.phone .bar .pair{display:flex;gap:22px}
.phone h1{font-size:18.5px;font-weight:700;line-height:1.25;letter-spacing:-.2px}.phone h2{font-size:16px;font-weight:600;margin:22px 0 14px 4px}
.phone i{font-style:normal;color:var(--accent);font-weight:600}.phone .flag{font-size:18px;line-height:1}
.phone .one{display:block;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}.phone .two{display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2;overflow:hidden}
.phone .meta{display:flex;gap:14px;align-items:center;height:32px;padding-left:36px;color:var(--muted)}
.phone .cards{display:grid;grid-template-columns:66px 1fr 1fr 1fr;gap:6px;margin:6px 0 8px}.phone .cards>*{height:66px;border-radius:10px;overflow:hidden}
.phone .cards a{display:grid;place-content:center;text-align:center;border:1px solid var(--line);background:var(--panel);color:var(--muted);font-size:11.5px;font-weight:500}
.phone .cards.slim{grid-template-columns:1fr 1fr 1fr}.phone .cards.slim>*{height:46px}.phone .cards.slim b{font-size:17px}
.phone .cards b{display:block;color:var(--ink);font-size:20px;line-height:1.3}
.phone .face{position:relative;display:grid;place-items:center;background:linear-gradient(#0fb4e5,#08647f);color:#fff;font-weight:700;font-size:19px}
.phone .face img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
.phone .tabs{display:flex;justify-content:space-between;margin:0 -12px 10px;border-top:1px solid var(--line);color:var(--muted);font-weight:500}
.phone .tabs a{flex:1 1 auto;text-align:center;padding:13px 4px 12px}.phone .tabs [aria-current]{color:var(--accent);font-weight:600;box-shadow:inset 0 -2px var(--accent)}
.phone .wait{height:82px;border-radius:10px;background:var(--panel);margin-bottom:9px}.phone .wait.low{height:38px}
@media (prefers-reduced-motion:no-preference){.phone .wait{animation:phone-wait 1.1s ease-in-out infinite alternate}}@keyframes phone-wait{from{opacity:1}to{opacity:.45}}
.phone .title{display:inline-flex;align-items:center;max-width:270px;min-height:26px;padding:3px 10px;margin:0 auto;border:1px solid var(--line);border-radius:14px;background:var(--soft);font-size:14px;font-weight:600;line-height:1.25;text-align:center}
.phone .title.live::before{content:"";flex:none;width:8px;height:8px;border-radius:50%;background:var(--accent);margin-right:8px}
.phone .switch{display:flex;margin:8px 18px 8px;border-radius:10px;background:#0f0f10;color:var(--muted);font-size:14px;font-weight:500}html[data-theme="light"] .phone .switch{background:var(--soft)}
.phone .switch a{flex:1;text-align:center;padding:9px 6px}.phone .switch [aria-current]{background:var(--line);border-radius:9px;color:var(--ink);font-weight:600}
.phone .periods{display:flex;text-align:center;font-size:19.5px;font-weight:500;padding-top:13px}.phone .periods a{flex:1;padding-bottom:9px}
.phone .periods [aria-current]{font-weight:700;background:linear-gradient(var(--accent),var(--accent)) center bottom/64px 3px no-repeat}
.phone .events a{display:flex;align-items:center;gap:10px;min-height:75px;margin:0 4px 10px;padding:5px;border:1px solid var(--line);border-radius:12px;background:var(--panel);color:var(--muted);font-size:12.5px}
.phone .events a>:last-child{flex:1}.phone .events .shot{flex:none;width:128px;height:64px;border-radius:6px;background:var(--soft) center/cover;overflow:hidden}.phone .events img{display:block;width:128px;height:64px;object-fit:cover}
.phone .events strong{color:var(--ink);font-size:15px;line-height:17px;font-weight:600;letter-spacing:-.1px}.phone .events i{font-size:11.5px}
.phone .table{border:1px solid var(--line);border-radius:10px;background:var(--panel);margin-top:10px}
.phone .table .row{display:grid;grid-template-columns:26px 30px 1fr auto;align-items:center;min-height:54px;padding:6px 10px;color:var(--muted);font-size:11.5px}.phone .table .row+.row{border-top:1px solid var(--line)}
.phone .table strong{display:block;color:var(--ink);font-size:14.5px;font-weight:600}.phone .table b{color:var(--accent);font-size:16.5px;letter-spacing:.6px}
.phone .table .head{display:grid;grid-template-columns:32px 1fr auto;border:0;padding:8px 10px;color:var(--muted);font-size:11px;font-weight:600}.phone .table .head+.row{border-top:1px solid var(--line)}
.phone .chips{display:flex;gap:6px;margin-bottom:6px}.phone .chips a{flex:1;text-align:center;padding:11px 4px;border:1px solid var(--line);border-radius:9px;background:var(--panel);color:var(--muted);font-weight:600}
.phone .chips [aria-current]{color:var(--accent);border-color:color-mix(in srgb,var(--accent) 60%,transparent);background:color-mix(in srgb,var(--accent) 14%,var(--panel))}
.phone .story{display:block;border-radius:12px;background:var(--panel);overflow:hidden;color:var(--muted);font-size:14px;margin-bottom:18px}.phone .story div{padding:14px}
.phone .story strong{display:block;color:var(--ink);font-size:19px;line-height:1.25;margin:6px 0 10px}.phone .stories a{display:grid;grid-template-columns:108px 1fr;gap:12px;align-items:center;margin-bottom:16px;color:var(--muted);font-size:12px}
.phone .stories strong{color:var(--ink);font-size:14.5px;font-weight:600;line-height:1.3}.phone img.cover{display:block;width:100%;object-fit:cover;background:var(--panel);border-radius:10px}
.phone article{padding:0 4px}.phone article h1{font-size:27px;line-height:1.16;letter-spacing:-.6px;margin:14px 0 16px}.phone article p{font-size:16.5px;line-height:1.58;margin-bottom:18px}.phone article .lead{color:var(--muted)}
.phone .by{display:flex;gap:12px;align-items:center;margin-top:26px;font-size:13px;color:var(--muted)}.phone .by::before{content:"";width:20px;height:2px;background:var(--accent)}
.phone .seat{display:flex;align-items:center;gap:7px;height:43px;font-size:13.5px;color:var(--muted)}.phone .seat strong{color:var(--ink);font-weight:600}.phone .seat>:first-child{width:12px;font-size:16px;text-align:center;font-weight:500}
.phone .chessboard{display:grid;grid-template-columns:repeat(8,1fr);aspect-ratio:1;width:calc(100% - 28px);margin-left:14px;background:conic-gradient(#858585 25%,#ababab 0 50%,#858585 0 75%,#ababab 0) 0 0/25% 25%}
.phone .chessboard i{background:center/contain no-repeat}
.phone .tiles{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:14px 4px}.phone .tiles a{height:106px;border-radius:14px;border:1px solid var(--line);background:linear-gradient(transparent,#0f0f10);padding:48px 16px 0;font-size:12.5px;color:var(--ink)}
html[data-theme="light"] .phone .tiles a{background:var(--panel)}.phone .tiles strong{display:block;font-size:16px;font-weight:600}
.phone .turn{width:22px;height:22px;margin:52px auto;border:2px solid var(--line);border-top-color:var(--accent);border-radius:50%;animation:boot-spin .75s linear infinite}
.phone .dock{position:fixed;inset:auto 16px max(12px,env(safe-area-inset-bottom));height:56px;max-width:380px;margin:auto;display:flex;padding:0 10px;border:1px solid #ffffff30;border-radius:28px;background:#28282cf2;box-shadow:0 4px 12px #0005;color:#b0b0b6}
html[data-theme="light"] .phone .dock{background:#fffffff5;border-color:var(--line);color:var(--muted)}.phone .dock>*{flex:1;display:grid;place-items:center}.phone .dock [aria-current]{color:var(--ink)}
</style>`;

function page(body, active) {
  return `${STYLE}<main class="phone">${body}${dock(active)}</main>`;
}

const waits = (count, low) => `<div class="wait${low ? ' low' : ''}"></div>`.repeat(count);

// FIDE's code -> the flag's two letters, where they are not the code's first two.
const ISO = Object.fromEntries(('AHOCW ALGDZ ANDAD ANGAO ANTAG ARMAM ARUAW AUTAT BAHBS BANBD BARBB BDIBI BENBJ BERBM BHUBT BIHBA ' +
  'BIZBZ BLRBY BOTBW BRNBH BRUBN BULBG BURBF CAFCF CAMKH CAYKY CHATD CHICL CHNCN CODCD COMKM CPVCV CROHR CURCW DENDK ESASV ESTEE FAIFO ' +
  'GCIGG GEQGQ GERDE GRLGL GRNGD GUAGT GUIGN GUYGY HAIHT HONHN INAID IOMIM IRLIE IRQIQ ISRIL ISVVI IVBVG JAMJM JCIJE KAZKZ KORKR ' +
  'KOSXK KSASA KUWKW LATLV LBALY LBRLR LESLS MACMO MADMG MASMY MAWMW MDVMV MEXMX MGLMN MLTMT MNCMC MNEME MOZMZ MRIMU MTNMR ' +
  'MYAMM NCANI NCLNC NEDNL NEPNP NIGNE PAKPK PARPY PLEPS PLWPW PNGPG POLPL PORPT PURPR RSAZA SENSN SEYSC SKNKN SLOSI SOLSB SRBRS ' +
  'SRILK SUDSD SUICH SURSR SVKSK SWESE SWZSZ TANTZ TGATO TKMTM TOGTG TPETW TUNTN TURTR UAEAE UKRUA URUUY VANVU VIEVN VINVC ' +
  'ZAMZM ZIMZW FIJFJ GAMGM GBSGW MONMC').split(' ').map(pair => [pair.slice(0, 3), pair.slice(3)]));
const HOME_NATIONS = { ENG: 'gbeng', SCO: 'gbsct', WLS: 'gbwls' };

/** A federation's flag as the phone's own emoji; nothing for FIDE's. */
export function flag(code) {
  if (!/^[A-Z]{3}$/.test(code) || ['FID', 'FIDE', 'NON'].includes(code)) return '';
  const nation = HOME_NATIONS[code];
  const drawing = nation
    ? '\u{1F3F4}' + [...nation].map(c => String.fromCodePoint(0xe0000 + c.charCodeAt(0))).join('') + '\u{E007F}'
    : [...(ISO[code] ?? code.slice(0, 2))].map(c => String.fromCodePoint(0x1f1a5 + c.charCodeAt(0))).join('');
  return `<span class="flag" title="${code}">${drawing}</span>`;
}

const SURNAME_FIRST = new Set(['CHN', 'HKG', 'MAC', 'TPE', 'KOR', 'VIE']);

/** "Carlsen, Magnus" -> "Magnus Carlsen", "Wei, Yi" -> "Wei Yi" (share_poster.dart). */
export function readable(name, fed) {
  const [last, first, ...rest] = String(name ?? '').split(',').map(part => part.trim());
  if (!first || rest.length) return String(name ?? '').trim();
  return SURNAME_FIRST.has(fed) ? `${last} ${first}` : `${first} ${last}`;
}

const titleOf = row => /^[A-Z]{2,3}$/.test(row.title || row.w_title || '') ? `<i>${row.title || row.w_title}</i>` : '';
const rating = value => Number.isInteger(value) && value > 0 ? value : null;

function face(row) {
  const initials = readable(row.name, row.country).split(/\s+/).filter(Boolean).slice(0, 2).map(word => word[0]).join('');
  return `<div class="face">${escape(initials)}<img alt="" width="66" height="66" fetchpriority="high" src="${STORAGE}render/image/public/` +
    `player-photos/fide/${row.fideid}.jpg?width=136&amp;height=136&amp;resize=cover&amp;quality=80"></div>`;
}

const PLAYER_TABS = ['about', 'overview', 'games', 'events', 'news'];
const capital = word => word[0].toUpperCase() + word.slice(1);

function playerScreen(row, base, view) {
  const ratings = [['Classical', row.rating], ['Rapid', row.rapid_rating], ['Blitz', row.blitz_rating]];
  return page(`<div class="bar"><a href="rankings" aria-label="Back">${BACK}</a>${flag(row.country)}` +
    `<h1 class="one">${titleOf(row)} ${escape(readable(row.name, row.country))}</h1><span class="pair">${HEART}</span></div>` +
    `<div class="meta"><span>FIDE ID ${row.fideid}</span>${row.birthday ? `<span>Born ${escape(row.birthday)}</span>` : ''}</div>` +
    `<div class="cards">${face(row)}${ratings.map(([label, value]) => `<a href="${base}/games">${label}<b>${rating(value) ?? '–'}</b></a>`).join('')}</div>` +
    `<nav class="tabs" aria-label="Player sections">${PLAYER_TABS.map(tab =>
      `<a href="${base}/${tab}"${tab === view ? ' aria-current="page"' : ''}>${capital(tab)}</a>`).join('')}</nav>` +
    (view === 'games' ? waits(1, true) : '') + waits(6));
}

// A player's page inside an event. Its name breaks before the section.
// The name part of a player's address: playerAddressSlug
// (lib/desktop/state/prepare_location.dart).
function playerSlug(name) {
  const [last, ...given] = String(name).split(',');
  return `${given.join(',')} ${last}`.toLowerCase().replace(/[^a-z\d]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 120) || 'player';
}

function scorecardScreen(row, tour) {
  const [name, ...section] = String(tour?.name ?? '').split('|').map(part => part.trim()).filter(Boolean);
  return page(`<div class="bar"><a href="events" aria-label="Back">${BACK}</a>${flag(row.country)}` +
    `<h1 class="one">${titleOf(row)} ${escape(readable(row.name, row.country))}</h1>${HEART}</div>` +
    (name ? `<p style="text-align:center;color:var(--muted);font-weight:500;margin:4px 40px 12px">${escape(name)}${section.length ? '<br>' + section.map(escape).join(' | ') : ''}</p>` : '') +
    `<div class="cards slim">${[row.rating, row.rapid_rating, row.blitz_rating].map(value => `<a href="player/${playerSlug(row.name)}/${row.fideid}"><b>${rating(value) ?? '–'}</b></a>`).join('')}</div>` +
    `${waits(1)}${waits(2, true)}<h2>Tournament games</h2>${waits(6, true)}`, 'Events');
}

const day = value => {
  const date = new Date(value ?? NaN);
  return Number.isNaN(+date) ? null : date;
};
const format = (date, options) => date.toLocaleDateString('en-US', { timeZone: 'UTC', ...options });

/** "Dec 26–30", "Nov 28–Dec 5", "Dec 28, 2026–Jan 5, 2027": eventDatesLabel (lib/utils/event_dates.dart). */
export function days(start, end, now = new Date()) {
  const from = day(start) ?? day(end);
  if (!from) return '';
  const to = day(end) ?? from;
  const [a, b] = [from.getUTCFullYear(), to.getUTCFullYear()];
  const thisYear = a === b && a === now.getUTCFullYear();
  const short = date => format(date, { month: 'short', day: 'numeric' });
  const full = date => short(date) + (thisYear ? '' : ', ' + date.getUTCFullYear());
  if (a !== b) return `${full(from)}–${full(to)}`;
  if (short(from) === short(to)) return full(to);
  return `${short(from)}–${from.getUTCMonth() === to.getUTCMonth() ? to.getUTCDate() + (thisYear ? '' : ', ' + b) : full(to)}`;
}

// Lichess pictures under the address the app asks for (relayed() in
// web/index.html), so that it finds them in the browser's cache.
function picture(src, width, height) {
  const url = typeof src === 'string' ? URL.parse(src) : null;
  if (url?.protocol !== 'https:') return '';
  if (/^image\.lichess1?\.org$/.test(url.hostname)) {
    url.hostname = 'image.lichess.org';
    return '_img?u=' + encodeURIComponent(url.href);
  }
  // Sharp enough for the seconds it stands there, at a third of the bytes.
  const small = new URL(sized(url.href, Math.round(width * 1.6), Math.round(height * 1.6)));
  if (small.pathname.includes('/render/image/')) small.searchParams.set('quality', '60');
  return escape(small.href);
}

function directoryScreen(data, endpoint) {
  const status = endpoint.searchParams.get('status');
  const full = endpoint.searchParams.get('filter') === 'fide';
  let shown = 0;
  // Pinned events lead in a group of their own, the newest pin first, as in
  // the app's Current and Upcoming.
  const pinned = status === 'past' ? [] : list(data.groups).flatMap(group => list(group.cards)).filter(card => card.pinnedAt)
    .sort((a, b) => Date.parse(b.pinnedAt) - Date.parse(a.pinnedAt));
  const others = list(data.groups).map(group => ({ ...group, cards: list(group.cards).filter(card => !pinned.includes(card)) }));
  const groups = [{ title: 'Pinned', cards: pinned }, ...others].map(group => {
    // The first screen and a little more: the app brings the whole list.
    const cards = group.cards.slice(0, Math.max(0, 9 - shown));
    if (!cards.length) return '';
    const html = cards.map(card => {
      const image = picture(card.image, 128, 64);
      const priority = shown++ < 4 ? 'high' : 'low';
      const where = [days(card.start, card.end), card.location].filter(Boolean).map(escape).join(' · ');
      return `<a href="events/${encodeURIComponent(card.slug)}"><span class="shot">${image
        ? `<img alt="" width="128" height="64" src="${image}" fetchpriority="${priority}">` : ''}</span>` +
        `<span><strong class="two">${escape(card.title)}</strong><span class="one">${where}</span>` +
        (card.state === 'live' ? '<i>• Live</i>' : card.round ? `<i>${escape(card.round)}</i>` : '') + '</span></a>';
    }).join('');
    return `<h2>${escape(group.title)}</h2><div class="events">${html}</div>`;
  }).join('');
  if (!groups) return '';
  const filter = full ? 'filter=fide&amp;' : '';
  return page(`<nav class="periods" aria-label="Event periods">${['past', 'current', 'upcoming'].map(period =>
    `<a href="events?${filter}status=${period}"${period === status ? ' aria-current="page"' : ''}>${capital(period)}</a>`).join('')}</nav>` +
    `<div class="bar" style="padding-left:9px;font-size:15.5px;font-weight:600"><h1 style="font-size:inherit;font-weight:inherit">${full ? 'All' : 'Major'} Events</h1></div>` +
    groups.replace('<h2>', '<h2 style="margin-top:8px">'), 'Events');
}

const EVENT_TABS = [['about', 'About'], ['games', 'Games'], ['standings', 'Standings'], ['bracket', 'Bracket'],
  ['players', 'Players'], ['results', 'Results'], ['schedule', 'Schedule'], ['news', 'News']];

function eventScreen(data, event) {
  const { card } = data;
  if (!card?.title) return '';
  const open = new Set([...list(data.sections), ...list(data.coverage)]);
  const view = event.view ?? data.initialSection ?? 'about';
  // Three at a time around the open one, as the app's own row of tabs.
  const tabs = EVENT_TABS.filter(([key]) => key === view || (open.has(key) && key !== 'results'));
  const at = tabs.findIndex(([key]) => key === view);
  const first = Math.min(Math.max(0, at - 1), Math.max(0, tabs.length - 3));
  const base = 'events/' + encodeURIComponent(card.slug);
  return page(`<div class="bar"><a href="events" aria-label="Back">${BACK}</a>` +
    `<h1 class="title${card.state === 'live' ? ' live' : ''}"><span class="two">${escape(card.title)}</span></h1>${MORE.replace('<svg ', '<svg style="margin:0" ')}</div>` +
    `<nav class="switch" aria-label="Event sections">${tabs.slice(first, first + 3).map(([key, label]) =>
      `<a href="${base}${key === 'about' ? '' : '/' + key}"${key === view ? ' aria-current="page"' : ''}>${label}</a>`).join('')}</nav>` +
    `<p style="text-align:center;color:var(--muted);margin:14px 0">${[days(card.start, card.end), card.location].filter(Boolean).map(escape).join(' · ')}</p>` +
    waits(7), 'Events');
}

// A missing `path` can mean a withdrawn profile (rankings_ssr.js): no link.
function rankRow(row, index, fed, facts, value) {
  const inside = `<span>${index + 1}</span>${flag(fed) || '<span></span>'}<span><strong class="one">${titleOf(row)} ` +
    `${escape(readable(row.name, fed))}</strong>${facts}</span><b>${rating(value) ?? ''}</b>`;
  return row.path ? `<a class="row" href="${escape(row.path.slice(1))}">${inside}</a>` : `<div class="row">${inside}</div>`;
}

function rankingsScreen(players) {
  const table = players.map((row, index) => rankRow(row, index, row.country, '', row.rating)).join('');
  return page(`<div class="bar"><a href="./" aria-label="Back">${BACK}</a><h1>Rankings</h1><span></span></div>${waits(1, true)}` +
    `<h2>Player rankings</h2><div class="table"><a class="row" href="chess-players/classical-rating-leaders" style="grid-template-columns:1fr auto"><strong>Classical</strong><i>Full list</i></a>${table}</div>${waits(2)}`);
}

/** A country's ranking, from the rows its document already streams. */
export function countryScreen(country, players, description) {
  const lists = [['classical', 'rating', 'peak_rating'], ['rapid', 'rapid_rating', 'rapid_peak_rating'], ['blitz', 'blitz_rating', 'blitz_peak_rating']];
  const [list, current, best] = lists.find(([key]) => key === country.list) ?? lists[0];
  const base = country.source.pathname.slice(1);
  const chip = (label, href, on) => `<a href="${href}"${on ? ' aria-current="page"' : ''}>${label}</a>`;
  const scope = country.all ? '&amp;scope=all' : '';
  const rows = players.slice(0, 30).map((row, index) => {
    const peak = day(row[best + '_period']);
    const facts = [row.birthday && `Born ${escape(row.birthday)}`, rating(row[best]) && `Peak ${row[best]}`,
      rating(row[best]) && peak && format(peak, { month: 'short', year: 'numeric' })].filter(Boolean).join(' · ');
    return rankRow(row, index, country.code, facts, row[current]);
  }).join('');
  return page(`<div class="bar"><a href="rankings" aria-label="Back">${BACK}</a><span style="margin:0 0 0 14px"><i>Rankings</i> &nbsp;›&nbsp; <i>Countries</i></span></div>` +
    `<div style="padding:0 4px"><h1 style="font-size:23px;margin:8px 0 16px">${flag(country.code).replace('class="flag"', 'class="flag" style="font-size:32px;vertical-align:-3px;margin-right:9px"')}${escape(country.name)}</h1>` +
    `<p style="color:var(--muted);font-size:13.5px;line-height:19px;margin-bottom:6px">${escape(description)}</p>` +
    `<nav class="tabs" aria-label="Country sections" style="margin:0 0 9px;border:0;border-bottom:1px solid var(--line);justify-content:start">${chip('Players', base, true)}${chip('News', base + '/news')}${chip('Games', base + '/games')}</nav>` +
    `<nav class="chips" aria-label="Rating list">${lists.map(([key]) => chip(capital(key), `${base}?list=${key}${scope}`, key === list)).join('')}</nav>` +
    `<nav class="chips" aria-label="Players shown">${chip('Active', `${base}?list=${list}`, !country.all)}${chip('All players', `${base}?list=${list}&amp;scope=all`, country.all)}</nav>` +
    `<div class="table"><p class="head"><span>#</span><span>PLAYER</span><span>RATING</span></p>${rows}</div></div>`);
}

const storyPath = row => row.source_id ? `news/partners/${row.source_id}/${row.id}` : `news/${row.id}`;
const NEWS_BAR = `<div class="bar" style="margin:0 -12px 10px;padding:0 18px;height:52px;border-bottom:1px solid var(--line)">` +
  `<a href="./" aria-label="Back">${icon('<path d="M20 12H5M11 5l-7 7 7 7"/>', 20)}</a>`;

function newsScreen(stories) {
  const [lead, ...rest] = stories;
  const when = row => format(day(row.feed_published_at ?? row.published_at) ?? new Date(), { month: 'long', day: 'numeric', year: 'numeric' });
  const image = (row, width, height, eager) => {
    const src = picture(row.image_url, width, height);
    return src ? `<img class="cover" alt="" width="${width}" height="${height}" style="height:${height}px" src="${src}"${eager ? ' fetchpriority="high"' : ''}>` : '<span></span>';
  };
  return page(`${NEWS_BAR}<h1 style="font-size:16px">News</h1>${icon(MENU, 22)}</div>${waits(1, true)}` +
    `<a class="story" href="${storyPath(lead)}">${image(lead, 380, 212, true)}<div><i>${when(lead)}</i><strong class="two">${escape(lead.title)}</strong>` +
    `<p style="display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:3;overflow:hidden">${escape(lead.summary)}</p></div></a>` +
    `<div class="stories">${rest.map(row => `<a href="${storyPath(row)}">${image(row, 108, 76)}<span><strong class="two">${escape(row.title)}</strong>` +
      `<span>${row.source_id ? 'RookReview' : 'ChessEver News'} · ${when(row)}</span></span></a>`).join('')}</div>`);
}

/** The words of a story's opening paragraphs, without its Markdown. */
export function paragraphs(markdown, count = 4) {
  return String(markdown ?? '').split(/\n\s*\n/)
    .filter(block => !/^\s*(?:[#>|*+-]|\d+\.|!\[|<|\[[^\]]*\]:|```)/.test(block) || /^\s*\*\*/.test(block))
    .map(block => block.replace(/!?\[([^\]]*)\]\((?:[^()]|\([^)]*\))*\)/g, '$1').replace(/\\([^\w\s])/g, '$1')
      .replace(/(\*\*|__|`)/g, '').replace(/(^|\s)[*_](\S[^*_]*)[*_](?=\W|$)/g, '$1$2').replace(/\s+/g, ' ').trim())
    .filter(Boolean).slice(0, count);
}

function storyScreen(row) {
  const src = picture(row.image_url, 380, 213);
  const when = day(row.published_at);
  return page(`${NEWS_BAR.replace('href="./"', 'href="news"')}<strong style="font-size:16px">News</strong>${icon(MENU, 22)}</div>${waits(1, true)}` +
    `<article>${src ? `<img class="cover" alt="" width="380" height="213" style="height:213px" src="${src}" fetchpriority="high">` : ''}` +
    `<div class="by"><i>${row.source_id ? 'RookReview' : 'ChessEver News'}</i>${when ? `<span>${format(when, { month: 'long', day: 'numeric', year: 'numeric' })}</span>` : ''}</div>` +
    `<h1>${escape(row.title)}</h1>${row.summary ? `<p class="lead">${escape(row.summary)}</p>` : ''}` +
    paragraphs(row.content).filter(text => text !== row.summary).map(text => `<p>${escape(text)}</p>`).join('') + '</article>');
}

function gameScreen(game) {
  const [white, black] = list(game.players);
  if (!white?.name || !black?.name) return '';
  const [first, second] = /^(1|0|1\/2|½)-(1|0|1\/2|½)$/.exec(game.status ?? '')?.slice(1).map(score => score === '1/2' ? '½' : score) ?? ['', ''];
  const seat = (player, score) => `<div class="seat"><span>${score}</span>${flag(player.fed)}${titleOf(player)}` +
    `<strong class="one">${escape(readable(player.name, player.fed))}</strong><span>${rating(player.rating) ?? ''}</span></div>`;
  const last = player => player.name.split(',')[0].trim();
  // A finished game opens at its first position, a live one at its last.
  const position = board(game.status === '*' && game.fen ? game.fen : undefined) || board();
  return page(`<div class="bar" style="margin:0 -12px;padding:0 12px;border-bottom:1px solid var(--line)"><a href="events" aria-label="Back">${BACK}</a>` +
    `<h1 class="title" style="margin:0"><span class="one">${escape(last(white))} vs ${escape(last(black))}</span></h1>${MORE}</div>` +
    `${seat(black, second)}${position}${seat(white, first)}${waits(3)}`).replace('<main', '<link rel="stylesheet" href="pieces.css"><main');
}

function homeScreen() {
  return page('<h1 style="position:absolute;clip-path:inset(50%)">ChessEver</h1><nav class="periods" aria-label="Home"><a href="./">My Space</a>' +
    '<a href="./" aria-current="page">Today</a><a href="discovery">Discovery</a></nav>' +
    '<div class="tiles"><a href="favorites"><strong>Favorites</strong>Tap to view</a><a href="countrymen"><strong>Countrymen</strong>Tap to view</a></div>' +
    '<div class="turn"></div>', 'Home');
}

// One public read, shared by everybody who asks this data center within
// `seconds`. The address is the key, so it never holds a visitor's own data.
async function read(env, ctx, table, params, seconds) {
  const cache = globalThis.caches?.default;
  const key = `${SITE}/.chessever-apex-cache/phone-screen/v1/${table}?${new URLSearchParams(params)}`;
  const hit = await cache?.match(key).catch(() => null);
  if (hit) return hit.json();
  const found = await broadcastRows(env, table, params, READ_MS, 512000);
  if (cache) {
    ctx?.waitUntil?.(cache.put(key, Response.json(found, {
      headers: { 'Cache-Control': 'public, max-age=' + (found.length ? seconds : 60) },
    })).catch(() => {}));
  }
  return found;
}

// An event's name, days, place and tabs. The event's own answer can take
// seconds to read again; these hardly change, so the last ones go out while
// it is read. A dot for "live" is only as good as its last ten minutes.
async function eventTop(event, answer, ctx) {
  const cache = globalThis.caches?.default;
  const key = `${SITE}/.chessever-apex-cache/phone-screen/v1/event/${encodeURIComponent(event.endpoint.searchParams.get('slug'))}`;
  const fresh = answer().then(async result => {
    if (result?.gone) {
      if (cache) await cache.delete(key).catch(() => {});
      return { gone: true };
    }
    const data = result?.data;
    if (!data?.card?.title) return null;
    const { slug, title, location, start, end, state } = data.card;
    const top = { at: Date.now(), card: { slug, title, location, start, end, state },
      sections: data.sections, coverage: data.coverage, initialSection: data.initialSection };
    if (cache) ctx?.waitUntil?.(cache.put(key, Response.json(top, { headers: { 'Cache-Control': 'public, max-age=86400' } })).catch(() => {}));
    return top;
  });
  const kept = await cache?.match(key).then(hit => hit?.json()).catch(() => null);
  if (!kept) {
    const loaded = await fresh;
    return loaded?.gone ? null : loaded;
  }
  ctx?.waitUntil?.(fresh.catch(() => {}));
  const soon = await Promise.race([fresh.catch(() => null), new Promise(resolve => setTimeout(resolve, 30))]);
  if (soon?.gone) return null;
  if (soon) return soon;
  if (Date.now() - kept.at > 600_000) kept.card.state = null;
  return kept;
}

const PLAYER_ROW = 'fideid,name,title,w_title,country,rating,rapid_rating,blitz_rating,birthday';
const STORY_ROW = 'id,title,summary,image_url,published_at';

async function newest(env, ctx) {
  const published = { status: 'eq.published', limit: '6' };
  const [own, partners] = await Promise.all([
    read(env, ctx, 'news_daily_feed', { select: STORY_ROW + ',feed_published_at', ...published, order: 'feed_published_at.desc,created_at.desc,id.desc' }, 120),
    read(env, ctx, 'partner_news', { select: STORY_ROW + ',source_id', ...published, source_id: 'eq.rookreview', order: 'published_at.desc,id.desc' }, 120).catch(() => []),
  ]);
  const at = row => Date.parse(row.feed_published_at ?? row.published_at);
  return [...own, ...partners].sort((a, b) => at(b) - at(a)).slice(0, 6);
}

// FIDE has given a few late players' numbers to others. Draw nobody whose
// name is not in the address; the app then says who it is.
export function named(slug, row) {
  const words = plain => plain.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().split(/[^a-z\d]+/).filter(Boolean);
  const address = new Set(slug.split('-'));
  return Boolean(row?.name) && words(row.name).some(word => word.length > 1 && address.has(word));
}

// What to draw for an address: a promise of the HTML, or null for a page
// that has no first screen of its own.
function drawing(url, event, env, ctx, events) {
  const path = url.pathname.replace(/\/$/, '') || '/';
  if (['/', '/home', '/app/home', '/app/home/today'].includes(path)) return homeScreen();
  if (event) {
    if (event.endpoint.searchParams.has('q')) return null;
    const answer = async () => {
      const detail = !event.endpoint.pathname.endsWith('/directory');
      const response = await events.fetch(new Request(event.endpoint, {
        headers: { Accept: 'application/json', ...(detail ? { 'X-ChessEver-Refresh': '1' } : {}) },
        signal: AbortSignal.timeout(READ_MS),
      }));
      if (response.status === 404 || response.status === 410) {
        await response.body?.cancel();
        return detail ? { gone: true } : null;
      }
      if (response.ok) {
        const data = await response.json();
        return detail ? { data } : data;
      }
      await response.body?.cancel();
      return null;
    };
    if (event.endpoint.pathname.endsWith('/directory')) return answer().then(data => data ? directoryScreen(data, event.endpoint) : '');
    return eventTop(event, answer, ctx).then(data => data ? eventScreen(data, event) : '');
  }
  const [, slug, player, view = 'overview'] = PLAYER.exec(path) ?? [];
  if (player) {
    return read(env, ctx, 'chess_players', { select: PLAYER_ROW, fideid: 'eq.' + player }, 3600)
      .then(([row]) => named(slug, row) ? playerScreen(row, path.slice(1).replace(/\/(?:about|overview|games|events|news)$/, ''), view) : '');
  }
  const [, tour, participant] = SCORECARD.exec(path) ?? [];
  if (participant) {
    return Promise.all([
      read(env, ctx, 'chess_players', { select: PLAYER_ROW, fideid: 'eq.' + participant }, 3600),
      read(env, ctx, 'tours', { select: 'name', id: 'eq.' + tour }, 3600).catch(() => []),
    ]).then(([[row], [found]]) => row?.name ? scorecardScreen(row, found) : '');
  }
  const game = !url.searchParams.has('src') && GAME.exec(path)?.[1];
  if (game) {
    return read(env, ctx, 'games', { select: 'id,players,status,fen', id: 'eq.' + game }, 20).then(([row]) => row ? gameScreen(row) : '');
  }
  if (path === '/rankings') {
    return read(env, ctx, 'chess_players', { select: PLAYER_ROW, rating: 'gte.2700', or: '(flag.is.null,flag.not.in.(i,wi))', order: 'rating.desc,name.asc', limit: '5' }, 3600)
      .then(players => players.length ? rankingsScreen(players) : '');
  }
  if (path === '/news') return newest(env, ctx).then(stories => stories.length ? newsScreen(stories) : '');
  const [, partner, id] = STORY.exec(path) ?? [];
  if (id) {
    return read(env, ctx, partner ? 'partner_news' : 'news', { select: STORY_ROW + ',content' + (partner ? ',source_id' : ''), id: 'eq.' + id, status: 'eq.published' }, 300)
      .then(([row]) => row?.title ? storyScreen(row) : '');
  }
  return null;
}

/** The first screen's HTML ('' when it cannot be drawn), or null. */
export function phoneScreen(request, url, event, env, ctx, events) {
  if (env.PHONE_SCREEN === 'off' || !isPhone(request)) return null;
  try {
    const drawn = drawing(url, event, env, ctx, events);
    return drawn === null ? null : Promise.resolve(drawn).catch(() => '');
  } catch {
    return null;
  }
}
