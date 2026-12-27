import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/desktop/shell/board_split_workspace.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/board_unsaved_analysis_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/state/broadcast_video_visibility_provider.dart';
import 'package:chessever/desktop/widgets/multi_board_strip.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart'
    show pgnHasMoves;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/theme/app_theme.dart';

const double _gap = 8;

/// The left panel beside the active board while boards share the screen.
const double multiBoardRailWidth = 248;
const double multiBoardClosedRailWidth = 48;
const double multiBoardToolsWidth = 348;

/// The bar over the stream: its source and the close button.
const double sideVideoBarHeight = 36;
const double _videoMinHeight = 200;

/// The widest stream that fits [room] and [height] with its bar, or 0.
double _videoWidth(double room, double height) {
  final picture = height - sideVideoBarHeight;
  if (picture < _videoMinHeight || room < 200) return 0;
  return math.min(room, picture * 16 / 9);
}

double _videoHeight(double width) =>
    math.max(_videoMinHeight, width * 9 / 16) + sideVideoBarHeight;

/// How wide the active board's own part of the screen is: its left panel, the
/// board with its lines, and the analysis panel while it is open. The other
/// boards get the rest, half of what the two share or more.
double multiBoardPaneWidth(
  Size size, {
  required bool hasRail,
  required bool railOpen,
  required bool toolsOpen,
}) {
  final rail =
      !hasRail
          ? 0.0
          : railOpen
          ? multiBoardRailWidth
          : multiBoardClosedRailWidth;
  // Wider than this the board could not grow any more: its height is used up.
  final useful = math.max(320.0, size.height - MultiBoardStrip.height - 26);
  if (!toolsOpen) {
    final shared = math.max(0.0, size.width - rail);
    // On a narrow window the active board takes the larger share: it must not
    // end up smaller than the boards beside it.
    final main = math.max(shared * .5, math.min(480.0, shared * .6));
    return rail + math.min(main, useful);
  }
  final shared = math.max(0.0, size.width - rail - multiBoardToolsWidth);
  final main = math.min(math.max(shared * .5, 480), useful);
  // No room for all three: the panel takes the other boards' place until it
  // is closed, so that no board gets tiny.
  if (shared - main < 280) return size.width;
  return rail + main + multiBoardToolsWidth;
}

typedef SideBoardsTiles = ({List<Rect> boards, Rect? video});

/// Places [boards] cards, and the stream after them, in [size]: every number
/// of columns and every width of the stream is tried, and the arrangement
/// whose smallest picture is the largest wins.
SideBoardsTiles packSideBoards(Size size, int boards, {required bool video}) {
  if (boards == 0 && !video || size.isEmpty) {
    return (boards: const [], video: null);
  }
  var best = -1.0;
  (int, double, int, double)? chosen;
  final most = math.max(1, boards);
  for (var columns = 1; columns <= most; columns++) {
    final cell = (size.width - (columns - 1) * _gap) / columns;
    if (cell < 60) break;
    final rows = (boards / columns).ceil();
    final free = rows * columns - boards;
    for (var width = cell; width >= 60; width -= 2) {
      final card = desktopBoardCardHeight(width);
      final used = rows * card + math.max(0, rows - 1) * _gap;
      if (used > size.height) continue;
      if (!video) {
        // Nothing larger follows for these columns.
        if (width > best) (best, chosen) = (width, (columns, width, 0, 0));
        break;
      }
      // Beside the last row's cards, over the places they leave free.
      if (free > 0) {
        final room = free * width + (free - 1) * _gap;
        final stream = _videoWidth(room, card);
        if (stream > 0) {
          final score = math.min(width, stream * .8);
          if (score > best) {
            (best, chosen) = (score, (columns, width, free, stream));
          }
        }
      }
      // On a row of its own.
      final left = size.height - used - (rows == 0 ? 0 : _gap);
      // As wide as the cards above it, so the two stand in one column.
      final stream = _videoWidth(columns * width + (columns - 1) * _gap, left);
      if (stream > 0) {
        final score = math.min(width, stream * .8);
        if (score > best) {
          (best, chosen) = (score, (columns, width, 0, stream));
        }
      }
    }
  }
  final layout = chosen;
  if (layout == null) return (boards: const [], video: null);
  final (columns, width, span, stream) = layout;
  final card = desktopBoardCardHeight(width);
  final rows = (boards / columns).ceil();
  final inRow = math.min(columns, math.max(1, boards));
  final gridWidth = inRow * width + (inRow - 1) * _gap;
  final ownRow = video && span == 0;
  final gridHeight = rows * card + math.max(0, rows - 1) * _gap;
  final total = gridHeight + (ownRow ? _gap + _videoHeight(stream) : 0);
  final top = math.max(0.0, (size.height - total) / 2);
  final left = (size.width - gridWidth) / 2;
  // A last row that is not full stands in the middle, unless the stream
  // fills it up.
  final inLast = boards - (rows - 1) * columns;
  final indent =
      rows > 1 && span == 0
          ? (gridWidth - inLast * width - (inLast - 1) * _gap) / 2
          : 0.0;
  Offset place(int index) => Offset(
    left +
        (index ~/ columns == rows - 1 ? indent : 0) +
        index % columns * (width + _gap),
    top + index ~/ columns * (card + _gap),
  );
  return (
    boards: [
      for (var index = 0; index < boards; index++)
        place(index) & Size(width, card),
    ],
    video:
        !video
            ? null
            : ownRow
            ? Rect.fromLTWH(
              (size.width - stream) / 2,
              top + gridHeight + _gap,
              stream,
              _videoHeight(stream),
            )
            : place(boards) & Size(span * width + (span - 1) * _gap, card),
  );
}

/// The boards sharing the active board's screen, and the event's stream.
class SideBoards extends ConsumerWidget {
  const SideBoards({super.key, required this.group, required this.drop});

  /// Null while the first board is still being dragged in.
  final BoardSplitLayout? group;
  final BoardDropPreview? drop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabIds = group?.watchedTabIds.toList(growable: false) ?? const [];
    final drop = this.drop;
    final main = group?.mainTabId;
    final source = ref.watch(
      sideVideoSourceProvider.select(
        (source) => source?.tabId == main ? source : null,
      ),
    );
    return ColoredBox(
      color: context.chessColors.background,
      child: Padding(
        padding: const EdgeInsets.all(_gap),
        child: _SideVideoScope(
          source: source,
          builder:
              (video, shown) => LayoutBuilder(
                builder: (context, constraints) {
                  final tiles = packSideBoards(
                    constraints.biggest,
                    tabIds.length + (drop == null ? 0 : 1),
                    video: shown,
                  );
                  Widget at(Rect rect, Key key, Widget child) =>
                      Positioned.fromRect(key: key, rect: rect, child: child);
                  return Stack(
                    children: [
                      for (var i = 0; i < tiles.boards.length; i++)
                        if (i < tabIds.length)
                          at(
                            tiles.boards[i],
                            ValueKey(tabIds[i]),
                            _SideBoardCard(tabId: tabIds[i]),
                          )
                        else
                          at(
                            tiles.boards[i],
                            const ValueKey('side-boards-drop'),
                            _DropSlot(drop: drop!),
                          ),
                      if (video != null)
                        at(
                          tiles.video ?? const Rect.fromLTWH(0, 0, 320, 240),
                          const ValueKey('side-boards-video'),
                          // Out of sight it stays in place: a player that
                          // leaves the page starts over.
                          Offstage(
                            offstage: tiles.video == null,
                            child: video(tiles.video?.height),
                          ),
                        ),
                    ],
                  );
                },
              ),
        ),
      ),
    );
  }
}

/// Owns whether the stream shows. One player serves the whole screen, so the
/// stream plays on while another board becomes the active one.
class _SideVideoScope extends ConsumerStatefulWidget {
  const _SideVideoScope({required this.source, required this.builder});

  final SideVideoSource? source;
  final Widget Function(Widget Function(double? height)? video, bool shown)
  builder;

  @override
  ConsumerState<_SideVideoScope> createState() => _SideVideoScopeState();
}

class _SideVideoScopeState extends ConsumerState<_SideVideoScope> {
  String? _event;
  bool _available = false;
  SideVideoSource? _source;
  late final StateController<VoidCallback?> _show = ref.read(
    sideVideoShowProvider.notifier,
  );

  void _offer(bool closed) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (closed == (_show.state != null)) return;
      _show.state = closed ? () => _remember(true) : null;
    });
  }

  void _remember(bool visible) {
    final event = _source?.storageId;
    if (event == null) return;
    unawaited(
      ref
          .read(broadcastVideoVisibilityProvider(event).notifier)
          .remember(visible),
    );
  }

  @override
  void dispose() {
    final show = _show;
    scheduleMicrotask(() {
      if (show.mounted) show.state = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Between two active boards the source is missing for a frame: the
    // player stays.
    final source = _source = widget.source ?? _source;
    if (source == null) return widget.builder(null, false);
    if (_event != source.scopeKey) {
      _event = source.scopeKey;
      _available = false;
    }
    final wanted =
        ref
            .watch(broadcastVideoVisibilityProvider(source.storageId))
            .valueOrNull ??
        false;
    final shown = _available && wanted;
    _offer(_available && !wanted);
    return widget.builder(
      (height) => ClipRRect(
        borderRadius: BorderRadius.circular(shown ? 12 : 0),
        child: ColoredBox(
          color: context.chessColors.panel,
          child: Center(
            child: source.build(
              maxPlayerHeight:
                  height == null ? null : height - sideVideoBarHeight,
              shown: shown,
              onClose: () => _remember(false),
              onAvailable: (available) {
                if (mounted && available != _available) {
                  setState(() => _available = available);
                }
              },
            ),
          ),
        ),
      ),
      shown,
    );
  }
}

/// The place the dragged game will take, in the size of its card.
class _DropSlot extends StatelessWidget {
  const _DropSlot({required this.drop});

  final BoardDropPreview drop;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color:
            drop.lit
                ? Color.alphaBlend(
                  colors.accent.withValues(alpha: 0.16),
                  colors.panel,
                )
                : colors.hover,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        drop.label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: drop.lit ? colors.foreground : colors.secondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
      ),
    );
  }
}

enum _OwnBoardAction { open, moveToOwnTab, remove }

/// One board beside the active one: the game card every list uses. Its Board
/// tab stays mounted and already follows the game, so the card reads what
/// that tab receives and starts no reading of its own.
class _SideBoardCard extends ConsumerStatefulWidget {
  const _SideBoardCard({required this.tabId});

  final String tabId;

  @override
  ConsumerState<_SideBoardCard> createState() => _SideBoardCardState();
}

class _SideBoardCardState extends ConsumerState<_SideBoardCard> {
  bool _closing = false;
  String? _pgn;
  String? _finalFen;

  void _activate() => ref.read(desktopTabsProvider.notifier).pick(widget.tabId);

  void _moveToOwnTab() =>
      ref.read(boardSplitProvider.notifier).remove(widget.tabId);

  Future<void> _remove() async {
    if (_closing) return;
    final id = widget.tabId;
    if (boardTabHasUnsavedAnalysis(tabId: id, read: ref.read)) {
      _closing = true;
      final confirmed = await confirmDiscardBoardAnalysis(
        context,
      ).whenComplete(() => _closing = false);
      if (!mounted || !confirmed) return;
    }
    ref.read(desktopTabsProvider.notifier).close(id);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.tabId;
    final args = ref.watch(
      boardTabGameArgsByTabIdProvider.select((byTab) => byTab[id]),
    );
    final gameId = args?.gameId;
    final live = gameId == null ? null : ref.watch(baseGameProvider(gameId));
    final game = live ?? args?.sourceGame;
    final Widget card;
    if (args != null && game != null) {
      // The tab can hold the moves of a finished game whose row has none.
      final hasMoves = pgnHasMoves(game.pgn);
      card = LiveDesktopGameCard(
        game: hasMoves ? game : game.copyWith(pgn: args.pgn),
        tournamentTitle: args.tournamentTitle,
        layout: DesktopCardLayout.grid,
        viewSource: args.viewSource,
        accessContext: args.accessContext,
        streamingEnabled: false,
        onTap: _activate,
        onRemove: () => unawaited(_remove()),
        onMoveToOwnTab: _moveToOwnTab,
      );
    } else {
      card = DesktopGameCard(
        data: _ownBoard(id, args),
        layout: DesktopCardLayout.grid,
        allowStockfishFallback: false,
        onTap: _activate,
        onRemove: () => unawaited(_remove()),
        onContextMenu: (position) => unawaited(_showMenu(position)),
      );
    }
    final label =
        args == null || (args.whiteName.isEmpty && args.blackName.isEmpty)
            ? _title(id)
            : gameDragLabel(args.whiteName, args.blackName);
    return BoardTabDragSource(
      payload: BoardTabDragPayload(tabId: id, label: label, fromSide: true),
      child: card,
    );
  }

  String _title(String id) => ref.watch(
    desktopTabsProvider.select(
      (state) =>
          state.tabs.where((tab) => tab.id == id).firstOrNull?.title ?? 'Board',
    ),
  );

  /// A board with no broadcast behind it: a game from a database shows how
  /// it ended, an analysis board the position it was left at.
  GameCardData _ownBoard(String id, BoardTabGameArgs? args) {
    final preview = ref.watch(
      boardTabWatchPreviewProvider.select((byTab) => byTab[id]),
    );
    final fen = ref.watch(boardTabFenProvider.select((byTab) => byTab[id]));
    if (_pgn != args?.pgn) {
      _pgn = args?.pgn;
      _finalFen =
          pgnHasMoves(_pgn) ? resolveFinalPositionFromPgn(_pgn!)?.fen : null;
    }
    return GameCardData(
      id: args?.gameListSelectedId ?? id,
      title: _title(id),
      whiteName: args?.whiteName ?? 'White',
      blackName: args?.blackName ?? 'Black',
      whiteFederation: args?.whiteFederation ?? '',
      blackFederation: args?.blackFederation ?? '',
      whiteTitle: args?.whiteTitle ?? '',
      blackTitle: args?.blackTitle ?? '',
      whiteRating: args?.whiteRating ?? 0,
      blackRating: args?.blackRating ?? 0,
      whiteFideId: args?.whiteFideId,
      blackFideId: args?.blackFideId,
      fen: _finalFen ?? fen ?? args?.fenSeed,
      lastMove: _finalFen == null ? preview?.lastMove?.uci : null,
      status: switch (preview?.result) {
        '1-0' => GameStatus.whiteWins,
        '0-1' => GameStatus.blackWins,
        '1/2-1/2' => GameStatus.draw,
        _ => GameStatus.unknown,
      },
      hasStarted: true,
    );
  }

  Future<void> _showMenu(Offset position) async {
    final picked = await showDesktopContextMenu<_OwnBoardAction>(
      context: context,
      position: position,
      entries: const [
        DesktopContextMenuItem(
          value: _OwnBoardAction.open,
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
        ),
        DesktopContextMenuItem(
          value: _OwnBoardAction.moveToOwnTab,
          icon: Icons.add_to_photos_outlined,
          label: 'Move to its own tab',
        ),
        DesktopContextMenuItem(
          value: _OwnBoardAction.remove,
          icon: Icons.close_rounded,
          label: 'Remove from this screen',
        ),
      ],
    );
    if (!mounted) return;
    switch (picked) {
      case _OwnBoardAction.open:
        _activate();
      case _OwnBoardAction.moveToOwnTab:
        _moveToOwnTab();
      case _OwnBoardAction.remove:
        await _remove();
      case null:
        break;
    }
  }
}
