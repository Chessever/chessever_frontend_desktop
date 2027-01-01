import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_about_race.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_story.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// Everyone against everyone: a row and a column for each player of a round
/// robin, as it stood after the round the time under it stands at.
class EventCrossTable extends StatefulWidget {
  const EventCrossTable({
    super.key,
    required this.about,
    required this.at,
    required this.selected,
    required this.onPick,
    required this.onPoint,
    required this.onPlayer,
  });

  final EventAbout about;
  final int at;
  final (String, String)? selected;
  final void Function(String a, String b) onPick;

  /// The pair under the pointer, and null when it leaves.
  final ValueChanged<(String, String)?> onPoint;
  final ValueChanged<String> onPlayer;

  @override
  State<EventCrossTable> createState() => _EventCrossTableState();
}

class _EventCrossTableState extends State<EventCrossTable> {
  (String, String)? _hot;

  void _point((String, String)? pair) {
    if (_hot == pair) return;
    setState(() => _hot = pair);
    widget.onPoint(pair);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final about = widget.about;
    final race = about.race;
    final rows = <({PlayerCard card, String key, int place, String end})>[
      if (race == null)
        for (final (i, player) in about.players.indexed)
          (
            card: player,
            key: eventPlayerKey(player),
            place: i + 1,
            end: switch (about.ratingOf(player)) {
              > 0 && final rating => '$rating',
              _ => '',
            },
          )
      else
        for (final racer in race.lanes()[widget.at.clamp(0, race.last)])
          (
            card: racer.card,
            key: racer.key,
            place:
                widget.at >= race.last
                    ? about.placeOf(racer)
                    : race.place(racer, widget.at),
            end: pointsText(race.pointsAt(racer, widget.at)),
          ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 620;
        final head = narrow ? 96.0 : 184.0;
        // A rating has four figures.
        final tail =
            race == null
                ? narrow
                    ? 40.0
                    : 54.0
                : narrow
                ? 34.0
                : 50.0;
        const gap = 2.0;
        final cell =
            (box.maxWidth - head - tail - gap * (rows.length + 1)) /
            rows.length;
        final high = narrow ? 25.0 : 31.0;
        final face = math.min(cell, narrow ? 26.0 : 39.0);

        Widget headFace(PlayerCard card, String key) => SizedBox(
          width: cell,
          child: Center(
            child: AboutTap(
              onTap: () => widget.onPlayer(key),
              label: about.names.full(card),
              builder:
                  (context, hot) => Container(
                    foregroundDecoration:
                        hot || _hot?.$2 == key
                            ? BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: colors.accent,
                                width: 2,
                              ),
                            )
                            : null,
                    child: EventPhoto.face(card, size: face),
                  ),
            ),
          ),
        );

        return MouseRegion(
          onExit: (_) => _point(null),
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(width: head),
                  for (final row in rows) ...[
                    const SizedBox(width: gap),
                    headFace(row.card, row.key),
                  ],
                  SizedBox(width: tail + gap),
                ],
              ),
              const SizedBox(height: 4),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: gap),
                  child: SizedBox(
                    height: high,
                    child: Row(
                      children: [
                        SizedBox(
                          width: head,
                          child: _name(context, row, narrow),
                        ),
                        for (final other in rows) ...[
                          const SizedBox(width: gap),
                          SizedBox(
                            width: cell,
                            child:
                                other.key == row.key
                                    ? CustomPaint(
                                      size: Size.infinite,
                                      painter: _Hatch(colors.divider),
                                    )
                                    : _cell(context, row.key, other.key, cell),
                          ),
                        ],
                        const SizedBox(width: gap),
                        SizedBox(
                          width: tail,
                          child: Text(
                            row.end,
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            style: aboutText(
                              context,
                              size: race == null || narrow ? 14 : 16,
                              weight: FontWeight.w700,
                              figures: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _name(
    BuildContext context,
    ({PlayerCard card, String key, int place, String end}) row,
    bool narrow,
  ) {
    final colors = context.chessColors;
    return AboutTap(
      onTap: () => widget.onPlayer(row.key),
      label: '${row.place}. ${widget.about.names.full(row.card)}',
      builder: (context, hot) {
        final lit = hot || _hot?.$1 == row.key;
        return Row(
          children: [
            SizedBox(
              width: narrow ? 21 : 26,
              child: Padding(
                padding: EdgeInsets.only(right: narrow ? 5 : 8),
                child: Text(
                  '${row.place}',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: aboutText(
                    context,
                    size: narrow ? 12 : 13,
                    color: colors.metadata,
                    figures: true,
                  ),
                ),
              ),
            ),
            if (!narrow) ...[
              EventPhoto.face(row.card, size: 26),
              const SizedBox(width: 9),
            ],
            Flexible(
              child: AboutSnug(
                widget.about.names.short(row.card),
                least: .8,
                style: aboutText(
                  context,
                  size: narrow ? 13 : 14,
                  weight: FontWeight.w500,
                  color: lit ? colors.accent : null,
                ),
              ),
            ),
            if (!narrow) EventLoved(row.card),
          ],
        );
      },
    );
  }

  Widget _cell(BuildContext context, String a, String b, double width) {
    final colors = context.chessColors;
    final about = widget.about;
    final total = about.steps.total;
    final rounds = [
      for (final round in about.games.between(a, b))
        if (about.steps.ofGame(round.game) case final step? when step <= total)
          (step, round),
    ];
    final race = about.race;
    final now = about.live && race != null && widget.at >= race.last;
    final points = <double>[];
    var playing = false;
    for (final (step, round) in rounds) {
      if (race == null || race.byRound && step > widget.at) continue;
      final mine = round.points;
      if (mine != null) {
        points.add(mine);
      } else if (now && round.live) {
        playing = true;
      }
    }
    final style = aboutText(
      context,
      size: width < 26 ? 12 : 15,
      height: 1,
      weight: FontWeight.w700,
      figures: true,
    );
    Color? ground;
    Widget? child;
    Border? border;
    if (playing) {
      ground = colors.accent.withValues(alpha: .18);
      border = Border.all(color: colors.accent, width: 1.5);
      child = Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(shape: BoxShape.circle, color: colors.accent),
      );
    } else if (points.isNotEmpty) {
      final sum = points.fold(0.0, (a, b) => a + b);
      final share = sum / points.length;
      final (back, ink) = colors.resultColors(
        share > .5
            ? 1
            : share < .5
            ? 0
            : .5,
      );
      ground = back;
      if (colors.isLight && share < .5) {
        border = Border.all(color: colors.divider);
      }
      child = Text(
        points.map(pointsText).join(' '),
        maxLines: 1,
        softWrap: false,
        style: style.copyWith(
          color: ink,
          fontSize: points.length > 1 ? 13 : null,
        ),
      );
    } else {
      border = Border.all(color: colors.divider);
      if (race == null && rounds.isNotEmpty) {
        // Before the start: the round in which they meet.
        child = Text(
          rounds.map((round) => '${round.$1}').join(' '),
          maxLines: 1,
          style: style.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: colors.secondary,
          ),
        );
      }
    }
    final pair = (a, b);
    final chosen = widget.selected;
    final on =
        _hot == null && (chosen == pair || chosen == (b, a)) || _hot == pair;
    return AboutTap(
      onTap: () => widget.onPick(a, b),
      onPoint: (over) => over ? _point(pair) : null,
      radius: 4,
      selected: on,
      label:
          '${about.names.short(about.cards[a]!)} against '
          '${about.names.short(about.cards[b]!)}'
          '${points.isEmpty ? '' : ', ${points.map(pointsText).join(' and ')}'}',
      builder:
          (context, hot) => Container(
            alignment: Alignment.center,
            foregroundDecoration:
                on
                    ? BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.accent, width: 2),
                    )
                    : null,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: ground,
              border: border,
            ),
            child: child,
          ),
    );
  }
}

/// The square where a player would meet themselves.
class _Hatch extends CustomPainter {
  const _Hatch(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
    );
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 1.6;
    for (var x = -size.height; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Hatch old) => old.color != color;
}

/// Everybody of an open on the points they have: press play and they move.
/// Before the start they stand on their ratings.
class EventCrowd extends StatelessWidget {
  const EventCrowd({
    super.key,
    required this.about,
    required this.at,
    required this.selected,
    required this.onPick,
  });

  final EventAbout about;
  final int at;
  final String? selected;
  final ValueChanged<String> onPick;

  static const _height = 430.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final race = about.race;
    // The column of everyone, from the lowest: points in halves, or hundreds
    // of rating.
    final columns = <int, List<PlayerCard>>{};
    // Chess.com's ratings go higher than FIDE's.
    final top = about.online == null ? 27 : 33;
    int most, least;
    if (race == null) {
      for (final player in about.players) {
        final at = (about.ratingOf(player) / 100).floor().clamp(14, top);
        (columns[at] ??= []).add(player);
      }
      most = columns.keys.fold(0, math.max);
      least = columns.keys.fold(most, math.min);
    } else {
      for (final racer in race.lanesOfAll(at)) {
        final points = (race.pointsAt(racer, at) * 2).round();
        (columns[points] ??= []).add(racer.card);
      }
      most = columns.keys.fold(0, math.max);
      least = 0;
    }
    // The few far behind share one column: the many need the room.
    var joined = false;
    if (race == null || at > 3) {
      final all = about.players.length;
      var count = 0;
      final first = least;
      while (least < most) {
        count += columns[least]?.length ?? 0;
        if (count >= all * .03) break;
        least++;
      }
      for (var v = first; v < least; v++) {
        final behind = columns.remove(v);
        if (behind == null) continue;
        columns[least] = [...?columns[least], ...behind];
        joined = true;
      }
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth;
        final count = most - least + 1;
        final each = math.min(wide / count, wide / (wide < 560 ? 3.4 : 6));
        final left = (wide - each * count) / 2;
        const room = _height - 62;
        final longest = columns.values
            .map((column) => column.length)
            .fold(1, math.max);
        bool fits(double size) {
          final per = ((each - 5) / (size + 2)).floor();
          return per > 0 && (longest / per).ceil() * (size + 2) <= room;
        }

        var base = 44.0;
        while (base > 9 && !fits(base)) {
          base--;
        }
        final men = <Widget>[];
        for (var value = least; value <= most; value++) {
          final column = columns[value] ?? const <PlayerCard>[];
          if (column.isEmpty) continue;
          final large = math.min(
            math.min(each - 8, 64.0),
            (room + 8) / column.length - 19,
          );
          // The few in front stand one over the other, with their names.
          final few =
              (most - value < 4 || race == null) &&
              large >= 34 &&
              large > base &&
              (race != null || value >= 26);
          final size = few ? large : base;
          final per = few ? 1 : math.max(1, ((each - 5) / (size + 2)).floor());
          final x = left + (value - least) * each;
          final inset = (each - per * (size + 2)) / 2;
          for (final (i, player) in column.indexed) {
            final key = eventPlayerKey(player);
            men.add(
              AnimatedPositioned(
                key: ValueKey(key),
                duration: const Duration(milliseconds: 760),
                curve: aboutCurve,
                left: x + inset + (i % per) * (size + 2),
                top: _height - 44 - (i ~/ per + 1) * (size + (few ? 19 : 2)),
                width: size,
                height: size + (few ? 17 : 0),
                child: OverflowBox(
                  minWidth: 0,
                  maxWidth: math.max(size, each),
                  child: Column(
                    children: [
                      EventMan(
                        player: player,
                        name: about.names.full(player),
                        size: size,
                        selected: key == selected,
                        onTap: () => onPick(key),
                      ),
                      if (few)
                        SizedBox(
                          height: 17,
                          child: Text(
                            about.names.short(player),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: aboutText(context, size: 12, height: 1.35),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }
        }
        // In one order always, so that nobody is built anew on the way.
        men.sort(
          (a, b) => (a.key! as ValueKey<String>).value.compareTo(
            (b.key! as ValueKey<String>).value,
          ),
        );
        return SizedBox(
          height: _height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 42,
                height: 1,
                child: ColoredBox(color: colors.divider),
              ),
              for (var value = least; value <= most; value++)
                Positioned(
                  left: left + (value - least) * each,
                  width: each,
                  bottom: 0,
                  height: 40,
                  child: Column(
                    children: [
                      const SizedBox(height: 2),
                      AboutSnug(
                        race == null
                            ? value == least
                                ? 'under ${value * 100 + 100}'
                                : '${value * 100}${value == top ? '+' : ''}'
                            : '${value == least && joined ? '≤ ' : ''}'
                                '${pointsText(value / 2)}',
                        align: TextAlign.center,
                        style: aboutText(
                          context,
                          size: each < 34 ? 12 : 14,
                          height: 1.2,
                          weight: FontWeight.w700,
                          figures: true,
                        ),
                      ),
                      if (columns[value]?.length case final n?)
                        Text(
                          '$n',
                          style: aboutText(
                            context,
                            size: 11,
                            height: 1.3,
                            color: colors.metadata,
                          ),
                        ),
                    ],
                  ),
                ),
              ...men,
            ],
          ),
        );
      },
    );
  }
}

extension on EventRace {
  /// Everyone after [step], the best first.
  List<EventRacer> lanesOfAll(int step) => [...racers]..sort((a, b) {
    final byPoints = pointsAt(b, step).compareTo(pointsAt(a, step));
    return byPoints != 0 ? byPoints : b.card.rating.compareTo(a.card.rating);
  });
}
