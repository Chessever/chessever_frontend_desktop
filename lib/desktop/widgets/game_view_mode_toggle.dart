import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// Compact / List / Grid switcher used wherever desktop renders game cards
/// (Library cards body, Countrymen, Tournament games view).
///
/// All three buttons write to `boardSettingsProviderNew` via
/// `setGamesListViewModeIndex`, which is the same persisted record mobile
/// reads — so changing layout here propagates to every other game-card
/// surface and survives across launches.
class GameViewModeToggle extends ConsumerWidget {
  const GameViewModeToggle({
    super.key,
    this.showSelectedState = true,
    this.onSelected,
    this.buttonSize = 28,
    this.segmented = false,
  });

  /// Drawn as one segmented control (its [buttonSize] is then the
  /// control's height), for a page toolbar row of segmented controls.
  final bool segmented;

  /// Allows a parent with an additional mutually-exclusive view to suppress
  /// these three selected states while that other view is active.
  final bool showSelectedState;

  final ValueChanged<GamesListViewMode>? onSelected;

  /// Square size of each mode button.
  ///
  /// The compact 28px default suits dense game toolbars. Pass 38px when the
  /// switcher sits beside the full-height controls in a pane header.
  final double buttonSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presentation = SignedOutEventsPresentationScope.maybeOf(context);
    final mode =
        presentation != null
            ? presentation.data?.viewMode ?? GamesListViewMode.chessBoardGrid
            : ref.watch(gamesListViewModeProvider);
    void select(GamesListViewMode next) {
      if (presentation != null) return;
      ref
          .read(boardSettingsProviderNew.notifier)
          .setGamesListViewModeIndex(next.index);
      onSelected?.call(next);
    }

    if (segmented) {
      // One segmented control of three icons, like the toolbar row's tabs.
      Widget option(GamesListViewMode value, IconData icon, String label) =>
          DesktopSegmentIconButton(
            icon: icon,
            label: label,
            framed: false,
            toggle: true,
            selected: showSelectedState && mode == value,
            onPress: () => select(value),
          );
      return DesktopSegmentFrame(
        height: buttonSize,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            option(
              GamesListViewMode.gamesCard,
              Icons.view_agenda_outlined,
              'Card view',
            ),
            option(
              GamesListViewMode.chessBoard,
              Icons.view_list_rounded,
              'List view',
            ),
            option(
              GamesListViewMode.chessBoardGrid,
              Icons.grid_view_rounded,
              'Grid view',
            ),
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ToggleButton(
          icon: Icons.view_agenda_outlined,
          tooltip: 'Card view',
          selected: showSelectedState && mode == GamesListViewMode.gamesCard,
          onTap: () => select(GamesListViewMode.gamesCard),
          size: buttonSize,
        ),
        const SizedBox(width: 4),
        _ToggleButton(
          icon: Icons.view_list_rounded,
          tooltip: 'List view',
          selected: showSelectedState && mode == GamesListViewMode.chessBoard,
          onTap: () => select(GamesListViewMode.chessBoard),
          size: buttonSize,
        ),
        const SizedBox(width: 4),
        _ToggleButton(
          icon: Icons.grid_view_rounded,
          tooltip: 'Grid view',
          selected:
              showSelectedState && mode == GamesListViewMode.chessBoardGrid,
          onTap: () => select(GamesListViewMode.chessBoardGrid),
          size: buttonSize,
        ),
      ],
    );
  }
}

class _ToggleButton extends StatefulWidget {
  const _ToggleButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    required this.size,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  State<_ToggleButton> createState() => _ToggleButtonState();
}

class _ToggleButtonState extends State<_ToggleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          // forui-backed tooltip — Material's Tooltip leaks tickers under
          // RawTooltip's SingleTickerProviderStateMixin when the chip is
          // reparented (tab swap). DesktopTooltip wraps FTooltip so the
          // assert never fires. See CLAUDE.md §3.
          child: DesktopTooltip(
            message: widget.tooltip,
            // Unboxed, like the rest of the list chrome: no tile or edge
            // around the glyph. Ink alone carries the state: cyan when
            // selected, white on hover, dimmed at rest. The square stays as
            // the hit target only.
            child: SizedBox.square(
              dimension: widget.size,
              child: Center(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    end:
                        selected
                            ? context.chessColors.accent
                            : (_hovered
                                ? context.chessColors.foreground
                                : context.chessColors.secondary),
                  ),
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  builder:
                      (context, color, _) => Icon(
                        widget.icon,
                        size: widget.size >= 34 ? 18 : 16,
                        color: color,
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
