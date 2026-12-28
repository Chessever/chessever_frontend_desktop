import 'package:chessever/desktop/auth/web_account.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:chessground/chessground.dart' show PieceAssets;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/services/local_chess_database_repository.dart';
import 'package:chessever/desktop/services/player_opening_tree_builder.dart';
import 'package:chessever/desktop/services/player_opening_tree_filter_adapter.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/gamebase/models/move_aggregate.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever/screens/gamebase/providers/explorer_games_prefetch.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/figurine_notation.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/auth/desktop_access_policy.dart';
import 'package:chessever/desktop/auth/desktop_paywall_copy.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_paywall_dialog.dart';

/// Desktop-native opening explorer.
///
/// Reads the same `gamebaseExplorerProvider` mobile uses, but renders a
/// dense desktop-first table with forui-flavoured chrome instead of
/// embedding the mobile `MoveStatisticsPanel` (which scales itself with
/// `responsive_helper.dart` and felt like the tablet-mode of the phone
/// app showing through).
///
/// Layout adapts to the host column. Two render modes:
///   * **Wide** (≥ 460px) — MOVE · WDL bar · SCORE · GAMES + open · LAST
///   * **Narrow** — MOVE · WDL bar · GAMES + open · LAST   (SCORE dropped)
///
/// The narrow mode is what kicks in inside the BoardPane right rail; the
/// wide mode is the dedicated OpeningExplorerPane centre column.
final _localOpeningTreeMoveAggregatesProvider = FutureProvider.autoDispose
    .family<List<MoveAggregate>, _LocalOpeningTreeMoveQuery>((ref, query) {
      return ref
          .read(localChessDatabaseRepositoryProvider)
          .localMoveAggregatesForFen(
            databasePath: query.databasePath,
            fen: query.fen,
            moves: query.moves,
            filters: query.filters,
          );
    });

@immutable
class _LocalOpeningTreeMoveQuery {
  const _LocalOpeningTreeMoveQuery({
    required this.databasePath,
    required this.fen,
    required this.moves,
    required this.filters,
  });

  final String databasePath;
  final String fen;
  final List<String> moves;
  final PlayerOpeningTreeFilterCriteria filters;

  @override
  bool operator ==(Object other) {
    return other is _LocalOpeningTreeMoveQuery &&
        other.databasePath == databasePath &&
        other.fen == fen &&
        listEquals(other.moves, moves) &&
        other.filters.playerId == filters.playerId &&
        listEquals(other.filters.playerIds, filters.playerIds) &&
        listEquals(other.filters.playerFideIds, filters.playerFideIds) &&
        listEquals(other.filters.playerNames, filters.playerNames) &&
        listEquals(other.filters.opponentIds, filters.opponentIds) &&
        listEquals(other.filters.opponentFideIds, filters.opponentFideIds) &&
        listEquals(other.filters.opponentNames, filters.opponentNames) &&
        other.filters.timeControl == filters.timeControl &&
        other.filters.minRating == filters.minRating &&
        other.filters.maxRating == filters.maxRating &&
        other.filters.color == filters.color &&
        other.filters.result == filters.result &&
        other.filters.isOnline == filters.isOnline &&
        other.filters.yearFrom == filters.yearFrom &&
        other.filters.yearTo == filters.yearTo;
  }

  @override
  int get hashCode => Object.hash(
    databasePath,
    fen,
    Object.hashAll(moves),
    filters.playerId,
    Object.hashAll(filters.playerIds),
    Object.hashAll(filters.playerFideIds),
    Object.hashAll(filters.playerNames),
    Object.hashAll(filters.opponentIds),
    Object.hashAll(filters.opponentFideIds),
    Object.hashAll(filters.opponentNames),
    filters.timeControl,
    filters.minRating,
    filters.maxRating,
    filters.color,
    filters.result,
    filters.isOnline,
    filters.yearFrom,
    filters.yearTo,
  );
}

class DesktopOpeningExplorer extends ConsumerWidget {
  // The Board split sizes its default viewport using the same extents as the
  // scrollable move table (one-pixel separators and two-pixel end padding).
  static const double compactHeaderHeight = 24;
  static const double compactRowHeight = 27;
  static const double compactRowStride = compactRowHeight + 1;

  static double compactHeightForRows(int count) =>
      compactHeaderHeight + 3 + compactRowStride * count;

  const DesktopOpeningExplorer({
    super.key,
    required this.onMove,
    this.onShowGames,
    this.shrinkWrap = false,
    this.bottomSlot,
    this.focusedMoveIndex,
    this.onFocusMoveIndex,
    this.moveCountCallback,
    this.sortedAggregatesCallback,
    this.compactColumns = false,
    this.showHeader = true,
    this.enableRowHover = true,
    this.usePlayerOpeningTree = false,
    this.localOpeningTreeIndex,
    this.warmPositionGames = false,
    this.warmPinnedGames = false,
  });

  /// Invoked when the user clicks a move row. UCI form (e.g. `e2e4`).
  final void Function(String uci) onMove;

  /// Invoked when the user clicks the per-row "open games" icon — caller
  /// is expected to flip the surrounding pane to its Games view with this
  /// UCI applied as a pinned next-move filter. When null, the icon is
  /// hidden (used by the BoardPane right rail, which only advances moves).
  final void Function(String uci)? onShowGames;

  /// When `true`, the move table renders in `shrinkWrap` mode and gives up
  /// its own scrolling — used by the combined moves+games explorer view
  /// so a single outer scrollbar covers both lists Lichess-style.
  final bool shrinkWrap;

  /// Optional widget rendered after the move rows. The combined explorer
  /// uses this to pin the games table directly beneath the moves so one
  /// scroll covers both lists.
  final Widget? bottomSlot;

  /// Highlighted row index for keyboard navigation. Null means no row is
  /// focused — the caller drives keyboard selection by passing a value in.
  final int? focusedMoveIndex;

  /// Called when the user clicks/hovers a move row so the caller can sync
  /// its keyboard-nav cursor. The callback receives the row index.
  final void Function(int index)? onFocusMoveIndex;

  /// Reports the move-row count after each rebuild. Lets the host extend
  /// its keyboard-nav cursor range without re-watching the provider.
  final void Function(int count)? moveCountCallback;

  /// Reports the post-sort aggregate list after each rebuild. Host stores
  /// it so keyboard Enter resolves to the same row index the user sees
  /// (sort order is owned here, but Enter handling lives in the host).
  final void Function(List<MoveAggregate> aggs)? sortedAggregatesCallback;

  /// Use the right-rail schema: Move, result bar, Games, Last played.
  /// Percentages stay inside the W/D/L bar so the panel does not spend
  /// separate columns on result text.
  final bool compactColumns;

  /// Whether to render the title/count strip above the column headers.
  /// The in-game split Explorer hides this so the moves table aligns with
  /// the adjacent games table header.
  final bool showHeader;

  /// When false, pointer hover over move rows is passive: no hover row
  /// background and no focus/selection change. Click and keyboard selection
  /// remain active.
  final bool enableRowHover;

  /// True only for player-profile Build Tree scopes. Normal explorer sessions
  /// with a player filter still use backend aggregate queries directly.
  final bool usePlayerOpeningTree;

  /// Local PGN database tree for board tabs opened from an imported database.
  /// When present, moves are read from the local persisted tree instead of the
  /// backend aggregate endpoint.
  final PlayerOpeningTreeIndex? localOpeningTreeIndex;

  /// The host lists the global database's games for the board position next
  /// to these moves (a `DesktopPositionGamesTable` fed the explorer's
  /// position, line and filters). Clicking a row plays its move, so the
  /// games of the position each visible row leads to are warmed: the top
  /// rows once the reader stops on a position
  /// ([kExplorerGamesRowWarmDwell]), any row the pointer rests on
  /// ([kExplorerGamesHoverWarmDelay], a bounded few at a time), and a row
  /// pressed at once. Off for exact-position (custom FEN) searches, whose
  /// games are not keyed by the move line, and while the board replays its
  /// line on a timer.
  final bool warmPositionGames;

  /// The host pins its games table to a move when that row's list icon is
  /// clicked ([onShowGames]), so the pinned page is warmed as the pointer
  /// rests on the icon or presses it.
  final bool warmPinnedGames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(gamebaseExplorerProvider);
    final localIndex = localOpeningTreeIndex;
    final localPlayerId =
        localIndex == null &&
                usePlayerOpeningTree &&
                state.filters.requestPlayerId?.trim().isNotEmpty == true
            ? state.filters.requestPlayerId!.trim()
            : null;
    // Signed-out browser visitors read the same free statistics as everyone
    // (the gamebase proxy answers the anon key); the depth and scope rules in
    // `desktopExplorerFetchAllowed` gate what is Premium. Signing in re-reads
    // the position so an account's own entitlement applies at once.
    ref.listen(webVisitorProvider, (_, visitor) {
      if (!visitor && localIndex == null && localPlayerId == null) {
        unawaited(ref.read(gamebaseExplorerProvider.notifier).refresh());
      }
    });
    if (localPlayerId != null && localPlayerId.isNotEmpty) {
      _logPlayerTree(
        'moves panel scoped player=$localPlayerId '
        'filtersPlayerIds=${state.filters.playerIds}',
      );
      ref.listen<PlayerOpeningTreeState>(
        playerOpeningTreeProvider(localPlayerId),
        (previous, next) {
          if (previous?.index == next.index &&
              previous?.progress.status == next.progress.status) {
            return;
          }
          _logPlayerTree(
            'provider update player=$localPlayerId '
            'status=${next.progress.status.name} treeId=${next.treeId} '
            'positions=${next.index.positionCount}',
          );
          Future.microtask(() {
            ref
                .read(gamebaseExplorerProvider.notifier)
                .syncLocalPlayerTree(localPlayerId);
          });
        },
      );
      Future.microtask(() {
        _logPlayerTree(
          'scheduled moves panel tree start player=$localPlayerId',
        );
        ref
            .read(gamebaseExplorerProvider.notifier)
            .enableLocalPlayerTree(localPlayerId);
        ref.read(playerOpeningTreeProvider(localPlayerId).notifier).start();
      });
    } else {
      Future.microtask(() {
        if (usePlayerOpeningTree && localIndex == null) {
          _logPlayerTree(
            'moves panel Build Tree enabled but no single player filter; '
            'filtersPlayerIds=${state.filters.playerIds}',
          );
        }
        if (localIndex == null) {
          ref.read(gamebaseExplorerProvider.notifier).disableLocalPlayerTree();
        }
      });
    }
    final localCriteria = _localTreeCriteriaForFilters(state.filters);
    final localDatabasePath = localIndex?.playerId?.trim() ?? '';
    final localFen = state.currentFen.trim();
    final localSqlMoves =
        localIndex == null || localDatabasePath.isEmpty || localFen.isEmpty
            ? null
            : ref.watch(
              _localOpeningTreeMoveAggregatesProvider(
                _LocalOpeningTreeMoveQuery(
                  databasePath: localDatabasePath,
                  fen: localFen,
                  moves: state.exploredMoves,
                  filters: localCriteria,
                ),
              ),
            );
    final queriedLocalMoves = localSqlMoves?.maybeWhen(
      data: (moves) => moves,
      orElse: () => null,
    );
    // The in-memory index only stands in until the database answers. With a
    // full index and a player scope it walks every game at this position, so
    // skip it on the many rebuilds after the query has returned.
    final localFallbackMoves =
        localIndex == null || queriedLocalMoves != null
            ? const <MoveAggregate>[]
            : localIndex.movesForFen(state.currentFen, filters: localCriteria);
    final effectiveState =
        localIndex == null
            ? state
            : state.copyWith(
              moveAggregates: queriedLocalMoves ?? localFallbackMoves,
              isLoading:
                  localFallbackMoves.isEmpty &&
                  (localSqlMoves?.isLoading ?? false),
              error:
                  localFallbackMoves.isEmpty && localSqlMoves?.hasError == true
                      ? 'Could not load local database moves.'
                      : null,
            );
    return FTheme(
      data: context.chessColors.forui,
      child: ColoredBox(
        color: context.chessColors.panel,
        child: _ExplorerBody(
          state: effectiveState,
          reachedTreeBoundary:
              localIndex != null &&
              localIndex.maxPly > 0 &&
              effectiveState.exploredMoves.length >= localIndex.maxPly,
          onMove: onMove,
          onShowGames: onShowGames,
          shrinkWrap: shrinkWrap,
          bottomSlot: bottomSlot,
          focusedMoveIndex: focusedMoveIndex,
          onFocusMoveIndex: onFocusMoveIndex,
          moveCountCallback: moveCountCallback,
          sortedAggregatesCallback: sortedAggregatesCallback,
          compactColumns: compactColumns,
          showHeader: showHeader,
          enableRowHover: enableRowHover,
          // Local trees and downloaded player trees never ask the server for
          // games, so there is nothing to warm.
          warmPositionGames:
              warmPositionGames && localIndex == null && localPlayerId == null,
          warmPinnedGames:
              warmPinnedGames &&
              onShowGames != null &&
              localIndex == null &&
              localPlayerId == null,
        ),
      ),
    );
  }

  void _logPlayerTree(String message) {
    if (kDebugMode) debugPrint('[PlayerOpeningTree][MovesPanel] $message');
  }
}

PlayerOpeningTreeFilterCriteria _localTreeCriteriaForFilters(
  GamebaseFilters filters,
) {
  return playerOpeningTreeCriteriaFromFilters(filters);
}

class _ExplorerBody extends ConsumerStatefulWidget {
  const _ExplorerBody({
    required this.state,
    required this.reachedTreeBoundary,
    required this.onMove,
    required this.onShowGames,
    required this.shrinkWrap,
    required this.bottomSlot,
    required this.focusedMoveIndex,
    required this.onFocusMoveIndex,
    required this.moveCountCallback,
    required this.sortedAggregatesCallback,
    required this.compactColumns,
    required this.showHeader,
    required this.enableRowHover,
    required this.warmPositionGames,
    required this.warmPinnedGames,
  });

  final GamebaseExplorerState state;
  final bool reachedTreeBoundary;
  final void Function(String uci) onMove;
  final void Function(String uci)? onShowGames;
  final bool shrinkWrap;
  final Widget? bottomSlot;
  final int? focusedMoveIndex;
  final void Function(int index)? onFocusMoveIndex;
  final void Function(int count)? moveCountCallback;
  final void Function(List<MoveAggregate> aggs)? sortedAggregatesCallback;
  final bool compactColumns;
  final bool showHeader;
  final bool enableRowHover;
  final bool warmPositionGames;
  final bool warmPinnedGames;

  @override
  ConsumerState<_ExplorerBody> createState() => _ExplorerBodyState();
}

class _ExplorerBodyState extends ConsumerState<_ExplorerBody> {
  final ScrollController _scrollController = DesktopScrollController();
  final Map<int, GlobalKey> _moveKeys = <int, GlobalKey>{};
  int? _suppressRevealForFocusedMoveIndex;
  String? _lastFenKey;
  _MoveSort? _sort;

  void _cycleSort(_MoveSortField field) {
    setState(() {
      final current = _sort;
      if (current == null || current.field != field) {
        _sort = _MoveSort(field: field, ascending: true);
      } else if (current.ascending) {
        _sort = _MoveSort(field: field, ascending: false);
      } else {
        _sort = null;
      }
    });
  }

  // ── Games warm-up ───────────────────────────────────────────────────────
  //
  // Timers, not timestamps, so a test's fake clock sees what the app does.

  /// Position (FEN + line) the dwell below is counting for.
  String? _warmPositionKey;
  Timer? _warmDwell;

  /// The position has been on screen for [kExplorerGamesRowWarmDwell].
  bool _dwelled = false;
  Timer? _warmPass;
  int? _warmedSignature;
  List<GamebasePositionGamesQuery> _warmedQueries =
      const <GamebasePositionGamesQuery>[];

  /// The move rows in the order they are displayed, from the latest build.
  List<MoveAggregate> _displayedAggregates = const <MoveAggregate>[];

  /// The last moves shown. They stay, dimmed and out of reach, until the next
  /// position's counts are there.
  GamebaseExplorerState? _lastShown;

  /// Held from the start: `ref` is gone by the time [dispose] runs.
  late final ExplorerGamesPrefetcher _prefetcher;

  @override
  void initState() {
    super.initState();
    _prefetcher = ref.read(explorerGamesPrefetchProvider);
    _trackWarmPosition();
  }

  @override
  void dispose() {
    _warmDwell?.cancel();
    _warmPass?.cancel();
    _cancelQueuedWarm();
    _scrollController.dispose();
    super.dispose();
  }

  /// Restarts the dwell whenever the board shows a new position, and drops
  /// whatever the previous position still had waiting for a slot.
  void _trackWarmPosition() {
    final state = widget.state;
    final key = '${state.currentFen}|${state.exploredMoves.join(' ')}';
    if (key == _warmPositionKey && widget.warmPositionGames) return;
    _warmPositionKey = key;
    _warmDwell?.cancel();
    _warmDwell = null;
    _dwelled = false;
    _warmedSignature = null;
    _cancelQueuedWarm();
    if (!widget.warmPositionGames) return;
    _warmDwell = Timer(kExplorerGamesRowWarmDwell, () {
      _warmDwell = null;
      _dwelled = true;
      _warmVisibleRows();
    });
  }

  void _cancelQueuedWarm() {
    if (_warmedQueries.isEmpty) return;
    final queries = _warmedQueries;
    _warmedQueries = const <GamebasePositionGamesQuery>[];
    _prefetcher.cancel(queries);
  }

  /// Once the position has dwelled and its moves are on screen, warms the
  /// games behind the top rows (again only when the rows change).
  void _warmVisibleRows() {
    if (!mounted || !_dwelled || !widget.warmPositionGames) return;
    final state = widget.state;
    final aggregates = _displayedAggregates;
    if (state.isLoading || aggregates.isEmpty) return;
    final signature = explorerGamesPrefetchSignature(
      fen: state.currentFen,
      moves: state.exploredMoves,
      filters: state.filters,
      aggregates: aggregates,
    );
    if (signature == _warmedSignature) return;
    final queries = buildExplorerGamesPrefetchQueries(
      fen: state.currentFen,
      moves: state.exploredMoves,
      aggregates: aggregates,
      filters: state.filters,
    );
    _warmedSignature = signature;
    _warmedQueries = queries;
    _prefetcher.warm(queries);
  }

  /// Runs [_warmVisibleRows] after this build: warming reads providers, which
  /// must not happen while the table builds.
  void _scheduleWarmVisibleRows() {
    if (!_dwelled || (_warmPass?.isActive ?? false)) return;
    _warmPass = Timer(Duration.zero, () {
      _warmPass = null;
      _warmVisibleRows();
    });
  }

  /// Head start for the games of the position [uci] leads to: the pointer
  /// rests on its row, or presses it.
  _GamesWarmHooks? _warmMoveGames(String uci) {
    if (!widget.warmPositionGames) return null;
    GamebasePositionGamesQuery? query() {
      if (!mounted) return null;
      final state = widget.state;
      return desktopExplorerChildGamesQuery(
        fen: state.currentFen,
        moves: state.exploredMoves,
        uci: uci,
        filters: state.filters,
      );
    }

    return _GamesWarmHooks(prefetcher: _prefetcher, query: query);
  }

  /// Head start for the games pinned to [uci] by the row's list icon.
  _GamesWarmHooks? _warmPinnedGames(String uci) {
    if (!widget.warmPinnedGames) return null;
    GamebasePositionGamesQuery? query() {
      if (!mounted) return null;
      final state = widget.state;
      return desktopExplorerPinnedGamesQuery(
        fen: state.currentFen,
        moves: state.exploredMoves,
        uci: uci,
        filters: state.filters,
      );
    }

    return _GamesWarmHooks(prefetcher: _prefetcher, query: query);
  }

  String _positionKey(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return fen.trim();
    return parts.take(4).join(' ');
  }

  @override
  void didUpdateWidget(covariant _ExplorerBody old) {
    super.didUpdateWidget(old);
    if (old.warmPositionGames != widget.warmPositionGames) {
      _warmPositionKey = null;
    }
    _trackWarmPosition();
    // Whenever the board's position changes we jump back to the top of
    // the move list. The previous scroll offset belonged to a different
    // position's aggregate and would just feel random. (#461)
    final nextKey = _positionKey(widget.state.currentFen);
    if (_lastFenKey != null &&
        _lastFenKey != nextKey &&
        _scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.jumpTo(0);
      });
    }
    _lastFenKey = nextKey;
    // Keyboard-driven focus walks the unified moves+games cursor in the
    // host. Keep that selected row visible as the index changes, but do not
    // move the scroll position for pointer hover: these are already scrollable
    // lists, and hover should only change the highlight.
    final focusedMoveChanged =
        widget.focusedMoveIndex != null &&
        widget.focusedMoveIndex != old.focusedMoveIndex;
    if (focusedMoveChanged) {
      final suppressReveal =
          _suppressRevealForFocusedMoveIndex == widget.focusedMoveIndex;
      _suppressRevealForFocusedMoveIndex = null;
      if (!suppressReveal) {
        if (!widget.shrinkWrap) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _animateToMoveIndex(widget.focusedMoveIndex!);
          });
        } else {
          _ensureMoveIndexVisible(widget.focusedMoveIndex!);
        }
      }
    }
  }

  static const double _approxRowHeight = 36;

  void _animateToMoveIndex(int index) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final viewport = position.viewportDimension;
    final rowStride =
        widget.compactColumns
            ? DesktopOpeningExplorer.compactRowStride
            : _approxRowHeight;
    final target = index * rowStride - viewport / 2 + rowStride / 2;
    final clamped = target.clamp(0.0, position.maxScrollExtent);
    _scrollController.animateTo(
      clamped,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  GlobalKey _moveKeyFor(int index) {
    return _moveKeys.putIfAbsent(
      index,
      () => GlobalKey(debugLabel: 'desktop-opening-move-$index'),
    );
  }

  void _pruneMoveKeys(int count) {
    _moveKeys.removeWhere((index, _) => index >= count);
  }

  void _ensureMoveIndexVisible(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _moveKeys[index]?.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.14,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _focusMoveFromPointer(int index) {
    final focus = widget.onFocusMoveIndex;
    if (focus == null) return;
    if (widget.focusedMoveIndex != index) {
      _suppressRevealForFocusedMoveIndex = index;
    }
    focus(index);
  }

  @override
  Widget build(BuildContext context) {
    _lastFenKey ??= _positionKey(widget.state.currentFen);
    final loading =
        widget.state.isLoading && widget.state.moveAggregates.isEmpty;
    final state = loading ? _lastShown ?? widget.state : widget.state;
    final onMove = widget.onMove;
    final onShowGames = widget.onShowGames;
    final bottomSlot = widget.bottomSlot;
    if (loading && _lastShown == null) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    if (!loading) {
      _lastShown = state.moveAggregates.isEmpty ? null : state;
    }
    if (state.error != null && state.moveAggregates.isEmpty) {
      return _ExplorerEmpty(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load explorer data',
        message: state.error!,
      );
    }
    final aggs = _applySort(state.moveAggregates, _sort, state.currentFen);
    _pruneMoveKeys(aggs.length);
    _displayedAggregates = loading ? const <MoveAggregate>[] : aggs;
    _scheduleWarmVisibleRows();
    // Report move-count up to the host before render so the keyboard-nav
    // cursor can extend through this rebuild's range without lagging a
    // frame behind the visible rows.
    widget.moveCountCallback?.call(_displayedAggregates.length);
    widget.sortedAggregatesCallback?.call(_displayedAggregates);
    if (aggs.isEmpty && bottomSlot == null) {
      return _ExplorerEmpty(
        icon: Icons.menu_book_outlined,
        title:
            widget.reachedTreeBoundary
                ? 'No more moves available'
                : 'No games match this position',
        message:
            widget.reachedTreeBoundary
                ? 'This tree is indexed through move 25. Matching games are still available below.'
                : 'No master/online games are indexed for the position on the board.',
      );
    }
    // Dims only change at width breakpoints, so a resize inside one
    // breakpoint hands back the identical subtree and the visible move rows
    // are re-laid out rather than rebuilt each frame.
    _ColumnDims? builtDims;
    Widget? built;
    return LayoutBuilder(
      builder: (context, constraints) {
        final dims = _ColumnDims.forWidth(
          constraints.maxWidth,
          compact: widget.compactColumns,
        );
        if (built != null && dims == builtDims) return built!;
        builtDims = dims;
        final header =
            widget.showHeader
                ? _ExplorerHeader(
                  totalGames: state.totalGames,
                  moveCount: aggs.length,
                  isLoading: state.isLoading,
                )
                : null;
        final columnHeader = _ColumnHeader(
          dims: dims,
          sort: _sort,
          onSort: _cycleSort,
        );

        Widget movesArea;
        if (widget.shrinkWrap) {
          movesArea = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (aggs.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      widget.reachedTreeBoundary
                          ? 'No more moves available'
                          : 'No replies indexed for this position',
                      style: TextStyle(
                        color: context.chessColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < aggs.length; i++) ...[
                _MoveRow(
                  key: _moveKeyFor(i),
                  aggregate: aggs[i],
                  fen: state.currentFen,
                  dims: dims,
                  selected: widget.focusedMoveIndex == i,
                  enableHoverFeedback: widget.enableRowHover,
                  onFocus: () => _focusMoveFromPointer(i),
                  onTap: () {
                    widget.onFocusMoveIndex?.call(i);
                    onMove(aggs[i].uci);
                  },
                  onShowGames:
                      onShowGames == null
                          ? null
                          : () => onShowGames(aggs[i].uci),
                  onWarmMove: _warmMoveGames(aggs[i].uci),
                  onWarmGames: _warmPinnedGames(aggs[i].uci),
                ),
                if (i < aggs.length - 1)
                  Divider(
                    color: context.chessColors.divider,
                    height: 1,
                    indent: 14,
                  ),
              ],
            ],
          );
        } else {
          movesArea = ListView.separated(
            controller: _scrollController,
            physics: const DesktopScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 2),
            itemCount: aggs.length,
            separatorBuilder:
                (_, __) => Divider(
                  color: context.chessColors.divider,
                  height: 1,
                  indent: 14,
                ),
            itemBuilder: (_, i) {
              final agg = aggs[i];
              return _MoveRow(
                key: _moveKeyFor(i),
                aggregate: agg,
                fen: state.currentFen,
                dims: dims,
                selected: widget.focusedMoveIndex == i,
                enableHoverFeedback: widget.enableRowHover,
                onFocus: () => _focusMoveFromPointer(i),
                onTap: () {
                  widget.onFocusMoveIndex?.call(i);
                  onMove(agg.uci);
                },
                onShowGames:
                    onShowGames == null ? null : () => onShowGames(agg.uci),
                onWarmMove: _warmMoveGames(agg.uci),
                onWarmGames: _warmPinnedGames(agg.uci),
              );
            },
          );
        }
        movesArea = IgnorePointer(
          ignoring: loading,
          child: Opacity(opacity: loading ? 0.45 : 1, child: movesArea),
        );

        return built = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (header != null) ...[header, const FDivider()],
            columnHeader,
            if (widget.shrinkWrap) movesArea else Expanded(child: movesArea),
            if (bottomSlot != null) bottomSlot,
          ],
        );
      },
    );
  }
}

/// Per-render layout dimensions, derived from the host column width.
///
/// The same widget is used inside the BoardPane right rail (narrow) and
/// the OpeningExplorerPane centre column (wide). Picking column widths
/// off `constraints.maxWidth` keeps both rendering modes in one place
/// instead of forcing the caller to pass a "compact" flag.
///
/// Every field is fixed per width breakpoint, so dims compare equal across a
/// resize that stays inside one breakpoint and the rows are not rebuilt. The
/// width-proportional result bar is sized at layout time by [_ResultBarSlot].
@immutable
class _ColumnDims {
  const _ColumnDims({
    required this.move,
    required this.gamesValue,
    required this.gamesIcon,
    required this.last,
    required this.score,
    required this.gap,
    required this.horizontalPad,
    required this.showResultBar,
    required this.headerHeight,
    required this.rowMinHeight,
  });

  final double move;
  final double gamesValue;
  final double gamesIcon;
  final double last;

  /// `null` when SCORE column is hidden (narrow mode).
  final double? score;

  final double gap;
  final double horizontalPad;
  final bool showResultBar;
  final double headerHeight;
  final double rowMinHeight;

  bool get hasScore => score != null;

  /// Width of every row column except the result bar, gaps included.
  double get rowFixedWidth =>
      move +
      gamesValue +
      gamesIcon +
      last +
      (score ?? 0) +
      gap * (hasScore ? 4 : 3);

  /// Space left after the result bar. The bar historically reserved 4px of
  /// row slack, plus one gap more than the row has when SCORE is shown.
  double get resultBarSlack => 4 + (hasScore ? gap : 0);

  @override
  bool operator ==(Object other) =>
      other is _ColumnDims &&
      other.move == move &&
      other.gamesValue == gamesValue &&
      other.gamesIcon == gamesIcon &&
      other.last == last &&
      other.score == score &&
      other.gap == gap &&
      other.horizontalPad == horizontalPad &&
      other.showResultBar == showResultBar &&
      other.headerHeight == headerHeight &&
      other.rowMinHeight == rowMinHeight;

  @override
  int get hashCode => Object.hash(
    move,
    gamesValue,
    gamesIcon,
    last,
    score,
    gap,
    horizontalPad,
    showResultBar,
    headerHeight,
    rowMinHeight,
  );

  factory _ColumnDims.forWidth(double width, {required bool compact}) {
    if (compact) {
      if (width >= 300) {
        const horizontalPad = 8.0;
        const move = 72.0;
        // One-decimal compact totals (for example, `58.4k`) need enough
        // width to remain readable beside the right-aligned month/year.
        const gamesValue = 44.0;
        const gamesIcon = 0.0;
        // Keep the month-year date visually separated from the games count.
        // The final date is right-aligned at the rail edge, so a wider LAST
        // slot shifts the games count left instead of crowding both values.
        const last = 68.0;
        const double? score = null;
        const gap = 10.0;
        return _ColumnDims(
          move: move,
          gamesValue: gamesValue,
          gamesIcon: gamesIcon,
          last: last,
          score: score,
          gap: gap,
          horizontalPad: horizontalPad,
          showResultBar: true,
          headerHeight: DesktopOpeningExplorer.compactHeaderHeight,
          rowMinHeight: DesktopOpeningExplorer.compactRowHeight,
        );
      }
      const horizontalPad = 8.0;
      const move = 58.0;
      const gamesValue = 40.0;
      const gamesIcon = 0.0;
      const last = 66.0;
      const double? score = null;
      const gap = 7.0;
      return _ColumnDims(
        move: move,
        gamesValue: gamesValue,
        gamesIcon: gamesIcon,
        last: last,
        score: score,
        gap: gap,
        horizontalPad: horizontalPad,
        showResultBar: true,
        headerHeight: DesktopOpeningExplorer.compactHeaderHeight,
        rowMinHeight: DesktopOpeningExplorer.compactRowHeight,
      );
    }
    if (width >= 660) {
      const horizontalPad = 12.0;
      const move = 112.0;
      const gamesValue = 54.0;
      const gamesIcon = 18.0;
      const last = 64.0;
      const score = 44.0;
      const gap = 6.0;
      return _ColumnDims(
        move: move,
        gamesValue: gamesValue,
        gamesIcon: gamesIcon,
        last: last,
        score: score,
        gap: gap,
        horizontalPad: horizontalPad,
        showResultBar: true,
        headerHeight: 28,
        rowMinHeight: 36,
      );
    }
    if (width >= 460) {
      const horizontalPad = 10.0;
      const move = 88.0;
      const gamesValue = 48.0;
      const gamesIcon = 18.0;
      const last = 64.0;
      const double? score = null;
      const gap = 6.0;
      return _ColumnDims(
        move: move,
        gamesValue: gamesValue,
        gamesIcon: gamesIcon,
        last: last,
        score: score,
        gap: gap,
        horizontalPad: horizontalPad,
        showResultBar: true,
        headerHeight: 28,
        rowMinHeight: 36,
      );
    }
    if (width >= 340) {
      const horizontalPad = 10.0;
      // Wide enough for a three-digit compact total ("628K") in the web
      // build's font as well as the desktop system font.
      const move = 66.0;
      const gamesValue = 44.0;
      const gamesIcon = 14.0;
      const last = 64.0;
      const double? score = null;
      const gap = 6.0;
      return _ColumnDims(
        move: move,
        gamesValue: gamesValue,
        gamesIcon: gamesIcon,
        last: last,
        score: score,
        gap: gap,
        horizontalPad: horizontalPad,
        showResultBar: true,
        headerHeight: 28,
        rowMinHeight: 34,
      );
    }
    const horizontalPad = 8.0;
    const move = 56.0;
    const gamesValue = 38.0;
    const gamesIcon = 12.0;
    const last = 64.0;
    const double? score = null;
    const gap = 4.0;
    return _ColumnDims(
      move: move,
      gamesValue: gamesValue,
      gamesIcon: gamesIcon,
      last: last,
      score: score,
      gap: gap,
      horizontalPad: horizontalPad,
      showResultBar: true,
      headerHeight: 28,
      rowMinHeight: 34,
    );
  }
}

/// Sizes the result bar from the free row space its [Flexible] offers at
/// layout time: `clamp(free - slack, 48, contentWidth / 2)`, the width
/// [_ColumnDims] used to precompute for every pixel of a resize. Doing it
/// here keeps the dims, and so every visible move row, unchanged while the
/// rail is resized.
class _ResultBarSlot extends SingleChildRenderObjectWidget {
  const _ResultBarSlot({required this.dims, super.child});

  final _ColumnDims dims;

  @override
  _RenderResultBarSlot createRenderObject(BuildContext context) =>
      _RenderResultBarSlot(
        fixedWidth: dims.rowFixedWidth,
        slack: dims.resultBarSlack,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderResultBarSlot renderObject,
  ) {
    renderObject
      ..fixedWidth = dims.rowFixedWidth
      ..slack = dims.resultBarSlack;
  }
}

class _RenderResultBarSlot extends RenderProxyBox {
  _RenderResultBarSlot({required double fixedWidth, required double slack})
    : _fixedWidth = fixedWidth,
      _slack = slack;

  static const double _minWidth = 48;

  double _fixedWidth;
  set fixedWidth(double value) {
    if (value == _fixedWidth) return;
    _fixedWidth = value;
    markNeedsLayout();
  }

  double _slack;
  set slack(double value) {
    if (value == _slack) return;
    _slack = value;
    markNeedsLayout();
  }

  double _widthFor(BoxConstraints constraints) {
    final free = constraints.maxWidth;
    if (!free.isFinite) return constraints.constrainWidth(_minWidth);
    // The row's content width less the 4px slack the explorer always kept.
    final contentWidth = math.max(0.0, free + _fixedWidth - 4);
    final width =
        (free - _slack)
            .clamp(_minWidth, math.max(_minWidth, contentWidth * 0.5))
            .toDouble();
    return constraints.constrainWidth(width);
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final width = _widthFor(constraints);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = _widthFor(constraints);
    final childHeight =
        child?.getDryLayout(_childConstraints(constraints)).height ?? 0;
    return constraints.constrain(Size(width, childHeight));
  }

  @override
  void performLayout() {
    final width = _widthFor(constraints);
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = constraints.constrain(Size(width, child.size.height));
  }
}

class _ExplorerHeader extends StatelessWidget {
  const _ExplorerHeader({
    required this.totalGames,
    required this.moveCount,
    required this.isLoading,
  });

  final int totalGames;
  final int moveCount;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          Icon(
            Icons.menu_book_outlined,
            size: 14,
            color: context.chessColors.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    'Opening Explorer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Move-count chip — quiet secondary signal next to the title
                // so users know how many candidate replies the table has.
                if (moveCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: context.chessColors.hover,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '$moveCount',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isLoading)
            SizedBox(
              width: 12,
              height: 12,
              child: DesktopSpinner(
                strokeWidth: 1.4,
                valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
              ),
            )
          else
            Text(
              '${_formatGamesCount(totalGames)} games',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class _ColumnHeader extends StatelessWidget {
  const _ColumnHeader({
    required this.dims,
    required this.sort,
    required this.onSort,
  });
  final _ColumnDims dims;
  final _MoveSort? sort;
  final ValueChanged<_MoveSortField> onSort;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(
          bottom: BorderSide(color: context.chessColors.divider, width: 1),
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: dims.headerHeight),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: dims.horizontalPad),
          child: Row(
            children: [
              SizedBox(
                width: dims.move,
                child: _SortHeader(
                  label: 'MOVE',
                  field: _MoveSortField.move,
                  align: TextAlign.left,
                  sort: sort,
                  onSort: onSort,
                ),
              ),
              SizedBox(width: dims.gap),
              if (dims.showResultBar) ...[
                Flexible(
                  child: _ResultBarSlot(
                    dims: dims,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('RESULT', style: _kHeaderStyle(context)),
                    ),
                  ),
                ),
                if (dims.hasScore) ...[
                  SizedBox(width: dims.gap),
                  SizedBox(
                    width: dims.score!,
                    child: _SortHeader(
                      label: 'SCORE',
                      field: _MoveSortField.score,
                      align: TextAlign.right,
                      sort: sort,
                      onSort: onSort,
                    ),
                  ),
                ],
              ] else ...[
                SizedBox(
                  width: dims.gamesValue,
                  child: _SortHeader(
                    label: 'GAMES',
                    field: _MoveSortField.games,
                    align: TextAlign.right,
                    sort: sort,
                    onSort: onSort,
                  ),
                ),
                SizedBox(width: dims.gap),
                SizedBox(
                  width: dims.score!,
                  child: _SortHeader(
                    label: 'SCORE',
                    field: _MoveSortField.score,
                    align: TextAlign.right,
                    sort: sort,
                    onSort: onSort,
                  ),
                ),
                SizedBox(width: dims.gap),
                SizedBox(
                  width: dims.last,
                  child: _SortHeader(
                    label: 'LAST',
                    field: _MoveSortField.last,
                    align: TextAlign.right,
                    sort: sort,
                    onSort: onSort,
                  ),
                ),
              ],
              if (dims.showResultBar) ...[
                SizedBox(width: dims.gap),
                SizedBox(
                  width: dims.gamesValue,
                  child: _SortHeader(
                    label: 'GAMES',
                    field: _MoveSortField.games,
                    align: TextAlign.right,
                    sort: sort,
                    onSort: onSort,
                  ),
                ),
                // Icon column — header label intentionally blank (would just
                // duplicate "GAMES") but the slot is reserved so values align.
                SizedBox(width: dims.gamesIcon),
                SizedBox(width: dims.gap),
                SizedBox(
                  width: dims.last,
                  child: _SortHeader(
                    label: 'LAST',
                    field: _MoveSortField.last,
                    align: TextAlign.right,
                    sort: sort,
                    onSort: onSort,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _kHeaderStyle(BuildContext context) => TextStyle(
  color: context.chessColors.muted,
  fontSize: 10,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.55,
);

TextStyle _kHeaderActiveStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 10,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.55,
);

class _SortHeader extends StatefulWidget {
  const _SortHeader({
    required this.label,
    required this.field,
    required this.align,
    required this.sort,
    required this.onSort,
  });

  final String label;
  final _MoveSortField field;
  final TextAlign align;
  final _MoveSort? sort;
  final ValueChanged<_MoveSortField> onSort;

  @override
  State<_SortHeader> createState() => _SortHeaderState();
}

class _SortHeaderState extends State<_SortHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.sort?.field == widget.field;
    final ascending = widget.sort?.ascending ?? true;
    final style =
        active ? _kHeaderActiveStyle(context) : _kHeaderStyle(context);
    final rightAligned = widget.align == TextAlign.right;
    final children = <Widget>[
      Flexible(
        child: Text(
          widget.label,
          style: style,
          textAlign: widget.align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (active) ...[
        const SizedBox(width: 2),
        Icon(
          ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
          size: 10,
          color: context.chessColors.accent,
        ),
      ] else if (_hovered) ...[
        const SizedBox(width: 2),
        Icon(
          Icons.unfold_more_rounded,
          size: 10,
          color: context.chessColors.muted,
        ),
      ],
    ];
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSort(widget.field),
          child: Row(
            mainAxisAlignment:
                rightAligned ? MainAxisAlignment.end : MainAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: rightAligned ? children.reversed.toList() : children,
          ),
        ),
      ),
    );
  }
}

enum _MoveSortField { move, score, games, last }

class _MoveSort {
  const _MoveSort({required this.field, required this.ascending});
  final _MoveSortField field;
  final bool ascending;
}

List<MoveAggregate> _applySort(
  List<MoveAggregate> aggs,
  _MoveSort? sort,
  String fen,
) {
  if (sort == null || aggs.length < 2) return aggs;
  final sanCache = <String, String>{};
  String sanFor(MoveAggregate a) {
    return sanCache.putIfAbsent(a.uci, () {
      try {
        final setup = Setup.parseFen(fen);
        final position = Chess.fromSetup(setup, ignoreImpossibleCheck: true);
        final move = Move.parse(a.uci);
        if (move == null) return a.uci;
        return position.makeSan(move).$2;
      } catch (_) {
        return a.uci;
      }
    });
  }

  double scoreFor(MoveAggregate a) {
    if (a.total <= 0) return 0;
    return (a.white + a.draws * 0.5) / a.total;
  }

  int cmp(MoveAggregate a, MoveAggregate b) {
    final int c;
    switch (sort.field) {
      case _MoveSortField.move:
        c = sanFor(a).toLowerCase().compareTo(sanFor(b).toLowerCase());
        break;
      case _MoveSortField.score:
        c = scoreFor(a).compareTo(scoreFor(b));
        break;
      case _MoveSortField.games:
        c = a.total.compareTo(b.total);
        break;
      case _MoveSortField.last:
        final ta = a.lastPlayed?.millisecondsSinceEpoch ?? -1;
        final tb = b.lastPlayed?.millisecondsSinceEpoch ?? -1;
        c = ta.compareTo(tb);
        break;
    }
    if (c == 0) return b.total.compareTo(a.total);
    return sort.ascending ? c : -c;
  }

  return List<MoveAggregate>.of(aggs)..sort(cmp);
}

class _MoveRow extends ConsumerStatefulWidget {
  const _MoveRow({
    super.key,
    required this.aggregate,
    required this.fen,
    required this.dims,
    required this.onTap,
    required this.onShowGames,
    required this.enableHoverFeedback,
    this.onFocus,
    this.selected = false,
    this.onWarmMove,
    this.onWarmGames,
  });

  final MoveAggregate aggregate;
  final String fen;
  final _ColumnDims dims;
  final VoidCallback onTap;
  final VoidCallback? onShowGames;
  final bool enableHoverFeedback;
  final VoidCallback? onFocus;
  final bool selected;

  /// Warms the games behind this row's move: once the pointer has rested on
  /// the row ([kExplorerGamesHoverWarmDelay]), and at once on pointer-down.
  final _GamesWarmHooks? onWarmMove;

  /// Warms the games the list icon pins: once the pointer has rested on the
  /// icon, and at once on pointer-down on it.
  final _GamesWarmHooks? onWarmGames;

  @override
  ConsumerState<_MoveRow> createState() => _MoveRowState();
}

final RegExp _kExplorerWhitespacePattern = RegExp(r'\s+');
const int _kExplorerFenPositionCacheCapacity = 32;
final LinkedHashMap<String, Position?> _explorerFenPositionCache =
    LinkedHashMap<String, Position?>();

Position? _cachedExplorerPositionForFen(String fen) {
  if (_explorerFenPositionCache.containsKey(fen)) {
    final cached = _explorerFenPositionCache.remove(fen);
    _explorerFenPositionCache[fen] = cached;
    return cached;
  }
  Position? parsed;
  try {
    parsed = Chess.fromSetup(Setup.parseFen(fen), ignoreImpossibleCheck: true);
  } catch (_) {
    parsed = null;
  }
  _explorerFenPositionCache[fen] = parsed;
  while (_explorerFenPositionCache.length >
      _kExplorerFenPositionCacheCapacity) {
    _explorerFenPositionCache.remove(_explorerFenPositionCache.keys.first);
  }
  return parsed;
}

class _MoveRowState extends ConsumerState<_MoveRow> {
  bool _hovered = false;
  final _HoverWarm _hoverWarm = _HoverWarm();
  late String _cachedSan;
  late String _cachedPrefix;

  @override
  void initState() {
    super.initState();
    _recomputeLabels();
  }

  @override
  void didUpdateWidget(covariant _MoveRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fen != widget.fen ||
        oldWidget.aggregate.uci != widget.aggregate.uci) {
      _recomputeLabels();
    }
  }

  void _recomputeLabels() {
    _cachedSan = _computeSan();
    _cachedPrefix = _computeMoveNumberPrefix();
  }

  @override
  void dispose() {
    _hoverWarm.dispose();
    super.dispose();
  }

  /// Convert the row's UCI move into SAN using dartchess. Falls back to
  /// the raw UCI string if the position can't be parsed (the explorer
  /// occasionally returns moves illegal for the synced FEN — e.g. a stale
  /// cache during rapid scrubbing).
  String _computeSan() {
    try {
      final position = _cachedExplorerPositionForFen(widget.fen);
      if (position == null) return widget.aggregate.uci;
      final move = Move.parse(widget.aggregate.uci);
      if (move == null) return widget.aggregate.uci;
      return position.makeSan(move).$2;
    } catch (_) {
      return widget.aggregate.uci;
    }
  }

  /// Move-number prefix for the side to move at this position
  /// (e.g. `1.` when white is to move, `1…` when black is). Mirrors how
  /// the mobile explorer prefixes rows so the table reads as a numbered
  /// candidate list rather than a flat blob of SAN tokens.
  String _computeMoveNumberPrefix() {
    try {
      final parts = widget.fen.trim().split(_kExplorerWhitespacePattern);
      final fullMove = parts.length >= 6 ? int.tryParse(parts[5]) ?? 1 : 1;
      final whiteToMove = parts.length >= 2 ? parts[1] == 'w' : true;
      return whiteToMove ? '$fullMove.' : '$fullMove…';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final agg = widget.aggregate;
    final san = _cachedSan;
    final prefix = _cachedPrefix;
    final dims = widget.dims;

    final useFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );

    final selected = widget.selected;
    final backgroundColor =
        selected
            ? context.chessColors.accent.withValues(alpha: 0.16)
            : (widget.enableHoverFeedback && _hovered
                ? context.chessColors.hover
                : Colors.transparent);
    final warm = widget.onWarmMove;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (scrollHoverSuppressed) return;
          // Warming is independent of the visual hover feedback: the board
          // rail keeps rows visually passive but still warms them.
          _hoverWarm.enter(() => mounted ? widget.onWarmMove : null);
          if (!widget.enableHoverFeedback) return;
          if (!_hovered) setState(() => _hovered = true);
          widget.onFocus?.call();
        },
        onHover: (_) {
          if (scrollHoverSuppressed || _hovered) return;
          _hoverWarm.enter(() => mounted ? widget.onWarmMove : null);
          if (!widget.enableHoverFeedback) return;
          setState(() => _hovered = true);
          widget.onFocus?.call();
        },
        onExit: (_) {
          _hoverWarm.exit();
          if (widget.enableHoverFeedback && _hovered) {
            setState(() => _hovered = false);
          }
        },
        child: Listener(
          onPointerDown: warm == null ? null : (_) => warm.press(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              constraints: BoxConstraints(minHeight: dims.rowMinHeight),
              decoration: BoxDecoration(color: backgroundColor),
              // The selection bar is painted as a foreground decoration with
              // a constant 2 px width (transparent when unselected). As a
              // `decoration` border it added its width to the padding, so
              // hovering (which focuses the row) lerped the content 0 -> 2 px
              // sideways on every row the pointer crossed.
              foregroundDecoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color:
                        selected
                            ? context.chessColors.accent
                            : const Color(0x00000000),
                    width: 2,
                  ),
                ),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: dims.horizontalPad,
                vertical:
                    dims.rowMinHeight == DesktopOpeningExplorer.compactRowHeight
                        // The 22 px games button must fit the 27 px row.
                        ? 2.5
                        : 6,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: dims.move,
                    child: _MoveLabel(
                      prefix: prefix,
                      san: san,
                      useFigurine: useFigurine,
                      pieceAssets: pieceAssets,
                    ),
                  ),
                  SizedBox(width: dims.gap),
                  if (dims.showResultBar) ...[
                    Flexible(
                      child: _ResultBarSlot(
                        dims: dims,
                        child: _ResultBar(aggregate: agg),
                      ),
                    ),
                    if (dims.hasScore) ...[
                      SizedBox(width: dims.gap),
                      SizedBox(
                        width: dims.score!,
                        child: _ScoreCell(aggregate: agg),
                      ),
                    ],
                  ] else ...[
                    SizedBox(
                      width: dims.gamesValue,
                      child: _GamesCountCell(aggregate: agg),
                    ),
                    SizedBox(width: dims.gap),
                    SizedBox(
                      width: dims.score!,
                      child: _ScoreCell(aggregate: agg, decimals: 1),
                    ),
                    SizedBox(width: dims.gap),
                    SizedBox(
                      width: dims.last,
                      child: _LastPlayedCell(aggregate: agg),
                    ),
                  ],
                  if (dims.showResultBar) ...[
                    SizedBox(width: dims.gap),
                    SizedBox(
                      width: dims.gamesValue,
                      child: _GamesCountCell(aggregate: agg),
                    ),
                    // Open-games icon — always rendered when supported so the
                    // affordance is discoverable without hovering. The slot
                    // collapses to zero width when unsupported, keeping
                    // header columns aligned with row content.
                    SizedBox(
                      width: dims.gamesIcon,
                      child:
                          widget.onShowGames == null
                              ? const SizedBox.shrink()
                              : Align(
                                alignment: Alignment.centerRight,
                                child: _OpenGamesIcon(
                                  onTap: widget.onShowGames!,
                                  highlighted: _hovered,
                                  onWarm: widget.onWarmGames,
                                ),
                              ),
                    ),
                    SizedBox(width: dims.gap),
                    SizedBox(
                      width: dims.last,
                      child: _LastPlayedCell(aggregate: agg),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GamesCountCell extends StatelessWidget {
  const _GamesCountCell({required this.aggregate});

  final MoveAggregate aggregate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Text(
        _formatTotalCount(aggregate.total),
        textAlign: TextAlign.right,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LastPlayedCell extends StatelessWidget {
  const _LastPlayedCell({required this.aggregate});

  final MoveAggregate aggregate;

  @override
  Widget build(BuildContext context) {
    return Text(
      _formatLastPlayed(aggregate.lastPlayed),
      textAlign: TextAlign.right,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.muted,
        fontSize: 11,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Left column — `1. ` / `1… ` prefix + SAN move, optionally with
/// figurine glyphs in place of piece letters.
class _MoveLabel extends StatelessWidget {
  const _MoveLabel({
    required this.prefix,
    required this.san,
    required this.useFigurine,
    required this.pieceAssets,
  });

  final String prefix;
  final String san;
  final bool useFigurine;
  final PieceAssets pieceAssets;

  @override
  Widget build(BuildContext context) {
    final sanStyle = TextStyle(
      color: context.chessColors.foreground,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final prefixStyle = TextStyle(
      color: context.chessColors.muted,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (prefix.isNotEmpty) ...[
          Text(prefix, style: prefixStyle),
          const SizedBox(width: 4),
        ],
        Flexible(
          child:
              useFigurine
                  ? RichText(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      children: buildFigurineSpans(
                        text: san,
                        pieceAssets: pieceAssets,
                        style: sanStyle,
                        pieceSize: 14,
                      ),
                    ),
                  )
                  : Text(
                    san,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sanStyle,
                  ),
        ),
      ],
    );
  }
}

/// Result distribution bar with inline % labels — adds three numeric
/// columns' worth of information without taking a single extra px of
/// horizontal track. We render the % inside each segment when the
/// segment is wide enough to fit the glyph (≥ 12% share); narrower
/// segments stay coloured but unlabelled so the bar still totals 100%.
class _ResultBar extends StatelessWidget {
  const _ResultBar({required this.aggregate});
  final MoveAggregate aggregate;

  @override
  Widget build(BuildContext context) {
    final w = aggregate.whiteWinRate;
    final d = aggregate.drawRate;
    final b = aggregate.blackWinRate;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 18,
        child: Row(
          children: [
            if (w > 0)
              Expanded(
                flex: (w * 1000).round(),
                child: _BarSegment(
                  rate: w,
                  bg: kMoveStatWhiteColor,
                  fg: kMoveStatBlackColor,
                ),
              ),
            if (d > 0)
              Expanded(
                flex: (d * 1000).round(),
                child: _BarSegment(
                  rate: d,
                  bg: kMoveStatDrawColor,
                  fg: kMoveStatWhiteColor,
                ),
              ),
            if (b > 0)
              Expanded(
                flex: (b * 1000).round(),
                child: _BarSegment(
                  rate: b,
                  bg: kMoveStatBlackColor,
                  fg: kMoveStatWhiteColor,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BarSegment extends StatelessWidget {
  const _BarSegment({required this.rate, required this.bg, required this.fg});
  final double rate;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final pct = (rate * 100).round();
    return Container(
      color: bg,
      alignment: Alignment.center,
      child:
          rate >= 0.12
              ? Text(
                '$pct%',
                style: TextStyle(
                  color: fg,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              )
              : null,
    );
  }
}

/// Score column — white-perspective performance score for the move,
/// computed from existing aggregate fields as `(W + 0.5·D) / total`.
/// Mirrors the column reference database shows in its opening reference; gives
/// a single at-a-glance "is this good for white" number that the WDL
/// bar's three percentages can't.
class _ScoreCell extends StatelessWidget {
  const _ScoreCell({required this.aggregate, this.decimals = 0});
  final MoveAggregate aggregate;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final total = aggregate.total;
    if (total <= 0) {
      return const SizedBox.shrink();
    }
    final score = (aggregate.white + aggregate.draws * 0.5) / total;
    final pct = (score * 100).toStringAsFixed(decimals);
    // Tint the number toward white when ≥ 55%, black when ≤ 45%, neutral
    // in between. Quick visual triage when scrolling a long candidate
    // list — strong picks pop without the user having to read the bar.
    final color =
        score >= 0.55
            ? kMoveStatWhiteColor
            : score <= 0.45
            ? kChessBlackMoveColor
            : context.chessColors.secondary;
    return Align(
      alignment: Alignment.centerRight,
      child: Text(
        '$pct%',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// How a move row, or its list icon, warms the games behind it.
///
/// A rested pointer goes through the prefetcher's bounded hover slots
/// ([ExplorerGamesPrefetcher.warmHover]); a pointer-down, a click already
/// under way, starts at once ([ExplorerGamesPrefetcher.warmNow]).
class _GamesWarmHooks {
  const _GamesWarmHooks({required this.prefetcher, required this.query});

  final ExplorerGamesPrefetcher prefetcher;

  /// The page to warm, built when it is needed (the position may have moved
  /// since the row was built). Null when there is nothing to warm.
  final GamebasePositionGamesQuery? Function() query;

  /// Warms the page through the hover slots; returns the page it warmed.
  GamebasePositionGamesQuery? hover() {
    final page = query();
    if (page != null) prefetcher.warmHover(page);
    return page;
  }

  void press() {
    final page = query();
    if (page != null) prefetcher.warmNow(page);
  }
}

/// Warms a target's [_GamesWarmHooks] once the pointer has rested on it for
/// [kExplorerGamesHoverWarmDelay], and takes that warm-up back out of the
/// wait when the pointer leaves.
class _HoverWarm {
  Timer? _timer;
  ExplorerGamesPrefetcher? _prefetcher;
  GamebasePositionGamesQuery? _warmed;

  /// [hooks] is read when the rest is over, so a row rebuilt for another
  /// move in the meantime warms that move.
  void enter(_GamesWarmHooks? Function() hooks) {
    exit();
    if (hooks() == null) return;
    _timer = Timer(kExplorerGamesHoverWarmDelay, () {
      _timer = null;
      final current = hooks();
      if (current == null) return;
      _prefetcher = current.prefetcher;
      _warmed = current.hover();
    });
  }

  void exit() {
    _timer?.cancel();
    _timer = null;
    final warmed = _warmed;
    if (warmed != null) _prefetcher?.cancelHover(warmed);
    _warmed = null;
    _prefetcher = null;
  }

  void dispose() => exit();
}

/// Always-visible icon button that opens the position-games table
/// pinned to this row's UCI. Replaces the prior fade-in "GAMES" pill,
/// which was both undiscoverable (hover-only) and a layout-eater (the
/// `AnimatedOpacity` reserved its full width even when hidden, which
/// was the source of the games-count truncation).
class _OpenGamesIcon extends StatefulWidget {
  const _OpenGamesIcon({
    required this.onTap,
    required this.highlighted,
    this.onWarm,
  });
  final VoidCallback onTap;
  final bool highlighted;

  /// Warms the games this icon pins: once the pointer has rested on it
  /// ([kExplorerGamesHoverWarmDelay]), and at once on pointer-down.
  final _GamesWarmHooks? onWarm;

  @override
  State<_OpenGamesIcon> createState() => _OpenGamesIconState();
}

class _OpenGamesIconState extends State<_OpenGamesIcon> {
  bool _hovered = false;
  final _HoverWarm _hoverWarm = _HoverWarm();

  @override
  void dispose() {
    _hoverWarm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _hovered || widget.highlighted;
    final warm = widget.onWarm;
    return DesktopTooltip(
      message: 'Open games for this move',
      child: ClickCursor(
        child: MouseRegion(
          onEnter: (_) {
            _hoverWarm.enter(() => mounted ? widget.onWarm : null);
            setState(() => _hovered = true);
          },
          onExit: (_) {
            _hoverWarm.exit();
            setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: warm == null ? null : (_) => warm.press(),
            onTap: () {
              widget.onTap();
            },
            // Fill and glyph colour fade together on the row's hover
            // duration/curve instead of snapping beside the row's fade.
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    _hovered
                        ? context.chessColors.accent.withValues(alpha: 0.18)
                        : context.chessColors.accent.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(4),
              ),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(
                  end:
                      _hovered
                          ? context.chessColors.accent
                          : (active
                              ? context.chessColors.secondary
                              : context.chessColors.muted),
                ),
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                builder:
                    (context, color, _) =>
                        Icon(Icons.list_alt_rounded, size: 14, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExplorerEmpty extends StatelessWidget {
  const _ExplorerEmpty({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = constraints.maxHeight;
        final hasBoundedHeight = maxHeight.isFinite;
        final compact = hasBoundedHeight && maxHeight < 132;
        final ultraCompact = hasBoundedHeight && maxHeight < 76;
        final horizontalPadding = compact ? 16.0 : 24.0;
        final verticalPadding = ultraCompact ? 6.0 : (compact ? 10.0 : 24.0);
        final titleStyle = TextStyle(
          color: context.chessColors.secondary,
          fontSize: compact ? 12 : 13,
          fontWeight: FontWeight.w600,
          height: 1.2,
        );
        final messageStyle = TextStyle(
          color: context.chessColors.muted,
          fontSize: compact ? 10.5 : 11,
          height: 1.2,
        );

        return Center(
          // A pane a little short for the message (a phone's tab under its
          // board) scrolls rather than overflow.
          child: SingleChildScrollView(
            primary: false,
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: verticalPadding,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!ultraCompact) ...[
                    Icon(
                      icon,
                      size: compact ? 18 : 24,
                      color: context.chessColors.muted,
                    ),
                    SizedBox(height: compact ? 6 : 10),
                  ],
                  Text(
                    title,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: titleStyle,
                  ),
                  SizedBox(height: compact ? 2 : 4),
                  Text(
                    message,
                    maxLines: compact ? 1 : 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: messageStyle,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A compact, one-decimal total that remains legible in the right rail.
///
/// Keeping the same representation in the header and rows avoids a visual
/// jump between `58.4k games` and an unrelated rounded row value such as
/// `58k`. Values that would round to a million switch units rather than
/// rendering the awkward `1000.0k`.
@visibleForTesting
String formatOpeningExplorerGameCount(int total) {
  if (total >= 999500) {
    return '${(total / 1000000).toStringAsFixed(1)}M';
  }
  // Three significant digits: "628.9k" would not fit the narrow GAMES slot
  // that "58.4k" and "3.4M" do.
  if (total >= 99950) return '${(total / 1000).round()}k';
  if (total >= 1000) return '${(total / 1000).toStringAsFixed(1)}k';
  return total.toString();
}

/// Header total — abbreviated (the header doesn't have room for "1,234,567").
String _formatGamesCount(int total) => formatOpeningExplorerGameCount(total);

String _formatTotalCount(int total) => formatOpeningExplorerGameCount(total);

final DateFormat _monthYearFormat = DateFormat('MMM yyyy');
String _formatLastPlayed(DateTime? d) {
  if (d == null) return '';
  return _monthYearFormat.format(d);
}

/// The Explorer's locked notice ("Explorer statistics past move 10 are
/// Premium", a player-scoped tree, an exact-position search).
///
/// Top-aligned so it reads straight under the board, the copy wraps in full
/// and the action stays in view in a short phone panel. The shared
/// [DesktopAccessLockedSurface] centres itself in the whole pane, which put
/// the button below the fold under the phone filter strip. A checking or
/// temporarily unavailable decision keeps that surface (spinner, Retry).
class ExplorerAccessNotice extends StatelessWidget {
  const ExplorerAccessNotice({
    super.key,
    required this.decision,
    this.accessContext,
    this.surface = 'explorer_locked',
  });

  final DesktopAccessDecision decision;
  final DesktopAccessContext? accessContext;
  final String surface;

  @override
  Widget build(BuildContext context) {
    if (decision.outcome == DesktopAccess.checking ||
        decision.outcome == DesktopAccess.temporarilyUnavailable ||
        decision.outcome == DesktopAccess.allowed) {
      return DesktopAccessLockedSurface(
        decision: decision,
        accessContext: accessContext,
        surface: surface,
      );
    }
    final copy = desktopPaywallCopyFor(decision, context: accessContext);
    final accountAction = decision.outcome == DesktopAccess.accountRequired;
    // DesktopScrollHost gives the scroll view its own primary controller:
    // on a phone browser (iOS/Android target) a bare vertical scroll view
    // would otherwise attach to the Scaffold's shared PrimaryScrollController
    // beside the explorer's other lists.
    return Align(
      alignment: Alignment.topLeft,
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          key: const ValueKey('explorer-access-notice'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: context.chessColors.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        copy.title,
                        softWrap: true,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                if (copy.body.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    copy.body,
                    softWrap: true,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
                if (copy.capacityLine != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    copy.capacityLine!,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                DesktopDialogButton(
                  label: accountAction ? 'Sign in' : 'See Premium',
                  tone: DesktopDialogButtonTone.primary,
                  onPress:
                      () => unawaited(
                        showDesktopPaywall(
                          context,
                          decision,
                          accessContext: accessContext,
                          surface: surface,
                        ),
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
