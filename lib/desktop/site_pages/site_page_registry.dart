import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/content/about.dart';
import 'package:chessever/desktop/site_pages/content/faq.dart';
import 'package:chessever/desktop/site_pages/content/privacy.dart';
import 'package:chessever/desktop/site_pages/content/terms.dart';
import 'package:chessever/desktop/site_pages/content/apps.dart';
import 'package:chessever/desktop/site_pages/content/followchess_alternative.dart';
import 'package:chessever/desktop/site_pages/content/chessbase_alternative.dart';

/// Every carried website page's copy.
SitePageDocument sitePageDocument(SitePage page) => switch (page) {
  SitePage.about => kAboutPage,
  SitePage.faq => kFaqPage,
  SitePage.privacy => kPrivacyPage,
  SitePage.terms => kTermsPage,
  SitePage.apps => kAppsPage,
  SitePage.followchessAlternative => kFollowchessAlternativePage,
  SitePage.chessbaseAlternative => kChessbaseAlternativePage,
};
