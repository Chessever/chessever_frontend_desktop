import 'dart:math' as math;

import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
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
  return '${_points(segment.aPoints, decimal)}–'
      '${_points(segment.bPoints, decimal)}';
}

String _semanticsLabel(
  MatchTimeControlSegment segment, {
  bool decimal = false,
  bool showScore = true,
}) {
  final score =
      showScore && segment.finishedGames > 0
          ? ', ${matchSegmentScoreLabel(segment, decimal: decimal)}'
          : '';
  final live = segment.finishedGames < segment.gameCount ? ', in progress' : '';
  return '${segment.label}, games ${segment.firstGame} to ${segment.lastGame}'
      '$score$live';
}

/// THE SEGMENT TYPE SCALE (the phone's tokens, 58d4628a4, 1:1).
///
/// Two text sizes only, on one baseline:
///  - the secondary label (tempo glyph + clock): 11 px w500 in `secondary`,
///    one step above the 11 px regular `metadata` caption; the glyph is the
///    label's size and colour, its ink on the label's cap height;
///  - the segment score is the main score's style one step down: 12 px
///    (main 14), w700 like the main score, tabular figures, each side in
///    [matchScoreToneColor], the dash w700 in [matchScoreDashColor].
/// A single 12 px strut gives every run the same line box, so labels and
/// scores share a baseline wherever they sit.
abstract final class MatchSegmentType {
  static const double labelSize = 11;
  static const FontWeight labelWeight = FontWeight.w500;
  static const double iconSize = 11;
  static const double iconGap = 3;

  /// Moves the glyph's ink from 1 px above the baseline onto it.
  static const double iconBaselineShift = 1;
  static const double scoreSize = 12;
  static const FontWeight scoreWeight = FontWeight.w700;
  static const FontWeight dashWeight = FontWeight.w700;
  static const double labelToScoreGap = 6;

  static TextStyle label(ChessColors colors) => TextStyle(
    color: colors.secondary,
    fontSize: labelSize,
    fontWeight: labelWeight,
    height: 1,
    letterSpacing: 0,
  );

  static TextStyle score(Color color) => TextStyle(
    color: color,
    fontSize: scoreSize,
    fontWeight: scoreWeight,
    height: 1,
    letterSpacing: 0,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static TextStyle dash(ChessColors colors) => TextStyle(
    color: matchScoreDashColor(colors),
    fontSize: scoreSize,
    fontWeight: dashWeight,
    height: 1,
    letterSpacing: 0,
  );

  static StrutStyle strut(BuildContext context) => StrutStyle(
    fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    fontSize: scoreSize,
    height: 1,
    forceStrutHeight: true,
  );
}

/// The colour of one side's score: the match header's rule, shared by the
/// main score and every segment. Leader accent, trailer error, tie or no
/// result yet foreground.
Color matchScoreToneColor(ChessColors colors, MatchPlayerResultTone tone) =>
    switch (tone) {
      MatchPlayerResultTone.leading => colors.accent,
      MatchPlayerResultTone.trailing => colors.error,
      MatchPlayerResultTone.neutral => colors.foreground,
    };

/// The dash between two sides' scores, in the main score and every segment.
Color matchScoreDashColor(ChessColors colors) => colors.secondary;

/// The main score's tone rule over one segment: neutral until a game of the
/// segment is finished, and on a tie.
MatchPlayerResultTone matchSegmentTone(
  MatchTimeControlSegment segment, {
  required bool sideA,
}) {
  final score = sideA ? segment.aPoints : segment.bPoints;
  final opponent = sideA ? segment.bPoints : segment.aPoints;
  if (segment.finishedGames == 0 || score == opponent) {
    return MatchPlayerResultTone.neutral;
  }
  return score > opponent
      ? MatchPlayerResultTone.leading
      : MatchPlayerResultTone.trailing;
}

String _points(double value, bool decimal) =>
    !decimal
        ? formatAwardedPoints(value)
        : value == value.truncateToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);

InlineSpan _gap(double width) => WidgetSpan(child: SizedBox(width: width));

/// The tempo glyph and clock, as one run of the label style.
List<InlineSpan> _labelSpans(
  MatchTimeControlSegment segment,
  ChessColors colors, {
  required bool withIcon,
}) {
  final style = MatchSegmentType.label(colors);
  final icon = matchTempoIcon(segment.tempo);
  return [
    if (withIcon) ...[
      // On the label's baseline: Material glyphs float about 0.1 em above
      // it, so the glyph is nudged down onto the baseline, its 8 px ink
      // spanning the label's cap height.
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Transform.translate(
          offset: const Offset(0, MatchSegmentType.iconBaselineShift),
          child: Icon(
            icon,
            size: MatchSegmentType.iconSize,
            color: colors.secondary,
          ),
        ),
      ),
      _gap(MatchSegmentType.iconGap),
    ],
    TextSpan(text: segment.label, style: style),
  ];
}

/// `3–4`, each side in its tone, or a neutral dash before any result.
List<InlineSpan> _scoreSpans(
  MatchTimeControlSegment segment,
  ChessColors colors, {
  required bool decimal,
}) {
  final dash = MatchSegmentType.dash(colors);
  if (segment.finishedGames == 0) return [TextSpan(text: '–', style: dash)];
  return [
    TextSpan(
      text: _points(segment.aPoints, decimal),
      style: MatchSegmentType.score(
        matchScoreToneColor(colors, matchSegmentTone(segment, sideA: true)),
      ),
    ),
    TextSpan(text: '–', style: dash),
    TextSpan(
      text: _points(segment.bPoints, decimal),
      style: MatchSegmentType.score(
        matchScoreToneColor(colors, matchSegmentTone(segment, sideA: false)),
      ),
    ),
  ];
}

/// The board rail's divider before a match's run of games at one time
/// control: the label on the left, a hairline, the segment's score on the
/// right, in exactly the header strip's type and colours.
class MatchSegmentDivider extends StatelessWidget {
  const MatchSegmentDivider({
    super.key,
    required this.segment,
    this.showScore = true,
  });

  final MatchTimeControlSegment segment;

  /// False when the match's scores are hidden: the label stays, no score.
  final bool showScore;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final strut = MatchSegmentType.strut(context);
    return Semantics(
      container: true,
      label: _semanticsLabel(segment, showScore: showScore),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 12, 2),
          child: Row(
            children: [
              Text.rich(
                TextSpan(
                  children: _labelSpans(segment, colors, withIcon: true),
                ),
                key: ValueKey('match-segment-label-${segment.timeControl}'),
                maxLines: 1,
                strutStyle: strut,
              ),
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
              if (showScore && segment.finishedGames > 0) ...[
                const SizedBox(width: 10),
                Text.rich(
                  TextSpan(
                    children: _scoreSpans(segment, colors, decimal: false),
                  ),
                  key: ValueKey('match-segment-score-${segment.timeControl}'),
                  maxLines: 1,
                  strutStyle: strut,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's segment line: `⚡ 5+1  3–4 │ ⚡ 3+1  3–5 │ 🚀 1+1  2.5–4.5`,
/// side A's score first.
///
/// No pill: well-spaced segments straight on the header card, each a single
/// line in [MatchSegmentType], split by short hairlines with room around
/// them. The live (or only unfinished) segment sits on a subtle tonal fill.
/// The line is [rowHeight] tall, one pre-redesign caption line, so the header
/// never grows.
///
/// Given the header's [caption] (`22 games`, 11 px regular `metadata`, one
/// step under the segment labels), the strip draws it above the line. When
/// the line does not fit, the tempo glyphs go first (the clock already names
/// the speed); if it still does not fit, the caption joins the segments as
/// one flow wrapped into two even, centered rows inside exactly the height
/// the caption and the line took, so the header still does not grow.
/// Nothing ever shrinks or squeezes.
class MatchSegmentStrip extends StatelessWidget {
  const MatchSegmentStrip({
    super.key,
    required this.segments,
    this.decimalPoints = false,
    this.showScores = true,
    this.caption,
  });

  final List<MatchTimeControlSegment> segments;

  /// Write halves as `2.5`, matching a header whose total reads `8.5`.
  final bool decimalPoints;

  /// False when the match's scores are hidden: clocks only, no scores.
  final bool showScores;

  /// The header's caption line (`22 games`), drawn above the segments.
  final String? caption;

  static const double rowHeight = 15;
  static const double rowGap = 2;
  static const double captionGap = 3;
  static const double cellPaddingX = 6;
  static const double separatorWidth = 1;
  static const double separatorHeight = 11;
  static const double separatorMarginX = 6;
  static const double highlightRadius = 6;

  /// The live segment's fill: foreground at 8 % (dark) or 6 % (light), so it
  /// reads on the card's resting and hovered surfaces in each theme.
  static double highlightAlpha(ChessColors colors) =>
      colors.isLight ? 0.06 : 0.08;

  /// The match header caption's style, which the segment label shares.
  static TextStyle captionStyle(ChessColors colors) =>
      TextStyle(color: colors.metadata, fontSize: MatchSegmentType.labelSize);

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final currentIndex = segments.indexWhere(
      (segment) => segment.finishedGames < segment.gameCount,
    );
    final strut = MatchSegmentType.strut(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final baseStyle = DefaultTextStyle.of(context).style;
    final caption = this.caption;

    TextSpan cellSpan(int index, {required bool withIcon}) => TextSpan(
      style: baseStyle,
      children: [
        ..._labelSpans(segments[index], colors, withIcon: withIcon),
        if (showScores) ...[
          _gap(MatchSegmentType.labelToScoreGap),
          ..._scoreSpans(segments[index], colors, decimal: decimalPoints),
        ],
      ],
    );

    TextPainter painterFor(TextSpan span, {StrutStyle? strutStyle}) {
      final painter = TextPainter(
        text: span,
        textDirection: textDirection,
        textScaler: textScaler,
        strutStyle: strutStyle,
        maxLines: 1,
      );
      final gaps = <PlaceholderDimensions>[];
      span.visitChildren((child) {
        if (child is WidgetSpan) {
          // Gaps are fixed-width boxes; the tempo glyph is a square icon.
          final box = child.child;
          gaps.add(
            PlaceholderDimensions(
              size:
                  box is SizedBox
                      ? Size(box.width ?? 0, 0)
                      : const Size.square(MatchSegmentType.iconSize),
              alignment: child.alignment,
              baseline: TextBaseline.alphabetic,
              baselineOffset: box is SizedBox ? 0 : MatchSegmentType.iconSize,
            ),
          );
        }
        return true;
      });
      painter.setPlaceholderDimensions(gaps);
      return painter..layout();
    }

    double measureWidth(TextSpan span) {
      final painter = painterFor(span, strutStyle: strut);
      final width = painter.width;
      painter.dispose();
      return (width + 2 * cellPaddingX).ceilToDouble();
    }

    List<double> cellWidths({required bool withIcon}) => [
      for (var index = 0; index < segments.length; index++)
        measureWidth(cellSpan(index, withIcon: withIcon)),
    ];

    const separatorSlot = separatorWidth + 2 * separatorMarginX;
    double rowWidth(Iterable<double> widths) =>
        widths.fold(0.0, (sum, width) => sum + width) +
        math.max(0, widths.length - 1) * separatorSlot;

    final withIconWidths = cellWidths(withIcon: true);
    final plainWidths = cellWidths(withIcon: false);
    final captionSpan =
        caption == null
            ? null
            : TextSpan(
              text: caption,
              style: baseStyle.merge(captionStyle(colors)),
            );
    final captionItemWidth =
        captionSpan == null ? 0.0 : measureWidth(captionSpan);
    final captionHeight = () {
      if (captionSpan == null) return 0.0;
      final painter = painterFor(captionSpan);
      final height = painter.height;
      painter.dispose();
      return height;
    }();

    Widget cell(int index, double width, {required bool withIcon}) {
      final isCurrent = index == currentIndex;
      return Container(
        key: ValueKey('match-segment-cell-${segments[index].timeControl}'),
        width: width,
        height: rowHeight,
        alignment: Alignment.center,
        decoration:
            isCurrent
                ? BoxDecoration(
                  color: colors.foreground.withValues(
                    alpha: highlightAlpha(colors),
                  ),
                  borderRadius: BorderRadius.circular(highlightRadius),
                )
                : null,
        child: Text.rich(
          cellSpan(index, withIcon: withIcon),
          maxLines: 1,
          softWrap: false,
          strutStyle: strut,
        ),
      );
    }

    final separator = Container(
      width: separatorWidth,
      height: separatorHeight,
      margin: const EdgeInsets.symmetric(horizontal: separatorMarginX),
      decoration: BoxDecoration(
        color: colors.divider,
        borderRadius: BorderRadius.circular(1),
      ),
    );

    /// Even rows: the fewest rows whose equal share of [widths] fits.
    int evenRows(List<double> widths, double available) {
      var rows = 1;
      while (rows < widths.length) {
        final perRow = (widths.length / rows).ceil();
        var fits = true;
        for (var start = 0; start < widths.length; start += perRow) {
          final end = math.min(start + perRow, widths.length);
          if (rowWidth(widths.sublist(start, end)) > available) {
            fits = false;
            break;
          }
        }
        if (fits) break;
        rows++;
      }
      return rows;
    }

    /// [items] laid out in [rows] even, centered rows split by separators.
    List<Widget> lines(List<Widget> items, int rows) {
      final perRow = (items.length / rows).ceil();
      return [
        for (var start = 0; start < items.length; start += perRow)
          SizedBox(
            height: rowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (
                  var index = start;
                  index < math.min(start + perRow, items.length);
                  index++
                ) ...[if (index > start) separator, items[index]],
              ],
            ),
          ),
      ];
    }

    Widget stacked(List<Widget> rows) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < rows.length; row++) ...[
          if (row > 0) const SizedBox(height: rowGap),
          rows[row],
        ],
      ],
    );

    return Semantics(
      container: true,
      label: [
        if (caption != null) caption,
        for (final segment in segments)
          _semanticsLabel(
            segment,
            decimal: decimalPoints,
            showScore: showScores,
          ),
      ].join('; '),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxWidth;
            final fitsWithIcons =
                !available.isFinite || rowWidth(withIconWidths) <= available;
            final withIcon = fitsWithIcons;
            final widths = withIcon ? withIconWidths : plainWidths;
            final cells = [
              for (var index = 0; index < segments.length; index++)
                cell(index, widths[index], withIcon: withIcon),
            ];
            final segmentRows =
                withIcon || rowWidth(widths) <= available
                    ? 1
                    : evenRows(widths, available);

            Widget body;
            if (captionSpan == null) {
              body = stacked(lines(cells, segmentRows));
            } else if (segmentRows == 1) {
              body = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    captionSpan,
                    key: const ValueKey('match-segment-caption'),
                    maxLines: 1,
                    softWrap: false,
                  ),
                  const SizedBox(height: captionGap),
                  ...lines(cells, 1),
                ],
              );
            } else {
              // The caption joins the flow: two even rows in exactly the
              // caption + gap + line height.
              final items = [
                Container(
                  key: const ValueKey('match-segment-caption'),
                  width: captionItemWidth,
                  height: rowHeight,
                  alignment: Alignment.center,
                  child: Text.rich(
                    captionSpan,
                    maxLines: 1,
                    softWrap: false,
                    strutStyle: strut,
                  ),
                ),
                ...cells,
              ];
              final flowRows = evenRows([
                captionItemWidth,
                ...widths,
              ], available);
              final rows = lines(items, flowRows);
              body =
                  flowRows <= 2
                      ? SizedBox(
                        height: captionHeight + captionGap + rowHeight,
                        child: Column(
                          mainAxisAlignment:
                              rows.length == 1
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.spaceBetween,
                          children: rows,
                        ),
                      )
                      : stacked(rows);
            }
            return Center(child: body);
          },
        ),
      ),
    );
  }
}
