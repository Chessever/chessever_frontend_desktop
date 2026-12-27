import 'package:chessever/desktop/site_pages/site_page_model.dart';

const kGiftPage = SitePageDocument(
  page: SitePage.gift,
  title: 'Give a year of chess.',
  description:
      'ChessEver Premium for someone you love, with a card from you, on the '
      'morning you choose.',
  blocks: [kGiftFacts],
);

const kGiftFacts = SiteFacts([
  SiteFact(
    'What they get',
    'Twelve months of Premium on phone, desktop and the web: no ads, '
        'every favorite player, opponent prep and a synced game library.',
  ),
  SiteFact(
    'How they open it',
    'From the email, with Google or Apple. No account yet? It is made as they '
        'sign in. The year starts the day they open it, and it never renews.',
  ),
  SiteFact(
    'Giving it in person',
    'You also get a link and a short code. Print the card, or write the '
        'code inside your own.',
  ),
  SiteFact(
    'Already Premium?',
    'Their gift year starts when their current plan ends. Gifts never expire.',
  ),
]);
