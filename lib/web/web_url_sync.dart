import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' show Size;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/web/web_analytics_navigation.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/web/web_mount.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart'
    show collectionWorkspaceArgsByTabIdProvider;
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';

class _HistoryPage {
  const _HistoryPage(
    this.tabId,
    this.path,
    this.workspaceStart,
    this.workspace,
    this.board,
    this.restore,
  );
  final String? tabId;
  final String path;
  final int workspaceStart;
  final (TabKind, String)? workspace;
  final ({String? game, String? selection})? board;
  final void Function() restore;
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

  /// Return from the current workspace using the browser entries we own.
  /// Browser Back and Forward keep sections, filters and game changes.
  /// Wide layouts also keep individual positions.
  /// The compact header returns to the preceding workspace in one tap.
  static bool goBackFromWorkspace() {
    final container = _container;
    if (_onPopState == null || container == null) return false;
    if (_restoring || _workspaceBackPending != null) return true;
    if (_waitingForEvent(container)) {
      // The event preview is already visible but has no history entry yet.
      // The current entry is the origin, even when it is the first page.
      final origin = _pages[_index];
      if (origin == null) return false;
      origin.restore();
      return true;
    }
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
        isPositionSearchLocation(uri) ||
        parseRankingsLocation(uri) != null ||
        SitePage.ofPath(uri.path) != null ||
        NewsLink.fromAppLocation(uri) != null;
  }

  static String _browserPath() {
    final location = web.window.location;
    final path = webAppPath('${location.pathname}${location.search}', _mount);
    return _usesCanonicalPath(path) ? '$path${location.hash}' : path;
  }

  static Uri _currentUri() =>
      webAppUri(Uri.parse(web.window.location.href), _mount);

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

  // The board tab opens before replay has mapped the requested FEN to a
  // move. Replace that temporary entry only when we reach the search
  // position. A deliberate move away from a final position still pushes.
  static bool _resolvesPositionSearch(
    ProviderContainer container,
    _HistoryPage previous,
  ) {
    final origin = _pages[_index - 1]?.path;
    if (origin == null || !origin.startsWith('/games/search?')) return false;
    final search = Uri.parse(origin);
    if (!isPositionSearchLocation(search)) return false;
    final query = Uri.parse(previous.path).queryParameters;
    if (query.containsKey('ply') || query.containsKey('fen')) return false;
    final session =
        container.read(boardPaneSessionByTabIdProvider)[previous.tabId];
    if (session == null) return false;
    final fen =
        ChessGameNavigatorState(
          game: session.game,
          movePointer: session.pointer,
        ).currentFen;
    return matchesSearchPosition(search.queryParameters['fen']!, fen);
  }

  static _HistoryPage _capture(
    ProviderContainer container,
    String path,
    int workspaceStart, {
    _HistoryPage? previous,
  }) {
    final tabs = container.read(desktopTabsProvider);
    final kind = tabs.active?.kind;
    final id = switch (kind) {
      TabKind.eventDetail =>
        container.read(eventLocationByTabProvider)[tabs.activeId]?.slug,
      TabKind.tournamentDetail =>
        container.read(tournamentByTabIdProvider)[tabs.activeId]?.id,
      TabKind.collectionWorkspace =>
        container
            .read(collectionWorkspaceArgsByTabIdProvider)[tabs.activeId]
            ?.slug,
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
      path,
      continues ? previous.workspaceStart : workspaceStart,
      workspace,
      _boardIdentity(container),
      captureDesktopWebPage(container),
    );
  }

  static final _analytics = WebAnalyticsNavigation();
  static ProviderSubscription<String?>? _activeTab;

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

  static void _stamp(String path, {required bool replace}) {
    final state =
        {
          'chessever': true,
          'index': _index,
          'workspaceStart': _pages[_index]?.workspaceStart ?? _index,
        }.jsify();
    final url = webBrowserPath(path, _mount);
    if (replace) {
      web.window.history.replaceState(state, '', url);
    } else {
      web.window.history.pushState(state, '', url);
    }
    web.window.dispatchEvent(web.Event('chessever-location'));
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
    try {
      if (await openDesktopWebLocation(arrival, container) &&
          (arrival.path != '/' ||
              arrival.host == chesseverComHost && _mount == '/') &&
          !_usesCanonicalPath(container.read(desktopWebLocationProvider))) {
        _pin(
          container,
          arrival.hasQuery ? '${arrival.path}?${arrival.query}' : arrival.path,
        );
      }
    } finally {
      _restoring = false;
    }
    if (generation != _generation) return;
    _container = container;
    final path = _target(container);
    _pages[0] = _capture(container, path, 0);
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
        if (_waitingForEvent(container)) return;
        final path = _target(container);
        if (_browserPath() == path) {
          _trackNavigation(container);
          return;
        }
        final previous = _pages[_index];
        if (previous != null &&
            previous.tabId == container.read(desktopTabsProvider).activeId) {
          // A move, flip or analysis branch updates the shared URL but
          // never costs another Back gesture on a phone. Compare game IDs,
          // since a variation can switch /games/<id> to /analysis?fen=...
          // and a swipe can change games without changing tabs.
          if (previous.board != null &&
              previous.board == _boardIdentity(container) &&
              (isCompactWebViewport(viewport()) ||
                  _resolvesPositionSearch(container, previous))) {
            _pages[_index] = _capture(container, path, previous.workspaceStart);
            _stamp(path, replace: true);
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
            _stamp(path, replace: true);
            _trackNavigation(container, silent: true);
            return;
          }
          final previousNews = NewsLink.fromAppLocation(
            Uri.parse(previous.path),
          );
          final nextNews = NewsLink.fromAppLocation(Uri.parse(path));
          if (previousNews?.key != null && previousNews?.key == nextNews?.key) {
            // Changing only the slug is canonicalization, not another story.
            _pages[_index] = _capture(container, path, previous.workspaceStart);
            _stamp(path, replace: true);
            _trackNavigation(container, silent: true);
            return;
          }
          if (Uri.parse(previous.path).path == '/events' &&
              Uri.parse(path).path == '/events') {
            final from = parseEventDirectory(Uri.parse(previous.path));
            final to = parseEventDirectory(Uri.parse(path));
            if (from.filter == to.filter &&
                from.period == to.period &&
                from.date == to.date &&
                from.month == to.month &&
                from.query != to.query) {
              _pages[_index] = _capture(
                container,
                path,
                previous.workspaceStart,
              );
              _stamp(path, replace: true);
              _trackNavigation(container, silent: true);
              return;
            }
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
          (page.tabId == desktopHomeTabId ||
              container
                  .read(desktopTabsProvider)
                  .tabs
                  .any((tab) => tab.id == page.tabId));
      if (exists) {
        page.restore();
      } else {
        await openDesktopWebLocation(uri, container);
      }
      final generated = container.read(desktopWebLocationProvider);
      final restoredPath = _usesCanonicalPath(generated) ? generated : path;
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

  static void stop() {
    _generation++;
    _container = null;
    _analytics.reset();
    _activeTab?.close();
    _activeTab = null;
    _location?.close();
    _location = null;
    _round?.close();
    _round = null;
    final listener = _onPopState;
    if (listener != null) web.window.removeEventListener('popstate', listener);
    _onPopState = null;
    _workspaceBackPending?.cancel();
    _workspaceBackPending = null;
    _scheduled = false;
    _pinnedTab = _pinnedPath = _pinnedGeneratedPath = null;
  }
}
