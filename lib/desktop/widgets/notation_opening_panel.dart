import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_explorer_access.dart';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart'
    show PlayerOpeningTreeIndex;
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/local_chess_library.dart';
import 'package:chessever/desktop/utils/list_keyboard_nav.dart';
import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_opening_explorer.dart';
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart' show EnginePanel;
import 'package:chessever/desktop/widgets/explorer_filter_bar.dart';
import 'package:chessever/desktop/widgets/explorer_filters_popover.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart'
    show BoardExplorerLink, PhoneGameIconButton;
import 'package:chessever/desktop/widgets/phone_engine_analysis_page.dart';
import 'package:chessever/desktop/widgets/phone_scroll_drag_handoff.dart';
import 'package:chessever/desktop/utils/notation_vertical_navigation.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/variation_fork_chooser.dart';
import 'package:chessever/repository/gamebase/move_count_queue.dart';
import 'package:chessever/screens/gamebase/models/move_aggregate.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/host_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Per-board-tab active page index for the right-rail Notation / Explorer /
/// Games tab strip. Survives board-tab switches so the user returns to the
/// page they were last on. Keyed by the board tab id; falls back to a shared
/// `__none__` slot for the scratch board / pre-tab boots.
final rightRailActivePageProvider = StateProvider.family<int, String>(
  (ref, _) => 0,
);

/// Where [rightRailActivePageProvider] keeps a tab's page. While boards share
/// the screen the tab uses a second place, so its own page is never touched
/// and is simply there again afterwards.
String rightRailPageKey(String? tabId, {bool besideBoards = false}) =>
    '${tabId ?? '__none__'}${besideBoards ? '#boards' : ''}';

/// Whether each of those places has the Explorer open, and the choice made
/// there while boards share the screen. Read as the panel builds, so nothing
/// rebuilds for it.
final _explorerPlacesProvider =
    Provider<Map<String, ({bool built, bool? chosen})>>((ref) => {});

/// Whether a wide Board opens with the Explorer when the reader has never
/// shown or hidden it. A signed-out visitor of the browser app starts on the
/// notation instead (Trello #1537): the Explorer is one click (or `O`) away,
/// and nothing asks the opening tree until it opens. Signed-in readers and
/// the desktop app keep the Explorer default.
bool boardExplorerVisibleByDefault({
  required bool hasPermanentAccount,
  bool isWebApp = kIsWeb,
}) => !isWebApp || hasPermanentAccount;

// Separate from the keyboard's active page and the persisted splitter sizes.
// Null until the stored choice is read; then `chosen` is the reader's own
// show/hide choice, or null when they never made one.
final _boardExplorerVisibilityProvider =
    NotifierProvider<_BoardExplorerVisibility, ({bool? chosen})?>(
      _BoardExplorerVisibility.new,
    );

class _BoardExplorerVisibility extends Notifier<({bool? chosen})?> {
  static const _key = 'desktop.board.explorer.visible.v1';
  Future<void> _writes = Future<void>.value();
  bool _disposed = false;

  @override
  ({bool? chosen})? build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    bool? stored;
    try {
      stored = (await SharedPreferences.getInstance()).getBool(_key);
    } catch (_) {
      // Preferences are optional; the wide Board default still applies.
    }
    if (!_disposed && state == null) state = (chosen: stored);
  }

  void setVisible(bool visible) {
    state = (chosen: visible);
    _writes = _writes
        .then((_) async {
          await (await SharedPreferences.getInstance()).setBool(_key, visible);
        })
        .catchError((Object _) {
          // The explicit choice still applies for the current session.
        });
  }
}

/// Versioned independently from other right-rail layouts so existing users
/// receive the compact engine default once, while later manual resizing stays
/// persisted under this key.
@visibleForTesting
const String desktopEngineRightRailSplitStorageKey =
    'board_pane.right_rail.engine_top.v2';

@visibleForTesting
const double desktopEngineRightRailInitialWeight = 0.1763;

@visibleForTesting
const double desktopEngineRightRailGutterThickness = 12;

/// The least height of the engine pane and of the notation under it, where
/// the right rail has room for both.
@visibleForTesting
const double desktopEngineRightRailPaneMinimum = 120;

/// What the notation yields to first on a rail too short for both
/// minimums (its event line and a line of moves), so the engine pane keeps
/// its own.
@visibleForTesting
const double desktopNotationRailFloor = 72;

/// How many hidden boards keep their Explorer tables, and for how long, so
/// going back and forth between a few boards builds nothing.
@visibleForTesting
const int maxHiddenExplorers = 3;
@visibleForTesting
const Duration hiddenExplorerKeepFor = Duration(minutes: 2);

final localOpeningTreeCatalogProvider =
    FutureProvider.autoDispose<List<LocalOpeningTreeCatalogEntry>>((ref) async {
      ref.watch(localChessLibraryProvider.select((state) => state.treeBuilds));
      return ref
          .read(localChessDatabaseRepositoryProvider)
          .listBuiltOpeningTrees();
    });

class ExplorerContinuationInsertion {
  const ExplorerContinuationInsertion({required this.ucis, this.sourceLabel});

  final List<String> ucis;
  final String? sourceLabel;
}

/// Three-page panel that lives in the right rail of the Board pane:
/// page 0 = move notation (caller-supplied), page 1 = opening explorer,
/// page 2 = indexed games for the current position.
///
/// Mirrors the mobile `_AnalysisSwipePanels` (chess_board_screen_new.dart),
/// adapted for desktop ergonomics: a forui-feel segmented switcher pinned
/// to the top so mouse users can click between pages, plus the underlying
/// `PageView` so trackpad swipes work too.
///
/// The opening explorer uses the existing `gamebaseExplorerProvider`
/// directly — we feed the current FEN + UCI move-list-up-to-cursor in a
/// `useEffect`-style listener. The Explorer page keeps the opening move table
/// on the left and the indexed games table on the right.
class NotationOpeningPanel extends ConsumerStatefulWidget {
  const NotationOpeningPanel({
    super.key,
    required this.notationChild,
    required this.currentFen,
    required this.startingFen,
    required this.lineUcis,
    required this.onPlayUciMove,
    this.onPlayEngineMove,
    this.onPlayUciLine,
    this.previewLineStep = 0,
    this.previewLineAutoplay = false,
    this.positionAutoplaying = false,
    this.onPlayPause,
    this.autoReplayShortcutLabel,
    this.hasUnseenLiveMove = false,
    this.onPreviewUciMove,
    this.onPreviewUciLine,
    this.onClearPreviewUciMove,
    this.tabId,
    this.explorerScope,
    this.localOpeningTreeIndex,
    this.localOpeningTreeTitle = '',
    this.enableLocalOpeningTreePicker = false,
    this.hideLocalOpeningTreePicker = false,
    this.onNotationVertical,
    this.onNotationStep,
    this.onNotationJumpToHead,
    this.onNotationJumpToTip,
    this.canGoBack = false,
    this.canGoForward = false,
    this.canStepForward,
    this.onFirstMove,
    this.onPreviousMove,
    this.onNextMove,
    this.onLastMove,
    this.onReturnLive,
    this.onPreviousGame,
    this.onNextGame,
    this.openExplorerShortcutLabel,
    this.firstMoveShortcutLabel,
    this.previousMoveShortcutLabel,
    this.nextMoveShortcutLabel,
    this.lastMoveShortcutLabel,
    this.previousGameShortcutLabel,
    this.nextGameShortcutLabel,
    this.leadingActions,
    this.secondaryActions = const [],
    this.trailingActions = const [],
    this.onFullToolbarWidthChanged,
    this.reportSelected = false,
    this.reportEnabled = true,
    this.showReport = true,
    this.onToggleReport,
    this.enginePanel,
    this.showEngine = true,
    this.showExplorer = true,
    this.inFront = true,
    this.explorerOpenByDefault = false,
    this.keepsExplorerChoice = true,
    this.explorerDefaultVisible = true,
    this.onRestoreEngine,
    this.phoneLayout = false,
    this.explorerLink,
  });

  /// Board tab id used to persist the active right-rail page. Null routes to
  /// the shared scratch slot so freeplay / pre-tab boots still remember the
  /// last-active page across rebuilds.
  final String? tabId;

  /// Optional fixed player scope for profile Build Tree tabs. When present,
  /// the explorer keeps the move table and position-games table restricted to
  /// that player's games while still allowing normal time/rating/result filters.
  final BoardExplorerScope? explorerScope;
  final PlayerOpeningTreeIndex? localOpeningTreeIndex;
  final String localOpeningTreeTitle;
  final bool enableLocalOpeningTreePicker;
  final bool hideLocalOpeningTreePicker;

  /// The notation widget rendered on page 0. Built by the caller so this
  /// panel doesn't have to know about the desktop board's _Ply / history.
  final Widget notationChild;

  /// Up/Down arrow handling for the Notation tab. Called when the user
  /// presses ↑ / ↓ while the Notation page has focus, so the host can move
  /// the active pointer to the visually adjacent move row.
  final ValueChanged<NotationVerticalDirection>? onNotationVertical;

  /// Left/Right step (+1 / -1). When set, the Notation tab consumes the
  /// horizontal arrows so the highlight cursor stays inside the ladder
  /// instead of bouncing through the outer BoardPane shortcuts.
  final bool Function(int delta)? onNotationStep;

  /// Home key handler for the Notation tab — jumps to the first ply.
  final VoidCallback? onNotationJumpToHead;

  /// End key handler for the Notation tab — jumps to the tip / last ply.
  final VoidCallback? onNotationJumpToTip;

  /// Optional board navigation controls rendered in the bottom strip while
  /// the Explorer is open.
  final bool canGoBack;
  final bool canGoForward;
  final bool? canStepForward;
  final VoidCallback? onFirstMove;
  final VoidCallback? onPreviousMove;
  final VoidCallback? onNextMove;
  final VoidCallback? onLastMove;

  /// While reviewing an earlier live position, the last button returns to
  /// the broadcast mainline, including from the end of a variation.
  final VoidCallback? onReturnLive;
  final VoidCallback? onPreviousGame;
  final VoidCallback? onNextGame;

  final String? openExplorerShortcutLabel;
  final String? firstMoveShortcutLabel;
  final String? previousMoveShortcutLabel;
  final String? nextMoveShortcutLabel;
  final String? lastMoveShortcutLabel;
  final String? previousGameShortcutLabel;
  final String? nextGameShortcutLabel;

  /// Board actions hosted in the pinned notation footer: leading Like,
  /// view controls and sharing, then trailing Save / Play-from-here / Info.
  final Widget? leadingActions;
  final List<Widget> secondaryActions;
  final List<Widget> trailingActions;

  /// Reports the preferred width of the move controls to the board splitter.
  final ValueChanged<double>? onFullToolbarWidthChanged;

  /// Report toggle state. The report itself renders in the engine panel and is
  /// independent of engine power. The launch button sits after the moves.
  /// Keep a dismissal action available when the notation pane is collapsed.
  final bool reportSelected;
  final bool reportEnabled;
  final bool showReport;
  final VoidCallback? onToggleReport;

  /// The engine panel, hosted as the top pane of this panel's internal
  /// engine ↕ notation split. It lives here (rather than in a sibling split)
  /// so the segment bar can be a **pinned footer** below the split —
  /// collapsing the notation pane no longer takes the bottom bar with it.
  /// When null (e.g. in isolated widget tests) the engine split is omitted and
  /// the notation content fills the pane directly.
  final Widget? enginePanel;

  /// Whether the engine pane has a list to show: engine analysis is on, or
  /// the reader chose the Toby Predicts tab (which works with the engine
  /// off). Drives collapse/restore of the engine pane so it reclaims space
  /// when both it and the report are off.
  final bool showEngine;

  /// Whether the opening explorer (and its toolbar button and `O` key) is
  /// offered. Play turns it off unless the player chose it as live help.
  final bool showExplorer;

  /// Whether this board has the front of the workspace. Behind it, the
  /// Explorer stays as it was and is told nothing new, so a live move, a
  /// replay or another board's show/hide choice never makes a hidden board
  /// ask the server. It catches up once, on the way back.
  final bool inFront;
  final bool explorerOpenByDefault;

  /// Off while boards share the screen: showing or hiding the Explorer then
  /// counts for that screen alone, and the panel goes back to how it was.
  final bool keepsExplorerChoice;

  /// What [explorerOpenByDefault] opens to while the reader has no stored
  /// show/hide choice ([boardExplorerVisibleByDefault]).
  final bool explorerDefaultVisible;

  /// Invoked when the collapsed engine rail is restored (turns the engine on).
  final VoidCallback? onRestoreEngine;

  /// The phone browser's game view, as in the phone app: the engine keeps a
  /// fixed strip over the notation and a sideways swipe on the notation
  /// brings the Explorer in its place. Report and Like come with the
  /// notation (after its last move). The phone layout's bottom bar carries
  /// the move arrows and an Explorer button ([explorerLink]).
  final bool phoneLayout;

  /// The board's Explorer key, and the phone bottom bar's Explorer button.
  final BoardExplorerLink? explorerLink;

  final String currentFen;
  final String startingFen;

  /// UCI moves played from `startingFen` up to (and including) the ply at
  /// the user's current cursor. Used by the explorer for deep aggregation
  /// past the indexed opening window.
  final List<String> lineUcis;

  /// Board-side cursor inside the transient game-continuation preview. The
  /// games tables use this to show which inline notation move is currently
  /// displayed while Space-driven autoplay is running.
  final int previewLineStep;

  /// True while the board is advancing a game-continuation preview by timer.
  final bool previewLineAutoplay;

  /// True while the board auto-replays its line, moving the position itself
  /// on a timer. The Explorer then warms no games ahead of a click and its
  /// games table waits out the replay before asking the server (see
  /// [DesktopPositionGamesTable.positionAutoplaying]).
  final bool positionAutoplaying;
  final VoidCallback? onPlayPause;
  final String? autoReplayShortcutLabel;
  final bool hasUnseenLiveMove;

  /// Called when the user activates a move row in the Explorer move table.
  /// The string is raw UCI ("e2e4", "e7e8q"); the caller applies it to the
  /// active board.
  final void Function(String uci) onPlayUciMove;

  /// Called for the global "play top engine move" shortcut while focus is
  /// inside any right-rail tab. Handling it here keeps Space reliable even
  /// when nested tab focus nodes would otherwise stop shortcut bubbling.
  final VoidCallback? onPlayEngineMove;

  /// Called when a game-table inline continuation should be inserted into
  /// the current notation tree. The list is the continuation prefix from
  /// the current board position through the focused inline move, plus a
  /// compact source-game label for notation comments.
  final ValueChanged<ExplorerContinuationInsertion>? onPlayUciLine;

  /// Called while keyboard/mouse focus moves over an Explorer candidate move.
  /// The board pane uses this to preview the resulting position without
  /// committing the move to the notation tree.
  final void Function(String uci)? onPreviewUciMove;

  /// Called while keyboard/mouse focus moves over an Explorer game row.
  /// The board pane animates this continuation from the current position,
  /// advancing ply-by-ply until the supplied line is exhausted.
  final PreviewUciLineCallback? onPreviewUciLine;

  /// Clears any transient Explorer move preview.
  final VoidCallback? onClearPreviewUciMove;

  @override
  ConsumerState<NotationOpeningPanel> createState() =>
      _NotationOpeningPanelState();
}

class _NotationOpeningPanelState extends ConsumerState<NotationOpeningPanel> {
  // One FocusScopeNode per page so the focus state of each tab survives
  // a switch. When the user flicks back to the Explorer tab, the last
  // focused row is restored automatically without an extra request.
  final List<FocusScopeNode> _pageScopes = List<FocusScopeNode>.generate(
    3,
    (i) => FocusScopeNode(debugLabel: 'right-rail-page-$i'),
    growable: false,
  );
  final FocusNode _notationFocusNode = FocusNode(debugLabel: 'notation-page');
  final _explorerSourceController = _ExplorerSourceController();

  /// The engine pane and the notation keep their state, and keyboard focus,
  /// when the rail switches between the header-only column and the split:
  /// the engine's power button does that, and so does choosing a tab in the
  /// engine header while the engine is off.
  final GlobalKey _enginePaneKey = GlobalKey(debugLabel: 'Engine pane');
  final GlobalKey _notationContentKey = GlobalKey(debugLabel: 'Notation');

  /// Controller for the internal engine ↕ notation split (index 0 = engine).
  final ResizableSplitViewController _railController =
      ResizableSplitViewController();
  double? _preReportEngineSize;

  late int _page = _readStoredPage();

  late final _places = ref.read(_explorerPlacesProvider);

  bool get _buildExplorerPage => _places[_storeKey]?.built ?? false;
  set _buildExplorerPage(bool built) =>
      _places[_storeKey] = (built: built, chosen: _explorerHere);

  /// The Explorer as last built in front; null while it is closed or dropped.
  bool _explorerShown = false;
  Widget? _explorerPage;
  Timer? _dropExplorerTimer;

  /// Hidden boards that still hold their Explorer tables, longest away first.
  static final List<_NotationOpeningPanelState> _hiddenExplorers = [];

  void _leftFront() {
    if (_explorerPage == null) return;
    _hiddenExplorers
      ..remove(this)
      ..add(this);
    _dropExplorerTimer?.cancel();
    _dropExplorerTimer = Timer(hiddenExplorerKeepFor, _dropHiddenExplorer);
    if (_hiddenExplorers.length <= maxHiddenExplorers) return;
    final oldest = _hiddenExplorers.removeAt(0);
    // This runs while the tree builds; the other panel changes after it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => oldest._dropHiddenExplorer(),
    );
  }

  void _forgetHiddenExplorer() {
    _dropExplorerTimer?.cancel();
    _dropExplorerTimer = null;
    _hiddenExplorers.remove(this);
  }

  /// Lets go of a hidden board's Explorer tables. The space stays, so the
  /// notation is not laid out again; the way back builds and syncs them.
  void _dropHiddenExplorer() {
    if (!mounted || widget.inFront) return;
    _forgetHiddenExplorer();
    if (_explorerPage != null) setState(() => _explorerPage = null);
  }

  int _pageRestoreToken = 0;

  String get _storeKey =>
      rightRailPageKey(widget.tabId, besideBoards: !widget.keepsExplorerChoice);

  int _readStoredPage() {
    final raw = ref.read(rightRailActivePageProvider(_storeKey));
    return raw.clamp(0, 2);
  }

  void _writeStoredPage(int page) {
    ref.read(rightRailActivePageProvider(_storeKey).notifier).state = page
        .clamp(0, 2);
  }

  @override
  void initState() {
    super.initState();
    if (widget.keepsExplorerChoice) _buildExplorerPage = false;
    _rememberBuiltPage(_page);
    _syncEngineRailAfterLayout();
    _phoneExplorerRequests = widget.explorerLink?.requests ?? 0;
    widget.explorerLink?.addListener(_onPhoneExplorerRequest);
  }

  /// Phone layout: the notation (page 0) and the Explorer (page 1) side by
  /// side, as the phone app's swipe panels.
  late final PageController _phonePages = PageController(
    initialPage: _page > 0 ? 1 : 0,
  );

  /// Set once a swipe starts towards the Explorer, so its page is drawn
  /// while it slides in rather than after it lands.
  bool _phoneExplorerPeek = false;

  bool _phoneExplorerShown = false;
  int _phoneExplorerRequests = 0;

  void _onPhoneExplorerRequest() {
    final link = widget.explorerLink;
    if (link == null || link.requests == _phoneExplorerRequests) return;
    _phoneExplorerRequests = link.requests;
    if (!widget.phoneLayout) {
      // Asked for while the panel is folded: it opens for this key, and must
      // then show the Explorer, not hide it.
      if (!widget.inFront && _explorerVisibleNow) return;
      return _toggleExplorerVisibility();
    }
    if (!widget.showExplorer) return;
    final target = _isExplorerVisible(null) ? 0 : 1;
    if (target == 1) setState(() => _phoneExplorerPeek = true);
    _showPhonePage(target);
  }

  void _onPhonePageChanged(int page) {
    final visible = _isExplorerVisible(null);
    if (page == 1 && !visible) _go(1);
    if (page == 0 && visible) _toggleExplorerVisibility();
  }

  bool _onPhonePagesScroll(ScrollNotification notification) {
    if (!_phoneExplorerPeek &&
        notification.depth == 0 &&
        notification.metrics.axis == Axis.horizontal &&
        notification.metrics.pixels > 1) {
      setState(() => _phoneExplorerPeek = true);
    }
    return false;
  }

  void _showPhonePage(int page) {
    if (!_phonePages.hasClients) return;
    _phonePages.animateToPage(
      page,
      duration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// Keeps the pages on the Explorer whenever it is shown some other way
  /// (a key, a stored page), and on the notation when it closes.
  void _syncPhonePages(bool explorerVisible) {
    if (_phoneExplorerShown == explorerVisible) return;
    _phoneExplorerShown = explorerVisible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.explorerLink?.report(explorerVisible);
      if (!_phonePages.hasClients) return;
      final target = explorerVisible ? 1 : 0;
      if ((_phonePages.page ?? 0).round() != target) _showPhonePage(target);
    });
  }

  /// Keep the engine ↕ notation split expanded while either the engine lines
  /// or the report is on; collapse the engine pane only when both are off.
  void _syncEngineRailAfterLayout({bool restoreWhenEnabled = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.showEngine || widget.reportSelected) {
        if (!restoreWhenEnabled) return;
        _railController.restore(0);
        return;
      }
      _railController.collapse(0, persist: false);
    });
  }

  /// Give the report room by growing the engine pane when the report opens,
  /// and restore the prior size when it closes.
  void _syncReportSizeAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.reportSelected) {
        _preReportEngineSize = _railController.sizeOf(0);
        _railController.setFraction(0, 0.75, persist: false);
        return;
      }
      final previous = _preReportEngineSize;
      _preReportEngineSize = null;
      if (previous != null && previous > 0) {
        _railController.setSize(0, previous, persist: false);
      }
    });
  }

  void _resumeEngineFromRail() => widget.onRestoreEngine?.call();

  /// The engine pane over the notation, in a rail [height] tall.
  ///
  /// Each keeps [desktopEngineRightRailPaneMinimum] where the rail has room
  /// for both. A shorter rail (a short window with the live video above)
  /// gives way in order: the notation first, down to
  /// [desktopNotationRailFloor] (it scrolls); then the engine pane, down to
  /// [EnginePanel.leastHeight], where it still shows its header, one whole
  /// line and Toby's attribution; then the notation again. Only a rail
  /// shorter than the engine pane's least height shrinks both.
  ///
  /// On choosing the Toby Predicts tab the engine pane, [width] wide, grows
  /// once toward [EnginePanel.railComfortableHeight] (the header, Toby's
  /// reading line, three whole rows and the attribution) with height the
  /// notation can spare above its minimum. After that the split's weights
  /// decide, as on Stockfish: the pane follows the reader's drags (taller
  /// and shorter) and shrinks and grows with the window
  /// ([SplitChild.comfortableOnArrival]); back on Stockfish the split
  /// returns to where it was unless the reader moved it. Moving through the
  /// game never moves the split, because that height follows the tab alone.
  List<SplitChild> _railSplitChildren(
    double height, {
    required double width,
    required Widget enginePane,
    required Widget notationContent,
  }) {
    final track = height - desktopEngineRightRailGutterThickness;
    var engineMinimum = desktopEngineRightRailPaneMinimum;
    var notationMinimum = desktopEngineRightRailPaneMinimum;
    if (track.isFinite && track < engineMinimum + notationMinimum) {
      notationMinimum = math.max(
        desktopNotationRailFloor,
        track - engineMinimum,
      );
      if (track < engineMinimum + notationMinimum) {
        engineMinimum = math.max(
          math.min(EnginePanel.leastHeight(context), engineMinimum),
          track - notationMinimum,
        );
        if (track < engineMinimum + notationMinimum) {
          notationMinimum = math.max(0, track - engineMinimum);
        }
      }
    }
    final engine = widget.enginePanel;
    final defaultHeight =
        engine is EnginePanel
            ? engine.railInitialAnalysisHeight(context, width: width)
            : null;
    final engineWeight =
        defaultHeight != null && track.isFinite && track > 0
            ? math.max(
              desktopEngineRightRailInitialWeight,
              math.min(defaultHeight, math.max(0, track - notationMinimum)) /
                  track,
            )
            : desktopEngineRightRailInitialWeight;
    return [
      SplitChild(
        minSize: engineMinimum,
        initialWeight: engineWeight,
        label: 'Engine',
        collapsedIcon: Icons.memory_rounded,
        onRestore: _resumeEngineFromRail,
        comfortableOnArrival: true,
        comfortableSize: switch (widget.enginePanel) {
          final EnginePanel engine => engine.railComfortableHeight(
            context,
            width: width,
          ),
          _ => null,
        },
        // Stockfish repaints up to 12.5 Hz. Keep it from repainting the
        // explorer and games tables below.
        child: enginePane,
      ),
      SplitChild(
        // Compact floor so the report and notation can both be resized
        // meaningfully on short windows.
        minSize: notationMinimum,
        initialWeight: 1 - engineWeight,
        label: 'Notation',
        collapsedIcon: Icons.format_list_numbered_rounded,
        child: notationContent,
      ),
    ];
  }

  void _rememberBuiltPage(int page) {
    if (page > 0) _buildExplorerPage = true;
  }

  void _setCurrentPage(int page) {
    _page = page.clamp(0, 2);
    _rememberBuiltPage(_page);
  }

  @override
  void didUpdateWidget(covariant NotationOpeningPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inFront != widget.inFront) {
      widget.inFront ? _forgetHiddenExplorer() : _leftFront();
    }
    if (!identical(oldWidget.explorerLink, widget.explorerLink)) {
      oldWidget.explorerLink?.removeListener(_onPhoneExplorerRequest);
      _phoneExplorerRequests = widget.explorerLink?.requests ?? 0;
      widget.explorerLink?.addListener(_onPhoneExplorerRequest);
      _phoneExplorerShown = !_isExplorerVisible(null);
    }
    // Engine ↕ notation split: expand while either engine or report is on;
    // collapse the engine pane only when both are off. The segment bar below
    // the split is never affected.
    final wasExpanded = oldWidget.showEngine || oldWidget.reportSelected;
    final nowExpanded = widget.showEngine || widget.reportSelected;
    if (wasExpanded != nowExpanded) {
      _syncEngineRailAfterLayout(restoreWhenEnabled: !wasExpanded);
    }
    if (oldWidget.reportSelected != widget.reportSelected) {
      _syncReportSizeAfterLayout();
    }
    final positionChanged =
        _positionKey(oldWidget.currentFen) != _positionKey(widget.currentFen) ||
        _positionKey(oldWidget.startingFen) !=
            _positionKey(widget.startingFen) ||
        !_listEquals(oldWidget.lineUcis, widget.lineUcis);
    // Tab id changed → hop to the page that was active for the new board
    // tab (or 0 if it hasn't been visited before). Without this the panel
    // would carry over `_page` from the previously-shown board tab.
    if (oldWidget.keepsExplorerChoice != widget.keepsExplorerChoice) {
      // Boards came to share the screen, or no longer do: on to the page kept
      // for that. Nothing is written on the way.
      _cancelPageRestoreLock();
      _setCurrentPage(_readStoredPage());
    } else if (oldWidget.tabId != widget.tabId) {
      if (widget.explorerOpenByDefault || oldWidget.explorerOpenByDefault) {
        _buildExplorerPage = false;
      }
      final stored = _readStoredPage();
      if (stored != _page) {
        setState(() => _setCurrentPage(stored));
        _focusActivePage();
      }
    } else if (positionChanged) {
      // A board move rebuilds this right rail. Keep whichever right-rail page
      // currently owns the keyboard instead of letting focus fall back to the
      // notation page's default scope. When the user is on Explorer or Games
      // (page 1/2), lock the page over the next few frames so the rebuild
      // storm triggered by board state, focus restore, and async pumps cannot
      // accidentally flip the tab back to Notation; this mirrors the safety
      // that explorer-move clicks already get via `_playUciMoveAndKeepActivePage`.
      if (_page != 0) {
        _restorePageAfterMutation(_page);
      } else {
        _writeStoredPage(_page);
        _focusActivePage();
      }
    }
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _forgetHiddenExplorer();
    widget.explorerLink?.removeListener(_onPhoneExplorerRequest);
    _phonePages.dispose();
    _explorerSourceController.dispose();
    _notationFocusNode.dispose();
    for (final scope in _pageScopes) {
      scope.dispose();
    }
    super.dispose();
  }

  void _focusActivePage() {
    final node = _page == 0 ? _notationFocusNode : _pageScopes[1];
    if (_page == 0 && node.hasPrimaryFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      node.requestFocus();
    });
  }

  void _ensurePageActive(int page, {bool force = false}) {
    final next = page.clamp(0, 2);
    final pageChanged = _page != next;
    if (pageChanged) {
      setState(() => _setCurrentPage(next));
    }
    _writeStoredPage(next);
    _focusActivePage();
  }

  void _activateNotation() => _ensurePageActive(0);

  void _keepExplorerActive() => _ensurePageActive(1);

  void _keepGamesActive() => _ensurePageActive(2);

  void _cancelPageRestoreLock() {
    _pageRestoreToken++;
  }

  void _restorePageAfterMutation(int page) {
    final next = page.clamp(0, 2);
    final token = ++_pageRestoreToken;

    void restore() {
      if (!mounted || token != _pageRestoreToken) return;
      _ensurePageActive(next, force: true);
    }

    void restoreAfterFrames(int frames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        restore();
        if (!mounted || token != _pageRestoreToken) return;
        if (frames > 1) {
          restoreAfterFrames(frames - 1);
          return;
        }
      });
    }

    restore();
    restoreAfterFrames(3);
  }

  void _playUciMoveAndKeepActivePage(String uci) {
    final pageBeforePlay = _page;
    widget.onPlayUciMove(uci);
    if (!mounted) return;
    _restorePageAfterMutation(pageBeforePlay);
  }

  void _insertUciLineAndKeepActivePage(
    ExplorerContinuationInsertion insertion,
  ) {
    final pageBeforeInsert = _page;
    widget.onPlayUciLine?.call(insertion);
    if (!mounted) return;
    // Inserting a continuation mutates the board/notation state, but it should
    // not override the right-rail page the user explicitly selected. Keep the
    // active tab stable; the user can switch to Notation manually when desired.
    _restorePageAfterMutation(pageBeforeInsert);
  }

  void _go(int page, {bool persist = true}) {
    if (page == _page) return;
    _cancelPageRestoreLock();
    setState(() => _setCurrentPage(page));
    if (persist) _writeStoredPage(page);
    _focusActivePage();
  }

  void _goRelative(int delta) {
    final next = (_page + delta).clamp(0, 2);
    _go(next);
  }

  /// The wide Board's Explorer preference: null until the stored choice is
  /// read, then the reader's choice or [explorerDefaultVisible].
  bool? _explorerPreference(({bool? chosen})? stored) =>
      _explorerHere ??
      (stored == null
          ? null
          : (stored.chosen ?? widget.explorerDefaultVisible));

  /// The choice made while [NotationOpeningPanel.keepsExplorerChoice] is off.
  bool? get _explorerHere =>
      widget.keepsExplorerChoice ? null : _places[_storeKey]?.chosen;

  bool _isExplorerVisible(bool? preferred) =>
      widget.showExplorer &&
      (_buildExplorerPage || _page > 0 || preferred == true);

  bool get _explorerVisibleNow => _isExplorerVisible(
    widget.explorerOpenByDefault
        ? _explorerPreference(ref.read(_boardExplorerVisibilityProvider))
        : null,
  );

  void _toggleExplorerVisibility() {
    if (!widget.showExplorer) return;
    final explorerVisible = _explorerVisibleNow;
    if (!widget.keepsExplorerChoice) {
      _places[_storeKey] = (
        built: _buildExplorerPage,
        chosen: !explorerVisible,
      );
    } else if (widget.explorerOpenByDefault) {
      ref
          .read(_boardExplorerVisibilityProvider.notifier)
          .setVisible(!explorerVisible);
    }
    if (explorerVisible) {
      setState(() {
        _buildExplorerPage = false;
        _setCurrentPage(0);
      });
      _writeStoredPage(0);
      _focusActivePage();
    } else {
      _go(1);
    }
  }

  KeyEventResult _handleRailKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space && !_hasAnyModifierPressed()) {
      if (widget.onPlayEngineMove == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) widget.onPlayEngineMove!.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyO && !_hasAnyModifierPressed()) {
      if (event is KeyDownEvent) {
        _toggleExplorerVisibility();
      }
      return KeyEventResult.handled;
    }
    final hasModifier = _hasAnyModifierPressed();
    // Bare ←/→ must step notation on every right-rail page, never switch the
    // top-level tab. Inner Explorer/Games Focus normally handles these first
    // (table-row navigation, game-continuation step) and returns `handled`,
    // so this branch only fires when their Focus isn't the leaf — without it
    // the event would bubble to the global Shortcuts map where a remapped or
    // chord-matching activator could flip the rail tab back to Notation.
    if (!hasModifier) {
      if (key == LogicalKeyboardKey.arrowRight) {
        widget.onNotationStep?.call(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        widget.onNotationStep?.call(-1);
        return KeyEventResult.handled;
      }
    }
    if (hasModifier) {
      if (_isRightRailNextTabChord(event)) {
        _goRelative(1);
        return KeyEventResult.handled;
      }
      if (_isRightRailPreviousTabChord(event)) {
        _goRelative(-1);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _showGamesForMove(String uci) {
    setState(() {
      _setCurrentPage(2);
    });
    _writeStoredPage(2);
    _focusActivePage();
  }

  static String _positionKey(String fen) =>
      fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

  static bool _isInitialPositionFen(String fen) =>
      _positionKey(fen) == _positionKey(Chess.initial.fen);

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(rightRailActivePageProvider(_storeKey), (previous, next) {
      final page = next.clamp(0, 2);
      if (page != _page) _go(page, persist: false);
    });
    // A sign-in or a membership change can unlock what a hidden Explorer
    // shows: it is read again on the way back, not from behind.
    ref.listen(webVisitorProvider, (_, _) => _dropHiddenExplorer());
    ref.listen(subscriptionProvider, (_, _) => _dropHiddenExplorer());
    if (widget.inFront) {
      _explorerShown = _isExplorerVisible(
        widget.explorerOpenByDefault && widget.showExplorer
            ? _explorerPreference(ref.watch(_boardExplorerVisibilityProvider))
            : null,
      );
    }
    final explorerVisible = _explorerShown;
    final buildExplorerPage =
        explorerVisible || (widget.phoneLayout && _phoneExplorerPeek);
    final notationPane = FocusScope(
      node: _pageScopes[0],
      child: _NotationKeyboardArea(
        active: _page == 0,
        focusNode: _notationFocusNode,
        onActivate: _activateNotation,
        onVertical: widget.onNotationVertical,
        onStep: widget.onNotationStep,
        onJumpToHead: widget.onNotationJumpToHead,
        onJumpToTip: widget.onNotationJumpToTip,
        child: widget.notationChild,
      ),
    );
    if (widget.inFront) {
      _explorerPage =
          buildExplorerPage
              ? _OpeningExplorerPage(
                tabId: widget.tabId,
                active: explorerVisible,
                activeSection: _page,
                currentFen: widget.currentFen,
                startingFen: widget.startingFen,
                lineUcis: widget.lineUcis,
                previewLineStep: widget.previewLineStep,
                previewLineAutoplay: widget.previewLineAutoplay,
                positionAutoplaying: widget.positionAutoplaying,
                onPlayUciMove: _playUciMoveAndKeepActivePage,
                onPlayUciLine:
                    widget.onPlayUciLine == null
                        ? null
                        : _insertUciLineAndKeepActivePage,
                onPreviewUciMove: widget.onPreviewUciMove,
                onPreviewUciLine: widget.onPreviewUciLine,
                onClearPreviewUciMove: widget.onClearPreviewUciMove,
                onShowGames: _showGamesForMove,
                onNotationStep: widget.onNotationStep,
                onKeepNotationActive: _activateNotation,
                onKeepExplorerActive: _keepExplorerActive,
                onKeepGamesActive: _keepGamesActive,
                explorerScope: widget.explorerScope,
                localOpeningTreeIndex: widget.localOpeningTreeIndex,
                localOpeningTreeTitle: widget.localOpeningTreeTitle,
                enableLocalOpeningTreePicker:
                    widget.enableLocalOpeningTreePicker,
                hideLocalOpeningTreePicker: widget.hideLocalOpeningTreePicker,
                sourceController: _explorerSourceController,
                exactFenSearch: !_isInitialPositionFen(widget.startingFen),
                phoneLayout: widget.phoneLayout,
              )
              : null;
    }
    final explorerPane = FocusScope(
      node: _pageScopes[1],
      child: _explorerPage ?? ColoredBox(color: context.chessColors.panel),
    );
    // Source and filters belong to the explorer, even when its tables are
    // independently resized. A phone keeps these actions in its own footer.
    final desktopExplorer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _explorerSourceController,
          builder:
              (context, _) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  spacing: 4,
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 16,
                      color: context.chessColors.accent,
                    ),
                    if (_explorerSourceController.available)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _ExplorerSourceButton(
                            controller: _explorerSourceController,
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          'Opening explorer',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.foreground,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    SizedBox(
                      key: const ValueKey('board-explorer-filters'),
                      height: 40,
                      child: ExplorerFiltersPopoverButton(
                        boardToolbar: true,
                        scopedPlayer: widget.explorerScope?.player,
                      ),
                    ),
                    _RailIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Close explorer',
                      width: 28,
                      height: 28,
                      glyphSize: 17,
                      onTap: _toggleExplorerVisibility,
                    ),
                  ],
                ),
              ),
        ),
        Expanded(child: RepaintBoundary(child: explorerPane)),
      ],
    );
    final buildTreeScoped = widget.explorerScope != null;
    if (widget.phoneLayout) _syncPhonePages(explorerVisible);
    final compact = CompactBoardWorkspace.footerActionsOf(context) != null;
    final pageScroll = CompactBoardWorkspace.usesPageScrollOf(context);
    final Widget notationStack =
        widget.phoneLayout
            // A phone has no height for both: a sideways swipe on the
            // notation brings the Explorer in its place, as in the phone app.
            ? NotificationListener<ScrollNotification>(
              onNotification: _onPhonePagesScroll,
              child: PageView(
                key: const ValueKey('phone-notation-pages'),
                controller: _phonePages,
                onPageChanged: _onPhonePageChanged,
                children: [
                  ExcludeFocus(
                    excluding: explorerVisible,
                    child: ScrollDragHandoff(child: notationPane),
                  ),
                  // The Explorer scrolls its moves and their games as one
                  // list, so a short phone reaches every row.
                  RepaintBoundary(child: explorerPane),
                ],
              ),
            )
            : explorerVisible && pageScroll
            ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 360, child: desktopExplorer),
                if (!buildTreeScoped) notationPane,
              ],
            )
            : explorerVisible
            ? ResizableSplitView(
              axis: Axis.vertical,
              storageKey:
                  buildTreeScoped
                      ? 'desktop.board.right-rail.notation-explorer-stack.build-tree.v1'
                      : 'desktop.board.right-rail.notation-explorer-stack.v1',
              gutterThickness: 6,
              children: [
                SplitChild(
                  minSize: 150,
                  initialWeight: 0.42,
                  initialCollapsed: buildTreeScoped,
                  label: 'Notation',
                  collapsedIcon: Icons.format_list_numbered_rounded,
                  child: notationPane,
                ),
                SplitChild(
                  minSize: 220,
                  initialWeight: 0.58,
                  label: 'Explorer',
                  collapsedIcon: Icons.menu_book_outlined,
                  child: desktopExplorer,
                ),
              ],
            )
            : notationPane;
    final Widget notationContent = KeyedSubtree(
      key: _notationContentKey,
      child: notationStack,
    );
    final enginePanel = widget.enginePanel;
    final Widget? enginePane =
        enginePanel == null
            ? null
            : RepaintBoundary(key: _enginePaneKey, child: enginePanel);
    final toolbar = _SegmentBar(
      showExplorer: widget.showExplorer,
      explorerOpen: explorerVisible,
      onToggleExplorer: _toggleExplorerVisibility,
      reportSelected: widget.reportSelected,
      reportEnabled: widget.reportEnabled,
      showReport: widget.showReport,
      onToggleReport: widget.onToggleReport,
      sourceController: _explorerSourceController,
      explorerScope: widget.explorerScope,
      canGoBack: widget.canGoBack,
      canGoForward: widget.canGoForward,
      canStepForward: widget.canStepForward,
      onFirstMove: widget.onFirstMove,
      onPreviousMove: widget.onPreviousMove,
      onNextMove: widget.onNextMove,
      onLastMove: widget.onLastMove,
      onReturnLive: widget.onReturnLive,
      onPlayPause: widget.onPlayPause,
      isPlaying: widget.positionAutoplaying,
      autoReplayShortcutLabel: widget.autoReplayShortcutLabel,
      hasUnseenLiveMove: widget.hasUnseenLiveMove,
      onPreviousGame: widget.onPreviousGame,
      onNextGame: widget.onNextGame,
      openExplorerShortcutLabel: widget.openExplorerShortcutLabel,
      firstMoveShortcutLabel: widget.firstMoveShortcutLabel,
      previousMoveShortcutLabel: widget.previousMoveShortcutLabel,
      nextMoveShortcutLabel: widget.nextMoveShortcutLabel,
      lastMoveShortcutLabel: widget.lastMoveShortcutLabel,
      previousGameShortcutLabel: widget.previousGameShortcutLabel,
      nextGameShortcutLabel: widget.nextGameShortcutLabel,
      leadingActions: widget.leadingActions,
      secondaryActions: widget.secondaryActions,
      trailingActions: widget.trailingActions,
      onFullWidthChanged: widget.onFullToolbarWidthChanged,
    );
    if (pageScroll) {
      return Focus(
        onKeyEvent: _handleRailKey,
        child: ColoredBox(
          color: context.chessColors.panel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              toolbar,
              if (enginePane != null)
                if (widget.showEngine || widget.reportSelected)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final height =
                          enginePanel is EnginePanel
                              ? enginePanel.railComfortableHeight(
                                    context,
                                    width: constraints.maxWidth,
                                  ) ??
                                  enginePanel.railInitialAnalysisHeight(
                                    context,
                                    width: constraints.maxWidth,
                                  )
                              : null;
                      return SizedBox(
                        height: math.max(
                          widget.reportSelected ? 400 : 0,
                          height ?? 160,
                        ),
                        child: enginePane,
                      );
                    },
                  )
                else
                  enginePane,
              notationContent,
            ],
          ),
        ),
      );
    }

    return Focus(
      onKeyEvent: _handleRailKey,
      child: Container(
        color: context.chessColors.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Engine ↕ notation split. The segment bar below is NOT part of
            // this split, so collapsing the notation pane keeps the bottom
            // toolbar pinned and visible.
            Expanded(
              child:
                  enginePane == null
                      ? notationContent
                      : widget.phoneLayout
                      ? LayoutBuilder(
                        builder: (context, constraints) {
                          final report =
                              widget.reportSelected && !explorerVisible;
                          final hide =
                              explorerVisible ||
                              (!widget.showEngine && !report);
                          final height =
                              report
                                  ? constraints.maxHeight
                                  : phoneEngineStripHeight(
                                    track: constraints.maxHeight,
                                    leastHeight: EnginePanel.leastHeight(
                                      context,
                                    ),
                                    preferredHeight: switch (enginePanel) {
                                      final EnginePanel engine => engine
                                          .railInitialAnalysisHeight(
                                            context,
                                            width: constraints.maxWidth,
                                          ),
                                      _ => null,
                                    },
                                    reportSelected: false,
                                  );
                          // Keep the report controller mounted when switching
                          // to Explorer or pausing the engine. Reopening the
                          // panel starts with its lines in view.
                          return EngineAnalysisPage(
                            engineCap: hide ? 0 : height,
                            pinned: report,
                            analysisScrollable: () {
                              final root = _notationContentKey.currentContext;
                              return root == null
                                  ? null
                                  : visibleVerticalScrollableIn(root);
                            },
                            engine: Offstage(
                              offstage: hide,
                              child: TickerMode(
                                enabled: !hide,
                                child: SizedBox(
                                  key: const ValueKey('phone-engine-strip'),
                                  height: math.max(54, height),
                                  child: Column(
                                    children: [
                                      if (report)
                                        Row(
                                          children: [
                                            const SizedBox(width: 16),
                                            const Expanded(
                                              child: Text(
                                                'Game report',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            PhoneGameIconButton(
                                              key: const ValueKey(
                                                'phone-report-close',
                                              ),
                                              icon: Icons.close_rounded,
                                              label: 'Close report',
                                              onPress: widget.onToggleReport,
                                            ),
                                          ],
                                        ),
                                      Expanded(
                                        child: ScrollDragHandoff(
                                          enabled: !report,
                                          child: enginePane,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            analysis: Offstage(
                              offstage: report,
                              child: notationContent,
                            ),
                          );
                        },
                      )
                      : !widget.showEngine && !widget.reportSelected
                      ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Keep only the compact Stockfish header in flow
                          // while analysis/report content is off. The previous
                          // collapsed split reserved a blank strip and painted
                          // an engine chip in its center.
                          enginePane,
                          Expanded(child: notationContent),
                        ],
                      )
                      : compact
                      ? LayoutBuilder(
                        builder:
                            (context, constraints) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight:
                                        constraints.maxHeight *
                                        (widget.reportSelected ? .65 : .5),
                                  ),
                                  child: enginePane,
                                ),
                                Expanded(child: notationContent),
                              ],
                            ),
                      )
                      : LayoutBuilder(
                        builder:
                            (context, constraints) => ResizableSplitView(
                              axis: Axis.vertical,
                              controller: _railController,
                              storageKey: desktopEngineRightRailSplitStorageKey,
                              // A visible neutral line marks the existing
                              // drag target for revealing more analysis rows.
                              gutterThickness:
                                  desktopEngineRightRailGutterThickness,
                              gutterColor: context.chessColors.muted,
                              children: _railSplitChildren(
                                constraints.maxHeight,
                                width: constraints.maxWidth,
                                enginePane: enginePane,
                                notationContent: notationContent,
                              ),
                            ),
                      ),
            ),
            _SegmentBar(
              phoneLayout: widget.phoneLayout,
              showExplorer: widget.showExplorer,
              explorerOpen: explorerVisible,
              onToggleExplorer: _toggleExplorerVisibility,
              reportSelected: widget.reportSelected,
              reportEnabled: widget.reportEnabled,
              showReport: widget.showReport,
              onToggleReport: widget.onToggleReport,
              sourceController: _explorerSourceController,
              explorerScope: widget.explorerScope,
              canGoBack: widget.canGoBack,
              canGoForward: widget.canGoForward,
              canStepForward: widget.canStepForward,
              onFirstMove: widget.onFirstMove,
              onPreviousMove: widget.onPreviousMove,
              onNextMove: widget.onNextMove,
              onLastMove: widget.onLastMove,
              onReturnLive: widget.onReturnLive,
              onPlayPause: widget.onPlayPause,
              isPlaying: widget.positionAutoplaying,
              autoReplayShortcutLabel: widget.autoReplayShortcutLabel,
              hasUnseenLiveMove: widget.hasUnseenLiveMove,
              onPreviousGame: widget.onPreviousGame,
              onNextGame: widget.onNextGame,
              openExplorerShortcutLabel: widget.openExplorerShortcutLabel,
              firstMoveShortcutLabel: widget.firstMoveShortcutLabel,
              previousMoveShortcutLabel: widget.previousMoveShortcutLabel,
              nextMoveShortcutLabel: widget.nextMoveShortcutLabel,
              lastMoveShortcutLabel: widget.lastMoveShortcutLabel,
              previousGameShortcutLabel: widget.previousGameShortcutLabel,
              nextGameShortcutLabel: widget.nextGameShortcutLabel,
              leadingActions: widget.leadingActions,
              secondaryActions: widget.secondaryActions,
              trailingActions: widget.trailingActions,
              onFullWidthChanged: widget.onFullToolbarWidthChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// The engine strip's height over the phone game's notation: the rail's
/// usual three-row start, never more than [maxShare] of the panel, so the
/// moves stay readable. The report, when open, takes most of the panel.
@visibleForTesting
double phoneEngineStripHeight({
  required double track,
  required double leastHeight,
  required double? preferredHeight,
  required bool reportSelected,
  double maxShare = .45,
}) {
  if (!track.isFinite || track <= 0) return 0;
  final cap = track * (reportSelected ? .72 : maxShare);
  final wanted = reportSelected ? cap : (preferredHeight ?? 150);
  // Keep room for a row of moves and the 44 px footer on short games.
  // A compact header and one line need 60 px. Below that threshold the
  // reader can still scroll the engine away to see the whole notation.
  final floor = math.min(leastHeight, track * .5);
  final limit = reportSelected ? track : math.max(60.0, track - 82);
  return math.max(
    0,
    math.min(
      math.min(track - 1, limit),
      math.max(floor, math.min(wanted, cap)),
    ),
  );
}

bool _isRightRailNextTabChord(KeyEvent event) {
  return debugIsRightRailNextTabChord(
    key: event.logicalKey,
    character: event.character,
    isMac: keyboardUsesMacModifiers,
    ctrl: _isControlPressed(),
    alt: _isAltPressed(),
    shift: HardwareKeyboard.instance.isShiftPressed,
    meta: _isMetaPressed(),
  );
}

bool _isRightRailPreviousTabChord(KeyEvent event) {
  return debugIsRightRailPreviousTabChord(
    key: event.logicalKey,
    character: event.character,
    isMac: keyboardUsesMacModifiers,
    ctrl: _isControlPressed(),
    alt: _isAltPressed(),
    shift: HardwareKeyboard.instance.isShiftPressed,
    meta: _isMetaPressed(),
  );
}

@visibleForTesting
bool debugIsRightRailNextTabChord({
  required LogicalKeyboardKey key,
  required bool isMac,
  String? character,
  bool ctrl = false,
  bool alt = false,
  bool shift = false,
  bool meta = false,
}) {
  if (alt && !ctrl && !meta && !shift) {
    return key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown;
  }
  if (shift && !ctrl && !alt && !meta) {
    return key == LogicalKeyboardKey.arrowDown;
  }
  final primary = isMac ? (meta && !ctrl) : (ctrl && !meta);
  if (!primary || alt) return false;
  return key == LogicalKeyboardKey.greater ||
      key == LogicalKeyboardKey.period ||
      key == LogicalKeyboardKey.arrowRight ||
      character == '>';
}

@visibleForTesting
bool debugIsRightRailPreviousTabChord({
  required LogicalKeyboardKey key,
  required bool isMac,
  String? character,
  bool ctrl = false,
  bool alt = false,
  bool shift = false,
  bool meta = false,
}) {
  if (alt && !ctrl && !meta && !shift) {
    return key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp;
  }
  if (shift && !ctrl && !alt && !meta) {
    return key == LogicalKeyboardKey.arrowUp;
  }
  final primary = isMac ? (meta && !ctrl) : (ctrl && !meta);
  if (!primary || alt) return false;
  return key == LogicalKeyboardKey.less ||
      key == LogicalKeyboardKey.comma ||
      key == LogicalKeyboardKey.arrowLeft ||
      character == '<';
}

@visibleForTesting
bool debugShouldActivateExplorerGamesPanel({required bool pageActive}) {
  return pageActive;
}

class _ExplorerSourceController extends ChangeNotifier {
  bool _available = false;
  String _label = 'Global';
  String? _selectedDatabaseId;
  List<LocalOpeningTreeCatalogEntry> _localTrees = const [];
  VoidCallback? _selectGlobal;
  ValueChanged<LocalOpeningTreeCatalogEntry>? _selectLocal;

  bool get available => _available;
  String get label => _label;
  String? get selectedDatabaseId => _selectedDatabaseId;
  List<LocalOpeningTreeCatalogEntry> get localTrees => _localTrees;

  void update({
    required String label,
    required String? selectedDatabaseId,
    required List<LocalOpeningTreeCatalogEntry> localTrees,
    required VoidCallback selectGlobal,
    required ValueChanged<LocalOpeningTreeCatalogEntry> selectLocal,
  }) {
    final nextTrees = List<LocalOpeningTreeCatalogEntry>.unmodifiable(
      localTrees,
    );
    final changed =
        !_available ||
        _label != label ||
        _selectedDatabaseId != selectedDatabaseId ||
        !_sameTreeCatalog(_localTrees, nextTrees);
    _available = true;
    _label = label;
    _selectedDatabaseId = selectedDatabaseId;
    _localTrees = nextTrees;
    _selectGlobal = selectGlobal;
    _selectLocal = selectLocal;
    if (changed) notifyListeners();
  }

  void clear() {
    if (!_available) return;
    _available = false;
    _selectGlobal = null;
    _selectLocal = null;
    notifyListeners();
  }

  void selectGlobal() => _selectGlobal?.call();

  void selectLocal(LocalOpeningTreeCatalogEntry tree) {
    _selectLocal?.call(tree);
  }
}

bool _sameTreeCatalog(
  List<LocalOpeningTreeCatalogEntry> left,
  List<LocalOpeningTreeCatalogEntry> right,
) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i].databaseId != right[i].databaseId ||
        left[i].title != right[i].title ||
        left[i].gameCount != right[i].gameCount) {
      return false;
    }
  }
  return true;
}

class _ExplorerSourceButton extends StatelessWidget {
  const _ExplorerSourceButton({required this.controller});

  final _ExplorerSourceController controller;

  @override
  Widget build(BuildContext context) => DesktopTooltip(
    message: 'Choose opening explorer source',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown:
          (details) =>
              unawaited(_showSourceMenu(context, details.globalPosition)),
      child: Container(
        key: const ValueKey('opening-explorer-source-button'),
        height: 40,
        constraints: const BoxConstraints(minWidth: 68, maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: context.chessColors.accent.withValues(alpha: 0.12),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.42),
          ),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.storage_rounded,
              size: 20,
              color: context.chessColors.accent,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                controller.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.chessColors.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.expand_more_rounded,
              size: 20,
              color: context.chessColors.accent,
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _showSourceMenu(BuildContext context, Offset position) async {
    final selected = controller.selectedDatabaseId;
    final picked = await showDesktopContextMenu<String>(
      context: context,
      position: position,
      width: 300,
      entries: [
        DesktopContextMenuItem<String>(
          value: 'global',
          icon: selected == null ? Icons.check_rounded : Icons.public_rounded,
          label: 'Global',
        ),
        for (final tree in controller.localTrees)
          DesktopContextMenuItem<String>(
            value: tree.databaseId,
            icon:
                tree.databaseId == selected
                    ? Icons.check_rounded
                    : Icons.account_tree_outlined,
            label: _treeMenuLabel(tree),
          ),
      ],
    );
    if (picked == null) return;
    if (picked == 'global') {
      controller.selectGlobal();
      return;
    }
    for (final tree in controller.localTrees) {
      if (tree.databaseId == picked) {
        controller.selectLocal(tree);
        return;
      }
    }
  }
}

class _SegmentBar extends ConsumerWidget {
  const _SegmentBar({
    this.phoneLayout = false,
    this.showExplorer = true,
    required this.explorerOpen,
    required this.onToggleExplorer,
    required this.reportSelected,
    required this.reportEnabled,
    required this.showReport,
    this.onToggleReport,
    required this.sourceController,
    required this.explorerScope,
    required this.canGoBack,
    required this.canGoForward,
    this.canStepForward,
    this.onFirstMove,
    this.onPreviousMove,
    this.onNextMove,
    this.onLastMove,
    this.onReturnLive,
    this.onPreviousGame,
    this.onNextGame,
    this.openExplorerShortcutLabel,
    this.firstMoveShortcutLabel,
    this.previousMoveShortcutLabel,
    this.nextMoveShortcutLabel,
    this.lastMoveShortcutLabel,
    this.previousGameShortcutLabel,
    this.nextGameShortcutLabel,
    this.leadingActions,
    this.secondaryActions = const [],
    this.trailingActions = const [],
    this.onFullWidthChanged,
    this.onPlayPause,
    this.isPlaying = false,
    this.autoReplayShortcutLabel,
    this.hasUnseenLiveMove = false,
  });

  /// The phone game view: this row only holds the open Explorer's source
  /// and filters. Report and Like are in the notation's scroll.
  final bool phoneLayout;
  final bool showExplorer;
  final bool explorerOpen;
  final VoidCallback onToggleExplorer;
  final bool reportSelected;
  final bool reportEnabled;
  final bool showReport;
  final VoidCallback? onToggleReport;
  final _ExplorerSourceController sourceController;
  final BoardExplorerScope? explorerScope;
  final bool canGoBack;
  final bool canGoForward;
  final bool? canStepForward;
  final VoidCallback? onFirstMove;
  final VoidCallback? onPreviousMove;
  final VoidCallback? onNextMove;
  final VoidCallback? onLastMove;
  final VoidCallback? onReturnLive;
  final VoidCallback? onPreviousGame;
  final VoidCallback? onNextGame;
  final String? openExplorerShortcutLabel;
  final String? firstMoveShortcutLabel;
  final String? previousMoveShortcutLabel;
  final String? nextMoveShortcutLabel;
  final String? lastMoveShortcutLabel;
  final String? previousGameShortcutLabel;
  final String? nextGameShortcutLabel;
  final Widget? leadingActions;
  final List<Widget> secondaryActions;
  final List<Widget> trailingActions;
  final ValueChanged<double>? onFullWidthChanged;
  final VoidCallback? onPlayPause;
  final bool isPlaying;
  final String? autoReplayShortcutLabel;
  final bool hasUnseenLiveMove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scopedPlayer = explorerScope?.player;
    if (phoneLayout) {
      // Report and Like sit inside the notation, after the last move, as in
      // the phone app; this row only carries the open Explorer's source and
      // filters. Moves, games and the Explorer button are in the phone's bars.
      if (!explorerOpen) return const SizedBox.shrink();
      return Container(
        key: const ValueKey('phone-notation-footer'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: context.chessColors.panel,
          border: Border(top: BorderSide(color: context.chessColors.divider)),
        ),
        child: ListenableBuilder(
          listenable: sourceController,
          builder:
              (context, _) => Row(
                spacing: 6,
                children: [
                  if (sourceController.available)
                    Flexible(
                      child: _ExplorerSourceButton(
                        controller: sourceController,
                      ),
                    ),
                  SizedBox(
                    key: const ValueKey('board-explorer-filters'),
                    height: 40,
                    child: ExplorerFiltersPopoverButton(
                      boardToolbar: true,
                      scopedPlayer: scopedPlayer,
                    ),
                  ),
                ],
              ),
        ),
      );
    }
    final hasNavigationControls =
        onFirstMove != null ||
        onPreviousMove != null ||
        onNextMove != null ||
        onLastMove != null ||
        onReturnLive != null ||
        onPlayPause != null;
    final phoneActions = CompactBoardWorkspace.footerActionsOf(context);
    final navigation =
        hasNavigationControls
            ? _ExplorerNavigationCluster(
              compact: phoneActions == null,
              canGoBack: canGoBack,
              canGoForward: canGoForward,
              canStepForward: canStepForward,
              onFirstMove: onFirstMove,
              onPreviousMove: onPreviousMove,
              onNextMove: onNextMove,
              onLastMove: onLastMove,
              onReturnLive: onReturnLive,
              onPlayPause: onPlayPause,
              isPlaying: isPlaying,
              hasUnseenLiveMove: hasUnseenLiveMove,
              autoReplayShortcutLabel: autoReplayShortcutLabel,
              firstMoveShortcutLabel: firstMoveShortcutLabel,
              previousMoveShortcutLabel: previousMoveShortcutLabel,
              nextMoveShortcutLabel: nextMoveShortcutLabel,
              lastMoveShortcutLabel: lastMoveShortcutLabel,
            )
            : null;
    final primary = <Widget>[
      if (leadingActions != null) leadingActions!,
      if (showExplorer)
        _RailIconButton(
          key: const ValueKey('board-explorer'),
          icon: Icons.menu_book_outlined,
          tooltip: _tooltipWithShortcut(
            explorerOpen ? 'Hide Explorer' : 'Open Explorer',
            openExplorerShortcutLabel,
          ),
          selected: explorerOpen,
          onTap: onToggleExplorer,
          width: 46,
          height: 40,
          glyphSize: 19,
          boxed: true,
        ),
    ];
    final utilities = <Widget>[
      ...?phoneActions,
      ...secondaryActions,
      ...trailingActions,
      if (reportSelected && showReport && onToggleReport != null)
        _RailIconButton(
          key: const ValueKey('board-close-report'),
          icon: Icons.close_rounded,
          tooltip: 'Close game report',
          onTap: onToggleReport!,
          enabled: reportEnabled,
          selected: true,
        ),
    ];
    final gameNavigation = <Widget>[
      if (onPreviousGame != null)
        _RailIconButton(
          key: const ValueKey('board-previous-game'),
          icon: Icons.keyboard_double_arrow_left_rounded,
          tooltip: _tooltipWithShortcut(
            'Previous game',
            previousGameShortcutLabel,
          ),
          onTap: onPreviousGame!,
          glyphSize: 21,
          width: 38,
          height: 36,
        ),
      if (onNextGame != null)
        _RailIconButton(
          key: const ValueKey('board-next-game'),
          icon: Icons.keyboard_double_arrow_right_rounded,
          tooltip: _tooltipWithShortcut('Next game', nextGameShortcutLabel),
          onTap: onNextGame!,
          glyphSize: 21,
          width: 38,
          height: 36,
        ),
    ];
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: phoneActions == null ? 14 : 10,
        vertical: phoneActions == null ? 8 : 4,
      ),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final divider = Padding(
            padding: EdgeInsets.symmetric(
              horizontal: constraints.maxWidth < 290 ? 4 : 9,
            ),
            child: SizedBox(
              width: 1,
              height: 20,
              child: ColoredBox(color: context.chessColors.divider),
            ),
          );
          final reportWidth = onFullWidthChanged;
          if (phoneActions == null && reportWidth != null) {
            // This is the splitter's compact floor, not a measurement of
            // the current row. Never force the board narrower when a game
            // receives likes or when a conditional action becomes available.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) reportWidth(264);
            });
          }
          final actions = Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: constraints.maxWidth >= 380 ? 8 : 2,
                      children: utilities,
                    ),
                  ),
                ),
              ),
              if (gameNavigation.isNotEmpty) ...[
                if (utilities.isNotEmpty) divider,
                ...gameNavigation,
              ],
            ],
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              if (phoneActions == null) ...[
                Row(
                  children: [
                    if (primary.isNotEmpty) ...[
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              navigation == null
                                  ? constraints.maxWidth
                                  : math.max(98, constraints.maxWidth * .34),
                          maxHeight: 40,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: primary,
                          ),
                        ),
                      ),
                      if (navigation != null) divider,
                    ],
                    if (navigation != null) Expanded(child: navigation),
                  ],
                ),
                if (utilities.isNotEmpty || gameNavigation.isNotEmpty)
                  SizedBox(height: 36, child: actions),
              ] else ...[
                SingleChildScrollView(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [...primary, ...utilities, ...gameNavigation],
                  ),
                ),
                if (navigation != null) navigation,
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Exposes the actual Explorer navigation controls without remote providers.
@visibleForTesting
Widget explorerNavigationClusterForTesting({
  required bool canGoForward,
  bool? canStepForward,
  required VoidCallback onNext,
  required VoidCallback onLast,
}) => _ExplorerNavigationCluster(
  canGoBack: false,
  canGoForward: canGoForward,
  canStepForward: canStepForward,
  onNextMove: onNext,
  onLastMove: onLast,
);

/// Exposes the production footer without network-backed notation providers.
@visibleForTesting
Widget boardToolbarForTesting({
  required bool canGoBack,
  required bool canGoForward,
  bool? canStepForward,
  required VoidCallback onFirst,
  required VoidCallback onPrevious,
  required VoidCallback onNext,
  required VoidCallback onLast,
  required VoidCallback onPlayPause,
  bool isPlaying = false,
  bool hasUnseenLiveMove = false,
  VoidCallback? onReturnLive,
  VoidCallback? onPreviousGame,
  VoidCallback? onNextGame,
  Widget? leadingActions,
  List<Widget> secondaryActions = const [],
  List<Widget> trailingActions = const [],
}) => _SegmentBar(
  explorerOpen: false,
  onToggleExplorer: () {},
  reportSelected: false,
  reportEnabled: true,
  showReport: true,
  onToggleReport: () {},
  sourceController: _ExplorerSourceController(),
  explorerScope: null,
  canGoBack: canGoBack,
  canGoForward: canGoForward,
  canStepForward: canStepForward,
  onFirstMove: onFirst,
  onPreviousMove: onPrevious,
  onNextMove: onNext,
  onLastMove: onLast,
  onPlayPause: onPlayPause,
  isPlaying: isPlaying,
  hasUnseenLiveMove: hasUnseenLiveMove,
  onReturnLive: onReturnLive,
  onPreviousGame: onPreviousGame,
  onNextGame: onNextGame,
  leadingActions: leadingActions,
  secondaryActions: secondaryActions,
  trailingActions: trailingActions,
);

/// The board toolbar's first / previous / play / next / last strip, for a
/// surface that shows a board without the full toolbar (the Library and
/// collection previews). Same buttons, same look, so a preview steps through
/// a game exactly the way the board does.
class BoardMoveNavigationStrip extends StatelessWidget {
  const BoardMoveNavigationStrip({
    super.key,
    required this.canGoBack,
    required this.canGoForward,
    required this.onFirst,
    required this.onPrevious,
    required this.onNext,
    required this.onLast,
    this.onPlayPause,
    this.isPlaying = false,
    this.firstMoveShortcutLabel,
    this.previousMoveShortcutLabel,
    this.nextMoveShortcutLabel,
    this.lastMoveShortcutLabel,
    this.autoReplayShortcutLabel,
    this.canStepForward,
    this.hasUnseenLiveMove = false,
    this.beside = false,
  });

  final bool canGoBack, canGoForward, isPlaying, hasUnseenLiveMove;
  final bool? canStepForward;

  /// As high as the [BoardToolbarButton]s next to it.
  final bool beside;
  final VoidCallback onFirst, onPrevious, onNext, onLast;
  final VoidCallback? onPlayPause;
  final String? firstMoveShortcutLabel,
      previousMoveShortcutLabel,
      nextMoveShortcutLabel,
      lastMoveShortcutLabel,
      autoReplayShortcutLabel;

  @override
  Widget build(BuildContext context) => _ExplorerNavigationCluster(
    compact: beside,
    canStepForward: canStepForward,
    hasUnseenLiveMove: hasUnseenLiveMove,
    autoReplayShortcutLabel: autoReplayShortcutLabel,
    canGoBack: canGoBack,
    canGoForward: canGoForward,
    onFirstMove: onFirst,
    onPreviousMove: onPrevious,
    onNextMove: onNext,
    onLastMove: onLast,
    onPlayPause: onPlayPause,
    isPlaying: isPlaying,
    firstMoveShortcutLabel: firstMoveShortcutLabel,
    previousMoveShortcutLabel: previousMoveShortcutLabel,
    nextMoveShortcutLabel: nextMoveShortcutLabel,
    lastMoveShortcutLabel: lastMoveShortcutLabel,
  );
}

/// The board toolbar's large button, as the Explorer has it, for a row beside
/// [BoardMoveNavigationStrip].
class BoardToolbarButton extends StatelessWidget {
  const BoardToolbarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
    this.width = 46,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;
  final double width;

  @override
  Widget build(BuildContext context) => _RailIconButton(
    icon: icon,
    tooltip: tooltip,
    onTap: onTap,
    selected: selected,
    width: width,
    height: 40,
    glyphSize: 21,
    boxed: true,
  );
}

class _ExplorerNavigationCluster extends StatelessWidget {
  const _ExplorerNavigationCluster({
    required this.canGoBack,
    required this.canGoForward,
    this.canStepForward,
    this.onFirstMove,
    this.onPreviousMove,
    this.onNextMove,
    this.onLastMove,
    this.onReturnLive,
    this.onPlayPause,
    this.isPlaying = false,
    this.hasUnseenLiveMove = false,
    this.autoReplayShortcutLabel,
    this.firstMoveShortcutLabel,
    this.previousMoveShortcutLabel,
    this.nextMoveShortcutLabel,
    this.lastMoveShortcutLabel,
    this.compact = false,
  });
  final bool canGoBack;
  final bool canGoForward;
  final bool compact;
  final bool? canStepForward;
  final VoidCallback? onFirstMove,
      onPreviousMove,
      onNextMove,
      onLastMove,
      onReturnLive,
      onPlayPause;
  final bool isPlaying, hasUnseenLiveMove;
  final String? firstMoveShortcutLabel,
      previousMoveShortcutLabel,
      nextMoveShortcutLabel,
      lastMoveShortcutLabel,
      autoReplayShortcutLabel;
  @override
  Widget build(BuildContext context) {
    // The strip's own edge takes two pixels.
    final buttonHeight = compact ? 38.0 : 42.0;
    final glyphSize = compact ? 21.0 : 25.0;
    final controls = <Widget>[
      _RailIconButton(
        icon: Icons.first_page_rounded,
        tooltip: _tooltipWithShortcut('First move', firstMoveShortcutLabel),
        enabled: canGoBack && onFirstMove != null,
        onTap: onFirstMove ?? () {},
        segment: true,
        width: double.infinity,
        height: buttonHeight,
        glyphSize: glyphSize,
      ),
      _RailIconButton(
        icon: Icons.chevron_left_rounded,
        tooltip: _tooltipWithShortcut(
          'Previous move',
          previousMoveShortcutLabel,
        ),
        enabled: canGoBack && onPreviousMove != null,
        onTap: onPreviousMove ?? () {},
        segment: true,
        width: double.infinity,
        height: buttonHeight,
        glyphSize: glyphSize,
      ),
      _RailIconButton(
        icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        tooltip: _tooltipWithShortcut(
          isPlaying ? 'Pause replay' : 'Play replay',
          autoReplayShortcutLabel,
        ),
        enabled: onPlayPause != null && (canGoForward || isPlaying),
        onTap: onPlayPause ?? () {},
        segment: true,
        width: double.infinity,
        height: buttonHeight,
        glyphSize: glyphSize,
      ),
      _RailIconButton(
        icon: Icons.chevron_right_rounded,
        tooltip: _tooltipWithShortcut('Next move', nextMoveShortcutLabel),
        enabled: (canStepForward ?? canGoForward) && onNextMove != null,
        onTap: onNextMove ?? () {},
        segment: true,
        width: double.infinity,
        height: buttonHeight,
        glyphSize: glyphSize,
      ),
      _RailIconButton(
        key: const ValueKey('board-last-or-live'),
        icon:
            onReturnLive != null
                ? Icons.sensors_rounded
                : Icons.last_page_rounded,
        tooltip:
            onReturnLive != null
                ? 'Back to live'
                : _tooltipWithShortcut(
                  hasUnseenLiveMove ? 'New move — jump to live' : 'Last move',
                  lastMoveShortcutLabel,
                ),
        selected: onReturnLive != null,
        enabled: onReturnLive != null || (canGoForward && onLastMove != null),
        onTap: onReturnLive ?? onLastMove ?? () {},
        segment: true,
        width: double.infinity,
        height: buttonHeight,
        glyphSize: glyphSize,
        showLiveDot: hasUnseenLiveMove,
      ),
    ];
    final colors = context.chessColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.isLight ? colors.panel : const Color(0xFF24262A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colors.isLight ? colors.divider : const Color(0xFF35373E),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Row(
          children: [for (final control in controls) Expanded(child: control)],
        ),
      ),
    );
  }
}

String _tooltipWithShortcut(String label, String? shortcutLabel) {
  final shortcut = shortcutLabel?.trim();
  if (shortcut == null || shortcut.isEmpty) return label;
  return '$label ($shortcut)';
}

class _RailIconButton extends StatefulWidget {
  const _RailIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
    this.width = 40,
    this.height = 40,
    this.boxed = false,
    this.segment = false,
    this.showLiveDot = false,
    this.glyphSize,
  });

  /// One part of a strip that draws the frame for all of them.
  final bool segment;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected, enabled, boxed, showLiveDot;
  final double? width;
  final double height;
  final double? glyphSize;
  @override
  State<_RailIconButton> createState() => _RailIconButtonState();
}

class _RailIconButtonState extends State<_RailIconButton>
    with DeferredPointerStateMixin<_RailIconButton> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = widget.enabled && (widget.selected || _hovered || _focused);
    return DesktopTooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        label: widget.tooltip,
        child: FocusableActionDetector(
          enabled: widget.enabled,
          onShowFocusHighlight: (value) {
            if (mounted) setState(() => _focused = value);
          },
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                if (widget.enabled) widget.onTap();
                return null;
              },
            ),
          },
          child: MouseRegion(
            cursor:
                widget.enabled
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
            onEnter:
                widget.enabled
                    ? (_) => setStateAfterPointerEvent(() => _hovered = true)
                    : null,
            onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.enabled ? widget.onTap : null,
              onTapDown:
                  widget.enabled
                      ? (_) => setState(() => _pressed = true)
                      : null,
              onTapCancel:
                  widget.enabled
                      ? () => setState(() => _pressed = false)
                      : null,
              onTapUp:
                  widget.enabled
                      ? (_) => setState(() => _pressed = false)
                      : null,
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  end: widget.enabled && _pressed && !reduce ? .95 : 1,
                ),
                duration:
                    reduce
                        ? Duration.zero
                        : _pressed
                        ? DesktopMotion.pressDuration
                        : DesktopMotion.feedbackDuration,
                curve: DesktopMotion.smoothOut,
                builder:
                    (_, scale, child) =>
                        MotionScale(scale: reduce ? 1 : scale, child: child),
                child: _buildBody(active),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(bool active) {
    final play =
        !widget.segment &&
        (widget.icon == Icons.play_arrow_rounded ||
            widget.icon == Icons.pause_rounded);
    final foreground =
        !widget.enabled
            ? const Color(0xFF6A6D73)
            : widget.selected
            ? context.chessColors.accent
            : play
            ? (context.chessColors.isLight
                ? context.chessColors.accent
                : const Color(0xFFACEBFF))
            : active
            ? context.chessColors.foreground
            : (context.chessColors.isLight
                ? context.chessColors.secondary
                : const Color(0xFFD8DCE2));
    final icon = Icon(
      widget.icon,
      size: widget.glyphSize ?? (widget.boxed ? 26 : 21),
      color: foreground,
    );
    return Container(
      width: widget.width,
      height: widget.height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color:
            !widget.enabled && widget.boxed
                ? (context.chessColors.isLight
                    ? context.chessColors.panel
                    : const Color(0xFF1D1E21))
                : widget.selected
                ? context.chessColors.accent.withValues(alpha: 0.14)
                : play && widget.enabled
                ? active
                    ? (context.chessColors.isLight
                        ? context.chessColors.accent.withAlpha(52)
                        : const Color(0xFF385665))
                    : (context.chessColors.isLight
                        ? context.chessColors.accent.withAlpha(30)
                        : const Color(0xFF30414B))
                : widget.boxed
                ? active
                    ? (context.chessColors.isLight
                        ? context.chessColors.hover
                        : const Color(0xFF30343A))
                    : (context.chessColors.isLight
                        ? context.chessColors.panel
                        : const Color(0xFF24262A))
                : context.chessColors.accent.withValues(
                  alpha: active ? 0.16 : 0,
                ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color:
              _focused
                  ? context.chessColors.accent
                  : widget.selected
                  ? context.chessColors.accent.withValues(alpha: 0.55)
                  : play && widget.enabled
                  ? (context.chessColors.isLight
                      ? context.chessColors.accent
                      : const Color(0xFF3E5662))
                  : widget.boxed && widget.enabled
                  ? (context.chessColors.isLight
                      ? context.chessColors.divider
                      : const Color(0xFF35373E))
                  : widget.boxed
                  ? (context.chessColors.isLight
                      ? context.chessColors.divider
                      : const Color(0xFF25262A))
                  : Colors.transparent,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          icon,
          if (widget.showLiveDot)
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: context.chessColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Page 1 — in-game explorer. Pumps the board's current position + UCI line
/// into `gamebaseExplorerProvider`, then renders the games table beside an
/// inline notation pane. The notation side gets the larger default width so
/// SAN tokens, comments, and variation markers do not collapse on common
/// right-rail sizes.
class _OpeningExplorerPage extends ConsumerStatefulWidget {
  const _OpeningExplorerPage({
    required this.tabId,
    required this.active,
    required this.activeSection,
    required this.currentFen,
    required this.startingFen,
    required this.lineUcis,
    required this.previewLineStep,
    required this.previewLineAutoplay,
    required this.positionAutoplaying,
    required this.onPlayUciMove,
    required this.onPlayUciLine,
    required this.onPreviewUciMove,
    required this.onPreviewUciLine,
    required this.onClearPreviewUciMove,
    required this.onShowGames,
    required this.onNotationStep,
    required this.onKeepNotationActive,
    required this.onKeepExplorerActive,
    required this.onKeepGamesActive,
    required this.explorerScope,
    required this.localOpeningTreeIndex,
    required this.localOpeningTreeTitle,
    required this.enableLocalOpeningTreePicker,
    required this.hideLocalOpeningTreePicker,
    required this.sourceController,
    this.exactFenSearch = false,
    this.phoneLayout = false,
  });

  final String? tabId;
  final String currentFen;
  final String startingFen;
  final List<String> lineUcis;
  final bool active;
  final int activeSection;
  final int previewLineStep;
  final bool previewLineAutoplay;
  final bool positionAutoplaying;
  final void Function(String uci) onPlayUciMove;
  final ValueChanged<ExplorerContinuationInsertion>? onPlayUciLine;
  final void Function(String uci)? onPreviewUciMove;
  final PreviewUciLineCallback? onPreviewUciLine;
  final VoidCallback? onClearPreviewUciMove;
  final void Function(String uci) onShowGames;
  final bool Function(int delta)? onNotationStep;
  final VoidCallback onKeepNotationActive;
  final VoidCallback onKeepExplorerActive;
  final VoidCallback onKeepGamesActive;
  final BoardExplorerScope? explorerScope;
  final PlayerOpeningTreeIndex? localOpeningTreeIndex;
  final String localOpeningTreeTitle;
  final bool enableLocalOpeningTreePicker;
  final bool hideLocalOpeningTreePicker;
  final _ExplorerSourceController sourceController;
  final bool exactFenSearch;

  /// A phone's Explorer: the moves and their games scroll as one list, with
  /// a row narrow enough for the screen.
  final bool phoneLayout;

  @override
  ConsumerState<_OpeningExplorerPage> createState() =>
      _OpeningExplorerPageState();
}

class _OpeningExplorerPageState extends ConsumerState<_OpeningExplorerPage>
    with AutomaticKeepAliveClientMixin<_OpeningExplorerPage> {
  String _lastSyncedKey = '';
  final FocusNode _focusNode = FocusNode(debugLabel: 'opening-explorer-page');

  /// The phone Explorer's one scroll over moves and games; the games table
  /// pages on it.
  final ScrollController _phoneScroll = ScrollController();
  late final DesktopPositionGamesTableController _gamesController =
      DesktopPositionGamesTableController()
        ..addListener(_onGamesControllerChanged);
  int _moveCount = 0;
  List<MoveAggregate> _sortedAggs = const <MoveAggregate>[];
  _ExplorerTableFocus _activeTable = _ExplorerTableFocus.moves;
  int _focusedMoveIndex = -1;
  int _focusedGameIndex = -1;
  int _focusedGameMoveIndex = -1;
  bool _focusedGameAutoplaying = false;
  bool _pendingGamesFocus = false;
  bool _gamesControllerReconcileScheduled = false;
  _ExplorerSource _explorerSource = _ExplorerSource.local;

  @override
  bool get wantKeepAlive => true;

  PlayerOpeningTreeIndex? get _effectiveLocalOpeningTreeIndex {
    if (_explorerSource != _ExplorerSource.local) return null;
    return widget.localOpeningTreeIndex;
  }

  _ExplorerSource get _visibleExplorerSource {
    if (_effectiveLocalOpeningTreeIndex == null) return _ExplorerSource.global;
    return _explorerSource;
  }

  Future<void> _selectLocalOpeningTree(
    LocalOpeningTreeCatalogEntry entry,
  ) async {
    final tabId = widget.tabId;
    if (tabId == null) return;
    setState(() {
      _explorerSource = _ExplorerSource.local;
      _pendingGamesFocus = false;
      _activeTable = _ExplorerTableFocus.moves;
      _focusedMoveIndex = -1;
      _focusedGameIndex = -1;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
      _moveCount = 0;
      _lastSyncedKey = '';
    });
    final index = await ref
        .read(localChessDatabaseRepositoryProvider)
        .loadOpeningTreeIndexForDatabase(databasePath: entry.databasePath);
    if (!mounted || index?.isUsable != true) return;
    ref.read(boardTabGameArgsByTabIdProvider.notifier).update((tabs) {
      final current = tabs[tabId];
      if (current == null) return tabs;
      return <String, BoardTabGameArgs>{
        ...tabs,
        tabId: current.copyWith(
          localOpeningTreeIndex: index,
          localOpeningTreeTitle: entry.title,
          enableLocalOpeningTreePicker: true,
        ),
      };
    });
    widget.onClearPreviewUciMove?.call();
    _gamesController.select(null);
    _syncProvider(force: true);
    if (widget.active && widget.activeSection > 0) {
      _keepExplorerFocusAfterFrame();
    }
  }

  void _syncProvider({bool force = false}) {
    if (!widget.active) return;
    final effectiveLocalTree = _effectiveLocalOpeningTreeIndex;
    // Same shape mobile uses: starting FEN + line of UCIs up to cursor.
    // Sanitise here too (the provider also sanitises) so our cache key
    // matches what the provider stores.
    final sanitised = widget.lineUcis
        .map((m) => m.trim().toLowerCase())
        .where((m) => _kExplorerUciPattern.hasMatch(m))
        .toList(growable: false);
    final scopeKey = widget.explorerScope?.identityKey ?? '';
    final localTreeKey = effectiveLocalTree?.treeId ?? '';
    final key =
        '${widget.currentFen}|${sanitised.join(' ')}|$scopeKey|$localTreeKey';
    if (!force && key == _lastSyncedKey) return;
    _lastSyncedKey = key;
    // Defer to next microtask so we don't notify a provider during build.
    Future.microtask(() {
      if (!mounted || !widget.active) return;
      final notifier = ref.read(gamebaseExplorerProvider.notifier);
      notifier.setLocalDatabaseTreeMode(effectiveLocalTree != null);
      final scope = widget.explorerScope;
      final appliedScopeKey = ref.read(appliedBoardExplorerScopeKeyProvider);
      final currentFilters = ref.read(gamebaseExplorerProvider).filters;
      final scopedFilters = boardExplorerFiltersForScope(
        scope: scope,
        currentFilters: currentFilters,
        appliedScopeKey: appliedScopeKey,
      );
      // A scoped (Prep / Build Tree) board re-enforces its scope on every
      // move, which nearly always yields the filters already applied.
      // `updateFilters` emits and clears the moves unconditionally, so only
      // call it for a real change; the position update below still emits.
      if (scopedFilters != null && scopedFilters != currentFilters) {
        notifier.updateFilters(scopedFilters);
      }
      ref.read(appliedBoardExplorerScopeKeyProvider.notifier).state =
          scope?.identityKey;
      notifier.setPositionWithMoves(
        widget.currentFen,
        sanitised,
        startingFen: widget.startingFen,
        fetchAggregates: effectiveLocalTree == null,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _syncProvider();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.active && widget.activeSection > 0) _keepExplorerFocus();
    });
  }

  void _focusRequestedSection({bool requestFocus = true}) {
    if (!widget.active) return;
    if (widget.activeSection == 2) {
      _focusGamesPane(requestFocus: requestFocus);
    } else if (widget.activeSection == 1) {
      _focusMovesPane(requestFocus: requestFocus);
    }
  }

  @override
  void didUpdateWidget(covariant _OpeningExplorerPage old) {
    super.didUpdateWidget(old);
    if (!old.active && widget.active) {
      _syncProvider(force: true);
      _focusRequestedSection(requestFocus: false);
    } else if (old.activeSection != widget.activeSection && widget.active) {
      _focusRequestedSection(requestFocus: false);
    }
    if (old.positionAutoplaying && !widget.positionAutoplaying) {
      ref.read(gamebaseExplorerProvider.notifier).replayStopped();
    }
    final oldScopeKey = old.explorerScope?.identityKey;
    final nextScopeKey = widget.explorerScope?.identityKey;
    final oldLocalTreeKey = old.localOpeningTreeIndex?.treeId;
    final nextLocalTreeKey = widget.localOpeningTreeIndex?.treeId;
    if (oldLocalTreeKey == null && nextLocalTreeKey != null) {
      _explorerSource = _ExplorerSource.local;
    }
    if (old.currentFen != widget.currentFen ||
        old.startingFen != widget.startingFen ||
        !_listEquals(old.lineUcis, widget.lineUcis) ||
        oldScopeKey != nextScopeKey ||
        oldLocalTreeKey != nextLocalTreeKey) {
      widget.onClearPreviewUciMove?.call();
      _pendingGamesFocus = false;
      _activeTable = _ExplorerTableFocus.moves;
      _focusedMoveIndex = -1;
      _focusedGameIndex = -1;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
      _moveCount = 0;
      _gamesController.select(null);
      _syncProvider();
      if (widget.active && widget.activeSection > 0) {
        _keepExplorerFocusAfterFrame();
      }
    }
  }

  void _setExplorerSource(_ExplorerSource source) {
    if (_explorerSource == source) return;
    setState(() {
      _explorerSource = source;
      _pendingGamesFocus = false;
      _activeTable = _ExplorerTableFocus.moves;
      _focusedMoveIndex = -1;
      _focusedGameIndex = -1;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
      _moveCount = 0;
      _lastSyncedKey = '';
    });
    widget.onClearPreviewUciMove?.call();
    _gamesController.select(null);
    _syncProvider(force: true);
    if (widget.active && widget.activeSection > 0) {
      _keepExplorerFocusAfterFrame();
    }
  }

  void _publishSourceControl(List<LocalOpeningTreeCatalogEntry> localTrees) {
    final source = _visibleExplorerSource;
    final localTitle = widget.localOpeningTreeTitle.trim();
    final label =
        source == _ExplorerSource.global
            ? 'Global'
            : localTitle.isEmpty
            ? 'Local database'
            : localTitle;
    final selectedDatabaseId =
        source == _ExplorerSource.local
            ? widget.localOpeningTreeIndex?.playerId?.trim()
            : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      widget.sourceController.update(
        label: label,
        selectedDatabaseId: selectedDatabaseId,
        localTrees: localTrees,
        selectGlobal: () => _setExplorerSource(_ExplorerSource.global),
        selectLocal: (entry) => unawaited(_selectLocalOpeningTree(entry)),
      );
    });
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    widget.sourceController.clear();
    widget.onClearPreviewUciMove?.call();
    _gamesController
      ..removeListener(_onGamesControllerChanged)
      ..dispose();
    _focusNode.dispose();
    _phoneScroll.dispose();
    super.dispose();
  }

  void _onGamesControllerChanged() {
    if (!mounted) return;
    if (_gamesControllerReconcileScheduled) return;
    _gamesControllerReconcileScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _gamesControllerReconcileScheduled = false;
      if (!mounted) return;
      _reconcileGamesController();
    });
  }

  void _reconcileGamesController() {
    if (_pendingGamesFocus && _gamesController.rowCount > 0) {
      _pendingGamesFocus = false;
      _focusGamesRow(0);
      return;
    }
    if (_focusedGameIndex >= _gamesController.rowCount) {
      setState(() {
        _focusedGameIndex = -1;
        _focusedGameMoveIndex = -1;
        _focusedGameAutoplaying = false;
      });
      _gamesController.select(null);
    } else if (_activeTable == _ExplorerTableFocus.games) {
      _syncGamesSelection(_focusedGameIndex);
      setState(() {});
    }
  }

  void _requestExplorerFocus() {
    if (!widget.active) return;
    _focusNode.requestFocus();
  }

  void _keepExplorerFocus() {
    if (!mounted || !widget.active) return;
    if (_activeTable == _ExplorerTableFocus.games) {
      widget.onKeepGamesActive();
    } else {
      widget.onKeepExplorerActive();
    }
    _requestExplorerFocus();
  }

  void _keepExplorerFocusAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      _keepExplorerFocus();
    });
  }

  void _activateExplorerMove(String uci) {
    _keepExplorerFocus();
    widget.onClearPreviewUciMove?.call();
    ref.read(moveCountQueueProvider).moveChosen();
    widget.onPlayUciMove(uci);
    _keepExplorerFocusAfterFrame();
  }

  void _stepNotationBack() {
    widget.onNotationStep?.call(-1);
    _keepExplorerFocus();
  }

  void _previewGameLine(List<String> ucis, {bool autoplay = true, int? step}) {
    if (_activeTable != _ExplorerTableFocus.games || ucis.isEmpty) {
      widget.onClearPreviewUciMove?.call();
      return;
    }
    widget.onPreviewUciLine?.call(ucis, autoplay: autoplay, step: step);
  }

  void _focusMovesPane({int? index, bool requestFocus = true}) {
    _pendingGamesFocus = false;
    final hadFocus = _focusedMoveIndex >= 0;
    final next =
        index ?? (hadFocus ? _focusedMoveIndex : (_moveCount > 0 ? 0 : -1));
    setState(() {
      _activeTable = _ExplorerTableFocus.moves;
      _focusedMoveIndex = next.clamp(-1, _moveCount - 1).toInt();
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
    _gamesController.select(null, clearPreview: false);
    if (requestFocus) _keepExplorerFocus();
  }

  void _focusGamesPane({int? index, bool requestFocus = true}) {
    widget.onClearPreviewUciMove?.call();
    if (_gamesController.rowCount <= 0) {
      _pendingGamesFocus = true;
      setState(() {
        _activeTable = _ExplorerTableFocus.games;
        _focusedGameIndex = -1;
        _focusedGameMoveIndex = -1;
        _focusedGameAutoplaying = false;
      });
      _gamesController.select(null, clearPreview: false);
      if (requestFocus) _keepExplorerFocus();
      return;
    }
    final next = index ?? (_focusedGameIndex >= 0 ? _focusedGameIndex : 0);
    setState(() {
      _activeTable = _ExplorerTableFocus.games;
      _focusedGameIndex = next.clamp(0, _gamesController.rowCount - 1).toInt();
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
    _syncGamesSelection(_focusedGameIndex);
    if (requestFocus) _keepExplorerFocus();
  }

  void _focusGamesRow(int next) {
    _focusGamesPane(index: next < 0 ? -1 : next);
  }

  void _setFocusedMoveIndex(int next) {
    if (next == _focusedMoveIndex &&
        _activeTable == _ExplorerTableFocus.moves) {
      _gamesController.select(null, clearPreview: false);
      return;
    }
    setState(() {
      _activeTable = _ExplorerTableFocus.moves;
      _focusedMoveIndex = next;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
    _gamesController.select(null, clearPreview: false);
  }

  void _setFocusedGameIndex(int next) {
    widget.onClearPreviewUciMove?.call();
    if (next == _focusedGameIndex &&
        _activeTable == _ExplorerTableFocus.games) {
      _syncGamesSelection(next);
      return;
    }
    setState(() {
      _activeTable = _ExplorerTableFocus.games;
      _focusedGameIndex = next;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
    _syncGamesSelection(next);
  }

  void _moveFocusedGameRow(int delta, {bool keepInlineMoveFocus = false}) {
    final total = _gamesController.rowCount;
    if (total <= 0) return;
    final base = _focusedGameIndex < 0 ? 0 : _focusedGameIndex;
    final next = (base + delta).clamp(0, total - 1).toInt();

    if (!keepInlineMoveFocus || _focusedGameMoveIndex < 0) {
      _setFocusedGameIndex(next);
      return;
    }

    if (next == _focusedGameIndex) {
      _syncGamesSelection(next);
      return;
    }

    final line = _gamesController.continuationAt(next);
    final nextMoveIndex = line.isEmpty ? -1 : 0;
    setState(() {
      _activeTable = _ExplorerTableFocus.games;
      _focusedGameIndex = next;
      _focusedGameMoveIndex = nextMoveIndex;
      _focusedGameAutoplaying = false;
    });

    final id = _gamesController.rowIdAt(next);
    if (id == null || id.isEmpty) {
      _gamesController.select(null);
      return;
    }
    _gamesController.select(
      id,
      preview: nextMoveIndex >= 0,
      autoplay: false,
      step: nextMoveIndex >= 0 ? nextMoveIndex : null,
    );
    if (nextMoveIndex < 0) widget.onClearPreviewUciMove?.call();
  }

  void _setFocusedGameIndexFromMouse(int next) {
    if (next == _focusedGameIndex &&
        _activeTable == _ExplorerTableFocus.games &&
        _focusedGameMoveIndex < 0) {
      return;
    }
    setState(() {
      _activeTable = _ExplorerTableFocus.games;
      _focusedGameIndex = next;
      _focusedGameMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
  }

  void _activateFocusedGameMoveFromPointer(int index, int step) {
    setState(() {
      _activeTable = _ExplorerTableFocus.games;
      _focusedGameIndex = index;
      _focusedGameMoveIndex = step;
      _focusedGameAutoplaying = false;
    });
    _keepExplorerFocus();
  }

  void _syncGamesSelection(int index) {
    if (_activeTable != _ExplorerTableFocus.games || index < 0) {
      _gamesController.select(null);
      return;
    }
    final id = _gamesController.rowIdAt(index);
    _gamesController.select(id == null || id.isEmpty ? null : id);
  }

  List<String> _focusedGameLine() {
    if (_focusedGameIndex < 0) return const <String>[];
    return _gamesController.continuationAt(_focusedGameIndex);
  }

  void _previewFocusedGame({required bool autoplay, int? step}) {
    if (_focusedGameIndex < 0) return;
    _gamesController.previewSelected(autoplay: autoplay, step: step);
  }

  int? _activeGameContinuationStep() {
    if (_activeTable != _ExplorerTableFocus.games || _focusedGameIndex < 0) {
      return null;
    }
    if (_focusedGameMoveIndex >= 0) return _focusedGameMoveIndex;
    if (_focusedGameAutoplaying && widget.previewLineAutoplay) {
      return widget.previewLineStep;
    }
    return null;
  }

  List<String> _activeGameContinuationPrefix() {
    final step = _activeGameContinuationStep();
    if (step == null || step < 0 || _focusedGameIndex < 0) {
      return const <String>[];
    }
    final line = _focusedGameLine();
    if (line.isEmpty) return const <String>[];
    final target = step.clamp(0, line.length - 1).toInt();
    return List<String>.unmodifiable(line.take(target + 1));
  }

  Future<void> _activateFocusedGameSelection() async {
    if (_focusedGameIndex < 0) return;
    final step = _activeGameContinuationStep();
    if (step == null) {
      _gamesController.openSelected(focus: true);
      return;
    }

    final prefix = _activeGameContinuationPrefix();
    if (prefix.isEmpty || widget.onPlayUciLine == null) {
      _gamesController.openSelected(focus: true, continuationStep: step);
      return;
    }

    final picked = await showGameContinuationActionChooser(
      context: context,
      previewLine: _formatUciContinuationLine(widget.currentFen, prefix),
      plyCount: prefix.length,
      canInsertMoves: true,
      targetContext: context,
    );
    if (!mounted || picked == null) return;
    // Inserting a database game's moves reaches back to its source; a local
    // file's tree row is the user's own data.
    if (picked == GameContinuationAction.insertMoves &&
        !admitDesktopAction(
          ProviderScope.containerOf(context, listen: false),
          widget.localOpeningTreeIndex != null && widget.explorerScope == null
              ? const DesktopAccessContext(
                feature: DesktopFeature.localFiles,
                action: DesktopAction.insertMove,
                origin: DesktopDiscoveryOrigin.localFile,
              )
              : const DesktopAccessContext(
                feature: DesktopFeature.gamebase,
                action: DesktopAction.insertMove,
                origin: DesktopDiscoveryOrigin.gamebase,
              ),
          surface: 'explorer_insert_moves',
        )) {
      return;
    }
    switch (picked) {
      case GameContinuationAction.insertMoves:
        widget.onPlayUciLine?.call(
          ExplorerContinuationInsertion(
            ucis: prefix,
            sourceLabel: _gamesController.sourceLabelAt(_focusedGameIndex),
          ),
        );
        return;
      case GameContinuationAction.openGame:
        _gamesController.openSelected(focus: true, continuationStep: step);
        return;
    }
  }

  KeyEventResult _enterFocusedGameMove() {
    if (_activeTable != _ExplorerTableFocus.games || _focusedGameIndex < 0) {
      // Consume so the bare ←/→ doesn't bubble to the outer BoardPane
      // shortcuts and trigger prev/next move on the notation cursor.
      return KeyEventResult.handled;
    }
    final line = _focusedGameLine();
    if (line.isEmpty) return KeyEventResult.handled;
    final next =
        _focusedGameMoveIndex < 0
            ? 0
            : (_focusedGameMoveIndex + 1).clamp(0, line.length - 1).toInt();
    setState(() {
      _focusedGameMoveIndex = next;
      _focusedGameAutoplaying = false;
    });
    _previewFocusedGame(autoplay: false, step: next);
    return KeyEventResult.handled;
  }

  KeyEventResult _leaveOrStepBackFocusedGameMove() {
    if (_activeTable != _ExplorerTableFocus.games) {
      return KeyEventResult.handled;
    }
    if (_focusedGameMoveIndex > 0) {
      final next = _focusedGameMoveIndex - 1;
      setState(() {
        _focusedGameMoveIndex = next;
        _focusedGameAutoplaying = false;
      });
      _previewFocusedGame(autoplay: false, step: next);
      return KeyEventResult.handled;
    }
    if (_focusedGameMoveIndex == 0) {
      setState(() {
        _focusedGameMoveIndex = -1;
        _focusedGameAutoplaying = false;
      });
      widget.onClearPreviewUciMove?.call();
      return KeyEventResult.handled;
    }
    _stepNotationBack();
    return KeyEventResult.handled;
  }

  void _updateMoveCount(int nextMoveCount) {
    if (nextMoveCount == _moveCount) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      var nextFocusedMoveIndex = _focusedMoveIndex;
      if (nextFocusedMoveIndex >= nextMoveCount) nextFocusedMoveIndex = -1;
      // Default-select the first row when the table loads with no prior user
      // focus. This is a visual highlight only; board state changes require
      // explicit activation.
      final autoDefaultedToFirst =
          _activeTable == _ExplorerTableFocus.moves &&
          nextFocusedMoveIndex < 0 &&
          nextMoveCount > 0;
      if (autoDefaultedToFirst) {
        nextFocusedMoveIndex = 0;
      }
      setState(() {
        _moveCount = nextMoveCount;
        _focusedMoveIndex = nextFocusedMoveIndex;
      });
      if (_activeTable != _ExplorerTableFocus.games) {
        _gamesController.select(null, clearPreview: false);
      }
    });
  }

  void _switchTable(int delta) {
    if (delta > 0) {
      if (_activeTable == _ExplorerTableFocus.moves) {
        _focusGamesPane();
      } else {
        _keepExplorerFocus();
      }
    } else if (delta < 0) {
      if (_activeTable == _ExplorerTableFocus.moves) {
        widget.onKeepNotationActive();
        return;
      }
      _focusMovesPane();
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!widget.active) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final aggs =
        _sortedAggs.isNotEmpty
            ? _sortedAggs
            : ref.read(gamebaseExplorerProvider).moveAggregates;
    final shortcuts =
        ref.read(keyboardShortcutsProvider).valueOrNull ??
        BoardShortcutMap(defaultBoardShortcuts());
    final key = event.logicalKey;
    final hasModifier = _hasAnyModifierPressed();

    if (!hasModifier && key == LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (!hasModifier &&
        _activeTable == _ExplorerTableFocus.moves &&
        key == LogicalKeyboardKey.arrowRight) {
      final index =
          _focusedMoveIndex >= 0 ? _focusedMoveIndex : (aggs.isEmpty ? -1 : 0);
      if (index >= 0 && index < aggs.length) {
        _activateExplorerMove(aggs[index].uci);
      }
      return KeyEventResult.handled;
    }
    if (!hasModifier &&
        _activeTable == _ExplorerTableFocus.moves &&
        key == LogicalKeyboardKey.arrowLeft) {
      _stepNotationBack();
      return KeyEventResult.handled;
    }
    if (!hasModifier &&
        _activeTable == _ExplorerTableFocus.games &&
        key == LogicalKeyboardKey.arrowRight) {
      return _enterFocusedGameMove();
    }
    if (!hasModifier &&
        _activeTable == _ExplorerTableFocus.games &&
        key == LogicalKeyboardKey.arrowLeft) {
      return _leaveOrStepBackFocusedGameMove();
    }

    // Shift+←/→ belongs specifically to the two-table Explorer surface
    // (moves ⇄ games). Keep it local here instead of exposing it as a
    // generic/customizable right-rail shortcut that can be confused with
    // board or tab navigation.
    if (_isExplorerTableSwitchChord(event, forward: true) ||
        _isRightRailNextTabChord(event) ||
        _matchesAction(event, shortcuts, BoardActionKey.rightRailNextTable) ||
        (key == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed)) {
      _switchTable(1);
      return KeyEventResult.handled;
    }
    if (_isExplorerTableSwitchChord(event, forward: false) ||
        _isRightRailPreviousTabChord(event) ||
        _matchesAction(
          event,
          shortcuts,
          BoardActionKey.rightRailPreviousTable,
        ) ||
        (key == LogicalKeyboardKey.tab &&
            HardwareKeyboard.instance.isShiftPressed)) {
      _switchTable(-1);
      return KeyEventResult.handled;
    }
    if (hasModifier) {
      return KeyEventResult.ignored;
    }
    // Bare ←/→ inside the Explorer tab must stay inside the tab. Moves-table
    // arrows and games-table arrows were handled above; this catches any
    // remaining boundary key so it does not bubble to the outer board layer.
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _focusGamesPane(index: 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _focusMovesPane(index: _moveCount > 0 ? 0 : -1);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      if (_focusedGameMoveIndex >= 0) {
        _moveFocusedGameRow(1, keepInlineMoveFocus: true);
        return KeyEventResult.handled;
      }
      if (_activeTable == _ExplorerTableFocus.moves) {
        if (_moveCount <= 0) return KeyEventResult.handled;
        final next =
            (_focusedMoveIndex < 0 ? 0 : _focusedMoveIndex + 1)
                .clamp(0, _moveCount - 1)
                .toInt();
        _setFocusedMoveIndex(next);
        return KeyEventResult.handled;
      }
      if (_gamesController.rowCount <= 0) return KeyEventResult.handled;
      _moveFocusedGameRow(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_focusedGameMoveIndex >= 0) {
        _moveFocusedGameRow(-1, keepInlineMoveFocus: true);
        return KeyEventResult.handled;
      }
      if (_activeTable == _ExplorerTableFocus.moves) {
        if (_moveCount <= 0) return KeyEventResult.handled;
        final next = _focusedMoveIndex <= 0 ? 0 : _focusedMoveIndex - 1;
        _setFocusedMoveIndex(next);
        return KeyEventResult.handled;
      }
      if (_gamesController.rowCount <= 0) return KeyEventResult.handled;
      _moveFocusedGameRow(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      if (_activeTable == _ExplorerTableFocus.moves) {
        _setFocusedMoveIndex(_moveCount > 0 ? 0 : -1);
      } else {
        _setFocusedGameIndex(_gamesController.rowCount > 0 ? 0 : -1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      if (_activeTable == _ExplorerTableFocus.moves) {
        _setFocusedMoveIndex(_moveCount > 0 ? _moveCount - 1 : -1);
      } else {
        _setFocusedGameIndex(
          _gamesController.rowCount > 0 ? _gamesController.rowCount - 1 : -1,
        );
      }
      return KeyEventResult.handled;
    }
    if (_matchesAction(
          event,
          shortcuts,
          BoardActionKey.rightRailActivateSelection,
        ) ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_activeTable == _ExplorerTableFocus.moves) {
        if (_focusedMoveIndex >= 0 && _focusedMoveIndex < aggs.length) {
          _activateExplorerMove(aggs[_focusedMoveIndex].uci);
        }
      } else if (_focusedGameIndex >= 0 &&
          (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter)) {
        unawaited(_activateFocusedGameSelection());
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.active) return const SizedBox.expand();
    final effectiveLocalTree = _effectiveLocalOpeningTreeIndex;
    // Statistics for this position: a local tree is opening-tree
    // exploration; the ChessEver database is explorer depth / player scope.
    // Rendering the lock opens nothing; the notifier already refused the
    // fetch. Moving pieces on the board stays free either way.
    final explorerAccessContext =
        effectiveLocalTree != null && widget.explorerScope == null
            ? const DesktopAccessContext(
              feature: DesktopFeature.openingTree,
              action: DesktopAction.previewNavigate,
              origin: DesktopDiscoveryOrigin.localFile,
            )
            : desktopExplorerAccessContext(
              ref.watch(gamebaseExplorerProvider),
              exactPosition: widget.exactFenSearch,
            );
    final explorerFree = desktopAccessWithoutMembership(explorerAccessContext);
    final explorerDecision =
        explorerFree.isAllowed
            ? explorerFree
            : ref.watch(desktopAccessDecisionProvider(explorerAccessContext));
    // Publish the source chip before any lock, so a locked local tree
    // still offers the free Global explorer instead of a dead end.
    final localTreeCatalog =
        widget.enableLocalOpeningTreePicker
            ? ref.watch(localOpeningTreeCatalogProvider)
            : const AsyncValue<List<LocalOpeningTreeCatalogEntry>>.data(
              <LocalOpeningTreeCatalogEntry>[],
            );
    final localTrees = _catalogWithCurrentLocalTree(
      catalog:
          localTreeCatalog.valueOrNull ??
          const <LocalOpeningTreeCatalogEntry>[],
      current: widget.localOpeningTreeIndex,
      currentTitle: widget.localOpeningTreeTitle,
    );
    if (!widget.hideLocalOpeningTreePicker &&
        (widget.localOpeningTreeIndex != null ||
            widget.enableLocalOpeningTreePicker)) {
      _publishSourceControl(localTrees);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.sourceController.clear();
      });
    }
    if (!explorerDecision.isAllowed) {
      // Top-aligned under the board so the copy and its action stay in view
      // in a short phone panel.
      return ExplorerAccessNotice(
        decision: explorerDecision,
        accessContext: explorerAccessContext,
        surface: 'board_explorer_locked',
      );
    }
    final activeContinuationStep = _activeGameContinuationStep();
    final gamesPanelActive = debugShouldActivateExplorerGamesPanel(
      pageActive: widget.active,
    );
    final phone = widget.phoneLayout;
    final gamesPanel = DesktopPositionGamesTable(
      key: ValueKey('board-explorer-games:$phone'),
      fen: widget.currentFen,
      moves: widget.lineUcis,
      exactFenSearch: widget.exactFenSearch,
      active: gamesPanelActive,
      waitForPlayerOpeningTree:
          widget.explorerScope != null && effectiveLocalTree == null,
      playerOpeningTreePlayerId: widget.explorerScope?.player.id,
      localOpeningTreeIndex: effectiveLocalTree,
      localOpeningTreeTitle: widget.localOpeningTreeTitle,
      positionAutoplaying: widget.positionAutoplaying,
      afterMoveCounts: true,
      controller: _gamesController,
      referenceLayout: true,
      compactRows: true,
      phoneColumns: phone,
      useFixedRowAlignment: phone,
      externalScrollController: phone ? _phoneScroll : null,
      activeContinuationStep: activeContinuationStep,
      activeContinuationAutoplay:
          activeContinuationStep != null &&
          _focusedGameAutoplaying &&
          widget.previewLineAutoplay,
      onFocusRowIndex: (i) {
        _setFocusedGameIndexFromMouse(i);
        _keepExplorerFocus();
      },
      onActivateContinuationStep: _activateFocusedGameMoveFromPointer,
      onPreviewContinuation: _previewGameLine,
    );
    final movesPanel = DesktopOpeningExplorer(
      compactColumns: true,
      showHeader: false,
      enableRowHover: false,
      shrinkWrap: phone,
      bottomSlot: phone ? gamesPanel : null,
      focusedMoveIndex:
          widget.activeSection == 1 &&
                  _activeTable == _ExplorerTableFocus.moves &&
                  _focusedMoveIndex >= 0 &&
                  _focusedMoveIndex < _moveCount
              ? _focusedMoveIndex
              : null,
      onFocusMoveIndex: (i) {
        _setFocusedMoveIndex(i);
        _keepExplorerFocus();
      },
      moveCountCallback: _updateMoveCount,
      sortedAggregatesCallback: (next) => _sortedAggs = next,
      onMove: _activateExplorerMove,
      onShowGames: widget.onShowGames,
      usePlayerOpeningTree:
          widget.explorerScope != null && effectiveLocalTree == null,
      localOpeningTreeIndex: effectiveLocalTree,
      // Clicking a move plays it and the games table below lists the next
      // position's games; warm those while the reader looks at the moves.
      // Not while the board replays the line: it, not a click, picks the
      // next position.
      warmPositionGames:
          gamesPanelActive &&
          !widget.positionAutoplaying &&
          !widget.exactFenSearch &&
          widget.explorerScope == null &&
          effectiveLocalTree == null,
    );
    if (phone) {
      // A phone has a few rows of height under its board: the moves and
      // their games scroll as one list, and a drag past either end goes on
      // to the page.
      return Focus(
        focusNode: _focusNode,
        onKeyEvent: _handleKey,
        child: ColoredBox(
          color: context.chessColors.panel,
          child: LayoutBuilder(
            builder:
                (context, constraints) => ScrollDragHandoff(
                  child: SingleChildScrollView(
                    key: const ValueKey('phone-explorer-scroll'),
                    controller: _phoneScroll,
                    physics: const ClampingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    // At least the panel's height, so a sign-in prompt or
                    // a spinner sits in its middle.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: movesPanel,
                    ),
                  ),
                ),
          ),
        ),
      );
    }
    return Focus(
      focusNode: _focusNode,
      autofocus: widget.active && widget.activeSection > 0,
      onKeyEvent: _handleKey,
      child: Listener(
        // Listener sees pointer-down on descendants regardless of nested
        // GestureDetectors' HitTestBehavior. Row taps use opaque hit-test,
        // which prevents the surrounding GestureDetector from running; without
        // this Listener, focus would stay on the outer board pane and ← would
        // bubble to the global prevMove shortcut instead of `_handleKey`.
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!widget.active) return;
          _focusNode.requestFocus();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Click into empty panel space keeps focus local without activating
          // notation mode. A notation move click activates that mode explicitly.
          onTap: () => _focusNode.requestFocus(),
          child: ColoredBox(
            color: context.chessColors.panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ResizableSplitView(
                    axis: Axis.vertical,
                    // Explorer now stacks the move tree above the matching
                    // games table so notation can stay visible above it,
                    // matching the reference-board mental model.
                    storageKey: 'desktop.board.right-rail.explorer.stack.v1',
                    gutterThickness: 6,
                    defaultFirstPaneSize: (available) {
                      if (_moveCount == 0) return 72;
                      // Only promote to a fourth move when matching games
                      // still have room for about five rows and their header.
                      final rowLimit = available >= 304 ? 4 : 3;
                      return DesktopOpeningExplorer.compactHeightForRows(
                        math.min(_moveCount, rowLimit),
                      );
                    },
                    children: [
                      SplitChild(
                        label: 'Moves',
                        collapsedIcon: Icons.menu_book_outlined,
                        minSize: 54,
                        initialWeight: 0.42,
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (_) {
                            // On the first drag, revealing an auto-selected row
                            // would pull the scroll position back to the top.
                            // Actual row taps pick their focus themselves.
                            if (!widget.active || widget.activeSection == 0) {
                              return;
                            }
                            _focusMovesPane();
                          },
                          child: movesPanel,
                        ),
                      ),
                      SplitChild(
                        label: 'Games',
                        collapsedIcon: Icons.list_alt_rounded,
                        minSize: 96,
                        initialWeight: 0.58,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () => _focusGamesPane(),
                          child: gamesPanel,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _ExplorerTableFocus { moves, games }

enum _ExplorerSource { global, local }

List<LocalOpeningTreeCatalogEntry> _catalogWithCurrentLocalTree({
  required List<LocalOpeningTreeCatalogEntry> catalog,
  required PlayerOpeningTreeIndex? current,
  required String currentTitle,
}) {
  final currentId = current?.playerId?.trim();
  if (current == null || currentId == null || currentId.isEmpty) {
    return catalog;
  }
  if (catalog.any((entry) => entry.databaseId == currentId)) return catalog;
  final title = currentTitle.trim();
  return <LocalOpeningTreeCatalogEntry>[
    LocalOpeningTreeCatalogEntry(
      databaseId: currentId,
      databasePath: currentId,
      title: title.isEmpty ? 'Local database' : title,
      gameCount: current.downloadedGameCount,
      positionCount: current.positionCount,
      maxPly: current.maxPly,
      updatedAt: current.generatedAt,
    ),
    ...catalog,
  ];
}

String _treeMenuLabel(LocalOpeningTreeCatalogEntry tree) {
  final games = NumberFormat.decimalPattern().format(tree.gameCount);
  return '${tree.title} · $games games';
}

/// True for a bare `Shift+→` (forward) or `Shift+←` (backward) chord — the
/// Explorer's local Moves ⇄ Games focus switch. Excludes Ctrl/Alt/Meta so it
/// never collides with board/tab navigation chords that also use the arrows.
bool _isExplorerTableSwitchChord(KeyEvent event, {required bool forward}) {
  if (event.logicalKey !=
      (forward
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft)) {
    return false;
  }
  return HardwareKeyboard.instance.isShiftPressed &&
      !_isControlPressed() &&
      !_isAltPressed() &&
      !_isMetaPressed();
}

bool _matchesAction(
  KeyEvent event,
  BoardShortcutMap shortcuts,
  BoardActionKey action,
) {
  for (final chord in shortcuts.chordsFor(action)) {
    if (_matchesChord(event, chord)) return true;
  }
  return false;
}

bool _matchesChord(KeyEvent event, KeyChord chord) {
  if (event.logicalKey.keyId != chord.keyId) return false;
  return chord.matchesPressedModifiers(
    ctrl: _isControlPressed(),
    meta: _isMetaPressed(),
    alt: _isAltPressed(),
    shift: HardwareKeyboard.instance.isShiftPressed,
  );
}

bool _isControlPressed() {
  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  return pressed.contains(LogicalKeyboardKey.controlLeft) ||
      pressed.contains(LogicalKeyboardKey.controlRight) ||
      pressed.contains(LogicalKeyboardKey.control);
}

bool _isAltPressed() {
  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  return pressed.contains(LogicalKeyboardKey.altLeft) ||
      pressed.contains(LogicalKeyboardKey.altRight) ||
      pressed.contains(LogicalKeyboardKey.alt);
}

bool _isMetaPressed() {
  final pressed = HardwareKeyboard.instance.logicalKeysPressed;
  return pressed.contains(LogicalKeyboardKey.metaLeft) ||
      pressed.contains(LogicalKeyboardKey.metaRight) ||
      pressed.contains(LogicalKeyboardKey.meta);
}

bool _hasAnyModifierPressed() =>
    _isControlPressed() ||
    _isAltPressed() ||
    _isMetaPressed() ||
    HardwareKeyboard.instance.isShiftPressed;

/// Standalone Games tab (page 2). Wraps [DesktopPositionGamesTable] with a
/// keyboard-driven row cursor so arrow keys highlight rows, Enter opens the
/// selected game, and Home/End jump to the ends. Selection state is owned by
/// a [DesktopPositionGamesTableController] so the table's row decoration and
/// auto-scroll-into-view kick in for free.
class _PositionGamesPage extends ConsumerStatefulWidget {
  const _PositionGamesPage({
    required this.active,
    required this.fen,
    required this.moves,
    required this.previewLineStep,
    required this.previewLineAutoplay,
    required this.exactFenSearch,
    required this.pinnedUci,
    required this.onKeepGamesActive,
    required this.onPlayUciLine,
    required this.onPreviewUciLine,
    required this.onClearPreviewUciMove,
    required this.onNotationStep,
    required this.explorerScope,
    required this.localOpeningTreeIndex,
    required this.localOpeningTreeTitle,
  });

  final String fen;
  final List<String> moves;
  final bool active;
  final int previewLineStep;
  final bool previewLineAutoplay;
  final bool exactFenSearch;
  final String? pinnedUci;
  final VoidCallback onKeepGamesActive;
  final ValueChanged<ExplorerContinuationInsertion>? onPlayUciLine;
  final PreviewUciLineCallback? onPreviewUciLine;
  final VoidCallback? onClearPreviewUciMove;
  final bool Function(int delta)? onNotationStep;
  final BoardExplorerScope? explorerScope;
  final PlayerOpeningTreeIndex? localOpeningTreeIndex;
  final String localOpeningTreeTitle;

  @override
  ConsumerState<_PositionGamesPage> createState() => _PositionGamesPageState();
}

class _PositionGamesPageState extends ConsumerState<_PositionGamesPage>
    with AutomaticKeepAliveClientMixin<_PositionGamesPage> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'position-games-page');
  late final DesktopPositionGamesTableController _controller =
      DesktopPositionGamesTableController()..addListener(_onRowsChanged);
  int _focusedIndex = -1;
  int _focusedMoveIndex = -1;
  bool _focusedGameAutoplaying = false;
  bool _reconcileScheduled = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.active) _keepGamesFocus();
    });
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onRowsChanged)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _PositionGamesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fen != widget.fen ||
        !_listEquals(oldWidget.moves, widget.moves) ||
        oldWidget.pinnedUci != widget.pinnedUci ||
        oldWidget.exactFenSearch != widget.exactFenSearch) {
      if (widget.active) _keepGamesFocusAfterFrame();
    }
    if (!oldWidget.active && widget.active) {
      _selectDefaultRowIfNeeded();
      _keepGamesFocusAfterFrame();
    }
  }

  void _keepGamesFocus() {
    if (!mounted || !widget.active) return;
    widget.onKeepGamesActive();
    _focusNode.requestFocus();
  }

  void _keepGamesFocusAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      _keepGamesFocus();
    });
  }

  void _onRowsChanged() {
    if (!mounted || _reconcileScheduled) return;
    _reconcileScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reconcileScheduled = false;
      if (!mounted) return;
      final total = _controller.rowCount;
      if (total <= 0) {
        if (_focusedIndex < 0 &&
            _focusedMoveIndex < 0 &&
            !_focusedGameAutoplaying) {
          _controller.select(null);
          return;
        }
        setState(() {
          _focusedIndex = -1;
          _focusedMoveIndex = -1;
          _focusedGameAutoplaying = false;
        });
        _controller.select(null);
        return;
      }
      if (_focusedIndex < 0 || _focusedIndex >= total) {
        setState(() {
          _focusedIndex = 0;
          _focusedMoveIndex = -1;
          _focusedGameAutoplaying = false;
        });
        _syncSelection(0);
        return;
      }
      // Re-sync the selection band with our cursor in case the row list
      // shifted out from under us (e.g. pagination merged in new rows).
      _syncSelection(_focusedIndex);
    });
  }

  void _selectDefaultRowIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      if (_focusedIndex >= 0 || _controller.rowCount <= 0) return;
      setState(() {
        _focusedIndex = 0;
        _focusedMoveIndex = -1;
        _focusedGameAutoplaying = false;
      });
      _syncSelection(0);
    });
  }

  void _syncSelection(int index) {
    final id = _controller.rowIdAt(index);
    _controller.select(id == null || id.isEmpty ? null : id);
  }

  void _previewGameLine(List<String> ucis, {bool autoplay = true, int? step}) {
    if (ucis.isEmpty) {
      widget.onClearPreviewUciMove?.call();
      return;
    }
    widget.onPreviewUciLine?.call(ucis, autoplay: autoplay, step: step);
  }

  void _stepNotationBack() {
    widget.onNotationStep?.call(-1);
    _keepGamesFocus();
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _setFocusedIndex(int next) {
    if (next == _focusedIndex) return;
    widget.onClearPreviewUciMove?.call();
    setState(() {
      _focusedIndex = next;
      _focusedMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
    if (next < 0) {
      _controller.select(null);
    } else {
      _syncSelection(next);
    }
  }

  void _moveFocusedRow(int delta, {bool preserveMoveFocus = false}) {
    final total = _controller.rowCount;
    if (total <= 0) return;
    final base = _focusedIndex < 0 ? 0 : _focusedIndex;
    final next = (base + delta).clamp(0, total - 1).toInt();

    if (!preserveMoveFocus || _focusedMoveIndex < 0) {
      _setFocusedIndex(next);
      return;
    }

    if (next == _focusedIndex) {
      _syncSelection(next);
      return;
    }

    final line = _controller.continuationAt(next);
    final nextMoveIndex = line.isEmpty ? -1 : 0;
    setState(() {
      _focusedIndex = next;
      _focusedMoveIndex = nextMoveIndex;
      _focusedGameAutoplaying = false;
    });

    final id = _controller.rowIdAt(next);
    if (id == null || id.isEmpty) {
      _controller.select(null);
      return;
    }
    _controller.select(
      id,
      preview: nextMoveIndex >= 0,
      autoplay: false,
      step: nextMoveIndex >= 0 ? nextMoveIndex : null,
    );
    if (nextMoveIndex < 0) widget.onClearPreviewUciMove?.call();
  }

  void _setFocusedIndexFromMouse(int next) {
    if (next == _focusedIndex && _focusedMoveIndex < 0) return;
    setState(() {
      _focusedIndex = next;
      _focusedMoveIndex = -1;
      _focusedGameAutoplaying = false;
    });
  }

  void _activateFocusedMoveFromPointer(int index, int step) {
    setState(() {
      _focusedIndex = index;
      _focusedMoveIndex = step;
      _focusedGameAutoplaying = false;
    });
    _keepGamesFocus();
  }

  List<String> _focusedLine() {
    if (_focusedIndex < 0) return const <String>[];
    return _controller.continuationAt(_focusedIndex);
  }

  void _previewFocusedGame({required bool autoplay, int? step}) {
    if (_focusedIndex < 0) return;
    _controller.previewSelected(autoplay: autoplay, step: step);
  }

  int? _activeContinuationStep() {
    if (_focusedIndex < 0) return null;
    if (_focusedMoveIndex >= 0) return _focusedMoveIndex;
    if (_focusedGameAutoplaying && widget.previewLineAutoplay) {
      return widget.previewLineStep;
    }
    return null;
  }

  List<String> _activeContinuationPrefix() {
    final step = _activeContinuationStep();
    if (step == null || step < 0 || _focusedIndex < 0) {
      return const <String>[];
    }
    final line = _focusedLine();
    if (line.isEmpty) return const <String>[];
    final target = step.clamp(0, line.length - 1).toInt();
    return List<String>.unmodifiable(line.take(target + 1));
  }

  Future<void> _activateFocusedSelection() async {
    if (_focusedIndex < 0) return;
    final step = _activeContinuationStep();
    if (step == null) {
      _keepGamesFocus();
      _controller.openSelected(focus: true);
      return;
    }

    final prefix = _activeContinuationPrefix();
    if (prefix.isEmpty || widget.onPlayUciLine == null) {
      _keepGamesFocus();
      _controller.openSelected(focus: true, continuationStep: step);
      return;
    }

    final picked = await showGameContinuationActionChooser(
      context: context,
      previewLine: _formatUciContinuationLine(widget.fen, prefix),
      plyCount: prefix.length,
      canInsertMoves: true,
      targetContext: context,
    );
    if (!mounted || picked == null) return;
    // Inserting a database game's moves reaches back to its source; a local
    // file's tree row is the user's own data.
    if (picked == GameContinuationAction.insertMoves &&
        !admitDesktopAction(
          ProviderScope.containerOf(context, listen: false),
          widget.localOpeningTreeIndex != null && widget.explorerScope == null
              ? const DesktopAccessContext(
                feature: DesktopFeature.localFiles,
                action: DesktopAction.insertMove,
                origin: DesktopDiscoveryOrigin.localFile,
              )
              : const DesktopAccessContext(
                feature: DesktopFeature.gamebase,
                action: DesktopAction.insertMove,
                origin: DesktopDiscoveryOrigin.gamebase,
              ),
          surface: 'explorer_insert_moves',
        )) {
      return;
    }
    switch (picked) {
      case GameContinuationAction.insertMoves:
        widget.onPlayUciLine?.call(
          ExplorerContinuationInsertion(
            ucis: prefix,
            sourceLabel: _controller.sourceLabelAt(_focusedIndex),
          ),
        );
        return;
      case GameContinuationAction.openGame:
        _keepGamesFocus();
        _controller.openSelected(focus: true, continuationStep: step);
        return;
    }
  }

  KeyEventResult _enterFocusedMove() {
    // Consume bare ←/→ even with no selection so the outer BoardPane
    // Shortcuts don't fire prev/next move while the Games tab owns focus.
    if (_focusedIndex < 0) return KeyEventResult.handled;
    final line = _focusedLine();
    if (line.isEmpty) return KeyEventResult.handled;
    final next =
        _focusedMoveIndex < 0
            ? 0
            : (_focusedMoveIndex + 1).clamp(0, line.length - 1).toInt();
    setState(() {
      _focusedMoveIndex = next;
      _focusedGameAutoplaying = false;
    });
    _previewFocusedGame(autoplay: false, step: next);
    _keepGamesFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _leaveOrStepBackFocusedMove() {
    if (_focusedMoveIndex > 0) {
      final next = _focusedMoveIndex - 1;
      setState(() {
        _focusedMoveIndex = next;
        _focusedGameAutoplaying = false;
      });
      _previewFocusedGame(autoplay: false, step: next);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (_focusedMoveIndex == 0) {
      setState(() {
        _focusedMoveIndex = -1;
        _focusedGameAutoplaying = false;
      });
      widget.onClearPreviewUciMove?.call();
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    _stepNotationBack();
    return KeyEventResult.handled;
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!widget.active) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final shortcuts =
        ref.read(keyboardShortcutsProvider).valueOrNull ??
        BoardShortcutMap(defaultBoardShortcuts());
    final key = event.logicalKey;
    if (_hasAnyModifierPressed()) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      return _enterFocusedMove();
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      return _leaveOrStepBackFocusedMove();
    }
    if (_matchesAction(
          event,
          shortcuts,
          BoardActionKey.rightRailActivateSelection,
        ) ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_focusedIndex < 0) return KeyEventResult.ignored;
      unawaited(_activateFocusedSelection());
      return KeyEventResult.handled;
    }
    final total = _controller.rowCount;
    if (total == 0) return KeyEventResult.ignored;
    if (_focusedMoveIndex >= 0 &&
        (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowUp)) {
      _moveFocusedRow(
        key == LogicalKeyboardKey.arrowDown ? 1 : -1,
        preserveMoveFocus: true,
      );
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveFocusedRow(1);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveFocusedRow(-1);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      final base = _focusedIndex < 0 ? 0 : _focusedIndex;
      final next = (base + kDesktopListPageStep).clamp(0, total - 1).toInt();
      _setFocusedIndex(next);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      final base = _focusedIndex < 0 ? 0 : _focusedIndex;
      final next = (base - kDesktopListPageStep).clamp(0, total - 1).toInt();
      _setFocusedIndex(next);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _setFocusedIndex(0);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _setFocusedIndex(total - 1);
      _keepGamesFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final activeContinuationStep = _activeContinuationStep();
    return Focus(
      focusNode: _focusNode,
      autofocus: widget.active,
      onKeyEvent: _handleKey,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _keepGamesFocus,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DesktopPositionGamesTable(
                fen: widget.fen,
                moves: widget.moves,
                exactFenSearch: widget.exactFenSearch,
                active: widget.active,
                uci: widget.pinnedUci,
                localOpeningTreeIndex: widget.localOpeningTreeIndex,
                localOpeningTreeTitle: widget.localOpeningTreeTitle,
                controller: _controller,
                activeContinuationStep: activeContinuationStep,
                activeContinuationAutoplay:
                    activeContinuationStep != null &&
                    _focusedGameAutoplaying &&
                    widget.previewLineAutoplay,
                onFocusRowIndex: (i) {
                  _setFocusedIndexFromMouse(i);
                  _keepGamesFocus();
                },
                onActivateContinuationStep: _activateFocusedMoveFromPointer,
                onPreviewContinuation: _previewGameLine,
              ),
            ),
            ExplorerFilterBar(
              compact: true,
              scopedPlayer: widget.explorerScope?.player,
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper: walk a [PgnGame]/dartchess `Position` chain and emit the UCI
/// move-list from the starting position up to a given ply cursor.
///
/// Lives here (next to the panel that consumes it) so the BoardPane glue
/// stays small.
List<String> uciLineFromPlies({
  required Position startingPosition,
  required List<String> sanMoves, // size = total plies; sanMoves[0] is move #1
  required int playedThroughPly, // inclusive; -1 => empty line
}) {
  if (playedThroughPly < 0) return const <String>[];
  final out = <String>[];
  Position position = startingPosition;
  final upTo = playedThroughPly.clamp(0, sanMoves.length - 1);
  for (var i = 0; i <= upTo; i++) {
    final move = position.parseSan(sanMoves[i]);
    if (move == null) break;
    out.add(move.uci);
    position = position.playUnchecked(move);
  }
  return List<String>.unmodifiable(out);
}

String _formatUciContinuationLine(String fen, List<String> ucis) {
  if (ucis.isEmpty) return 'No moves';
  final parts = fen.trim().split(RegExp(r'\s+'));
  final initialFullMove = parts.length >= 6 ? int.tryParse(parts[5]) ?? 1 : 1;
  final whiteFirst = parts.length >= 2 ? parts[1] == 'w' : true;

  Position position;
  try {
    position = Chess.fromSetup(
      Setup.parseFen(fen),
      ignoreImpossibleCheck: true,
    );
  } catch (_) {
    return ucis.join(' ');
  }

  final tokens = <String>[];
  var fullMove = initialFullMove;
  var whiteToMove = whiteFirst;
  for (final uci in ucis) {
    final move = Move.parse(uci);
    if (move == null) break;
    late final (Position, String) made;
    try {
      made = position.makeSan(move);
    } catch (_) {
      break;
    }
    final (next, san) = made;
    if (whiteToMove) {
      tokens.add('$fullMove.$san');
    } else if (tokens.isEmpty) {
      tokens.add('$fullMove…$san');
    } else {
      tokens.add(san);
    }
    position = next;
    if (!whiteToMove) fullMove += 1;
    whiteToMove = !whiteToMove;
  }
  return tokens.isEmpty ? ucis.join(' ') : tokens.join(' ');
}

/// Page-0 keyboard host. Wraps the caller-supplied [child] (the notation
/// ladder) in a Focus that owns the arrow-key cursor for the Notation tab,
/// so highlight selection is driven from inside the tab and consumed before
/// the outer BoardPane Shortcuts can re-route the keys elsewhere.
class _NotationKeyboardArea extends StatefulWidget {
  const _NotationKeyboardArea({
    required this.child,
    required this.active,
    required this.focusNode,
    required this.onActivate,
    required this.onVertical,
    required this.onStep,
    required this.onJumpToHead,
    required this.onJumpToTip,
  });

  final Widget child;
  final bool active;
  final FocusNode focusNode;
  final VoidCallback onActivate;
  final ValueChanged<NotationVerticalDirection>? onVertical;
  final bool Function(int delta)? onStep;
  final VoidCallback? onJumpToHead;
  final VoidCallback? onJumpToTip;

  @override
  State<_NotationKeyboardArea> createState() => _NotationKeyboardAreaState();
}

class _NotationKeyboardAreaState extends State<_NotationKeyboardArea> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      widget.focusNode.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant _NotationKeyboardArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active || !widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      widget.focusNode.requestFocus();
    });
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_isRightRailNextTabChord(event)) return KeyEventResult.ignored;
      if (_hasAnyModifierPressed()) return KeyEventResult.handled;
      widget.onStep?.call(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_isRightRailPreviousTabChord(event)) return KeyEventResult.ignored;
      if (_hasAnyModifierPressed()) return KeyEventResult.handled;
      widget.onStep?.call(-1);
      return KeyEventResult.handled;
    }
    if (_hasAnyModifierPressed()) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final cb = widget.onVertical;
      if (cb == null) return KeyEventResult.ignored;
      cb(NotationVerticalDirection.down);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final cb = widget.onVertical;
      if (cb == null) return KeyEventResult.ignored;
      cb(NotationVerticalDirection.up);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      final cb = widget.onJumpToHead;
      if (cb == null) return KeyEventResult.ignored;
      cb();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      final cb = widget.onJumpToTip;
      if (cb == null) return KeyEventResult.ignored;
      cb();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.active,
      onKeyEvent: _handleKey,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          widget.onActivate();
          widget.focusNode.requestFocus();
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            widget.onActivate();
            widget.focusNode.requestFocus();
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// A UCI move, checked for every ply of the line on every step.
final _kExplorerUciPattern = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
