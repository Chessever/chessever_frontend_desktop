import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:motor/motor.dart';

import 'package:chessever/desktop/panes/board_pane.dart'
    show
        DesktopBoardPlayerResult,
        PhoneBoardResultMark,
        boardClockResultFor,
        boardEnginePvArrowShapes;
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/compact_board_workspace.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';
import 'package:chessever/desktop/state/play_help_style.dart';
import 'package:chessever/desktop/widgets/arrow_move_eval_labels.dart';
import 'package:chessever/desktop/widgets/play_tool_rail.dart';
import 'package:chessever/desktop/widgets/play_post_game_brief.dart';
import 'package:chessever/desktop/auth/desktop_play_access.dart';
import 'package:chessever/desktop/widgets/toby/toby_bar.dart';
import 'package:chessever/desktop/services/play/play_live_move_classifier.dart';
import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/toby/toby_prediction.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/state/play_live_move_judgements.dart';
import 'package:chessever/desktop/state/toby_panel.dart';
import 'package:chessever/desktop/widgets/board_move_badge.dart';
import 'package:chessever/desktop/widgets/board_share_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/board_clock_capsule.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/editable_aware_shortcut_activator.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/event_info_popover.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever/services/lichess_move_annotations_service.dart';
import 'package:chessever/desktop/services/chessconnect/chessconnect_bridge.dart';
import 'package:chessever/desktop/services/chessconnect/chessconnect_sources.dart';
import 'package:chessever/desktop/services/play/engine_installer.dart';
import 'package:chessever/desktop/services/play/play_achievements.dart';
import 'package:chessever/desktop/services/play/play_analysis_cursor.dart';
import 'package:chessever/desktop/services/play/play_elo.dart';
import 'package:chessever/desktop/services/play/play_game_analysis.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/desktop/services/play/play_strength.dart';
import 'package:chessever/desktop/services/tournament_server/tournament_server.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/state/board_tab_sound_mute.dart';
import 'package:chessever/desktop/state/current_user_profile.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/play_setup.dart';
import 'package:chessever/desktop/state/play_user_country.dart';
import 'package:chessever/desktop/widgets/board_annotation_layer.dart';
import 'package:chessever/desktop/widgets/board_resize_handle.dart';
import 'package:chessever/desktop/widgets/chessconnect_slot.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/desktop/widgets/move_navigation_bar.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/play_forui_styles.dart';
import 'package:chessever/desktop/widgets/play_help_trigger.dart';
import 'package:chessever/desktop/widgets/resizable_split_view.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart';

/// Board-size preference for the Play pane, stored separately from the Board
/// pane's key: the size that feels right for analysing is not necessarily the
/// size that feels right for playing.
const _playBoardSizePreferenceKey = 'desktop_play_board_size_px_v1';

/// Fixed chrome around the play board. Both player rows span the board's
/// full width and end in the clock, so both clocks sit flush with the board's
/// right edge. The resize grip lives in the board's own bottom-right corner
/// (as on the Board pane), not in the player row.
/// The watching board's player row height and gap ([_BoardArea] in
/// board_pane.dart), so both boards sit at the same place.
const _playHeaderHeight = 48.0;
const _playHeaderGap = 4.0;
const _playBoardPadding = 16.0;
const _playResizeGripTarget = 16.0;

/// The eval bar left of the board. It follows the watching board's rule: it
/// shows while the engine is on and its gauge is enabled, and reads the same
/// search as the engine pane beside it. The board gives up this width when
/// it shows.
const _playEvalBarWidth = 24.0;
const _playEvalBarGap = 12.0;
const _playEvalBarReservedWidth = _playEvalBarWidth + _playEvalBarGap;

/// The bars beside the play board, each its own help module: Stockfish's
/// on the left, Toby's on the right.
({bool eval, bool toby}) _playBars(PlayHelpModules modules) => (
  eval: modules.evalBar,
  toby: modules.tobyBar,
);

({bool eval, bool toby}) _watchPlayBars(WidgetRef ref) =>
    _playBars(ref.watch(playHelpModulesProvider));

/// A phone draws the watching board's phone gauges: narrower, closer.
double _playBarWidth(bool compact) =>
    compact ? kPhoneGaugeWidth : _playEvalBarWidth;
double _playBarGap(bool compact) => compact ? kPhoneGaugeGap : _playEvalBarGap;

double _playBarsReservedWidth(
  ({bool eval, bool toby}) bars, {
  bool compact = false,
}) {
  final each =
      compact ? kPhoneGaugeWidth + kPhoneGaugeGap : _playEvalBarReservedWidth;
  return (bars.eval ? each : 0.0) + (bars.toby ? each : 0.0);
}

/// The tool rail right of the board (and of Toby's bar).
const _playToolRailGap = 14.0;
const _playToolRailReservedWidth = kPlayToolRailWidth + _playToolRailGap;

/// Everything beside the board square on its row: the bars and the rail.
double _playBoardSideReservedWidth(({bool eval, bool toby}) bars) =>
    _playBarsReservedWidth(bars) + _playToolRailReservedWidth;

const _playSplitStorageKey = 'play_pane.active_game.v1';
const _playBoardInitialWeight = 0.64;
const _playPanelInitialWeight = 0.36;

/// Active play-vs-bot view: board on the left, move list + game controls in a
/// resizable panel on the right. Reads [playSessionProviderFor] for the live
/// state of the owning tab — each Play tab carries its own session, so this
/// view is parameterised by [tabId].
///
/// The layout mirrors the Board (watching) pane: a [ResizableSplitView] with a
/// draggable gutter and a persisted width, plus a corner grip on the board
/// itself that sets an explicit board size and grows the column to fit it.
class PlayActiveGameView extends ConsumerStatefulWidget {
  const PlayActiveGameView({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<PlayActiveGameView> createState() => _PlayActiveGameViewState();
}

class _PlayActiveGameViewState extends ConsumerState<PlayActiveGameView> {
  late final PointerRoute _dismissThreatPointerRoute;
  final _splitController = ResizableSplitViewController();

  /// The Toby Predicts tab's state for this board: hover, pin and the
  /// arrows they put on the board.
  final _tobyPanel = TobyPanelController();

  /// Keeps the rail's analysis panel (engine search, explorer, split) alive
  /// when it moves under the result at the end of the game.
  final _analysisPanelKey = GlobalKey(debugLabel: 'play.analysisPanel');
  int? _reviewPly;
  int? _lastHistoryLength;

  /// The finished game as the reader analyses it: where the board is and
  /// the lines played from it. Only while this same game is over.
  PlayAnalysisCursor? _analysis;
  List<String>? _analysisHistory;
  String? _analysisStartingFen;
  bool _atLiveTip = true;
  double? _boardSizePreference;
  int? _lastPersistedBoardSize;

  /// The reader turned the board round. The board starts from their own
  /// side, as the game does.
  bool _flipped = false;

  /// This view's handle on the Chessconnect bridge (electronic boards in
  /// the web build). Attached only while this Play tab is the focused one.
  final Object _chessconnectOwner = Object();
  PlayChessconnectSource? _chessconnectSource;
  PlaySessionNotifier? _chessconnectNotifier;
  static int _chessconnectGames = 0;

  @override
  void initState() {
    super.initState();
    _dismissThreatPointerRoute = _onGlobalPointerDown;
    GestureBinding.instance.pointerRouter.addGlobalRoute(
      _dismissThreatPointerRoute,
    );
    unawaited(_loadBoardSizePreference());
    ref.listenManual<bool>(
      desktopTabsProvider.select((s) => s.activeId == widget.tabId),
      (_, isActive) => _syncChessconnect(isActive),
      fireImmediately: true,
    );
    ref.listenManual<PlaySessionState>(playSessionProviderFor(widget.tabId), (
      previous,
      next,
    ) {
      if (previous == null ||
          playChessconnectSignature(previous) !=
              playChessconnectSignature(next)) {
        _syncChessconnect(
          ref.read(desktopTabsProvider).activeId == widget.tabId,
        );
        ChessconnectBridge.instance.markChanged();
      }
    });
  }

  PlaySessionState? _readPlayStateForChessconnect() {
    if (!mounted) return null;
    if (ref.read(playSessionArgsByTabIdProvider)[widget.tabId] == null) {
      return null;
    }
    return ref.read(playSessionProviderFor(widget.tabId));
  }

  /// Attaches the live game while this tab is focused. A new notifier (the
  /// next game, a rematch) gets a new source, so Chessconnect sees a new
  /// game id.
  void _syncChessconnect(bool isActive) {
    final bridge = ChessconnectBridge.instance;
    if (!isActive) {
      bridge.detach(_chessconnectOwner);
      return;
    }
    final notifier = ref.read(playSessionProviderFor(widget.tabId).notifier);
    var source = _chessconnectSource;
    if (source == null || !identical(_chessconnectNotifier, notifier)) {
      _chessconnectNotifier = notifier;
      final gameKey = 'play:${++_chessconnectGames}';
      source = PlayChessconnectSource(
        readState: _readPlayStateForChessconnect,
        playHumanMove:
            (uci) =>
                mounted &&
                ref
                    .read(playSessionProviderFor(widget.tabId).notifier)
                    .playHumanMove(uci),
        gameKey: gameKey,
        readOrientation: () {
          final state = _readPlayStateForChessconnect();
          if (state == null) return null;
          return _flipped ? state.humanSide.opposite : state.humanSide;
        },
      );
      _chessconnectSource = source;
    }
    bridge.attach(_chessconnectOwner, source);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _dismissThreatPointerRoute,
    );
    ChessconnectBridge.instance.detach(_chessconnectOwner);
    _tobyPanel.dispose();
    super.dispose();
  }

  /// Left-clicking anywhere other than the Show Threat toggle dismisses
  /// Play's threat arrows, just like right-clicking the surround again.
  void _onGlobalPointerDown(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    if (event.buttons & kPrimaryMouseButton == 0) return;
    if (playThreatButtonHandled(event)) return;
    if (!mounted) return;
    if (ref.read(desktopTabsProvider).activeId != widget.tabId) return;
    if (!ref.read(playThreatShownProvider)) return;
    ref.read(playThreatShownProvider.notifier).set(false);
  }

  Future<void> _loadBoardSizePreference() async {
    // A prefs read that fails just means "no stored size" — the board still
    // has a sane default, so never let it take the pane down with it.
    int? stored;
    try {
      stored = await AppDatabase.instance.getInt(_playBoardSizePreferenceKey);
    } catch (_) {
      return;
    }
    if (!mounted || stored == null) return;
    final clamped =
        stored
            .clamp(kDesktopBoardMinSize.round(), kDesktopBoardMaxSize.round())
            .toDouble();
    setState(() {
      _boardSizePreference = clamped;
      _lastPersistedBoardSize = clamped.round();
    });
  }

  void _setBoardSize(double size) {
    final clamped =
        size.clamp(kDesktopBoardMinSize, kDesktopBoardMaxSize).toDouble();
    if (_boardSizePreference == clamped) return;
    setState(() => _boardSizePreference = clamped);
    // A grow-drag is bounded by the column width until the column itself
    // grows, so hand the split view the width the board now needs. The side
    // panel surrenders the difference down to its own minimum.
    final bars = _playBars(ref.read(playHelpModulesProvider));
    _splitController.setSize(
      0,
      clamped +
          _playBoardSideReservedWidth(bars) +
          (_playBoardPadding * 2) +
          16,
    );
  }

  void _persistBoardSize() {
    final size = _boardSizePreference;
    if (size == null) return;
    final rounded = size.round();
    if (_lastPersistedBoardSize == rounded) return;
    _lastPersistedBoardSize = rounded;
    unawaited(
      AppDatabase.instance
          .setInt(_playBoardSizePreferenceKey, rounded)
          .catchError((_) {}),
    );
  }

  void _resetBoardSize() {
    _lastPersistedBoardSize = null;
    setState(() => _boardSizePreference = null);
    unawaited(
      AppDatabase.instance
          .remove(_playBoardSizePreferenceKey)
          .catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionArgs = ref.watch(
      playSessionArgsByTabIdProvider.select((m) => m[widget.tabId]),
    );
    if (sessionArgs == null) {
      return const SizedBox.shrink();
    }

    final sessionProvider = playSessionProviderFor(widget.tabId);
    // Watch only non-clock structural fields here. Clock ticks (up to 10 Hz
    // in time trouble) only change whiteMillis/blackMillis/lastClockTick and
    // are observed directly by the leaf _LivePlayClockChip widgets so ticks
    // never rebuild the board, notation ladder, or analysis rail.
    final state =
        ref.watch(sessionProvider.select(_PlayBoardSnapshot.new)).state;
    final totalPlies = state.history.length;
    if (_lastHistoryLength != null && totalPlies < _lastHistoryLength!) {
      _reviewPly = null;
    }
    _lastHistoryLength = totalPlies;
    final reviewPly = _effectiveReviewPly(_reviewPly, totalPlies);
    final analysis = _analysisFor(state, reviewPly);
    final currentPly = reviewPly ?? totalPlies;
    _syncHelpAtLiveTip(
      analysis == null ? reviewPly == null : analysis.gamePly == totalPlies,
    );

    void goToPly(int ply) => _setReviewPly(ply, totalPlies);
    void goFirst() {
      if (analysis != null) {
        _moveAnalysis(analysis.jumpTo(const <int>[]));
      } else if (currentPly > 0) {
        goToPly(0);
      }
    }

    void goPrevious() {
      if (analysis != null) {
        _moveAnalysis(analysis.previous());
      } else if (currentPly > 0) {
        goToPly(currentPly - 1);
      }
    }

    void goNext() {
      if (analysis != null) {
        _moveAnalysis(analysis.next(), sound: true);
      } else if (currentPly < totalPlies) {
        goToPly(currentPly + 1);
      }
    }

    void goLast() {
      if (analysis != null) {
        _moveAnalysis(analysis.lineEnd());
      } else if (currentPly < totalPlies) {
        goToPly(totalPlies);
      }
    }

    final orientation = _flipped ? state.humanSide.opposite : state.humanSide;
    void flipBoard() {
      setState(() => _flipped = !_flipped);
      if (ChessconnectBridge.instance.isOwner(_chessconnectOwner)) {
        ChessconnectBridge.instance.markChanged();
      }
    }

    // The Board's threat key, as the player bound it (X by default).
    final threatChords = watchPlayShortcuts(
      ref,
    ).chordsFor(BoardActionKey.showThreat);

    final compact = isCompactWebLayout(context);
    final board = _PlayBoardColumn(
      state: state,
      tabId: widget.tabId,
      orientation: orientation,
      tobyPanel: _tobyPanel,
      chessconnectOwner: _chessconnectOwner,
      reviewPly: reviewPly,
      onReviewPlyChanged: goToPly,
      analysis: analysis,
      onAnalysisChanged: _moveAnalysis,
      onFlipBoard: flipBoard,
      boardSizePreference: _boardSizePreference,
      onBoardSizeChanged: _setBoardSize,
      onBoardSizeChangeEnd: _persistBoardSize,
      onBoardSizeReset: _resetBoardSize,
      compact: compact,
    );
    final moves = _PlayAnalysisRail(
      state: state,
      tabId: widget.tabId,
      orientation: orientation,
      tobyPanel: _tobyPanel,
      analysisPanelKey: _analysisPanelKey,
      reviewPly: reviewPly,
      onReviewPlyChanged: goToPly,
      analysis: analysis,
      onAnalysisChanged: _moveAnalysis,
      onFlipBoard: flipBoard,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.home): goFirst,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): goPrevious,
        const SingleActivator(LogicalKeyboardKey.arrowRight): goNext,
        const SingleActivator(LogicalKeyboardKey.end): goLast,
        if (!state.isGameOver)
          for (final chord in threatChords)
            for (final activator in chord.toAllPlatformActivators())
              EditableAwareShortcutActivator(activator):
                  () => togglePlayThreat(ref, widget.tabId),
      },
      child: Focus(
        autofocus: true,
        // The help keys (H for all of it, a module's own key for one) hold
        // to peek or press to spend a hint. A peek never outlives the
        // board's focus: a key released elsewhere would leave it on.
        onFocusChange: (focused) {
          if (!focused) {
            ref.read(playHelpUsageProvider(widget.tabId).notifier).endPeek();
          }
        },
        onKeyEvent:
            (_, event) =>
                !state.isGameOver && handlePlayHelpKey(ref, widget.tabId, event)
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored,
        child:
            compact
                ? CompactBoardWorkspace(
                  board: board,
                  moves: moves,
                  tools: PlayToolRail.compact(
                    tabId: widget.tabId,
                    showThreat: !state.isGameOver,
                    footer:
                        state.isGameOver
                            ? const <Widget>[]
                            : _playGameRailActions(
                              context,
                              ref,
                              widget.tabId,
                              compact: true,
                            ),
                  ),
                )
                : ResizableSplitView(
                  axis: Axis.horizontal,
                  controller: _splitController,
                  storageKey: _playSplitStorageKey,
                  children: [
                    SplitChild(
                      minSize: 320,
                      initialWeight: _playBoardInitialWeight,
                      label: 'Board',
                      collapsedIcon: Icons.grid_on_rounded,
                      dismissible: false,
                      child: board,
                    ),
                    SplitChild(
                      // Wide enough for the engine header's controls, as on the
                      // watching board.
                      minSize: math.max(
                        280,
                        EnginePanel.headerMinWidth(
                          context,
                          trailing: false,
                          pictureInPicture: false,
                        ),
                      ),
                      initialWeight: _playPanelInitialWeight,
                      label: 'Moves',
                      collapsedIcon: Icons.format_list_numbered_rounded,
                      child: moves,
                    ),
                  ],
                ),
      ),
    );
  }

  void _setReviewPly(int ply, int totalPlies) {
    final clamped = _clampPly(ply, totalPlies);
    final analysis = _analysis;
    if (analysis != null) {
      // Over the board and the move list a ply is a move of the game.
      _moveAnalysis(PlayAnalysisCursor.atPly(analysis.game, clamped));
      return;
    }
    setState(() {
      _reviewPly = clamped >= totalPlies ? null : clamped;
    });
    ref.read(playHelpAtLiveTipProvider(widget.tabId).notifier).state =
        _reviewPly == null;
  }

  /// The finished game's analysis, started where the reader was reviewing
  /// it. Gone while a game is in play, and for a new game on this tab.
  PlayAnalysisCursor? _analysisFor(PlaySessionState state, int? reviewPly) {
    if (!state.isGameOver) {
      _analysis = null;
      _analysisHistory = null;
      _analysisStartingFen = null;
      return null;
    }
    final current = _analysis;
    if (current != null &&
        _analysisStartingFen == state.startingFen &&
        (identical(_analysisHistory, state.history) ||
            listEquals(_analysisHistory, state.history))) {
      _analysisHistory = state.history;
      return current;
    }
    final started = PlayAnalysisCursor.atPly(
      _playNotationGame(state),
      reviewPly ?? state.history.length,
    );
    _analysis = started;
    _analysisHistory = state.history;
    _analysisStartingFen = state.startingFen;
    return started;
  }

  /// Puts the board at [next], when there is somewhere to go.
  void _moveAnalysis(PlayAnalysisCursor? next, {bool sound = false}) {
    if (next == null || !mounted) return;
    setState(() => _analysis = next);
    final history = ref.read(playSessionProviderFor(widget.tabId)).history;
    ref.read(playHelpAtLiveTipProvider(widget.tabId).notifier).state =
        next.gamePly == history.length;
    final san = next.move?.san;
    if (!sound || san == null) return;
    final settings = ref.read(boardSettingsProviderNew).valueOrNull;
    if (shouldPlayTabSound(
      tabId: widget.tabId,
      activeTabId: ref.read(desktopTabsProvider).activeId,
      globallyEnabled: settings?.soundEnabled ?? true,
    )) {
      AudioPlayerService.instance.playSfxForSan(san);
    }
  }

  /// Keeps [playHelpAtLiveTipProvider] in step when the review resets
  /// during a build (a new game, a take-back). A provider cannot change
  /// mid-build, so it changes after the frame.
  void _syncHelpAtLiveTip(bool atTip) {
    _atLiveTip = atTip;
    if (ref.read(playHelpAtLiveTipProvider(widget.tabId)) == atTip) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(playHelpAtLiveTipProvider(widget.tabId).notifier).state =
          _atLiveTip;
    });
  }
}

/// Keeps side effects for a live play session attached even when the board
/// surface is temporarily unmounted, such as when a tournament player clicks
/// around to observe other games.
class PlaySessionLifecycleListener extends ConsumerWidget {
  const PlaySessionLifecycleListener({
    super.key,
    required this.tabId,
    required this.child,
  });

  final String tabId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSession = ref.watch(
      playSessionArgsByTabIdProvider.select((m) => m.containsKey(tabId)),
    );
    if (!hasSession) return child;
    final container = ProviderScope.containerOf(context, listen: false);

    ref.listen<PlaySessionState>(playSessionProviderFor(tabId), (
      previous,
      next,
    ) {
      if (previous != null && next.history.length > previous.history.length) {
        _playMoveSound(ref, previous, next);
        _publishTournamentProgress(ref, next, tabId);
      }
      if (previous?.isGameOver != true && next.isGameOver) {
        _scheduleFinishPlaySession(container, next, tabId);
      }
    });
    // With live help on, moves are judged from the first one, whether or
    // not the board is on show yet.
    ref.listen<PlayLiveMoveJudgements>(
      playLiveMoveJudgementsProvider(tabId),
      (_, _) {},
    );
    // The help the game uses is counted from its first move.
    ref.listen<PlayHelpUsage>(playHelpUsageProvider(tabId), (_, _) {});
    return child;
  }

  void _playMoveSound(
    WidgetRef ref,
    PlaySessionState previous,
    PlaySessionState next,
  ) {
    final settings = ref.read(boardSettingsProviderNew).valueOrNull;
    // The listener outlives a hidden Play tab on purpose so the game keeps
    // advancing, but its move sounds belong to the tab the user is reading.
    if (!shouldPlayTabSound(
      tabId: tabId,
      activeTabId: ref.read(desktopTabsProvider).activeId,
      globallyEnabled: settings?.soundEnabled ?? true,
    )) {
      return;
    }
    try {
      final move = NormalMove.fromUci(next.history.last);
      final san = previous.position.makeSan(move).$2;
      AudioPlayerService.instance.playSfxForSan(san);
    } catch (_) {
      AudioPlayerService.instance.playSound(SfxType.move);
    }
  }
}

void _publishTournamentProgress(
  WidgetRef ref,
  PlaySessionState state,
  String tabId,
) {
  final tournamentContext =
      ref.read(playSessionArgsByTabIdProvider)[tabId]?.tournamentContext;
  if (tournamentContext == null ||
      state.endReason == PlayEndReason.aborted ||
      state.history.isEmpty) {
    return;
  }
  ref
      .read(tournamentServerProvider.notifier)
      .recordHumanGameProgress(
        gameId: tournamentContext.gameId,
        fen: state.position.fen,
        movesUci: state.history,
        whiteMillis: state.whiteMillis,
        blackMillis: state.blackMillis,
      );
}

void _scheduleFinishPlaySession(
  ProviderContainer container,
  PlaySessionState state,
  String tabId, {
  bool recordGame = true,
}) {
  // Finishing a game swaps the Play tab into a Board tab and invalidates the
  // same play-session provider that is currently notifying this listener.
  // Defer the mutation until StateNotifier has finished walking its listeners.
  scheduleMicrotask(() {
    if (!container.read(playSessionArgsByTabIdProvider).containsKey(tabId)) {
      return;
    }
    _finishPlaySession(container, state, tabId, recordGame: recordGame);
  });
}

Future<void> _recordCompletedGame(
  ProviderContainer container,
  PlaySessionState state,
  PlaySessionArgs? args, {
  String? tabId,
  PlayHelpUsage? help,
}) async {
  final tournamentContext = args?.tournamentContext;
  if (state.endReason == PlayEndReason.aborted) {
    if (tournamentContext != null) {
      container
          .read(tournamentServerProvider.notifier)
          .resetHumanGame(tournamentContext.gameId);
    }
    return;
  }
  final repository = container.read(playProfileRepositoryProvider);
  final stockfishInstall = container.read(
    engineInstallProvider(BotEngineKind.stockfish),
  );
  final stockfishPath =
      engineReady(stockfishInstall) ? stockfishInstall.binaryPath : null;
  final analyzerBinaryPath = stockfishPath ?? args?.engineBinaryPath;
  final analyzerEngine =
      stockfishPath != null ? BotEngineKind.stockfish : state.config.engine;
  final analyzed = await const PlayGameAnalyzer().analyzeSession(
    state,
    analyzerBinaryPath: analyzerBinaryPath,
    analyzerEngine: analyzerEngine,
    userDisplayName: repository.currentDisplayName,
    userCountryCode: container.read(playUserCountryCodeProvider),
    sourceOverride:
        tournamentContext == null ? null : PlayGameSource.tournament,
    eventTitle: tournamentContext?.tournamentTitle,
    eventRound: tournamentContext?.round,
    tournamentGameId: tournamentContext?.gameId,
  );
  // The help the game used rides with it: the save keeps only that share
  // of a rating gain (`metadata.help.gainFactor`).
  final record =
      help == null || !help.usedAny
          ? analyzed
          : analyzed.copyWith(
            metadata: {...analyzed.metadata, 'help': help.toJson()},
          );
  final profile = container.read(playUserProfileProvider).valueOrNull;
  final rewards = await container
      .read(playAchievementsProvider.notifier)
      .recordSingleGame(
        state,
        contributions: record.badgeContributions,
        analysis: record.analysis,
        humanRating: profile == null ? null : _playHumanRating(state, profile),
      );
  // Only while this same finished game is still on its tab (not after a
  // Rematch or New game), so a brief never shows another game's numbers.
  bool stillShown() =>
      tabId != null &&
      args != null &&
      identical(container.read(playSessionArgsByTabIdProvider)[tabId], args);
  if (stillShown()) {
    container.read(playFinishedRewardsProvider(tabId!).notifier).state =
        rewards;
  }
  final achievements = container.read(playAchievementsProvider);
  final saved = await repository.saveCompletedGame(
    record,
    achievements: achievements,
  );
  // The rating the save applied is the authority: the preview taken at the
  // end of the game may have read a profile a previous save had not
  // refreshed yet.
  final before = saved.ratingBefore;
  final after = saved.ratingAfter;
  final shown =
      tabId == null ? null : container.read(playFinishedRatingProvider(tabId));
  if (stillShown() && before != null && after != null && shown != null) {
    container
        .read(playFinishedRatingProvider(tabId!).notifier)
        .state = PlayFinishedRating(
      ladder: shown.ladder,
      before: before,
      after: after,
      provisional: shown.provisional,
      gainFactor: shown.gainFactor,
    );
  }
  if (tournamentContext != null) {
    container
        .read(tournamentServerProvider.notifier)
        .recordHumanGameResult(
          gameId: tournamentContext.gameId,
          result: record.result,
          fen: state.position.fen,
          movesUci: state.history,
          whiteMillis: state.whiteMillis,
          blackMillis: state.blackMillis,
          endReason: state.endReason.banner,
        );
  }
  container.invalidate(playUserProfileProvider);
  container.invalidate(playRecentGamesProvider);
  for (final tc in RatedTimeControl.values) {
    container.invalidate(playRatingHistoryProvider(tc));
  }
}

void _finishPlaySession(
  ProviderContainer container,
  PlaySessionState state,
  String tabId, {
  bool recordGame = true,
}) {
  final args = container.read(playSessionArgsByTabIdProvider)[tabId];
  final tournamentContext = args?.tournamentContext;
  // Read before a tournament game clears its tab, which starts a new count.
  final help = container.read(playHelpUsageProvider(tabId));
  if (state.endReason == PlayEndReason.aborted) {
    if (tournamentContext != null) {
      container
          .read(tournamentServerProvider.notifier)
          .resetHumanGame(tournamentContext.gameId);
    }
    _clearPlaySession(container, tabId);
    return;
  }

  if (state.endReason != PlayEndReason.aborted) {
    if (tournamentContext != null) {
      _recordTournamentGameResult(container, state, tournamentContext);
      _clearPlaySession(container, tabId);
    } else {
      // The finished game stays on its own board, at the size and in the
      // layout the player chose, with the post-game brief beside it. The
      // full report on the Board is one click away (Full report).
      _rememberFinishedRating(container, state, tabId);
    }
  }
  if (recordGame) {
    unawaited(
      _recordCompletedGame(container, state, args, tabId: tabId, help: help),
    );
  }
}

/// Takes the rating change the game makes before it is saved: once saved,
/// the profile already holds the new rating and a fresh computation would
/// read the change from the wrong base.
void _rememberFinishedRating(
  ProviderContainer container,
  PlaySessionState state,
  String tabId,
) {
  final rated = toRatedTimeControl(state.config.category);
  final profile = container.read(playUserProfileProvider).valueOrNull;
  final score = _scoreForSide(state.outcome, state.humanSide);
  if (rated == null || profile == null || score == null) return;
  final help = container.read(playHelpUsageProvider(tabId));
  final gainFactor = help.usedAny ? playHelpGainFactor(help) : 1.0;
  // The same Glicko-2 step saveCompletedGame applies, help included.
  final outcome = ratePlayGame(
    stats: profile.statsFor(rated),
    opponentRating: state.config.elo,
    score: score,
    at: DateTime.now(),
    gainFactor: gainFactor,
  );
  container
      .read(playFinishedRatingProvider(tabId).notifier)
      .state = PlayFinishedRating(
    ladder: rated.displayName,
    before: outcome.ratingBefore,
    after: outcome.ratingAfter,
    provisional: outcome.provisionalAfter,
    gainFactor: gainFactor,
  );
}

void _forgetFinishedGame(ProviderContainer container, String tabId) {
  container.read(playFinishedRatingProvider(tabId).notifier).state = null;
  container.read(playFinishedRewardsProvider(tabId).notifier).state = null;
}

void _recordTournamentGameResult(
  ProviderContainer container,
  PlaySessionState state,
  PlayTournamentContext tournamentContext,
) {
  final result = _playResultForOutcome(state.outcome);
  if (result == '*') return;
  container
      .read(tournamentServerProvider.notifier)
      .recordHumanGameResult(
        gameId: tournamentContext.gameId,
        result: result,
        fen: state.position.fen,
        movesUci: state.history,
        whiteMillis: state.whiteMillis,
        blackMillis: state.blackMillis,
        endReason: state.endReason.banner,
      );
}

void _openFinishedPlayGameBoard(
  ProviderContainer container,
  PlaySessionState state,
  String tabId,
  PlaySessionArgs? args,
) {
  final tabs = container.read(desktopTabsProvider);
  if (tabs.activeId != tabId || tabs.active?.kind != TabKind.play) return;

  final userDisplayName =
      container.read(playProfileRepositoryProvider).currentDisplayName;
  final boardArgs = _finishedPlayBoardArgs(
    state,
    args,
    userDisplayName: userDisplayName,
    userCountryCode: container.read(playUserCountryCodeProvider),
  );
  openBoardGameTabFromContainer(
    container,
    boardArgs,
    reuseExisting: false,
    replaceActive: true,
  );
  _clearPlaySession(container, tabId);
}

/// Opens the finished game, with the lines the reader played on it, in a
/// Board tab of its own beside this one. The Play tab stays as it is.
void _openPlayAnalysisBoard(
  ProviderContainer container,
  PlaySessionState state,
  PlaySessionArgs? args,
  PlayAnalysisCursor? analysis,
) {
  final boardArgs = _finishedPlayBoardArgs(
    state,
    args,
    userDisplayName:
        container.read(playProfileRepositoryProvider).currentDisplayName,
    userCountryCode: container.read(playUserCountryCodeProvider),
    analysis: analysis,
  );
  openBoardGameTabFromContainer(container, boardArgs, reuseExisting: false);
}

void _clearPlaySession(ProviderContainer container, String tabId) {
  _forgetFinishedGame(container, tabId);
  container.read(playSessionArgsByTabIdProvider.notifier).update((m) {
    if (!m.containsKey(tabId)) return m;
    return <String, PlaySessionArgs>{...m}..remove(tabId);
  });
  container.invalidate(playSessionProviderFor(tabId));
  // Same as _leavePlaySession: a discarded session must not leak its
  // drawings into the next game hosted by this tab.
  container.read(boardAnnotationsProvider(tabId).notifier).clear();
  container.read(playSetupProvider.notifier).clearStartingSeed();
}

BoardTabGameArgs _finishedPlayBoardArgs(
  PlaySessionState state,
  PlaySessionArgs? args, {
  required String userDisplayName,
  String? userCountryCode,
  PlayAnalysisCursor? analysis,
}) {
  final humanFed = userCountryCode ?? '';
  final tournamentContext = args?.tournamentContext;
  final humanIsWhite = state.humanSide == Side.white;
  final bot = state.botIdentity;
  final whiteName = humanIsWhite ? userDisplayName : bot.fullName;
  final blackName = humanIsWhite ? bot.fullName : userDisplayName;
  final result = _playResultForOutcome(state.outcome);
  // With the reader's analysis, its lines go too, and the Board opens on
  // the position they were looking at.
  final game = (analysis?.game ?? _playNotationGame(state)).copyWith(
    gameId: tournamentContext?.gameId ?? 'play-finished',
    metadata: <String, dynamic>{
      'Event':
          tournamentContext?.tournamentTitle ??
          (state.config.hasStartingPositionSeed
              ? 'ChessEver Play from here'
              : 'ChessEver Play'),
      'Round': tournamentContext?.round.toString() ?? '-',
      'White': whiteName,
      'Black': blackName,
      'Result': result,
      'TimeControl':
          '${state.config.baseSeconds}+${state.config.incrementSeconds}',
      'Termination': state.endReason.banner,
      'ChessEverSource':
          tournamentContext == null
              ? (state.config.hasStartingPositionSeed
                  ? PlayGameSource.playFromHere.value
                  : PlayGameSource.singlePlay.value)
              : PlayGameSource.tournament.value,
      if (tournamentContext == null) ...{
        'ChessEverEngineKind': state.config.engine.name,
        'ChessEverEngineElo': state.config.elo.toString(),
        'ChessEverBaseSeconds': state.config.baseSeconds.toString(),
        'ChessEverIncSeconds': state.config.incrementSeconds.toString(),
        'ChessEverCategory': state.config.category.name,
        'ChessEverHumanColor':
            state.humanSide == Side.white ? 'white' : 'black',
        if (state.config.hasStartingPositionSeed)
          'ChessEverStartingFen': state.startingFen,
      },
      if (tournamentContext != null)
        'ChessEverTournamentGameId': tournamentContext.gameId,
      if (!humanIsWhite) ...{
        'WhiteTitle': bot.title ?? '',
        'WhiteElo': bot.elo.toString(),
        'WhiteFed': bot.countryCode,
        if (humanFed.isNotEmpty) 'BlackFed': humanFed,
      },
      if (humanIsWhite) ...{
        'BlackTitle': bot.title ?? '',
        'BlackElo': bot.elo.toString(),
        'BlackFed': bot.countryCode,
        if (humanFed.isNotEmpty) 'WhiteFed': humanFed,
      },
    },
  );
  final pgn = exportGameToPgn(game);
  final whiteTitle = humanIsWhite ? '' : (bot.title ?? '');
  final blackTitle = humanIsWhite ? (bot.title ?? '') : '';
  final whiteRating = humanIsWhite ? 0 : bot.elo;
  final blackRating = humanIsWhite ? bot.elo : 0;
  final label =
      tournamentContext == null
          ? '$whiteName vs $blackName'
          : '${tournamentContext.tournamentTitle}: $whiteName vs $blackName';
  return BoardTabGameArgs(
    pgn: pgn,
    label: label,
    whiteName: whiteName,
    blackName: blackName,
    whiteFederation: humanIsWhite ? humanFed : bot.countryCode,
    blackFederation: humanIsWhite ? bot.countryCode : humanFed,
    whiteTitle: whiteTitle,
    blackTitle: blackTitle,
    whiteRating: whiteRating,
    blackRating: blackRating,
    initialBoardFlipped: state.humanSide == Side.black,
    initialFen: analysis?.position.fen ?? state.position.fen,
    // Lines played past the game's end are moves after it on the Board, as
    // if played there; the result stays on the game's own last move.
    gameEndingPlyIndex: state.history.isEmpty ? null : state.history.length - 1,
    fenSeed: analysis?.position.fen ?? state.position.fen,
    tournamentTitle: tournamentContext?.tournamentTitle ?? '',
    gameListSelectedId: tournamentContext?.gameId,
  );
}

String _playResultForOutcome(Outcome? outcome) {
  if (outcome == Outcome.whiteWins) return '1-0';
  if (outcome == Outcome.blackWins) return '0-1';
  if (outcome == Outcome.draw) return '1/2-1/2';
  return '*';
}

@visibleForTesting
BoardTabGameArgs debugFinishedPlayBoardArgs(
  PlaySessionState state,
  PlaySessionArgs? args, {
  required String userDisplayName,
  String? userCountryCode,
  PlayAnalysisCursor? analysis,
}) {
  return _finishedPlayBoardArgs(
    state,
    args,
    userDisplayName: userDisplayName,
    userCountryCode: userCountryCode,
    analysis: analysis,
  );
}

@visibleForTesting
void debugOpenFinishedPlayGameBoard(
  ProviderContainer container,
  PlaySessionState state,
  String tabId,
  PlaySessionArgs? args,
) {
  _openFinishedPlayGameBoard(container, state, tabId, args);
}

@visibleForTesting
void debugScheduleFinishPlaySession(
  ProviderContainer container,
  PlaySessionState state,
  String tabId,
) {
  _scheduleFinishPlaySession(container, state, tabId, recordGame: false);
}

@visibleForTesting
void debugFinishPlaySession(
  ProviderContainer container,
  PlaySessionState state,
  String tabId,
) {
  _finishPlaySession(container, state, tabId, recordGame: false);
}

/// Resolves the play board's square and the bounds its resize grip may drag
/// between, given the space the split view's board column has handed over
/// (already inside [_playBoardPadding]).
///
/// [growLimit] is deliberately bound by the vertical budget alone: horizontal
/// room can always be won back by growing the column through the split view,
/// so clamping a grow-drag to the current width would make the grip no-op at
/// the column edge.
@visibleForTesting
({double boardSize, double minBoardSize, double growLimit})
computePlayBoardMetrics({
  required double width,
  required double height,
  double? boardSizePreference,
  double reservedWidth = 0,
  double headerHeight = _playHeaderHeight,
  double headerGap = _playHeaderGap,
}) {
  final vLimit = math.max(0.0, height - (headerHeight * 2) - (headerGap * 2));
  final maxBoardSize = math.max(0.0, math.min(width - reservedWidth, vLimit));
  final minBoardSize = math.min(kDesktopBoardMinSize, maxBoardSize);
  final defaultSize = math.min(maxBoardSize, kDesktopBoardDefaultSize);
  final boardSize =
      maxBoardSize <= 0
          ? 0.0
          : (boardSizePreference ?? defaultSize)
              .clamp(minBoardSize, math.min(maxBoardSize, kDesktopBoardMaxSize))
              .toDouble();
  return (
    boardSize: boardSize,
    minBoardSize: minBoardSize,
    growLimit: math.max(minBoardSize, math.min(vLimit, kDesktopBoardMaxSize)),
  );
}

/// The board, its two player rows, the corner resize grip and the move-nav
/// cluster underneath — everything that lives in the split view's left child.
///
/// Sizing mirrors the Board pane: the player rows are fixed chrome, the board
/// claims the largest square that fits what is left, and an explicit
/// [boardSizePreference] (set by the corner grip) overrides that default
/// within the shared min/max bounds.
class _PlayBoardColumn extends ConsumerWidget {
  const _PlayBoardColumn({
    required this.state,
    required this.tabId,
    required this.orientation,
    required this.tobyPanel,
    required this.chessconnectOwner,
    required this.reviewPly,
    required this.onReviewPlyChanged,
    required this.analysis,
    required this.onAnalysisChanged,
    required this.onFlipBoard,
    required this.boardSizePreference,
    required this.onBoardSizeChanged,
    required this.onBoardSizeChangeEnd,
    required this.onBoardSizeReset,
    required this.compact,
  });

  final PlaySessionState state;
  final String tabId;

  /// The side at the bottom of the board.
  final Side orientation;
  final TobyPanelController tobyPanel;
  final Object chessconnectOwner;
  final int? reviewPly;
  final ValueChanged<int> onReviewPlyChanged;

  /// The finished game's analysis; null while the game is in play.
  final PlayAnalysisCursor? analysis;
  final void Function(PlayAnalysisCursor? next, {bool sound}) onAnalysisChanged;
  final VoidCallback onFlipBoard;
  final double? boardSizePreference;
  final ValueChanged<double> onBoardSizeChanged;
  final VoidCallback onBoardSizeChangeEnd;
  final VoidCallback onBoardSizeReset;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topSide = orientation == Side.white ? Side.black : Side.white;
    final bottomSide = orientation;
    final totalPlies = state.history.length;
    final currentPly = reviewPly ?? totalPlies;
    // Same preference the Board pane reads, so the move-nav cluster appears
    // (or stays out of the board's way) identically in both places. Arrow
    // keys, Home and End navigate regardless of this row.
    final showMoveNavigation =
        !compact &&
        ref.watch(
          boardSettingsProviderNew.select(
            (s) =>
                s.valueOrNull?.showMoveNavigation ??
                const BoardSettingsNew().showMoveNavigation,
          ),
        );
    // Room for the bars follows the chosen help; what fills it follows the
    // help on screen, so peeking never moves the board.
    final bars = _watchPlayBars(ref);
    final shownBars = _playBars(ref.watch(playHelpShownProvider(tabId)));
    final showEvalBar = bars.eval;
    final evalBarReserved =
        compact
            ? _playBarsReservedWidth(bars, compact: true)
            : _playBoardSideReservedWidth(bars);
    final analysis = this.analysis;
    final review = _playShownSnapshot(state, reviewPly, analysis);
    final headerHeight = compact ? kPhoneBoardPlayerHeight : _playHeaderHeight;
    final headerGap = compact ? kPhoneBoardPlayerGap : _playHeaderGap;
    final barWidth = _playBarWidth(compact);
    final barGap = _playBarGap(compact);

    return BoardSurfaceLayout(
      compact: compact,
      board: Stack(
        fit: StackFit.passthrough,
        children: [
          if (!state.isGameOver)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('play-board-surround-threat-trigger'),
                behavior: HitTestBehavior.opaque,
                onSecondaryTapUp: (_) => togglePlayThreat(ref, tabId),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(
              compact ? kPhoneBoardPadding : _playBoardPadding,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Player rows eat fixed vertical space; the board takes the
                // square of whatever is left, bounded by the column width.
                final metrics = computePlayBoardMetrics(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  boardSizePreference:
                      compact ? kDesktopBoardMaxSize : boardSizePreference,
                  reservedWidth: evalBarReserved,
                  headerHeight: headerHeight,
                  headerGap: headerGap,
                );
                final boardSize = metrics.boardSize;
                if (boardSize <= 0) return const SizedBox.shrink();

                return Center(
                  heightFactor: compact ? 1 : null,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showEvalBar) ...[
                          Padding(
                            // Line the bar up with the board square, between
                            // the two player rows.
                            padding: EdgeInsets.only(
                              top: headerHeight + headerGap,
                            ),
                            child:
                                shownBars.eval
                                    ? _PlayEvalBar(
                                      fen: review.position.fen,
                                      width: barWidth,
                                      height: boardSize,
                                      isFlipped: orientation == Side.black,
                                    )
                                    : PlayHeldBackBar(
                                      width: barWidth,
                                      height: boardSize,
                                    ),
                          ),
                          SizedBox(width: barGap),
                        ],
                        SizedBox(
                          width: boardSize,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    height: headerHeight,
                                    child: _PlayerRow(
                                      state: state,
                                      side: topSide,
                                      tabId: tabId,
                                      compact: compact,
                                    ),
                                  ),
                                  SizedBox(height: headerGap),
                                  SizedBox(
                                    width: boardSize,
                                    height: boardSize,
                                    child: _BoardInteractive(
                                      state: state,
                                      tabId: tabId,
                                      orientation: orientation,
                                      tobyPanel: tobyPanel,
                                      reviewPly: reviewPly,
                                      onReviewPlyChanged: onReviewPlyChanged,
                                      onFlip: onFlipBoard,
                                      analysis: analysis,
                                      onAnalysisChanged: onAnalysisChanged,
                                    ),
                                  ),
                                  SizedBox(height: headerGap),
                                  SizedBox(
                                    height: headerHeight,
                                    child: _PlayerRow(
                                      state: state,
                                      side: bottomSide,
                                      tabId: tabId,
                                      compact: compact,
                                    ),
                                  ),
                                ],
                              ),
                              // Same placement as the Board pane: a 16px target in
                              // the board's extreme bottom-right corner, clear of
                              // the piece centre and out of the player row.
                              if (!compact)
                                Positioned(
                                  right: 0,
                                  bottom: headerHeight + headerGap,
                                  child: SizedBox.square(
                                    dimension: _playResizeGripTarget,
                                    child: BoardResizeHandle(
                                      boardSize: boardSize,
                                      minSize: metrics.minBoardSize,
                                      maxSize: metrics.growLimit,
                                      onResize: onBoardSizeChanged,
                                      onResizeEnd: onBoardSizeChangeEnd,
                                      onReset: onBoardSizeReset,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (bars.toby) ...[
                          SizedBox(width: barGap),
                          Padding(
                            padding: EdgeInsets.only(
                              top: headerHeight + headerGap,
                            ),
                            child: SizedBox(
                              width: barWidth,
                              height: boardSize,
                              child:
                                  !shownBars.toby
                                      ? PlayHeldBackBar(
                                        width: barWidth,
                                        height: boardSize,
                                      )
                                      : TobyBarSurface(
                                        target: _playTobyTarget(
                                          ref,
                                          state,
                                          review,
                                          tabId: tabId,
                                        ),
                                        controller: tobyPanel,
                                        result: _playTobyResult(state, review),
                                        positionKey: review.position.fen,
                                        flipped: orientation == Side.black,
                                        width: barWidth,
                                        height: boardSize,
                                      ),
                            ),
                          ),
                        ],
                        if (!compact) ...[
                          const SizedBox(width: _playToolRailGap),
                          Padding(
                            padding: const EdgeInsets.only(
                              top: _playHeaderHeight + _playHeaderGap,
                            ),
                            child: PlayToolRail(
                              tabId: tabId,
                              height: boardSize,
                              showThreat: !state.isGameOver,
                              footer:
                                  state.isGameOver
                                      ? const <Widget>[]
                                      : _playGameRailActions(
                                        context,
                                        ref,
                                        tabId,
                                      ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      navigation: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact && !state.isGameOver && playHelpIsHeldBack(ref, tabId))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PlayHelpTrigger(tabId: tabId, height: 44),
            ),
          if (showMoveNavigation && analysis != null)
            MoveNavigationBar(
              compact: compact,
              canGoBack: analysis.canGoBack,
              canGoForward: analysis.canGoForward,
              onFirst: () => onAnalysisChanged(analysis.jumpTo(const <int>[])),
              onPrevious: () => onAnalysisChanged(analysis.previous()),
              onNext: () => onAnalysisChanged(analysis.next(), sound: true),
              onLast: () => onAnalysisChanged(analysis.lineEnd()),
              onFlipBoard: onFlipBoard,
              moveLabel: playAnalysisMoveLabel(analysis),
            )
          else if (showMoveNavigation)
            MoveNavigationBar(
              compact: compact,
              canGoBack: currentPly > 0,
              canGoForward: currentPly < totalPlies,
              onFirst: () => onReviewPlyChanged(0),
              onPrevious: () => onReviewPlyChanged(currentPly - 1),
              onNext: () => onReviewPlyChanged(currentPly + 1),
              onLast: () => onReviewPlyChanged(totalPlies),
              onFlipBoard: onFlipBoard,
              moveLabel: _playMoveLabel(_playNotationGame(state), currentPly),
            ),
          ChessconnectSlot(owner: chessconnectOwner),
        ],
      ),
    );
  }
}

/// What Toby reads for the position on the play board, shared by the Toby
/// bar and the Toby rows so both ask once: the players as they are (the
/// reader's rating on this game's ladder against the bot's strength) at
/// this game's clock.
TobyTarget _playTobyTarget(
  WidgetRef ref,
  PlaySessionState state,
  _PlayReviewSnapshot review, {
  required String tabId,
}) {
  final foreground = ref.watch(
    desktopTabsProvider.select((tabs) => tabs.activeId == tabId),
  );
  final profile = ref.watch(playUserProfileProvider).valueOrNull;
  final humanRating = _playHumanRating(state, profile);
  final whiteIsHuman = state.humanSide == Side.white;
  final position = review.position;
  final config = state.config;
  return resolveTobyTarget(
    foreground: foreground,
    previewing: false,
    gameOver: position.isGameOver || (state.isGameOver && review.isLiveTip),
    variant: null,
    positionKey: position.fen,
    request: () {
      final line = tobyReadableLine(
        startFen: state.startingFen,
        moves: review.moveUcis,
      );
      if (line == null) return null;
      return TobyRequest(
        startFen: line.startFen,
        moves: line.moves,
        whiteRating: whiteIsHuman ? humanRating : state.botIdentity.elo,
        blackRating: whiteIsHuman ? state.botIdentity.elo : humanRating,
        baseTimeSeconds:
            config.baseSeconds == config.effectiveBlackBaseSeconds
                ? config.baseSeconds
                : null,
        incrementSeconds:
            position.turn == Side.white
                ? config.whiteIncrementSeconds
                : config.effectiveBlackIncrementSeconds,
        category:
            config.category == TimeControlCategory.custom
                ? tobyCadenceForClock(
                  config.baseSeconds,
                  config.incrementSeconds,
                ).wire
                : config.category.displayName,
        clocks: _playTobyClocks(state, review),
      );
    },
  );
}

TobyClockSnapshot? _playTobyClocks(
  PlaySessionState state,
  _PlayReviewSnapshot review,
) {
  final ply = review.gamePly;
  if (ply == null) return null;
  final whiteStart = state.config.whiteBaseSeconds * 1000;
  final blackStart = state.config.effectiveBlackBaseSeconds * 1000;
  if (ply == 0) return (whiteMs: whiteStart, blackMs: blackStart);
  final times = state.clockAfterMoveMillis;
  if (ply > times.length) return null;
  final whiteToMove = review.position.turn == Side.white;
  return tobyPostMoveClocks(
    whiteToMove: whiteToMove,
    moverMs: times[ply - 1],
    opponentMs:
        ply > 1 ? times[ply - 2] : (whiteToMove ? whiteStart : blackStart),
  );
}

/// The game's result for the Toby bar: the finished game's result at its
/// last move (a resignation, a flag), else the position's own outcome.
TobyWdl? _playTobyResult(PlaySessionState state, _PlayReviewSnapshot review) {
  final shown = review.position;
  return tobyResultWdl(
    pgnResult:
        state.isGameOver && review.isLiveTip
            ? _playResultForOutcome(state.outcome)
            : null,
    outcome: shown.isGameOver ? (shown.outcome ?? Outcome.draw) : null,
  );
}

/// The eval bar beside the play board: the engine pane's own search of the
/// position on the board, so bar and lines always agree. Same as the
/// watching board's bar.
class _PlayEvalBar extends ConsumerWidget {
  const _PlayEvalBar({
    required this.fen,
    required this.width,
    required this.height,
    required this.isFlipped,
  });

  final String fen;
  final double width;
  final double height;
  final bool isFlipped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(
      boardEvalProvider(fen).select(
        (state) => (
          evaluation: state.evaluation,
          mate: state.mate,
          isEvaluating: state.isEvaluating,
        ),
      ),
    );
    return DesktopEvalBar(
      width: width,
      height: height,
      isFlipped: isFlipped,
      evaluation: snapshot.evaluation,
      mate: snapshot.mate,
      isEvaluating: snapshot.isEvaluating,
      positionKey: _playEvalPositionKey(fen),
      retainWhileRetargeting: true,
    );
  }
}

/// The key a FEN's search is known by: placement, side to move, castling
/// and en passant, without the move counters.
String _playEvalPositionKey(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 4) return fen.trim();
  return parts.take(4).join(' ');
}

/// One player's row above or below the play board, drawn as the watching
/// board draws its player rows ([DesktopBoardPlayerHeader]): avatar, flag,
/// name and rating, then the clock capsule flush right. Playing adds only
/// what a player needs: the reader's own profile button as their avatar,
/// the clock ticking live (red in its last seconds) and the rating change
/// once a rated game ends.
class _PlayerRow extends ConsumerWidget {
  const _PlayerRow({
    required this.state,
    required this.side,
    required this.tabId,
    required this.compact,
  });

  final PlaySessionState state;
  final Side side;
  final String tabId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isHuman = side == state.humanSide;
    final profile = ref.watch(playUserProfileProvider).valueOrNull;
    final label =
        isHuman
            ? (profile?.displayName.trim().isNotEmpty == true
                ? profile!.displayName.trim()
                : 'You')
            : state.botIdentity.displayName;
    // The reader's federation is their Countrymen country.
    final federation =
        isHuman
            ? ref.watch(playUserCountryCodeProvider)
            : state.botIdentity.countryCode;
    final ratedTc = toRatedTimeControl(state.config.category);
    final rating =
        isHuman ? _playHumanRating(state, profile) : state.botIdentity.elo;
    final detail =
        isHuman
            ? (ratedTc != null ? ratedTc.displayName : 'Custom (unrated)')
            : '${playStrengthLabel(state.config.engine, state.botIdentity.elo)}'
                ' • ${state.botIdentity.profileLine}';
    final score = state.isGameOver ? _scoreForSide(state.outcome, side) : null;
    final result = switch (score) {
      1.0 => DesktopBoardPlayerResult.won,
      0.0 => DesktopBoardPlayerResult.lost,
      0.5 => DesktopBoardPlayerResult.draw,
      _ => null,
    };
    // Taken when the game ended: the saved profile already holds the new
    // rating, so recomputing would read the change from the wrong base.
    final finishedRating = ref.watch(playFinishedRatingProvider(tabId));
    final eloDelta =
        (state.isGameOver && isHuman && score != null)
            ? finishedRating?.delta
            : null;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 0,
        vertical: compact ? 1 : 2,
      ),
      child: LayoutBuilder(
        builder: (context, row) {
          // The watching board's sizes: 14/13 on a wide row, 13/12 below.
          final wide = !compact && row.maxWidth >= 530;
          final detailStyle = TextStyle(fontSize: wide ? 13 : 12, height: 1.15);
          return Row(
            children: [
              // A phone shows the result at the far left, as the watching
              // board does there.
              if (compact && result != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PhoneBoardResultMark(result: result),
                ),
              if (!compact && row.maxWidth >= (kIsWeb ? 360 : 320)) ...[
                isHuman
                    ? DesktopUserProfileButton(
                      size: 32,
                      tooltip: 'Open my player profile',
                      onPress: () => openCurrentUserProfileTab(ref),
                    )
                    : _PlayBotAvatar(name: label),
                const SizedBox(width: 12),
              ],
              if (federation != null && federation.isNotEmpty) ...[
                RasterCountryFlag(
                  federation,
                  width: compact ? 20 : 22,
                  height: compact ? 14 : 15,
                  borderRadius: BorderRadius.circular(2),
                ),
                SizedBox(width: compact ? 5 : 7),
              ],
              Expanded(
                child: DesktopTooltip(
                  message: detail,
                  child: LayoutBuilder(
                    builder:
                        (context, constraints) => Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.foreground,
                                  fontSize: wide ? 14 : 13,
                                  height: 1.15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (rating > 0 &&
                                constraints.maxWidth >=
                                    (compact ? 118 : 176)) ...[
                              const SizedBox(width: 5),
                              Text(
                                '$rating',
                                style: detailStyle.copyWith(
                                  color: context.chessColors.secondary,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                            if (eloDelta != null) ...[
                              const SizedBox(width: 6),
                              _EloDeltaPill(
                                key: ValueKey(
                                  'elo-${side.name}-${state.endReason.name}-${state.history.length}',
                                ),
                                delta: eloDelta,
                              ),
                            ],
                          ],
                        ),
                  ),
                ),
              ),
              SizedBox(width: compact ? 6 : 10),
              _LivePlayClockChip(
                tabId: tabId,
                side: side,
                compact: compact,
                result: compact ? null : result,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The bot's avatar: its initials in the watching board's avatar tile.
class _PlayBotAvatar extends StatelessWidget {
  const _PlayBotAvatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials =
        words.take(2).map((w) => w.characters.first.toUpperCase()).join();
    return Container(
      key: const ValueKey<String>('play-board-bot-avatar'),
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color:
            context.chessColors.isLight
                ? context.chessColors.hover
                : const Color(0xFF2A2B2F),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.10),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: context.chessColors.foreground.withValues(alpha: 0.78),
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Leaf clock watcher isolated in its own [RepaintBoundary] so 1-10 Hz clock
/// ticks repaint only this capsule instead of rebuilding [PlayActiveGameView].
class _LivePlayClockChip extends ConsumerWidget {
  const _LivePlayClockChip({
    required this.tabId,
    required this.side,
    required this.compact,
    this.result,
  });

  final String tabId;
  final Side side;
  final bool compact;
  final DesktopBoardPlayerResult? result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (millis, active) = ref.watch(
      playSessionProviderFor(tabId).select(
        (s) => (
          side == Side.white ? s.whiteMillis : s.blackMillis,
          s.activeClock == side && !s.isGameOver,
        ),
      ),
    );
    final result = this.result;
    return BoardClockCapsule(
      key: ValueKey('play-clock-${side.name}'),
      isToMove: active,
      urgent: active && millis < 10000,
      compact: compact,
      result: result == null ? null : boardClockResultFor(context, result),
      clockBuilder:
          (style) => Text(
            formatPlayBoardClock(millis),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: style,
          ),
    );
  }
}

/// A play clock in the watching board's format (`05:00`, `1:30:00`), with
/// tenths in its last ten seconds (`00:09.4`) so the pressure is felt.
@visibleForTesting
String formatPlayBoardClock(int millis) {
  final ms = millis < 0 ? 0 : millis;
  if (ms < 10000) {
    final tenths = (ms % 1000) ~/ 100;
    return '00:0${ms ~/ 1000}.$tenths';
  }
  return formatClockDisplayFromSeconds(ms ~/ 1000);
}

double? _scoreForSide(Outcome? outcome, Side side) {
  if (outcome == null) return null;
  if (outcome == Outcome.draw) return 0.5;
  final winner = outcome.winner;
  if (winner == null) return null;
  return winner == side ? 1.0 : 0.0;
}

/// ELO change pill — rendered next to the human player's name when a
/// rated game ends. Spring-mounted so it lands rather than pops in.
class _EloDeltaPill extends StatefulWidget {
  const _EloDeltaPill({super.key, required this.delta});

  final int delta;

  @override
  State<_EloDeltaPill> createState() => _EloDeltaPillState();
}

class _EloDeltaPillState extends State<_EloDeltaPill> {
  double _mounted = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _mounted = 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final delta = widget.delta;
    final color =
        delta > 0
            ? context.chessColors.statusGreen
            : (delta < 0
                ? context.chessColors.error
                : context.chessColors.secondary);
    final sign = delta > 0 ? '+' : (delta < 0 ? '−' : '±');
    final magnitude = delta.abs();
    return SingleMotionBuilder(
      value: _mounted,
      motion: DesktopMotion.arrival,
      builder: (context, t, child) {
        // Scale-only landing: the chip is readable from the first frame
        // even if the spring never ticks (backgrounded tab, throttled
        // ticker), instead of sitting at opacity 0 until it settles.
        return MotionScale(
          scale: 0.7 + (0.3 * t),
          alignment: Alignment.centerLeft,
          child: child,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          border: Border.all(color: color.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          '$sign$magnitude',
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

class _BoardInteractive extends ConsumerStatefulWidget {
  const _BoardInteractive({
    required this.state,
    required this.tabId,
    required this.orientation,
    required this.tobyPanel,
    required this.reviewPly,
    required this.onReviewPlyChanged,
    required this.onFlip,
    required this.analysis,
    required this.onAnalysisChanged,
  });

  final PlaySessionState state;
  final String tabId;
  final Side orientation;
  final TobyPanelController tobyPanel;
  final int? reviewPly;
  final ValueChanged<int> onReviewPlyChanged;
  final VoidCallback onFlip;
  final PlayAnalysisCursor? analysis;
  final void Function(PlayAnalysisCursor? next, {bool sound}) onAnalysisChanged;

  @override
  ConsumerState<_BoardInteractive> createState() => _BoardInteractiveState();
}

class _BoardInteractiveState extends ConsumerState<_BoardInteractive> {
  NormalMove? _promotionPending;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final workspace = playBoardPresentationWorkspace(widget.tabId);
    final threeD =
        ref.watch(boardPresentationProvider(workspace)) ==
        BoardPresentation.threeD;
    final notifier = ref.read(playSessionProviderFor(widget.tabId).notifier);
    final orientation = widget.orientation;
    final analysis = widget.analysis;
    final review = _playShownSnapshot(state, widget.reviewPly, analysis);
    // The report's mark for the move that made the position on the board,
    // once the live classifier has judged it. A line's moves have none.
    final moveIndex = (review.gamePly ?? 0) - 1;
    // What the board draws is the help on screen (held back: none).
    final modules = ref.watch(playHelpShownProvider(widget.tabId));
    final classification =
        moveIndex < 0 || !(modules.moveMarks || state.isGameOver)
            ? null
            : ref.watch(
              playLiveMoveJudgementsProvider(
                widget.tabId,
              ).select((judgements) => judgements.classes[moveIndex]),
            );
    final badgeSquare =
        classification == null
            ? null
            : boardMoveBadgeSquare(review.position, review.lastMove);
    // Premoves and the game's own moves belong to the live position of a
    // game in play. Once it is over the board is the reader's to analyse:
    // either side moves from any position, as on the Board.
    final isLiveTip = review.isLiveTip && !state.isGameOver;
    final analysing = state.isGameOver && analysis != null;
    final playerSide =
        analysing
            ? cg.PlayerSide.both
            : state.isGameOver || !isLiveTip
            ? cg.PlayerSide.none
            : (state.humanSide == Side.white
                ? cg.PlayerSide.white
                : cg.PlayerSide.black);
    void playAnalysisMove(String uci) {
      final current = widget.analysis;
      if (current == null) return;
      widget.onAnalysisChanged(current.play(uci), sound: true);
    }

    final annotations = ref.watch(boardAnnotationsProvider(widget.tabId));
    // Position-keyed ink, exactly like the watching board: drawings live
    // under the game position that was displayed when drawn — never the
    // transient virtual premove board — so queueing/clearing premoves can't
    // hide or resurrect them, and every move/navigation step shows only its
    // own position's shapes.
    final positionKey = annotationPositionKey(review.position.fen);
    final positionShapes = annotations.shapesForPosition(positionKey);
    final premoveShapes =
        isLiveTip
            ? _premoveShapes(state.premoves)
            : const ISet<cg.Shape>.empty();
    final mergedShapes =
        positionShapes.isEmpty
            ? premoveShapes
            : premoveShapes.addAll(positionShapes);
    // Render the post-premove (virtual) board so chessground sees pieces at
    // their queued destinations. Without this, the user can only stack one
    // premove per piece — chessground would still see the original FEN and
    // refuse to grab a pawn that has "already" advanced in the queue.
    final virtualBoard =
        isLiveTip
            ? buildVirtualPlayBoard(state.position.board, state.premoves)
            : review.position.board;
    final boardFen = virtualBoard.fen;
    // Once per build, not per resize frame inside the LayoutBuilder.
    final validMoves = makeLegalMoves(review.position);
    // Stockfish's arrows, when the player chose them: the first move of each
    // of its lines for the position on the board, as the watching board
    // draws them.
    final shownFen = review.position.fen;
    final engineSettings =
        ref.watch(engineSettingsProviderNew).valueOrNull ??
        const EngineSettings();
    // The opponent's threat, when the player asked for it: Stockfish's
    // replies if the player could pass. Only on the player's own turn (the
    // question is what they must answer) and never in check, where a pass
    // is illegal. It replaces every other arrow, so nothing mixes with it.
    final threatShown =
        ref.watch(playThreatShownProvider) &&
        !state.isGameOver &&
        playThreatApplies(review.position, humanSide: state.humanSide);
    final maxEngineArrows = engineSettings.getMaxArrowsOnBoard();
    final threatFirstMoves =
        !threatShown
            ? ''
            : ref.watch(
              boardEvalProvider(
                threatFenForBoardEval(shownFen),
              ).select((s) => _pvFirstMovesKey(s.pvs, maxEngineArrows)),
            );
    final threatArrows =
        threatFirstMoves.isEmpty
            ? const ISet<cg.Shape>.empty()
            : ISet<cg.Shape>(
              boardEnginePvArrowShapes(
                fen: shownFen,
                pvs: _pvsFromFirstMovesKey(threatFirstMoves),
                settings: engineSettings,
                threatMode: true,
              ),
            );
    final engineFirstMoves =
        threatShown || modules.arrows != PlayHelpArrows.stockfish
            ? ''
            : ref.watch(
              boardEvalProvider(
                shownFen,
              ).select((s) => _pvFirstMovesKey(s.pvs, maxEngineArrows)),
            );
    final engineArrows =
        engineFirstMoves.isEmpty
            ? const ISet<cg.Shape>.empty()
            : ISet<cg.Shape>(
              boardEnginePvArrowShapes(
                fen: shownFen,
                pvs: _pvsFromFirstMovesKey(engineFirstMoves),
                settings: engineSettings,
              ),
            );
    final helpArrows = threatShown ? threatArrows : engineArrows;
    final threeDClocks =
        threeD && isLiveTip
            ? ref.watch(
              playSessionProviderFor(
                widget.tabId,
              ).select((s) => (white: s.whiteMillis, black: s.blackMillis)),
            )
            : null;
    // The player's own arrows that are legal moves here, for their evals.
    final ownArrows = <cg.Arrow>[
      if (modules.arrowEvals)
        for (final shape in positionShapes)
          if (shape is cg.Arrow) shape,
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final size = c.maxWidth < c.maxHeight ? c.maxWidth : c.maxHeight;
        // Left-click anywhere on the board square clears this position's
        // drawings (Lichess / Chess.com convention, same as the watching
        // board). A Listener stays out of the gesture arena, so piece
        // selection, drags and the right-click handlers below are unaffected.
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (boardViewControlHandled(event) ||
                event.buttons & kPrimaryMouseButton == 0) {
              return;
            }
            ref
                .read(boardAnnotationsProvider(widget.tabId).notifier)
                .clear(positionKey: positionKey);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Use onSecondaryTapUp so plain right-drag (arrow draw via
            // BoardAnnotationLayer) doesn't also fire premove-clear. Tap-up
            // only fires when no drag occurred.
            onSecondaryTapUp:
                isLiveTip && state.premoves.isNotEmpty
                    ? (_) => notifier.clearPremoves()
                    : null,
            child: BoardAnnotationLayer(
              tabId: widget.tabId,
              size: size,
              orientation: orientation,
              positionKey: positionKey,
              // Toby's arrows are listened to here alone, so a hover over
              // one of its rows repaints the board and nothing around it.
              child: ValueListenableBuilder<TobyBoardArrows?>(
                valueListenable: widget.tobyPanel.boardArrows,
                builder:
                    (context, toby, _) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        DesktopChessBoard(
                          presentationWorkspace: workspace,
                          // Nothing sits on the squares: the 2D/3D choice is
                          // in the rail's actions, as on the watching board.
                          showInlineViewSelector: false,
                          presentationPlayers: (
                            white: (
                              name:
                                  state.humanSide == Side.white
                                      ? 'You'
                                      : state.botIdentity.displayName,
                              detail:
                                  state.humanSide == Side.white
                                      ? ''
                                      : '${state.botIdentity.elo}',
                              clock:
                                  threeDClocks != null
                                      ? formatPlayBoardClock(threeDClocks.white)
                                      : '',
                            ),
                            black: (
                              name:
                                  state.humanSide == Side.black
                                      ? 'You'
                                      : state.botIdentity.displayName,
                              detail:
                                  state.humanSide == Side.black
                                      ? ''
                                      : '${state.botIdentity.elo}',
                              clock:
                                  threeDClocks != null
                                      ? formatPlayBoardClock(threeDClocks.black)
                                      : '',
                            ),
                          ),
                          onPresentationPrimaryInput:
                              () => ref
                                  .read(
                                    boardAnnotationsProvider(
                                      widget.tabId,
                                    ).notifier,
                                  )
                                  .clear(positionKey: positionKey),
                          onProjectedAnnotation: (from, to, color) {
                            final annotations = ref.read(
                              boardAnnotationsProvider(widget.tabId).notifier,
                            );
                            if (from == to) {
                              annotations.toggleCircle(
                                from,
                                color,
                                positionKey: positionKey,
                              );
                              if (isLiveTip && state.premoves.isNotEmpty) {
                                notifier.clearPremoves();
                              }
                            } else {
                              annotations.toggleArrow(
                                from,
                                to,
                                color,
                                positionKey: positionKey,
                              );
                            }
                          },
                          onPresentationStep:
                              (delta) => widget.onReviewPlyChanged(
                                (review.gamePly ?? state.history.length) +
                                    delta,
                              ),
                          onPresentationJump:
                              (delta) => widget.onReviewPlyChanged(
                                delta < 0 ? 0 : state.history.length,
                              ),
                          onPresentationFlip: widget.onFlip,
                          presentationBadge: board3DMoveGlyph(
                            classification?.name,
                          ),
                          presentationBadgeSquare: badgeSquare,
                          size: size,
                          fen: boardFen,
                          orientation: orientation,
                          playerSide: playerSide,
                          sideToMove: review.position.turn,
                          validMoves: validMoves,
                          lastMove: review.lastMove,
                          premove:
                              isLiveTip
                                  ? _lastQueuedPremove(state.premoves)
                                  : null,
                          onSetPremove:
                              isLiveTip
                                  ? (move) {
                                    if (move == null) {
                                      notifier.clearPremoves();
                                      return;
                                    }
                                    if (move is NormalMove) {
                                      notifier.queuePremove(move.uci);
                                    }
                                  }
                                  : null,
                          promotionMove:
                              isLiveTip || analysing ? _promotionPending : null,
                          onPromotionSelection: (role) {
                            final pending = _promotionPending;
                            if (pending == null) return;
                            if (role == null) {
                              setState(() => _promotionPending = null);
                              return;
                            }
                            final promoted = pending.withPromotion(role);
                            setState(() => _promotionPending = null);
                            if (analysing) {
                              playAnalysisMove(promoted.uci);
                              return;
                            }
                            notifier.playHumanMove(promoted.uci);
                          },
                          // One arrow source at a time: Stockfish's lines
                          // or Toby's guesses, as the player chose. A Toby
                          // row under the pointer still shows its move.
                          shapes: _withTobyArrows(
                            helpArrows.isEmpty
                                ? mergedShapes
                                : mergedShapes.addAll(helpArrows),
                            !threatShown &&
                                    toby != null &&
                                    (modules.arrows == PlayHelpArrows.toby ||
                                        toby.exclusive)
                                ? toby
                                : null,
                            fen: review.position.fen,
                          ),
                          squareHighlights:
                              isLiveTip
                                  ? _premoveHeatMap(state.premoves)
                                  : const IMapConst<Square, cg.SquareHighlight>(
                                    {},
                                  ),
                          isCheck: review.position.isCheck,
                          onMove: (move, {viaDragAndDrop}) {
                            if (analysing) {
                              if (move is! NormalMove) return;
                              if (move.promotion == null &&
                                  _isPromotingPawnMove(review.position, move)) {
                                setState(() => _promotionPending = move);
                                return;
                              }
                              playAnalysisMove(move.uci);
                              return;
                            }
                            if (!isLiveTip) {
                              widget.onReviewPlyChanged(state.history.length);
                              return;
                            }
                            if (move is! NormalMove) return;
                            final isHumansTurn = state.isHumanToMove;
                            // If it's the human's turn the engine reply path applies the move
                            // directly. Otherwise stack as a premove so chess.com-style
                            // pre-input keeps working.
                            if (isHumansTurn) {
                              // Detect promotion: pawn reaching the last rank without a role.
                              final piece = state.position.board.pieceAt(
                                move.from,
                              );
                              if (piece != null &&
                                  piece.role == Role.pawn &&
                                  move.promotion == null &&
                                  (move.to.rank == Rank.eighth ||
                                      move.to.rank == Rank.first)) {
                                setState(() => _promotionPending = move);
                                return;
                              }
                              notifier.playHumanMove(move.uci);
                            } else {
                              notifier.queuePremove(move.uci);
                            }
                          },
                        ),
                        if (!threeD && ownArrows.isNotEmpty)
                          Positioned.fill(
                            child: ArrowMoveEvalLabels(
                              fen: shownFen,
                              arrows: ownArrows,
                              boardSize: size,
                              orientation: orientation,
                              liveLinesFen: shownFen,
                            ),
                          ),
                        if (!threeD &&
                            badgeSquare != null &&
                            classification != null)
                          BoardMoveBadge.annotation(
                            boardSize: size,
                            square: badgeSquare,
                            flipped: orientation == Side.black,
                            type: annotationTypeForClassification(
                              classification,
                            ),
                          ),
                      ],
                    ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// [shapes] with Toby's arrows, the way the watching board draws them: only
/// while the board shows the position they were read for ([fen]). A hovered
/// candidate's arrow is then the only shape on the board; Toby's top three
/// (or a pinned candidate) join the reader's own drawings.
ISet<cg.Shape> _withTobyArrows(
  ISet<cg.Shape> shapes,
  TobyBoardArrows? toby, {
  required String fen,
}) {
  if (toby == null || toby.positionKey != fen || toby.arrows.isEmpty) {
    return shapes;
  }
  if (toby.exclusive) return ISet<cg.Shape>(toby.arrows);
  return shapes.addAll(toby.arrows);
}

/// Whether a threat can be read for [position]: the player is to move, so
/// the question is what they must answer, and could pass (not in check, the
/// game not decided).
@visibleForTesting
bool playThreatApplies(Position position, {required Side humanSide}) =>
    position.turn == humanSide && !position.isCheck && !position.isGameOver;

/// Shows or hides the opponent's threat. The choice is saved, so the next
/// game starts with it as the player left it.
void togglePlayThreat(WidgetRef ref, String tabId) =>
    ref.read(playThreatShownProvider.notifier).toggle();

/// A pawn reaching its last rank: the move needs a promotion piece.
bool _isPromotingPawnMove(Position position, NormalMove move) {
  final piece = position.board.pieceAt(move.from);
  return piece != null &&
      piece.role == Role.pawn &&
      (move.to.rank == Rank.eighth || move.to.rank == Rank.first);
}

NormalMove? _lastQueuedPremove(List<String> premoves) {
  for (final uci in premoves.reversed) {
    final move = _tryParseNormalMove(uci);
    if (move != null) return move;
  }
  return null;
}

ISet<cg.Shape> _premoveShapes(List<String> premoves) {
  if (premoves.isEmpty) return const ISet<cg.Shape>.empty();
  final shapes = <cg.Shape>[];
  for (var i = 0; i < premoves.length; i++) {
    final move = _tryParseNormalMove(premoves[i]);
    if (move == null || move.from == move.to) continue;
    final alpha = (0.42 + (i * 0.06)).clamp(0.42, 0.78).toDouble();
    final scale = (0.52 + (i * 0.04)).clamp(0.52, 0.78).toDouble();
    shapes.add(
      cg.Arrow(
        color: kPrimaryColor.withValues(alpha: alpha),
        orig: move.from,
        dest: move.to,
        scale: scale,
      ),
    );
  }
  return shapes.toISet();
}

IMap<Square, cg.SquareHighlight> _premoveHeatMap(List<String> premoves) {
  if (premoves.isEmpty) {
    return const IMapConst<Square, cg.SquareHighlight>({});
  }
  final visits = <Square, int>{};
  for (final uci in premoves) {
    final move = _tryParseNormalMove(uci);
    if (move == null) continue;
    visits[move.from] = (visits[move.from] ?? 0) + 1;
    visits[move.to] = (visits[move.to] ?? 0) + 1;
  }
  final highlights = <Square, cg.SquareHighlight>{};
  for (final entry in visits.entries) {
    final alpha =
        (0.14 + ((entry.value - 1) * 0.10)).clamp(0.14, 0.64).toDouble();
    highlights[entry.key] = cg.SquareHighlight(
      details: cg.HighlightDetails(
        solidColor: kPrimaryColor.withValues(alpha: alpha),
      ),
    );
  }
  return highlights.lock;
}

NormalMove? _tryParseNormalMove(String uci) {
  try {
    return NormalMove.fromUci(uci);
  } catch (_) {
    return null;
  }
}

/// The report's marks (!!, !, ?!, ?, ?? …) for the move list, keyed by
/// mainline ply index, as every watching surface shows them. Empty when
/// [shown] is false.
@visibleForTesting
Map<int, LichessMoveAnnotation> playMoveMarkAnnotations(
  Map<int, GameMoveClassification> classes, {
  bool shown = true,
}) {
  if (!shown) return const <int, LichessMoveAnnotation>{};
  return <int, LichessMoveAnnotation>{
    for (final entry in classes.entries)
      entry.key: LichessMoveAnnotation(
        type: annotationTypeForClassification(entry.value),
        comment: '',
        useClassificationIcon: true,
        reportOwnsMoveQuality: true,
      ),
  };
}

/// The right rail of a game in play: the same rail as the watching board.
/// It holds the engine pane with its Stockfish and Toby Predicts tabs, the
/// opening explorer, the move list carrying each move's report mark, the
/// move controls and the board actions. Below it are the game's own controls.
///
/// There is no Like here: liked games are listed publicly, and a game
/// against a bot is the player's own.
class _PlayAnalysisRail extends ConsumerWidget {
  const _PlayAnalysisRail({
    required this.state,
    required this.tabId,
    required this.orientation,
    required this.tobyPanel,
    required this.analysisPanelKey,
    required this.reviewPly,
    required this.onReviewPlyChanged,
    required this.analysis,
    required this.onAnalysisChanged,
    required this.onFlipBoard,
  });

  final PlaySessionState state;
  final String tabId;
  final Side orientation;
  final TobyPanelController tobyPanel;
  final GlobalKey analysisPanelKey;
  final int? reviewPly;
  final ValueChanged<int> onReviewPlyChanged;

  /// The finished game's analysis; null while the game is in play.
  final PlayAnalysisCursor? analysis;
  final void Function(PlayAnalysisCursor? next, {bool sound}) onAnalysisChanged;
  final VoidCallback onFlipBoard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analysis = this.analysis;
    final game = _playNotationGame(state);
    final total = game.mainline.length;
    final review = _playShownSnapshot(state, reviewPly, analysis);
    // On a line the reader played the game's ply is where the line left.
    final currentPly =
        analysis?.gamePly ?? analysis?.branchPly ?? reviewPly ?? total;
    final position = review.position;
    final lineUcis = review.moveUcis;
    final notationUseFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    final notationPieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final classes = ref.watch(
      playLiveMoveJudgementsProvider(tabId).select((j) => j.classes),
    );
    final profile = ref.watch(playUserProfileProvider).valueOrNull;
    final foreground = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == tabId),
    );
    final tobyTab = ref.watch(tobyTabSelectedProvider);
    final humanRating = _playHumanRating(state, profile);
    final headers = _playRailHeaders(state, game, humanRating: humanRating);

    // A move chosen from the explorer or Toby's rows is played only on the
    // player's turn at the live position, like a move made on the board.
    // Once the game is over it is played on the board being analysed.
    void playUci(String uci) {
      if (analysis != null) {
        onAnalysisChanged(analysis.play(uci), sound: true);
        return;
      }
      if (!review.isLiveTip || state.isGameOver || !state.isHumanToMove) {
        return;
      }
      ref.read(playSessionProviderFor(tabId).notifier).playHumanMove(uci);
    }

    void goToPly(int ply) => onReviewPlyChanged(_clampPly(ply, total));

    // The rail keeps its shape for the chosen help; its content is the help
    // on screen, and a curtain while it is held back.
    final chosen = ref.watch(playHelpModulesProvider);
    final modules = ref.watch(playHelpShownProvider(tabId));
    // The engine pane opens when some of its help is revealed (a peek at
    // Toby alone shows Toby alone); until then the help shelf stands in.
    final paneRevealed =
        modules.engineLines ||
        modules.tobyPredictions ||
        modules.arrows == PlayHelpArrows.toby;
    final heldBack = chosen.anyOn && modules != chosen && !paneRevealed;
    final enginePaneChosen =
        chosen.engineLines ||
        chosen.tobyPredictions ||
        chosen.arrows == PlayHelpArrows.toby ||
        heldBack;
    final tobyTarget = _playTobyTarget(ref, state, review, tabId: tabId);
    final toby = WhatTobyThinks(
      target: tobyTarget,
      controller: tobyPanel,
      compactPredictions: true,
      onPlayUci: playUci,
    );

    final notation = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: NotationLadderView(
        game: review.game,
        activePointer: review.pointer,
        onJump:
            (pointer) =>
                analysis != null
                    ? onAnalysisChanged(analysis.jumpTo(pointer))
                    : goToPly(_playPlyForPointer(pointer)),
        onDeleteVariation:
            analysis == null
                ? null
                : (head) => onAnalysisChanged(analysis.deleteLine(head)),
        useFigurine: notationUseFigurine,
        pieceAssets: notationPieceAssets,
        lichessAnnotations: playMoveMarkAnnotations(
          classes,
          shown: modules.moveMarks || state.isGameOver,
        ),
      ),
    );

    final analysisPanel = KeyedSubtree(
      key: analysisPanelKey,
      child:
      // The engine pane reads the Board's analysis choices; here they
      // are the player's help modules, so its own switches change
      // those and never the Board's settings.
      ProviderScope(
        overrides: [
          boardAnalysisPreferencesProvider.overrideWith(
            () => PlayAnalysisSettings(tabId),
          ),
        ],
        child: NotationOpeningPanel(
          tabId: tabId,
          notationChild: notation,
          currentFen: position.fen,
          startingFen: game.startingFen,
          lineUcis: lineUcis,
          onPlayUciMove: playUci,
          onNotationStep: (delta) {
            if (analysis != null) {
              final next = delta < 0 ? analysis.previous() : analysis.next();
              if (next == null) return false;
              onAnalysisChanged(next, sound: delta > 0);
              return true;
            }
            final next = currentPly + delta;
            if (next < 0 || next > total) return false;
            goToPly(next);
            return true;
          },
          onNotationJumpToHead:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.jumpTo(const <int>[]))
                      : goToPly(0),
          onNotationJumpToTip:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.lineEnd())
                      : goToPly(total),
          canGoBack: analysis?.canGoBack ?? currentPly > 0,
          canGoForward: analysis?.canGoForward ?? currentPly < total,
          onFirstMove:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.jumpTo(const <int>[]))
                      : goToPly(0),
          onPreviousMove:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.previous())
                      : goToPly(currentPly - 1),
          onNextMove:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.next(), sound: true)
                      : goToPly(currentPly + 1),
          onLastMove:
              () =>
                  analysis != null
                      ? onAnalysisChanged(analysis.lineEnd())
                      : goToPly(total),
          // Moves are marked as they are played, so the whole-game report
          // waits for the finished game on its Board tab.
          showReport: false,
          secondaryActions: [
            _PlayRailSecondaryActions(
              workspace: playBoardPresentationWorkspace(tabId),
              onFlipBoard: onFlipBoard,
              onShare:
                  () => unawaited(
                    _sharePlayPosition(
                      context,
                      headers: headers,
                      review: review,
                      flipped: orientation == Side.black,
                    ),
                  ),
            ),
          ],
          trailingActions: [
            SizedBox.square(
              dimension: 40,
              child: EventInfoPopover(headers: headers),
            ),
          ],
          showExplorer: modules.explorer,
          // Stockfish and Toby share one pane, as on the watching board;
          // it also carries Toby's reading when only his arrows are on.
          showEngine: enginePaneChosen,
          onRestoreEngine:
              () => ref
                  .read(playHelpModulesProvider.notifier)
                  .update((m) => m.copyWith(engineLines: true)),
          // With none of its help chosen there is no pane at all, not even
          // its header: the column is the moves, and the rail beside the
          // board brings the engine in.
          enginePanel:
              !enginePaneChosen
                  ? null
                  : heldBack
                  ? PlayHelpCurtain(tabId: tabId)
                  : PlayHelpReveal(
                    child: EnginePanel(
                      fen: position.fen,
                      sideToMove: position.turn == Side.white ? 'w' : 'b',
                      headers: headers,
                      activePly: currentPly,
                      onJumpToPly: goToPly,
                      reportVisible: false,
                      autoAnalysisAllowed: false,
                      isForegroundTab: foreground,
                      toby: modules.tobyPredictions ? toby : null,
                      tobyHeaderLabel: TobyHeaderLabel(
                        target: tobyTarget,
                        controller: tobyPanel,
                      ),
                      tobyArrowsOnly:
                          !modules.tobyPredictions &&
                                  modules.arrows == PlayHelpArrows.toby
                              ? toby
                              : null,
                      tobyTabSelected: tobyTab,
                      unifiedAnalysis: true,
                      // Play's choices live in its Live help section.
                      showSettings: false,
                    ),
                  ),
        ),
      ),
    );

    // Once the game is over the result leads the column; the moves and the
    // analysis (engine, explorer, flip, share) stay under it for review.
    // The tool rail beside the board still brings in the engine or the
    // explorer.
    if (state.isGameOver) {
      return Padding(
        // The rail's own vertical insets: the panel keeps its width.
        padding: const EdgeInsets.symmetric(vertical: _playBoardPadding),
        child: _postGameBrief(
          context,
          ref,
          state,
          tabId,
          moves: analysisPanel,
          analysis: analysis,
        ),
      );
    }

    // The moves and whatever analysis the player switched on, as on the
    // watching board. The tools and the game's actions are in the rail
    // beside the board; only what is passing (the bot's engine starting,
    // queued premoves) shows under the moves.
    final passing = <Widget>[
      if (!state.engineReady) _BotEngineStatus(state: state, tabId: tabId),
      if (state.premoves.isNotEmpty) _PremoveQueue(state: state, tabId: tabId),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: _playBoardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: analysisPanel),
          for (final item in passing)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, _playBoardPadding, 0),
              child: item,
            ),
        ],
      ),
    );
  }
}

/// The reader's rating on this game's ladder (their headline rating for an
/// unrated custom clock), as their player row shows it.
int _playHumanRating(PlaySessionState state, PlayUserProfile? profile) {
  final ratedTc = toRatedTimeControl(state.config.category);
  return ratedTc != null
      ? (profile?.statsFor(ratedTc).rating ?? 1200)
      : (profile?.headlineRating ?? 1200);
}

/// The game's PGN headers for the rail's info popover and Toby: the
/// notation game's tags plus both players' ratings.
Map<String, String> _playRailHeaders(
  PlaySessionState state,
  ChessGame game, {
  required int humanRating,
}) {
  final whiteIsHuman = state.humanSide == Side.white;
  return <String, String>{
    for (final entry in game.metadata.entries)
      if (entry.value is String || entry.value is num)
        entry.key: '${entry.value}',
    'WhiteElo': '${whiteIsHuman ? humanRating : state.botIdentity.elo}',
    'BlackElo': '${whiteIsHuman ? state.botIdentity.elo : humanRating}',
  };
}

/// Shares the position on the board as an image or GIF of the game so far,
/// through the watching board's share dialog.
Future<void> _sharePlayPosition(
  BuildContext context, {
  required Map<String, String> headers,
  required _PlayReviewSnapshot review,
  required bool flipped,
}) {
  return showBoardShareDialog(
    context,
    chessGame: review.game,
    headers: headers,
    position: review.position,
    lastMove: review.lastMove,
    pointer: review.pointer,
    flipped: flipped,
  );
}

/// The 3D presentation workspace of a play tab's board.
@visibleForTesting
String playBoardPresentationWorkspace(String tabId) => 'play:$tabId';

/// Flip, the board view (2D / 3D) and Share, as on the watching board's rail.
class _PlayRailSecondaryActions extends StatelessWidget {
  const _PlayRailSecondaryActions({
    required this.workspace,
    required this.onFlipBoard,
    required this.onShare,
  });

  final String workspace;
  final VoidCallback onFlipBoard;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => FTheme(
    data: context.chessColors.forui,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PlayRailIconAction(
          tooltip: 'Flip board',
          icon: Icons.flip_camera_android_rounded,
          onPress: onFlipBoard,
        ),
        const SizedBox(width: 4),
        DesktopBoardViewSelector(
          key: const ValueKey('play-board-view-selector'),
          workspace: workspace,
          toolbar: true,
        ),
        const SizedBox(width: 4),
        _PlayRailIconAction(
          tooltip: 'Share position',
          icon: Icons.share_rounded,
          onPress: onShare,
        ),
      ],
    ),
  );
}

class _PlayRailIconAction extends StatelessWidget {
  const _PlayRailIconAction({
    required this.tooltip,
    required this.icon,
    required this.onPress,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => DesktopTooltip(
    message: tooltip,
    child: SizedBox.square(
      dimension: 40,
      child: FButton.icon(
        style: FButtonStyle.ghost(
          (style) => style.copyWith(
            contentStyle:
                (content) => content.copyWith(padding: EdgeInsets.zero),
          ),
        ),
        onPress: onPress,
        child: Icon(icon, size: 21, color: context.chessColors.secondary),
      ),
    ),
  );
}

/// The bot's engine while it is not ready to play: starting, or failed.
class _BotEngineStatus extends ConsumerWidget {
  const _BotEngineStatus({required this.state, required this.tabId});

  final PlaySessionState state;
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A failed engine never moves, so a spinner here would claim it is still
    // on its way. Say what happened and offer the way back.
    if (state.engineFailed) {
      return Row(
        children: [
          Icon(Icons.error_outline, size: 14, color: context.chessColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              state.engineStatus,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          DesktopToolbarPillButton(
            label: 'Try again',
            icon: Icons.refresh,
            onPress:
                () => unawaited(
                  ref
                      .read(playSessionProviderFor(tabId).notifier)
                      .retryEngine(),
                ),
          ),
        ],
      );
    }
    return Row(
      children: [
        SizedBox(
          width: 12,
          height: 12,
          child: DesktopSpinner(
            strokeWidth: 1.5,
            color: context.chessColors.accent,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            state.engineStatus,
            style: TextStyle(color: context.chessColors.hint, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// Non-clock structural view of [PlaySessionState]. Clock ticks (up to 10 Hz
/// in time trouble) only mutate [whiteMillis], [blackMillis], and
/// [lastClockTick], so watching this selector keeps the board, notation
/// ladder, and analysis rail completely idle between moves.
final class _PlayBoardSnapshot {
  const _PlayBoardSnapshot(this.state);

  final PlaySessionState state;

  @override
  bool operator ==(Object other) =>
      other is _PlayBoardSnapshot &&
      identical(state.history, other.state.history) &&
      identical(state.clockAfterMoveMillis, other.state.clockAfterMoveMillis) &&
      identical(state.premoves, other.state.premoves) &&
      state.position == other.state.position &&
      state.startingFen == other.state.startingFen &&
      state.humanSide == other.state.humanSide &&
      state.botIdentity == other.state.botIdentity &&
      state.config == other.state.config &&
      state.activeClock == other.state.activeClock &&
      state.engineThinking == other.state.engineThinking &&
      state.engineReady == other.state.engineReady &&
      state.engineStatus == other.state.engineStatus &&
      state.engineFailed == other.state.engineFailed &&
      state.endReason == other.state.endReason &&
      state.outcome == other.state.outcome &&
      state.lastMove == other.state.lastMove;

  @override
  int get hashCode => Object.hash(
    identityHashCode(state.history),
    state.activeClock,
    state.engineThinking,
    state.endReason,
    state.lastMove,
  );
}

final RegExp _playPvWhitespace = RegExp(r'\s');

String _pvFirstMovesKey(List<BoardPv> pvs, int maxArrows) {
  final count = math.min(maxArrows, pvs.length);
  if (count <= 0) return '';
  final buf = StringBuffer();
  for (var i = 0; i < count; i++) {
    if (i > 0) buf.write('\u0000');
    final trimmed = pvs[i].moves.trim();
    if (trimmed.isEmpty) continue;
    final sep = trimmed.indexOf(_playPvWhitespace);
    buf.write(sep < 0 ? trimmed : trimmed.substring(0, sep));
  }
  return buf.toString();
}

List<BoardPv> _pvsFromFirstMovesKey(String key) => <BoardPv>[
  for (final move in key.split('\u0000'))
    BoardPv(evaluation: 0, mate: null, moves: move),
];

// Key replays on the move list identity + immutable game metadata rather than
// the PlaySessionState instance. Clock ticks create a new PlaySessionState
// every 100 ms–1 s while preserving the exact `history` and
// `clockAfterMoveMillis` list references, so keying on list identity keeps
// replays warm across clock ticks (and window resizes) without ever re-running
// dartchess move validation and SAN generation.
const int _kPlayReplayCacheCapacity = 16;

typedef _PlayNotationCacheKey =
    ({
      List<String> history,
      List<int?> clockAfterMoveMillis,
      String startingFen,
      Side humanSide,
      String engineName,
      String botName,
      String timeControl,
    });

typedef _PlayReviewCacheKey =
    ({List<String> history, String startingFen, int? reviewPly});

final LinkedHashMap<_PlayNotationCacheKey, ChessGame> _playNotationGameCache =
    LinkedHashMap<_PlayNotationCacheKey, ChessGame>();
final LinkedHashMap<_PlayReviewCacheKey, _PlayReviewSnapshot>
_playReviewSnapshotCache =
    LinkedHashMap<_PlayReviewCacheKey, _PlayReviewSnapshot>();

ChessGame _playNotationGame(PlaySessionState state) {
  final key = (
    history: state.history,
    clockAfterMoveMillis: state.clockAfterMoveMillis,
    startingFen: state.startingFen,
    humanSide: state.humanSide,
    engineName: state.config.engine.displayName,
    botName: state.botIdentity.displayName,
    timeControl: state.config.timeControlShorthand,
  );
  final cached = _playNotationGameCache.remove(key);
  if (cached != null) {
    _playNotationGameCache[key] = cached;
    return cached;
  }
  final built = _buildPlayNotationGame(state);
  _playNotationGameCache[key] = built;
  while (_playNotationGameCache.length > _kPlayReplayCacheCapacity) {
    _playNotationGameCache.remove(_playNotationGameCache.keys.first);
  }
  return built;
}

ChessGame _buildPlayNotationGame(PlaySessionState state) {
  final startingPosition = _playStartingPosition(state.startingFen);
  var position = startingPosition;
  final mainline = <ChessMove>[];

  for (var i = 0; i < state.history.length; i++) {
    final move = Move.parse(state.history[i]);
    if (move == null || !position.isLegal(move)) break;
    final san = position.makeSan(move).$2;
    final next = position.playUnchecked(move);
    // The mover's remaining clock becomes the move's `[%clk]` tag, so the
    // finished-game Board tab shows clocks in its player headers exactly
    // like a watched broadcast game. Seeded prefix moves carry null.
    final clockMillis =
        i < state.clockAfterMoveMillis.length
            ? state.clockAfterMoveMillis[i]
            : null;
    mainline.add(
      ChessMove(
        num: position.fullmoves,
        fen: next.fen,
        san: san,
        uci: move.uci,
        turn: position.turn == Side.black ? ChessColor.black : ChessColor.white,
        clockTime:
            clockMillis == null ? null : formatPgnClockFromMillis(clockMillis),
      ),
    );
    position = next;
  }

  return ChessGame(
    gameId: 'play-active',
    startingFen: startingPosition.fen,
    metadata: <String, dynamic>{
      'Event': 'Play vs ${state.config.engine.displayName}',
      'White':
          state.humanSide == Side.white ? 'You' : state.botIdentity.displayName,
      'Black':
          state.humanSide == Side.black ? 'You' : state.botIdentity.displayName,
      'Result': '*',
      'TimeControl': state.config.timeControlShorthand,
      ChessGame.metadataIsLiveKey: true,
    },
    mainline: List<ChessMove>.unmodifiable(mainline),
  );
}

Position _playStartingPosition(String fen) {
  try {
    return Chess.fromSetup(Setup.parseFen(fen), ignoreImpossibleCheck: true);
  } catch (_) {
    return Chess.initial;
  }
}

int _clampPly(int ply, int totalPlies) {
  if (ply < 0) return 0;
  if (ply > totalPlies) return totalPlies;
  return ply;
}

int? _effectiveReviewPly(int? reviewPly, int totalPlies) {
  if (reviewPly == null) return null;
  final clamped = _clampPly(reviewPly, totalPlies);
  return clamped >= totalPlies ? null : clamped;
}

ChessMovePointer _playNotationPointerForPly(ChessGame game, int ply) {
  final clamped = _clampPly(ply, game.mainline.length);
  if (clamped <= 0) return const <int>[];
  return <int>[clamped - 1];
}

ChessMovePointer _playNotationActivePointer(ChessGame game) =>
    _playNotationPointerForPly(game, game.mainline.length);

int _playPlyForPointer(ChessMovePointer pointer) {
  if (pointer.isEmpty) return 0;
  return pointer.first + 1;
}

String _playMoveLabel(ChessGame game, int ply) {
  final total = game.mainline.length;
  final clamped = _clampPly(ply, total);
  if (clamped <= 0) return 'Start · 0 / $total';
  final move = game.mainline[clamped - 1];
  final marker =
      clamped.isOdd ? '${(clamped + 1) ~/ 2}. ' : '${clamped ~/ 2}... ';
  return '$marker${move.san} · $clamped / $total';
}

/// The move-nav label for the finished game's analysis: the game's count on
/// its own moves, and the line's move while the board is in a line.
@visibleForTesting
String playAnalysisMoveLabel(PlayAnalysisCursor analysis) {
  final gamePly = analysis.gamePly;
  if (gamePly != null) return _playMoveLabel(analysis.game, gamePly);
  final move = analysis.move;
  if (move == null) return _playMoveLabel(analysis.game, 0);
  final marker =
      move.turn == ChessColor.white ? '${move.num}. ' : '${move.num}... ';
  return '$marker${move.san} · line';
}

class _PlayReviewSnapshot {
  const _PlayReviewSnapshot({
    required this.position,
    required this.lastMove,
    required this.ply,
    required this.isLiveTip,
    required this.moveUcis,
    required this.game,
    required this.pointer,
    this.gamePly,
  });

  final Position position;
  final NormalMove? lastMove;

  /// Moves from the start to the board.
  final int ply;
  final bool isLiveTip;

  /// The moves from the start to the board, through a line when the board
  /// is in one.
  final List<String> moveUcis;

  /// The move list the board belongs to, and the board's place in it.
  final ChessGame game;
  final ChessMovePointer pointer;

  /// The game's ply on the board; null while the board is in a line.
  final int? gamePly;
}

/// What the board shows: the finished game's analysis when there is one,
/// else the game at [reviewPly].
_PlayReviewSnapshot _playShownSnapshot(
  PlaySessionState state,
  int? reviewPly,
  PlayAnalysisCursor? analysis,
) {
  if (analysis == null) return _playReviewSnapshot(state, reviewPly);
  return _playAnalysisSnapshotCache[analysis] ??= () {
    final moveUcis = analysis.moveUcis;
    return _PlayReviewSnapshot(
      position: analysis.position,
      lastMove: analysis.lastMove,
      ply: moveUcis.length,
      isLiveTip: analysis.gamePly == state.history.length,
      moveUcis: moveUcis,
      game: analysis.game,
      pointer: analysis.pointer,
      gamePly: analysis.gamePly,
    );
  }();
}

final Expando<_PlayReviewSnapshot> _playAnalysisSnapshotCache =
    Expando<_PlayReviewSnapshot>('playAnalysisSnapshot');

_PlayReviewSnapshot _playReviewSnapshot(
  PlaySessionState state,
  int? reviewPly,
) {
  final key = (
    history: state.history,
    startingFen: state.startingFen,
    reviewPly: reviewPly,
  );
  final cached = _playReviewSnapshotCache.remove(key);
  if (cached != null) {
    _playReviewSnapshotCache[key] = cached;
    return cached;
  }
  final snapshot = _buildPlayReviewSnapshot(state, reviewPly);
  _playReviewSnapshotCache[key] = snapshot;
  while (_playReviewSnapshotCache.length > _kPlayReplayCacheCapacity) {
    _playReviewSnapshotCache.remove(_playReviewSnapshotCache.keys.first);
  }
  return snapshot;
}

_PlayReviewSnapshot _buildPlayReviewSnapshot(
  PlaySessionState state,
  int? reviewPly,
) {
  final totalPlies = state.history.length;
  final targetPly =
      reviewPly == null ? totalPlies : _clampPly(reviewPly, totalPlies);
  final game = _playNotationGame(state);
  if (targetPly >= totalPlies) {
    return _PlayReviewSnapshot(
      position: state.position,
      lastMove: state.lastMove,
      ply: totalPlies,
      isLiveTip: true,
      moveUcis: List<String>.unmodifiable(state.history),
      game: game,
      pointer: _playNotationPointerForPly(game, totalPlies),
      gamePly: totalPlies,
    );
  }

  var position = _playStartingPosition(state.startingFen);
  NormalMove? lastMove;
  var replayed = 0;
  for (final uci in state.history.take(targetPly)) {
    final move = Move.parse(uci);
    if (move == null || !position.isLegal(move)) break;
    position = position.playUnchecked(move);
    lastMove = move is NormalMove ? move : null;
    replayed += 1;
  }

  return _PlayReviewSnapshot(
    position: position,
    lastMove: lastMove,
    ply: replayed,
    isLiveTip: false,
    moveUcis: List<String>.unmodifiable(state.history.take(replayed)),
    game: game,
    pointer: _playNotationPointerForPly(game, replayed),
    gamePly: replayed,
  );
}

@visibleForTesting
ChessGame debugPlayNotationGame(PlaySessionState state) =>
    _playNotationGame(state);

@visibleForTesting
ChessMovePointer debugPlayNotationActivePointer(ChessGame game) =>
    _playNotationActivePointer(game);

@visibleForTesting
ChessMovePointer debugPlayNotationPointerForPly(ChessGame game, int ply) =>
    _playNotationPointerForPly(game, ply);

@visibleForTesting
String debugPlayReviewFen(PlaySessionState state, int? reviewPly) =>
    _playReviewSnapshot(state, reviewPly).position.fen;

class _PremoveQueue extends ConsumerWidget {
  const _PremoveQueue({required this.state, required this.tabId});

  final PlaySessionState state;
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.chessColors.accent.withValues(alpha: 0.10),
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: 0.45),
        ),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        children: [
          Icon(
            Icons.flash_on_outlined,
            size: 14,
            color: context.chessColors.accent,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Premoves: ${state.premoves.join(', ')}',
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
          FTheme(
            data: context.chessColors.forui,
            child: FButton.icon(
              style: _premoveClearButtonStyle(context),
              onPress:
                  () =>
                      ref
                          .read(playSessionProviderFor(tabId).notifier)
                          .clearPremoves(),
              child: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _premoveClearButtonStyle(
  BuildContext context,
) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color: context.chessColors.accent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
        ),
        WidgetState.any: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
      }),
      iconContentStyle:
          (content) => content.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            iconStyle: FWidgetStateMap({
              WidgetState.any: IconThemeData(
                color: context.chessColors.accent,
                size: 14,
              ),
            }),
          ),
    ),
  );
}

/// Resign and Abort, at the foot of the tool rail while the game is played.
/// Each asks first.
List<Widget> _playGameRailActions(
  BuildContext context,
  WidgetRef ref,
  String tabId, {
  bool compact = false,
}) => [
  PlayRailButton(
    icon: Icons.flag_outlined,
    label: compact ? 'Resign' : null,
    tone: PlayRailTone.danger,
    tooltip: 'Resign',
    onPress:
        () => _confirmPlayAction(
          context,
          title: 'Resign game?',
          body: 'Your bot will be awarded the win. The game ends immediately.',
          onConfirm:
              () => ref.read(playSessionProviderFor(tabId).notifier).resign(),
        ),
  ),
  PlayRailButton(
    icon: Icons.close_rounded,
    label: compact ? 'Abort' : null,
    tooltip: 'Abort',
    onPress:
        () => _confirmPlayAction(
          context,
          title: 'Abort game?',
          body: 'Cancel this game with no result. The clocks are discarded.',
          onConfirm:
              () => _leavePlaySession(ref, tabId, resetTournamentGame: true),
        ),
  ),
];

Future<void> _confirmPlayAction(
  BuildContext context, {
  required String title,
  required String body,
  required VoidCallback onConfirm,
}) async {
  final ok = await showDesktopFDialog<bool>(
    context: context,
    builder:
        (ctx, _, animation) => FDialog(
          animation: animation,
          direction: Axis.horizontal,
          title: Text(title),
          body: Text(body),
          actions: [
            FButton(
              style: playSecondaryActionButtonStyle(context),
              prefix: const Icon(Icons.close_rounded),
              onPress: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FButton(
              style: playDangerActionButtonStyle(context),
              prefix: const Icon(Icons.warning_amber_rounded),
              onPress: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm'),
            ),
          ],
        ),
  );
  if (ok == true) onConfirm();
}

/// The brief beside the board once the game is over, with its ways on: the
/// same game again with colours swapped, back to the setup, the game and
/// its lines on an analysis board of their own, or the full report on the
/// Board.
Widget _postGameBrief(
  BuildContext context,
  WidgetRef ref,
  PlaySessionState state,
  String tabId, {
  Widget? moves,
  String? movesLabel,
  PlayAnalysisCursor? analysis,
}) {
  final profile = ref.watch(playUserProfileProvider).valueOrNull;
  final finished = ref.watch(playFinishedRatingProvider(tabId));
  return PlayPostGameBrief(
    state: state,
    tabId: tabId,
    humanRating: finished?.before ?? _playHumanRating(state, profile),
    fill: true,
    moves: moves,
    movesLabel: movesLabel,
    onPlayAgain: () => _leavePlaySession(ref, tabId),
    onRematch: () => _rematch(ref, state, tabId),
    onOpenAnalysisBoard:
        () => _openPlayAnalysisBoard(
          ProviderScope.containerOf(context, listen: false),
          state,
          ref.read(playSessionArgsByTabIdProvider)[tabId],
          analysis,
        ),
    onOpenReport:
        () => _openFinishedPlayGameBoard(
          ProviderScope.containerOf(context, listen: false),
          state,
          tabId,
          ref.read(playSessionArgsByTabIdProvider)[tabId],
        ),
  );
}

/// The same bot, clock and start again, with the colours swapped.
void _rematch(WidgetRef ref, PlaySessionState state, String tabId) {
  final args = ref.read(playSessionArgsByTabIdProvider)[tabId];
  if (args == null || !admitDesktopPlay(ref)) return;
  WebEvent.rematch.track(WebPlacement.play);
  WebEvent.gameStart.track(WebPlacement.play);
  final next = PlaySessionArgs(
    config: args.config.copyWith(
      color:
          state.humanSide == Side.white
              ? PlayColorChoice.black
              : PlayColorChoice.white,
    ),
    engineBinaryPath: args.engineBinaryPath,
    botIdentity: args.botIdentity,
  );
  _leavePlaySession(ref, tabId);
  ref
      .read(playSessionArgsByTabIdProvider.notifier)
      .update((m) => <String, PlaySessionArgs>{...m, tabId: next});
}

void _leavePlaySession(
  WidgetRef ref,
  String tabId, {
  bool resetTournamentGame = false,
}) {
  final args = ref.read(playSessionArgsByTabIdProvider)[tabId];
  final tournamentContext = args?.tournamentContext;
  if (resetTournamentGame && tournamentContext != null) {
    ref
        .read(tournamentServerProvider.notifier)
        .resetHumanGame(tournamentContext.gameId);
  }

  ref.read(playFinishedRatingProvider(tabId).notifier).state = null;
  ref.read(playFinishedRewardsProvider(tabId).notifier).state = null;
  ref.read(playSessionArgsByTabIdProvider.notifier).update((m) {
    if (!m.containsKey(tabId)) return m;
    return <String, PlaySessionArgs>{...m}..remove(tabId);
  });
  ref.invalidate(playSessionProviderFor(tabId));
  // The tab's game is gone: drop its ink so the next game's identical
  // positions (the starting position above all) start clean.
  ref.read(boardAnnotationsProvider(tabId).notifier).clear();
  ref.read(playSetupProvider.notifier).clearStartingSeed();
}

// Re-exports so the Play pane doesn't have to import chessground/dartchess
// directly. Keep the chain short — only what the pane wires up.
typedef ChessgroundValidMoves = cg.ValidMoves;
typedef ChessgroundPlayerSide = cg.PlayerSide;
typedef ChessgroundShape = cg.Shape;
typedef IsetShape = ISet<cg.Shape>;
