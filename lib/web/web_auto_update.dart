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

/// A click this soon before the one that changed the page may have started
/// something, a like for example, so the reload waits for a calmer moment.
const webAutoUpdateCalm = Duration(seconds: 4);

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
    this.activeId,
    this.boardOpen = false,
    this.unsavedMoves = false,
    this.drawings = false,
    this.gameWithoutAddress = false,
    this.editorPosition = false,
    this.engineGame = false,
    this.floatingBoard = false,
    this.streamPlaying = false,
    this.dialogOpen = false,
    this.typedText = false,
    this.scrolledPage = false,
    this.homeChanged = false,
    this.jobRunning = false,
    this.chatInUse = false,
    this.chatDraft = false,
    this.accountStep = false,
    this.unsavedFiles = false,
    this.filesOnlyHere = false,
    this.sending = false,
    this.clickedBefore = false,
  });

  final List<WebOpenTab> tabs;
  final String? activeId;

  /// Any board in an open tab, or one that Back would show again.
  final bool boardOpen;

  /// Moves or notes on a board that are saved nowhere.
  final bool unsavedMoves;
  final bool drawings;

  /// A pasted game, or one from a collection or database, without unsaved
  /// moves: the address of its board opens an empty one.
  final bool gameWithoutAddress;

  /// A position set up in the board editor.
  final bool editorPosition;

  /// A game against the engine that is not over.
  final bool engineGame;

  /// A board in its own small window.
  final bool floatingBoard;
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

  /// A message to Botvinnik not sent, or still being answered.
  final bool chatDraft;

  /// A sign-in or purchase.
  final bool accountStep;

  /// This browser tab does not keep its files (a second tab of the app, a
  /// private window, a full disk): they are gone once the page reloads.
  final bool unsavedFiles;

  /// The same, and the reader has added or changed files here.
  final bool filesOnlyHere;

  /// Something the reader did, such as a like, is not saved yet.
  final bool sending;

  /// The reader clicked or typed something else within [webAutoUpdateCalm].
  final bool clickedBefore;
}

/// Why reloading now would lose something, or null when everything returns.
///
/// Tabs are an allowlist: only a page its address describes completely comes
/// back as it was. Boards never are (the position, the game list and the
/// analysis are not in the address), nor is a game against the engine.
String? webReloadBlocker(WebPageWork work) {
  if (work.boardOpen || work.unsavedMoves || work.engineGame) return 'board';
  if (work.drawings || work.editorPosition) return 'board';
  if (work.floatingBoard) return 'floating board';
  if (work.streamPlaying) return 'stream';
  if (work.dialogOpen) return 'dialog';
  if (work.typedText) return 'text';
  if (work.jobRunning) return 'job';
  if (work.chatInUse || work.chatDraft) return 'chat';
  if (work.accountStep) return 'account';
  if (work.unsavedFiles) return 'files';
  if (work.sending) return 'sending';
  if (work.clickedBefore) return 'recent click';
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

/// What the Update button would throw away, each as one plain sentence. Empty
/// when nothing would be lost: then it reloads without a question.
List<String> webReloadLosses(WebPageWork work) => [
  if (work.unsavedMoves) 'You have unsaved moves on a board.',
  if (work.gameWithoutAddress) 'The game on your board will not come back.',
  if (work.drawings) 'Arrows you drew on a board will be gone.',
  if (work.editorPosition) 'The position in your board editor will be gone.',
  if (work.filesOnlyHere)
    'Databases you added in this browser tab are not saved and will be gone.',
  if (work.engineGame) 'Your game against the computer will end.',
  if (work.floatingBoard) 'Your floating board will close.',
  if (work.jobRunning) 'An import is still running.',
  if (work.sending) 'Your last change is still being saved.',
  if (work.accountStep) 'Your sign-in or purchase is not finished.',
  if (work.typedText || work.chatDraft) 'Text you typed will be gone.',
  if (work.streamPlaying) 'The video will stop.',
  if (webReturningTabs(work).length < work.tabs.length)
    'Some of your open tabs will close.',
];

/// The tabs a reload for the Update button brings back: the one shown, which
/// the address bar names, and every other whose address is enough.
List<WebOpenTab> webReturningTabs(WebPageWork work) {
  final pages = <String>{
    for (final tab in work.tabs)
      if (tab.id == work.activeId)
        if (_pageOf(tab, view: false) case final page?) page,
  };
  return [
    for (final tab in work.tabs)
      if (tab.id == work.activeId ||
          switch (_pageOf(tab, view: false)) {
            final page? => pages.add(page),
            null => false,
          })
        tab,
  ];
}

/// The page [tab]'s address opens again, or null when it opens another page
/// or drops part of this one.
///
/// Some pages keep choices of their own (the order, a group, a filter). With
/// [view] those count too, so only the page being opened qualifies.
String? _pageOf(WebOpenTab tab, {bool view = true}) {
  final whole = tab.fresh || !view;
  final uri = Uri.tryParse(tab.address);
  if (uri == null) return null;
  switch (tab.kind) {
    case TabKind.events when whole:
      return webEventFilters(uri) == null && legacyEventDirectory(uri) != null
          ? 'events'
          : null;
    case TabKind.eventDetail:
      final event = parseEventLocation(uri);
      return event == null ? null : 'event ${event.slug}';
    case TabKind.rankings when whole:
      final rankings = parseRankingsLocation(uri);
      return rankings == null ||
              rankings.page == RankingsPage.memorial ||
              rankings.page.isHistory
          ? null
          : 'rankings';
    case TabKind.news when whole:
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
