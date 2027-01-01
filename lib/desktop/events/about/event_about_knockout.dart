import 'dart:math' as math;

import 'package:chessever/desktop/events/about/event_about_data.dart';
import 'package:chessever/desktop/events/about/event_about_look.dart';
import 'package:chessever/desktop/events/about/event_games.dart';
import 'package:chessever/desktop/events/about/event_words.dart';
import 'package:chessever/desktop/events/about/knockout_story.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// The players of a pair at one stage of a knockout.
typedef KnockoutPair = ({PlayerCard? a, PlayerCard? b, KnockoutDuel? duel});

extension EventKnockoutPairs on EventAbout {
  PlayerCard? _card(BracketParticipant? player) {
    if (player == null) return null;
    final card = cardOfParticipant(player);
    return cards[eventPlayerKey(card)] ?? card;
  }

  /// Who meets whom in [stage], in the order of the draw.
  List<KnockoutPair> pairsOf(int stage) {
    final story = knockout!;
    return [
      for (var i = 0; i < story.stages[stage].length; i++)
        (
          a: _card(story.holder(stage, i * 2)),
          b:
              // Who came through without a match met nobody.
              stage < story.levels && story.stages[stage][i].free != null
                  ? null
                  : _card(story.holder(stage, i * 2 + 1)),
          duel: story.stages[stage][i].duel,
        ),
    ];
  }

  /// The last stop of the time under a knockout: the stage on now, or the
  /// title.
  int get knockoutLast => knockout!.over ? knockout!.levels : knockout!.done;

  PlayerCard? get champion => _card(knockout?.champion);
}

/// "4 of 8": the score of a match as a pill between two photos.
class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.live, this.size = 15});

  final String text;
  final bool live;
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: live ? const Color(0xFF0FB4E5) : Colors.white,
      borderRadius: BorderRadius.circular(99),
      boxShadow: const [
        BoxShadow(
          color: Color(0x66000000),
          blurRadius: 10,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: size * .86,
        vertical: size * .2,
      ),
      child: Text(
        text,
        style: aboutText(
          context,
          size: size,
          weight: FontWeight.w700,
          color: const Color(0xFF111111),
          figures: true,
        ),
      ),
    ),
  );
}

/// The last ones standing: only who is still in, the two of a match beside
/// each other, until one is left.
class EventLastStanding extends StatelessWidget {
  const EventLastStanding({
    super.key,
    required this.about,
    required this.at,
    required this.onPlayer,
    required this.onPair,
  });

  final EventAbout about;
  final int at;
  final ValueChanged<String> onPlayer;
  final void Function(String a, String b) onPair;

  @override
  Widget build(BuildContext context) {
    final story = about.knockout!;
    if (at >= story.levels && about.champion != null) {
      return _Champion(about: about, onPlayer: onPlayer, onPair: onPair);
    }
    final pairs = about.pairsOf(math.min(at, story.levels - 1));
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth;
        final narrow = wide < 620;
        final count = pairs.length;
        // Two next to each other in a wide pair, one over the other in a
        // narrow one.
        final (columns, sideBySide, height) = switch (count) {
          1 => (1, true, narrow ? 230.0 : 400.0),
          2 => narrow ? (1, true, 210.0) : (2, true, 340.0),
          <= 4 => narrow ? (2, false, 300.0) : (4, false, wide / 4 * 1.9),
          <= 8 => narrow ? (2, true, 128.0) : (4, true, 176.0),
          _ =>
            narrow ? (4, false, wide / 4 * 1.9) : (8, false, wide / 8 * 1.95),
        };
        const gap = 10.0;
        final width = (wide - gap * (columns - 1)) / columns;
        final nameSize = switch (count) {
          1 => narrow ? 17.0 : 24.0,
          2 => 18.0,
          <= 4 => 15.0,
          _ => 13.0,
        };
        return Wrap(
          spacing: gap - .01,
          runSpacing: gap,
          children: [
            for (final pair in pairs)
              SizedBox(
                width: width,
                height: height,
                child: _pair(
                  context,
                  pair,
                  sideBySide: sideBySide,
                  nameSize: nameSize,
                  hearts: count <= 4,
                  full: count <= 2 || count <= 4 && !narrow,
                  pill:
                      count == 1
                          ? 26
                          : count <= 4
                          ? 15
                          : 13,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _pair(
    BuildContext context,
    KnockoutPair pair, {
    required bool sideBySide,
    required double nameSize,
    required bool hearts,
    required bool full,
    required double pill,
  }) {
    final duel = pair.duel;
    final winner = duel?.winner;
    final started = duel?.started ?? false;
    final live = started && winner == null;
    Widget tile(PlayerCard? player, bool first) {
      if (player == null) {
        return ColoredBox(
          color: context.chessColors.panel,
          child: Center(
            child: Icon(
              Icons.person_outline_rounded,
              size: 34,
              color: context.chessColors.metadata.withValues(alpha: .5),
            ),
          ),
        );
      }
      final key = eventPlayerKey(player);
      final out =
          winner != null && key != (winner == duel!.a ? duel.aKey : duel.bKey);
      return EventTile(
        player: player,
        name: full ? about.names.full(player) : about.names.short(player),
        gone: out,
        heart: hearts,
        nameSize: nameSize,
        onTap: () => onPlayer(key),
        onPoint:
            pair.a == null || pair.b == null
                ? null
                : (over) =>
                    over
                        ? onPair(
                          eventPlayerKey(pair.a!),
                          eventPlayerKey(pair.b!),
                        )
                        : null,
      );
    }

    final tiles = [
      Expanded(child: tile(pair.a, true)),
      const SizedBox(width: 3, height: 3),
      Expanded(child: tile(pair.b, false)),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        fit: StackFit.expand,
        children: [
          sideBySide
              ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: tiles,
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: tiles,
              ),
          if (pair.a != null && pair.b != null)
            IgnorePointer(
              child: Center(
                child: _Pill(
                  started || winner != null
                      ? _score(duel!, eventPlayerKey(pair.a!))
                      : 'v',
                  live: live,
                  size: pill,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _score(KnockoutDuel duel, String left) {
    final (a, b) =
        duel.aKey == left
            ? (duel.match.participant1Score, duel.match.participant2Score)
            : (duel.match.participant2Score, duel.match.participant1Score);
    return '${pointsText(a)} – ${pointsText(b)}';
  }
}

class _Champion extends StatelessWidget {
  const _Champion({
    required this.about,
    required this.onPlayer,
    required this.onPair,
  });

  final EventAbout about;
  final ValueChanged<String> onPlayer;
  final void Function(String a, String b) onPair;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final player = about.champion!;
    final key = eventPlayerKey(player);
    // Every match of theirs the bracket knows, the last one first.
    final path =
        [
          for (final stage in about.bracket?.stages ?? const <KnockoutStage>[])
            for (final match in stage.matches)
              if (KnockoutDuel(match) case final duel
                  when duel.aKey == key || duel.bKey == key)
                (stageOfMatch(stage.label), duel),
        ].reversed.toList();
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 620;
        final photo = SizedBox(
          width: narrow ? box.maxWidth : 330,
          height: narrow ? 300 : math.max(412, 118.0 + path.length * 37),
          child: Stack(
            fit: StackFit.expand,
            children: [
              EventPhoto(player),
              Positioned(right: 4, top: 4, child: EventHeart(player)),
            ],
          ),
        );
        final words = Padding(
          padding: EdgeInsets.fromLTRB(narrow ? 16 : 0, 22, 22, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AboutTap(
                onTap: () => onPlayer(key),
                label: about.names.full(player),
                builder:
                    (context, hot) => Align(
                      alignment: Alignment.centerLeft,
                      child: AboutSnug(
                        about.names.full(player),
                        style: aboutText(
                          context,
                          size: 30,
                          height: 1.15,
                          weight: FontWeight.w700,
                        ).copyWith(
                          letterSpacing: -.6,
                          decoration: hot ? TextDecoration.underline : null,
                        ),
                      ),
                    ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: Text(
                  path.length == 1
                      ? 'One match, won'
                      : path.length == 2
                      ? 'Two matches, both won'
                      : '${capital(countText(path.length))} matches, all won',
                  style: aboutText(context, size: 15, color: colors.secondary),
                ),
              ),
              for (final (stage, duel) in path)
                _PathRow(
                  stage: stage,
                  duel: duel,
                  mine: key,
                  about: about,
                  large: path.length <= 3,
                  onPair: onPair,
                ),
            ],
          ),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: colors.panel,
            child:
                narrow
                    ? Column(children: [photo, words])
                    : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        photo,
                        const SizedBox(width: 30),
                        Expanded(child: words),
                      ],
                    ),
          ),
        );
      },
    );
  }
}

class _PathRow extends StatelessWidget {
  const _PathRow({
    required this.stage,
    required this.duel,
    required this.mine,
    required this.about,
    required this.large,
    required this.onPair,
  });

  final String stage;
  final KnockoutDuel duel;
  final String mine;

  /// Few matches have room for more than a line.
  final bool large;
  final EventAbout about;
  final void Function(String a, String b) onPair;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final first = duel.aKey == mine;
    final otherKey = first ? duel.bKey : duel.aKey;
    final other =
        about.cards[otherKey] ?? cardOfParticipant(first ? duel.b : duel.a);
    final own = duel.pointsOf(first ? duel.a : duel.b);
    final theirs = duel.pointsOf(first ? duel.b : duel.a);
    return AboutTap(
      onTap: () => onPair(mine, otherKey),
      onPoint: (over) => over ? onPair(mine, otherKey) : null,
      label:
          '${about.names.full(other)}, $stage, '
          '${pointsText(own)} to ${pointsText(theirs)}',
      builder:
          (context, hot) => Container(
            height: large ? 62 : 37,
            decoration: BoxDecoration(
              color: hot ? colors.hover : null,
              border: Border(top: BorderSide(color: colors.divider)),
            ),
            child: Row(
              children: [
                EventPhoto.face(other, size: large ? 46 : 28),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    about.names.short(other),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: aboutText(context, weight: FontWeight.w500),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    stage,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: aboutText(context, size: 13, color: colors.metadata),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${pointsText(own)}–${pointsText(theirs)}',
                  style: aboutText(
                    context,
                    weight: FontWeight.w700,
                    figures: true,
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

/// The tree of a knockout, growing from both sides to the middle, where the
/// match under the pointer is told.
class EventTree extends StatelessWidget {
  const EventTree({
    super.key,
    required this.about,
    required this.selected,
    required this.onPick,
    required this.onPoint,
    required this.panel,
    required this.panelWidth,
  });

  final EventAbout about;
  final (String, String)? selected;
  final void Function(String a, String b) onPick;
  final ValueChanged<(String, String)?> onPoint;

  /// The head to head in the middle, and how wide it is.
  final Widget panel;
  final double panelWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final story = about.knockout!;
      final wings = story.levels - 1;
      const gap = 22.0;
      final beside = box.maxWidth >= panelWidth + 2 * 128 + 2 * gap;
      final wing =
          beside
              ? (box.maxWidth - panelWidth - 2 * gap) / 2
              : (box.maxWidth - 12) / 2;
      final narrow = box.maxWidth < 620;
      final shown = narrow ? 0 : math.min(wings, ((wing + 9) / 124).floor());
      // The stage on now is always there, however many are still to come.
      final from =
          about.live ? math.min(wings - shown, story.done) : wings - shown;
      final large = beside && wings == 1 && wing >= 250;

      // One height for every stage, so each match stands beside the two it
      // comes from. Only beside the panel there is height to fill.
      final tall = math.max(
        beside ? 460.0 : 0.0,
        shown < 1 ? 0.0 : (about.pairsOf(from).length / 2).ceil() * 104.0,
      );

      Widget side(bool right) {
        final columns = [
          for (var stage = from; stage < from + shown; stage++)
            Expanded(
              child: _column(
                context,
                stage,
                right: right,
                large: large,
                height: tall,
              ),
            ),
        ];
        final ordered = right ? columns.reversed.toList() : columns;
        return SizedBox(
          width: wing,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, column) in ordered.indexed) ...[
                if (i > 0) const SizedBox(width: 9),
                column,
              ],
            ],
          ),
        );
      }

      final early = _Early(
        about: about,
        before: from,
        onPick: onPick,
        onPoint: onPoint,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (narrow)
            _stages(context)
          else if (beside)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wings > 0) side(false),
                const SizedBox(width: gap),
                Expanded(child: panel),
                const SizedBox(width: gap),
                if (wings > 0) side(true),
              ],
            )
          else ...[
            if (wings > 0)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [side(false), const SizedBox(width: 12), side(true)],
              ),
            const SizedBox(height: 14),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    if (_final case final pair? when pair.a != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _Match(
                          about: about,
                          pair: pair,
                          selected: _on(pair),
                          onPick: onPick,
                          onPoint: onPoint,
                        ),
                      ),
                    panel,
                  ],
                ),
              ),
            ),
          ],
          if (_third case final third?) ...[
            const SizedBox(height: 18),
            Text(
              third.$1,
              style: aboutText(
                context,
                size: 13,
                weight: FontWeight.w500,
                color: context.chessColors.metadata,
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 210,
                child: _Match(
                  about: about,
                  pair: third.$2,
                  selected: _on(third.$2),
                  onPick: onPick,
                  onPoint: onPoint,
                ),
              ),
            ),
          ],
          if (!narrow) early,
        ],
      );
    },
  );

  KnockoutPair? get _final =>
      about.pairsOf(about.knockout!.levels - 1).firstOrNull;

  /// The match of the two who lost their semifinals, where there is one.
  (String, KnockoutPair)? get _third {
    for (final stage in about.bracket?.stages ?? const <KnockoutStage>[]) {
      final label = stage.label.toLowerCase();
      if (!label.contains('third') && !label.contains('3rd')) continue;
      final match = stage.matches.firstOrNull;
      if (match == null) return null;
      final duel = KnockoutDuel(match);
      final a = about.cards[duel.aKey];
      final b = about.cards[duel.bKey];
      if (a == null || b == null) return null;
      return (stage.label, (a: a, b: b, duel: duel));
    }
    return null;
  }

  bool _on(KnockoutPair pair) {
    if (pair.a == null || pair.b == null) return false;
    final keys = (eventPlayerKey(pair.a!), eventPlayerKey(pair.b!));
    return selected == keys || selected == (keys.$2, keys.$1);
  }

  Widget _column(
    BuildContext context,
    int stage, {
    required bool right,
    required bool large,
    required double height,
  }) {
    final story = about.knockout!;
    final pairs = about.pairsOf(stage);
    final half = pairs.length ~/ 2;
    final own = right ? pairs.sublist(half) : pairs.sublist(0, half);
    final body = [
      for (final pair in own)
        _Match(
          about: about,
          pair: pair,
          right: right,
          large: large,
          selected: _on(pair),
          onPick: onPick,
          onPoint: onPoint,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          story.labels[stage],
          textAlign: right ? TextAlign.end : TextAlign.start,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: aboutText(
            context,
            size: 13,
            weight: FontWeight.w500,
            color: context.chessColors.metadata,
          ),
        ),
        const SizedBox(height: 6),
        if (large)
          ...body
        else
          SizedBox(
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: body,
            ),
          ),
      ],
    );
  }

  /// One stage under the other, the last one first, where a tree has no room.
  Widget _stages(BuildContext context) {
    final story = about.knockout!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel,
        for (var stage = story.levels - 1; stage >= 0; stage--)
          if ([
                for (final pair in about.pairsOf(stage))
                  if (pair.a != null || pair.b != null) pair,
              ]
              case final pairs when pairs.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              pairs.length == 1
                  ? stageOfMatch(story.labels[stage])
                  : story.labels[stage],
              style: aboutText(context, size: 15, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder:
                  (context, box) => Wrap(
                    spacing: 7.99,
                    runSpacing: 8,
                    children: [
                      for (final pair in pairs)
                        SizedBox(
                          width:
                              pairs.length == 1
                                  ? box.maxWidth
                                  : (box.maxWidth - 8) / 2,
                          child: _Match(
                            about: about,
                            pair: pair,
                            selected: _on(pair),
                            onPick: onPick,
                            onPoint: onPoint,
                          ),
                        ),
                    ],
                  ),
            ),
          ],
      ],
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.about,
    required this.pair,
    required this.selected,
    required this.onPick,
    required this.onPoint,
    this.right = false,
    this.large = false,
  });

  final EventAbout about;
  final KnockoutPair pair;
  final bool selected;
  final bool right;
  final bool large;
  final void Function(String a, String b) onPick;
  final ValueChanged<(String, String)?> onPoint;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final duel = pair.duel;
    final live = (duel?.started ?? false) && duel?.winner == null;
    final known = pair.a != null && pair.b != null;
    final keys =
        known ? (eventPlayerKey(pair.a!), eventPlayerKey(pair.b!)) : null;
    return AboutTap(
      onTap: keys == null ? null : () => onPick(keys.$1, keys.$2),
      onPoint: keys == null ? null : (over) => onPoint(over ? keys : null),
      radius: 8,
      selected: selected,
      label:
          keys == null
              ? 'Not known yet'
              : '${about.names.short(pair.a!)} against '
                  '${about.names.short(pair.b!)}',
      builder:
          (context, hot) => Container(
            clipBehavior: Clip.antiAlias,
            foregroundDecoration:
                live || selected
                    ? BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: live ? colors.accent : colors.foreground,
                        width: selected ? 2 : 1.5,
                      ),
                    )
                    : null,
            decoration: BoxDecoration(
              color: hot ? colors.hover : colors.panel,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                _player(context, pair.a),
                Container(height: 1, color: colors.divider),
                _player(context, pair.b),
              ],
            ),
          ),
    );
  }

  Widget _player(BuildContext context, PlayerCard? player) {
    final colors = context.chessColors;
    final high = large ? 226.0 : 46.0;
    if (player == null) {
      return SizedBox(
        height: high,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Align(
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 35,
              height: 35,
              decoration: BoxDecoration(
                color: colors.hover,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ),
      );
    }
    final key = eventPlayerKey(player);
    final duel = pair.duel;
    final first = duel?.aKey == key;
    final winner = duel?.winner;
    final out = winner != null && winner != (first ? duel!.a : duel!.b);
    final score =
        duel != null && (duel.started || winner != null)
            ? pointsText(duel.pointsOf(first ? duel.a : duel.b))
            : '';
    final photo =
        large
            ? Expanded(
              flex: 5,
              child: SizedBox(
                height: high,
                child: EventPhoto(player, gone: out),
              ),
            )
            : EventPhoto.face(player, size: 35, gone: out);
    final words = Expanded(
      flex: 4,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? 10 : 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AboutSnug(
                    about.names.short(player),
                    style: aboutText(
                      context,
                      size: large ? 19 : 13.5,
                      height: 1.3,
                      weight: large ? FontWeight.w700 : FontWeight.w500,
                      color: out ? colors.metadata : null,
                    ),
                  ),
                ),
                EventLoved(player),
              ],
            ),
            if (score.isNotEmpty)
              Text(
                score,
                style: aboutText(
                  context,
                  size: large ? 32 : 14,
                  height: 1.25,
                  weight: FontWeight.w700,
                  color: out ? colors.metadata : null,
                  figures: true,
                ),
              ),
          ],
        ),
      ),
    );
    return SizedBox(
      height: high,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? 0 : 6),
        child: Row(children: right ? [words, photo] : [photo, words]),
      ),
    );
  }
}

/// Everybody who went out before the first stage of the tree.
class _Early extends StatelessWidget {
  const _Early({
    required this.about,
    required this.before,
    required this.onPick,
    required this.onPoint,
  });

  final EventAbout about;

  /// The first stage of the story that has its own column.
  final int before;
  final void Function(String a, String b) onPick;
  final ValueChanged<(String, String)?> onPoint;

  @override
  Widget build(BuildContext context) {
    final story = about.knockout!;
    final first = before < story.labels.length ? story.labels[before] : 'Final';
    int ratingOf(String key) => switch (about.cards[key]) {
      null => 0,
      final card => about.ratingOf(card),
    };
    final stages = <(String, List<(String, String)>)>[];
    for (final stage in about.bracket?.stages ?? const <KnockoutStage>[]) {
      if (stage.label == first) break;
      if (stage.label.toLowerCase().contains('third')) continue;
      final lost = <(String, String)>[];
      for (final match in stage.matches) {
        final duel = KnockoutDuel(match);
        final winner = duel.winner;
        if (winner == null) continue;
        lost.add(
          winner == duel.a ? (duel.aKey, duel.bKey) : (duel.bKey, duel.aKey),
        );
      }
      lost.sort((x, y) => ratingOf(y.$2).compareTo(ratingOf(x.$2)));
      if (lost.isNotEmpty) stages.add((stage.label, lost));
    }
    if (stages.isEmpty) return const SizedBox.shrink();
    final colors = context.chessColors;
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Who went out before',
            style: aboutText(context, size: 16, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          for (final (label, lost) in stages.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 190,
                    child: Text(
                      '$label, ${lost.length} players',
                      style: aboutText(context, color: colors.metadata),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final room = math.max(1, (box.maxWidth / 33).floor());
                        final fit =
                            lost.length <= room ? lost.length : room - 2;
                        return Row(
                          children: [
                            for (final (winner, loser) in lost.take(fit))
                              if (about.cards[loser] case final player?)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Opacity(
                                    opacity: .8,
                                    child: _face(player, winner, loser),
                                  ),
                                ),
                            if (lost.length > fit)
                              Text(
                                '+${lost.length - fit}',
                                style: aboutText(
                                  context,
                                  size: 13,
                                  color: colors.metadata,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _face(PlayerCard player, String winner, String loser) => AboutTap(
    label: about.names.full(player),
    onTap: () => onPick(winner, loser),
    onPoint: (over) => onPoint(over ? (winner, loser) : null),
    builder:
        (context, hot) =>
            EventPhoto.face(player, size: 29, crowd: true, gone: !hot),
  );
}
