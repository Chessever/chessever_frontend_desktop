import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:chessever/desktop/models/player_source_label.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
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

/// Picks which of a player's local databases a view reads, on a toolbar row.
/// A long PGN name is cut; many sources scroll sideways rather than fill the
/// page. Shared by a player's Overview and Games.
class PlayerSourceTabs extends StatelessWidget {
  const PlayerSourceTabs({
    super.key,
    required this.sources,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<PlayerStatsSource> sources;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static String _short(String label) =>
      label.characters.length <= 26
          ? label
          : '${label.characters.take(25)}\u2026';

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: 'Game source',
    child: FocusTraversalGroup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DesktopSegmentedTabs<int>(
          selected: selectedIndex,
          onChanged: onSelected,
          tabs: [
            for (final (i, source) in sources.indexed)
              DesktopSegmentedTab(
                value: i,
                label: _short(source.label),
                mark: PlayerSourceBrandMark(
                  kind: source.kind,
                  box: 14,
                  selected: i == selectedIndex,
                ),
              ),
          ],
        ),
      ),
    ),
  );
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
