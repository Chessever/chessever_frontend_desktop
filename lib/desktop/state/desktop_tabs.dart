import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_tab_event_page.dart';
import 'package:chessever/services/analytics/analytics_service.dart';

const int _maxRouteHistoryEntries = 50;

/// Stable identity for the landing view; never inserted into the tab list.
const desktopHomeTabId = 'tournaments-default';

/// The landing view as a tab. Home is never in [DesktopTabsState.tabs]; the
/// tab bar draws it as the strip's only chip while no tab is open, so the
/// strip is never empty (a first visit, or after the last tab closes).
const desktopHomeStripTab = DesktopTab(
  id: desktopHomeTabId,
  kind: TabKind.tournaments,
  title: 'Home',
  closable: false,
);

/// Opens the same global search as the shell's keyboard shortcut.
final desktopSearchRequestedProvider = StateProvider<bool>((ref) => false);

/// Explicit manual help intent, consumed by the shell's dialog host.
final desktopHelpRequestedProvider = StateProvider<bool>((ref) => false);

/// Identifier for the kind of content a tab hosts. Mapped 1:1 onto the
/// pre-existing `DesktopPane` enum and extended with the Chrome-style "new
/// tab" affordances (opening explorer, board editor, watch) the desktop
/// shell will land in subsequent passes.
enum TabKind {
  board,
  tournaments,

  /// A single tournament's detail (about / games / standings). The active
  /// tournament is read from `activeTournamentProvider`.
  tournamentDetail,
  smartGames,
  library,
  favorites,
  players,
  rankings,
  calendar,
  countrymen,
  settings,
  howToUse,
  openingExplorer,
  boardEditor,
  watch,

  /// A player's score card (mobile's `ScoreCardScreen`). Opened by tapping
  /// a player name on the board or in a roster. The focused player is
  /// stored per-tab via `playerScoreCardArgsProvider`.
  playerScoreCard,

  /// A player's full profile (mobile's `PlayerProfileScreen`). Reached
  /// from the score card's "View profile" affordance.
  playerProfile,

  /// Signed-in user's desktop player profile: avatar, rating curve,
  /// achievements, and game history.
  referrals,
  referralContest,
  points,
  userProfile,

  /// Mobile's `ChessBoardSettingsPage` — board theme, piece set, sound,
  /// auto-pin, etc. Reached from the desktop Settings pane.
  boardSettings,

  /// Play-vs-bot home. Setup screen (time control, engine, ELO, color) and
  /// — once a game is started — the active game view. Also hosts the local
  /// engine tournament browser. Spawned from the sidebar's Play entry and
  /// from the "Play from here" context action on any board view.
  play,

  /// reference-style opened database workspace: dense game table plus a
  /// selected-game board/notation preview. Per-tab source args live in the
  /// Library pane so multiple databases can be opened side-by-side.
  databaseWorkspace,

  /// A team's score card in a team event: roster, match history and
  /// performance sharing. The team and its event live per tab in
  /// `teamScoreCardByTabIdProvider`.
  teamScoreCard,

  /// The published collections catalog: annotated books and game sets that
  /// readers browse. Spawned from the sidebar's Collections entry.
  collections,

  /// One opened collection: its About, games and players. The collection
  /// lives per tab in `collectionWorkspaceArgsByTabIdProvider`.
  collectionWorkspace,

  /// Editorial messages shared with the phone Inbox.
  inbox,

  /// The community Likes ranking: the most liked games of a day, week, month
  /// or year, and the players in them (the phone's Discovery › Likes).
  likes,

  /// Chess news: the daily feed and partner stories, with a reader
  /// (the phone's Discovery › News).
  news,

  /// Annotated game reports: games with a published engine report
  /// (the phone's Discovery › Reports).
  reports,

  /// A chessever.com content page (About, FAQ, Privacy, Terms, marketing
  /// pages). The page lives per tab in `desktopSitePageByTabIdProvider`.
  sitePage,

  /// Head to Head: the score of two players or two countries, with the
  /// games behind it (the phone's Discovery › Head to Head).
  headToHead,

  /// The reader's Repertoire: saved openings and positions and their recent
  /// games (the phone's My Space › Repertoire). Appended last so existing
  /// tab kinds keep their order.
  repertoire,
  events,
  eventDetail,
}

extension TabKindLabel on TabKind {
  String get defaultTitle {
    switch (this) {
      case TabKind.inbox:
        return 'Inbox';
      case TabKind.board:
        return 'Board';
      case TabKind.tournaments:
        return 'Home';
      case TabKind.events:
        return 'Events';
      case TabKind.eventDetail:
        return 'Event';
      case TabKind.tournamentDetail:
        return 'Tournament';
      case TabKind.smartGames:
        return 'Games';
      case TabKind.library:
        return 'Library';
      case TabKind.favorites:
        return 'Favorites';
      case TabKind.players:
        return 'Prepare';
      case TabKind.rankings:
        return 'Rankings';
      case TabKind.calendar:
        return 'Calendar';
      case TabKind.countrymen:
        return 'Countrymen';
      case TabKind.settings:
        return 'Settings';
      case TabKind.howToUse:
        return 'How to use';
      case TabKind.openingExplorer:
        return 'Opening Explorer';
      case TabKind.boardEditor:
        return 'Board Editor';
      case TabKind.watch:
        return 'Watch';
      case TabKind.playerScoreCard:
        return 'Score Card';
      case TabKind.playerProfile:
        return 'Player';
      case TabKind.referralContest:
        return 'Referral contest';
      case TabKind.referrals:
        return 'Referral';
      case TabKind.points:
        return 'Gamification points';
      case TabKind.userProfile:
        return 'My profile';
      case TabKind.boardSettings:
        return 'Board Settings';
      case TabKind.play:
        return 'Play';
      case TabKind.databaseWorkspace:
        return 'Database';
      case TabKind.teamScoreCard:
        return 'Team';
      case TabKind.collections:
        return 'Collections';
      case TabKind.collectionWorkspace:
        return 'Collection';
      case TabKind.likes:
        return 'Likes';
      case TabKind.news:
        return 'News';
      case TabKind.reports:
        return 'Reports';
      case TabKind.sitePage:
        return 'ChessEver';
      case TabKind.headToHead:
        return 'Head to Head';
      case TabKind.repertoire:
        return 'Repertoire';
    }
  }
}

@immutable
class DesktopTabRoute {
  const DesktopTabRoute({
    required this.kind,
    required this.title,
    this.subtitle,
    this.page,
  });

  final TabKind kind;
  final String title;
  final String? subtitle;

  /// The event this history entry shows. Not part of the route's identity.
  final DesktopTabEventPage? page;

  factory DesktopTabRoute.fromTab(DesktopTab tab) {
    return DesktopTabRoute(
      kind: tab.kind,
      title: tab.title,
      subtitle: tab.subtitle,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DesktopTabRoute &&
            other.kind == kind &&
            other.title == title &&
            other.subtitle == subtitle;
  }

  @override
  int get hashCode => Object.hash(kind, title, subtitle);
}

@immutable
class DesktopTab {
  const DesktopTab({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle,
    this.closable = true,
    this.backHistory = const <DesktopTabRoute>[],
    this.forwardHistory = const <DesktopTabRoute>[],
  });

  final String id;
  final TabKind kind;
  final String title;
  final String? subtitle;

  /// Some tabs can be pinned by the shell and should not surface a close
  /// button. Ordinary user-created tabs keep Chrome-like close semantics.
  final bool closable;

  /// Per-tab route history. These stacks track shell-level route changes
  /// inside this tab only; tab activation/reordering does not touch them.
  final List<DesktopTabRoute> backHistory;
  final List<DesktopTabRoute> forwardHistory;

  DesktopTabRoute get route => DesktopTabRoute.fromTab(this);
  bool get canGoBack => backHistory.isNotEmpty;
  bool get canGoForward => forwardHistory.isNotEmpty;

  DesktopTab copyWith({String? title, String? subtitle}) {
    return DesktopTab(
      id: id,
      kind: kind,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      closable: closable,
      backHistory: backHistory,
      forwardHistory: forwardHistory,
    );
  }

  DesktopTab withRoute(
    DesktopTabRoute route, {
    required List<DesktopTabRoute> backHistory,
    required List<DesktopTabRoute> forwardHistory,
  }) {
    return DesktopTab(
      id: id,
      kind: route.kind,
      title: route.title,
      subtitle: route.subtitle,
      closable: closable,
      backHistory: backHistory,
      forwardHistory: forwardHistory,
    );
  }
}

@immutable
class DesktopTabsState {
  const DesktopTabsState({
    required this.tabs,
    required this.activeId,
    this.activationHistory = const <String>[],
  });

  final List<DesktopTab> tabs;
  final String? activeId;

  /// Most-recently-active tab ids, newest first, excluding [activeId]. This
  /// lets closing a tab return to the exact context the user came from rather
  /// than picking a strip neighbor that may be visually adjacent but unrelated.
  final List<String> activationHistory;

  bool get isHomeVisible => activeId == null || activeId == desktopHomeTabId;

  DesktopTab? get active {
    if (isHomeVisible) return desktopHomeStripTab;
    for (final t in tabs) {
      if (t.id == activeId) return t;
    }
    return null;
  }

  bool get canGoBack => active?.canGoBack ?? false;
  bool get canGoForward => active?.canGoForward ?? false;
}

class DesktopTabsNotifier extends StateNotifier<DesktopTabsState> {
  DesktopTabsNotifier([this._ref])
    : super(const DesktopTabsState(tabs: [], activeId: desktopHomeTabId));

  /// Reads the event a tab shows; absent in tests that build tabs alone.
  final Ref? _ref;

  bool _picking = false;

  /// Whether the active tab was picked as a tab (in the strip, the menu's list
  /// or with a tab shortcut). Otherwise a page opened, or one closed: many
  /// pages, such as a player's score card, open as a tab of their own without
  /// the viewer having asked for one.
  bool get activeTabWasPicked => _activeTabWasPicked;
  bool _activeTabWasPicked = false;

  @override
  set state(DesktopTabsState value) {
    if (value.activeId != super.state.activeId) _activeTabWasPicked = _picking;
    super.state = value;
  }

  DesktopTabRoute _leaving(DesktopTab tab) => DesktopTabRoute(
    kind: tab.kind,
    title: tab.title,
    subtitle: tab.subtitle,
    page: switch (_ref) {
      final ref? => DesktopTabEventPage.capture(ref, tab.id, tab.kind),
      null => null,
    },
  );

  // Before the tab changes, so its pane never draws the previous event.
  void _entering(String tabId, DesktopTabRoute route) {
    if (_ref case final ref?) route.page?.restore(ref, tabId);
  }

  /// Rewrites entries of a tab the reader may have moved away from, such as
  /// an event whose address was still being resolved.
  void updateHistory(
    String tabId,
    DesktopTabRoute Function(DesktopTabRoute) change,
  ) {
    state = DesktopTabsState(
      tabs: [
        for (final tab in state.tabs)
          if (tab.id == tabId)
            tab.withRoute(
              tab.route,
              backHistory: [for (final route in tab.backHistory) change(route)],
              forwardHistory: [
                for (final route in tab.forwardHistory) change(route),
              ],
            )
          else
            tab,
      ],
      activeId: state.activeId,
      activationHistory: state.activationHistory,
    );
  }

  /// Show the retained landing view without closing or reparenting any work.
  void showHome() {
    if (state.isHomeVisible) return;
    state = _stateWithActive(tabs: state.tabs, activeId: desktopHomeTabId);
  }

  DesktopTabsState get currentState => state;

  /// Whether the last close that took away the active tab let tab history
  /// pick the next one (a single [close]), rather than naming it (the pivot
  /// of [closeOthers] and [closeToTheRight]). Split view only steers focus
  /// in the first case.
  bool get lastCloseSuccessorFromHistory => _lastCloseSuccessorFromHistory;
  bool _lastCloseSuccessorFromHistory = false;

  static int _idCounter = 0;
  static String _nextId() => 'tab-${_idCounter++}';

  DesktopTabsState _stateWithActive({
    required List<DesktopTab> tabs,
    required String? activeId,
  }) {
    final previousActiveId = state.activeId;
    final validIds = tabs.map((tab) => tab.id).toSet();
    final history = <String>[
      if (previousActiveId != null &&
          previousActiveId != activeId &&
          validIds.contains(previousActiveId))
        previousActiveId,
      for (final id in state.activationHistory)
        if (id != activeId && id != previousActiveId && validIds.contains(id))
          id,
    ];
    return DesktopTabsState(
      tabs: tabs,
      activeId: activeId,
      activationHistory: history,
    );
  }

  /// Opens a tab of [kind]. If [reuseExisting] is true (default) and a tab of
  /// the same kind is already open, it's just activated rather than spawning
  /// a duplicate — matching what users expect from category browsers.
  /// Returns the id of the now-active tab so callers (e.g. the Tournaments
  /// pane) can stash per-tab metadata against it.
  ///
  /// When [focus] is false the new tab is appended to the strip but the
  /// currently active tab stays foregrounded — used for Cmd/Ctrl-click and
  /// middle-click background-tab opens.
  String open(
    TabKind kind, {
    String? title,
    String? subtitle,
    bool reuseExisting = true,
    bool focus = true,
  }) {
    if (kind == TabKind.tournaments ||
        kind == TabKind.calendar ||
        kind == TabKind.howToUse) {
      if (focus) showHome();
      return desktopHomeTabId;
    }
    if (reuseExisting) {
      for (final tab in state.tabs) {
        if (tab.kind == kind) {
          if (focus) {
            state = _stateWithActive(tabs: state.tabs, activeId: tab.id);
          }
          _trackTabEvent(
            'Desktop Tab Reused',
            tab,
            properties: {'focused': focus},
          );
          return tab.id;
        }
      }
    }
    final tab = DesktopTab(
      id: _nextId(),
      kind: kind,
      title: title ?? kind.defaultTitle,
      subtitle: subtitle,
    );
    final newTabs = [...state.tabs, tab];
    state =
        focus
            ? _stateWithActive(tabs: newTabs, activeId: tab.id)
            : DesktopTabsState(
              tabs: newTabs,
              activeId: state.activeId,
              activationHistory: state.activationHistory,
            );
    _trackTabEvent(
      'Desktop Tab Opened',
      tab,
      properties: {'focused': focus, 'tab_count': newTabs.length},
    );
    return tab.id;
  }

  /// Replace the *active* tab's route in-place (without changing its position
  /// in the strip or its id). Returns the id of the now-active tab, or `null`
  /// if there is no active tab to navigate. Used for route changes that belong
  /// inside an existing workspace tab; top-level sidebar destinations use
  /// [open] so they cannot overwrite the current tab.
  ///
  /// Note: per-tab metadata (player args, board-game args, tournament args)
  /// attached to the old route remains keyed by the tab id. Panes ignore
  /// metadata for other route kinds, and the shell's tab-close listener prunes
  /// those maps when tabs close.
  String? navigateActive(TabKind kind, {String? title, String? subtitle}) {
    if (kind == TabKind.tournaments ||
        kind == TabKind.calendar ||
        kind == TabKind.howToUse) {
      showHome();
      return desktopHomeTabId;
    }
    final activeId = state.activeId;
    final route = DesktopTabRoute(
      kind: kind,
      title: title ?? kind.defaultTitle,
      subtitle: subtitle,
    );
    if (activeId == null) {
      // No tab to navigate — fall back to opening one.
      // Home is not a tab. Allocate a workspace rather than reusing another
      // tab of this kind and replacing the game or work it already contains.
      return open(
        kind,
        title: route.title,
        subtitle: route.subtitle,
        reuseExisting: false,
      );
    }
    final idx = state.tabs.indexWhere((t) => t.id == activeId);
    if (idx < 0) {
      // Home is not a tab. Allocate a workspace rather than reusing another
      // tab of this kind and replacing the game or work it already contains.
      return open(
        kind,
        title: route.title,
        subtitle: route.subtitle,
        reuseExisting: false,
      );
    }
    final old = state.tabs[idx];
    if (old.kind == TabKind.howToUse && kind != TabKind.howToUse) {
      return open(kind, title: route.title, subtitle: route.subtitle);
    }
    if (old.route == route) {
      // Already showing this route — nothing to do.
      return activeId;
    }
    final replaced = old.withRoute(
      route,
      backHistory: _pushRoute(old.backHistory, _leaving(old)),
      forwardHistory: const <DesktopTabRoute>[],
    );
    final newTabs = [
      for (var i = 0; i < state.tabs.length; i++)
        if (i == idx) replaced else state.tabs[i],
    ];
    state = DesktopTabsState(
      tabs: newTabs,
      activeId: activeId,
      activationHistory: state.activationHistory,
    );
    _trackTabEvent(
      'Desktop Tab Navigated',
      replaced,
      properties: {'previous_kind': old.kind.name},
    );
    return activeId;
  }

  /// Restores an exact browser-history route without adding a shell-history
  /// entry. Page-specific providers are restored by the URL coordinator first.
  /// A resolved route can also update a background tab without focusing it.
  void restoreBrowserRoute(
    String tabId,
    DesktopTabRoute route, {
    bool activate = true,
  }) {
    if (route.kind == TabKind.tournaments ||
        route.kind == TabKind.calendar ||
        route.kind == TabKind.howToUse) {
      showHome();
      return;
    }
    if (!state.tabs.any((tab) => tab.id == tabId)) return;
    state = DesktopTabsState(
      tabs: [
        for (final tab in state.tabs)
          if (tab.id == tabId)
            tab.withRoute(
              route,
              backHistory: tab.backHistory,
              forwardHistory: tab.forwardHistory,
            )
          else
            tab,
      ],
      activeId: activate ? tabId : state.activeId,
      activationHistory: state.activationHistory,
    );
  }

  /// Move the active tab one shell route back, Chrome-style. No-op when the
  /// active tab has no back stack.
  void goBack() {
    final activeId = state.activeId;
    if (activeId == null) return;
    final idx = state.tabs.indexWhere((t) => t.id == activeId);
    if (idx < 0) return;
    final old = state.tabs[idx];
    if (old.backHistory.isEmpty) return;

    final previous = old.backHistory.last;
    final updated = old.withRoute(
      previous,
      backHistory: old.backHistory.sublist(0, old.backHistory.length - 1),
      forwardHistory: _pushRoute(old.forwardHistory, _leaving(old)),
    );
    _entering(activeId, previous);
    final newTabs = [
      for (var i = 0; i < state.tabs.length; i++)
        if (i == idx) updated else state.tabs[i],
    ];
    state = DesktopTabsState(
      tabs: newTabs,
      activeId: activeId,
      activationHistory: state.activationHistory,
    );
    _trackTabEvent(
      'Desktop Tab History Navigated',
      updated,
      properties: {'direction': 'back', 'previous_kind': old.kind.name},
    );
  }

  /// Move the active tab one shell route forward, Chrome-style. No-op when the
  /// active tab has no forward stack.
  void goForward() {
    final activeId = state.activeId;
    if (activeId == null) return;
    final idx = state.tabs.indexWhere((t) => t.id == activeId);
    if (idx < 0) return;
    final old = state.tabs[idx];
    if (old.forwardHistory.isEmpty) return;

    final next = old.forwardHistory.last;
    final updated = old.withRoute(
      next,
      backHistory: _pushRoute(old.backHistory, _leaving(old)),
      forwardHistory: old.forwardHistory.sublist(
        0,
        old.forwardHistory.length - 1,
      ),
    );
    _entering(activeId, next);
    final newTabs = [
      for (var i = 0; i < state.tabs.length; i++)
        if (i == idx) updated else state.tabs[i],
    ];
    state = DesktopTabsState(
      tabs: newTabs,
      activeId: activeId,
      activationHistory: state.activationHistory,
    );
    _trackTabEvent(
      'Desktop Tab History Navigated',
      updated,
      properties: {'direction': 'forward', 'previous_kind': old.kind.name},
    );
  }

  /// Brings the tab with [id] to the foreground. No-op if it doesn't exist.
  void activate(String id) {
    if (state.activeId == id) return;
    for (final tab in state.tabs) {
      if (tab.id == id) {
        state = _stateWithActive(tabs: state.tabs, activeId: id);
        _trackTabEvent('Desktop Tab Activated', tab);
        return;
      }
    }
  }

  /// [activate], for a tab the viewer picked themselves.
  void pick(String id) {
    _picking = true;
    try {
      activate(id);
    } finally {
      _picking = false;
    }
  }

  /// Activates the tab at a zero-based strip [index]. Kept as the underlying
  /// browser-style tab-index primitive even when the shell binds number keys
  /// to sidebar navigation.
  void activateAt(int index) {
    if (index < 0 || index >= state.tabs.length) return;
    pick(state.tabs[index].id);
  }

  /// Activates the last tab in the strip. Mirrors Chrome's `Cmd/Ctrl+9`.
  void activateLast() {
    if (state.tabs.isEmpty) return;
    pick(state.tabs.last.id);
  }

  /// Cycles to the next tab, wrapping at the end. Mirrors `Ctrl+Tab` and
  /// Chrome's bracket shortcuts.
  void activateNext() {
    if (state.isHomeVisible) {
      if (state.tabs.isNotEmpty) pick(state.tabs.first.id);
      return;
    }
    final activeId = state.activeId;
    if (state.tabs.isEmpty || activeId == null) return;
    final idx = state.tabs.indexWhere((t) => t.id == activeId);
    if (idx < 0) return;
    pick(state.tabs[(idx + 1) % state.tabs.length].id);
  }

  /// Cycles to the previous tab, wrapping at the start.
  void activatePrevious() {
    if (state.isHomeVisible) {
      if (state.tabs.isNotEmpty) pick(state.tabs.last.id);
      return;
    }
    final activeId = state.activeId;
    if (state.tabs.isEmpty || activeId == null) return;
    final idx = state.tabs.indexWhere((t) => t.id == activeId);
    if (idx < 0) return;
    pick(state.tabs[(idx - 1 + state.tabs.length) % state.tabs.length].id);
  }

  /// Closes the tab with [id]. Pinned tabs (closable == false) are ignored.
  /// When the active tab closes, returns to the most recently active remaining
  /// tab. If there is no activation history, falls back to strip-neighbor
  /// browser semantics.
  void close(String id) {
    final idx = state.tabs.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final tab = state.tabs[idx];
    if (!tab.closable) return;
    _lastCloseSuccessorFromHistory = true;

    final remaining = [
      for (var i = 0; i < state.tabs.length; i++)
        if (i != idx) state.tabs[i],
    ];

    String? newActive = state.activeId;
    if (state.activeId == id) {
      final validRemainingIds = remaining.map((tab) => tab.id).toSet();
      newActive = state.activationHistory.firstWhere(
        validRemainingIds.contains,
        orElse: () {
          if (remaining.isEmpty) return '';
          if (idx < remaining.length) return remaining[idx].id;
          return remaining.last.id;
        },
      );
      if (newActive.isEmpty) newActive = desktopHomeTabId;
    }

    state = DesktopTabsState(
      tabs: remaining,
      activeId: newActive,
      activationHistory: [
        for (final historyId in state.activationHistory)
          if (historyId != id && historyId != newActive) historyId,
      ],
    );
    _trackTabEvent(
      'Desktop Tab Closed',
      tab,
      properties: {'remaining_tab_count': remaining.length},
    );
  }

  /// Close every closable tab *except* [keepId]. Mirrors Chrome's
  /// "Close other tabs" context-menu action.
  void closeOthers(String keepId) {
    _lastCloseSuccessorFromHistory = false;
    final previousTabs = state.tabs;
    final keep = <DesktopTab>[
      for (final t in previousTabs)
        if (t.id == keepId || !t.closable) t,
    ];
    if (keep.length == previousTabs.length) return;
    final activeStillExists =
        state.isHomeVisible || keep.any((t) => t.id == state.activeId);
    final keptIds = keep.map((tab) => tab.id).toSet();
    final nextActiveId = activeStillExists ? state.activeId : keepId;
    state = DesktopTabsState(
      tabs: keep,
      activeId: nextActiveId,
      activationHistory: [
        for (final id in state.activationHistory)
          if (id != nextActiveId && keptIds.contains(id)) id,
      ],
    );
    _trackTabEvent(
      'Desktop Tabs Bulk Closed',
      previousTabs.firstWhere((tab) => tab.id == keepId),
      properties: {
        'action': 'close_others',
        'closed_count': previousTabs.length - keep.length,
      },
    );
  }

  /// Close every closable tab on the right of [pivotId]. Mirrors Chrome's
  /// "Close tabs to the right" action.
  void closeToTheRight(String pivotId) {
    _lastCloseSuccessorFromHistory = false;
    final previousTabs = state.tabs;
    final idx = previousTabs.indexWhere((t) => t.id == pivotId);
    if (idx < 0) return;
    final keep = <DesktopTab>[
      for (var i = 0; i < previousTabs.length; i++)
        if (i <= idx || !previousTabs[i].closable) previousTabs[i],
    ];
    if (keep.length == previousTabs.length) return;
    final activeStillExists =
        state.isHomeVisible || keep.any((t) => t.id == state.activeId);
    final keptIds = keep.map((tab) => tab.id).toSet();
    final nextActiveId = activeStillExists ? state.activeId : pivotId;
    state = DesktopTabsState(
      tabs: keep,
      activeId: nextActiveId,
      activationHistory: [
        for (final id in state.activationHistory)
          if (id != nextActiveId && keptIds.contains(id)) id,
      ],
    );
    _trackTabEvent(
      'Desktop Tabs Bulk Closed',
      previousTabs.firstWhere((tab) => tab.id == pivotId),
      properties: {
        'action': 'close_to_right',
        'closed_count': previousTabs.length - keep.length,
      },
    );
  }

  /// Reorder a tab. ReorderableListView semantics — Flutter passes a
  /// pre-removal drop index for [newIndex], so we adjust when moving forward.
  void reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final tabs = List<DesktopTab>.of(state.tabs);
    if (oldIndex < 0 || oldIndex >= tabs.length) return;
    final adjusted = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (adjusted < 0 || adjusted > tabs.length - 1) return;
    final moved = tabs.removeAt(oldIndex);
    tabs.insert(adjusted, moved);
    state = DesktopTabsState(
      tabs: tabs,
      activeId: state.activeId,
      activationHistory: state.activationHistory,
    );
    _trackTabEvent(
      'Desktop Tab Reordered',
      moved,
      properties: {'old_index': oldIndex, 'new_index': adjusted},
    );
  }

  /// Update the visible label of an existing tab (e.g. when a Board tab
  /// loads a specific game and wants to show "Carlsen — Nepo, R5").
  void rename(String id, {String? title, String? subtitle}) {
    final idx = state.tabs.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final updated = state.tabs[idx].copyWith(title: title, subtitle: subtitle);
    final newTabs = [
      for (var i = 0; i < state.tabs.length; i++)
        if (i == idx) updated else state.tabs[i],
    ];
    state = DesktopTabsState(
      tabs: newTabs,
      activeId: state.activeId,
      activationHistory: state.activationHistory,
    );
  }
}

void _trackTabEvent(
  String eventName,
  DesktopTab tab, {
  Map<String, Object?> properties = const <String, Object?>{},
}) {
  AnalyticsService.instance.trackEventDetached(
    eventName,
    properties: {
      'tab_kind': tab.kind.name,
      'closable': tab.closable,
      ...properties,
    },
  );
}

List<DesktopTabRoute> _pushRoute(
  List<DesktopTabRoute> stack,
  DesktopTabRoute route,
) {
  if (stack.isNotEmpty && stack.last == route) {
    return route.page == null
        ? stack
        : [...stack.take(stack.length - 1), route];
  }
  if (stack.length >= _maxRouteHistoryEntries) {
    return <DesktopTabRoute>[
      ...stack.skip(stack.length - _maxRouteHistoryEntries + 1),
      route,
    ];
  }
  return <DesktopTabRoute>[...stack, route];
}

final desktopTabsProvider =
    StateNotifierProvider<DesktopTabsNotifier, DesktopTabsState>(
      DesktopTabsNotifier.new,
    );

/// Convenience derived view of "what kind is the active tab". Lets the rest
/// of the app keep talking in terms of the original `DesktopPane`-style enum
/// even after the shell switched to a tab model.
final activeTabKindProvider = Provider<TabKind?>((ref) {
  final state = ref.watch(desktopTabsProvider);
  return state.active?.kind;
});
