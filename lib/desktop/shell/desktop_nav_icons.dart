import 'package:flutter/material.dart';

import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

/// The one icon of each place in the app. The sidebar, the command palette,
/// Home's Explore menu and the tab bar all read it here, so a tab shows the
/// same glyph as the sidebar row that opens its page.
abstract final class DesktopNavIcons {
  // Sidebar rows, top to bottom.
  static const IconData search = Icons.search;
  static const IconData home = Icons.home_outlined;
  static const IconData events = Icons.event_outlined;
  static const IconData creators = Icons.ondemand_video_outlined;
  static const IconData rankings = Icons.groups_outlined;
  static const IconData library = Icons.menu_book_outlined;
  static const IconData prepare = Icons.person_search_outlined;
  static const IconData board = Icons.grid_4x4;
  static const IconData play = Icons.sports_esports_outlined;
  static const IconData premium = Icons.workspace_premium_outlined;
  static const IconData download = Icons.install_desktop_rounded;
  static const IconData settings = Icons.settings_outlined;
  static const IconData howToUse = Icons.help_outline;

  // Places opened from Home's Discovery grid and the command palette.
  static const IconData favorites = Icons.favorite_border_rounded;
  static const IconData countrymen = Icons.flag_outlined;
  static const IconData likes = Icons.favorite_border_rounded;
  static const IconData collections = Icons.auto_stories_outlined;
  static const IconData myProfile = Icons.account_circle_outlined;
  static const IconData repertoire = Icons.account_tree_outlined;

  /// [repertoire] as a small solid mark beside a move.
  static const IconData repertoireMark = Icons.account_tree_rounded;
  static const IconData reports = Icons.insights_outlined;
  static const IconData news = Icons.newspaper_outlined;
  static const IconData inbox = Icons.inbox_outlined;
  static const IconData miniatures = Icons.local_fire_department_outlined;

  // Pages opened from another page.
  static const IconData player = Icons.person_outline_rounded;
  static const IconData scoreCard = Icons.assignment_ind_outlined;
  static const IconData team = Icons.groups_2_outlined;
  static const IconData database = Icons.table_chart_outlined;
  static const IconData smartGames = Icons.sports_score_outlined;
  static const IconData headToHead = Icons.compare_arrows_outlined;
  static const IconData openingExplorer = Icons.explore_outlined;
  static const IconData boardEditor = Icons.brush_outlined;

  // chessever.com pages.
  static const IconData about = Icons.info_outline_rounded;
  static const IconData faq = Icons.quiz_outlined;
  static const IconData document = Icons.article_outlined;
  static const IconData apps = Icons.devices_outlined;
  static const IconData mobile = Icons.smartphone_outlined;
  static const IconData fideProfiles = Icons.badge_outlined;
  static const IconData openingTraining = Icons.school_outlined;
  static const IconData gameAnalysis = Icons.query_stats_rounded;
  static const IconData mcp = Icons.hub_outlined;
  static const IconData terminal = Icons.terminal_rounded;
  static const IconData alternative = Icons.swap_horiz_rounded;
  static const IconData learn = Icons.lightbulb_outline_rounded;
  static const IconData gift = Icons.card_giftcard_outlined;
}

/// The icon of a chessever.com page tab. [location] is the tab's address,
/// which names a position search (a site-page tab with no [page]).
IconData desktopSitePageIcon(SitePage? page, {Uri? location}) {
  if (page == null) {
    return isPositionSearchLocation(location)
        ? DesktopNavIcons.search
        : DesktopNavIcons.document;
  }
  return switch (page) {
    SitePage.about => DesktopNavIcons.about,
    SitePage.faq => DesktopNavIcons.faq,
    SitePage.privacy || SitePage.terms => DesktopNavIcons.document,
    SitePage.apps => DesktopNavIcons.apps,
    // The sidebar's download button opens the Desktop page.
    SitePage.desktop || SitePage.download => DesktopNavIcons.download,
    SitePage.mobile => DesktopNavIcons.mobile,
    SitePage.fidePlayerProfiles => DesktopNavIcons.fideProfiles,
    SitePage.openingTraining => DesktopNavIcons.openingTraining,
    SitePage.gameAnalysis => DesktopNavIcons.gameAnalysis,
    SitePage.mcpSetup => DesktopNavIcons.mcp,
    SitePage.tui => DesktopNavIcons.terminal,
    SitePage.followchessAlternative ||
    SitePage.chessbaseAlternative => DesktopNavIcons.alternative,
    // The sidebar's Creators row lights up for all three Watch pages.
    SitePage.watch ||
    SitePage.watchAbout ||
    SitePage.creators => DesktopNavIcons.creators,
    SitePage.learn => DesktopNavIcons.learn,
    SitePage.premium => DesktopNavIcons.premium,
    SitePage.gift => DesktopNavIcons.gift,
  };
}

/// The icon of a tab of [kind]. Site-page tabs pass their [page] and
/// [location]; see [desktopSitePageIcon].
IconData desktopTabIcon(TabKind kind, {SitePage? page, Uri? location}) {
  return switch (kind) {
    TabKind.tournaments || TabKind.calendar => DesktopNavIcons.home,
    TabKind.events ||
    TabKind.eventDetail ||
    TabKind.tournamentDetail => DesktopNavIcons.events,
    TabKind.watch => DesktopNavIcons.creators,
    TabKind.rankings => DesktopNavIcons.rankings,
    TabKind.library => DesktopNavIcons.library,
    TabKind.databaseWorkspace => DesktopNavIcons.database,
    TabKind.players => DesktopNavIcons.prepare,
    TabKind.board => DesktopNavIcons.board,
    TabKind.play => DesktopNavIcons.play,
    TabKind.settings || TabKind.boardSettings => DesktopNavIcons.settings,
    TabKind.howToUse => DesktopNavIcons.howToUse,
    TabKind.favorites => DesktopNavIcons.favorites,
    TabKind.countrymen => DesktopNavIcons.countrymen,
    TabKind.likes => DesktopNavIcons.likes,
    TabKind.collections ||
    TabKind.collectionWorkspace => DesktopNavIcons.collections,
    TabKind.referralContest ||
    TabKind.referrals ||
    TabKind.points ||
    TabKind.userProfile => DesktopNavIcons.myProfile,
    TabKind.repertoire => DesktopNavIcons.repertoire,
    TabKind.reports => DesktopNavIcons.reports,
    TabKind.news => DesktopNavIcons.news,
    TabKind.inbox => DesktopNavIcons.inbox,
    TabKind.playerProfile => DesktopNavIcons.player,
    TabKind.playerScoreCard => DesktopNavIcons.scoreCard,
    TabKind.teamScoreCard => DesktopNavIcons.team,
    TabKind.smartGames => DesktopNavIcons.smartGames,
    TabKind.headToHead => DesktopNavIcons.headToHead,
    TabKind.openingExplorer => DesktopNavIcons.openingExplorer,
    TabKind.boardEditor => DesktopNavIcons.boardEditor,
    TabKind.sitePage => desktopSitePageIcon(page, location: location),
  };
}
