import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_duel.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_history.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// What the parts of the picture can open.
class EventAboutActions {
  const EventAboutActions({
    required this.openGame,
    required this.openOldGame,
    required this.openCard,
    required this.seePlayer,
  });

  final ValueChanged<GamesTourModel> openGame;

  /// A game of two players from before this event.
  final void Function(GamesTourModel game, List<GamesTourModel> all)
  openOldGame;

  /// The player's performance card.
  final ValueChanged<PlayerCard> openCard;

  /// The player in the view of players.
  final ValueChanged<String> seePlayer;
}

/// Two players of the event: their photos, the score between them here, the
/// board, and every game they have played.
class EventDuelPanel extends ConsumerStatefulWidget {
  const EventDuelPanel({
    super.key,
    required this.about,
    required this.a,
    required this.b,
    required this.actions,
    required this.clock,
    this.rows = 5,
    this.steady = false,
  });

  final EventAbout about;

  /// Their keys. Without a second one the first is shown alone.
  final String? a;
  final String? b;
  final EventAboutActions actions;
  final EventClock clock;

  /// Games on the list before it is opened.
  final int rows;

  /// Something stands under the panel: it keeps its height while the earlier
  /// games arrive.
  final bool steady;

  @override
  ConsumerState<EventDuelPanel> createState() => _EventDuelPanelState();
}

/// What is known of the games two players played before this event.
enum _Earlier { waiting, read, unknown, failed }

class _EventDuelPanelState extends ConsumerState<EventDuelPanel> {
  /// The two whose games were asked for: the pointer crosses many pairs on
  /// its way to one.
  (String?, String?)? _asked;
  Timer? _rest;
  bool _all = false;

  (String?, String?) get _pair => (widget.a, widget.b);

  @override
  void initState() {
    super.initState();
    // Whoever only passes through the page asks the archive for nothing.
    _askAfter(const Duration(milliseconds: 900));
  }

  void _askAfter(Duration wait) {
    _rest?.cancel();
    _rest = Timer(wait, () {
      if (mounted) setState(() => _asked = _pair);
    });
  }

  @override
  void didUpdateWidget(EventDuelPanel old) {
    super.didUpdateWidget(old);
    if (_pair == (old.a, old.b)) return;
    _all = false;
    _askAfter(const Duration(milliseconds: 220));
  }

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final about = widget.about;
    final duel =
        widget.a == null || widget.b == null
            ? null
            : EventDuel.of(about, widget.a!, widget.b!);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 400;
          return Padding(
            padding: EdgeInsets.all(compact ? 11 : 14),
            child:
                duel == null
                    ? _alone(context)
                    : _duel(context, duel, compact, box.maxWidth),
          );
        },
      ),
    );
  }

  Widget _alone(BuildContext context) {
    final player = widget.about.cards[widget.a];
    if (player == null) return const SizedBox(height: 120);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(width: 200, height: 240, child: EventPhoto(player)),
        ),
        const SizedBox(height: 12),
        Text(
          eventFullName(player.name),
          textAlign: TextAlign.center,
          style: aboutText(context, size: 22, weight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          widget.about.before ? 'No opponent is known yet.' : 'No game here.',
          style: aboutText(context, color: context.chessColors.metadata),
        ),
      ],
    );
  }

  Widget _duel(
    BuildContext context,
    EventDuel duel,
    bool compact,
    double width,
  ) {
    final colors = context.chessColors;
    final clock = widget.clock;
    final photo = compact ? 92.0 : 104.0;
    final board = duel.onBoard;
    final asked = _asked == _pair;
    final key = pairKeyOf(duel.a, duel.b);
    final known =
        key == null || !asked && !ref.exists(pairGamesProvider(key))
            ? null
            : ref.watch(pairGamesProvider(key));
    final before = gamesBefore(
      games: known?.valueOrNull ?? const [],
      a: duel.a,
      here: [...duel.rounds, ...duel.playoff],
      from: widget.about.tour.dates.firstOrNull,
      to: widget.about.tour.dates.lastOrNull,
      event: widget.about.tour.name,
    );
    final all = [...duel.gamesHere, ...before.games];
    final earlier =
        key == null
            ? _Earlier.unknown
            : known?.hasValue ?? false
            ? _Earlier.read
            : known == null || known.isLoading
            ? _Earlier.waiting
            : _Earlier.failed;

    Widget side(PlayerCard player) => SizedBox(
      width: photo,
      child: Column(
        children: [
          SizedBox(
            width: photo,
            height: photo * 1.19,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: EventPhoto(player),
                ),
                Positioned(top: 0, right: 0, child: EventHeart(player)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          AboutTap(
            onTap: () => widget.actions.openCard(player),
            radius: 3,
            label: 'Open the performance card of ${eventFullName(player.name)}',
            builder:
                (context, hot) => AboutSnug(
                  widget.about.names.short(player),
                  least: .7,
                  align: TextAlign.center,
                  style: aboutText(
                    context,
                    weight: FontWeight.w700,
                  ).copyWith(decoration: hot ? TextDecoration.underline : null),
                ),
          ),
          const SizedBox(height: 1),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              EventFlag(player),
              if (widget.about.ratingOf(player) case final rating
                  when rating > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$rating',
                  style: aboutText(
                    context,
                    size: 13,
                    color: colors.metadata,
                    figures: true,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    final live = duel.live != null;
    final score = duel.score;
    final sided = width >= 330;
    final boardWide =
        !sided
            ? math.min(width - 28, 300.0)
            : compact
            ? 176.0
            : 208.0;
    final card =
        board == null
            ? null
            : SizedBox(
              width: boardWide,
              child: LiveDesktopGameCard(
                key: ValueKey(board.game.gameId),
                // Title and rating stand above; the name needs the room.
                game: _plain(board.game),
                tournamentTitle: widget.about.tour.name,
                layout: DesktopCardLayout.grid,
                openOnSingleClick: true,
                streamingEnabled: board.live,
                allowStockfishFallback: false,
                onTap: () => widget.actions.openGame(board.game),
              ),
            );
    final list = _games(
      context,
      duel,
      all,
      earlier,
      metSince: before.metSince,
      again: key == null ? null : () => retryPairGames(ref, key),
      wide: board == null,
      tight: board != null && compact,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            side(duel.a),
            Expanded(
              child: SizedBox(
                height: photo * 1.19,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        duel.title(clock),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: aboutText(
                          context,
                          size: 13,
                          weight: FontWeight.w500,
                          color: colors.secondary,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          score,
                          style: aboutText(
                            context,
                            size: compact ? 29 : 34,
                            weight: FontWeight.w700,
                            height: 1.25,
                            figures: true,
                          ).copyWith(letterSpacing: -.6),
                        ),
                      ),
                      Text(
                        duel.line(clock),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: aboutText(
                          context,
                          size: 13,
                          weight: live ? FontWeight.w500 : FontWeight.w400,
                          color: live ? colors.accent : colors.metadata,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            side(duel.b),
          ],
        ),
        const SizedBox(height: 14),
        if (card != null && sided)
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  widget.steady
                      ? compact
                          ? 262
                          : 286
                      : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                card,
                const SizedBox(width: 14),
                Expanded(child: list),
              ],
            ),
          )
        else ...[
          if (card != null) ...[
            Center(child: card),
            const SizedBox(height: 14),
          ],
          list,
        ],
      ],
    );
  }

  GamesTourModel _plain(GamesTourModel game) => game.copyWith(
    whitePlayer: game.whitePlayer.copyWith(rating: 0, title: ''),
    blackPlayer: game.blackPlayer.copyWith(rating: 0, title: ''),
  );

  Widget _games(
    BuildContext context,
    EventDuel duel,
    List<PairGame> all,
    _Earlier earlier, {
    required bool metSince,
    required VoidCallback? again,
    required bool wide,
    required bool tight,
  }) {
    final colors = context.chessColors;
    final tally = pairTally(all);
    final points = tally.wins + tally.draws / 2;
    final other = tally.losses + tally.draws / 2;
    final names = widget.about.names;
    final shown = _all ? all : all.take(widget.rows).toList();
    final old = [
      for (final game in all)
        if (!game.here) game.game,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                // Without the earlier games the score is of this event alone.
                earlier == _Earlier.read || earlier == _Earlier.waiting
                    // The page tells the event as it was: what the two played
                    // after it is on Head to Head.
                    ? metSince
                        ? 'Up to here'
                        : 'All games'
                    : all.isEmpty
                    ? 'Earlier games'
                    : 'In this event',
                style: aboutText(context, weight: FontWeight.w700),
              ),
            ),
            if (all.isNotEmpty && earlier != _Earlier.waiting)
              Text(
                '${pointsText(points)}–${pointsText(other)}',
                style: aboutText(
                  context,
                  weight: FontWeight.w700,
                  figures: true,
                ),
              ),
          ],
        ),
        const SizedBox(height: 7),
        if (all.isEmpty)
          Text(switch (earlier) {
            _Earlier.waiting => '',
            _Earlier.read => 'They have not met before.',
            _Earlier.unknown => 'None are known.',
            _Earlier.failed => 'They did not load.',
          }, style: aboutText(context, color: colors.metadata))
        else ...[
          _Tally(tally),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(child: _under(context, names.short(duel.a))),
              if (tally.draws > 0 && !tight)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _under(context, 'draws'),
                ),
              Expanded(
                child: _under(context, names.short(duel.b), TextAlign.end),
              ),
            ],
          ),
          const SizedBox(height: 5),
          for (final game in shown)
            _GameRow(
              game,
              oneLine: wide || widget.steady,
              onTap:
                  () =>
                      game.here
                          ? widget.actions.openGame(game.game)
                          : widget.actions.openOldGame(game.game, old),
            ),
          if (all.length > widget.rows)
            Align(
              alignment: Alignment.centerLeft,
              child: AboutLink(
                _all ? 'Show fewer' : 'All ${all.length} games',
                size: 13,
                onTap: () => setState(() => _all = !_all),
              ),
            ),
        ],
        if (earlier == _Earlier.failed && again != null) ...[
          const SizedBox(height: 4),
          if (all.isNotEmpty)
            Text(
              'Their earlier games did not load.',
              style: aboutText(context, size: 13, color: colors.metadata),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: AboutLink('Try again', size: 13, onTap: again),
          ),
        ],
      ],
    );
  }

  Widget _under(
    BuildContext context,
    String text, [
    TextAlign align = TextAlign.start,
  ]) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: aboutText(context, size: 12, color: context.chessColors.metadata),
  );
}

/// Wins, draws and losses as one bar, as long as there were of each.
class _Tally extends StatelessWidget {
  const _Tally(this.tally);

  final ({int wins, int draws, int losses}) tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final parts = [
      (tally.wins, 1.0),
      (tally.draws, .5),
      (tally.losses, 0.0),
    ].where((part) => part.$1 > 0);
    return Semantics(
      label: '${tally.wins} wins, ${tally.draws} draws, ${tally.losses} losses',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 22,
          child: Row(
            children: [
              for (final (i, (count, points)) in parts.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(
                  // A single game still has room for its number.
                  flex: math.max(
                    count,
                    ((tally.wins + tally.draws + tally.losses) * .13).ceil(),
                  ),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.resultColors(points).$1,
                      border:
                          points == 0
                              ? Border.all(color: colors.resultColors(.5).$1)
                              : null,
                    ),
                    child: Text(
                      '$count',
                      style: aboutText(
                        context,
                        size: 12,
                        height: 1,
                        weight: FontWeight.w700,
                        color: colors.resultColors(points).$2,
                        figures: true,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow(this.game, {required this.oneLine, required this.onTap});

  final PairGame game;
  final bool oneLine;
  final VoidCallback onTap;

  static final _month = DateFormat('MMM y', 'en_US');
  static final _day = DateFormat('EEE, MMM d', 'en_US');

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final played = game.day?.toLocal();
    final when =
        played == null
            ? ''
            : game.here
            ? _day.format(played)
            : '${_month.format(played)}, ${game.speed}';
    final result = switch (game.points) {
      1 => '1–0',
      0 => '0–1',
      _ => '½–½',
    };
    final name =
        game.here
            ? game.label
            : game.event.isEmpty
            ? 'Another event'
            : game.event;
    return AboutTap(
      onTap: onTap,
      radius: 4,
      label: '$name, $when, $result. Open the game',
      builder:
          (context, hot) => DecoratedBox(
            decoration: BoxDecoration(
              color: hot ? colors.hover : null,
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: oneLine ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: aboutText(context, size: 13, height: 1.3),
                        ),
                        if (when.isNotEmpty)
                          Text(
                            when,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: aboutText(
                              context,
                              size: 12,
                              color: colors.metadata,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    result,
                    style: aboutText(
                      context,
                      size: 13,
                      weight: FontWeight.w500,
                      figures: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }
}
