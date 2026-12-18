import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/player_stats_dashboard.dart'
    show PlayerStatsSource;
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
                style: TextStyle(
                  color: context.chessColors.hint,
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

/// One source in [PlayerSourceSelector]: its bare platform mark and name on
/// the shared [DesktopSelectorSegment], with the full summary as its tooltip
/// and screen-reader label.
class PlayerSourceSegment extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return DesktopSelectorSegment(
      label: source.label,
      selected: selected,
      onTap: onTap,
      tooltip: playerSourceSummary(source),
      maxLabelWidth: kPlayerSourceLabelMaxWidth,
      leading: PlayerSourceBrandMark(kind: source.kind, selected: selected),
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
    final glyphColor =
        selected
            ? context.chessColors.foreground
            : context.chessColors.secondary;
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
                colorFilter: ColorFilter.mode(
                  context.chessColors.foreground,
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
