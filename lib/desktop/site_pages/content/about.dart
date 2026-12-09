import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/about, ported verbatim from
/// `chessever_web_frontend/src/app/about/page.tsx`.
///
/// Headline line breaks (`<br />`) become a single space. The numbered
/// section eyebrows ("01 . Our Mission" …) and the feature card indexes are
/// decoration and are left out. Cards that stack a big value, a label and a
/// detail line keep all three, with the extra line after a newline in the
/// fact's value.
const SitePageDocument kAboutPage = SitePageDocument(
  page: SitePage.about,
  title: 'Built by chess players, for chess players.',
  description:
      'ChessEver is the definitive mobile platform for chess enthusiasts '
      'worldwide. We combine real-time tournament tracking, player analytics, '
      'and game analysis into one seamless experience, making professional '
      'chess accessible to everyone.',
  blocks: <SitePageBlock>[
    SiteFacts(<SiteFact>[
      SiteFact('Platforms', '2\niOS & Android'),
      SiteFact('Live Coverage', '24/7\nReal-time updates'),
      SiteFact('Data Source', 'FIDE\nOfficial ratings'),
      SiteFact('Coming Soon', 'AI\nPowered by Vertex AI'),
    ]),

    // 01 . Our Mission
    SiteHeading('Making professional chess accessible to everyone.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Chess is experiencing a global renaissance. Millions of new players '
        'are discovering the game, yet following professional chess remains '
        'fragmented across scattered websites, outdated interfaces, and '
        'disconnected platforms.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver solves this by providing a unified, beautifully designed '
        'mobile platform where fans can follow live tournaments, track their '
        'favorite players, and analyze grandmaster games, all in real time. '
        'We are building the go-to companion app for the chess community.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Our target audience spans from casual chess fans who want to follow '
        'major tournaments like the World Chess Championship, to serious '
        'players and coaches who need detailed game analysis and player '
        'statistics at their fingertips.',
      ),
    ]),

    // 02 . Our Product
    SiteHeading('A chess app designed with obsessive detail.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Available on iOS and Android. ChessEver combines live tournament '
        'coverage, player analytics, and game analysis into a single, '
        'beautifully crafted experience. Currently in active development with '
        'new features shipping regularly.',
      ),
    ]),
    SiteHeading('Live Tournament Tracking', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Follow every round in real time — live pairings, results, and '
        'ratings as the games play out.',
      ),
    ]),
    SiteHeading('All Tournaments Covered', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Every event in one place, with players, schedules, time controls, '
        'and standings — from the majors down.',
      ),
    ]),
    SiteHeading('Personalized Feed', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Curate your experience by following the tournaments and players you '
        'care about, from majors to your local scene.',
      ),
    ]),
    SiteHeading('Game Analysis', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Review games with full notation, engine lines, and interactive board '
        'navigation.',
      ),
    ]),
    // Development stage banner: status, then stage and detail.
    SiteFacts(<SiteFact>[
      SiteFact(
        'Live',
        'Fully Launched\nAvailable on App Store and Google Play',
      ),
      SiteFact(
        'In Progress',
        'AI Features\nVertex AI-powered coaching and chess history agent',
      ),
      SiteFact(
        'Planned',
        'Educational Content\n'
            'AI-generated lessons and niche historical chess analysis',
      ),
    ]),

    // 03 . Our Team
    SiteHeading('Chess expertise meets engineering precision.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Our founding team combines world-class chess knowledge with deep '
        'technical expertise. We understand the game from both sides of the '
        'board, and both sides of the screen.',
      ),
    ]),
    SiteHeading('GM Vasif Durarbayli', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan('Founder\n', bold: true),
      SiteSpan('Chess & Product Vision'),
    ]),
    SiteFacts(<SiteFact>[
      SiteFact('FIDE Rating', '2627'),
      SiteFact('World Rank', '#126'),
      SiteFact('GM Title', 'Since 2010'),
      SiteFact('Based In', 'St. Louis, MO'),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Grandmaster Vasif Durarbayli is one of Azerbaijan\'s top chess '
        'players with over two decades of competitive experience. At age 14, '
        'he became the youngest player to represent Azerbaijan\'s Olympic '
        'chess team, a record that still stands. A two-time Azerbaijani Chess '
        'Champion (2021, 2023) and World Cup Top 16 finisher (2021), Vasif '
        'brings deep understanding of what chess players and fans need from a '
        'modern platform.',
      ),
    ]),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'LinkedIn',
        href: 'https://www.linkedin.com/in/durarbayli/',
      ),
      SiteLink(label: 'Website', href: 'https://durarbayli.com'),
      SiteLink(label: 'X', href: 'https://x.com/Durarbayli'),
      SiteLink(label: 'Instagram', href: 'https://instagram.com/gmdurarbayli'),
      SiteLink(label: 'YouTube', href: 'https://youtube.com/@gmDurarbayli'),
      SiteLink(
        label: 'Facebook',
        href: 'https://www.facebook.com/profile.php?id=100054661736674',
      ),
    ]),
    SiteHeading('Berkay Can', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan('Software Engineer\n', bold: true),
      SiteSpan('Engineering & Technology'),
    ]),
    SiteFacts(<SiteFact>[
      SiteFact('Role', 'Lead Engineer'),
      SiteFact('Focus', 'Full-Stack & Mobile'),
      SiteFact('Experience', 'Since 2018'),
      SiteFact('Based In', 'Istanbul, Turkey'),
    ]),
    // The website shows these as separate tags; the page's own structured
    // data lists the same skills as this comma-separated line.
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'React, React Native, Next.js, Flutter, GCP, AWS, Docker, PostgreSQL, '
        'Supabase, Firebase, AI Integrations',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Berkay is a full-stack software engineer who has been building '
        'mobile and web applications since 2018. He works across React, React '
        'Native, Flutter, and Next.js on the frontend, with GCP, AWS, Docker, '
        'PostgreSQL, Supabase, and Firebase powering the backend. He also '
        'integrates cutting-edge AI tools into production apps. At ChessEver, '
        'Berkay architects and builds the entire platform, from the mobile '
        'apps on iOS and Android to the real-time backend that powers live '
        'tournament tracking.',
      ),
    ]),
    SiteLinks(<SiteLink>[
      SiteLink(
        label: 'LinkedIn',
        href: 'https://linkedin.com/in/berkay-can-a1b762127',
      ),
      SiteLink(label: 'GitHub', href: 'https://github.com/devberkay'),
    ]),

    // 04 . Our Journey
    SiteHeading('From concept to platform.'),
    SiteFacts(<SiteFact>[
      SiteFact(
        '2025',
        'Founded\n'
            'ChessEver concept born from a shared passion for chess and '
            'technology',
      ),
      SiteFact(
        '2025',
        'MVP Launch\nFirst mobile app released on iOS and Android',
      ),
      SiteFact(
        '2025',
        'Growing\n'
            'Expanding features, building community, and scaling '
            'infrastructure',
      ),
      SiteFact(
        '2026',
        'AI Integration\n'
            'Developing AI-powered coaching and historical chess analysis '
            'tools',
      ),
    ]),

    // 05 . Industry Context
    SiteHeading('The chess renaissance is just beginning.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Since 2020, online chess has experienced unprecedented growth. '
        'Chess.com surpassed 150 million members, and streaming platforms have '
        'made chess a mainstream spectator sport. Yet the tools for following '
        'professional chess have not kept pace.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver fills this gap with a mobile-first platform purpose-built '
        'for chess spectators. Combined with emerging AI capabilities through '
        'Google Cloud\'s Vertex AI, we are developing intelligent features '
        'like automated game analysis, personalized coaching insights, and a '
        'niche historical chess query agent that makes decades of chess '
        'history instantly accessible.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'As a digital-native tech startup, ChessEver is built entirely on '
        'cloud infrastructure and positioned to scale globally as chess '
        'continues its rapid growth trajectory.',
      ),
    ]),

    // Closing call to action.
    SiteHeading('Follow chess better.'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Download ChessEver and join a growing community of chess '
        'enthusiasts.',
      ),
    ]),
    SiteCallToAction(
      label: 'Download for iOS',
      href: 'https://apps.apple.com/us/app/chessever/id6752567269',
    ),
    SiteCallToAction(
      label: 'Download for Android',
      href: 'https://play.google.com/store/apps/details?id=com.chessEver.app',
    ),
    SiteLinks(<SiteLink>[
      SiteLink(label: 'info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteLink(label: '@chesseverapp', href: 'https://x.com/chesseverapp'),
      SiteLink(label: 'Discord', href: 'https://discord.gg/XA3rSgadJR'),
    ]),
  ],
);
