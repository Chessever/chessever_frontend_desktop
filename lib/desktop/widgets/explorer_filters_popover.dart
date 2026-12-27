import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_explorer_filters.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/explorer_filter_scope.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/theme/app_theme.dart';

/// "Filters" trigger button + popover. Replaces the always-visible filter
/// rail in the opening-explorer games column — users only see the chrome
/// when they ask for it (#461 Trello feedback).
///
/// The button surfaces an active-count badge so it never lies about state:
/// even with the popover closed, the user can tell at a glance whether any
/// filter is in effect.
class ExplorerFiltersPopoverButton extends ConsumerStatefulWidget {
  const ExplorerFiltersPopoverButton({
    super.key,
    this.compact = false,
    this.boardToolbar = false,
    this.scopedPlayer,
  });

  final bool compact;
  final bool boardToolbar;
  final GamebasePlayer? scopedPlayer;

  @override
  ConsumerState<ExplorerFiltersPopoverButton> createState() =>
      _ExplorerFiltersPopoverButtonState();
}

class _ExplorerFiltersPopoverButtonState
    extends ConsumerState<ExplorerFiltersPopoverButton>
    with SingleTickerProviderStateMixin {
  late final FPopoverController _controller = FPopoverController(vsync: this);
  bool _hovered = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _boardToolbarTrigger(int activeCount) {
    final tooltip =
        activeCount > 0 ? 'Filters · $activeCount active' : 'Filters';
    return DesktopTooltip(
      message: tooltip,
      child: FTappable(
        onPress: _controller.toggle,
        semanticsLabel: tooltip,
        builder: (context, states, _) {
          final focused = states.contains(WidgetState.focused);
          final hovered = states.contains(WidgetState.hovered);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              border:
                  focused
                      ? Border.all(color: context.chessColors.accent)
                      : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 21,
                  color:
                      activeCount > 0
                          ? context.chessColors.accent
                          : hovered || focused
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                ),
                if (activeCount > 0)
                  Positioned(
                    top: 3,
                    right: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.chessColors.accent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(
                          '$activeCount',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: context.chessColors.background,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gamebaseExplorerProvider);
    final filters =
        widget.scopedPlayer == null
            ? state.filters
            : sanitizeBuildTreeExplorerFilters(
              state.filters,
              widget.scopedPlayer!,
            );
    final activeCount = explorerActiveFilterCount(filters, widget.scopedPlayer);
    final hasActive = activeCount > 0;

    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        popoverBuilder:
            (context, _) => SizedBox(
              width: 360,
              height: 560,
              child: ColoredBox(
                color: context.chessColors.panel,
                child: DesktopExplorerFilters(
                  scopedPlayer: widget.scopedPlayer,
                ),
              ),
            ),
        child:
            widget.boardToolbar
                ? _boardToolbarTrigger(activeCount)
                : DesktopTooltip(
                  message:
                      hasActive ? 'Filters · $activeCount active' : 'Filters',
                  child: ClickCursor(
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _hovered = true),
                      onExit: (_) => setState(() => _hovered = false),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _controller.toggle,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color:
                                hasActive
                                    ? context.chessColors.accent.withValues(
                                      alpha: 0.12,
                                    )
                                    : (_hovered
                                        ? context.chessColors.hover
                                        : Colors.transparent),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color:
                                  hasActive
                                      ? context.chessColors.accent.withValues(
                                        alpha: 0.45,
                                      )
                                      : (_hovered
                                          ? context.chessColors.foreground
                                              .withValues(alpha: 0.18)
                                          : context.chessColors.divider),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                size: widget.compact ? 20 : 13,
                                color:
                                    hasActive
                                        ? context.chessColors.accent
                                        : context.chessColors.secondary,
                              ),
                              if (!widget.compact) ...[
                                const SizedBox(width: 6),
                                Text(
                                  'Filters',
                                  style: TextStyle(
                                    color:
                                        hasActive
                                            ? context.chessColors.foreground
                                            : context.chessColors.secondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                              if (hasActive) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.chessColors.accent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '$activeCount',
                                    style: TextStyle(
                                      color: context.chessColors.background,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
      ),
    );
  }
}
