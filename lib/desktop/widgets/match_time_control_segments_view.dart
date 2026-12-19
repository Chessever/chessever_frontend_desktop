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

String _semanticsLabel(MatchTimeControlSegment segment) =>
    '${segment.label}, games ${segment.firstGame} to ${segment.lastGame}'
    '${segment.finishedGames > 0 ? ', ${matchSegmentScoreLabel(segment)}' : ''}';

const TextStyle _labelStyle = TextStyle(
  fontSize: 10,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.2,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// The board rail's divider before a match's run of games at one time
/// control: the speed icon and clock on the left, a hairline, the segment's
/// score on the right. Muted, so it reads as a quiet sub-heading under the
/// match header.
class MatchSegmentDivider extends StatelessWidget {
  const MatchSegmentDivider({super.key, required this.segment});

  final MatchTimeControlSegment segment;

  @override
  Widget build(BuildContext context) {
    final muted = context.chessColors.metadata;
    final style = _labelStyle.copyWith(color: muted);
    return Semantics(
      container: true,
      label: _semanticsLabel(segment),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 12, 1),
          child: Row(
            children: [
              Icon(matchTempoIcon(segment.tempo), size: 11, color: muted),
              const SizedBox(width: 3),
              Text(segment.label, maxLines: 1, style: style),
              const SizedBox(width: 7),
              Expanded(
                child: SizedBox(
                  height: 1,
                  child: ColoredBox(color: context.chessColors.divider),
                ),
              ),
              if (segment.finishedGames > 0) ...[
                const SizedBox(width: 7),
                Text(
                  matchSegmentScoreLabel(segment),
                  maxLines: 1,
                  style: style,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's segment line: `⚡5+1 3–4 · ⚡3+1 3–5 · 🚀1+1 2.5–4.5`,
/// side A's score first. Wraps under itself on a narrow header.
class MatchSegmentStrip extends StatelessWidget {
  const MatchSegmentStrip({
    super.key,
    required this.segments,
    this.decimalPoints = false,
  });

  final List<MatchTimeControlSegment> segments;

  /// Write halves as `2.5`, matching a header whose total reads `8.5`.
  final bool decimalPoints;

  @override
  Widget build(BuildContext context) {
    final muted = context.chessColors.metadata;
    final style = _labelStyle.copyWith(color: muted, fontSize: 10.5);
    final scoreStyle = style.copyWith(color: context.chessColors.secondary);
    return Semantics(
      container: true,
      label: segments.map(_semanticsLabel).join('; '),
      child: ExcludeSemantics(
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 2,
          children: [
            for (final segment in segments)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(matchTempoIcon(segment.tempo), size: 11, color: muted),
                  const SizedBox(width: 2),
                  Text(segment.label, maxLines: 1, style: style),
                  if (segment.finishedGames > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      matchSegmentScoreLabel(segment, decimal: decimalPoints),
                      maxLines: 1,
                      style: scoreStyle,
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
