import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/multi_board_strip.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';

typedef CompactBoardVideoBuilder =
    Widget Function(
      bool selected,
      VoidCallback onClose,
      ValueChanged<bool> onAvailabilityChanged,
    );

bool isWideCompactBoardLayout(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.height < 500 && size.width >= 500 && size.aspectRatio > 1.3;
}

enum _Surface { game, games, watch, tools }

/// Keeps the board and analysis together on phones.
class CompactBoardWorkspace extends StatefulWidget {
  const CompactBoardWorkspace({
    super.key,
    required this.board,
    required this.moves,
    this.pageScrollController,
    this.gameId,
    this.games,
    this.buildVideo,
    this.onAddVideo,
    this.watchTrigger,
    this.tools,
  });

  final String? gameId;
  final Widget board;
  final Widget moves;

  /// The portrait game scrolls as one page when its caller supplies a controller.
  final ScrollController? pageScrollController;
  final Widget? games;
  final CompactBoardVideoBuilder? buildVideo;
  final VoidCallback? onAddVideo;
  final ValueListenable<int>? watchTrigger;
  final Widget? tools;

  /// Null outside the phone workspace, where the desktop toolbar owns its layout.
  static List<Widget>? footerActionsOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_CompactBoardFooter>()
          ?.actions;

  static bool usesPageScrollOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_CompactBoardFooter>()
          ?.pageScroll ??
      false;

  @override
  State<CompactBoardWorkspace> createState() => _CompactBoardWorkspaceState();
}

class _CompactBoardWorkspaceState extends State<CompactBoardWorkspace> {
  _Surface _selected = _Surface.game;
  bool _videoAvailable = false;
  bool _openedGames = false;

  @override
  void initState() {
    super.initState();
    widget.watchTrigger?.addListener(_onWatchTriggered);
  }

  void _onWatchTriggered() {
    if (!mounted || widget.buildVideo == null) return;
    _select(_Surface.watch);
  }

  @override
  void dispose() {
    widget.watchTrigger?.removeListener(_onWatchTriggered);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CompactBoardWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.watchTrigger != widget.watchTrigger) {
      oldWidget.watchTrigger?.removeListener(_onWatchTriggered);
      widget.watchTrigger?.addListener(_onWatchTriggered);
    }
    if (widget.gameId != oldWidget.gameId &&
        widget.pageScrollController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || isWideCompactBoardLayout(context)) return;
        final controller = widget.pageScrollController;
        if (controller != null && controller.hasClients) {
          controller.jumpTo(0);
        }
      });
    }
    if ((_selected == _Surface.games &&
            (widget.games == null || widget.gameId != oldWidget.gameId)) ||
        (_selected == _Surface.tools && widget.tools == null) ||
        (_selected == _Surface.watch && widget.buildVideo == null)) {
      _selected = _Surface.game;
    }
  }

  void _select(_Surface surface) {
    setState(() {
      _selected = surface;
      if (surface == _Surface.games) _openedGames = true;
    });
  }

  void _showGame() => _select(_Surface.game);

  void _setVideoAvailable(bool available) {
    if (!mounted || _videoAvailable == available) return;
    setState(() {
      _videoAvailable = available;
      if (!available && _selected == _Surface.watch) {
        _selected = _Surface.game;
      }
    });
  }

  Widget _surface(Widget? child) => child ?? const SizedBox.shrink();

  Widget _auxiliaryPage(String title, Widget child) => ColoredBox(
    color: context.chessColors.background,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DesktopHeaderIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to game',
              onPress: _showGame,
            ),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        Expanded(child: child),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = isWideCompactBoardLayout(context);
    final pageScroll = !wide && widget.pageScrollController != null;
    final buildVideo = widget.buildVideo;
    final games = widget.games;
    final tools = widget.tools;
    return PersistentIndexedStack(
      sizing: StackFit.expand,
      index: _selected.index,
      children: [
        _surface(
          _CompactBoardFooter(
            pageScroll: pageScroll,
            actions: [
              if (games != null)
                DesktopHeaderIconButton(
                  key: const ValueKey('compact-board-games'),
                  icon: Icons.view_list_rounded,
                  tooltip: 'Games',
                  onPress: () => _select(_Surface.games),
                ),
              if (buildVideo != null && _videoAvailable)
                DesktopHeaderIconButton(
                  key: const ValueKey('compact-board-watch'),
                  icon: Icons.videocam_outlined,
                  tooltip: 'Watch',
                  onPress: () => _select(_Surface.watch),
                )
              else if (widget.onAddVideo != null)
                DesktopHeaderIconButton(
                  key: const ValueKey('compact-board-add-video'),
                  icon: Icons.video_call_outlined,
                  tooltip: 'Add stream or analysis video',
                  onPress: widget.onAddVideo,
                ),
              if (tools != null)
                DesktopHeaderIconButton(
                  key: const ValueKey('compact-board-tools'),
                  icon: Icons.tune_rounded,
                  tooltip: 'Tools',
                  onPress: () => _select(_Surface.tools),
                ),
            ],
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (pageScroll) {
                  return SingleChildScrollView(
                    key: const PageStorageKey('compact-game-page'),
                    controller: widget.pageScrollController,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: constraints.maxWidth + 160,
                          ),
                          child: widget.board,
                        ),
                        widget.moves,
                      ],
                    ),
                  );
                }
                return Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      flex: wide ? 1 : 0,
                      fit: wide ? FlexFit.tight : FlexFit.loose,
                      child: ConstrainedBox(
                        // Reserve room for analysis below the board in portrait.
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight * (wide ? 1 : .6),
                        ),
                        child: widget.board,
                      ),
                    ),
                    Expanded(child: widget.moves),
                  ],
                );
              },
            ),
          ),
        ),
        _surface(
          _openedGames && games != null ? _auxiliaryPage('Games', games) : null,
        ),
        _surface(
          buildVideo == null
              ? null
              : _auxiliaryPage(
                'Watch',
                SingleChildScrollView(
                  primary: false,
                  child: buildVideo(
                    _selected == _Surface.watch,
                    _showGame,
                    _setVideoAvailable,
                  ),
                ),
              ),
        ),
        _surface(tools == null ? null : _auxiliaryPage('Tools', tools)),
      ],
    );
  }
}

class _CompactBoardFooter extends InheritedWidget {
  const _CompactBoardFooter({
    required this.actions,
    required this.pageScroll,
    required super.child,
  });

  final List<Widget> actions;
  final bool pageScroll;

  @override
  bool updateShouldNotify(_CompactBoardFooter oldWidget) =>
      actions != oldWidget.actions || pageScroll != oldWidget.pageScroll;
}

/// Lays out the board and its optional controls within the board column.
class BoardSurfaceLayout extends StatelessWidget {
  const BoardSurfaceLayout({
    super.key,
    required this.compact,
    required this.board,
    required this.navigation,
    this.sideNavigation = true,
    this.hugsBoard = false,
    this.onSurroundSecondaryTap,
  });

  /// The navigation stands right under the board, and both together in the
  /// middle of the height, instead of at the bottom of the column.
  final bool hugsBoard;

  /// Called on a secondary tap in the empty area around the centered board.
  final VoidCallback? onSurroundSecondaryTap;

  final bool compact;
  final Widget board;
  final Widget? navigation;

  /// Whether a short, wide phone moves [navigation] beside the board. The
  /// phone game view keeps its move controls in its own bar instead.
  final bool sideNavigation;

  @override
  Widget build(BuildContext context) {
    final controls = navigation;
    if (compact &&
        sideNavigation &&
        controls != null &&
        isWideCompactBoardLayout(context)) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: board),
          SizedBox(width: 168, child: Center(child: controls)),
          const SizedBox(width: 8),
        ],
      );
    }
    if (hugsBoard && controls != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxHeight - MultiBoardStrip.height;
          final column = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // A board as wide as the column, with its two player rows.
              Flexible(
                child: SizedBox(
                  height: math.max(
                    0,
                    math.min(room, constraints.maxWidth + 16),
                  ),
                  child: board,
                ),
              ),
              if (onSurroundSecondaryTap != null)
                Listener(behavior: HitTestBehavior.opaque, child: controls)
              else
                controls,
            ],
          );
          if (onSurroundSecondaryTap == null) return column;
          return Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onSecondaryTapUp: (_) => onSurroundSecondaryTap!(),
                ),
              ),
              column,
            ],
          );
        },
      );
    }
    return Column(
      // Compact boards size to their content: the phone game view scrolls
      // under them and must not get a viewport-tall gap.
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Flexible(fit: compact ? FlexFit.loose : FlexFit.tight, child: board),
        if (navigation != null) navigation!,
      ],
    );
  }
}
