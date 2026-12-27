import 'package:chessever/desktop/site_pages/site_page_model.dart';

const kWatchPage = SitePageDocument(
  page: SitePage.watch,
  title: 'Watch',
  description: 'Chess event videos and commentary by language.',
  blocks: [SiteCallToAction(label: 'Chess Creators', href: '/watch/creators')],
);

const kWatchAboutPage = SitePageDocument(
  page: SitePage.watchAbout,
  title: 'About ChessEver Watch',
  description: 'Live streams and video coverage alongside chess games.',
  blocks: [],
);

const kCreatorsPage = SitePageDocument(
  page: SitePage.creators,
  title: 'Chess Creators',
  description:
      'Explore chess creators and their verified channels. Compare available '
      'YouTube subscribers, Twitch followers and FIDE classical ratings.',
  blocks: [SiteCallToAction(label: 'Watch streams', href: '/watch')],
);
