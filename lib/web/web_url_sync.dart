import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' show Size;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/state/web_arrival.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_analytics_navigation.dart';
import 'package:chessever/web/web_auto_update_browser.dart';
import 'package:chessever/web/web_update_question.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/desktop_build_identity.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show phoneHomePageProvider;
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart'
    show collectionWorkspaceArgsByTabIdProvider;
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';

class _HistoryPage {
  const _HistoryPage(
    this.tabId,
    this.kind,
    this.path,
    this.workspaceStart,
    this.workspace,
    this.board,
    this.restore, {
    this.provisionalGroup,
  });
  final String? tabId;
  final TabKind? kind;
  final String path;
  final int workspaceStart;
  final (TabKind, String)? workspace;
  final ({String? game, String? selection})? board;
  final void Function() restore;

  /// The group of an event opened from Home before its canonical address
  /// was known. Its captured state waits on a resolution that may no
  /// longer run, so a revisit returns to the tab that still holds that
  /// event, or reopens the address, instead of restoring that state.
  final String? provisionalGroup;
  bool get provisional => provisionalGroup != null;
}

/// Owns browser navigation for the shared desktop shell. Flutter's Navigator
/// URL reporting stays disabled, so it cannot overwrite these addresses.
///
/// Paths held here are app paths. The address bar carries them under the
/// page's mount ('/' on app.chessever.com, '/webapp/' on chessever.com), so the
/// conversion happens only where this reads or writes `location`/`history`.
class WebUrlSync {
  WebUrlSync._();

  static ProviderSubscription<String>? _location;
  static ProviderContainer? _container;
  static ProviderSubscription<({String id, bool userSelected})?>? _round;
  static Future<void> _restores = Future<void>.value();
  static JSFunction? _onPopState;
  static final Map<int, _HistoryPage> _pages = {};
  static bool _restoring = false;
  static bool _scheduled = false;
  static Timer? _workspaceBackPending;
  static int _index = 0;
  static int _generation = 0;
  static String? _pinnedTab;
  static String? _pinnedPath;
  static String? _pinnedGeneratedPath;
  static String _mount = '/';
  static WebAutoUpdate? _autoUpdate;

  /// Closes the open overlay (the global search) that owns a Back entry.
  static void Function()? _overlayClose;

  /// The browser sits on the overlay's own entry, pushed over the page's.
  static bool _overlayEntry = false;

  /// This class went Back to drop a closed overlay's entry.
  static bool _overlayBackPending = false;

  /// Gives an overlay its own Back entry, at the page's address, so browser
  /// and Android Back close it before leaving the page beneath. A route
  /// change while it is open closes it too. [closeOverlay] with the same
  /// [close] releases it.
  static void openOverlay(void Function() close) {
    _overlayClose = close;
    _pushOverlayEntry();
  }

  /// The overlay closed itself. Its entry is dropped unless the choice that
  /// closed it navigates, which takes the entry over as the next page.
  static void closeOverlay(void Function() close) {
    if (!identical(_overlayClose, close)) return;
    _overlayClose = null;
    if (!_overlayEntry) return;
    final generation = _generation;
    // After the navigation's own microtask has replaced the entry.
    Timer.run(() {
      if (generation != _generation ||
          !_overlayEntry ||
          _overlayClose != null) {
        return;
      }
      _overlayEntry = false;
      _overlayBackPending = true;
      web.window.history.back();
    });
  }

  static void _pushOverlayEntry() {
    if (_overlayClose == null ||
        _overlayEntry ||
        _onPopState == null ||
        _restoring) {
      return;
    }
    _overlayEntry = true;
    web.window.history.pushState(
      _entryState(overlay: true),
      '',
      web.window.location.href,
    );
  }

  static void _dismissOverlay() {
    final close = _overlayClose;
    _overlayClose = null;
    close?.call();
  }

  static int? _stateIndex(JSAny? state) {
    final decoded = state?.dartify();
    final index =
        decoded is Map && decoded['chessever'] == true
            ? decoded['index']
            : null;
    return index is num ? index.toInt() : null;
  }

  /// Return from the current workspace using the browser entries we own.
  /// Browser Back and Forward keep sections, filters and game changes.
  /// Wide layouts also keep individual positions.
  /// The compact header returns to the preceding workspace in one tap.
  static bool goBackFromWorkspace() {
    final container = _container;
    if (_onPopState == null || container == null) return false;
    if (_restoring || _workspaceBackPending != null) return true;
    final target = (_pages[_index]?.workspaceStart ?? _index) - 1;
    if (target < 0) return false;
    // Browser traversal is asynchronous. Ignore a second press until
    // popstate, with a timeout if the browser suppresses the traversal.
    _workspaceBackPending = Timer(
      const Duration(milliseconds: 800),
      () => _workspaceBackPending = null,
    );
    web.window.history.go(target - _index);
    return true;
  }

  static bool _waitingForEvent(ProviderContainer container) {
    final tab = container.read(desktopTabsProvider).active;
    return tab?.kind == TabKind.eventDetail &&
        container.read(eventPreviewByTabProvider)[tab!.id]?.opening != null;
  }

  static bool _isBoardPath(String location) {
    final path = Uri.parse(location).path;
    return path == '/analysis' ||
        path.startsWith('/games/') && path != '/games/search';
  }

  static bool _isEventsPath(String location) {
    final kind = Uri.parse(location).pathSegments.firstOrNull;
    return kind == 'events';
  }

  static bool _usesCanonicalPath(String location) {
    final uri = Uri.parse(location);
    return _isEventsPath(location) ||
        _isReportsPath(uri) ||
        isPreparePath(uri) ||
        isPositionSearchLocation(uri) ||
        parseRankingsLocation(uri) != null ||
        SitePage.ofPath(uri.path) != null ||
        NewsLink.fromAppLocation(uri) != null;
  }

  static bool _isReportsPath(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final root =
        segments.firstOrNull == 'app'
            ? segments.elementAtOrNull(1)
            : segments.firstOrNull;
    return root == 'reports';
  }

  static String _browserPath() {
    final location = web.window.location;
    final path = webAppPath('${location.pathname}${location.search}', _mount);
    return _usesCanonicalPath(path) ? '$path${location.hash}' : path;
  }

  static Uri _currentUri() =>
      webAppUri(Uri.parse(web.window.location.href), _mount);

  /// An arrival at one of Home's addresses selects that phone Home page
  /// (`/discovery` opens Discovery, not the Today feed).
  static void _selectHomePage(ProviderContainer container, Uri uri) {
    final page = desktopWebHomePage(uri);
    if (page == null) return;
    container.read(phoneHomePageProvider.notifier).state = page;
  }

  static void _pin(ProviderContainer container, String path) {
    _pinnedTab = container.read(desktopTabsProvider).activeId;
    _pinnedPath = path;
    _pinnedGeneratedPath = container.read(desktopWebLocationProvider);
  }

  static String _target(ProviderContainer container) {
    final generated = container.read(desktopWebLocationProvider);
    if (_pinnedTab == container.read(desktopTabsProvider).activeId &&
        generated == _pinnedGeneratedPath &&
        _pinnedPath != null) {
      return _pinnedPath!;
    }
    _pinnedTab = _pinnedPath = _pinnedGeneratedPath = null;
    return generated;
  }

  static ({String? game, String? selection})? _boardIdentity(
    ProviderContainer container,
  ) {
    final tab = container.read(desktopTabsProvider).active;
    if (tab == null || tab.kind != TabKind.board) return null;
    final args = container.read(boardTabGameArgsByTabIdProvider)[tab.id];
    return (
      game: args?.gameId ?? args?.sourceGame?.gameId,
      selection: args?.gameListSelectedId,
    );
  }

  static Size _viewport() =>
      Size(web.window.innerWidth.toDouble(), web.window.innerHeight.toDouble());

  static _HistoryPage _capture(
    ProviderContainer container,
    String path,
    int workspaceStart, {
    _HistoryPage? previous,
  }) {
    final tabs = container.read(desktopTabsProvider);
    final kind = tabs.active?.kind;
    final waiting = _waitingForEvent(container);
    final id = switch (kind) {
      // While an event resolves, a location the tab still holds belongs to
      // the event before it.
      TabKind.eventDetail =>
        container
                .read(eventPreviewByTabProvider)[tabs.activeId]
                ?.opening
                ?.groupId ??
            switch (container.read(eventLocationByTabProvider)[tabs.activeId]) {
              // Editions of a series are separate workspaces.
              final event? => '${event.slug}?${event.edition ?? ''}',
              null => null,
            },
      TabKind.tournamentDetail =>
        container.read(tournamentByTabIdProvider)[tabs.activeId]?.id,
      TabKind.collectionWorkspace =>
        container
            .read(collectionWorkspaceArgsByTabIdProvider)[tabs.activeId]
            ?.slug,
      TabKind.players => tabs.active?.subtitle,
      TabKind.likes || TabKind.reports => tabs.activeId,
      _ => null,
    };
    // Group sections and filters for the header's Back action. A tab may
    // be reused for another event or book, which starts its own workspace.
    final workspace = kind != null && id != null ? (kind, id) : null;
    final continues =
        previous != null &&
        previous.tabId == tabs.activeId &&
        ((workspace != null && workspace == previous.workspace) ||
            (_isBoardPath(previous.path) && _isBoardPath(path)));
    return _HistoryPage(
      tabs.activeId,
      kind,
      path,
      continues ? previous.workspaceStart : workspaceStart,
      workspace,
      _boardIdentity(container),
      captureDesktopWebPage(container),
      provisionalGroup:
          waiting
              ? container
                  .read(eventPreviewByTabProvider)[tabs.activeId]
                  ?.opening
                  ?.groupId
              : null,
    );
  }

  static final _analytics = WebAnalyticsNavigation();
  static ProviderSubscription<String?>? _activeTab;
  static ProviderSubscription<TabKind?>? _activeKind;

  static void _trackNavigation(
    ProviderContainer container, {
    bool silent = false,
  }) {
    _analytics.record(
      tab: container.read(desktopTabsProvider).activeId,
      board: _boardIdentity(container),
      silent: silent,
    );
  }

  static JSAny? _entryState({bool overlay = false}) =>
      {
        'chessever': true,
        'index': _index,
        'workspaceStart': _pages[_index]?.workspaceStart ?? _index,
        if (overlay) 'overlay': true,
      }.jsify();

  static void _stamp(
    String path, {
    required bool replace,
    bool overlay = false,
  }) {
    final state = _entryState(overlay: overlay);
    final url = webBrowserPath(path, _mount);
    if (replace) {
      web.window.history.replaceState(state, '', url);
    } else {
      web.window.history.pushState(state, '', url);
    }
    // The page's own title goes along: web/home_seo.js clears the first
    // page's metadata here, and Flutter rewrites only a title that changed.
    final title = _container?.read(desktopPageTitleProvider);
    final appName = DesktopBuildIdentity.current.displayName;
    web.window.dispatchEvent(
      web.CustomEvent(
        'chessever-location',
        web.CustomEventInit(
          detail: (title == null ? appName : '$title | $appName').toJS,
        ),
      ),
    );
    if (_container case final container? when !overlay) {
      _autoUpdate?.pageChanged(
        moved: !replace,
        settled: !_waitingForEvent(container),
      );
    }
  }

  /// A board that Back would show again, with whatever was analysed on it.
  static bool _boardInHistory() {
    final container = _container;
    if (container == null) return true;
    final open = {
      for (final tab in container.read(desktopTabsProvider).tabs) tab.id,
    };
    return _pages.values.any(
      (page) => page.kind == TabKind.board && open.contains(page.tabId),
    );
  }

  /// Opens the tabs a page had before it reloaded for a new build, in order.
  static Future<void> _reopen(
    ProviderContainer container,
    List<({String address, String title})> tabs,
    Map<int, String> ids,
    int from,
  ) async {
    for (final (offset, tab) in tabs.indexed) {
      final before = {
        for (final open in container.read(desktopTabsProvider).tabs) open.id,
      };
      try {
        await openDesktopWebLocation(Uri.parse(tab.address), container);
      } catch (_) {
        // One tab that cannot open must not hold back the page asked for.
      }
      final opened = container.read(desktopTabsProvider).activeId;
      if (opened == null || before.contains(opened)) continue;
      ids[from + offset] = opened;
      container
          .read(desktopTabsProvider.notifier)
          .rename(opened, title: tab.title);
    }
  }

  static Future<void> start(
    ProviderContainer container, {
    Size Function() viewport = _viewport,
  }) async {
    stop();
    final generation = _generation;
    _index = 0;
    _pages.clear();
    _restoring = true;
    _mount = webMountPath;
    final arrival = _currentUri();
    final handoff = WebAutoUpdate.take();
    final reopened = <int, String>{};
    // The reader may have gone somewhere else while the page was reloading:
    // that page then comes after the tabs, at its own place in the history.
    final asAsked = handoff?.address == web.window.location.href;
    final before = asAsked ? handoff!.active : handoff?.tabs.length ?? 0;
    if (handoff != null) {
      _index =
          asAsked
              ? handoff.historyIndex
              : _stateIndex(web.window.history.state) ??
                  handoff.historyIndex + 1;
    }
    try {
      if (handoff != null) {
        WebAutoUpdate.restoreHome(container, handoff);
        if (before > 0) {
          await _reopen(
            container,
            handoff.tabs.sublist(0, before),
            reopened,
            0,
          );
        }
      }
      _selectHomePage(container, arrival);
      if (await openDesktopWebLocation(
            arrival,
            container,
            directEntry: handoff == null,
          ) &&
          // A retired address takes the address of the page shown instead.
          !isRetiredWebLocation(arrival) &&
          // A shared Prepare link can open the public player.
          !isPreparePath(arrival) &&
          (arrival.path != '/' ||
              arrival.host == chesseverComHost && _mount == '/') &&
          !_usesCanonicalPath(container.read(desktopWebLocationProvider))) {
        _pin(
          container,
          arrival.hasQuery ? '${arrival.path}?${arrival.query}' : arrival.path,
        );
      }
      if (handoff != null) {
        final tabs = container.read(desktopTabsProvider.notifier);
        final shown = container.read(desktopTabsProvider).activeId;
        final after = asAsked ? before + 1 : before;
        await _reopen(container, handoff.tabs.sublist(after), reopened, after);
        for (final index in handoff.recent.reversed) {
          if (reopened[index] case final id?) tabs.activate(id);
        }
        if (shown == null || shown == desktopHomeTabId) {
          tabs.showHome();
        } else {
          tabs.activate(shown);
        }
      }
    } finally {
      _restoring = false;
      // The arrival is routed: the shell may show its page now.
      container.read(webArrivalPendingProvider.notifier).state = false;
    }
    if (generation != _generation) return;
    _container = container;
    final path = _target(container);
    _pages[_index] = _capture(container, path, _index);
    // Stamp even when the path already matches. Otherwise the first Back has
    // no state and is mistaken for a closed tab or a navigation out of the app.
    _stamp(path, replace: true);
    _trackNavigation(container);
    WebEvent.webAppReady.track(WebPlacement.shell);

    void sync() {
      if (_restoring || _scheduled) return;
      _scheduled = true;
      // Opening a tab and installing its arguments is one navigation, not an
      // intermediate /analysis followed by a second /games entry.
      scheduleMicrotask(() {
        _scheduled = false;
        if (generation != _generation || _restoring) return;
        final path = _target(container);
        final previous = _pages[_index];
        final forcePush = container.read(desktopWebPushNextLocationProvider);
        if (forcePush) {
          container.read(desktopWebPushNextLocationProvider.notifier).state =
              false;
        }
        if (_browserPath() == path) {
          // An event that fell back to its broadcast workspace keeps the
          // provisional address; the entry now describes that workspace.
          if (previous != null &&
              previous.provisional &&
              previous.tabId == container.read(desktopTabsProvider).activeId &&
              !_waitingForEvent(container)) {
            _pages[_index] = _capture(container, path, previous.workspaceStart);
          }
          _trackNavigation(container);
          return;
        }
        // A result picked in the overlay, or a page that moved while it was
        // open: the overlay's entry becomes the next page, and the overlay
        // closes. A page refining its own address keeps an open overlay.
        final overlayEntry = _overlayEntry;
        if (overlayEntry &&
            (_overlayClose == null ||
                previous == null ||
                previous.tabId !=
                    container.read(desktopTabsProvider).activeId ||
                !shouldReplaceWebHistoryEntry(
                  previousKind: previous.kind,
                  nextKind: container.read(desktopTabsProvider).active?.kind,
                  previousPath: previous.path,
                  nextPath: path,
                  previousBoard: previous.board,
                  nextBoard: _boardIdentity(container),
                ))) {
          _overlayEntry = false;
          _dismissOverlay();
          _pages.removeWhere((index, _) => index > _index);
          _index++;
          _pages[_index] = _capture(
            container,
            path,
            _index,
            previous: previous,
          );
          _stamp(path, replace: true);
          _trackNavigation(container);
          return;
        }
        if (previous != null &&
            previous.tabId == container.read(desktopTabsProvider).activeId) {
          if (previous.provisional && _waitingForEvent(container)) {
            // A section or round picked while the event is still resolving
            // refines the same provisional entry.
            _pages[_index] = _capture(container, path, previous.workspaceStart);
            _stamp(path, replace: true, overlay: overlayEntry);
            _trackNavigation(container, silent: true);
            return;
          }
          final redirect = container.read(eventCanonicalizationProvider);
          if (redirect != null &&
              redirect.tabId == previous.tabId &&
              redirect.from == previous.path &&
              redirect.to == path) {
            container.read(eventCanonicalizationProvider.notifier).state = null;
            _pages[_index] = _capture(container, path, previous.workspaceStart);
            _stamp(path, replace: true, overlay: overlayEntry);
            _trackNavigation(container, silent: true);
            return;
          }
          if (!forcePush &&
              shouldReplaceWebHistoryEntry(
                previousKind: previous.kind,
                nextKind: container.read(desktopTabsProvider).active?.kind,
                previousPath: previous.path,
                nextPath: path,
                previousBoard: previous.board,
                nextBoard: _boardIdentity(container),
              )) {
            _pages[_index] = _capture(container, path, previous.workspaceStart);
            _stamp(path, replace: true, overlay: overlayEntry);
            _trackNavigation(container, silent: true);
            return;
          }
        }
        _pages.removeWhere((index, _) => index > _index);
        _index++;
        _pages[_index] = _capture(container, path, _index, previous: previous);
        // Browser history remains usable after eviction: reopen its URL.
        _pages.removeWhere((index, _) => index < _index - 100);
        _stamp(path, replace: false);
        _trackNavigation(container);
      });
    }

    _activeTab = container.listen(
      desktopTabsProvider.select((tabs) => tabs.activeId),
      (_, _) => sync(),
    );
    // A tab changing kind at the same address (an event that falls back to
    // its broadcast workspace) still has to be recorded.
    _activeKind = container.listen(
      desktopTabsProvider.select((tabs) => tabs.active?.kind),
      (_, _) => sync(),
    );
    _location = container.listen(desktopWebLocationProvider, (_, _) => sync());
    _round = container.listen<({String id, bool userSelected})?>(
      userSelectedRoundProvider,
      (_, next) {
        final tab = container.read(desktopTabsProvider).active;
        if (_restoring ||
            next == null ||
            !next.userSelected ||
            tab?.kind != TabKind.tournamentDetail) {
          return;
        }
        WebEvent.roundSelect.track(WebPlacement.event);
        final event = container.read(tournamentByTabIdProvider)[tab!.id];
        if (event == null) return;
        container
            .read(desktopWebRoundByTabIdProvider.notifier)
            .update(
              (rounds) => {
                ...rounds,
                tab.id: (eventId: event.id, roundId: next.id),
              },
            );
      },
    );
    _onPopState =
        ((web.PopStateEvent event) {
          // GPT owns this temporary history entry. Restoring the book here
          // reopens it and removes the ad marker before playback finishes.
          // Back to the original entry still follows normal navigation.
          if (web.window.location.hash == '#goog_rewarded') return;
          final fromOverlay = _overlayEntry;
          final ownBack = _overlayBackPending;
          _overlayEntry = _overlayBackPending = false;
          final open = _overlayClose != null;
          if (open) _dismissOverlay();
          // Back from an overlay (or the drop of a closed overlay's entry)
          // lands on the page it covered: nothing to restore.
          final samePage = _stateIndex(event.state) == _index;
          if (samePage && (ownBack || (open && fromOverlay))) {
            final page = _pages[_index];
            if (page != null && _browserPath() != page.path) {
              // The page refined its address while covered.
              _stamp(page.path, replace: true);
            }
            return;
          }
          _workspaceBackPending?.cancel();
          _workspaceBackPending = null;
          final uri = _currentUri();
          final state = event.state;
          _restores = _restores.catchError((Object _) {}).then((_) async {
            if (generation == _generation) {
              await _restore(container, state, uri);
            }
          });
          unawaited(_restores);
        }).toJS;
    web.window.addEventListener('popstate', _onPopState);
    _autoUpdate = WebAutoUpdate(
      container,
      boardInHistory: _boardInHistory,
      historyIndex: () => _index,
      askToLose: confirmWebUpdate,
    )..start();
    // An overlay opened while the arrival was still routing (`/search`).
    _pushOverlayEntry();
  }

  static Future<void> _restore(
    ProviderContainer container,
    JSAny? state,
    Uri uri,
  ) async {
    final decoded = state?.dartify();
    final index =
        decoded is Map && decoded['chessever'] == true
            ? decoded['index']
            : null;
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final page = index is num ? _pages[index.toInt()] : null;
    _restoring = true;
    try {
      if (index is num) _index = index.toInt();
      final exists =
          page != null &&
          !page.provisional &&
          (page.tabId == desktopHomeTabId ||
              container
                  .read(desktopTabsProvider)
                  .tabs
                  .any((tab) => tab.id == page.tabId));
      if (exists) {
        page.restore();
      } else if (page != null &&
          page.provisional &&
          _activateProvisionalTab(container, page)) {
        // The tab still holds this event, loading or loaded.
      } else {
        _selectHomePage(container, uri);
        await openDesktopWebLocation(uri, container);
      }
      // Reopening an address is not a step of its own.
      container.read(desktopWebPushNextLocationProvider.notifier).state = false;
      final generated = container.read(desktopWebLocationProvider);
      final restoredPath =
          _usesCanonicalPath(generated) ||
                  isRetiredWebLocation(uri) ||
                  isPreparePath(uri)
              ? generated
              : path;
      _pin(container, restoredPath);
      final savedStart = decoded is Map ? decoded['workspaceStart'] : null;
      final workspaceStart =
          savedStart is num && savedStart >= 0 && savedStart <= _index
              ? savedStart.toInt()
              : _index;
      _pages[_index] = _capture(
        container,
        restoredPath,
        page?.workspaceStart ?? workspaceStart,
      );
      _stamp(restoredPath, replace: true);
      _trackNavigation(container);
    } finally {
      _restoring = false;
    }
  }

  static bool _activateProvisionalTab(
    ProviderContainer container,
    _HistoryPage page,
  ) {
    final id = page.tabId;
    final group = page.provisionalGroup;
    if (id == null || group == null) return false;
    final tab =
        container
            .read(desktopTabsProvider)
            .tabs
            .where((tab) => tab.id == id)
            .firstOrNull;
    final holds = switch (tab?.kind) {
      TabKind.eventDetail =>
        container.read(eventPreviewByTabProvider)[id]?.opening?.groupId ==
                group ||
            (container.read(homeEventSourceByTabProvider)[id]?.groupId ==
                    group &&
                container.read(homeEventSourceByTabProvider)[id]?.slug ==
                    container.read(eventLocationByTabProvider)[id]?.slug),
      TabKind.tournamentDetail =>
        container.read(tournamentByTabIdProvider)[id]?.id == group,
      _ => false,
    };
    if (!holds) return false;
    container.read(desktopTabsProvider.notifier).activate(id);
    return true;
  }

  static void stop() {
    _generation++;
    _autoUpdate?.stop();
    _autoUpdate = null;
    _container = null;
    _analytics.reset();
    _activeTab?.close();
    _activeTab = null;
    _activeKind?.close();
    _activeKind = null;
    _location?.close();
    _location = null;
    _round?.close();
    _round = null;
    final listener = _onPopState;
    if (listener != null) web.window.removeEventListener('popstate', listener);
    _onPopState = null;
    _workspaceBackPending?.cancel();
    _workspaceBackPending = null;
    _overlayEntry = _overlayBackPending = false;
    _scheduled = false;
    _pinnedTab = _pinnedPath = _pinnedGeneratedPath = null;
  }
}
