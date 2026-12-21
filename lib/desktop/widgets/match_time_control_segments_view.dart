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
  height: 1.15,
  letterSpacing: 0.1,
  fontFeatures: [FontFeature.tabularFigures()],
);

const TextStyle _scoreStyle = TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w700,
  height: 1.1,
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
    );
    final scoreStyle = _scoreStyle.copyWith(
      color: colors.foreground,
      fontSize: 13,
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

/// A match header's mini-scoreboard for its time-control segments:
/// `5+1 4.5–3.5 | 3+1 3.5–3.5 | 1+1 4.5–3.5`, side A's score first.
///
/// One quiet tonal surface holds equal cells on a shared baseline: the clock
/// with its tempo glyph sits above the score, and the live (or only
/// unfinished) segment reads tonally brighter without an accent splash. On a
/// narrow header the cells wrap into centered rows of equal width.
class MatchSegmentStrip extends StatelessWidget {
  const MatchSegmentStrip({
    super.key,
    required this.segments,
    this.decimalPoints = false,
  });

  final List<MatchTimeControlSegment> segments;

  /// Write halves as `2.5`, matching a header whose total reads `8.5`.
  final bool decimalPoints;

  static const double _cellHorizontalPadding = 10;
  static const double _cellVerticalPadding = 7;
  static const double _iconSize = 12;
  static const double _iconGap = 4;
  static const double _separatorWidth = 1;
  static const double _surfacePaddingX = 4;
  static const double _surfacePaddingY = 4;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final labelStyle = _labelStyle.copyWith(color: colors.secondary);
    final currentLabelStyle = _labelStyle.copyWith(color: colors.foreground);
    final scoreStyle = _scoreStyle.copyWith(color: colors.foreground);
    final pendingScoreStyle = _scoreStyle.copyWith(color: colors.metadata);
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
    final measuredLabelStyle = baseStyle.merge(labelStyle);
    final measuredScoreStyle = baseStyle.merge(scoreStyle);
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var contentWidth = 0.0;
    for (var index = 0; index < segments.length; index++) {
      final labelWidth =
          _iconSize + _iconGap + measure(labels[index], measuredLabelStyle);
      final scoreWidth = measure(scores[index], measuredScoreStyle);
      contentWidth = math.max(contentWidth, math.max(labelWidth, scoreWidth));
    }
    final cellWidth =
        (contentWidth + 2 * _cellHorizontalPadding).ceilToDouble();

    final surface = colors.raised;
    final edge = colors.edge;
    final currentFill =
        colors.isLight
            ? colors.panel
            : colors.foreground.withValues(alpha: 0.06);

    Widget cell(int index) {
      final isCurrent = index == currentIndex;
      final labelColor = isCurrent ? colors.foreground : colors.secondary;
      return Container(
        key: ValueKey('match-segment-cell-${segments[index].timeControl}'),
        width: cellWidth,
        padding: const EdgeInsets.symmetric(
          horizontal: _cellHorizontalPadding,
          vertical: _cellVerticalPadding,
        ),
        decoration:
            isCurrent
                ? BoxDecoration(
                  color: currentFill,
                  borderRadius: BorderRadius.circular(6),
                )
                : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    matchTempoIcon(segments[index].tempo),
                    size: _iconSize,
                    color: labelColor,
                  ),
                  const SizedBox(width: _iconGap),
                  Text(
                    labels[index],
                    maxLines: 1,
                    style: isCurrent ? currentLabelStyle : labelStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                scores[index],
                maxLines: 1,
                style:
                    segments[index].finishedGames > 0
                        ? scoreStyle
                        : pendingScoreStyle,
              ),
            ),
          ],
        ),
      );
    }

    final separator = Container(
      width: _separatorWidth,
      height: 26,
      decoration: BoxDecoration(
        color: colors.divider,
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
            final inner =
                available.isFinite
                    ? math.max(0.0, available - 2 * _surfacePaddingX)
                    : double.infinity;
            var columns = segments.length;
            if (inner.isFinite) {
              final fit =
                  ((inner + _separatorWidth) / (cellWidth + _separatorWidth))
                      .floor();
              columns = math.max(1, math.min(segments.length, fit));
            }
            final rows = <Widget>[];
            for (var start = 0; start < segments.length; start += columns) {
              final end = math.min(start + columns, segments.length);
              rows.add(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var index = start; index < end; index++) ...[
                      if (index > start) separator,
                      cell(index),
                    ],
                  ],
                ),
              );
            }
            return Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: _surfacePaddingX,
                  vertical: _surfacePaddingY,
                ),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(8),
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
