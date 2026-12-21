import 'dart:math' as math;

import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/awarded_points.dart';
import 'package:chessever/utils/match_time_control_segments.dart';
import 'package:flutter/material.dart';

/// The icon of a segment's speed, from the app's time-control vocabulary
/// (the miniatures filter): a bolt for blitz, a timer for rapid, an hourglass
/// for classical, and the rocket broadcasts use for bullet.
IconData matchTempoIcon(MatchTempo tempo) => switch (tempo) {
  MatchTempo.bullet => Icons.rocket_launch_rounded,
  MatchTempo.blitz => Icons.bolt_rounded,
  MatchTempo.rapid => Icons.timer_outlined,
  MatchTempo.classical => Icons.hourglass_top_rounded,
};

/// `3–5`, side A first. Halves as `2½` (the board rail's notation), or as
/// `2.5` with [decimal] (the Games tab match header's).
String matchSegmentScoreLabel(
  MatchTimeControlSegment segment, {
  bool decimal = false,
}) {
  String points(double value) =>
      !decimal
          ? formatAwardedPoints(value)
          : value == value.truncateToDouble()
          ? value.toInt().toString()
          : value.toStringAsFixed(1);
  return '${points(segment.aPoints)}–${points(segment.bPoints)}';
}

String _semanticsLabel(
  MatchTimeControlSegment segment, {
  bool decimal = false,
}) {
  final score =
      segment.finishedGames > 0
          ? ', ${matchSegmentScoreLabel(segment, decimal: decimal)}'
          : '';
  final live = segment.finishedGames < segment.gameCount ? ', in progress' : '';
  return '${segment.label}, games ${segment.firstGame} to ${segment.lastGame}'
      '$score$live';
}

const TextStyle _labelStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w600,
  height: 1,
  letterSpacing: 0.1,
);

const TextStyle _scoreStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w700,
  height: 1,
  letterSpacing: 0,
  fontFeatures: [FontFeature.tabularFigures()],
);

const TextStyle _compactLabelStyle = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w600,
  height: 1,
  letterSpacing: 0.1,
);

const TextStyle _compactScoreStyle = TextStyle(
  fontSize: 11.5,
  fontWeight: FontWeight.w700,
  height: 1,
  letterSpacing: 0,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// The board rail's divider before a match's run of games at one time
/// control: the speed icon and clock on the left, a hairline, the segment's
/// score on the right. A quiet sub-heading in the scorecard's language, so
/// the clock stays readable and the score lines up with the rows below.
class MatchSegmentDivider extends StatelessWidget {
  const MatchSegmentDivider({super.key, required this.segment});

  final MatchTimeControlSegment segment;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final labelStyle = _labelStyle.copyWith(
      color: colors.secondary,
      fontSize: 12,
      height: 1.15,
    );
    final scoreStyle = _scoreStyle.copyWith(
      color: colors.foreground,
      height: 1.1,
    );
    return Semantics(
      container: true,
      label: _semanticsLabel(segment),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 12, 2),
          child: Row(
            children: [
              Icon(
                matchTempoIcon(segment.tempo),
                size: 13,
                color: colors.secondary,
              ),
              const SizedBox(width: 5),
              Text(segment.label, maxLines: 1, style: labelStyle),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    color: colors.divider,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              if (segment.finishedGames > 0) ...[
                const SizedBox(width: 10),
                Text(
                  matchSegmentScoreLabel(segment),
                  maxLines: 1,
                  style: scoreStyle,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's compact scoreboard for its time-control segments:
/// `⚡ 5+1 4.5–3.5 | ⚡ 3+1 3.5–3.5 | 🚀 1+1 4.5–3.5`, side A's score first.
///
/// One quiet tonal surface holds equal single-line cells on a shared
/// baseline: the clock and its tempo glyph sit beside the score, which is
/// larger, bold and near-full-white. The live (or only unfinished) segment
/// reads tonally brighter without an accent splash. The strip is exactly one
/// pre-redesign caption line tall (15 px) so adding it never grows the match
/// header; only a very narrow header wraps it into centered rows of equal
/// width.
class MatchSegmentStrip extends StatelessWidget {
  const MatchSegmentStrip({
    super.key,
    required this.segments,
    this.decimalPoints = false,
  });

  final List<MatchTimeControlSegment> segments;

  /// Write halves as `2.5`, matching a header whose total reads `8.5`.
  final bool decimalPoints;

  static const double _borderWidth = 1;
  static const double _rowHeight = 13;
  static const double _separatorWidth = 1;
  static const double _separatorHeight = 9;

  static const double _wideIconSize = 11;
  static const double _wideIconGap = 3;
  static const double _wideLabelGap = 5;
  static const double _wideCellPadding = 8;
  static const double _wideSurfacePaddingX = 4;

  static const double _compactIconSize = 10;
  static const double _compactIconGap = 3;
  static const double _compactLabelGap = 3;
  static const double _compactCellPadding = 1.5;
  static const double _compactSurfacePaddingX = 1;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final currentIndex = segments.indexWhere(
      (segment) => segment.finishedGames < segment.gameCount,
    );
    final labels = [for (final segment in segments) segment.label];
    final scores = [
      for (final segment in segments)
        segment.finishedGames > 0
            ? matchSegmentScoreLabel(segment, decimal: decimalPoints)
            : '–',
    ];

    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    // Text widgets merge the ambient DefaultTextStyle (font family and
    // size), so the measuring painter must do the same.
    final baseStyle = DefaultTextStyle.of(context).style;
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: baseStyle.merge(style)),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    double contentWidthFor(
      TextStyle label,
      TextStyle score,
      double iconSize,
      double iconGap,
      double labelGap,
    ) {
      var widest = 0.0;
      for (var index = 0; index < segments.length; index++) {
        final width =
            iconSize +
            iconGap +
            measure(labels[index], label) +
            labelGap +
            measure(scores[index], score);
        widest = math.max(widest, width);
      }
      return widest;
    }

    final wideLabelStyle = _labelStyle.copyWith(color: colors.secondary);
    final wideCurrentLabelStyle = _labelStyle.copyWith(
      color: colors.foreground,
    );
    final wideScoreStyle = _scoreStyle.copyWith(color: colors.foreground);
    final widePendingScoreStyle = _scoreStyle.copyWith(color: colors.metadata);
    final compactLabelStyle = _compactLabelStyle.copyWith(
      color: colors.secondary,
    );
    final compactCurrentLabelStyle = _compactLabelStyle.copyWith(
      color: colors.foreground,
    );
    final compactScoreStyle = _compactScoreStyle.copyWith(
      color: colors.foreground,
    );
    final compactPendingScoreStyle = _compactScoreStyle.copyWith(
      color: colors.metadata,
    );

    final wideContentWidth = contentWidthFor(
      wideLabelStyle,
      wideScoreStyle,
      _wideIconSize,
      _wideIconGap,
      _wideLabelGap,
    );
    final compactContentWidth = contentWidthFor(
      compactLabelStyle,
      compactScoreStyle,
      _compactIconSize,
      _compactIconGap,
      _compactLabelGap,
    );
    final wideCellWidth =
        (wideContentWidth + 2 * _wideCellPadding).ceilToDouble();
    final compactCellWidth =
        (compactContentWidth + 2 * _compactCellPadding).ceilToDouble();
    final separatorCount = math.max(0, segments.length - 1);
    final wideTotal =
        segments.length * wideCellWidth +
        separatorCount * _separatorWidth +
        2 * _wideSurfacePaddingX +
        2 * _borderWidth;
    final compactTotal =
        segments.length * compactCellWidth +
        separatorCount * _separatorWidth +
        2 * _compactSurfacePaddingX +
        2 * _borderWidth;

    final surface = colors.raised;
    final edge = colors.edge;
    final currentFill =
        colors.isLight
            ? colors.panel
            : colors.foreground.withValues(alpha: 0.06);

    Widget cell(
      int index, {
      required double cellWidth,
      required double cellPadding,
      required double iconSize,
      required double iconGap,
      required double labelGap,
      required TextStyle labelStyle,
      required TextStyle currentLabelStyle,
      required TextStyle scoreStyle,
      required TextStyle pendingScoreStyle,
    }) {
      final isCurrent = index == currentIndex;
      final labelColor = isCurrent ? colors.foreground : colors.secondary;
      return Container(
        key: ValueKey('match-segment-cell-${segments[index].timeControl}'),
        width: cellWidth,
        padding: EdgeInsets.symmetric(horizontal: cellPadding),
        decoration:
            isCurrent
                ? BoxDecoration(
                  color: currentFill,
                  borderRadius: BorderRadius.circular(4),
                )
                : null,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  matchTempoIcon(segments[index].tempo),
                  size: iconSize,
                  color: labelColor,
                ),
                SizedBox(width: iconGap),
                Text(
                  labels[index],
                  maxLines: 1,
                  style: isCurrent ? currentLabelStyle : labelStyle,
                ),
                SizedBox(width: labelGap),
                Text(
                  scores[index],
                  maxLines: 1,
                  style:
                      segments[index].finishedGames > 0
                          ? scoreStyle
                          : pendingScoreStyle,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final separator = Container(
      width: _separatorWidth,
      height: _separatorHeight,
      decoration: BoxDecoration(
        color: colors.foreground.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(1),
      ),
    );

    return Semantics(
      container: true,
      label: segments
          .map((segment) => _semanticsLabel(segment, decimal: decimalPoints))
          .join('; '),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxWidth;
            var useCompact = false;
            var cellWidth = wideCellWidth;
            var surfacePaddingX = _wideSurfacePaddingX;
            var columns = segments.length;
            if (available.isFinite) {
              if (available >= wideTotal) {
                useCompact = false;
              } else {
                useCompact = true;
                cellWidth = compactCellWidth;
                surfacePaddingX = _compactSurfacePaddingX;
                if (available < compactTotal) {
                  final inner = math.max(
                    0.0,
                    available - 2 * _compactSurfacePaddingX - 2 * _borderWidth,
                  );
                  final fit =
                      ((inner + _separatorWidth) /
                              (compactCellWidth + _separatorWidth))
                          .floor();
                  columns = math.max(1, math.min(segments.length, fit));
                  final maxCellWidth = math.max(
                    0.0,
                    (inner - (columns - 1) * _separatorWidth) / columns,
                  );
                  if (maxCellWidth > 0 && cellWidth > maxCellWidth) {
                    cellWidth = maxCellWidth;
                  }
                }
              }
            }
            final cellPadding =
                useCompact ? _compactCellPadding : _wideCellPadding;
            final iconSize = useCompact ? _compactIconSize : _wideIconSize;
            final iconGap = useCompact ? _compactIconGap : _wideIconGap;
            final labelGap = useCompact ? _compactLabelGap : _wideLabelGap;
            final labelStyle = useCompact ? compactLabelStyle : wideLabelStyle;
            final currentLabelStyle =
                useCompact ? compactCurrentLabelStyle : wideCurrentLabelStyle;
            final scoreStyle = useCompact ? compactScoreStyle : wideScoreStyle;
            final pendingScoreStyle =
                useCompact ? compactPendingScoreStyle : widePendingScoreStyle;

            final rows = <Widget>[];
            for (var start = 0; start < segments.length; start += columns) {
              final end = math.min(start + columns, segments.length);
              rows.add(
                SizedBox(
                  height: _rowHeight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var index = start; index < end; index++) ...[
                        if (index > start) separator,
                        cell(
                          index,
                          cellWidth: cellWidth,
                          cellPadding: cellPadding,
                          iconSize: iconSize,
                          iconGap: iconGap,
                          labelGap: labelGap,
                          labelStyle: labelStyle,
                          currentLabelStyle: currentLabelStyle,
                          scoreStyle: scoreStyle,
                          pendingScoreStyle: pendingScoreStyle,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }
            return Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: surfacePaddingX),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: edge),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var row = 0; row < rows.length; row++) ...[
                      if (row > 0) const SizedBox(height: 2),
                      rows[row],
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
