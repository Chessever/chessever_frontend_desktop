import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

// A browser tab left open for a long time moves to the newest website build by
// itself: when the reader comes back and goes to another page, that page is
// loaded with a reload. web_auto_update_browser.dart watches the page and
// reloads it; the rules are here, so they can be tested without a browser.

/// How long the browser tab must have been hidden first.
const webAutoUpdateHiddenFor = Duration(minutes: 10);

/// How long after the reader is back a page change may still reload.
const webAutoUpdateWithin = Duration(minutes: 10);

/// An in-app tab, as far as a reload is concerned. [fresh]: this page change
/// opened it. [changed]: it has its own Back entries or a view the reader
/// picked, which its address leaves out.
typedef WebOpenTab =
    ({
      String id,
      TabKind kind,
      String address,
      String title,
      bool fresh,
      bool changed,
    });

/// What the page holds at the moment it might reload.
@immutable
class WebPageWork {
  const WebPageWork({
    this.tabs = const [],
    this.boardWork = false,
    this.streamPlaying = false,
    this.dialogOpen = false,
    this.typedText = false,
    this.scrolledPage = false,
    this.homeChanged = false,
    this.jobRunning = false,
    this.chatInUse = false,
    this.accountStep = false,
    this.unsavedFiles = false,
    this.sending = false,
  });

  final List<WebOpenTab> tabs;

  /// Analysis kept for a board that Back would show again.
  final bool boardWork;
  final bool streamPlaying;
  final bool dialogOpen;
  final bool typedText;

  /// A page away from its top: the position would not come back.
  final bool scrolledPage;

  /// Home shows another list than For you, or a filtered one.
  final bool homeChanged;

  /// An import, export or upload.
  final bool jobRunning;
  final bool chatInUse;

  /// A sign-in or purchase.
  final bool accountStep;

  /// This browser tab does not keep its files (a second tab of the app, a
  /// private window, a full disk): they are gone once the page reloads.
  final bool unsavedFiles;

  /// Something sent before the page change, such as a like, has no answer yet.
  final bool sending;
}

/// Why reloading now would lose something, or null when everything returns.
///
/// Tabs are an allowlist: only a page its address describes completely comes
/// back as it was. Boards never are (the position, the game list and the
/// analysis are not in the address), nor is a game against the engine.
String? webReloadBlocker(WebPageWork work) {
  if (work.boardWork) return 'analysis';
  if (work.streamPlaying) return 'stream';
  if (work.dialogOpen) return 'dialog';
  if (work.typedText) return 'text';
  if (work.jobRunning) return 'job';
  if (work.chatInUse) return 'chat';
  if (work.accountStep) return 'account';
  if (work.unsavedFiles) return 'files';
  if (work.sending) return 'sending';
  if (work.homeChanged) return 'home';
  final pages = <String>{};
  for (final tab in work.tabs) {
    final page = _pageOf(tab);
    if (page == null) return 'tab ${tab.kind.name}';
    // Opening the second address would reuse the first tab.
    if (!pages.add(page)) return 'same page twice';
    if (tab.changed) return 'tab changed';
  }
  if (work.scrolledPage) return 'scroll';
  return null;
}

/// The page [tab]'s address opens again, or null when it opens another page
/// or drops part of this one.
String? _pageOf(WebOpenTab tab) {
  final uri = Uri.tryParse(tab.address);
  if (uri == null) return null;
  switch (tab.kind) {
    // These keep choices of their own (the order, a group, a filter), so only
    // as the page being opened.
    case TabKind.events when tab.fresh:
      return webEventFilters(uri) == null && legacyEventDirectory(uri) != null
          ? 'events'
          : null;
    case TabKind.eventDetail:
      final event = parseEventLocation(uri);
      return event == null ? null : 'event ${event.slug}';
    case TabKind.rankings when tab.fresh:
      final rankings = parseRankingsLocation(uri);
      return rankings == null || rankings.page == RankingsPage.memorial
          ? null
          : 'rankings';
    case TabKind.news when tab.fresh:
      return NewsLink.fromAppLocation(uri) == null ? null : 'news';
    case TabKind.sitePage:
      if (isPositionSearchLocation(uri)) return null;
      final page = SitePage.ofPath(uri.path);
      return page == null || _workingSitePages.contains(page)
          ? null
          : 'site ${page.path}';
    default:
      return null;
  }
}

/// Site pages with a player, a purchase or their own controls.
const _workingSitePages = {
  SitePage.watch,
  SitePage.creators,
  SitePage.premium,
  SitePage.gift,
};

/// What the reloaded page needs to look as it did.
@immutable
class WebReloadHandoff {
  const WebReloadHandoff({
    required this.version,
    required this.savedAt,
    this.address = '',
    this.tabs = const [],
    this.active = -1,
    this.recent = const [],
    this.historyIndex = 0,
    this.homePage,
  });

  /// The build the page reloads for: it never reloads for it again.
  final String version;
  final DateTime savedAt;

  /// The page asked for. The reader may have gone elsewhere meanwhile.
  final String address;
  final List<({String address, String title})> tabs;

  /// Index in [tabs] of the page shown; -1 is Home.
  final int active;

  /// Indexes of the tabs shown before it, latest first.
  final List<int> recent;

  /// This page's place among the browser's Back entries.
  final int historyIndex;
  final String? homePage;

  String encode() => jsonEncode({
    'version': version,
    'savedAt': savedAt.millisecondsSinceEpoch,
    'address': address,
    'tabs': [
      for (final tab in tabs) {'address': tab.address, 'title': tab.title},
    ],
    'active': active,
    'recent': recent,
    'historyIndex': historyIndex,
    'homePage': homePage,
  });

  static WebReloadHandoff? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return WebReloadHandoff(
        version: json['version'] as String,
        savedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['savedAt'] as num).toInt(),
        ),
        address: json['address'] as String,
        tabs: [
          for (final tab in json['tabs'] as List)
            (
              address: (tab as Map)['address'] as String,
              title: tab['title'] as String,
            ),
        ],
        active: (json['active'] as num).toInt(),
        recent: [
          for (final index in json['recent'] as List) (index as num).toInt(),
        ],
        historyIndex: (json['historyIndex'] as num).toInt(),
        homePage: json['homePage'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
