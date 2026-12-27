import { playerGamesQuery, playerProfilePath } from './player_games_seo.js';

// Shared by the Worker (first response) and the browser (Flutter navigation).
// Only these fixed values can enter the head. Never use a visitor's query,
// player names, account state or personalized feed as metadata.
const origin = 'https://chessever.com';
const pages = {
  home: {
    heading: 'Live Chess, Tournaments & Results',
    description: 'Watch live chess games, follow your favorite players and check tournament standings on ChessEver. Explore chess news, FIDE rankings and game analysis.',
  },
  current: {
    heading: 'Live Chess Tournaments, Games & Results',
    description: 'Find chess tournaments in progress today. Follow live games move by move, check round results and see the latest standings on ChessEver.',
  },
  past: {
    heading: 'Past Chess Tournaments & Results',
    description: 'Browse completed chess tournaments on ChessEver. Replay games, review final standings and explore round-by-round results.',
  },
  upcoming: {
    heading: 'Upcoming Chess Tournaments & Schedules',
    description: 'Plan which chess tournaments to watch next. Check upcoming event dates, round schedules and player lists on ChessEver.',
  },
};

export function homePageInfo(tab) {
  const key = ['current', 'past', 'upcoming'].includes(tab) ? tab : 'home';
  const { heading, description } = pages[key];
  return {
    heading, description, title: heading + ' | ChessEver',
    canonical: origin + (key === 'home' ? '/' : '/?tab=' + key),
    period: key === 'home' ? 'current' : key,
    forYou: key === 'home',
  };
}

export const contestPath = '/referrals/year-end';

export function contestPageInfo(now = Date.now()) {
  const closed = now >= Date.UTC(2027, 0, 5);
  return {
    path: contestPath, canonical: origin + contestPath, closed,
    heading: closed ? 'Year-end referral leaderboard' : 'Win up to a year of ChessEver Premium',
    title: closed ? 'Year-End Referral Contest Results | ChessEver' : 'Refer Friends, Win up to a Year of Premium | ChessEver',
    description: closed
      ? 'The ChessEver year-end referral contest closed on January 5, 2027. See the leaderboard, and the five winners after review.'
      : 'Bring chess friends to ChessEver through January 4, 2027 UTC. The top five players win 1 year, 9 months, 6 months, 3 months and 1 month of free Premium.',
  };
}

export function homeHead({ title, description, canonical, forYou, path }) {
  const contest = path === contestPath;
  const brand = forYou || contest;
  const image = origin + '/api/og/card?kind=' + (brand ? 'brand' : 'broadcasts');
  const alt = brand ? 'ChessEver: Follow live chess better' : 'Chess broadcasts on ChessEver';
  const organization = origin + '/#organization';
  const website = origin + '/#website';
  const graph = [
    { '@type': 'Organization', '@id': organization, name: 'ChessEver', url: origin + '/',
      logo: origin + '/icons/Icon-512.png', sameAs: ['https://x.com/chesseverapp'] },
    { '@type': 'WebSite', '@id': website, name: 'ChessEver', url: origin + '/',
      publisher: { '@id': organization }, inLanguage: 'en' },
    { '@type': contest ? 'WebPage' : 'CollectionPage', '@id': canonical + '#webpage', url: canonical, name: title,
      description, inLanguage: 'en', isPartOf: { '@id': website }, image },
  ];
  const schema = JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c');
  const tags = {
    description,
    robots: 'index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1',
    'og:type': 'website', 'og:site_name': 'ChessEver', 'og:locale': 'en_US',
    'og:title': title, 'og:description': description, 'og:url': canonical,
    'og:image': image, 'og:image:width': '1200', 'og:image:height': '630', 'og:image:alt': alt,
    'twitter:card': 'summary_large_image', 'twitter:site': '@chesseverapp',
    'twitter:title': title, 'twitter:description': description,
    'twitter:image': image, 'twitter:image:alt': alt,
  };
  return [
    `<link rel="canonical" href="${canonical}" data-home-seo>`,
    ...Object.entries(tags).map(([key, value]) =>
      `<meta ${key.startsWith('og:') ? 'property' : 'name'}="${key}" content="${value.replaceAll('&', '&amp;')}" data-home-seo>`),
    `<script type="application/ld+json" data-home-seo>${schema}</script>`,
  ].join('\n');
}

// Flutter writes the application name to <title> on startup. Keep its titles
// for other workspaces and restore the public title on Home and the original public route.
export function installHomeMetadata() {
  const title = document.querySelector('title');
  // The Worker owns metadata for the initial public document. Detach it
  // when Flutter navigates away so another tab never inherits its canonical,
  // robots policy, article card or structured data.
  const initialUrl = location.pathname + location.search;
  const initialTags = [];
  // Only remove elements in the Worker's bounded section of the head.
  let collecting = false;
  for (const node of document.head.childNodes) {
    if (node.nodeType === 8 && node.data === 'public-seo-end') break;
    if (node.nodeType === 8 && node.data === 'public-seo-start') collecting = true;
    else if (collecting && node.nodeType === 1 && node !== title) initialTags.push(node);
  }
  const initialTitle = initialTags.length ? document.title : null;
  let initialPage = initialTitle;
  const description = (!initialPage && document.querySelector('meta[name="description"]:not([data-home-seo])')) ||
    Object.assign(document.createElement('meta'), {
      name: 'description', content: 'ChessEver in your browser: live broadcasts, games, players and the opening explorer.',
    });
  let active;
  let gamesLink;
  const observer = new MutationObserver(() => {
    const expected = active?.title ?? initialPage;
    if (expected && document.title === 'ChessEver' && document.title !== expected) document.title = expected;
  });
  function sync(event) {
    const url = new URL(location.href);
    // The app names its page with each address. Flutter only writes a title
    // that changed, so it would not repair one reset here (a Reports filter).
    const appTitle = event?.detail || 'ChessEver';
    gamesLink?.remove();
    gamesLink = undefined;
    if (initialTitle && url.pathname + url.search === initialUrl) {
      if (!initialPage) {
        observer.disconnect();
        document.head.querySelectorAll('[data-home-seo]').forEach(node => node.remove());
        active = undefined;
        description.remove();
        document.head.append(...initialTags.filter(node => node.name !== 'theme-color'));
        initialPage = initialTitle;
        document.title = initialTitle;
      }
      observer.observe(title, { childList: true, characterData: true, subtree: true });
      return;
    }
    if (initialPage) {
      observer.disconnect();
      // A page can provide the theme-color tag. After first paint Flutter
      // keeps that tag in sync with the app across all workspaces.
      for (const node of initialTags) {
        if (node.name !== 'theme-color') node.remove();
      }
      if (document.title === initialPage) document.title = appTitle;
      initialPage = null;
      document.head.append(description);
    }
    const root = new URL(document.baseURI).pathname;
    // After Flutter replaces the URL, the original document's metadata
    // no longer applies. Publish only a validated public Games address.
    const path = url.pathname.startsWith(root) ? '/' + url.pathname.slice(root.length) : '';
    if (path.endsWith('/games') && playerProfilePath.test(path) && !url.searchParams.has('code')) {
      const canonical = new URL(path, origin);
      canonical.search = playerGamesQuery(url.searchParams);
      gamesLink = Object.assign(document.createElement('link'), { rel: 'canonical', href: canonical.href });
      document.head.append(gamesLink);
    }
    const home = (url.pathname === root || /^\/app\/home(?:\/today)?\/?$/.test(path)) &&
      !url.searchParams.has('code');
    const contest = url.pathname.replace(/\/$/, '') === root + contestPath.slice(1) && !url.searchParams.has('code');
    const next = home ? homePageInfo(url.searchParams.get('tab')) : contest ? contestPageInfo() : null;
    if (next?.canonical === active?.canonical) return;
    const initial = !active && next &&
      document.head.querySelector('link[data-home-seo]')?.href === next.canonical;
    observer.disconnect();
    if (active && document.title === active.title) document.title = appTitle;
    if (!initial) document.head.querySelectorAll('[data-home-seo]').forEach(node => node.remove());
    active = next;
    if (!active) {
      document.head.append(description);
      return;
    }
    description.remove();
    document.title = active.title;
    if (!initial) document.head.insertAdjacentHTML('beforeend', homeHead(active));
    observer.observe(title, { childList: true, characterData: true, subtree: true });
  }
  window.addEventListener('chessever-location', sync);
  window.addEventListener('popstate', sync);
  sync();
}
