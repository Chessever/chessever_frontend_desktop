import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart' show FTooltipController;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart'
    show PlayerStatsSource;
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// Widest a source's name may run before it is cut. Every Lichess (20) and
/// Chess.com (25) handle fits, so online handles show in full; only a long
/// PGN name is cut, at its end, keeping the start that names it.
const double kPlayerSourceLabelMaxWidth = 200;

/// The full line for one source: `@hikaru on Chess.com · 1,204 games`. Used
/// for the selected source's caption, every segment's tooltip and its
/// screen-reader label.
String playerSourceSummary(PlayerStatsSource source) =>
    '${source.description} · ${playerSourceGameCountLabel(source.gameCount)}';

/// Picks which of a player's local databases a view reads: one segment per
/// source, each the bare platform mark and the source's name, with the
/// selected source's full identity on the line beneath. Shared by the
/// Overview and Games tabs of a player and My Games' prep profile.
class PlayerSourceSelector extends StatelessWidget {
  const PlayerSourceSelector({
    super.key,
    required this.sources,
    required this.selectedIndex,
    required this.onSelected,
    this.showCaption = true,
  });

  final List<PlayerStatsSource> sources;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool showCaption;

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    final index = selectedIndex.clamp(0, sources.length - 1);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Game source',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FocusTraversalGroup(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < sources.length; i++)
                  PlayerSourceSegment(
                    key: ValueKey<String>('player-source-${sources[i].path}'),
                    source: sources[i],
                    selected: i == index,
                    onTap: () => onSelected(i),
                  ),
              ],
            ),
          ),
          if (showCaption) ...[
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Text(
                playerSourceSummary(sources[index]),
                key: const ValueKey<String>('player-source-caption'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kSecondaryTextColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One source in [PlayerSourceSelector]. Follows the sidebar button
/// vocabulary: rounded 8, thin resting border, a fill that fades in on
/// hover, and the primary tint for the selected source. Nothing moves; only
/// colour changes, and every state is drawn at rest on the first frame.
class PlayerSourceSegment extends StatefulWidget {
  const PlayerSourceSegment({
    super.key,
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final PlayerStatsSource source;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<PlayerSourceSegment> createState() => _PlayerSourceSegmentState();
}

class _PlayerSourceSegmentState extends State<PlayerSourceSegment>
    with TickerProviderStateMixin {
  bool _hovered = false;
  bool _focused = false;

  /// Opens the tip on keyboard focus as well as on hover.
  late final FTooltipController _tip = FTooltipController(vsync: this);

  void _onFocusHighlight(bool focused) {
    setState(() => _focused = focused);
    if (_tip.disposed) return;
    if (focused) {
      unawaited(_tip.show());
    } else {
      unawaited(_tip.hide());
    }
  }

  @override
  void dispose() {
    _tip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = playerSourceSummary(widget.source);
    final mark = PlayerSourceBrandMark(
      kind: widget.source.kind,
      selected: widget.selected,
    );
    // One node per source: the platform, the name and the count, its tap,
    // and the detector's focus merged in. The drawn label is excluded so
    // it is not read twice.
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      selected: widget.selected,
      inMutuallyExclusiveGroup: true,
      label: summary,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: _onFocusHighlight,
        // Only activation is claimed, so shell shortcuts (global search
        // included) still reach the shell from a focused segment.
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        // The tooltip wraps its child in a focusable node of its own; left
        // in, every source would take two Tab presses.
        child: ExcludeFocus(
          child: DesktopTooltip(
            message: summary,
            controller: _tip,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // The tap is declared on the node above.
              excludeFromSemantics: true,
              onTap: widget.onTap,
              child: ExcludeSemantics(
                child: SingleMotionBuilder(
                  value: _hovered || _focused ? 1.0 : 0.0,
                  motion: DesktopMotion.hover,
                  builder:
                      (context, hover, _) => TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: widget.selected ? 1 : 0),
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        builder:
                            (context, selected, _) => _segment(
                              hover: hover.clamp(0.0, 1.0),
                              selected: selected,
                              mark: mark,
                            ),
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment({
    required double hover,
    required double selected,
    required Widget mark,
  }) {
    final restingFill =
        Color.lerp(kBlack3Color.withValues(alpha: 0), kBlack3Color, hover)!;
    final selectedFill = kPrimaryColor.withValues(alpha: 0.10 + 0.06 * hover);
    final restingBorder =
        Color.lerp(kDividerColor, kWhiteColor.withValues(alpha: 0.14), hover)!;
    final selectedBorder = kPrimaryColor.withValues(alpha: 0.35);
    final focusBorder = kPrimaryColor.withValues(alpha: 0.75);
    final labelColor =
        Color.lerp(
          Color.lerp(kWhiteColor70, kWhiteColor, hover)!,
          kWhiteColor,
          selected,
        )!;
    return Container(
      height: 32,
      padding: const EdgeInsets.only(left: 9, right: 12),
      decoration: BoxDecoration(
        color: Color.lerp(restingFill, selectedFill, selected),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color:
              _focused
                  ? focusBorder
                  : Color.lerp(restingBorder, selectedBorder, selected)!,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          const SizedBox(width: 8),
          // Flexible as well as capped: in a pane narrower than one segment
          // the name is cut to fit rather than overflowing the row.
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: kPlayerSourceLabelMaxWidth,
              ),
              child: Text(
                widget.source.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                // One weight in every state, so selecting a source never
                // changes its width and shifts its neighbours.
                style: TextStyle(
                  color: labelColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.0,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A source's platform mark inside one fixed [box], sized by eye rather
/// than by bounding box: the Lichess knight and the Chess.com pawn fill it,
/// the ChessEver app tile is solid edge to edge so it is drawn smaller, and
/// a Material glyph carries its own inner padding so it is drawn larger.
/// The marks are bare: no tile, chip or tint sits behind any of them.
class PlayerSourceBrandMark extends StatelessWidget {
  const PlayerSourceBrandMark({
    super.key,
    required this.kind,
    this.box = 16,
    this.selected = false,
  });

  final PlayerWorkspaceSource kind;
  final double box;

  /// Only the generic glyphs (PGN, All) brighten when selected; brand marks
  /// keep their own colours in every state.
  final bool selected;

  /// The share of [box] each mark is drawn at.
  static double opticalScale(PlayerWorkspaceSource kind) => switch (kind) {
    PlayerWorkspaceSource.lichess => 1.0,
    PlayerWorkspaceSource.chesscom => 1.0,
    PlayerWorkspaceSource.chessever => 0.82,
    PlayerWorkspaceSource.manual || PlayerWorkspaceSource.combined => 1.12,
  };

  @override
  Widget build(BuildContext context) {
    final size = box * opticalScale(kind);
    final glyphColor = selected ? kWhiteColor : kWhiteColor70;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: box,
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: size,
          maxHeight: size,
          child: Center(
            child: switch (kind) {
              PlayerWorkspaceSource.lichess => SvgPicture.asset(
                'assets/svgs/lichess_logo.svg',
                width: size,
                height: size,
                colorFilter: const ColorFilter.mode(
                  kWhiteColor,
                  BlendMode.srcIn,
                ),
              ),
              PlayerWorkspaceSource.chesscom => Image.asset(
                'assets/pngs/chesscom_pawn.png',
                width: size,
                height: size,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
              PlayerWorkspaceSource.chessever => ClipRRect(
                borderRadius: BorderRadius.circular(size * 0.28),
                child: Image.asset(
                  'assets/pngs/new_app_logo.png',
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                ),
              ),
              PlayerWorkspaceSource.manual => Icon(
                Icons.description_outlined,
                size: size,
                color: glyphColor,
              ),
              PlayerWorkspaceSource.combined => Icon(
                Icons.layers_outlined,
                size: size,
                color: glyphColor,
              ),
            },
          ),
        ),
      ),
    );
  }
}
