import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:web/web.dart' as web;

import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/desktop/services/billing/billing_return_watch.dart';
import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/web_picture_in_picture.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneHomePage, phoneHomePageProvider;
import 'package:chessever/desktop/state/active_board_game.dart';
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
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/web/account_window_web.dart' show accountWindowOpen;
import 'package:chessever/web/page_reload.dart';
import 'package:chessever/web/web_auto_update.dart';
import 'package:chessever/web/web_file_system.dart';

@JS('__chesseverNewBuildReady')
external JSFunction? get _newBuildReady;

@JS('__chesseverTrackWrites')
external JSFunction? get _trackWrites;

@JS('__chesseverSendingSince')
external JSFunction? get _sendingSince;

/// Moves a long-open browser tab to the newest build at a page change.
/// WebUrlSync tells it about page changes; see web_auto_update.dart.
class WebAutoUpdate {
  WebAutoUpdate(this._container, {required this.boardWorkInHistory});

  static const _handoffKey = 'chessever.auto_reload.v1';

  /// A page change that is still settling (an event finding its address)
  /// reloads within this time or waits for the next one.
  static const _settle = Duration(seconds: 3);

  final ProviderContainer _container;

  /// Whether Back would show a board again.
  final bool Function() boardWorkInHistory;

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
  DateTime _changedAt = DateTime.now();
  JSFunction? _onVisibility;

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
            _trackWrites?.callAsFunction();
            unawaited(_prepare());
          }
        }).toJS;
    _onVisibility = listener;
    web.document.addEventListener('visibilitychange', listener);
    // The check for a new build may answer only after the reader is back.
    DesktopUpdaterService.instance.state.addListener(_updateChanged);
  }

  void stop() {
    final listener = _onVisibility;
    if (listener != null) {
      web.document.removeEventListener('visibilitychange', listener);
    }
    _onVisibility = null;
    DesktopUpdaterService.instance.state.removeListener(_updateChanged);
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
    final update = DesktopUpdaterService.instance.state.value;
    if (!update.isReadyToApply || update.version.isEmpty) return null;
    try {
      final last = WebReloadHandoff.decode(
        web.window.sessionStorage.getItem(_handoffKey),
      );
      return last?.version == update.version ? null : update.version;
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
  void pageChanged({
    required int historyIndex,
    required bool moved,
    required bool settled,
  }) {
    if (moved) {
      _pageChangedAt = DateTime.now();
      _tabsBefore = _tabsNow;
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
    _changedAt = changedAt;
    // The page it left is still mounted until this frame is drawn.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_reload(historyIndex)),
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _reload(int historyIndex) async {
    final version = _version;
    if (version == null || web.document.hidden) return;
    if (_readyVersion != version) return _prepare();
    if (webReloadBlocker(_work()) case final reason?) {
      print('[updater] web: not reloading for $version ($reason)');
      return;
    }
    final path = web.window.location.href;
    // Settings and lists changed a moment ago are written to disk first.
    final saved = await WebFileSystem.saveNow().timeout(
      const Duration(seconds: 1),
      onTimeout: () => false,
    );
    final work = _work();
    if (!saved ||
        _version != version ||
        web.window.location.href != path ||
        webReloadBlocker(work) != null) {
      return;
    }
    final tabs = _container.read(desktopTabsProvider);
    int place(String? id) => work.tabs.indexWhere((tab) => tab.id == id);
    final handoff = WebReloadHandoff(
      version: version,
      savedAt: DateTime.now(),
      address: path,
      tabs: [
        for (final tab in work.tabs) (address: tab.address, title: tab.title),
      ],
      active: place(tabs.activeId),
      recent: [
        for (final id in tabs.activationHistory)
          if (place(id) >= 0) place(id),
      ],
      historyIndex: historyIndex,
      homePage: _container.read(phoneHomePageProvider).name,
    );
    try {
      web.window.sessionStorage.setItem(_handoffKey, handoff.encode());
    } catch (_) {
      return;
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

  WebPageWork _work() {
    T read<T>(ProviderListenable<T> provider) => _container.read(provider);
    final tabs = read(desktopTabsProvider);
    final ids = _openTabs();
    final screen = _readScreen();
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
      boardWork:
          boardWorkInHistory() ||
          read(boardTabGameArgsByTabIdProvider).keys.any(ids.contains) ||
          read(boardPaneSessionByTabIdProvider).keys.any(ids.contains) ||
          read(boardAnalysisRecoveryProvider).isNotEmpty ||
          read(playSessionArgsByTabIdProvider).isNotEmpty ||
          WebPictureInPicture.instance.isOpen ||
          screen.bracket,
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
          chat != null &&
              (chat.sending ||
                  chat.messages.isNotEmpty ||
                  read(
                    botvinnikChatControllerProvider.notifier,
                  ).draft.text.trim().isNotEmpty),
      accountStep: accountWindowOpen || BillingReturnWatch.instance.isOpen,
      unsavedFiles: WebFileSystem.instance.storage != WebFileStorage.saved,
      sending: switch (_sendingSince) {
        final sending? =>
          (sending.callAsFunction(null, _changedAt.millisecondsSinceEpoch.toJS)
                  as JSBoolean)
              .toDart,
        null => true,
      },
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
