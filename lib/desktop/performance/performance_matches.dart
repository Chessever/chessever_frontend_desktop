import 'dart:math' as math;

import 'package:chessever/desktop/performance/performance_look.dart';
import 'package:chessever/desktop/performance/performance_table.dart';
import 'package:chessever/desktop/widgets/player_name_link.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// A knockout, match by match: the score as a line, and every game under it.
class PerformanceMatches extends StatelessWidget {
  const PerformanceMatches({
    super.key,
    required this.story,
    required this.heads,
    required this.width,
    required this.shown,
    required this.actions,
    required this.now,
  });

  final PerformanceStory story;
  final List<PerformanceHead> heads;
  final double width;
  final ValueNotifier<int?> shown;
  final PerformanceActions actions;
  final DateTime now;

  /// Games of the event that belong to none of its matches.
  static List<PerformanceGame> others(PerformanceStory story) {
    final known = {for (final match in story.matches) ...match.games};
    return [
      for (final game in story.games)
        if (!known.contains(game)) game,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final next = story.live ? story.nextStage : null;
    final start = story.event?.nextRoundStart?.toLocal();
    final line = BorderSide(color: colors.divider);
    final rest = others(story);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: PerformanceTable.headHeight,
            padding: const EdgeInsets.only(bottom: 9),
            alignment: Alignment.bottomLeft,
            decoration: BoxDecoration(border: Border(bottom: line)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final head in heads) ...[
                  PerformanceHeadText(head),
                  SizedBox(width: width < 600 ? 20 : 44),
                ],
              ],
            ),
          ),
          for (final match in story.matches)
            _Match(
              match: match,
              tone: story.tone,
              width: width,
              line: line,
              shown: shown,
              actions: actions,
            ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      next,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.foreground,
                      ),
                    ),
                  ),
                  Text(
                    start == null
                        ? 'Next'
                        : performanceWhen(context, start, now),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.metadata,
                    ),
                  ),
                ],
              ),
            ),
          if (rest.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 6),
              child: Text(
                'Other games',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.metadata,
                ),
              ),
            ),
            for (final game in rest)
              PerformanceGameTarget(
                game: game,
                actions: actions,
                child: SizedBox(
                  height: 36,
                  child: PerformanceOpponentLine(
                    line: PerformanceLine(round: game.round, game: game),
                    width: math.min(width, 470),
                    actions: actions,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.match,
    required this.tone,
    required this.width,
    required this.line,
    required this.shown,
    required this.actions,
  });

  final PerformanceMatch match;
  final PerformanceTone tone;
  final double width;
  final BorderSide line;
  final ValueNotifier<int?> shown;
  final PerformanceActions actions;

  static const _disc = 28.0;
  static const _pitch = 37.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final won = match.won;
    final opponent = match.opponent;
    final first = match.games.first;
    final name = first.pairName ?? opponent.displayName;
    final started = [
      for (final game in match.games)
        if (game.score != null || game.isPlaying) game,
    ];
    final pitch = math.min(
      _pitch,
      started.length > width / 30
          ? _pitch
          : width / math.max(1, started.length),
    );
    // A short match is said by its score; a long one has a story.
    final hasLine = match.finished >= 6 && pitch * started.length <= width + 1;
    final result =
        won == null
            ? match.isLive
                ? 'Playing now'
                : match.hasStarted
                ? 'Not decided yet'
                : 'Not started'
            : won
            ? 'Won'
            : 'Lost';
    return Container(
      padding: const EdgeInsets.only(top: 20, bottom: 24),
      decoration: BoxDecoration(border: Border(bottom: line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  match.stage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.metadata,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                result,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color:
                      won == null
                          ? match.isLive
                              ? colors.accent
                              : colors.metadata
                          : won
                          ? colors.positive
                          : colors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      PerformanceFlag(
                        opponent.federation.trim().isEmpty
                            ? opponent.countryCode
                            : opponent.federation,
                        height: 17,
                      ),
                      const SizedBox(width: 10),
                      if (first.pairName == null &&
                          opponent.title.isNotEmpty) ...[
                        Text(
                          opponent.title,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: colors.highlight,
                          ),
                        ),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: PlayerNameLink(
                          playerName: name,
                          onTap: () => actions.openOpponent(first),
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (match.opponentRating > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          '${match.opponentRating}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: colors.metadata,
                            fontFeatures: performanceFigures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (match.finished > 0)
                  Text.rich(
                    TextSpan(
                      text: performancePoints(match.mine),
                      children: [
                        TextSpan(
                          text: ' – ${performancePoints(match.theirs)}',
                          style: TextStyle(color: colors.metadata),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.1,
                      letterSpacing: -.5,
                      fontWeight: FontWeight.w700,
                      color: colors.foreground,
                      fontFeatures: performanceFigures,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: hasLine ? 4 : 12),
          if (hasLine)
            SizedBox(
              height: 74,
              child: CustomPaint(
                painter: _LeadPainter(
                  scores: [for (final game in started) game.score],
                  pitch: pitch,
                  color:
                      tone == PerformanceTone.none
                          ? colors.foreground
                          : tone.ink(context),
                  level: Color.lerp(colors.divider, colors.foreground, .12)!,
                ),
              ),
            ),
          Wrap(
            runSpacing: 6,
            children: [
              for (final game in started)
                SizedBox(
                  width: pitch,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PerformanceGameTarget(
                      game: game,
                      actions: actions,
                      child: ValueListenableBuilder<int?>(
                        valueListenable: shown,
                        child: PerformanceDisc(
                          game,
                          size: math.min(_disc, pitch - 4),
                        ),
                        builder:
                            (context, index, disc) => Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  width: 2,
                                  color:
                                      index == game.index
                                          ? colors.accent
                                          : Colors.transparent,
                                ),
                              ),
                              child: disc,
                            ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How far ahead the player was after each game: up is ahead, the dots are
/// level.
class _LeadPainter extends CustomPainter {
  const _LeadPainter({
    required this.scores,
    required this.pitch,
    required this.color,
    required this.level,
  });

  final List<double?> scores;
  final double pitch;
  final Color color;
  final Color level;

  @override
  void paint(Canvas canvas, Size size) {
    final leads = <double>[];
    var lead = 0.0;
    for (final score in scores) {
      if (score == null) break;
      leads.add(lead += 2 * score - 1);
    }
    if (leads.isEmpty) return;
    final low = leads.fold(0.0, math.min), high = leads.fold(0.0, math.max);
    double x(int game) => pitch * game + 18;
    double y(double lead) =>
        12 + (high - lead) * (size.height - 24) / math.max(4, high - low);
    final dots = Paint()..color = level;
    for (var at = x(0); at <= x(leads.length - 1); at += 7) {
      canvas.drawCircle(Offset(at, y(0)), 1, dots);
    }
    final path = Path()..moveTo(x(0), y(leads.first));
    for (final (index, lead) in leads.indexed.skip(1)) {
      path.lineTo(x(index), y(lead));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final fill = Paint()..color = color;
    for (final (index, lead) in leads.indexed) {
      canvas.drawCircle(
        Offset(x(index), y(lead)),
        index == leads.length - 1 ? 6 : 3,
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_LeadPainter old) =>
      old.color != color ||
      old.level != level ||
      old.pitch != pitch ||
      old.scores.join() != scores.join();
}
