import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/theme/app_theme.dart';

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

/// Keeps the board and analysis together on phones, with auxiliary actions in
/// the analysis footer.
class CompactBoardWorkspace extends StatefulWidget {
  const CompactBoardWorkspace({
    super.key,
    required this.board,
    required this.moves,
    this.gameId,
    this.games,
    this.buildVideo,
    this.tools,
  });

  final String? gameId;
  final Widget board;
  final Widget moves;
  final Widget? games;
  final CompactBoardVideoBuilder? buildVideo;
  final Widget? tools;

  /// Null outside the phone workspace, where the desktop toolbar owns its layout.
  static List<Widget>? footerActionsOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_CompactBoardFooter>()
          ?.actions;

  @override
  State<CompactBoardWorkspace> createState() => _CompactBoardWorkspaceState();
}

class _CompactBoardWorkspaceState extends State<CompactBoardWorkspace> {
  _Surface _selected = _Surface.game;
  bool _videoAvailable = false;
  bool _openedGames = false;

  @override
  void didUpdateWidget(covariant CompactBoardWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  Widget _surface(_Surface surface, Widget? child) {
    final selected = _selected == surface;
    return TickerMode(
      enabled: selected,
      child: ExcludeFocus(
        excluding: !selected,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }

  Widget _auxiliaryPage(String title, Widget child) => ColoredBox(
    color: kBackgroundColor,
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
    final buildVideo = widget.buildVideo;
    final games = widget.games;
    final tools = widget.tools;
    return IndexedStack(
      sizing: StackFit.expand,
      index: _selected.index,
      children: [
        _surface(
          _Surface.game,
          _CompactBoardFooter(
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
              builder:
                  (context, constraints) => Flex(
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
                  ),
            ),
          ),
        ),
        _surface(
          _Surface.games,
          _openedGames && games != null ? _auxiliaryPage('Games', games) : null,
        ),
        _surface(
          _Surface.watch,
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
        _surface(
          _Surface.tools,
          tools == null ? null : _auxiliaryPage('Tools', tools),
        ),
      ],
    );
  }
}

class _CompactBoardFooter extends InheritedWidget {
  const _CompactBoardFooter({required this.actions, required super.child});

  final List<Widget> actions;

  @override
  bool updateShouldNotify(_CompactBoardFooter oldWidget) =>
      actions != oldWidget.actions;
}

/// Lays out the board and its optional controls within the board column.
class BoardSurfaceLayout extends StatelessWidget {
  const BoardSurfaceLayout({
    super.key,
    required this.compact,
    required this.board,
    required this.navigation,
  });

  final bool compact;
  final Widget board;
  final Widget? navigation;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Flexible(fit: compact ? FlexFit.loose : FlexFit.tight, child: board),
        if (navigation != null) navigation!,
      ],
    );
  }
}
