import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/performance/performance_board.dart';
import 'package:chessever/desktop/performance/performance_look.dart';
import 'package:chessever/desktop/performance/performance_matches.dart';
import 'package:chessever/desktop/performance/performance_table.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/plain_desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One of the player's three ratings, beside the headline.
typedef PerformanceRating =
    ({
      String label,
      String asset,
      int? value,

      /// Games of this event are rated on it.
      bool inUse,

      /// What the event did on this list, when it has games on several: then
      /// no number holds for all of them.
      PerformanceHead? change,
      int? performance,
    });

/// A player's run through one event on a wide screen: the headline, all games
/// with the place, the rating and the score after each, and the board of the
/// game the pointer rests on.
///
/// Phone widths keep the summary and list of `player_score_card_view.dart`.
class PerformanceCardView extends StatefulWidget {
  const PerformanceCardView({
    super.key,
    required this.header,
    required this.story,
    required this.waiting,
    required this.loadingGames,
    required this.playerName,
    required this.face,
    required this.ratings,
    required this.rating,
    required this.ratingFrom,
    required this.performance,
    required this.onOpenProfile,
    required this.onOpen,
    required this.onOpenInBackground,
    required this.onMenu,
    required this.onOpenOpponent,
    required this.mayPlay,
    required this.controller,
    required this.focus,
    this.shownGame,
  });

  /// The row with the player's name, 56 high, on the card's own ground.
  final Widget header;
  final PerformanceStory story;

  /// The event is still being read: the games stand there already, places and
  /// headline follow.
  final bool waiting;
  final bool loadingGames;

  /// "Pranav, V", under the board.
  final String playerName;

  /// The player's photo at a given size.
  final Widget Function(double size) face;
  final List<PerformanceRating> ratings;
  final PerformanceHead? rating;
  final int ratingFrom;
  final PerformanceHead? performance;
  final VoidCallback onOpenProfile;
  final ValueChanged<PerformanceGame> onOpen;
  final ValueChanged<PerformanceGame> onOpenInBackground;
  final void Function(PerformanceGame game, Offset position) onMenu;
  final ValueChanged<PerformanceGame> onOpenOpponent;
  final Future<bool> Function(PerformanceGame game) mayPlay;
  final ScrollController controller;
  final FocusNode focus;

  /// Told which game the reader put on the board, for the share picture.
  final ValueChanged<PerformanceGame>? shownGame;

  /// From this width on there is room for the board.
  static const boardFrom = 1120.0;

  static double boardSize(Size pane) =>
      math
          .max(
            330,
            math.min(640, math.min(pane.width * .31, pane.height - 350)),
          )
          .roundToDouble();

  @override
  State<PerformanceCardView> createState() => _PerformanceCardViewState();
}

class _PerformanceCardViewState extends State<PerformanceCardView> {
  static const _headerHeight = 56.0;
  static const _gap = 36.0;

  /// The game on the board and lit in the table, by its index.
  final _shown = ValueNotifier<int?>(null);
  Timer? _rest;

  /// The reader picked the game; until then it is the event's best one.
  bool _picked = false;
  bool _hasBoard = false;

  List<PerformanceGame> get _order {
    final story = widget.story;
    if (story.isKnockout) {
      return [
        for (final match in story.matches)
          for (final game in match.games)
            if (game.score != null || game.isPlaying) game,
        ...PerformanceMatches.others(story),
      ];
    }
    return [
      for (final line in PerformanceLine.of(story))
        if (line.game != null) line.game!,
    ];
  }

  PerformanceGame? get _shownGame =>
      widget.story.games
          .where((game) => game.index == _shown.value)
          .firstOrNull;

  /// The game the card opens with.
  PerformanceGame? get _first =>
      widget.story.shelf.firstOrNull ??
      widget.story.games
          .where((game) => performanceOpens(game) && game.game.hasStarted)
          .lastOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The arrow keys work at once, unless somebody is typing elsewhere.
      final holder = FocusManager.instance.primaryFocus;
      if (holder == null || holder is FocusScopeNode) {
        widget.focus.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(PerformanceCardView old) {
    super.didUpdateWidget(old);
    if (_shown.value != null && _shownGame == null) _picked = false;
  }

  @override
  void dispose() {
    _rest?.cancel();
    _shown.dispose();
    super.dispose();
  }

  void _show(PerformanceGame game) {
    _picked = true;
    _shown.value = game.index;
    widget.shownGame?.call(game);
  }

  void _point(PerformanceGame? game) {
    _rest?.cancel();
    if (game == null) {
      if (!_hasBoard) _shown.value = null;
      return;
    }
    if (!_hasBoard) {
      _shown.value = game.index;
      return;
    }
    // Crossing the table on the way to the board leaves the board alone.
    _rest = Timer(const Duration(milliseconds: 70), () {
      if (mounted) _show(game);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed || keys.isControlPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final order = _order;
    if (order.isEmpty) return KeyEventResult.ignored;
    final at = order.indexWhere((game) => game.index == _shown.value);
    final sideways = widget.story.isKnockout;
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => at + 1,
      LogicalKeyboardKey.arrowUp => at < 0 ? 0 : at - 1,
      LogicalKeyboardKey.arrowRight when sideways => at + 1,
      LogicalKeyboardKey.arrowLeft when sideways => at < 0 ? 0 : at - 1,
      LogicalKeyboardKey.pageDown => at + 10,
      LogicalKeyboardKey.pageUp => at - 10,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => order.length - 1,
      _ => null,
    };
    if (next != null) {
      _rest?.cancel();
      final game = order[next.clamp(0, order.length - 1)];
      _show(game);
      _scrollTo(game, back: next < at);
      return KeyEventResult.handled;
    }
    // On a button of the card these press the button.
    if (node.hasPrimaryFocus &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space)) {
      if (at >= 0 && performanceOpens(order[at])) widget.onOpen(order[at]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _scrollTo(PerformanceGame game, {required bool back}) {
    void visit(Element element) {
      final target = element.widget;
      if (target is PerformanceGameTarget) {
        if (target.game.index != game.index) return;
        Scrollable.ensureVisible(
          element,
          alignmentPolicy:
              back
                  ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
                  : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        return;
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final story = widget.story;
    final tone = widget.waiting ? PerformanceTone.none : story.tone;
    final actions = PerformanceActions(
      open: widget.onOpen,
      openInBackground: widget.onOpenInBackground,
      menu: widget.onMenu,
      openOpponent: widget.onOpenOpponent,
      point: _point,
    );
    return Material(
      color: colors.background,
      textStyle: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(letterSpacing: 0),
      child: LayoutBuilder(
        builder: (context, box) {
          final pane = box.biggest;
          final gutter = PageGrid.gutterFor(pane.width);
          final small = pane.width < 860;
          final first = _first;
          _hasBoard =
              pane.width >= PerformanceCardView.boardFrom && first != null;
          if (!_picked) {
            _shown.value = _hasBoard ? first!.index : null;
          }
          final board = PerformanceCardView.boardSize(pane);
          final wide = pane.width - 2 * gutter - (_hasBoard ? board + _gap : 0);
          return Stack(
            children: [
              if (tone != PerformanceTone.none)
                AnimatedBuilder(
                  animation: widget.controller,
                  builder:
                      (context, glow) => Positioned(
                        left: 0,
                        right: 0,
                        top:
                            widget.controller.hasClients
                                ? -math.max(
                                  0.0,
                                  widget.controller.positions.last.pixels,
                                )
                                : 0,
                        height: 420,
                        child: glow!,
                      ),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            tone
                                .ink(context)
                                .withValues(alpha: colors.isLight ? .12 : .17),
                            tone.ink(context).withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: _headerHeight, child: widget.header),
                  Container(
                    height: 1,
                    color: Color.lerp(
                      colors.divider,
                      tone == PerformanceTone.none
                          ? colors.divider
                          : tone.ink(context),
                      .16,
                    ),
                  ),
                  Expanded(
                    child: Focus(
                      focusNode: widget.focus,
                      onKeyEvent: _onKey,
                      child: SingleChildScrollView(
                        controller: widget.controller,
                        physics: const DesktopScrollPhysics(),
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Hero(
                              story: story,
                              tone: tone,
                              waiting: widget.waiting,
                              pane: pane.width,
                              small: small,
                              face: widget.face,
                              ratings: widget.ratings,
                              onOpenProfile: widget.onOpenProfile,
                            ),
                            if (story.games.isEmpty)
                              _NoGames(
                                loading: widget.loadingGames,
                                finished: story.finished,
                              )
                            else
                              _body(
                                context,
                                actions: actions,
                                wide: wide,
                                board: _hasBoard ? board : null,
                                // Header, hero and the page's end.
                                room: pane.height - 57 - 128 - 26,
                              ),
                            const SizedBox(height: 26),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _body(
    BuildContext context, {
    required PerformanceActions actions,
    required double wide,
    required double? board,
    required double room,
  }) {
    final story = widget.story;
    final now = DateTime.now();
    final scored = (story.scoreGames ?? 0) > 0;
    final games = (
      value: scored ? story.scoreText : '0',
      label:
          scored && story.isInPoints
              ? 'Points from ${story.scoreGames} games'
              : 'Games',
      color: null,
    );
    final Widget content;
    if (story.isKnockout) {
      content = PerformanceMatches(
        story: story,
        heads: [
          (
            value: story.tabValue(PerformanceTab.stage),
            label: 'Stage',
            color: null,
          ),
          games,
          for (final head in [widget.rating, widget.performance])
            if (head != null && head.value.isNotEmpty) head,
        ],
        width: wide,
        shown: _shown,
        actions: actions,
        now: now,
      );
    } else {
      final lines = PerformanceLine.of(story);
      content = PerformanceTable(
        story: story,
        lines: lines,
        width: wide,
        // All rounds in one view where they fit, never too low to read.
        rowHeight: ((room - PerformanceTable.headHeight) /
                PerformanceTable.rows(story, lines))
            .floorToDouble()
            .clamp(32, 44),
        waiting: widget.waiting && !story.isTeams,
        shown: _shown,
        actions: actions,
        games: games,
        rating: widget.rating,
        ratingFrom: widget.ratingFrom,
        performance: widget.performance,
        now: now,
      );
    }
    if (board == null) return content;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: board + PerformanceBoard.chrome),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Align(alignment: Alignment.topLeft, heightFactor: 1, child: content),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: board,
            child: Flow(
              clipBehavior: Clip.none,
              delegate: _Follow(controller: widget.controller),
              children: [
                ValueListenableBuilder<int?>(
                  valueListenable: _shown,
                  builder: (context, _, _) {
                    final game = _shownGame ?? _first;
                    return game == null
                        ? const SizedBox.shrink()
                        : PerformanceBoard(
                          story: story,
                          game: game,
                          size: board,
                          playerName: widget.playerName,
                          actions: actions,
                          mayPlay: widget.mayPlay,
                        );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps the board in view while a long table scrolls beside it.
class _Follow extends FlowDelegate {
  _Follow({required this.controller}) : super(repaint: controller);

  final ScrollController controller;

  /// The headline above the board has scrolled away after this much.
  static const _above = 128.0 - 14;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth);

  @override
  void paintChildren(FlowPaintingContext context) {
    final height = context.getChildSize(0)?.height ?? 0;
    final most = math.max(0.0, context.size.height - height);
    final scrolled =
        controller.hasClients ? controller.positions.last.pixels : 0.0;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(
        0,
        (scrolled - _above).clamp(0.0, most),
        0,
      ),
    );
  }

  @override
  bool shouldRepaint(_Follow old) => old.controller != controller;
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.story,
    required this.tone,
    required this.waiting,
    required this.pane,
    required this.small,
    required this.face,
    required this.ratings,
    required this.onOpenProfile,
  });

  final PerformanceStory story;
  final PerformanceTone tone;
  final bool waiting;
  final double pane;
  final bool small;
  final Widget Function(double size) face;
  final List<PerformanceRating> ratings;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final size = small ? 76.0 : 92.0;
    // No medal while the title is settled in another stage.
    final place =
        story.finished && story.event?.decidedIn == null ? story.place : null;
    final medal =
        place == null || waiting
            ? null
            : performancePlaceColors(context, place);
    final headline =
        story.headline ??
        PerformanceHeadline(
          [story.fullName],
          [story.rating > 0 ? 'rated ${story.rating}' : 'in this event'],
        );
    final several = ratings.any((rating) => rating.change != null);
    final shown =
        pane < 700
            ? [
              for (final r in ratings)
                if (r.inUse) r,
            ]
            : ratings;
    return Padding(
      padding: EdgeInsets.only(top: small ? 16 : 14, bottom: 14),
      child: SizedBox(
        height: 100,
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Open ${story.fullName} profile',
              child: ClickCursor(
                child: GestureDetector(
                  onTap: onOpenProfile,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: size + 8,
                        height: size + 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: tone == PerformanceTone.none ? 1 : 4,
                            color:
                                tone == PerformanceTone.none
                                    ? colors.divider
                                    : tone.ink(context),
                          ),
                        ),
                        padding: EdgeInsets.all(
                          tone == PerformanceTone.none ? 3 : 0,
                        ),
                        child: ClipOval(child: face(size)),
                      ),
                      if (medal != null)
                        Positioned(
                          right: -4,
                          bottom: -2,
                          child: Container(
                            width: small ? 30 : 34,
                            height: small ? 30 : 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: medal.$1,
                              border: Border.all(
                                width: 3,
                                color: Color.alphaBlend(
                                  tone.ink(context).withValues(alpha: .1),
                                  colors.background,
                                ),
                              ),
                            ),
                            child: Text(
                              '$place',
                              style: TextStyle(
                                fontSize: small ? 14 : 16,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                color: medal.$2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: small ? 16 : 20),
            Expanded(
              child:
                  waiting
                      ? const SizedBox.shrink()
                      : PerformanceHeadlineText(
                        headline: headline,
                        tone: tone.ink(context),
                        size: small ? 26 : 32,
                        smallest: 16,
                      ),
            ),
            if (several && pane < 1000) ...[
              const SizedBox(width: 16),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final rating in shown)
                    if (rating.inUse)
                      SizedBox(
                        height: 24,
                        child: _Rating(
                          rating: rating,
                          withLabel: false,
                          inOneLine: true,
                          onTap: onOpenProfile,
                        ),
                      ),
                ],
              ),
            ] else
              for (final rating in shown) ...[
                SizedBox(width: small ? 16 : 26),
                _Rating(
                  rating: rating,
                  withLabel: !small,
                  onTap: onOpenProfile,
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _Rating extends StatelessWidget {
  const _Rating({
    required this.rating,
    required this.withLabel,
    required this.onTap,
    this.inOneLine = false,
  });

  final PerformanceRating rating;
  final bool withLabel;
  final VoidCallback onTap;

  /// The event's change and performance beside the rating, not under it.
  final bool inOneLine;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final ink = rating.inUse ? colors.foreground : colors.metadata;
    final change = rating.change;
    final run =
        change == null
            ? null
            : Text.rich(
              TextSpan(
                text: change.value,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: change.color ?? colors.foreground,
                ),
                children: [
                  if (rating.performance case final value?)
                    TextSpan(
                      text: '  $value perf.',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: colors.metadata,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 13,
                height: 18 / 13,
                fontFeatures: performanceFigures,
              ),
            );
    final pixels = (20 * MediaQuery.devicePixelRatioOf(context)).round();
    return PlainDesktopTooltip(
      message:
          rating.inUse
              ? '${rating.label} rating, used in this event'
              : '${rating.label} rating',
      child: ClickCursor(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                rating.asset,
                color: colors.tempoAssetTint(rating.asset),
                width: 20,
                height: 20,
                cacheWidth: pixels,
                cacheHeight: pixels,
              ),
              SizedBox(width: withLabel ? 9 : 6),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (withLabel)
                    Text(
                      rating.label,
                      style: TextStyle(
                        fontSize: 12,
                        height: 16 / 12,
                        fontWeight: FontWeight.w500,
                        color: ink,
                      ),
                    ),
                  Text(
                    rating.value?.toString() ?? '–',
                    style: TextStyle(
                      fontSize: withLabel ? 18 : 15,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: ink,
                      fontFeatures: performanceFigures,
                    ),
                  ),
                  if (!inOneLine && run != null) run,
                ],
              ),
              if (inOneLine && run != null) ...[const SizedBox(width: 9), run],
            ],
          ),
        ),
      ),
    );
  }
}

class _NoGames extends StatelessWidget {
  const _NoGames({required this.loading, required this.finished});

  final bool loading;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return SizedBox(
      height: 220,
      child: Center(
        child:
            loading
                ? SizedBox.square(
                  dimension: 18,
                  child: DesktopSpinner(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(colors.accent),
                  ),
                )
                : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      finished
                          ? 'No games of this player here'
                          : 'No games in this tournament yet',
                      style: TextStyle(
                        color: colors.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!finished) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Games will appear here as the rounds are played.',
                        style: TextStyle(color: colors.metadata, fontSize: 13),
                      ),
                    ],
                  ],
                ),
      ),
    );
  }
}
