import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_knockout.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_history.dart'
    show playedOn;
import 'package:chessever/desktop/events/about/event_story.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/events/about/knockout_story.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/screens/standings/performance/performance_words.dart'
    show isArmageddonGame;
import 'package:chessever/screens/standings/utils/fide_rating_change.dart'
    show ratingPoolForGame;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// "1st", "22nd".
String placeText(int n) {
  final tens = n % 100;
  final end =
      tens > 10 && tens < 14
          ? 'th'
          : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
  return '$n$end';
}

/// One line of the list: a player, or the words over a group of them.
class _Line {
  const _Line.head(this.text) : player = null, place = '', value = '';
  const _Line(PlayerCard this.player, {this.place = '', this.value = ''})
    : text = '';

  final PlayerCard? player;
  final String text;
  final String place;
  final String value;
}

/// Everybody of the event, one under the other: a click tells the event of
/// that player.
class EventPlayersList extends StatefulWidget {
  const EventPlayersList({
    super.key,
    required this.about,
    required this.selected,
    required this.onSelect,
    required this.height,
  });

  final EventAbout about;
  final String? selected;
  final ValueChanged<String> onSelect;
  final double height;

  @override
  State<EventPlayersList> createState() => _EventPlayersListState();
}

class _EventPlayersListState extends State<EventPlayersList> {
  static const _row = 42.0;
  static const _head = 32.0;

  final _search = TextEditingController();
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: _offsetOf(widget.selected),
  );
  String _query = '';

  @override
  void didUpdateWidget(EventPlayersList old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected || !_scroll.hasClients) return;
    final at = _offsetOf(widget.selected, margin: 0);
    final position = _scroll.position;
    if (at < position.pixels || at > position.pixels + widget.height - 120) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(
            _offsetOf(
              widget.selected,
            ).clamp(0, _scroll.position.maxScrollExtent),
          );
        }
      });
    }
  }

  double _offsetOf(String? key, {double margin = 126}) {
    var at = 0.0;
    for (final line in _lines()) {
      final player = line.player;
      if (player != null && eventPlayerKey(player) == key) {
        return math.max(0, at - margin);
      }
      at += player == null ? _head : _row;
    }
    return 0;
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The rating at the end of a line; empty when not known.
  String _rated(PlayerCard player) => switch (widget.about.ratingOf(player)) {
    > 0 && final rating => '$rating',
    _ => '',
  };

  List<_Line> _lines() {
    final about = widget.about;
    final words = _query.toLowerCase();
    bool wanted(PlayerCard player) =>
        words.isEmpty || player.name.toLowerCase().contains(words);
    if (about.race case final race?) {
      final goOn = words.isEmpty ? about.plan.goOn : 0;
      return [
        for (final (i, racer) in race.racers.indexed) ...[
          if (goOn > 0 && i == 0)
            _Line.head('The best ${countText(goOn)} go on'),
          if (goOn > 0 && i == goOn)
            _Line.head(about.after ? 'Out' : 'Not there now'),
          if (wanted(racer.card))
            _Line(
              racer.card,
              place: '${about.placeOf(racer)}',
              value: racer.table == null ? '' : pointsText(racer.table!),
            ),
        ],
      ];
    }
    final bracket = about.bracket;
    if (about.knockoutFormat && !about.before && bracket != null) {
      // The last stage everybody lost, the latest first.
      final out = <String, int>{};
      final met = <String>{};
      final stages = [
        for (final stage in bracket.stages)
          if (!stage.label.toLowerCase().contains('third')) stage,
      ];
      for (final (i, stage) in stages.indexed) {
        for (final match in stage.matches) {
          final duel = KnockoutDuel(match);
          met.addAll([duel.aKey, duel.bKey]);
          if (duel.winner == null) continue;
          out[duel.winner == duel.a ? duel.bKey : duel.aKey] = i;
        }
      }
      final lines = <_Line>[];
      void add(String title, Iterable<PlayerCard> players) {
        final shown = players.where(wanted).toList();
        if (shown.isEmpty) return;
        lines
          ..add(_Line.head(title))
          ..addAll([
            for (final player in shown) _Line(player, value: _rated(player)),
          ]);
      }

      // Some come into the event a round later; once it is over, or well on
      // its way, a player without a match did not play.
      final late = about.after || (about.knockout?.done ?? 0) > 0;
      bool waits(String key) => !met.contains(key) && late;
      add(
        !about.after
            ? 'Still in'
            // Matches for the places have more than one winner.
            : about.champion == null
            ? 'Won their last match'
            : 'The last one standing',
        about.players.where((player) {
          final key = eventPlayerKey(player);
          return !out.containsKey(key) && !waits(key);
        }),
      );
      for (var i = stages.length - 1; i >= 0; i--) {
        final name = stageInWords(stages[i].label);
        add(
          name == 'the final' ? 'Lost the final' : 'Out in $name',
          about.players.where((player) => out[eventPlayerKey(player)] == i),
        );
      }
      add(
        'Did not play',
        about.players.where((player) => waits(eventPlayerKey(player))),
      );
      return lines;
    }
    return [
      for (final (i, player) in about.players.indexed)
        if (wanted(player))
          _Line(
            player,
            place: about.online == null ? '${i + 1}' : '',
            value: _rated(player),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final lines = _lines();
    final searches = widget.about.players.length > 16;
    final content = lines.fold(
      12.0 + (searches ? 45 : 0),
      (sum, line) => sum + (line.player == null ? _head : _row),
    );
    return Container(
      height: searches ? widget.height : math.min(widget.height, content),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (searches)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 7),
              child: DesktopSearchField(
                controller: _search,
                hintText: 'Find a player',
                fillColor: colors.background,
                maxWidth: double.infinity,
                onChanged: (text) => setState(() => _query = text.trim()),
              ),
            ),
          Expanded(
            child:
                lines.isEmpty
                    ? Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        'Nobody of that name plays here.',
                        style: aboutText(context, color: colors.metadata),
                      ),
                    )
                    : ListView.builder(
                      controller: _scroll,
                      itemCount: lines.length,
                      itemExtentBuilder:
                          (i, _) =>
                              i >= lines.length
                                  ? null
                                  : lines[i].player == null
                                  ? _head
                                  : _row,
                      itemBuilder: (context, i) => _line(context, lines[i]),
                    ),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, _Line line) {
    final colors = context.chessColors;
    final player = line.player;
    if (player == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 5),
        child: Text(
          line.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: aboutText(context, size: 13, color: colors.metadata),
        ),
      );
    }
    final key = eventPlayerKey(player);
    final on = key == widget.selected;
    final ink = on ? colors.background : colors.foreground;
    return AboutTap(
      onTap: () => widget.onSelect(key),
      selected: on,
      radius: 7,
      label: '${line.place} ${widget.about.names.full(player)}, ${line.value}',
      builder:
          (context, hot) => Container(
            decoration: BoxDecoration(
              color:
                  on
                      ? colors.foreground
                      : hot
                      ? colors.hover
                      : null,
              borderRadius: BorderRadius.circular(7),
            ),
            padding: const EdgeInsets.only(right: 11),
            child: Row(
              children: [
                SizedBox(
                  width: line.place.isEmpty ? 8 : 34,
                  child: Text(
                    line.place,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    style: aboutText(
                      context,
                      size: 13,
                      color: on ? ink : colors.metadata,
                      figures: true,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                EventPhoto.face(player, size: 30),
                const SizedBox(width: 9),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.about.names.short(player),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: aboutText(
                            context,
                            weight: FontWeight.w500,
                            color: ink,
                          ),
                        ),
                      ),
                      EventLoved(player),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  line.value,
                  style: aboutText(
                    context,
                    weight: FontWeight.w700,
                    color: ink,
                    figures: true,
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

/// One opponent of a player here: a game, or a match.
class EventMeeting {
  const EventMeeting({
    required this.id,
    required this.opponent,
    required this.title,
    required this.result,
    this.points,
    this.live = false,
    this.playoff = false,
  });

  final String id;
  final PlayerCard opponent;

  /// "Round 7", "Semifinals".
  final String title;

  /// "1", "2½–1½", or the day of a game to come.
  final String result;

  /// Won, drawn or lost: 1, ½, 0. Null while it is open.
  final double? points;
  final bool live;
  final bool playoff;
}

/// Everybody [key] meets in the event, in the order they are played.
List<EventMeeting> meetingsOf(EventAbout about, String key, EventClock clock) {
  if (about.knockoutFormat && about.bracket != null) {
    return [
      for (final stage in about.bracket!.stages)
        for (final match in stage.matches)
          if (KnockoutDuel(match) case final duel
              when duel.aKey == key || duel.bKey == key)
            if (about.cards[duel.aKey == key ? duel.bKey : duel.aKey]
                case final other?)
              () {
                final first = duel.aKey == key;
                final me = first ? duel.a : duel.b;
                final winner = duel.winner;
                final own = duel.pointsOf(me);
                final theirs = duel.pointsOf(first ? duel.b : duel.a);
                return EventMeeting(
                  id: match.key,
                  opponent: other,
                  title: stageOfMatch(stage.label),
                  result:
                      duel.started || winner != null
                          ? '${pointsText(own)}–${pointsText(theirs)}'
                          : 'v',
                  points:
                      winner == null
                          ? null
                          : winner == me
                          ? 1
                          : 0,
                  live: duel.started && winner == null,
                );
              }(),
    ];
  }
  final total = about.steps.total;
  final meetings = <EventMeeting>[];
  final playoff = <EventRound>[];
  for (final round in about.games.roundsOf(key)) {
    final step = about.steps.ofGame(round.game);
    if (about.steps.hasPlayoff && step == total + 1) {
      // A playoff only stands on the page once it is played: most are not.
      if (round.points != null || round.live) playoff.add(round);
      continue;
    }
    final points = round.points;
    final at = round.startsAt ?? playedOn(round.game);
    meetings.add(
      EventMeeting(
        id: round.game.gameId,
        opponent: about.cards[eventPlayerKey(round.opponent)] ?? round.opponent,
        title:
            (step == null ? null : about.step(step)?.name) ?? round.roundName,
        result:
            points != null
                ? pointsText(points)
                : round.live
                ? 'Now'
                : at == null
                ? 'v'
                : clock.monthDay(at),
        points: points,
        live: round.live,
      ),
    );
  }
  if (playoff.isNotEmpty) {
    final own = playoff.fold(0.0, (sum, round) => sum + (round.points ?? 0));
    final done = playoff.where((round) => round.points != null).length;
    final open = done < playoff.length;
    meetings.add(
      EventMeeting(
        id: 'playoff',
        opponent: playoff.first.opponent,
        title: 'Playoff',
        result: '${pointsText(own)}–${pointsText(done - own)}',
        points:
            open || own * 2 == done
                ? null
                : own * 2 > done
                ? 1
                : 0,
        live: playoff.any((round) => round.live),
        playoff: true,
      ),
    );
  }
  return meetings;
}

/// The meeting the page opens a player with: the one on now, the playoff, the
/// last one played, else the first to come.
EventMeeting? firstMeeting(List<EventMeeting> meetings) =>
    meetings.where((meeting) => meeting.live).firstOrNull ??
    meetings.where((meeting) => meeting.playoff).firstOrNull ??
    meetings.where((meeting) => meeting.points != null).lastOrNull ??
    meetings.firstOrNull;

/// A player's event: who they are, how they stand, and everybody they met.
class EventPlayerStory extends StatelessWidget {
  const EventPlayerStory({
    super.key,
    required this.about,
    required this.player,
    required this.meetings,
    required this.selected,
    required this.onMeeting,
    required this.onOpenCard,
  });

  final EventAbout about;
  final PlayerCard player;
  final List<EventMeeting> meetings;
  final String? selected;
  final ValueChanged<EventMeeting> onMeeting;
  final VoidCallback onOpenCard;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final key = eventPlayerKey(player);
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 460;
        final photo = narrow ? 124.0 : 166.0;
        final path = _path(key);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: photo,
                  height: photo * 1.23,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: EventPhoto(player),
                      ),
                      Positioned(top: 0, right: 0, child: EventHeart(player)),
                    ],
                  ),
                ),
                SizedBox(width: narrow ? 14 : 22),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          EventFlag(player),
                          if (player.title.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              player.title,
                              style: aboutText(context, color: colors.metadata),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      AboutTap(
                        onTap: onOpenCard,
                        label:
                            'Open the performance card of '
                            '${about.names.full(player)}',
                        builder:
                            (context, hot) => Text(
                              about.names.full(player),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: aboutText(
                                context,
                                size: narrow ? 22 : 30,
                                height: 1.14,
                                weight: FontWeight.w700,
                              ).copyWith(
                                letterSpacing: narrow ? -.4 : -.8,
                                decoration:
                                    hot ? TextDecoration.underline : null,
                              ),
                            ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: narrow ? 16 : 24,
                        runSpacing: 8,
                        children: [
                          for (final (value, small, label) in _numbers(key))
                            _Number(value, small, label, narrow: narrow),
                        ],
                      ),
                      if (path.length > 1 && about.players.length > 2) ...[
                        const SizedBox(height: 12),
                        _PlacePath(
                          path,
                          of: about.players.length,
                          over: about.after,
                          height: narrow ? 28 : 42,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              about.before
                  ? meetings.length > 1
                      ? 'Who they meet'
                      : 'First game'
                  : about.knockoutFormat
                  ? 'The way so far'
                  : about.after
                  ? 'Every game'
                  : 'The games so far',
              style: aboutText(context, size: 16, weight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (meetings.isEmpty)
              Text(
                'No game of theirs is known yet.',
                style: aboutText(context, color: colors.metadata),
              )
            else
              _Meetings(
                about: about,
                meetings: meetings,
                selected: selected,
                onTap: onMeeting,
              ),
          ],
        );
      },
    );
  }

  /// The place after every round; empty where the rounds do not add up to the
  /// table.
  List<int> _path(String key) {
    final race = about.race;
    final racer = race?[key];
    if (race == null || racer == null || !race.byRound || !racer.exact) {
      return const [];
    }
    final to =
        about.live && race.progress.playing
            ? race.last - 1
            : math.min(race.last, race.steps.total);
    return [
      for (var step = 1; step <= to; step++)
        step == race.last && about.after && racer.rank < 1 << 20
            ? racer.rank
            : race.place(racer, step),
    ];
  }

  List<(String, String, String)> _numbers(String key) {
    final race = about.race;
    final racer = race?[key];
    final seed = about.players.indexWhere((p) => eventPlayerKey(p) == key) + 1;
    final scored = [
      for (final round in about.games.roundsOf(key))
        if (round.points != null) round,
    ];
    final performance = about.online == null ? _performance(scored) : null;
    final rating = about.ratingOf(player);
    return [
      if (racer?.table case final points?) ...[
        (
          pointsText(points),
          scored.isEmpty ||
                  race!.steps.total == 0 ||
                  !race.halves ||
                  points > race.steps.total
              ? ''
              : ' of ${_playedRounds(racer!, scored)}',
          'points',
        ),
        if (about.placeOf(racer!) case final place)
          (
            placeText(place),
            '',
            race!.racers
                        .where((other) => about.placeOf(other) == place)
                        .length >
                    1
                ? 'place, shared'
                : 'place',
          ),
      ] else if (about.knockoutFormat && !about.before) ...[
        if (meetings.where((meeting) => meeting.points == 1).length
            case final won)
          ('$won', '', won == 1 ? 'match won' : 'matches won'),
        if (scored.isNotEmpty) ('${scored.length}', '', 'games'),
      ] else if (seed > 0 && player.rating > 0 && about.online == null)
        (placeText(seed), '', 'by rating'),
      if (performance != null) ('$performance', '', 'performance'),
      if (rating > 0)
        ('$rating', '', about.online == null ? 'rating' : 'Chess.com rating'),
    ];
  }

  /// The rounds the points come from: a bye gives points without a game.
  int _playedRounds(EventRacer racer, List<EventRound> scored) {
    final race = about.race!;
    final done = race.progress.done.clamp(0, race.steps.total);
    final games =
        scored
            .where(
              (round) =>
                  (race.steps.ofGame(round.game) ?? 0) <= race.steps.total,
            )
            .length;
    return math.max(done, games);
  }

  /// As the performance card counts it.
  static int? _performance(List<EventRound> rounds) =>
      rounds.isEmpty
          ? null
          : calculateScorecardMetrics(
            playerRating: null,
            kFactor: null,
            games: [
              for (final round in rounds)
                ScorecardMetricGame(
                  points: round.points,
                  opponentRating: round.opponent.rating.toDouble(),
                  rated: round.game.hasStarted && !isArmageddonGame(round.game),
                  pool: ratingPoolForGame(round.game),
                ),
            ],
          ).performanceRating;
}

class _Number extends StatelessWidget {
  const _Number(this.value, this.small, this.label, {required this.narrow});

  final String value;
  final String small;
  final String label;
  final bool narrow;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text.rich(
        TextSpan(
          text: value,
          children: [
            if (small.isNotEmpty)
              TextSpan(
                text: small,
                style: aboutText(context, color: context.chessColors.metadata),
              ),
          ],
        ),
        style: aboutText(
          context,
          size: narrow ? 18 : 21,
          height: 1.2,
          weight: FontWeight.w700,
          figures: true,
        ),
      ),
      Text(
        label,
        style: aboutText(
          context,
          size: 13,
          color: context.chessColors.metadata,
        ),
      ),
    ],
  );
}

class _PlacePath extends StatelessWidget {
  const _PlacePath(
    this.places, {
    required this.of,
    required this.over,
    required this.height,
  });

  final List<int> places;
  final int of;
  final bool over;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final first = placeText(places.first);
    final last = placeText(places.last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _PathPainter(places, math.max(of, 2), colors.accent),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          first == last
              ? '$first after round 1 and ${over ? 'at the end' : 'now'}'
              : '$first after round 1, $last ${over ? 'at the end' : 'now'}',
          style: aboutText(context, size: 13, color: colors.metadata),
        ),
      ],
    );
  }
}

class _PathPainter extends CustomPainter {
  const _PathPainter(this.places, this.of, this.color);

  final List<int> places;
  final int of;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The first places are far apart, the last ones close: that is how they
    // feel.
    double y(int place) =>
        4 + (size.height - 8) * math.log(place) / math.log(of);
    final path = Path();
    for (final (i, place) in places.indexed) {
      final x = 3 + (size.width - 6) * i / (places.length - 1);
      i == 0 ? path.moveTo(x, y(place)) : path.lineTo(x, y(place));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(size.width - 3, y(places.last)),
      4,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.places != places || old.color != color || old.of != of;
}

class _Meetings extends StatelessWidget {
  const _Meetings({
    required this.about,
    required this.meetings,
    required this.selected,
    required this.onTap,
  });

  final EventAbout about;
  final List<EventMeeting> meetings;
  final String? selected;
  final ValueChanged<EventMeeting> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 7.0;
      final columns = math.max(2, ((box.maxWidth + gap) / (86 + gap)).floor());
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap - .01,
        runSpacing: gap,
        children: [
          for (final meeting in meetings)
            SizedBox(
              width: math.min(width, 118),
              child: _card(context, meeting),
            ),
        ],
      );
    },
  );

  Widget _card(BuildContext context, EventMeeting meeting) {
    final colors = context.chessColors;
    final on = meeting.id == selected;
    final name = about.names.short(meeting.opponent);
    final (ground, ink) =
        meeting.live
            ? (
              colors.accent,
              colors.isLight ? Colors.white : const Color(0xFF04161C),
            )
            : meeting.points == null
            ? (Colors.transparent, colors.secondary)
            : colors.resultColors(meeting.points!);
    return AboutTap(
      onTap: () => onTap(meeting),
      selected: on,
      radius: 8,
      label: '${meeting.title}, $name, ${meeting.result}',
      builder:
          (context, hot) => Container(
            clipBehavior: Clip.antiAlias,
            foregroundDecoration:
                on
                    ? BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.foreground, width: 2),
                    )
                    : null,
            decoration: BoxDecoration(
              color: hot ? colors.hover : colors.panel,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 3),
                  child: AboutSnug(
                    meeting.title,
                    least: .7,
                    align: TextAlign.center,
                    style: aboutText(context, size: 12, color: colors.metadata),
                  ),
                ),
                SizedBox(
                  height: 74,
                  width: double.infinity,
                  child: EventPhoto(meeting.opponent),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 4, 5, 0),
                  child: AboutSnug(
                    name,
                    align: TextAlign.center,
                    style: aboutText(context, size: 13),
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  constraints: const BoxConstraints(minWidth: 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: ground,
                    borderRadius: BorderRadius.circular(5),
                    border:
                        meeting.points == 0
                            ? Border.all(color: colors.resultColors(.5).$1)
                            : null,
                  ),
                  child: Text(
                    meeting.result,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: aboutText(
                      context,
                      size: 13,
                      weight:
                          meeting.points == null && !meeting.live
                              ? FontWeight.w500
                              : FontWeight.w700,
                      color: ink,
                      figures: true,
                    ),
                  ),
                ),
                const SizedBox(height: 7),
              ],
            ),
          ),
    );
  }
}
