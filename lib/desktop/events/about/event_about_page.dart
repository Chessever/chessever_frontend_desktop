import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_duel.dart';
import 'package:chessever/desktop/events/about/event_about_how.dart';
import 'package:chessever/desktop/events/about/event_about_knockout.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_about_players.dart';
import 'package:chessever/desktop/events/about/event_about_race.dart';
import 'package:chessever/desktop/events/about/event_about_table.dart';
import 'package:chessever/desktop/events/about/event_about_view_state.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_story.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/events/about/knockout_story.dart';
import 'package:chessever/desktop/events/event_before_start.dart'
    show EventStarAction;
import 'package:chessever/desktop/panes/desktop_head_to_head_pane.dart'
    show kHeadToHeadAccessContext;
import 'package:chessever/desktop/panes/player_score_card_pane.dart'
    show synthesizePlayerStandingModel;
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/on_screen_tours.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/event_title.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// An event as one picture over the words of its About page: how it works,
/// then who comes, who leads or who is left, in three ways the reader can
/// switch between, with the head to head of any two players beside it.
class EventAboutPicture extends ConsumerWidget {
  const EventAboutPicture({
    super.key,
    required this.tabId,
    required this.about,
    this.broadcast,
    this.picker,
    this.onStandings,
    this.onGames,
    this.onBracket,
    this.otherwise,
    this.below = const SizedBox(height: 34),
  });

  final String tabId;
  final EventAboutKey about;
  final GroupBroadcast? broadcast;

  /// The choice between the sections of the event.
  final Widget? picker;
  final VoidCallback? onStandings;

  /// Opens the games of a round.
  final ValueChanged<String?>? onGames;
  final VoidCallback? onBracket;

  /// Shown in its place for an event nothing can be drawn from.
  final Widget? otherwise;

  /// The room between the picture and the words.
  final Widget below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(eventAboutProvider(about));
    final data = read.valueOrNull;
    // Read beside the event, so the page never opens on one view and then
    // jumps to the one the reader chose.
    final choice = ref.watch(eventAboutViewProvider);
    if (data == null || choice.isLoading && !choice.hasValue) {
      if (data != null || read.isLoading && !read.hasValue) {
        return const EventAboutPicturePending();
      }
      return switch (otherwise) {
        final otherwise? => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [otherwise, below],
        ),
        null => const SizedBox.shrink(),
      };
    }
    return OnScreenTours(
      consumerId: 'about:$tabId',
      tourIds: data.tours,
      onScreen: data.follows(DateTime.now()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Picture(
            key: ValueKey(about.tour),
            data: data,
            event: about.event,
            broadcast: broadcast,
            picker: picker,
            onStandings: onStandings,
            onGames: onGames,
            onBracket: onBracket,
          ),
          below,
        ],
      ),
    );
  }
}

/// Stands for a picture still being read, as high as one, so the words below
/// do not jump.
class EventAboutPicturePending extends StatelessWidget {
  const EventAboutPicturePending({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 640, child: Center(child: DesktopSpinner()));
}

class _Picture extends ConsumerStatefulWidget {
  const _Picture({
    super.key,
    required this.data,
    required this.event,
    required this.broadcast,
    required this.picker,
    required this.onStandings,
    required this.onGames,
    required this.onBracket,
  });

  final EventAbout data;
  final String event;
  final GroupBroadcast? broadcast;
  final Widget? picker;
  final VoidCallback? onStandings;
  final ValueChanged<String?>? onGames;
  final VoidCallback? onBracket;

  @override
  ConsumerState<_Picture> createState() => _PictureState();
}

class _PictureState extends ConsumerState<_Picture> {
  /// The players view, opened by a name in another one. It is a visit: the
  /// reader's own choice stays what it was.
  bool _visit = false;

  /// The round the time stands at; null is the latest, and stays it while
  /// more are played.
  int? _at;

  /// The two in the panel, and the two under the pointer.
  (String, String)? _pair;
  (String, String)? _hot;

  /// The player told in the view of players, and who they are shown against.
  String? _player;
  String? _meeting;

  /// Everyone: the player whose game stands beside the crowd.
  String? _man;

  /// The pointer crosses many players on its way to one, and each pair in the
  /// panel is a board and two photos: only where it rests is shown.
  Timer? _pointer;

  void _rested(VoidCallback then) {
    _pointer?.cancel();
    _pointer = Timer(const Duration(milliseconds: 90), () {
      if (mounted) setState(then);
    });
  }

  void _pick(String a, String b) {
    _pointer?.cancel();
    setState(() => _pair = (a, b));
  }

  @override
  void dispose() {
    _pointer?.cancel();
    super.dispose();
  }

  EventAbout get _data => widget.data;

  EventRace? get _race => _data.race;
  KnockoutStory? get _story => _data.knockout;
  EventBoards? get _boards => _data.boards;

  bool get _table => _data.roundRobin;
  bool get _hasWhole {
    if (_data.knockoutFormat) return _story != null;
    if (_table) return _race != null || _data.before && _data.paired;
    return _data.players.length > 16 &&
        (_race != null ||
            _data.before &&
                _data.players.where((p) => _data.ratingOf(p) > 0).length > 16);
  }

  int get _last =>
      _race != null
          ? _race!.last
          : _data.before
          ? 0
          : _story != null
          ? _data.knockoutLast
          : _boards?.last ?? 0;

  /// Boards of a broadcast have no stop before their first round.
  int get _first => _boards != null && _race == null && _story == null ? 1 : 0;

  int get _now => (_at ?? _last).clamp(_first, math.max(_first, _last));

  EventAboutView _viewOf(EventAboutView? chosen, {required bool narrow}) {
    if (_visit) return EventAboutView.players;
    final wanted =
        chosen ??
        // The cells of a big table are no size for a finger.
        (_table && !(narrow && _data.players.length > 8) || _data.knockoutFormat
            ? EventAboutView.whole
            : EventAboutView.race);
    return wanted == EventAboutView.whole && !_hasWhole
        ? EventAboutView.race
        : wanted;
  }

  void _choose(EventAboutView view) {
    setState(() => _visit = false);
    unawaited(ref.read(eventAboutViewProvider.notifier).choose(view));
  }

  void _seePlayer(String key) => setState(() {
    _visit = true;
    _player = key;
    _meeting = null;
  });

  void _go(int at) {
    _pointer?.cancel();
    setState(() {
      _at = at >= _last ? null : at;
      // Another round has other games.
      _pair = null;
      _hot = null;
    });
  }

  // ---------------------------------------------------------------------
  // What a click opens.
  // ---------------------------------------------------------------------

  late final EventAboutActions _actions = EventAboutActions(
    openGame: _openGame,
    openOldGame: _openOldGame,
    openCard: _openCard,
    seePlayer: _seePlayer,
  );

  void _openGame(GamesTourModel game) {
    final step = _data.steps.ofGame(game);
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        _data.tour.name,
        eventGames: _data.byStep[step] ?? [game],
        eventBroadcastId: widget.event,
      ),
    );
  }

  void _openOldGame(GamesTourModel game, List<GamesTourModel> all) {
    final title =
        '${eventFullName(game.whitePlayer.name)} vs '
        '${eventFullName(game.blackPlayer.name)}';
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        game.eventName ?? gameEventTitle(game) ?? title,
        routeTitle: 'Head to Head · $title',
        routeGames: all,
        accessContext: kHeadToHeadAccessContext,
      ),
    );
  }

  void _openCard(PlayerCard player) {
    openEventPlayerScoreCard(
      ref,
      _race?[eventPlayerKey(player)]?.standing ??
          synthesizePlayerStandingModel(
            name: player.name,
            title: player.title,
            fideId: player.fideId,
            countryCode:
                player.federation.trim().isEmpty
                    ? player.countryCode
                    : player.federation,
            rating: player.rating,
          ),
      tourId: _data.tour.id,
      broadcast: widget.broadcast,
    );
  }

  // ---------------------------------------------------------------------
  // The words on top.
  // ---------------------------------------------------------------------

  (String, String) _words(EventClock clock, Set<String> loved, int at) {
    final names = _data.names;
    final start = _data.startsAt;
    if (_data.before) {
      final title = start == null ? 'Coming up' : 'Starts ${clock.away(start)}';
      if (_data.moment == EventMoment.soon) {
        return (
          title,
          [
            if (start != null)
              '${capital(clock.dayAndTime(start))}, your time.',
            shapeText(
              steps: _data.steps,
              format: _data.tour.info.format,
              knockout: _data.knockoutFormat,
            ),
            'The players are not known yet.',
          ].where((text) => text.isNotEmpty).join(' '),
        );
      }
      final count = _data.players.length;
      final top = _data.players.first;
      final format = _data.tour.info.format;
      return (
        title,
        _data.knockoutFormat
            ? '${capital(countText(count))} players, one winner.'
            : isRoundRobinFormat(format)
            ? '${capital(countText(count))} players. ${meetsText(format)}'
            : _data.online != null || top.rating <= 0
            ? '$count players are in.'
            : '$count players are in. The top seed is ${names.full(top)}, '
                'rated ${top.rating}.',
      );
    }
    if (_race case final race?) {
      return raceWords(
        race,
        at: at.toDouble(),
        over: _data.after,
        ranked: _data.ranked,
        qualifies: _data.qualifies,
        nameOf: (racer) => names.short(racer.card),
        lovedKeys: loved,
        clock: clock,
        nextStart: _data.startsAt,
      );
    }
    if (_story case final story?) {
      PlayerCard card(player) => cardOfParticipant(player);
      return knockoutWords(
        story,
        at: at.toDouble(),
        nameOf: (player) => names.short(card(player)),
        isLoved: (player) => loved.contains(eventPlayerKey(card(player))),
        ratingOf: (player) => _data.ratingOf(card(player)),
      );
    }
    return boardsWords(
      _boards!,
      at: at.toDouble(),
      over: _data.after,
      nameOf: names.short,
    );
  }

  // ---------------------------------------------------------------------
  // The panel beside a view.
  // ---------------------------------------------------------------------

  /// The round the panel tells: the one on now or just over, the first one
  /// before it.
  int get _round {
    final total = math.max(1, _data.steps.total);
    // A table without its rounds has one state: the last round played.
    if (_race != null && !_race!.byRound) {
      return _data.progress.reached.clamp(1, total);
    }
    return _now > _data.steps.total && _race?.playoff != null
        ? _data.steps.total + 1
        : _now.clamp(1, total);
  }

  (String, String)? _keysOf(GamesTourModel game) => (
    eventPlayerKey(game.whitePlayer),
    eventPlayerKey(game.blackPlayer),
  );

  /// The games of the round, those of the players in front first.
  List<GamesTourModel> _gamesOf(int round) {
    final games = _data.byStep[round] ?? const <GamesTourModel>[];
    final race = _race;
    if (race == null || !race.small) return games;
    final before = race.lanes()[(round - 1).clamp(0, race.last)];
    final place = {for (final (i, racer) in before.indexed) racer.key: i};
    int best(GamesTourModel game) => math.min(
      place[eventPlayerKey(game.whitePlayer)] ?? 99,
      place[eventPlayerKey(game.blackPlayer)] ?? 99,
    );
    return [...games]..sort((a, b) => best(a).compareTo(best(b)));
  }

  /// The two shown until the reader points at others.
  (String, String)? _firstPair() {
    if (_story case final story?) {
      final stage = math.min(_now, story.levels - 1);
      final pairs = [
        for (final pair in _data.pairsOf(stage))
          if (pair.a != null && pair.b != null) pair,
      ];
      if (pairs.isEmpty) return null;
      int strength(KnockoutPair pair) => pair.a!.rating + pair.b!.rating;
      bool live(KnockoutPair pair) =>
          (pair.duel?.started ?? false) && pair.duel?.winner == null;
      pairs.sort((a, b) {
        final byLive = (live(a) ? 0 : 1).compareTo(live(b) ? 0 : 1);
        return byLive != 0 ? byLive : strength(b).compareTo(strength(a));
      });
      final first = pairs.first;
      final keys = (eventPlayerKey(first.a!), eventPlayerKey(first.b!));
      final winner = first.duel?.winner;
      return winner != null &&
              eventPlayerKey(cardOfParticipant(winner)) == keys.$2
          ? (keys.$2, keys.$1)
          : keys;
    }
    final race = _race;
    if (race != null && _round > _data.steps.total) {
      final playoff = race.playoff;
      if (playoff != null) {
        return playoff.winner == playoff.b
            ? (playoff.b, playoff.a)
            : (playoff.a, playoff.b);
      }
    }
    final games = _gamesOf(_round);
    if (games.isNotEmpty) {
      final leader =
          race == null || _now == 0 ? null : race.leaders(_now).firstOrNull;
      if (leader != null) {
        for (final game in games) {
          final keys = _keysOf(game)!;
          if (keys.$1 == leader.key) return keys;
          if (keys.$2 == leader.key) return (keys.$2, keys.$1);
        }
      }
      return _keysOf(games.first);
    }
    // Nothing is paired: the two strongest.
    final players = _data.players;
    return players.length < 2
        ? null
        : (eventPlayerKey(players[0]), eventPlayerKey(players[1]));
  }

  /// The game of [key] in the round the time stands at, as a pair.
  (String, String)? _pairOf(String key) {
    if (_story case final story?) {
      for (final pair in _data.pairsOf(math.min(_now, story.levels - 1))) {
        if (pair.a == null || pair.b == null) continue;
        final keys = (eventPlayerKey(pair.a!), eventPlayerKey(pair.b!));
        if (keys.$1 == key) return keys;
        if (keys.$2 == key) return (keys.$2, keys.$1);
      }
      return null;
    }
    EventRound? found;
    for (final round in _data.games.roundsOf(key)) {
      final step = _data.steps.ofGame(round.game);
      if (step == null) continue;
      if (step == _round) return (key, eventPlayerKey(round.opponent));
      if (step < _round || found == null) found = round;
    }
    return found == null ? null : (key, eventPlayerKey(found.opponent));
  }

  Widget _panel(
    EventClock clock,
    (String, String)? pair, {
    int rows = 5,
    bool steady = false,
  }) => EventDuelPanel(
    about: _data,
    a: pair?.$1,
    b: pair?.$2,
    actions: _actions,
    clock: clock,
    rows: rows,
    steady: steady,
  );

  /// The round beside the race: its name, one game with the head to head, and
  /// the others to choose from.
  Widget _roundPanel(EventClock clock) {
    final pair = _pair ?? _firstPair();
    final String title;
    var small = '';
    List<EventRow> rows;
    if (_story case final story?) {
      final stage = math.min(_now, story.levels - 1);
      title =
          story.stages[stage].length == 1
              ? stageOfMatch(story.labels[stage])
              : story.labels[stage];
      if (_data.before && _data.startsAt != null) {
        small =
            '${clock.shortDay(_data.startsAt!)}, '
            '${clock.time(_data.startsAt!)}';
      }
      rows = [
        for (final (i, pair) in _data.pairsOf(stage).indexed)
          if (pair.a != null && pair.b != null) _matchRow('$i', pair),
      ];
    } else {
      final step = _data.step(_round);
      title = step?.name ?? 'Round $_round';
      final at = step?.startsAt;
      if (at != null) {
        small =
            _data.before
                ? '${clock.shortDay(at)}, ${clock.time(at)}'
                : _data.live && _now >= _last && _data.progress.playing
                ? ''
                : clock.shortDay(at);
      }
      rows =
          _round > _data.steps.total
              ? const []
              : [for (final game in _gamesOf(_round)) EventRow.ofGame(game)];
    }
    bool shown(EventRow row) {
      final keys = (eventPlayerKey(row.a), eventPlayerKey(row.b));
      return pair == keys || pair == (keys.$2, keys.$1);
    }

    final others = [
      for (final row in rows)
        if (!shown(row)) row,
    ];
    const most = 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              title,
              style: aboutText(context, size: 16, weight: FontWeight.w700),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                small,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: aboutText(context, color: context.chessColors.metadata),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _panel(clock, pair, rows: 4, steady: others.isNotEmpty),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 8),
          EventRows(
            about: _data,
            rows: others.take(most).toList(),
            selected: null,
            onPick:
                (row) => _pick(eventPlayerKey(row.a), eventPlayerKey(row.b)),
          ),
          if (others.length > most)
            if (_story != null
                    ? widget.onBracket ?? () => _choose(EventAboutView.whole)
                    : switch (widget.onGames) {
                      final open? =>
                        () => open(_data.byStep[_round]?.firstOrNull?.roundId),
                      null => null,
                    }
                case final open?)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: AboutLink(
                  _story != null
                      ? 'The whole bracket'
                      : 'All ${rows.length} games',
                  onTap: open,
                ),
              ),
        ],
      ],
    );
  }

  EventRow _matchRow(String id, KnockoutPair pair) {
    final duel = pair.duel;
    final winner = duel?.winner;
    final started = duel != null && (duel.started || winner != null);
    final first = duel?.aKey == eventPlayerKey(pair.a!);
    double of(bool left) => duel!.pointsOf(left == first ? duel.a : duel.b);
    final winnerKey =
        winner == null ? null : eventPlayerKey(cardOfParticipant(winner));
    return EventRow(
      id: id,
      a: pair.a!,
      b: pair.b!,
      result:
          started ? '${pointsText(of(true))}–${pointsText(of(false))}' : 'v',
      live: started && winner == null,
      aLost: winnerKey != null && winnerKey != eventPlayerKey(pair.a!),
      bLost: winnerKey != null && winnerKey != eventPlayerKey(pair.b!),
    );
  }

  // ---------------------------------------------------------------------
  // The views.
  // ---------------------------------------------------------------------

  Widget? _time() {
    if (_last - _first < 1) return null;
    final steps = _data.steps;
    final unit = _race?.racers.length == 2 ? 'game' : 'round';
    final stops = <(String, String)>[];
    for (var i = _first; i <= _last; i++) {
      if (_story case final story?) {
        final left = 1 << (story.levels - i);
        stops.add((
          '$left',
          i == story.levels ? 'One is left' : '${story.labels[i]}, $left left',
        ));
      } else if (_race != null) {
        final playing = i == _last && _race!.progress.playing;
        stops.add(
          i > steps.total
              ? ('Playoff', 'The playoff')
              : (
                '$i',
                i == 0
                    ? 'Before $unit 1'
                    : playing
                    ? '${capital(unit)} $i, being played'
                    : 'After $unit $i',
              ),
        );
      } else {
        stops.add(('$i', _data.step(i)?.name ?? 'Round $i'));
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: EventTimeline(
        stops: stops,
        at: _now - _first,
        pace: Duration(milliseconds: _story != null ? 1300 : 950),
        onChanged: (at) => _go(at + _first),
      ),
    );
  }

  /// [picture] with the time under it and [panel] beside it.
  Widget _beside(double width, Widget picture, Widget panel) {
    final time =
        _data.before
            ? Padding(
              padding: const EdgeInsets.only(top: 12),
              child: EventDaysRow(
                about: _data,
                clock: EventClock(now: DateTime.now()),
              ),
            )
            : _time();
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [picture, if (time != null) time],
    );
    if (width < 900) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: 22),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: panel,
            ),
          ),
        ],
      );
    }
    final (side, gap) = width >= 1240 ? (424.0, 34.0) : (372.0, 24.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        SizedBox(width: gap),
        SizedBox(width: side, child: panel),
      ],
    );
  }

  void _pointAt(String key) {
    final pair = _pairOf(key);
    if (pair == null) return;
    _rested(() => _pair = pair);
  }

  Widget _raceView(EventClock clock, double width) {
    final Widget picture;
    if (_story != null) {
      picture = EventLastStanding(
        about: _data,
        at: _now,
        onPlayer: _seePlayer,
        onPair: (a, b) => _rested(() => _pair = (a, b)),
      );
    } else if (_race case final race?) {
      picture = EventRaceView(
        about: _data,
        race: race,
        at: _now,
        onPlayer: _seePlayer,
        onPoint: _pointAt,
        onStandings: widget.onStandings,
      );
    } else if (_data.before) {
      picture = EventFieldView(
        about: _data,
        onPlayer: _seePlayer,
        onPoint: _pointAt,
      );
    } else {
      final pair = _pair ?? _firstPair();
      final games = _data.byStep[_round] ?? const <GamesTourModel>[];
      picture = EventRows(
        about: _data,
        large: true,
        rows: [for (final game in games.take(14)) EventRow.ofGame(game)],
        selected:
            games
                .where((game) {
                  final keys = _keysOf(game)!;
                  return pair == keys || pair == (keys.$2, keys.$1);
                })
                .firstOrNull
                ?.gameId,
        onPick: (row) => _pick(eventPlayerKey(row.a), eventPlayerKey(row.b)),
      );
      return _beside(width, picture, _panel(clock, pair, rows: 7));
    }
    return _beside(width, picture, _roundPanel(clock));
  }

  Widget _wholeView(EventClock clock, double width) {
    if (_story != null) {
      final pair = _hot ?? _pair ?? _firstPair();
      return EventTree(
        about: _data,
        selected: pair,
        onPick: _pick,
        onPoint: (pair) => _rested(() => _hot = pair),
        panel: _panel(clock, pair, rows: 6),
        panelWidth: width >= 1240 ? 424 : 372,
      );
    }
    if (_table) {
      final pair = _pair ?? _firstPair();
      final colors = context.chessColors;
      return _beside(
        width,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EventCrossTable(
              about: _data,
              at: _now,
              selected: pair,
              onPick: _pick,
              onPoint: (pair) => _rested(() => _hot = pair),
              onPlayer: _seePlayer,
            ),
            const SizedBox(height: 6),
            Text(
              _data.before
                  ? 'The number is the round in which the two meet.'
                  : colors.isLight
                  ? 'Dark is a win, grey a draw, white a loss. Read along the '
                      'row.'
                  : 'White is a win, grey a draw, dark a loss. Read along the '
                      'row.',
              style: aboutText(context, color: colors.metadata),
            ),
          ],
        ),
        _panel(clock, _hot ?? pair, rows: 7),
      );
    }
    final man =
        _man ??
        (_race == null || _now == 0
            ? null
            : _race!.leaders(_now).firstOrNull?.key) ??
        (_data.players.isEmpty ? null : eventPlayerKey(_data.players.first));
    final pair = man == null ? null : _pairOf(man);
    return _beside(
      width,
      EventCrowd(
        about: _data,
        at: _now,
        selected: man,
        onPick: (key) => setState(() => _man = key),
      ),
      pair == null
          ? EventDuelPanel(
            about: _data,
            a: man,
            b: null,
            actions: _actions,
            clock: clock,
          )
          : _panel(clock, pair, rows: 6),
    );
  }

  Widget _playersView(EventClock clock, double width) {
    final key = _player ?? _firstPlayer();
    final player = key == null ? null : _data.cards[key];
    if (key == null || player == null) return const SizedBox.shrink();
    final meetings = meetingsOf(_data, key, clock);
    final meeting =
        meetings.where((meeting) => meeting.id == _meeting).firstOrNull ??
        firstMeeting(meetings);
    Widget list(double height) => EventPlayersList(
      about: _data,
      selected: key,
      height: height,
      onSelect:
          (key) => setState(() {
            _player = key;
            _meeting = null;
          }),
    );
    final story = EventPlayerStory(
      about: _data,
      player: player,
      meetings: meetings,
      selected: meeting?.id,
      onMeeting: (meeting) => setState(() => _meeting = meeting.id),
      onOpenCard: () => _openCard(player),
    );
    // Nobody is paired: against the strongest of the others.
    final other =
        meeting?.opponent ??
        (_data.before
            ? _data.players
                .where((player) => eventPlayerKey(player) != key)
                .firstOrNull
            : null);
    final panel = _panel(
      clock,
      other == null ? null : (key, eventPlayerKey(other)),
      rows: 7,
    );
    if (width < 640) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          list(226),
          const SizedBox(height: 20),
          story,
          if (other != null) ...[const SizedBox(height: 20), panel],
        ],
      );
    }
    final wide = width >= 1240;
    if (width >= 1040) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: wide ? 262 : 220, child: list(560)),
          SizedBox(width: wide ? 26 : 20),
          Expanded(child: story),
          SizedBox(width: wide ? 26 : 20),
          if (other != null) SizedBox(width: wide ? 424 : 372, child: panel),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 220, child: list(640)),
        const SizedBox(width: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              story,
              if (other != null) ...[const SizedBox(height: 24), panel],
            ],
          ),
        ),
      ],
    );
  }

  String? _firstPlayer() {
    if (_data.champion case final champion?) return eventPlayerKey(champion);
    if (_race case final race?) return race.racers.firstOrNull?.key;
    if (_story != null) return _firstPair()?.$1;
    final first = _data.players.firstOrNull;
    return first == null ? null : eventPlayerKey(first);
  }

  // ---------------------------------------------------------------------

  List<(EventAboutView, String, IconData)> _choices() {
    final ko = _data.knockoutFormat;
    return [
      (
        EventAboutView.race,
        _data.before && (_story == null)
            ? _data.players.length <= 16
                ? 'Who comes'
                : 'Top players'
            : _story != null
            ? _data.before
                ? 'Who comes'
                : 'Last standing'
            : _race != null
            ? 'Race'
            : 'Boards',
        _data.before || ko
            ? Icons.grid_view_rounded
            : _race != null
            ? Icons.align_horizontal_left_rounded
            : Icons.view_list_rounded,
      ),
      if (_hasWhole)
        (
          EventAboutView.whole,
          ko
              ? 'Bracket'
              : _table
              ? 'Table'
              : 'Everyone',
          ko
              ? Icons.account_tree_outlined
              : _table
              ? Icons.grid_on_rounded
              : Icons.bar_chart_rounded,
        ),
      (EventAboutView.players, 'Players', Icons.person_outline_rounded),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final clock = EventClock(now: DateTime.now());
    final favorites = ref.watch(favoritePlayersProviderNew).valueOrNull;
    final loved = {
      for (final favorite in favorites ?? const [])
        if (_data.cards.containsKey('${favorite.fideId}')) '${favorite.fideId}',
    };
    final nobody = _data.players.isEmpty;
    final view = _viewOf(
      ref.watch(eventAboutViewProvider).valueOrNull,
      narrow: MediaQuery.sizeOf(context).width < 600,
    );
    final (title, line) = _words(
      clock,
      loved,
      view == EventAboutView.players ? _last : _now,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final colors = context.chessColors;
        final star = switch (widget.broadcast) {
          final broadcast? when _data.before => EventStarAction(
            broadcast: broadcast,
            atEnd: true,
          ),
          _ => null,
        };
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: aboutText(
                  context,
                  size: width < 600 ? 22 : 25,
                  height: 1.2,
                  weight: FontWeight.w700,
                ).copyWith(letterSpacing: -.4),
              ),
            ),
            if (line.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                line,
                style: aboutText(
                  context,
                  size: 15,
                  height: 1.45,
                  color: colors.secondary,
                ),
              ),
            ],
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (width < 600) ...[
              words,
              if (star != null)
                Padding(padding: const EdgeInsets.only(top: 14), child: star),
              if (widget.picker case final picker?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(alignment: Alignment.centerLeft, child: picker),
                ),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: words),
                  if (widget.picker case final picker?) ...[
                    const SizedBox(width: 24),
                    picker,
                  ],
                  if (star != null) ...[const SizedBox(width: 24), star],
                ],
              ),
            const SizedBox(height: 14),
            EventHowItWorks(
              plan: _data.plan,
              about: (event: widget.event, tour: _data.tour.id),
            ),
            const SizedBox(height: 14),
            if (nobody)
              EventDaysRow(about: _data, clock: clock)
            else ...[
              _Switch(choices: _choices(), selected: view, onSelect: _choose),
              const SizedBox(height: 12),
              switch (view) {
                EventAboutView.race => _raceView(clock, width),
                EventAboutView.whole => _wholeView(clock, width),
                EventAboutView.players => _playersView(clock, width),
              },
            ],
          ],
        );
      },
    );
  }
}

/// The switch between the three ways to look at the event.
class _Switch extends StatelessWidget {
  const _Switch({
    required this.choices,
    required this.selected,
    required this.onSelect,
  });

  final List<(EventAboutView, String, IconData)> choices;
  final EventAboutView selected;
  final ValueChanged<EventAboutView> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    // On a phone the three stand on one line without their pictures.
    final tight = MediaQuery.sizeOf(context).width < 480;
    return Semantics(
      label: 'How to look at the event',
      container: true,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final (view, label, icon) in choices)
            AboutTap(
              onTap: () => onSelect(view),
              selected: view == selected,
              label: label,
              radius: 8,
              builder: (context, hot) {
                final on = view == selected;
                return Container(
                  height: 36,
                  padding: EdgeInsets.fromLTRB(tight ? 14 : 10, 0, 14, 0),
                  decoration: BoxDecoration(
                    color:
                        on
                            ? Color.lerp(colors.panel, colors.accent, .17)
                            : hot
                            ? colors.hover
                            : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!tight) ...[
                        Icon(
                          icon,
                          size: 19,
                          color: on ? colors.accent : colors.secondary,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: aboutText(
                          context,
                          weight: FontWeight.w600,
                          color: on || hot ? null : colors.secondary,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
