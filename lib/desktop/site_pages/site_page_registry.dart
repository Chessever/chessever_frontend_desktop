import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/store_edition_pages.dart';
import 'package:chessever/desktop/site_pages/content/about.dart';
import 'package:chessever/desktop/site_pages/content/faq.dart';
import 'package:chessever/desktop/site_pages/content/privacy.dart';
import 'package:chessever/desktop/site_pages/content/terms.dart';
import 'package:chessever/desktop/site_pages/content/apps.dart';
import 'package:chessever/desktop/site_pages/content/followchess_alternative.dart';
import 'package:chessever/desktop/site_pages/content/chessbase_alternative.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/content/learn.dart';
import 'package:chessever/desktop/site_pages/content/premium.dart';
import 'package:chessever/desktop/site_pages/content/gift.dart';

import 'package:chessever/desktop/site_pages/content/landing_guides.dart';
import 'package:chessever/desktop/site_pages/content/landing_pages.dart';

/// The page's copy as this edition shows it.
SitePageDocument sitePageDocument(SitePage page) {
  if (!kIsWeb && isMicrosoftStore) {
    return microsoftStoreDocument(_websitePage(microsoftStorePage(page)));
  }
  if (kIsWeb || !isMacAppStore) return _websitePage(page);
  return storeEditionDocument(_websitePage(storeEditionPage(page)));
}

/// Every carried website page's copy.
SitePageDocument _websitePage(SitePage page) => switch (page) {
  SitePage.live => const SitePageDocument(
    page: SitePage.live,
    title: 'Live Chess Games',
    description:
        'Follow live tournament boards with engine analysis and notation.',
    blocks: [],
  ),
  SitePage.about => kAboutPage,
  SitePage.faq => kFaqPage,
  SitePage.privacy => kPrivacyPage,
  SitePage.terms => kTermsPage,
  SitePage.apps => kAppsPage,
  SitePage.desktop => kDesktopPage,
  SitePage.mobile => kMobilePage,
  SitePage.download => kDownloadPage,
  SitePage.fidePlayerProfiles => kFidePlayerProfilesPage,
  SitePage.openingTraining => kOpeningTrainingPage,
  SitePage.gameAnalysis => kGameAnalysisPage,
  SitePage.mcpSetup => kMcpSetupPage,
  SitePage.tui => kTuiPage,
  SitePage.followchessAlternative => kFollowchessAlternativePage,
  SitePage.chessbaseAlternative => kChessbaseAlternativePage,
  SitePage.watch => kWatchPage,
  SitePage.watchAbout => kWatchAboutPage,
  SitePage.creators => kCreatorsPage,
  SitePage.learn => kLearnPage,
  SitePage.premium => kPremiumPage,
  SitePage.gift => kGiftPage,
};
