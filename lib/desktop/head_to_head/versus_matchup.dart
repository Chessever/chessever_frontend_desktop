import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/head_to_head/shirt_color.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/head_to_head/versus_split.dart';
import 'package:chessever/desktop/head_to_head/versus_words.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

final _monthYear = DateFormat('MMM yyyy');

/// From this width the score stands between the photos instead of under them.
const double _kBetweenFrom = 760;

/// The card with the score between the photos: as tall as the usual score, so
/// that it does not grow when the score arrives.
const double _kWideHeight = 380;

/// The ink on the accent.
const _kOnAccent = Color(0xFF06181E);

/// The matchup, as on the phone (its versus_matchup.dart): a headline that
/// says who is ahead, and one card with both players on the colour of their
/// shirts, each on their own side of the score bar, and the split by format
/// and colour, whose lines are the filter that people use most.
class VersusMatchup extends ConsumerStatefulWidget {
  const VersusMatchup({
    super.key,
    required this.a,
    required this.b,
    required this.result,
    required this.score,
    required this.games,
    required this.narrowing,
    required this.onFilter,
    required this.onClearNarrowing,
    required this.loading,
    required this.locked,
    required this.touch,
    required this.onUnlock,
    required this.onPick,
    required this.onSwap,
  });

  final VersusSide? a;
  final VersusSide? b;

  /// The whole matchup, before any filter.
  final VersusResult? result;

  /// [result]'s score as [narrowing] leaves it, and the games behind it.
  final VersusScore? score;
  final List<GamesTourModel> games;

  /// What narrows [score], and what changes the choices the card offers: the
  /// time control, the colour, online games and Chess960.
  final VersusNarrowing narrowing;
  final ValueChanged<GameFilter> onFilter;
  final VoidCallback onClearNarrowing;
  final bool loading;

  /// A full pair without Premium: the sides can still be changed, the score is
  /// neither said nor shown.
  final bool locked;
  final bool touch;
  final VoidCallback onUnlock;
  final ValueChanged<int> onPick;
  final VoidCallback? onSwap;

  @override
  ConsumerState<VersusMatchup> createState() => _VersusMatchupState();
}

class _VersusMatchupState extends ConsumerState<VersusMatchup> {
  /// Two who never met have nothing to narrow, whatever is still on from the
  /// matchup before.
  VersusNarrowing get _narrowing => switch (widget.result) {
    final result? when result.score.total.games == 0 && result.games.isEmpty =>
      VersusNarrowing(filter: GameFilter()),
    _ => widget.narrowing,
  };

  GameFilter get _filter => _narrowing.filter;

  /// Whether more narrows the score than the choices the card itself offers:
  /// a search, or something else in the filter dialog.
  bool get _narrowed =>
      !VersusNarrowing(
        filter: _filter.copyWith(
          timeControl: GameTimeControlFilter.all,
          color: GameColorFilter.all,
          online: GameOnlineFilter.all,
        ),
        query: _narrowing.query,
      ).isNone;

  /// The games counted for every choice on the card, by what else narrows
  /// them. One walk through the games fills an entry; a click on a choice or
  /// a photo that arrives adds none.
  final _facets = <GameFilter, VersusFacets>{};
  String _facetsQuery = '';

  /// Their past as the lines around the bar tell it, for the games it is of.
  (List<GamesTourModel>, VersusHistory)? _told;

  @override
  void didUpdateWidget(VersusMatchup old) {
    super.didUpdateWidget(old);
    if (!identical(old.result, widget.result) ||
        old.a != widget.a ||
        old.b != widget.b) {
      _facets.clear();
      _told = null;
    }
  }

  /// Their score with [filter] in place of the one that is on.
  VersusScore _scoreWith(GameFilter filter) {
    final (a, b, result) = (widget.a, widget.b, widget.result);
    if (a == null || b == null || result == null) return VersusScore.empty;
    final query = _narrowing.query;
    if (query != _facetsQuery || _facets.length > 8) {
      _facets.clear();
      _facetsQuery = query;
    }
    final rest = filter.copyWith(
      timeControl: GameTimeControlFilter.all,
      color: GameColorFilter.all,
      online: GameOnlineFilter.all,
      addChess960: false,
    );
    final facets =
        _facets[rest] ??= result.facets(
          VersusPair(a, b),
          VersusNarrowing(filter: rest, query: query),
        );
    return facets.scoreOf(VersusNarrowing(filter: filter, query: query));
  }

  VersusHistory _history(VersusPair pair, VersusScore score) {
    final games = widget.games;
    if (_told case (final of, final told) when identical(of, games)) {
      return told;
    }
    final told = VersusHistory.of(pair, games, score.counted);
    _told = (games, told);
    return told;
  }

  /// "classical", or null for every time control.
  String? get _format =>
      _filter.timeControl == GameTimeControlFilter.all
          ? null
          : _filter.timeControl.displayText.toLowerCase();

  /// Online (true), over the board (false), or null for both.
  bool? get _online => switch (_filter.online) {
    GameOnlineFilter.all => null,
    GameOnlineFilter.online => true,
    GameOnlineFilter.otb => false,
  };

  /// The left side with White (true), with Black (false), or null for both.
  bool? get _aWhite => switch (_filter.color) {
    GameColorFilter.all => null,
    GameColorFilter.white => true,
    GameColorFilter.black => false,
  };

  /// The finished Chess960 games [VersusMatchup.score] leaves out.
  int get _leftOut =>
      _narrowing.chess960 || _narrowed || _format != null
          ? 0
          : _scoreWith(_filter.copyWith(addChess960: true)).chess960.games;

  /// The two have met, and only in Chess960.
  bool get _onlyChess960 =>
      widget.score?.total.games == 0 &&
      _leftOut > 0 &&
      _scoreWith(_filter.copyWith(color: GameColorFilter.all)).total.games == 0;

  /// What stands behind each player: the colour of their shirt.
  (Color, Color) _grounds() {
    Color ground(VersusSide? side) {
      if (side == null) return context.chessColors.hover;
      final url = ref.watch(playerPhotoProvider(side.fideId)).valueOrNull;
      final shirt =
          url == null || url.isEmpty
              ? null
              : cachedShirtColor(url) ??
                  ref.watch(shirtColorProvider(url)).valueOrNull;
      return shirt ?? groundFor(side.id);
    }

    final left = ground(widget.a);
    final right = ground(widget.b);
    return widget.a == null || widget.b == null
        ? (left, right)
        : apart(left, right);
  }

  @override
  Widget build(BuildContext context) {
    final (a, b) = (widget.a, widget.b);
    final total = widget.locked || widget.loading ? null : widget.score?.total;
    final grounds = _grounds();
    final names = a == null || b == null ? null : versusNames(a, b);
    final narrowed = _narrowed;
    final headline =
        names == null
            ? a == null && b == null
                ? 'Choose two players'
                : 'Choose one more player'
            : total != null && _onlyChess960
            ? versusOnlyChess960(online: _online)
            : versusHeadline(
              names.$1,
              names.$2,
              // Nothing where a game may be missing.
              total?.games == 0 && (narrowed || widget.games.isNotEmpty)
                  ? null
                  : total,
              format: _format,
              online: _online,
              aWhite: _aWhite,
              some: narrowed,
            );
    final colors = context.chessColors;

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _kBetweenFrom;
        final under =
            names == null ? [if (wide) _hint()] : _score(a!, b!, names, wide);
        final photo = math.min(400.0, box.maxWidth * .25);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 0, 6),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: _Snug(
                          headline,
                          key: const ValueKey('versus_headline'),
                          least: .4,
                          style: TextStyle(
                            fontSize: wide ? 26 : 22,
                            fontWeight: FontWeight.w700,
                            // Spacing does not shrink with the text.
                            letterSpacing: 0,
                            color: colors.foreground,
                          ),
                        ),
                      ),
                    ),
                    if (narrowed && !widget.locked && names != null)
                      _Action(
                        key: const ValueKey('versus_clear_narrowing'),
                        label: 'Clear',
                        said: 'Clear search and filters',
                        touch: widget.touch,
                        onTap: widget.onClearNarrowing,
                      ),
                    if (widget.onSwap case final swap?)
                      DesktopTooltip(
                        message: 'Swap sides',
                        child: DesktopKeyboardAction(
                          key: const ValueKey('versus_swap'),
                          label: 'Swap sides',
                          focusRingRadius: 8,
                          onPress: swap,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: SizedBox.square(
                              dimension: 40,
                              child: Icon(
                                Icons.swap_horiz_rounded,
                                size: 20,
                                color: colors.secondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              key: const ValueKey('versus_score_card'),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.panel,
                borderRadius: BorderRadius.circular(16),
              ),
              child:
                  wide
                      // Each player next to their own number. The photos are
                      // as tall as what stands between them.
                      ? Stack(
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: photo),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: _kWideHeight,
                                minWidth: double.infinity,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: under,
                                ),
                              ),
                            ),
                          ),
                          for (final slot in [0, 1])
                            Positioned(
                              left: slot == 0 ? 0 : null,
                              right: slot == 0 ? null : 0,
                              top: 0,
                              bottom: 0,
                              width: photo,
                              child: LayoutBuilder(
                                builder:
                                    (context, box) => _half(
                                      slot,
                                      grounds,
                                      names,
                                      box.maxHeight,
                                    ),
                              ),
                            ),
                        ],
                      )
                      : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _sides(
                            grounds,
                            names,
                            math.min(
                              box.maxWidth / 2 * 1.18,
                              math.max(
                                212,
                                MediaQuery.sizeOf(context).height * .32,
                              ),
                            ),
                          ),
                          ...under,
                        ],
                      ),
            ),
          ],
        );
      },
    );
  }

  Widget _hint() => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      children: [
        const _Seam(),
        const SizedBox(height: 16),
        Text(
          'See who is ahead, by time control and color, with every game they '
          'played.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: context.chessColors.secondary,
          ),
        ),
      ],
    ),
  );

  Widget _half(
    int slot,
    (Color, Color) grounds,
    (String, String)? names,
    double height,
  ) {
    final side = slot == 0 ? widget.a : widget.b;
    return _Half(
      key: ValueKey(slot == 0 ? 'versus_slot_a' : 'versus_slot_b'),
      side: side,
      name:
          side == null
              ? ''
              : names == null
              ? versusName(side)
              : slot == 0
              ? names.$1
              : names.$2,
      ground: slot == 0 ? grounds.$1 : grounds.$2,
      height: height,
      left: slot == 0,
      onTap: () => widget.onPick(slot),
    );
  }

  Widget _sides(
    (Color, Color) grounds,
    (String, String)? names,
    double height,
  ) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _half(0, grounds, names, height)),
              SizedBox(
                width: 2,
                child: ColoredBox(color: context.chessColors.panel),
              ),
              Expanded(child: _half(1, grounds, names, height)),
            ],
          ),
          if (names == null) const Center(child: IgnorePointer(child: _Seam())),
        ],
      ),
    );
  }

  List<Widget> _score(
    VersusSide a,
    VersusSide b,
    (String, String) names,
    bool wide,
  ) {
    if (widget.locked) {
      return [
        // Always the same made-up score under the glass: neither the figures
        // nor the length of the bar can give the real one away.
        ExcludeSemantics(
          child: IgnorePointer(
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 9,
                  sigmaY: 9,
                  tileMode: TileMode.clamp,
                ),
                child: _Bar(
                  tally: const VersusTally(aWins: 20, draws: 20, bWins: 20),
                  top: 'They have played many times',
                  foot: '',
                  wide: wide,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            children: [
              Text(
                'Premium shows who is ahead between any two players, with '
                'every game behind it.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: context.chessColors.secondary,
                ),
              ),
              const SizedBox(height: 14),
              DesktopKeyboardAction(
                label: 'Unlock Head to Head',
                onPress: widget.onUnlock,
                child: DesktopToolbarPillButton(
                  key: const ValueKey('versus_unlock'),
                  label: 'Unlock Head to Head',
                  icon: Icons.lock_open_rounded,
                  tone: DesktopToolbarPillTone.primary,
                  onPress: widget.onUnlock,
                ),
              ),
            ],
          ),
        ),
      ];
    }
    if (widget.loading) {
      return [
        _Bar.waiting(wide: wide),
        // The place of the usual five lines and the choices under them, so
        // the games below hold still.
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: VersusSplitPlaceholder(touch: widget.touch),
        ),
        SizedBox(height: _Action.heightOf(widget.touch)),
      ];
    }
    final result = widget.result;
    final score = widget.score;
    if (result == null || score == null) return const [];

    final total = score.total;
    final narrowed = _narrowed;
    final groups = _groups(names.$1);
    final choices = _choices();
    final under = [
      if (groups.any((rows) => rows.any((row) => row.tally.games > 0)))
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: VersusSplit(groups: groups, touch: widget.touch),
        ),
      if (choices != null)
        choices
      else if (_anyChoice)
        // Nothing to add or leave out of what is chosen; its place stays.
        SizedBox(height: _Action.heightOf(widget.touch)),
    ];
    final every =
        (_narrowing.chess960
                ? result.score.total
                : result.score.total.without(result.score.chess960))
            .games;
    if (total.games == 0) {
      // They have met, and what is chosen leaves none of it: the bar keeps
      // its height, so the lines under the pointer stay where they are.
      if (every > 0 &&
          !_narrowing.isNone &&
          (narrowed || widget.games.isEmpty)) {
        return [
          _Bar(
            tally: const VersusTally(),
            top: '0 of their $every games',
            foot: '',
            wide: wide,
            names: wide ? names : null,
          ),
          if (under.isEmpty) const SizedBox(height: 6) else ...under,
        ];
      }
      if (narrowed) return const [];
      // What is chosen has left nothing: only the way back.
      if (_onlyChess960 || widget.games.isEmpty && under.isNotEmpty) {
        return [const SizedBox(height: 4), ...under];
      }
      if (!_narrowing.isNone && widget.games.isEmpty) return const [];
    }

    final expected = versusExpected(a.rating ?? 0, b.rating ?? 0);
    if (total.games == 0 && expected == null && widget.games.isEmpty) {
      return [
        SizedBox(
          height: 72,
          child: Center(
            child: Text(
              'No games on ChessEver yet',
              style: TextStyle(
                fontSize: 14,
                color: context.chessColors.secondary,
              ),
            ),
          ),
        ),
      ];
    }
    final history = _history(VersusPair(a, b), score);
    final last = history.last;
    final waiting = widget.games.isNotEmpty;
    return [
      _Bar(
        tally: total,
        expected: total.games == 0 ? expected : null,
        top:
            narrowed
                ? '${total.games} of their $every games'
                : total.games > 0
                ? versusMetText(
                  history,
                  total.games,
                  format: _format,
                  online: _online,
                  // Between the names there is room for few words.
                  some: wide || _aWhite != null,
                )
                : waiting
                ? 'Their first '
                    '${versusGamesOf(1, format: _format, online: _online)} '
                    'is not over yet'
                : 'What the ratings expect:',
        foot:
            total.games == 0
                ? expected == null
                    ? ''
                    : '${a.rating} against ${b.rating}'
                : last == null
                ? ''
                : 'Last time '
                    '${last.points == .5 ? 'a draw' : '${last.points == 1 ? names.$1 : names.$2} won'}, '
                    '${_monthYear.format(last.day)}',
        wide: wide,
        names: wide ? names : null,
      ),
      if (under.isEmpty) const SizedBox(height: 6) else ...under,
    ];
  }

  static const _pools = {
    'standard': GameTimeControlFilter.classical,
    'rapid': GameTimeControlFilter.rapid,
    'blitz': GameTimeControlFilter.blitz,
  };

  /// The lines under the bar: by time control, and by the colour [a] had.
  /// Each group reads as if nothing of its own were chosen, so the others
  /// stay to be clicked. A kind they never played has no line; one that the
  /// rest of the choices has emptied stays, out of reach, and nothing moves.
  List<List<VersusSplitRow>> _groups(String a) {
    const anyTime = GameTimeControlFilter.all;
    const anyColor = GameColorFilter.all;
    final all = _scoreWith(
      _filter.copyWith(
        timeControl: anyTime,
        color: anyColor,
        online: GameOnlineFilter.all,
      ),
    );
    final byTime = _scoreWith(_filter.copyWith(timeControl: anyTime)).byPool;
    final byColor = _scoreWith(_filter.copyWith(color: anyColor));
    final chess960 = byTime['freestyle'];
    final played = [
      (GameColorFilter.white, all.aAsWhite, byColor.aAsWhite),
      (GameColorFilter.black, all.aAsBlack, byColor.aAsBlack),
    ];
    // All their games being of one kind leaves nothing to choose.
    final bothColors = played.every((color) => color.$2.games > 0);

    VersusSplitRow timeRow(String pool, GameTimeControlFilter time) {
      final on = time == _filter.timeControl;
      final tally = byTime[pool];
      return VersusSplitRow(
        id: time.name,
        label: time.displayText,
        tally: tally ?? const VersusTally(),
        every: all.byPool[pool],
        time: time,
        on: on,
        onTap:
            on || all.byPool.length > 1 && tally != null
                ? () => widget.onFilter(
                  _filter.copyWith(timeControl: on ? anyTime : time),
                )
                : null,
      );
    }

    VersusSplitRow colorRow(
      GameColorFilter color,
      VersusTally every,
      VersusTally tally,
    ) {
      final on = color == _filter.color;
      return VersusSplitRow(
        id: color.name,
        label: '$a as ${color.displayText}',
        tally: tally,
        every: every,
        white: color == GameColorFilter.white,
        on: on,
        onTap:
            on || bothColors && tally.games > 0
                ? () => widget.onFilter(
                  _filter.copyWith(color: on ? anyColor : color),
                )
                : null,
      );
    }

    return [
      [
        for (final MapEntry(key: pool, value: time) in _pools.entries)
          if (time == _filter.timeControl || all.byPool.containsKey(pool))
            timeRow(pool, time),
        if (chess960 != null)
          VersusSplitRow(
            id: 'chess960',
            label: 'Chess960',
            tally: chess960,
            every: all.byPool['freestyle'],
          ),
      ],
      [
        for (final (color, any, tally) in played)
          if (color == _filter.color || any.games > 0)
            colorRow(color, any, tally),
      ],
    ];
  }

  /// Whether all their games, with nothing chosen, offer a choice under the
  /// table: some online and some not, or some Chess960.
  bool get _anyChoice {
    final every = GameFilter(addChess960: true);
    final all = _scoreWith(every);
    final online = _scoreWith(every.copyWith(online: GameOnlineFilter.online));
    return all.chess960.games > 0 ||
        online.total.games > 0 && online.total.games < all.total.games;
  }

  /// What the score holds: leaves out their online games or their Chess960
  /// games, or adds them again. Null when there is nothing to choose.
  Widget? _choices() {
    final add = widget.score?.total.games == 0 ? 'Show' : 'Add';
    int games(GameOnlineFilter online) =>
        _scoreWith(_filter.copyWith(online: online)).total.games;
    final online = games(GameOnlineFilter.online);
    final board = games(GameOnlineFilter.otb);
    // None in classical, say; still the way back to them.
    bool playedOnline() =>
        _scoreWith(
          GameFilter(online: GameOnlineFilter.online, addChess960: true),
        ).total.games >
        0;
    final (String, GameOnlineFilter)? place = switch (_filter.online) {
      GameOnlineFilter.all when online > 0 && board > 0 => (
        'Leave out online',
        GameOnlineFilter.otb,
      ),
      GameOnlineFilter.otb when online > 0 => (
        '$add $online ${versusGamesOf(online, online: true)}',
        GameOnlineFilter.all,
      ),
      GameOnlineFilter.otb when playedOnline() => (
        'Add online games',
        GameOnlineFilter.all,
      ),
      GameOnlineFilter.online when board > 0 => (
        '$add $board ${versusGamesOf(board, online: false)}',
        GameOnlineFilter.all,
      ),
      _ => null,
    };
    final leftOut = _leftOut;
    final choices = [
      if (place != null)
        _Action(
          key: const ValueKey('versus_online'),
          label: place.$1,
          touch: widget.touch,
          onTap: () => widget.onFilter(_filter.copyWith(online: place.$2)),
        ),
      if (leftOut > 0 ||
          _filter.addChess960 &&
              _scoreWith(
                    _filter.copyWith(timeControl: GameTimeControlFilter.all),
                  ).chess960.games >
                  0)
        _Action(
          key: const ValueKey('versus_chess960'),
          label:
              leftOut == 0
                  ? 'Leave out Chess960'
                  : '$add $leftOut Chess960 '
                      '${leftOut == 1 ? 'game' : 'games'}',
          touch: widget.touch,
          onTap:
              () => widget.onFilter(
                _filter.copyWith(addChess960: !_filter.addChess960),
              ),
        ),
    ];
    return choices.isEmpty
        ? null
        : Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: choices,
          ),
        );
  }
}

/// The score as one bar: the games each side won, with the draws between
/// them. The side that is ahead has the accent, here and in the lines under
/// it, whatever the players wear; two who are level have it neither.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.tally,
    required this.top,
    required this.foot,
    required this.wide,
    this.names,
    this.expected,
  }) : waiting = false;

  /// The bar's place while the score is on its way.
  const _Bar.waiting({required this.wide})
    : waiting = true,
      tally = const VersusTally(),
      top = '',
      foot = '',
      names = null,
      expected = null;

  final bool waiting;
  final VersusTally tally;
  final double? expected;
  final String top;
  final String foot;

  /// Between the photos, where the words stand in the middle.
  final bool wide;

  /// Who each number belongs to, where the photos do not end right above it.
  final (String, String)? names;

  static const _word = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final odds = expected;
    final none = tally.games == 0 && odds == null;
    final percent = ((odds ?? 0) * 100).round();
    final align = wide ? TextAlign.center : TextAlign.left;
    return Semantics(
      container: true,
      label:
          waiting
              ? 'Loading their score'
              : none
              ? top
              : odds == null
              ? '$top. ${tally.aWins} wins, ${tally.draws} draws, '
                  '${tally.bWins} losses. $foot'
              : '$top $percent%, ${100 - percent}%',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 7),
            child: _over(context),
          ),
          SizedBox(
            height: 46,
            child:
                waiting
                    ? Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: DesktopSpinner(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(colors.secondary),
                        ),
                      ),
                    )
                    : none
                    ? ColoredBox(color: colors.hover.withValues(alpha: .5))
                    : _parts(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
            child: Text(
              foot,
              style: TextStyle(fontSize: 13, color: colors.secondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
            ),
          ),
        ],
      ),
    );
  }

  /// The line over the bar: what it counts, between the two names where they
  /// stand there.
  Widget _over(BuildContext context) {
    final ink = context.chessColors.foreground;
    final about = TextStyle(
      fontSize: 14,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: ink,
    );
    final names = this.names;
    if (names == null) {
      return Text(
        top,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: wide ? TextAlign.center : TextAlign.left,
        style: about,
      );
    }
    Widget name(String name, Alignment align) => Expanded(
      child: Align(
        alignment: align,
        child: _Snug(
          name,
          least: .5,
          style: about.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
    );
    return LayoutBuilder(
      builder:
          (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 10,
            children: [
              name(names.$1, Alignment.bottomLeft),
              ConstrainedBox(
                // Long names come first where there is little room.
                constraints: BoxConstraints(
                  maxWidth: box.maxWidth * (box.maxWidth < 460 ? .34 : .5),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 1),
                  child: _Snug(top, least: .7, style: about),
                ),
              ),
              name(names.$2, Alignment.bottomRight),
            ],
          ),
    );
  }

  Widget _parts(BuildContext context) {
    final colors = context.chessColors;
    final odds = expected;
    final percent = ((odds ?? 0) * 100).round();
    final (a, b) =
        odds == null ? (tally.aWins, tally.bWins) : (percent, 100 - percent);
    final ahead = a.compareTo(b);
    final behind =
        colors.isLight ? const Color(0xFFD3D3DA) : const Color(0xFF45464D);

    TextSpan side(int count, bool leads) => TextSpan(
      text: odds == null ? '$count' : '$count%',
      style: TextStyle(
        fontSize: 25,
        height: 1.1,
        fontWeight: FontWeight.w700,
        color: leads ? _kOnAccent : colors.foreground,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      children: [
        if (odds == null)
          TextSpan(
            text: count == 1 ? ' win' : ' wins',
            style: _word.copyWith(color: leads ? _kOnAccent : colors.secondary),
          ),
      ],
    );
    final left = side(a, ahead > 0);
    final right = side(b, ahead < 0);
    final draws =
        odds != null || tally.draws == 0
            ? null
            : TextSpan(
              text: '${tally.draws} ${tally.draws == 1 ? 'draw' : 'draws'}',
              style: _word.copyWith(color: colors.foreground),
            );

    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    double room(TextSpan words) {
      final painter = TextPainter(
        text: TextSpan(style: base, children: [words]),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble() + 2;
    }

    Widget part(TextSpan words, Color ground, Alignment align, double edge) =>
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          color: ground,
          padding: EdgeInsets.symmetric(horizontal: edge),
          alignment: align,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(words, maxLines: 1),
          ),
        );

    const gap = 2.0;
    final least = [
      room(left) + 28,
      draws == null ? gap : room(draws) + 12 + 2 * gap,
      room(right) + 28,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final shares = _shares(
          [a, odds == null ? tally.draws : 0, b],
          least,
          box.maxWidth,
        );
        return RepaintBoundary(
          child: TweenAnimationBuilder<Offset>(
            tween: Tween(end: Offset(shares.first, shares.last)),
            duration:
                MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 600),
            curve: const Cubic(.3, .7, .2, 1),
            builder:
                (context, at, _) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: box.maxWidth * at.dx,
                      child: part(
                        left,
                        ahead > 0 ? kPrimaryColor : behind,
                        Alignment.centerLeft,
                        14,
                      ),
                    ),
                    Expanded(
                      child:
                          draws == null
                              ? const SizedBox.shrink()
                              : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: gap,
                                ),
                                child: part(
                                  draws,
                                  colors.hover,
                                  Alignment.center,
                                  6,
                                ),
                              ),
                    ),
                    SizedBox(
                      width: box.maxWidth * at.dy,
                      child: part(
                        right,
                        ahead < 0 ? kPrimaryColor : behind,
                        Alignment.centerRight,
                        14,
                      ),
                    ),
                  ],
                ),
          ),
        );
      },
    );
  }

  /// Each part's share of [width] by its games, and never less than the
  /// [least] its words need.
  static List<double> _shares(
    List<int> games,
    List<double> least,
    double width,
  ) {
    final needed = least.reduce((a, b) => a + b);
    if (needed >= width) return [for (final part in least) part / needed];
    final all = math.max(1, games.reduce((a, b) => a + b));
    final parts = [
      for (final (i, count) in games.indexed)
        math.max(least[i], width * count / all),
    ];
    final sum = parts.reduce((a, b) => a + b);
    final take = (sum - width) / (sum - needed);
    return [
      for (final (i, part) in parts.indexed)
        (part - (part - least[i]) * take) / width,
    ];
  }
}

/// "vs" on the seam, until both sides are picked.
class _Seam extends StatelessWidget {
  const _Seam();

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.chessColors.background,
      shape: BoxShape.circle,
    ),
    child: Text(
      'vs',
      style: TextStyle(fontSize: 14, color: context.chessColors.secondary),
    ),
  );
}

/// One player as half of the photos: on the colour of their shirt, with who
/// it is, the heart that follows them, and an arrow that says a click changes
/// them. Empty, it waits with a plus.
class _Half extends ConsumerStatefulWidget {
  const _Half({
    super.key,
    required this.side,
    required this.name,
    required this.ground,
    required this.height,
    required this.left,
    required this.onTap,
  });

  final VersusSide? side;
  final String name;
  final Color ground;
  final double height;
  final bool left;
  final VoidCallback onTap;

  @override
  ConsumerState<_Half> createState() => _HalfState();
}

class _HalfState extends ConsumerState<_Half> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final side = widget.side;
    final label = side == null ? 'Add player' : 'Change ${side.label}';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DesktopKeyboardAction(
            label: label,
            focusRingRadius: 4,
            onPress: widget.onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  color: widget.ground,
                ),
                if (side == null)
                  _empty(context)
                else ...[
                  _Photo(side: side, height: widget.height),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 10,
                    child: _plate(side),
                  ),
                ],
                IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 140),
                    opacity: _hovered ? 1 : 0,
                    child: ColoredBox(
                      color:
                          side == null
                              ? context.chessColors.foreground.withValues(
                                alpha: .05,
                              )
                              : const Color(0x14FFFFFF),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (side != null)
            Positioned(
              top: 0,
              left: widget.left ? 0 : null,
              right: widget.left ? null : 0,
              child: _PlayerHeart(side: side),
            ),
        ],
      ),
    );
  }

  /// Who it is, with the arrow on the inner side of the name, so both names
  /// keep their outer edge.
  Widget _plate(VersusSide side) {
    final name = Flexible(
      child: _Snug(
        widget.name,
        least: .5,
        style: const TextStyle(
          fontSize: 18,
          height: 22 / 18,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          color: Colors.white,
        ),
      ),
    );
    const arrow = Icon(
      Icons.expand_more_rounded,
      size: 18,
      color: Color(0xB3FFFFFF),
    );
    final about = [
      if (side.title?.trim() case final title? when title.isNotEmpty) title,
      if ((side.rating ?? 0) > 0) '${side.rating}',
    ].join(' ');
    final federation = side.federation?.trim() ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          widget.left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: widget.left ? [name, arrow] : [arrow, name],
        ),
        const SizedBox(height: 1),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (federation.isNotEmpty) ...[
              FederationFlag(
                federation: federation,
                width: 16,
                height: 12,
                borderRadius: BorderRadius.circular(1.5),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              about,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 13,
                height: 18 / 13,
                fontWeight: FontWeight.w500,
                color: Color(0xBFFFFFFF),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _empty(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ClipRect(
        child: OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          alignment: const Alignment(0, .1),
          child: Icon(
            Icons.person_rounded,
            size: 230,
            color: context.chessColors.foreground.withValues(alpha: .06),
          ),
        ),
      ),
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const CircleAvatar(
            radius: 22,
            backgroundColor: kPrimaryColor,
            child: Icon(Icons.add_rounded, size: 28, color: _kOnAccent),
          ),
          const SizedBox(height: 10),
          Text(
            'Add player',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.chessColors.foreground,
            ),
          ),
          const SizedBox(height: 18),
        ],
      ),
    ],
  );
}

/// The whole portrait on its ground, running out into it under the shoulders;
/// the initials while there is none.
class _Photo extends ConsumerWidget {
  const _Photo({required this.side, required this.height});

  final VersusSide side;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(playerPhotoProvider(side.fideId)).valueOrNull;
    final names = side.name.split(',').map((part) => part.trim());
    final initials = Center(
      child: Text(
        names
            .toList()
            .reversed
            .where((name) => name.isNotEmpty)
            .take(2)
            .map((name) => name[0].toUpperCase())
            .join(),
        style: const TextStyle(
          fontSize: 60,
          fontWeight: FontWeight.w700,
          color: Color(0x59FFFFFF),
        ),
      ),
    );
    if (url == null || url.isEmpty) return initials;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        // In a tall half the photo comes a quarter closer, so that it does
        // not end far above the name.
        final tall = math.min(height, width * 1.25 * 1.25);
        return Align(
          alignment: Alignment.topCenter,
          child: CachedNetworkImage(
            // The whole portrait instead of the square the avatars cut out of
            // its middle: hair and shoulders included.
            imageUrl: url.replaceFirst(
              'width=300&height=300&resize=cover',
              'width=480&height=600&resize=contain',
            ),
            imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
            memCacheWidth: 480,
            fadeInDuration: const Duration(milliseconds: 200),
            placeholder: (_, _) => const SizedBox.shrink(),
            errorWidget: (_, _, _) => SizedBox(height: height, child: initials),
            imageBuilder:
                (context, provider) => ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback:
                      (rect) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.white, Colors.white, Color(0x00FFFFFF)],
                        stops: [0, .6, .98],
                      ).createShader(rect),
                  // Clear of the edge: the shade ends between two pixels and
                  // would leave a thin line of photo there.
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Image(
                      image: provider,
                      width: width,
                      height: tall,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, -.85),
                      filterQuality: FilterQuality.medium,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
          ),
        );
      },
    );
  }
}

/// Follows the player by the site's one rule: a visitor signs in, a free
/// account stops at its limit, Premium just adds.
class _PlayerHeart extends ConsumerWidget {
  const _PlayerHeart({required this.side});

  final VersusSide side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(
      favoritePlayersProviderNew.select(
        (favorites) =>
            favorites.valueOrNull?.any(
              (entry) => favoritePlayerMatchesIdentity(
                entry,
                fideId: side.id,
                playerName: side.name,
              ),
            ) ??
            false,
      ),
    );
    return DesktopKeyboardAction(
      label:
          on
              ? 'Remove ${side.label} from favorites'
              : 'Add ${side.label} to favorites',
      selected: on,
      focusRingRadius: 22,
      onPress:
          () => unawaited(
            setDesktopPlayerFavorite(
              context,
              ref,
              favorite: !on,
              playerName: side.name,
              fideId: side.id,
              countryCode: side.federation,
              rating: side.rating,
              title: side.title,
            ),
          ),
      child: SizedBox.square(
        dimension: 44,
        child: Icon(
          on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          size: 22,
          color: on ? const Color(0xFFFF3B3B) : Colors.white,
          // A light photo behind a white outline needs its shade.
          shadows: const [Shadow(color: Color(0x99000000), blurRadius: 10)],
        ),
      ),
    );
  }
}

/// A quiet text action in the accent ink.
class _Action extends StatefulWidget {
  const _Action({
    super.key,
    required this.label,
    required this.touch,
    required this.onTap,
    this.said,
  });

  static double heightOf(bool touch) => touch ? 44 : 34;

  final String label;
  final String? said;
  final bool touch;
  final VoidCallback onTap;

  @override
  State<_Action> createState() => _ActionState();
}

class _ActionState extends State<_Action> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: DesktopKeyboardAction(
      label: widget.said ?? widget.label,
      focusRingRadius: 8,
      onPress: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: _Action.heightOf(widget.touch),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: context.chessColors.hover.withValues(alpha: _hovered ? 1 : 0),
          borderRadius: BorderRadius.circular(8),
        ),
        // As wide as its words, so that two stand side by side.
        child: Center(
          widthFactor: 1,
          child: Text(
            widget.label,
            style: TextStyle(
              color: context.chessColors.accent,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    ),
  );
}

/// One line that gets smaller before it is cut: down to [least] of its size.
class _Snug extends StatelessWidget {
  const _Snug(this.text, {super.key, required this.style, required this.least});

  final String text;
  final TextStyle style;
  final double least;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      final fits =
          width == 0 || !box.maxWidth.isFinite
              ? 1.0
              : (box.maxWidth / width).clamp(least, 1.0);
      return Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style:
            fits == 1
                ? style
                // A hair under the measured size: rounding must not cut it.
                : style.copyWith(fontSize: style.fontSize! * fits * .99),
      );
    },
  );
}
