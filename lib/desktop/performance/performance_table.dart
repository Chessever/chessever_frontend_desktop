import 'dart:math' as math;

import 'package:chessever/desktop/performance/performance_look.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/official_player_result_row.dart';
import 'package:chessever/desktop/widgets/plain_desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/player_name_link.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/screens/standings/performance/performance_words.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// What the card does with one of its games.
class PerformanceActions {
  const PerformanceActions({
    required this.open,
    required this.openInBackground,
    required this.menu,
    required this.openOpponent,
    required this.point,
  });

  final ValueChanged<PerformanceGame> open;
  final ValueChanged<PerformanceGame> openInBackground;
  final void Function(PerformanceGame game, Offset position) menu;
  final ValueChanged<PerformanceGame> openOpponent;

  /// The pointer rests on a game (null: it left).
  final ValueChanged<PerformanceGame?> point;
}

/// A result without a game on file has no board to open.
bool performanceOpens(PerformanceGame game) => game.game.gameId.isNotEmpty;

/// One number with its word, over the column it belongs to. The number is
/// empty where games on several rating lists have none in common.
typedef PerformanceHead = ({String value, String label, Color? color});

class PerformanceHeadText extends StatelessWidget {
  const PerformanceHeadText(this.head, {super.key});

  final PerformanceHead head;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        head.value,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: TextStyle(
          fontSize: 24,
          height: 28 / 24,
          letterSpacing: -.4,
          fontWeight: FontWeight.w700,
          color: head.color ?? context.chessColors.foreground,
          fontFeatures: performanceFigures,
        ),
      ),
      Text(
        head.label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: TextStyle(
          fontSize: 13,
          height: 17 / 13,
          fontWeight: FontWeight.w500,
          color: context.chessColors.metadata,
        ),
      ),
    ],
  );
}

/// A row of the table: a game, a round without one, or the last place of
/// somebody who left.
@immutable
class PerformanceLine {
  const PerformanceLine({this.round, this.game, this.place, this.note});

  final int? round;
  final PerformanceGame? game;

  /// The place after this round.
  final int? place;

  /// Said where there is no game: "Bye".
  final String? note;

  /// Every round of the path with its games, then what the path does not
  /// know yet: the round being played.
  static List<PerformanceLine> of(PerformanceStory story) {
    if (story.steps.isEmpty) {
      return [
        for (final game in story.games)
          PerformanceLine(round: game.round ?? game.index + 1, game: game),
      ];
    }
    final rest = story.games.toList();
    final lines = <PerformanceLine>[];
    for (final step in story.steps) {
      final own = [
        for (final game in rest)
          if (identical(game, step.game) || game.round == step.round) game,
      ]..sort(
        // The game that counts stands beside the place.
        (a, b) =>
            identical(a, step.game)
                ? -1
                : identical(b, step.game)
                ? 1
                : a.index.compareTo(b.index),
      );
      rest.removeWhere(own.contains);
      if (own.isEmpty) {
        lines.add(
          PerformanceLine(
            round: step.round,
            place: step.place,
            note: step.bye ? 'Bye' : 'No game',
          ),
        );
        continue;
      }
      for (final (index, game) in own.indexed) {
        lines.add(
          PerformanceLine(
            round: step.round,
            game: game,
            place: index == 0 ? step.place : null,
          ),
        );
      }
    }
    for (final game in rest) {
      lines.add(PerformanceLine(round: game.round, game: game));
    }
    if (story.leftEarly) {
      lines.add(
        PerformanceLine(
          note: story.live ? 'Place now' : 'Final place',
          place: story.entry!.place,
        ),
      );
    }
    return lines;
  }
}

/// "Today at 8:30 PM".
String performanceWhen(BuildContext context, DateTime at, DateTime now) {
  final here = now.toLocal();
  final days =
      DateTime.utc(
        at.year,
        at.month,
        at.day,
      ).difference(DateTime.utc(here.year, here.month, here.day)).inDays;
  final clock = DateFormat(
    MediaQuery.alwaysUse24HourFormatOf(context) ? 'HH:mm' : 'h:mm\u00A0a',
  ).format(at);
  return switch (days) {
    0 => 'Today at $clock',
    1 => 'Tomorrow at $clock',
    < 7 => '${DateFormat('EEEE').format(at)} at $clock',
    _ => '${DateFormat('MMMM d').format(at)} at $clock',
  };
}

/// The four questions of the card side by side: who was played, the place
/// after each round, what each game did to the rating, and how far ahead of
/// the expected score the player stood.
class PerformanceTable extends StatelessWidget {
  const PerformanceTable({
    super.key,
    required this.story,
    required this.lines,
    required this.width,
    required this.rowHeight,
    required this.waiting,
    required this.shown,
    required this.actions,
    required this.games,
    required this.rating,
    required this.ratingFrom,
    required this.performance,
    required this.now,
  });

  static const headHeight = 60.0;

  final PerformanceStory story;
  final List<PerformanceLine> lines;
  final double width;
  final double rowHeight;

  /// The event is still being read: the places will follow.
  final bool waiting;

  /// The game on the board, by [PerformanceGame.index].
  final ValueNotifier<int?> shown;
  final PerformanceActions actions;
  final PerformanceHead games;
  final PerformanceHead? rating;

  /// The rating the player came with; 0 when there is not one.
  final int ratingFrom;
  final PerformanceHead? performance;
  final DateTime now;

  static bool hasNextRound(PerformanceStory story) =>
      story.live &&
      !story.leftEarly &&
      story.event?.nextRoundStart != null &&
      !story.games.any((game) => game.isPlaying);

  /// How many rows the table takes, with the seed on top.
  static int rows(PerformanceStory story, List<PerformanceLine> lines) =>
      lines.length + 1 + (hasNextRound(story) ? 1 : 0);

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final hasPlaces = story.steps.isNotEmpty || waiting;
    final wide = width >= 640;
    final ratingWidth = rating == null ? 0.0 : 88.0;
    final gamesWidth =
        math
            .min(
              470.0,
              width *
                  (hasPlaces
                      ? wide
                          ? .47
                          : .6
                      : .52),
            )
            .roundToDouble();
    final hasBars = performance != null && (wide || !hasPlaces);
    final placeWidth =
        hasPlaces
            ? ((width - gamesWidth - ratingWidth) * (hasBars ? .56 : 1))
                .roundToDouble()
            : 0.0;
    final barsLeft = gamesWidth + placeWidth + ratingWidth;
    final bars =
        hasBars
            ? _Bars.fit(
              story,
              width: width - barsLeft,
              cap: hasPlaces ? 80 : 120,
            )
            : null;
    final rungOf = {
      for (final rung in story.tower.rungs)
        if (rung.game != null) rung.game!: rung,
    };
    final lastBar =
        lines
            .map((line) => rungOf[line.game])
            .nonNulls
            .where((rung) => rung.game!.expected != null)
            .lastOrNull;
    final next = hasNextRound(story);
    final quiet = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: colors.metadata,
      fontFeatures: performanceFigures,
    );
    final entry = story.entry;

    Widget cell(double width, Widget? child) => SizedBox(
      width: width,
      child:
          child == null
              ? null
              : Align(alignment: Alignment.centerLeft, child: child),
    );
    final hairline = BorderSide(
      color: Color.lerp(colors.background, colors.divider, .6)!,
    );

    final table = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: headHeight,
          padding: const EdgeInsets.only(bottom: 9),
          alignment: Alignment.bottomLeft,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Color.lerp(colors.divider, colors.foreground, .1)!,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(width: gamesWidth, child: PerformanceHeadText(games)),
              if (hasPlaces)
                SizedBox(
                  width: placeWidth,
                  child:
                      story.steps.isEmpty
                          ? null
                          : PerformanceHeadText((
                            value: storyPlace(entry!.place),
                            label: 'Place of ${story.event!.table.length}',
                            color:
                                story.tone == PerformanceTone.none
                                    ? null
                                    : story.tone.ink(context),
                          )),
                ),
              if (rating case final head?)
                SizedBox(width: ratingWidth, child: PerformanceHeadText(head)),
              if (hasBars) Expanded(child: PerformanceHeadText(performance!)),
            ],
          ),
        ),
        Container(
          height: rowHeight,
          decoration: BoxDecoration(border: Border(bottom: hairline)),
          child: Row(
            children: [
              cell(gamesWidth + placeWidth, null),
              if (rating != null)
                cell(
                  ratingWidth,
                  ratingFrom > 0 ? Text('$ratingFrom', style: quiet) : null,
                ),
              if (bars != null)
                Expanded(
                  child: _Expected(bars: bars, story: story, style: quiet),
                ),
            ],
          ),
        ),
        for (final line in lines)
          _Row(
            line: line,
            height: rowHeight,
            hairline: hairline,
            gamesWidth: gamesWidth,
            placeWidth: placeWidth,
            ratingWidth: ratingWidth,
            bars: bars,
            rung: rungOf[line.game],
            isLastBar: lastBar != null && identical(rungOf[line.game], lastBar),
            shown: shown,
            actions: actions,
          ),
        if (next)
          SizedBox(
            height: rowHeight,
            child: Row(
              children: [
                SizedBox(
                  width: 29,
                  child: Text(
                    story.steps.isEmpty ? '' : '${story.steps.last.round + 1}',
                    style: quiet,
                  ),
                ),
                Text(
                  'Next round',
                  style: quiet.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  performanceWhen(
                    context,
                    story.event!.nextRoundStart!.toLocal(),
                    now,
                  ),
                  style: quiet,
                ),
              ],
            ),
          ),
      ],
    );
    return SizedBox(
      width: width,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (bars != null)
            Positioned(
              left: barsLeft + bars.zero,
              top: headHeight,
              width: 1,
              height: rowHeight * (lines.length + 1),
              child: ColoredBox(
                color: Color.lerp(colors.divider, colors.foreground, .1)!,
              ),
            ),
          table,
          if (story.steps.isNotEmpty)
            Positioned(
              left: gamesWidth,
              top: headHeight,
              width: placeWidth,
              height: rowHeight * (lines.length + 1) + (next ? rowHeight : 0),
              child: IgnorePointer(
                child: _Places(
                  story: story,
                  lines: lines,
                  width: placeWidth,
                  rowHeight: rowHeight,
                  goesOn: next,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The scale of the last column: points above or below the expected score.
class _Bars {
  const _Bars({
    required this.width,
    required this.zero,
    required this.unit,
    required this.end,
  });

  factory _Bars.fit(
    PerformanceStory story, {
    required double width,
    required double cap,
  }) {
    var low = 0.0, high = 0.0, end = 0.0;
    for (final rung in story.tower.rungs) {
      low = math.min(low, rung.to);
      high = math.max(high, rung.to);
      end = rung.to;
    }
    // The total stands beside the last bar.
    final left = end < 0 ? 46.0 : 6.0, right = end < 0 ? 6.0 : 46.0;
    final unit = math.min(
      cap,
      math.max(1.0, width - left - right) / math.max(1.2, high - low),
    );
    return _Bars(width: width, zero: left - low * unit, unit: unit, end: end);
  }

  final double width;
  final double zero;
  final double unit;
  final double end;

  double at(double points) => zero + points * unit;
}

/// "7.9 expected", beside the line all the bars start from.
class _Expected extends StatelessWidget {
  const _Expected({
    required this.bars,
    required this.story,
    required this.style,
  });

  final _Bars bars;
  final PerformanceStory story;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final number = story.tower.expected.toStringAsFixed(1);
    final left = bars.zero, right = bars.width - bars.zero;
    final whole = '$number expected';
    final wide = performanceTextWidth(context, whole, style) + 14;
    final onLeft = left > right || right < 30;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: onLeft ? null : bars.zero + 9,
          right: onLeft ? bars.width - bars.zero + 9 : null,
          top: 0,
          bottom: 0,
          child: Center(
            child: Text(
              math.max(left, right) >= wide ? whole : number,
              maxLines: 1,
              softWrap: false,
              style: style,
            ),
          ),
        ),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.bars,
    required this.from,
    required this.to,
    required this.color,
    required this.trail,
  });

  final _Bars bars;
  final double from;
  final double to;
  final Color color;
  final Color trail;

  @override
  void paint(Canvas canvas, Size size) {
    const thick = 8.0;
    final top = (size.height - thick) / 2;
    // What was gained or lost before this game.
    final near = from * to <= 0 ? 0.0 : (from.abs() < to.abs() ? from : to);
    if (near != 0) {
      canvas.drawRect(
        Rect.fromLTRB(
          math.min(bars.zero, bars.at(near)),
          top,
          math.max(bars.zero, bars.at(near)),
          top + thick,
        ),
        Paint()..color = trail,
      );
    }
    final left = bars.at(math.min(from, to));
    final wide = math.max(4.0, (to - from).abs() * bars.unit);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, wide, thick),
        const Radius.circular(thick / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.from != from ||
      old.to != to ||
      old.color != color ||
      old.trail != trail ||
      old.bars.zero != bars.zero ||
      old.bars.unit != bars.unit;
}

class _Row extends StatelessWidget {
  const _Row({
    required this.line,
    required this.height,
    required this.hairline,
    required this.gamesWidth,
    required this.placeWidth,
    required this.ratingWidth,
    required this.bars,
    required this.rung,
    required this.isLastBar,
    required this.shown,
    required this.actions,
  });

  final PerformanceLine line;
  final double height;
  final BorderSide hairline;
  final double gamesWidth;
  final double placeWidth;
  final double ratingWidth;
  final _Bars? bars;
  final PerformanceRung? rung;
  final bool isLastBar;
  final ValueNotifier<int?> shown;
  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final game = line.game;
    // As the card's total rounds.
    final raw = game?.ratingChange;
    final change = raw == null ? null : (raw + .5).floor();
    final bars = this.bars;
    final rung = this.rung;
    final row = SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(bottom: hairline)),
        child: Row(
          children: [
            SizedBox(
              width: gamesWidth,
              child: PerformanceOpponentLine(
                line: line,
                width: gamesWidth,
                actions: actions,
              ),
            ),
            SizedBox(width: placeWidth),
            if (ratingWidth > 0)
              SizedBox(
                width: ratingWidth,
                child:
                    change == null
                        ? null
                        : Text(
                          change == 0 ? '0' : performanceSigned(change),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: performanceFigures,
                            color:
                                change == 0
                                    ? colors.foreground
                                    : change > 0
                                    ? colors.positive
                                    : colors.danger,
                          ),
                        ),
              ),
            if (bars != null)
              Expanded(
                child:
                    rung == null || rung.game?.expected == null
                        ? const SizedBox.shrink()
                        : Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _BarPainter(
                                  bars: bars,
                                  from: rung.from,
                                  to: rung.to,
                                  color:
                                      rung.to >= rung.from
                                          ? colors.positive
                                          : colors.danger,
                                  trail: colors.foreground.withValues(
                                    alpha: .11,
                                  ),
                                ),
                              ),
                            ),
                            if (isLastBar) _total(context, bars, rung),
                          ],
                        ),
              ),
          ],
        ),
      ),
    );
    if (game == null) return row;
    return PerformanceGameTarget(
      game: game,
      actions: actions,
      child: ValueListenableBuilder<int?>(
        valueListenable: shown,
        child: row,
        builder:
            (context, index, row) => Stack(
              clipBehavior: Clip.none,
              children: [
                if (index == game.index)
                  Positioned(
                    left: -10,
                    right: -10,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.foreground.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                row!,
              ],
            ),
      ),
    );
  }

  Widget _total(BuildContext context, _Bars bars, PerformanceRung rung) {
    final value = double.parse(rung.to.toStringAsFixed(1));
    if (value == 0) return const SizedBox.shrink();
    final up = value > 0;
    final colors = context.chessColors;
    final edge = bars.at(
      up ? math.max(rung.from, rung.to) : math.min(rung.from, rung.to),
    );
    return Positioned(
      left: up ? edge + 9 : null,
      right: up ? null : bars.width - edge + 9,
      top: 0,
      bottom: 0,
      child: Center(
        child: Text(
          performanceSigned(value, digits: 1),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            fontFeatures: performanceFigures,
            color: up ? colors.positive : colors.danger,
          ),
        ),
      ),
    );
  }
}

/// Everything a mouse can do to a game: rest on it, open it here or in a new
/// tab, or ask for its menu.
class PerformanceGameTarget extends StatelessWidget {
  const PerformanceGameTarget({
    super.key,
    required this.game,
    required this.actions,
    required this.child,
  });

  final PerformanceGame game;
  final PerformanceActions actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final opens = performanceOpens(game);
    final result = switch (game.score) {
      1 => 'won',
      .5 => 'drawn',
      0 => 'lost',
      _ => game.isPlaying ? 'being played' : 'not finished',
    };
    return Semantics(
      container: true,
      button: opens,
      label:
          '${game.title}, against ${game.opponent.displayName}, $result'
          '${opens ? '. Open the game' : ''}',
      child: MouseRegion(
        cursor: opens ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => actions.point(game),
        onExit: (_) => actions.point(null),
        child:
            !opens
                ? child
                : Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (event.buttons & kTertiaryButton != 0) {
                      actions.openInBackground(game);
                    } else if (event.buttons & kSecondaryMouseButton != 0) {
                      actions.menu(game, event.position);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap:
                        () =>
                            isNewTabModifierPressed()
                                ? actions.openInBackground(game)
                                : actions.open(game),
                    child: child,
                  ),
                ),
      ),
    );
  }
}

/// Round, result, and who was on the other side.
class PerformanceOpponentLine extends StatelessWidget {
  const PerformanceOpponentLine({
    super.key,
    required this.line,
    required this.width,
    required this.actions,
  });

  final PerformanceLine line;
  final double width;
  final PerformanceActions actions;

  static const _name = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final game = line.game;
    final number = SizedBox(
      width: 29,
      child: Text(
        line.round == null ? '' : '${line.round}',
        maxLines: 1,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: colors.metadata,
          fontFeatures: performanceFigures,
        ),
      ),
    );
    final player = game?.opponent;
    final whole = game?.pairName ?? player?.displayName.trim() ?? '';
    if (game == null || player == null || whole.isEmpty) {
      return Row(
        children: [
          number,
          if (game != null) ...[
            PerformanceDisc(game, size: 26),
            const SizedBox(width: 10),
          ],
          Text(
            line.note ?? (game?.score == null ? 'No game' : 'Bye'),
            style: _name.copyWith(color: colors.metadata),
          ),
        ],
      );
    }
    final title = game.pairName == null ? player.title.trim() : '';
    final rating = game.opponentRating > 0 ? '${game.opponentRating}' : '';
    final ratingStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: colors.metadata,
      fontFeatures: performanceFigures,
    );
    final titleStyle = _name.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.highlight,
    );
    double wide(String text, TextStyle style) =>
        text.isEmpty ? 0 : performanceTextWidth(context, text, style);
    final label =
        game.isDecider
            ? 'Armageddon'
            : game.unplayed
            ? 'NP'
            : !performanceOpens(game) && game.score != null
            ? 'Not broadcast'
            : '';
    final room =
        width -
        29 -
        26 -
        10 -
        20 -
        10 -
        (title.isEmpty ? 0 : wide(title, titleStyle) + 6) -
        (rating.isEmpty ? 0 : wide(rating, ratingStyle) + 10) -
        (label.isEmpty ? 0 : wide(label, const TextStyle(fontSize: 12)) + 14) -
        14;
    final forms = performanceNameForms(whole);
    final name = forms.firstWhere(
      (form) => wide(form, _name) <= room,
      orElse: () => forms.last,
    );
    return Row(
      children: [
        number,
        PerformanceDisc(game, size: 26),
        const SizedBox(width: 10),
        PerformanceFlag(
          player.federation.trim().isEmpty
              ? player.countryCode
              : player.federation,
          height: 14,
        ),
        const SizedBox(width: 10),
        if (title.isNotEmpty) ...[
          Text(title, style: titleStyle),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: PlayerNameLink(
            playerName: name,
            semanticLabel: 'Open $whole score card',
            onTap: () => actions.openOpponent(game),
            fontSize: _name.fontSize!,
            fontWeight: _name.fontWeight!,
          ),
        ),
        if (rating.isNotEmpty) ...[
          const SizedBox(width: 10),
          Text(rating, style: ratingStyle),
        ],
        if (label.isNotEmpty) ...[
          const SizedBox(width: 8),
          if (game.isDecider)
            Text(label, style: ratingStyle.copyWith(fontSize: 12))
          else
            PlainDesktopTooltip(
              message: ScoreCardResultLabel.explanation(game.unplayed),
              child: ScoreCardResultLabel(
                compact: false,
                nonPlayed: game.unplayed,
              ),
            ),
        ],
        const SizedBox(width: 14),
      ],
    );
  }
}

/// The map: the place after every round, first on the left.
class _Places extends StatelessWidget {
  const _Places({
    required this.story,
    required this.lines,
    required this.width,
    required this.rowHeight,
    required this.goesOn,
  });

  final PerformanceStory story;
  final List<PerformanceLine> lines;
  final double width;
  final double rowHeight;
  final bool goesOn;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final seed = story.entry!.seed;
    final tone = story.tone;
    final line =
        tone == PerformanceTone.none ? colors.foreground : tone.ink(context);
    final placed = [
      for (final (index, line) in lines.indexed)
        if (line.place != null) (index: index, place: line.place!),
    ];
    final lane = performanceLane(
      [if (seed != null) seed, for (final step in placed) step.place],
      from: 20,
      to: width - 62,
    );
    const chip = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1,
      fontFeatures: performanceFigures,
    );
    final last = chip.copyWith(fontSize: 17);
    double y(int row) => rowHeight * (row + .5);
    final seedAt = seed == null ? null : Offset(lane(seed), y(0));
    final places = [
      for (final step in placed) Offset(lane(step.place), y(step.index + 1)),
    ];
    final label = seed == null ? '' : 'Seeded ${storyPlace(seed)}';
    final quiet = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: colors.metadata,
      fontFeatures: performanceFigures,
    );
    final labelWidth = performanceTextWidth(context, label, quiet);
    final before = (seedAt?.dx ?? 0) + 14 + labelWidth > width - 8;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: PerformancePathPainter(
              points: [if (seedAt != null) seedAt, ...places],
              color: line,
              stroke: 2.5,
              turns: [
                for (final step in placed.skip(seed == null ? 1 : 0))
                  rowHeight * (step.index + 1),
              ],
              bend: 8,
              tail: goesOn ? rowHeight * .55 : 0,
            ),
          ),
        ),
        if (seedAt != null) ...[
          Positioned(
            left: seedAt.dx - 6.5,
            top: seedAt.dy - 6.5,
            width: 13,
            height: 13,
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: line),
            ),
          ),
          Positioned(
            left: before ? null : seedAt.dx + 14,
            right: before ? width - seedAt.dx + 14 : null,
            top: 0,
            height: rowHeight,
            child: Center(
              child: Text(label, maxLines: 1, softWrap: false, style: quiet),
            ),
          ),
        ],
        for (final (index, step) in placed.indexed)
          () {
            final isLast = index == placed.length - 1;
            final text = storyPlace(step.place);
            final style = isLast ? last : chip;
            final wide =
                performanceTextWidth(context, text, style) + (isLast ? 24 : 18);
            final high = math.min(isLast ? 32.0 : 24.0, rowHeight - 2);
            final own = performancePlaceColors(context, step.place);
            final (fill, ink) =
                isLast
                    ? (tone.ink(context), tone.onInk(context))
                    : own ??
                        (
                          colors.isLight
                              ? const Color(0xFFDCDCE2)
                              : const Color(0xFF303034),
                          colors.foreground,
                        );
            return Positioned(
              left: places[index].dx - wide / 2,
              top: places[index].dy - high / 2,
              width: wide,
              height: high,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: const StadiumBorder(),
                ),
                child: Center(
                  child: Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    style: style.copyWith(color: ink),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}
