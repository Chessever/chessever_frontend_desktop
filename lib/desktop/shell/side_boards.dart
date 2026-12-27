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
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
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
const double _padding = 8;

/// How much of the next row shows when the cards do not all fit, so it is
/// plain that they scroll.
const double _peek = 24;

/// Where the cards stand, decided from the right rail's size alone.
@visibleForTesting
({int columns, double extent, bool beside}) sideBoardsLayout(
  Size size,
  int count,
) {
  // Too low for cards above the moves (the stacked layout of a small
  // window): one column at the side.
  if (size.height < 560 && size.width >= 520) {
    return (columns: 1, extent: math.min(210, size.width * .34), beside: true);
  }
  final width = size.width - 2 * _padding;
  double cell(int columns) => (width - (columns - 1) * _gap) / columns;
  double row(int columns) => desktopBoardCardHeight(cell(columns));
  var columns = math.max(2, (width / 270).floor());
  // Three boards next to each other beat a third one out of sight.
  if (count > columns && cell(columns + 1) >= 144) columns++;
  // The moves and the engine keep the larger part of the rail.
  while (row(columns) > size.height * .4 && cell(columns + 1) >= 150) {
    columns++;
  }
  final rows = math.max(1, (count / columns).ceil());
  final wanted = rows * row(columns) + (rows - 1) * _gap;
  final most = math.max(
    row(columns) + (rows > 1 ? _gap + _peek : 0),
    size.height - 620,
  );
  return (
    columns: columns,
    extent: 2 * _padding + math.min(wanted, most),
    beside: false,
  );
}

/// The active board's right rail with the other boards of its screen above
/// it. With one board on screen this is the rail alone.
class SideBoards extends ConsumerWidget {
  const SideBoards({super.key, required this.tabId, required this.rail});

  final String? tabId;
  final Widget rail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = tabId;
    final group = ref.watch(
      visibleBoardSplitProvider.select(
        (group) => group?.mainTabId == id ? group : null,
      ),
    );
    final drop = ref.watch(
      boardDropPreviewProvider.select(
        (drop) => drop?.targetTabId == id ? drop : null,
      ),
    );
    final tabIds = group?.watchedTabIds.toList(growable: false) ?? const [];
    final count = tabIds.length + (drop == null ? 0 : 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = sideBoardsLayout(constraints.biggest, count);
        final beside = count > 0 && layout.beside;
        // The rail keeps its place in the tree, and with it its scroll
        // position, whether or not cards stand above it.
        return Flex(
          direction: beside ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (count > 0)
              SizedBox(
                key: const ValueKey('side-boards'),
                width: beside ? layout.extent : null,
                height: beside ? null : layout.extent,
                child: _Cards(
                  storageId: group?.id ?? 'drop',
                  tabIds: tabIds,
                  drop: drop,
                  columns: layout.columns,
                ),
              ),
            Expanded(key: const ValueKey('side-boards-rail'), child: rail),
          ],
        );
      },
    );
  }
}

class _Cards extends StatefulWidget {
  const _Cards({
    required this.storageId,
    required this.tabIds,
    required this.drop,
    required this.columns,
  });

  final String storageId;
  final List<String> tabIds;
  final BoardDropPreview? drop;
  final int columns;

  @override
  State<_Cards> createState() => _CardsState();
}

class _CardsState extends State<_Cards> {
  final _controller = DesktopScrollController();

  @override
  void didUpdateWidget(_Cards oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new card lands after the last one: show that place, then the card.
    final appeared = oldWidget.drop == null && widget.drop != null;
    if (appeared || widget.tabIds.length > oldWidget.tabIds.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        _controller.jumpTo(_controller.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drop = widget.drop;
    final tabIds = widget.tabIds;
    return GridView.builder(
      key: PageStorageKey<String>('side-boards:${widget.storageId}'),
      controller: _controller,
      padding: const EdgeInsets.all(_padding),
      gridDelegate: DesktopBoardCardGridDelegate(
        crossAxisCount: widget.columns,
        spacing: _gap,
      ),
      itemCount: tabIds.length + (drop == null ? 0 : 1),
      itemBuilder:
          (context, index) =>
              index < tabIds.length
                  ? _SideBoardCard(
                    key: ValueKey(tabIds[index]),
                    tabId: tabIds[index],
                  )
                  : _DropSlot(drop: drop!),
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
                  colors.accent.withValues(alpha: 0.24),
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
  const _SideBoardCard({super.key, required this.tabId});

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
