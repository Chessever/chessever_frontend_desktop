// World Rapid & Blitz 2026: addresses of sections that are merged, renamed or
// replaced while the event runs. All its sections live on one event page and
// are told apart by ?tour=.
//
// `until` names the old section. Its addresses move only once the catalog no
// longer has it, so this can go live before or after the sections are merged.

export const EVENT_PAGE = '/events/fide-world-rapid-blitz-2026';
const SLUG = 'fide-world-rapid-blitz-championships-2026-';
const RAPID_OPEN = 'wUgQa6Qd';
const BLITZ_OPEN = '6IfWO9Z4';
const BLITZ_WOMEN = 'rsPSCskS';

// The event's own id, and an empty twin of it that is being deleted. Neither
// is a page.
const EVENT_ID = 'fide_world_rapid_blitz_championships_2026';
const TWIN_ID = 'fide_world_rapid_blitz_championship_2026';

// Boards 31+ join the section that had boards 1-30. The finals return under
// new ids on Dec 30; until then theirs lead to the Blitz section they belong
// to, never for good, and without a round, which that section does not have.
const SECTIONS = new Map([
  ['TJVFnFcL', { tour: RAPID_OPEN, slug: `${SLUG}rapid-open`, until: 'TJVFnFcL' }],
  ['at3BwiaH', { tour: BLITZ_OPEN, slug: `${SLUG}blitz-open`, until: 'at3BwiaH' }],
  ['PVuyLaQd', { tour: BLITZ_OPEN, slug: `${SLUG}blitz-open`, until: 'PVuyLaQd', permanent: false }],
  ['ohoeQnUv', { tour: BLITZ_WOMEN, slug: `${SLUG}blitz-women`, until: 'ohoeQnUv', permanent: false }],
]);

const SLUGS = new Map([
  ['rapid-open-boards-31', SECTIONS.get('TJVFnFcL')],
  ['blitz-stage-1-open-boards-31', SECTIONS.get('at3BwiaH')],
  ['blitz-stage-2-open', SECTIONS.get('PVuyLaQd')],
  ['blitz-stage-2-women', SECTIONS.get('ohoeQnUv')],
  // These sections keep their id and only lose the old name.
  ['rapid-open-boards-1-30', { tour: RAPID_OPEN }], ['rapid-open', { tour: RAPID_OPEN }],
  ['blitz-stage-1-open-boards-1-30', { tour: BLITZ_OPEN }], ['blitz-open', { tour: BLITZ_OPEN }],
  ['blitz-stage-1-women', { tour: BLITZ_WOMEN }], ['blitz-women', { tour: BLITZ_WOMEN }],
].map(([name, section]) => [SLUG + name, section]));

const ROUNDS = new Map();
// In round order: the old section's rounds, then the merged section's.
for (const [section, before, after] of [
  ['TJVFnFcL',
    'UTLqimSQ pOXYdaYu NplqsZvc JxtDak8T FWvEYFzI ZNfpgTAm Ig4I60Oq B40a9ufR jhg9PIj4 W6BWaJ2e RDWL8A1k 30b5YnNK 1ZIhM5nO',
    'NlCPBXB4 8KW5CLev Jn7rXaVo nY5Oc6z5 RCK2444P G1U6CbQm K5DSIpsb HJeQ24fb sAGCqd0u duz7Dbxp 7AeZkmDK m1ELbX9u QPqdheug'],
  ['at3BwiaH',
    'J5hTt4CV Fcc2gQXE 2SMDtt1V iKhR8Do0 qiLJAVRl YzCN68Q3 3mZAuzbw pKkDVv04 LtP5AaO7 EbW2W3ln LOMFURly 7DxwbIHp tcC7kfCz aZn1jBuJ 9rgMYsAl MozprkFZ kRnocrpm lkoRQhgA 6HIueMc7',
    'vHMreyUz KFNzpmDg yQmeM0qv XXIwjCxW 5eN0Yh82 Hll5OLBD bDNumlhe dvLnnFvO bIRIahFC SDejJZIU GT6OIftN szEbiBoK CH3adY7P YiFS46J5 brufqsFR MrstmtYP jik3D7Kg W1rUdJcP yZOMa3Si'],
  ['PVuyLaQd', 'CovD9SWa K9K9OiLP SrNlsw6J vExTm943 yrw48ziQ dYHvKHhl hjFffPa7 zxb7yYSl sLj7193E VMOvIWye'],
  ['ohoeQnUv', 'v940WbYd 5eGNMr4q FFzWVlAn nzfiFiZW la4JxkE8 R6IKIOM5 h8POyfni zfAy0Whe ttueuT4a QIkE2G5l'],
]) {
  const targets = after?.split(' ') ?? [];
  before.split(' ').forEach((id, index) =>
    ROUNDS.set(id, { ...SECTIONS.get(section), round: targets[index] }));
}

const BROADCAST = /^\/broadcast\/([^/]+)(?:\/([^/]+)(?:\/(round|player|team)\/([^/]+))?)?$/;
const EVENT = /^\/events\/([^/]+)(\/[a-z-]+)?$/;
// These open a board or an embed at the broadcast address itself.
const IN_PLACE = ['game', 'view', 'embed', 'board'];

/**
 * Where an old address of this event leads, or null for every other address.
 * [until] is the section that must be gone first (none: at any time).
 * [broadcastTab] names the event tab a broadcast address stands for.
 */
export function movedSection(url, broadcastTab) {
  const path = url.pathname.replace(/\/$/, '');
  const broadcast = BROADCAST.exec(path);
  const event = broadcast ? null : EVENT.exec(path);
  if (!broadcast && !event) return null;

  const query = new URLSearchParams(url.search);
  const [, slug, id, kind, value] = broadcast ?? event;
  const page = broadcast ? id : slug;
  const round = kind === 'round' ? value : query.get('round');
  const whole = page === TWIN_ID || (event && page === EVENT_ID);
  const section = (whole ? { tour: null } : null) ??
    ROUNDS.get(round) ?? (broadcast ? ROUNDS.get(id) ?? SECTIONS.get(id) : null) ??
    SECTIONS.get(query.get('tour')) ?? (event || !id ? SLUGS.get(slug) : null);
  if (!section) return null;
  const { tour, until = null, permanent = true } = section;
  const selected = permanent ? section.round ?? round : null;

  if (broadcast && tour && id && (['player', 'team'].includes(kind) || IN_PLACE.some(key => query.has(key)))) {
    if (query.has('round')) selected ? query.set('round', selected) : query.delete('round');
    const rest = kind === 'round' ? (selected ? `/round/${selected}` : '') : kind ? `/${kind}/${value}` : '';
    return { until, permanent, location: `/broadcast/${section.slug}/${tour}${rest}${query.size ? `?${query}` : ''}` };
  }

  const view = event ? event[2] ?? '' : `/${broadcastTab(query, kind === 'round')}`;
  const next = event ? query : new URLSearchParams();
  if (broadcast && query.get('combined') === '1') next.set('combined', '1');
  next.delete('tour');
  next.delete('round');
  if (tour) {
    next.set('tour', tour);
    if (selected) next.set('round', selected);
  }
  return { until, permanent, location: EVENT_PAGE + view + (next.size ? `?${next}` : '') };
}
