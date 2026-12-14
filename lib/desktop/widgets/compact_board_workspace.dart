import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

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

enum _Section {
  board('Board', Icons.grid_on_rounded),
  moves('Moves', Icons.format_list_numbered_rounded),
  games('Games', Icons.view_list_rounded),
  watch('Watch', Icons.videocam_outlined),
  tools('Tools', Icons.tune_rounded);

  const _Section(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Gives each part of a game the full phone width without a resizable split.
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

  @override
  State<CompactBoardWorkspace> createState() => _CompactBoardWorkspaceState();
}

class _CompactBoardWorkspaceState extends State<CompactBoardWorkspace> {
  _Section _selected = _Section.board;
  bool _videoAvailable = false;
  bool _openedGames = false;

  @override
  void didUpdateWidget(covariant CompactBoardWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Picking another game in the source rail brings its board into view.
    if (_selected == _Section.games &&
        (widget.games == null || widget.gameId != oldWidget.gameId)) {
      _selected = _Section.board;
    }
  }

  void _select(_Section section) {
    if (_selected == section) return;
    setState(() {
      _selected = section;
      if (section == _Section.games) _openedGames = true;
    });
  }

  void _setVideoAvailable(bool available) {
    if (!mounted || _videoAvailable == available) return;
    setState(() {
      _videoAvailable = available;
      if (!available && _selected == _Section.watch) {
        _selected = _Section.board;
      }
    });
  }

  Widget _surface(_Section section, Widget? child) {
    final selected = _selected == section;
    return TickerMode(
      enabled: selected,
      child: ExcludeFocus(
        excluding: !selected,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWideCompactBoardLayout(context);
    final buildVideo = widget.buildVideo;
    final sections = [
      _Section.board,
      _Section.moves,
      if (widget.games != null) _Section.games,
      if (_videoAvailable) _Section.watch,
      if (widget.tools != null) _Section.tools,
    ];

    Widget navigationButton(_Section section) => _WorkspaceSectionButton(
      key: ValueKey('compact-board-${section.name}'),
      section: section,
      selected: _selected == section,
      onPress: () => _select(section),
    );

    return Flex(
      direction: wide ? Axis.horizontal : Axis.vertical,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child:
              wide
                  ? SizedBox(
                    width: 88,
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        spacing: 4,
                        children: sections.map(navigationButton).toList(),
                      ),
                    ),
                  )
                  : Row(
                    spacing: 4,
                    children: [
                      for (final section in sections)
                        Expanded(child: navigationButton(section)),
                    ],
                  ),
        ),
        Expanded(
          child: IndexedStack(
            sizing: StackFit.expand,
            index: _selected.index,
            children: [
              _surface(_Section.board, widget.board),
              _surface(_Section.moves, widget.moves),
              _surface(_Section.games, _openedGames ? widget.games : null),
              _surface(
                _Section.watch,
                buildVideo == null
                    ? null
                    : SingleChildScrollView(
                      primary: false,
                      child: buildVideo(
                        _selected == _Section.watch,
                        () => _select(_Section.board),
                        _setVideoAvailable,
                      ),
                    ),
              ),
              _surface(_Section.tools, widget.tools),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkspaceSectionButton extends StatelessWidget {
  const _WorkspaceSectionButton({
    super.key,
    required this.section,
    required this.selected,
    required this.onPress,
  });

  final _Section section;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: FTheme(
      data: FThemes.zinc.dark,
      child: FTappable(
        onPress: onPress,
        semanticsLabel: section.label,
        style: (style) => style.copyWith(motion: (_) => FTappableMotion.none),
        builder: (context, states, _) {
          final active =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused) ||
              states.contains(WidgetState.pressed);
          final ink = selected ? kPrimaryColor : kWhiteColor70;
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color:
                  selected
                      ? kPrimaryColor.withValues(alpha: active ? .16 : .10)
                      : active
                      ? kBlack3Color
                      : Colors.transparent,
              border:
                  selected
                      ? Border.all(color: kPrimaryColor.withValues(alpha: .35))
                      : null,
            ),
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(section.icon, size: 15, color: ink),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      section.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// Keeps move controls alongside the square on a short, wide phone.
class BoardSurfaceLayout extends StatelessWidget {
  const BoardSurfaceLayout({
    super.key,
    required this.compact,
    required this.board,
    required this.navigation,
    this.sideNavigation = true,
  });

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
    return Column(
      // Compact boards size to their content: the phone game view scrolls
      // under them and must not get a viewport-tall gap.
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Flexible(fit: compact ? FlexFit.loose : FlexFit.tight, child: board),
        if (controls != null) controls,
      ],
    );
  }
}
