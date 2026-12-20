import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/screens/gamebase/models/gamebase_game.dart'
    show TimeControl;
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/desktop/widgets/explorer_filter_scope.dart';
import 'package:chessever/desktop/widgets/explorer_filters_popover.dart';
import 'package:chessever/theme/app_theme.dart';

/// Quick-filter strip used at the bottom of explorer surfaces.
///
/// The rail intentionally exposes the fast, discrete filter surface inline:
/// level brackets, time controls, result, format, and player color. The
/// advanced popover remains available at the end for range/player/sort fields
/// that need more room than a one-row bottom rail can provide.
///
/// Used by both the dedicated `OpeningExplorerPane` and the right-rail
/// Explorer tab inside the Board pane.
class ExplorerFilterBar extends ConsumerWidget {
  const ExplorerFilterBar({super.key, this.compact = false, this.scopedPlayer});

  /// When true, drops chip labels for the time-control row to fit very
  /// narrow rails (the icon stays). Level brackets always stay as text.
  final bool compact;

  /// Non-null only for bounded Explorer scopes such as player Build Tree,
  /// where the scoped player is pinned into the popover's player filter.
  /// Whole Database Explorer leaves it null and filters freely.
  final GamebasePlayer? scopedPlayer;

  static const _timeControls = <_TimeControlChip>[
    _TimeControlChip(
      value: TimeControl.classical,
      label: 'Classical',
      icon: Icons.schedule_rounded,
    ),
    _TimeControlChip(
      value: TimeControl.rapid,
      label: 'Rapid',
      icon: Icons.bolt_outlined,
    ),
    _TimeControlChip(
      value: TimeControl.blitz,
      label: 'Blitz',
      icon: Icons.flash_on_rounded,
    ),
    _TimeControlChip(
      value: TimeControl.bullet,
      label: 'Bullet',
      icon: Icons.electric_bolt_rounded,
    ),
    _TimeControlChip(
      value: TimeControl.ultrabullet,
      label: 'Ultrabullet',
      icon: Icons.offline_bolt_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(
      gamebaseExplorerProvider.select((s) => s.filters),
    );
    final notifier = ref.read(gamebaseExplorerProvider.notifier);
    final isBuildTreeScope = scopedPlayer != null;
    final scopedFilters =
        isBuildTreeScope
            ? sanitizeBuildTreeExplorerFilters(filters, scopedPlayer!)
            : filters;
    if (isBuildTreeScope && scopedFilters != filters) {
      Future.microtask(() {
        ref
            .read(gamebaseExplorerProvider.notifier)
            .updateFilters(scopedFilters);
      });
    }
    final selectedTitle = gamebasePlayerTitleForMinRating(
      scopedFilters.minRating,
    );
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        border: Border(top: BorderSide(color: context.chessColors.divider)),
      ),
      child: DesktopScrollHost(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _GroupLabel(compact ? 'Lv' : 'Level'),
              for (final title in GamebasePlayerTitle.values) ...[
                _FilterChip(
                  label:
                      compact
                          ? title.label
                          : '${title.label} ${title.subtitle}',
                  active: selectedTitle == title,
                  onTap: () => notifier.toggleTitle(title),
                ),
                const SizedBox(width: 6),
              ],
              const _RailDivider(),
              _GroupLabel(compact ? 'TC' : 'Time'),
              for (final tc in _timeControls.where(
                (tc) => notifier.availableTimeControls.contains(tc.value),
              )) ...[
                _FilterChip(
                  icon: tc.icon,
                  label: compact ? _shortTimeControlLabel(tc.value) : tc.label,
                  active: scopedFilters.timeControls.contains(tc.value),
                  onTap: () => notifier.toggleTimeControl(tc.value),
                ),
                const SizedBox(width: 6),
              ],
              const _RailDivider(),
              _GroupLabel(compact ? 'Res' : 'Result'),
              for (final r in GamebaseGameResult.values) ...[
                _FilterChip(
                  label: r.displayText,
                  active: scopedFilters.gameResult == r,
                  onTap: () => notifier.toggleGameResult(r),
                ),
                const SizedBox(width: 6),
              ],
              const _RailDivider(),
              _GroupLabel(compact ? 'Fmt' : 'Format'),
              _FilterChip(
                icon: Icons.public_off_rounded,
                label: 'OTB',
                active: scopedFilters.isOnline == false,
                onTap: () => notifier.toggleFormat(false),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                icon: Icons.public_rounded,
                label: 'Online',
                active: scopedFilters.isOnline == true,
                onTap: () => notifier.toggleFormat(true),
              ),
              const _RailDivider(),
              _GroupLabel(compact ? 'Side' : 'Color'),
              _FilterChip(
                icon: Icons.circle,
                label: 'White',
                active: scopedFilters.playerColor == GamebasePlayerColor.white,
                onTap:
                    () => notifier.togglePlayerColor(GamebasePlayerColor.white),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                icon: Icons.circle_outlined,
                label: 'Black',
                active: scopedFilters.playerColor == GamebasePlayerColor.black,
                onTap:
                    () => notifier.togglePlayerColor(GamebasePlayerColor.black),
              ),
              const _RailDivider(),
              ExplorerFiltersPopoverButton(
                compact: true,
                scopedPlayer: scopedPlayer,
              ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}

String _shortTimeControlLabel(TimeControl value) {
  switch (value) {
    case TimeControl.classical:
      return 'Classical';
    case TimeControl.rapid:
      return 'Rapid';
    case TimeControl.blitz:
      return 'Blitz';
    case TimeControl.bullet:
      return 'Bullet';
    case TimeControl.ultrabullet:
      return 'Ultrabullet';
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: context.chessColors.muted,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _RailDivider extends StatelessWidget {
  const _RailDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: context.chessColors.divider,
    );
  }
}

class _TimeControlChip {
  const _TimeControlChip({
    required this.value,
    required this.label,
    required this.icon,
  });
  final TimeControl value;
  final String label;
  final IconData icon;
}

class _FilterChip extends StatefulWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
  });

  final String? label;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  State<_FilterChip> createState() => _FilterChipState();
}

class _FilterChipState extends State<_FilterChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final fg =
        active
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        active
            ? context.chessColors.accent.withValues(alpha: 0.14)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final border =
        active
            ? context.chessColors.accent.withValues(alpha: 0.45)
            : context.chessColors.divider;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: border),
          ),
          // Glyph and label colour share the fill's clock instead of
          // snapping ahead of it.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: fg),
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            builder: (context, animatedFg, _) {
              final color = animatedFg ?? fg;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 13, color: color),
                    if (widget.label != null) const SizedBox(width: 4),
                  ],
                  if (widget.label != null)
                    Text(
                      widget.label!,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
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
