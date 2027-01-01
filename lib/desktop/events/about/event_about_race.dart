import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_story.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/widgets/plain_desktop_tooltip.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A round robin or an open as a race: a bar for every player, as long as
/// their points after the round the time under it stands at.
class EventRaceView extends ConsumerWidget {
  const EventRaceView({
    super.key,
    required this.about,
    required this.race,
    required this.at,
    required this.onPlayer,
    required this.onPoint,
    required this.onStandings,
  });

  final EventAbout about;
  final EventRace race;
  final int at;
  final ValueChanged<String> onPlayer;
  final ValueChanged<String> onPoint;
  final VoidCallback? onStandings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final small = race.small;
    // Followed players keep a bar, however far behind they are.
    final loved = {
      if (!small)
        for (final racer in race.racers)
          if (watchIsFavorite(ref, racer.card)) racer.key,
    };
    final goOn = about.plan.goOn;
    final lanes =
        race.lanes(
          front: goOn > 0 ? 7 : 8,
          most: goOn > 0 ? 8 : 9,
          isLoved: (racer) => loved.contains(racer.key),
        )[at.clamp(0, race.last)];
    final last = at >= race.last;
    final playoff = race.playoff;
    final settled = playoff?.winner;
    final decided = last && about.after && settled != null;
    final order = [
      // Level on points, the playoff put one of them first.
      if (decided)
        for (final racer in lanes)
          if (racer.key == settled) racer,
      for (final racer in lanes)
        if (!decided || racer.key != settled) racer,
    ];
    final most = race.lead(at);
    final leaders = race.leaders(at).length;
    final single = most > 0 && (leaders == 1 || decided || last && about.after);
    final live = last && race.progress.playing;

    return LayoutBuilder(
      builder: (context, box) {
        // A finger needs a higher lane than the pointer.
        final base =
            box.maxWidth < 560
                ? 42.0
                : small
                ? 34.0
                : 38.0;
        final big = small ? 96.0 : 112.0;
        final wide = box.maxWidth - 52;
        final room = live ? (box.maxWidth < 620 ? .72 : .84) : .93;
        var top = 0.0;
        double? cut;
        final rows = <Widget>[];
        for (final (i, racer) in order.indexed) {
          final first = i == 0 && single;
          final height = first ? big : base;
          final points = race.pointsAt(racer, at);
          // The one in front wears their shirt, or the two who share it: the
          // others run on one quiet ground.
          final leads =
              first || !decided && most > 0 && leaders <= 2 && points == most;
          final open = live ? racer.liveIn(race.progress.reached) : null;
          rows.add(
            AnimatedPositioned(
              key: ValueKey(racer.key),
              duration: aboutMove,
              curve: aboutCurve,
              left: 0,
              right: 0,
              top: top,
              height: height - 2,
              child: _Bar(
                racer: racer,
                name:
                    first && wide >= 520
                        ? about.names.full(racer.card)
                        : about.names.short(racer.card),
                tight: wide < 520,
                place:
                    decided && i < 2
                        ? i + 1
                        : last
                        ? about.placeOf(racer)
                        : race.place(racer, at),
                points: points,
                width: math.max(
                  math.min(236, wide * .6),
                  wide * room * (.22 + .78 * points / math.max(most, 1)),
                ),
                first: first,
                leads: leads,
                line: first && wide >= 400 ? _lineOf(racer, open, decided) : '',
                against:
                    !first && open != null
                        ? 'v ${about.names.short(open.opponent)}'
                        : '',
                onTap: () => onPlayer(racer.key),
                onPoint: () => onPoint(racer.key),
              ),
            ),
          );
          top += height;
          if (goOn > 0 && i + 1 == goOn && order.length > goOn) {
            cut = top;
            top += 24;
          }
        }
        final rest = race.racers.length - order.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedContainer(
              duration: aboutMove,
              curve: aboutCurve,
              height: top,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ...rows,
                  if (cut != null)
                    AnimatedPositioned(
                      key: const ValueKey('cut'),
                      duration: aboutMove,
                      curve: aboutCurve,
                      left: 0,
                      right: 0,
                      top: cut,
                      height: 22,
                      child: EventCutLine('The best ${countText(goOn)} go on'),
                    ),
                ],
              ),
            ),
            if (rest > 0) ...[
              const SizedBox(height: 8),
              _Rest(race: race, at: at, rest: rest, onStandings: onStandings),
            ],
          ],
        );
      },
    );
  }

  String _lineOf(EventRacer racer, EventRound? open, bool decided) {
    if (decided) {
      final playoff = race.playoff!;
      final (own, other) =
          racer.key == playoff.a
              ? (playoff.aPoints, playoff.bPoints)
              : (playoff.bPoints, playoff.aPoints);
      return 'Won the playoff ${pointsText(own)}–${pointsText(other)}';
    }
    if (open != null) {
      return 'plays ${about.names.short(open.opponent)} now';
    }
    final game =
        racer.rounds[math.min(at, race.steps.total)]
            ?.where((round) => round.points != null)
            .lastOrNull;
    if (game == null) return '';
    final what = switch (game.points) {
      1 => 'beat',
      0 => 'lost to',
      _ => 'drew with',
    };
    return '$what ${about.names.short(game.opponent)} '
        'in ${race.racers.length == 2 ? 'game' : 'round'} $at';
  }
}

class EventCutLine extends StatelessWidget {
  const EventCutLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Row(
      children: [
        Text(text, style: aboutText(context, size: 13, color: colors.metadata)),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 1,
            color: colors.metadata.withValues(alpha: .4),
          ),
        ),
      ],
    );
  }
}

/// The ground of a lane that does not lead: a step off the page, so that its
/// length still reads.
Color quietLane(BuildContext context) =>
    context.chessColors.isLight
        ? const Color(0xFFE4E5EA)
        : const Color(0xFF2B2B31);

class _Bar extends ConsumerWidget {
  const _Bar({
    required this.racer,
    required this.name,
    required this.place,
    required this.points,
    required this.width,
    required this.first,
    required this.leads,
    required this.tight,
    required this.line,
    required this.against,
    required this.onTap,
    required this.onPoint,
  });

  final EventRacer racer;
  final String name;
  final int place;
  final double points;
  final double width;
  final bool first;

  /// In front, in the color of the shirt.
  final bool leads;

  /// A phone's width.
  final bool tight;
  final String line;
  final String against;
  final VoidCallback onTap;
  final VoidCallback onPoint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.chessColors;
    final ground =
        leads
            ? watchPlayerGround(context, ref, racer.card)
            : quietLane(context);
    final dark = leads ? Color.lerp(ground, colors.background, .3)! : ground;
    final photo =
        first
            ? tight
                ? 104.0
                : 132.0
            : 52.0;
    return AboutTap(
      onTap: onTap,
      onPoint: (over) => over ? onPoint() : null,
      radius: 3,
      label: '$place. $name, ${pointsText(points)} points. $line$against',
      builder:
          (context, hot) => Row(
            children: [
              AnimatedContainer(
                duration: aboutMove,
                curve: aboutCurve,
                width: width,
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: LinearGradient(
                    colors:
                        hot
                            ? [
                              Color.lerp(dark, colors.foreground, .1)!,
                              Color.lerp(ground, colors.foreground, .1)!,
                            ]
                            : [dark, ground],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: photo,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback:
                            (bounds) => const LinearGradient(
                              colors: [Color(0x00000000), Color(0xFF000000)],
                              stops: [0, .36],
                            ).createShader(bounds),
                        // The mask can end a part of a pixel inside the photo,
                        // which then stood there as a bright line.
                        child: Padding(
                          padding: const EdgeInsets.only(left: 1),
                          child: EventPhoto(
                            racer.card,
                            whole: first,
                            crowd: !leads,
                            size: null,
                            clear: true,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      right: photo - 14,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 38,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 11),
                              child: Text(
                                '$place',
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                style: aboutText(
                                  context,
                                  size: 13,
                                  color: colors.secondary,
                                  figures: true,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: AboutSnug(
                                        name,
                                        style: aboutText(
                                          context,
                                          size: first ? (tight ? 22 : 28) : 15,
                                          height: 1.2,
                                          weight: FontWeight.w700,
                                        ).copyWith(
                                          letterSpacing: first ? -.5 : 0,
                                        ),
                                      ),
                                    ),
                                    EventLoved(racer.card),
                                  ],
                                ),
                                if (line.isNotEmpty)
                                  Text(
                                    line,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: aboutText(
                                      context,
                                      color: colors.secondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  child: Text(
                    against,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: aboutText(context, color: colors.metadata),
                  ),
                ),
              ),
              Text(
                pointsText(points),
                style: aboutText(
                  context,
                  size: first ? 32 : 17,
                  height: 1,
                  weight: FontWeight.w700,
                  figures: true,
                ),
              ),
            ],
          ),
    );
  }
}

/// Everybody without a bar: how many stand on every score.
class _Rest extends StatelessWidget {
  const _Rest({
    required this.race,
    required this.at,
    required this.rest,
    required this.onStandings,
  });

  final EventRace race;
  final int at;
  final int rest;
  final VoidCallback? onStandings;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final counts = <double, int>{};
    for (final racer in race.racers) {
      final points = race.pointsAt(racer, at);
      counts[points] = (counts[points] ?? 0) + 1;
    }
    final most = counts.values.fold(1, math.max);
    final lead = race.lead(at);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(width: narrow ? 0 : 38),
        Text(
          '$rest more players',
          style: aboutText(context, color: colors.metadata),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: Align(
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SizedBox(
                height: 34,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var points = 0.0; points <= lead; points += .5)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: PlainDesktopTooltip(
                            message:
                                '${pointsText(points)} points: '
                                '${counts[points] ?? 0} players',
                            child: AnimatedContainer(
                              duration: aboutMove,
                              height: math.max(
                                2,
                                34 * (counts[points] ?? 0) / most,
                              ),
                              color:
                                  colors.isLight
                                      ? const Color(0xFFB4B6BF)
                                      : const Color(0xFF5B5D66),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        if (onStandings case final open?)
          AboutLink('Full standings', onTap: open),
      ],
    );
  }
}

/// Everybody who comes, the strongest biggest.
class EventFieldView extends StatelessWidget {
  const EventFieldView({
    super.key,
    required this.about,
    required this.onPlayer,
    required this.onPoint,
  });

  final EventAbout about;
  final ValueChanged<String> onPlayer;
  final ValueChanged<String> onPoint;

  @override
  Widget build(BuildContext context) {
    final players = about.players;
    Widget tile(PlayerCard player, {bool small = false}) {
      final key = eventPlayerKey(player);
      final rating = about.ratingOf(player);
      return EventTile(
        player: player,
        name: about.names.short(player),
        line: small || rating <= 0 ? '' : '$rating',
        heart: !small,
        nameSize: small ? 13 : 15,
        onTap: () => onPlayer(key),
        onPoint: (over) => over ? onPoint(key) : null,
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth;
        final narrow = wide < 560;
        final columns = narrow ? 3 : 6;
        final few = players.length <= 16;
        final big = few ? players : players.take(columns).toList();
        final more =
            few ? const <PlayerCard>[] : players.skip(columns).toList();
        final medium = more.take(narrow ? 4 : 9).toList();
        final faces = more.skip(medium.length).take(narrow ? 32 : 40).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TileGrid(
              columns: columns,
              ratio: few ? 1.12 : 1.02,
              radius: 8,
              children: [for (final player in big) tile(player)],
            ),
            if (medium.isNotEmpty) ...[
              const SizedBox(height: 3),
              _TileGrid(
                columns: narrow ? 4 : 9,
                ratio: 1.05,
                radius: 4,
                children: [
                  for (final player in medium) tile(player, small: true),
                ],
              ),
            ],
            if (faces.isNotEmpty) ...[
              const SizedBox(height: 3),
              EventFaces(
                players: faces,
                columns: narrow ? 8 : 20,
                about: about,
                onPlayer: onPlayer,
                onPoint: onPoint,
              ),
            ],
            if (players.length > big.length + medium.length + faces.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${players.length - big.length - medium.length - faces.length} '
                  'more are in the list of players.',
                  style: aboutText(
                    context,
                    color: context.chessColors.metadata,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TileGrid extends StatelessWidget {
  const _TileGrid({
    required this.columns,
    required this.ratio,
    required this.radius,
    required this.children,
  });

  final int columns;

  /// Height for one of width.
  final double ratio;
  final double radius;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 3.0;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      final rows = (children.length / columns).ceil();
      final height = (width * ratio).roundToDouble();
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          height: rows * height + (rows - 1) * gap,
          child: Stack(
            children: [
              for (final (i, child) in children.indexed)
                Positioned(
                  left: (i % columns) * (width + gap),
                  top: (i ~/ columns) * (height + gap),
                  width: width,
                  height: height,
                  child: child,
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Many small faces; a name shows when the pointer rests on one.
class EventFaces extends StatelessWidget {
  const EventFaces({
    super.key,
    required this.players,
    required this.columns,
    required this.about,
    required this.onPlayer,
    this.onPoint,
    this.gone = const {},
    this.selected = const {},
  });

  final List<PlayerCard> players;
  final int columns;
  final EventAbout about;
  final ValueChanged<String> onPlayer;
  final ValueChanged<String>? onPoint;
  final Set<String> gone;
  final Set<String> selected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 2.0;
      final size = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap - .01,
        runSpacing: gap,
        children: [
          for (final player in players)
            if (eventPlayerKey(player) case final key)
              EventMan(
                player: player,
                name: about.names.full(player),
                size: size,
                gone: gone.contains(key),
                selected: selected.contains(key),
                onTap: () => onPlayer(key),
                onPoint: onPoint == null ? null : () => onPoint!(key),
              ),
        ],
      );
    },
  );
}

/// One face of a crowd. The name stands over it while the pointer does: a
/// tooltip for each of hundreds would cost more than the crowd itself.
class EventMan extends StatefulWidget {
  const EventMan({
    super.key,
    required this.player,
    required this.name,
    required this.size,
    required this.onTap,
    this.onPoint,
    this.gone = false,
    this.selected = false,
  });

  final PlayerCard player;
  final String name;
  final double size;
  final bool gone;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onPoint;

  @override
  State<EventMan> createState() => _EventManState();
}

class _EventManState extends State<EventMan> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder:
          (_) => Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.topCenter,
              followerAnchor: Alignment.bottomCenter,
              offset: const Offset(0, -6),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.foreground,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 3, 9, 4),
                    child: Text(
                      widget.name,
                      style: aboutText(
                        context,
                        size: 13,
                        weight: FontWeight.w500,
                        color: colors.background,
                      ).copyWith(decoration: TextDecoration.none),
                    ),
                  ),
                ),
              ),
            ),
          ),
      child: CompositedTransformTarget(
        link: _link,
        child: AboutTap(
          onTap: widget.onTap,
          onPoint: (over) {
            over ? _portal.show() : _portal.hide();
            if (over) widget.onPoint?.call();
          },
          label: widget.name,
          selected: widget.selected,
          radius: 3,
          builder:
              (context, hot) => Container(
                foregroundDecoration:
                    hot || widget.selected
                        ? BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: colors.accent, width: 2),
                        )
                        : null,
                child: EventPhoto.face(
                  widget.player,
                  size: widget.size,
                  crowd: true,
                  gone: widget.gone,
                ),
              ),
        ),
      ),
    );
  }
}

/// The days of play in a row, before the first of them.
class EventDaysRow extends StatelessWidget {
  const EventDaysRow({super.key, required this.about, required this.clock});

  final EventAbout about;
  final EventClock clock;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final days = <(String, List<EventStep>)>[];
    for (final step in about.steps.timed) {
      final day = clock.shortDay(step.startsAt!);
      if (days.isNotEmpty && days.last.$1 == day) {
        days.last.$2.add(step);
      } else {
        days.add((day, [step]));
      }
    }
    if (days.isEmpty) return const SizedBox.shrink();
    // "Semifinals | Game 1" to "Final | Game 4" of one day.
    String stages(List<EventStep> steps) {
      final names = {
        for (final step in steps)
          if (!step.playoff) step.name.split('|').first.trim(),
      };
      return names.isEmpty
          ? steps.first.name
          : names.length == 1
          ? names.single
          : '${names.first} – ${names.last}';
    }

    String rounds(List<EventStep> steps) =>
        about.knockoutFormat
            ? stages(steps)
            : steps.length == 1
            ? steps.single.name
            : steps.every((step) => step.name.startsWith('Round '))
            ? 'Rounds ${steps.first.number}–${steps.last.number}'
            : steps.every((step) => step.name == 'Game ${step.number}')
            ? 'Games ${steps.first.number}–${steps.last.number}'
            : '${steps.first.name} – ${steps.last.name}';
    return LayoutBuilder(
      builder: (context, box) {
        final fit = math.max(1, (box.maxWidth / 84).floor());
        // Two rows of six rather than one of ten and two left over.
        final columns = (days.length / (days.length / fit).ceil()).ceil();
        return ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Column(
            children: [
              for (var i = 0; i < days.length; i += columns) ...[
                if (i > 0) const SizedBox(height: 2),
                Row(
                  children: [
                    for (var j = i; j < i + columns; j++) ...[
                      if (j > i) const SizedBox(width: 2),
                      Expanded(
                        child: Container(
                          height: 48,
                          color: colors.panel,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          child:
                              j >= days.length
                                  ? null
                                  : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      AboutSnug(
                                        days[j].$1,
                                        style: aboutText(
                                          context,
                                          size: 12,
                                          color: colors.metadata,
                                        ),
                                      ),
                                      AboutSnug(
                                        rounds(days[j].$2),
                                        style: aboutText(
                                          context,
                                          size: 13,
                                          weight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A game or a match as one line.
class EventRow {
  const EventRow({
    required this.id,
    required this.a,
    required this.b,
    required this.result,
    this.live = false,
    this.aLost = false,
    this.bLost = false,
  });

  factory EventRow.ofGame(GamesTourModel game) {
    final status = game.effectiveGameStatus;
    return EventRow(
      id: game.gameId,
      a: game.whitePlayer,
      b: game.blackPlayer,
      result: switch (status) {
        GameStatus.whiteWins => '1–0',
        GameStatus.blackWins => '0–1',
        GameStatus.draw => '½–½',
        GameStatus.bothLost => '0–0',
        _ => 'v',
      },
      live: eventGameIsLive(game),
      aLost: status == GameStatus.blackWins || status == GameStatus.bothLost,
      bLost: status == GameStatus.whiteWins || status == GameStatus.bothLost,
    );
  }

  final String id;
  final PlayerCard a;
  final PlayerCard b;
  final String result;
  final bool live;
  final bool aLost;
  final bool bLost;
}

/// The games of a round, or the matches of a stage: a click puts one into the
/// panel beside it.
class EventRows extends StatelessWidget {
  const EventRows({
    super.key,
    required this.about,
    required this.rows,
    required this.selected,
    required this.onPick,
    this.large = false,
  });

  final EventAbout about;
  final List<EventRow> rows;
  final String? selected;
  final ValueChanged<EventRow> onPick;

  /// The picture itself, not the list beside it: with faces.
  final bool large;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final row in rows)
        _RowLine(
          row: row,
          names: about.names,
          large: large,
          selected: row.id == selected,
          onTap: () => onPick(row),
        ),
    ],
  );
}

class _RowLine extends StatelessWidget {
  const _RowLine({
    required this.row,
    required this.names,
    required this.large,
    required this.selected,
    required this.onTap,
  });

  final EventRow row;
  final EventNames names;
  final bool large;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    Widget name(PlayerCard player, bool lost, TextAlign align) {
      final words = Text(
        names.short(player),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: aboutText(
          context,
          size: large ? 15 : 14,
          weight: FontWeight.w500,
          color: lost ? colors.metadata : null,
        ),
      );
      if (!large) return words;
      final face = EventPhoto.face(player, size: 34, gone: lost);
      final end = align == TextAlign.end;
      return Row(
        mainAxisAlignment:
            end ? MainAxisAlignment.end : MainAxisAlignment.start,
        children:
            end
                ? [Flexible(child: words), const SizedBox(width: 10), face]
                : [face, const SizedBox(width: 10), Flexible(child: words)],
      );
    }

    return AboutTap(
      onTap: onTap,
      selected: selected,
      label:
          '${names.short(row.a)} against ${names.short(row.b)}, '
          '${row.result}${row.live ? ', being played' : ''}',
      builder:
          (context, hot) => Container(
            height: large ? 46 : 31,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: hot || selected ? colors.hover : null,
            ),
            child: Row(
              children: [
                Expanded(child: name(row.a, row.aLost, TextAlign.end)),
                SizedBox(
                  width: 82,
                  child: Text(
                    row.result,
                    textAlign: TextAlign.center,
                    style: aboutText(
                      context,
                      weight: FontWeight.w500,
                      color: row.live ? colors.accent : colors.secondary,
                      figures: true,
                    ),
                  ),
                ),
                Expanded(child: name(row.b, row.bLost, TextAlign.start)),
              ],
            ),
          ),
    );
  }
}
