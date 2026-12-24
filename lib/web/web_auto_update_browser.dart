import 'dart:async';
import 'dart:js_interop';

import 'package:dartchess/dartchess.dart' show Chess, kInitialBoardFEN;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneHomePage, phoneHomePageProvider;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/botvinnik_chat.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/import_jobs.dart';
import 'package:chessever/desktop/state/library_import_buffer.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/tab_stream_sound.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/desktop/widgets/tournament_bracket_view.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/board_editor/board_editor_state.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/utils/unfinished_work.dart';
import 'package:chessever/web/account_window_web.dart' show accountWindowOpen;
import 'package:chessever/web/page_reload.dart';
import 'package:chessever/web/web_auto_update.dart';
import 'package:chessever/web/web_file_system.dart';

@JS('__chesseverNewBuildReady')
external JSFunction? get _newBuildReady;

@JS('__chesseverTrackWrites')
external JSFunction? get _trackWrites;

@JS('__chesseverSending')
external JSFunction? get _sending;

/// package:web types these as int, but Chrome reports fractions of a pixel for
/// a real mouse, and reading one as an int throws.
extension type _PressPoint(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
}

/// Moves a long-open browser tab to the newest build at a page change.
/// WebUrlSync tells it about page changes; see web_auto_update.dart.
class WebAutoUpdate {
  WebAutoUpdate(
    this._container, {
    required this.boardInHistory,
    required this.historyIndex,
    required this.askToLose,
  });

  static const _handoffKey = 'chessever.auto_reload.v1';

  /// A page change that is still settling (an event finding its address)
  /// reloads within this time or waits for the next one.
  static const _settle = Duration(seconds: 3);

  final ProviderContainer _container;

  /// Whether Back would show a board again.
  final bool Function() boardInHistory;

  /// This page's place among the browser's Back entries.
  final int Function() historyIndex;

  /// Tells the reader what the Update button would throw away. True to go on.
  final Future<bool> Function(List<String> losses) askToLose;

  DateTime? _hiddenAt;
  DateTime? _backAt;
  bool _preparing = false;
  bool _reloading = false;

  /// The build whose files are in the browser cache.
  String? _readyVersion;
  DateTime? _pageChangedAt;

  /// The tabs that were open before the page change.
  Set<String> _tabsBefore = const {};
  Set<String> _tabsNow = const {};
  bool _asking = false;
  bool _clickedBefore = false;
  JSFunction? _onVisibility;

  /// The reader's last two clicks or key presses, and when the last press
  /// began. A page usually changes as the button is let go, just before the
  /// browser reports that press as a click.
  DateTime? _acted;
  DateTime? _actedBefore;
  DateTime? _pressed;
  DateTime? _movedAt;
  ({double x, double y})? _pressedAt;

  /// A press that already counted, until its click arrives.
  DateTime? _released;
  JSFunction? _onAct;

  bool get _pressedSinceMove {
    final pressed = _pressed, moved = _movedAt;
    return pressed != null && moved != null && pressed.isAfter(moved);
  }

  Set<String> _openTabs() => {
    for (final tab in _container.read(desktopTabsProvider).tabs) tab.id,
  };

  void start() {
    _tabsBefore = _tabsNow = _openTabs();
    if (web.document.hidden) _hiddenAt = DateTime.now();
    final listener =
        ((web.Event _) {
          if (web.document.hidden) {
            _hiddenAt = DateTime.now();
            return;
          }
          final hiddenAt = _hiddenAt;
          _hiddenAt = null;
          if (hiddenAt != null &&
              DateTime.now().difference(hiddenAt) >= webAutoUpdateHiddenFor) {
            _backAt = DateTime.now();
            unawaited(_prepare());
          }
        }).toJS;
    _onVisibility = listener;
    web.document.addEventListener('visibilitychange', listener);
    final act =
        ((web.Event event) {
          final now = DateTime.now();
          switch (event.type) {
            case 'pointerdown':
              final at = _PressPoint(event);
              _pressed = now;
              _pressedAt = (x: at.clientX, y: at.clientY);
              return;
            case 'pointerup':
              // A finger that moved was scrolling.
              final at = _PressPoint(event), from = _pressedAt;
              if (from == null ||
                  (at.clientX - from.x).abs() + (at.clientY - from.y).abs() >
                      12) {
                return;
              }
              _released = now;
            case 'click':
              // The press above already counted; a screen reader sends only
              // the click.
              final released = _released;
              _released = null;
              if (released != null &&
                  now.difference(released) <
                      const Duration(milliseconds: 700)) {
                return;
              }
            default:
              _pressed = now;
          }
          _actedBefore = _acted;
          _acted = now;
        }).toJS;
    _onAct = act;
    for (final type in _actions) {
      web.window.addEventListener(type, act, true.toJS);
    }
    _trackWrites?.callAsFunction();
    final updater = DesktopUpdaterService.instance;
    // The check for a new build may answer only after the reader is back.
    updater.waitingWebRelease.addListener(_updateChanged);
    updater.reloadWebPage = reloadByHand;
  }

  void stop() {
    final listener = _onVisibility;
    if (listener != null) {
      web.document.removeEventListener('visibilitychange', listener);
    }
    _onVisibility = null;
    final act = _onAct;
    if (act != null) {
      for (final type in _actions) {
        web.window.removeEventListener(type, act, true.toJS);
      }
    }
    _onAct = null;
    final updater = DesktopUpdaterService.instance;
    updater.waitingWebRelease.removeListener(_updateChanged);
    updater.reloadWebPage = null;
  }

  void _updateChanged() => unawaited(_prepare());

  /// The waiting build, when this page may still reload for it.
  String? get _version {
    final backAt = _backAt;
    if (_reloading ||
        backAt == null ||
        DateTime.now().difference(backAt) > webAutoUpdateWithin) {
      return null;
    }
    final waiting = DesktopUpdaterService.instance.waitingWebRelease.value;
    if (waiting == null) return null;
    try {
      final last = WebReloadHandoff.decode(
        web.window.sessionStorage.getItem(_handoffKey),
      );
      return last?.version == waiting ? null : waiting;
    } catch (_) {
      return null; // No storage: no loop guard, so no reload.
    }
  }

  /// Downloads the new build ahead, so the reload itself is short and never
  /// meets a server that does not have the files yet.
  Future<void> _prepare() async {
    final version = _version;
    if (version == null || _preparing || _readyVersion == version) return;
    if (webReloadBlocker(_work()) != null) return;
    final ready = _newBuildReady;
    if (ready == null) return;
    _preparing = true;
    try {
      final answer =
          await (ready.callAsFunction() as JSPromise<JSBoolean>).toDart;
      if (answer.toDart) _readyVersion = version;
    } catch (_) {
      // The next page change tries again.
    } finally {
      _preparing = false;
    }
  }

  /// The reader went to another page; its address is in the address bar.
  /// [settled] is false while an event is still finding its own address.
  void pageChanged({required bool moved, required bool settled}) {
    if (moved) {
      _pageChangedAt = DateTime.now();
      _tabsBefore = _tabsNow;
      _clickedBefore = _clickedJustBefore();
      _movedAt = DateTime.now();
    }
    _tabsNow = _openTabs();
    final changedAt = _pageChangedAt;
    if (changedAt == null || _version == null) return;
    if (DateTime.now().difference(changedAt) > _settle) {
      _pageChangedAt = null;
      return;
    }
    if (!settled) return;
    _pageChangedAt = null;
    // The page it left is still mounted until this frame is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_reload()));
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static const _actions = ['pointerdown', 'pointerup', 'click', 'keydown'];

  /// Whether a click or key press came shortly before the one that changed
  /// the page just now.
  bool _clickedJustBefore() {
    final acted = _acted, pressed = _pressed;
    final reported =
        acted != null && (pressed == null || !acted.isBefore(pressed));
    final before = reported ? _actedBefore : acted;
    return before != null &&
        DateTime.now().difference(before) < webAutoUpdateCalm;
  }

  Future<void> _reload() async {
    final version = _version;
    if (version == null || web.document.hidden) return;
    if (_readyVersion != version) return _prepare();
    if (webReloadBlocker(_work(leaving: true)) case final reason?) {
      print('[updater] web: not reloading for $version ($reason)');
      return;
    }
    final path = web.window.location.href;
    // Settings and lists changed a moment ago are written to disk first.
    final saved = await _save(const Duration(seconds: 1));
    // Nothing may be awaited from here to the reload.
    final work = _work(leaving: true);
    if (!saved ||
        _version != version ||
        web.window.location.href != path ||
        webReloadBlocker(work) != null) {
      return;
    }
    _leave(version, work.tabs);
  }

  static Future<bool> _save(Duration limit) =>
      WebFileSystem.saveNow().timeout(limit, onTimeout: () => false);

  /// The Update button. Finishes and saves what it can, asks when something
  /// would still be lost, and brings back every tab whose address is enough.
  Future<void> reloadByHand() async {
    if (_asking || _reloading) return;
    _asking = true;
    try {
      for (var i = 0; i < 30 && _stillSending; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final saved = await _save(const Duration(seconds: 3));
      final losses = webReloadLosses(_work(saved: saved));
      if (losses.isNotEmpty && !await askToLose(losses)) return;
      final work = _work();
      _leave(
        DesktopUpdaterService.instance.waitingWebRelease.value ?? '',
        webReturningTabs(work),
        byHand: true,
      );
      // The browser may ask by itself (an import is running) and be told to
      // stay: the button has to work again then.
      Timer(const Duration(seconds: 10), () => _reloading = false);
    } finally {
      _asking = false;
    }
  }

  /// Whether something the reader did is still on its way to the server.
  static bool get _stillSending =>
      UnfinishedWork.any ||
      switch (_sending) {
        final sending? => (sending.callAsFunction() as JSBoolean).toDart,
        null => true,
      };

  /// Whether [tabId] shows a game that its address does not name.
  bool _gameWithoutAddress(String tabId) {
    T read<T>(ProviderListenable<T> provider) => _container.read(provider);
    if (Uri.parse(read(desktopWebTabLocationProvider(tabId))).path !=
        '/analysis') {
      return false;
    }
    final args = read(boardTabGameArgsByTabIdProvider)[tabId];
    if (args != null && (args.gameId != null || args.pgn.trim().isNotEmpty)) {
      return true;
    }
    final session =
        read(boardPaneSnapshotReadersProvider)[tabId]?.call().session ??
        read(boardPaneSessionByTabIdProvider)[tabId];
    final game = session?.game;
    return game != null &&
        (game.mainline.isNotEmpty || game.startingFen != Chess.initial.fen);
  }

  void _leave(String version, List<WebOpenTab> open, {bool byHand = false}) {
    final tabs = _container.read(desktopTabsProvider);
    int place(String? id) => open.indexWhere((tab) => tab.id == id);
    final handoff = WebReloadHandoff(
      version: version,
      savedAt: DateTime.now(),
      address: web.window.location.href,
      tabs: [for (final tab in open) (address: tab.address, title: tab.title)],
      active: place(tabs.activeId),
      recent: [
        for (final id in tabs.activationHistory)
          if (place(id) >= 0) place(id),
      ],
      historyIndex: historyIndex(),
      homePage: _container.read(phoneHomePageProvider).name,
    );
    try {
      web.window.sessionStorage.setItem(_handoffKey, handoff.encode());
    } catch (_) {
      // Without storage there is no loop guard: only the button may go on.
      if (!byHand) return;
    }
    _reloading = true;
    print('[updater] web: reloading for $version');
    reloadPage();
  }

  /// What the reload left for this page, once. The build it was for stays, so
  /// a server that still answers with the old one cannot start a loop.
  static WebReloadHandoff? take() {
    try {
      final storage = web.window.sessionStorage;
      final handoff = WebReloadHandoff.decode(storage.getItem(_handoffKey));
      if (handoff == null) return null;
      storage.setItem(
        _handoffKey,
        WebReloadHandoff(
          version: handoff.version,
          savedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ).encode(),
      );
      final age = DateTime.now().difference(handoff.savedAt);
      return age < const Duration(minutes: 5) ? handoff : null;
    } catch (_) {
      return null;
    }
  }

  static void restoreHome(
    ProviderContainer container,
    WebReloadHandoff handoff,
  ) {
    final page =
        PhoneHomePage.values
            .where((page) => page.name == handoff.homePage)
            .firstOrNull;
    if (page != null) {
      container.read(phoneHomePageProvider.notifier).state = page;
    }
  }

  /// [leaving]: about to reload by itself, so the reader's last clicks count.
  WebPageWork _work({bool saved = true, bool leaving = false}) {
    T read<T>(ProviderListenable<T> provider) => _container.read(provider);
    final tabs = read(desktopTabsProvider);
    final ids = _openTabs();
    final screen = _readScreen();
    final storage = WebFileSystem.instance;
    final library = read(localChessLibraryProvider);
    final chat =
        _container.exists(botvinnikChatControllerProvider)
            ? read(botvinnikChatControllerProvider)
            : null;
    return WebPageWork(
      tabs: [
        for (final tab in tabs.tabs)
          (
            id: tab.id,
            kind: tab.kind,
            address: read(desktopWebTabLocationProvider(tab.id)),
            title: tab.title,
            fresh: tab.id == tabs.activeId && !_tabsBefore.contains(tab.id),
            changed:
                tab.canGoBack ||
                tab.canGoForward ||
                read(teamStandingsModeByTabIdProvider(tab.id)) !=
                    DesktopTeamStandingsMode.teams ||
                read(
                      tournamentKnockoutGamesPresentationByTabIdProvider(
                        tab.id,
                      ),
                    ) !=
                    DesktopKnockoutGamesPresentation.matchSeries,
          ),
      ],
      activeId: tabs.activeId,
      boardOpen:
          boardInHistory() ||
          read(boardTabGameArgsByTabIdProvider).keys.any(ids.contains) ||
          read(boardPaneSessionByTabIdProvider).keys.any(ids.contains) ||
          read(playSessionArgsByTabIdProvider).isNotEmpty ||
          screen.bracket,
      unsavedMoves:
          read(boardAnalysisRecoveryProvider).isNotEmpty ||
          ids.any((id) => boardTabHasUnsavedAnalysis(tabId: id, read: read)),
      drawings: ids.any(
        (id) =>
            read(boardAnnotationsProvider(id)).annotatedPositionKeys.isNotEmpty,
      ),
      gameWithoutAddress: tabs.tabs.any(
        (tab) =>
            tab.kind == TabKind.board &&
            !boardTabHasUnsavedAnalysis(tabId: tab.id, read: read) &&
            _gameWithoutAddress(tab.id),
      ),
      editorPosition:
          _container.exists(boardEditorProvider) &&
          !const [
            '8/8/8/8/8/8/8/8',
            kInitialBoardFEN,
          ].contains(read(boardEditorProvider).boardFen),
      engineGame: read(
        playSessionArgsByTabIdProvider,
      ).keys.any((id) => !read(playSessionProviderFor(id)).isGameOver),
      floatingBoard: WebPictureInPicture.instance.isOpen,
      streamPlaying:
          read(tabStreamSoundProvider).isNotEmpty ||
          read(streamsLeftProvider).values.any((stream) => stream.playing) ||
          _videoOnPage(),
      dialogOpen: screen.dialog,
      typedText: screen.text,
      scrolledPage: screen.scrolled,
      homeChanged:
          read(selectedGroupCategoryProvider) != GroupEventCategory.forYou ||
          read(forYouAppliedFilterProvider) != defaultFilterPopupState ||
          read(currentPastAppliedFilterProvider) != defaultFilterPopupState ||
          read(eventVideoOnlyProvider),
      jobRunning:
          read(importJobsProvider).open.isNotEmpty ||
          read(libraryImportBufferProvider) != null ||
          library.isScanning ||
          library.backgroundImports.isNotEmpty ||
          library.treeBuilds.isNotEmpty,
      chatInUse:
          read(botvinnikDockProvider).open ||
          (chat?.messages.isNotEmpty ?? false),
      chatDraft:
          chat != null &&
          (chat.sending ||
              read(
                botvinnikChatControllerProvider.notifier,
              ).draft.text.trim().isNotEmpty),
      accountStep: accountWindowOpen || BillingReturnWatch.instance.isOpen,
      unsavedFiles: storage.storage != WebFileStorage.saved,
      filesOnlyHere:
          storage.hasUnsavedFiles &&
          (!saved || storage.storage != WebFileStorage.saved),
      sending: _stillSending,
      clickedBefore: leaving && (_clickedBefore || _pressedSinceMove),
    );
  }

  /// A video player on the page, playing or about to.
  static bool _videoOnPage() =>
      web.document.querySelector(
        'video, iframe[src*="youtube"], iframe[src*="twitch"], '
        'iframe[src*="kick.com"]',
      ) !=
      null;

  /// Reads the widgets of every open tab, hidden ones too: any text field
  /// with text, any dialog, and any page away from its top.
  ({bool text, bool dialog, bool scrolled, bool bracket}) _readScreen() {
    var text = false, dialog = false, scrolled = false, bracket = false;
    void visit(Element element) {
      final widget = element.widget;
      // A knockout bracket keeps where it was moved to and what was picked.
      if (widget is DesktopTournamentBracketViewport) bracket = true;
      if (widget is EditableText &&
          !widget.readOnly &&
          // Number fields come filled in (the board editor's move counters).
          widget.keyboardType.index != TextInputType.number.index &&
          widget.controller.text.trim().isNotEmpty) {
        text = true;
      }
      if (element is StatefulElement) {
        final state = element.state;
        if (state is NavigatorState && state.canPop()) dialog = true;
        if (state is ScrollableState &&
            axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
          final position = state.position;
          if (position.hasPixels &&
              (position.pixels - position.minScrollExtent).abs() > 24) {
            scrolled = true;
          }
        }
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    return (text: text, dialog: dialog, scrolled: scrolled, bracket: bracket);
  }
}
