import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// The public Premium overview. The billing service owns verified prices,
/// regional availability, gift purchases, and checkout.
const kPremiumPage = SitePageDocument(
  page: SitePage.premium,
  title: 'Your chess. Without the ads.',
  description:
      'More room for your games. Every favorite player. Your own setup. '
      'One membership across web, desktop and mobile.',
  blocks: [
    SiteHeading('Premium plans', anchor: 'plans'),
    SiteCallToAction(label: 'Gift Premium', href: '/gift'),
    SiteHeading('Built around the chess you care about.', anchor: 'features'),
    SiteParagraph([
      SiteSpan(
        'Follow, explore and prepare your way. On mobile and web, eligible advanced '
        'tools can also be unlocked by watching an ad.',
      ),
    ]),
    SiteFacts([
      SiteFact(
        'Favorites',
        'Add a player to Favorites to keep their games together across different events.',
      ),
      SiteFact(
        'Countrymen',
        'Open Countrymen to see games featuring players who represent your federation.',
      ),
      SiteFact(
        'Player Preparation',
        'Search for a player, build their opening tree, and open the games behind any position.',
      ),
      SiteFact(
        'Opening search',
        'Search for an opening to bring matching games from different events into one list.',
      ),
      SiteFact(
        'Smart Events',
        'Choose a status, time control, or player level to see matching games from different tournaments in one place.',
      ),
      SiteFact(
        'Game Report',
        'Review accuracy, estimated game ratings, and critical moments, then inspect any moment on the board.',
      ),
    ]),
    SiteCallToAction(label: 'Explore all features', href: '/learn'),
    SiteHeading('What Premium adds.'),
    SiteParagraph([
      SiteSpan('Less interruption. More space. A workspace that is yours.'),
    ]),
    SiteFacts([
      SiteFact(
        'Ad-free experience',
        'Stay with your chess, without ads or rewarded-ad unlocks for supported tools.',
      ),
      SiteFact(
        'Expanded database storage',
        'Save, organize and sync up to 100,000 games through your ChessEver account.',
      ),
      SiteFact(
        'Unlimited favorite players',
        'Keep every player you follow close, without the Free plan’s three-player limit.',
      ),
      SiteFact(
        'Customization',
        'Make ChessEver your own with Premium customization.',
      ),
      SiteFact(
        'All Premium features in Desktop',
        'Use the full Premium toolset in ChessEver Desktop, including player preparation, game search and opening trees.',
      ),
      SiteFact(
        'One plan, every device',
        'Unlock ChessEver Premium on iOS, Android, desktop and the web.',
      ),
    ]),
    SiteHeading('Mobile follows anywhere. Desktop goes deeper.'),
    SiteParagraph([
      SiteSpan(
        'Your plan includes all Premium features in ChessEver Desktop. Work '
        'with the board, notation, game lists, event context and engine '
        'information together. Import PGNs, search games, build opening trees '
        'and prepare against players in one focused workspace.',
      ),
    ]),
    SiteCallToAction(label: 'Explore ChessEver Desktop', href: '/apps#desktop'),
    SiteHeading('Questions about Premium'),
    SiteFaqs([
      SiteFaq('Can I use advanced tools without Premium?', [
        SiteSpan(
          'On mobile and web, eligible advanced tools can be unlocked by watching a '
          'rewarded ad. On the web, access lasts 10 minutes in the current tab '
          'and ends if you reload or change accounts. Desktop Premium is separate.',
        ),
      ]),
      SiteFaq('When does billing start?', [
        SiteSpan(
          'If your plan shows a free trial, your card is charged when the '
          'trial ends: after 3 days on Monthly or 7 days on Annual. Without '
          'a trial, billing starts when you complete checkout. Lifetime is a '
          'single payment for permanent access.',
        ),
      ]),
      SiteFaq('Who gets a free trial?', [
        SiteSpan(
          'When the free trial is offered, it is for people who never had '
          'Premium before, in any store or on the web. A card is required, '
          'and there is one trial per person and per card. The page shows it '
          'before you pay.',
        ),
      ]),
      SiteFaq('How do I cancel a free trial?', [
        SiteSpan(
          'Open your account on chessever.com, choose Manage subscription and '
          'cancel before the trial ends. You pay nothing and keep Premium '
          'until the trial is over.',
        ),
      ]),
      SiteFaq('Can I cancel anytime?', [
        SiteSpan(
          'Yes. You can cancel from your account and keep Premium access until the end of your billing period.',
        ),
      ]),
      SiteFaq('Where can I use Premium?', [
        SiteSpan(
          'One subscription unlocks Premium on iOS, Android, ChessEver Desktop and the web.',
        ),
      ]),
      SiteFaq('How does Lifetime work, and can I refund it?', [
        SiteSpan(
          'Lifetime is one payment for permanent access with no renewal. See the ',
        ),
        SiteSpan('Lifetime terms', href: '/terms-of-use#lifetime'),
        SiteSpan(' for the refund policy.'),
      ]),
      SiteFaq('How does the 100,000-game limit work?', [
        SiteSpan(
          'The limit applies to games stored and synced through your ChessEver account. Large local desktop databases can remain on your computer.',
        ),
      ]),
    ]),
    SiteHeading('More chess. Fewer interruptions.'),
    SiteCallToAction(label: 'Get Premium', href: '#plans'),
  ],
);

/// Questions about buying on the website, by their text above.
const Set<String> kPremiumWebsiteFaqs = {
  'When does billing start?',
  'Who gets a free trial?',
  'How do I cancel a free trial?',
  'Can I cancel anytime?',
  'How does Lifetime work, and can I refund it?',
};
