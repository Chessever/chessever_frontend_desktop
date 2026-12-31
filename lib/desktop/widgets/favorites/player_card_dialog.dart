import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/favorites/people_wall.dart';
import 'package:chessever/desktop/widgets/favorites/story_parts.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every position of a game, the start first.
typedef _Line = List<({String fen, Move? move})>;

/// The moves are asked for once a reader goes back from the last position.
final _lineProvider = FutureProvider.autoDispose.family<_Line, String>((
  ref,
  gameId,
) async {
  final pgn = await ref.read(gameRepositoryProvider).getGamePgn(gameId);
  final game = PgnGame.parsePgn(pgn ?? '');
  var position = PgnGame.startingPosition(game.headers);
  final line = <({String fen, Move? move})>[(fen: position.fen, move: null)];
  for (final node in game.moves.mainline()) {
    final move = position.parseSan(node.san);
    if (move == null) break;
    position = position.play(move);
    line.add((fen: position.fen, move: move));
  }
  return line;
});

LiveGamesBatchKey _batchOf(StoryGame game) => LiveGamesBatchKey(
  scopeId: 'favorites_story_card',
  gameIds: [game.game.gameId],
);

/// One followed player, opened: the game on a board, and all the games the
/// line about them comes from. Left and right step through the moves, up and
/// down go to the next player.
Future<void> showFavoritePlayerCard(
  BuildContext context, {
  required FavoriteStory story,
  required PeopleWallActions actions,
}) => showDesktopFDialog<void>(
  context: context,
  useRootNavigator: true,
  builder:
      (context, _, animation) => FadeTransition(
        opacity: animation,
        child: _PlayerCard(first: story, actions: actions),
      ),
);

class _PlayerCard extends ConsumerStatefulWidget {
  const _PlayerCard({required this.first, required this.actions});

  final FavoriteStory first;
  final PeopleWallActions actions;

  @override
  ConsumerState<_PlayerCard> createState() => _PlayerCardState();
}

class _PlayerCardState extends ConsumerState<_PlayerCard> {
  late FavoriteStory _story = widget.first;
  String? _gameId;

  /// Null on the last position, before any move was asked for.
  int? _ply;
  bool _asking = false;

  /// The game whose moves were allowed: asked once, not at every step.
  String? _allowed;

  static String _idOf(FavoriteStory story) => story.player.key;

  List<FavoriteStory> get _stories =>
      ref.read(favoriteStoriesProvider).valueOrNull?.stories ?? [_story];

  StoryGame? get _game {
    final games = _story.games;
    if (games.isEmpty) return null;
    for (final game in games) {
      if (game.game.gameId == _gameId) return game;
    }
    return games[_story.firstGame];
  }

  void _show(FavoriteStory story) => setState(() {
    _story = story;
    _gameId = null;
    _ply = null;
  });

  void _pick(StoryGame game) => setState(() {
    _gameId = game.game.gameId;
    _ply = null;
  });

  void _walk(int by) {
    final stories = _stories;
    final at = stories.indexWhere((s) => _idOf(s) == _idOf(_story));
    final to = at + by;
    if (at < 0 || to < 0 || to >= stories.length) return;
    _show(stories[to]);
  }

  /// Steps to [to] (null: one back or on by [by]). The last position is free
  /// to see; the moves of a past game are Premium, as the game itself is.
  Future<void> _step({
    int by = 0,
    bool toStart = false,
    bool toEnd = false,
  }) async {
    final story = _game;
    if (story == null || story.result == null || _asking) return;
    _asking = true;
    try {
      if (_allowed != story.game.gameId) {
        final container = ProviderScope.containerOf(context, listen: false);
        final access = await resolveDesktopGameEventAccess(
          container,
          game: story.game,
          access: desktopFavoritesFeedAccessContext.copyWith(
            action: DesktopAction.previewNavigate,
          ),
        );
        if (!await requireDesktopAction(
              container,
              access,
              surface: 'favorite_player_card',
            ) ||
            !mounted) {
          return;
        }
        _allowed = story.game.gameId;
      }
      final line = await ref.read(_lineProvider(story.game.gameId).future);
      if (!mounted || line.length < 2 || !identical(story, _game)) return;
      final last = line.length - 1;
      setState(() {
        final to =
            toStart
                ? 0
                : toEnd
                ? last
                : ((_ply ?? last) + by).clamp(0, last);
        _ply = to == last ? null : to;
      });
    } catch (error) {
      debugPrint('[FavoritePlayerCard] $error');
      if (mounted) {
        showDesktopToast(
          context,
          'Could not load the moves. Please retry.',
          error: true,
        );
      }
    } finally {
      _asking = false;
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        unawaited(_step(by: -1));
      case LogicalKeyboardKey.arrowRight:
        unawaited(_step(by: 1));
      case LogicalKeyboardKey.arrowUp:
        _walk(-1);
      case LogicalKeyboardKey.arrowDown:
        _walk(1);
      case LogicalKeyboardKey.home:
        unawaited(_step(toStart: true));
      case LogicalKeyboardKey.end:
        unawaited(_step(toEnd: true));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // The stories move on while the card is open: a result comes in, or the
    // player is not followed any more.
    ref.listen(favoriteStoriesProvider, (_, next) {
      final stories = next.valueOrNull?.stories;
      if (stories == null) return;
      final again = [
        for (final story in stories)
          if (_idOf(story) == _idOf(_story)) story,
      ];
      if (again.isEmpty) {
        Navigator.of(context).maybePop();
      } else {
        setState(() => _story = again.first);
      }
    });
    // Kept while the card shows this game, so stepping never asks twice.
    final game = _game;
    if (game != null && _ply != null) {
      ref.watch(_lineProvider(game.game.gameId));
    }

    final window = MediaQuery.sizeOf(context);
    final compact = isCompactWebLayout(context) || window.width < 1000;
    final stories = _stories;
    final at = stories.indexWhere((s) => _idOf(s) == _idOf(_story));
    final board =
        compact
            ? math.min(window.width - 48, window.height * .5)
            : math
                .min(560.0, window.height - 96 - _Stage.chrome)
                .clamp(240.0, 560.0);
    final stage = _Stage(
      story: _story,
      game: game,
      ply: _ply,
      line:
          game == null || _ply == null
              ? null
              : ref.read(_lineProvider(game.game.gameId)).valueOrNull,
      size: board,
      closeRoom: compact ? 44 : 0,
      onStep: _step,
      onOpen: (game) {
        Navigator.of(context).pop();
        widget.actions.openGame(_story, game);
      },
    );
    final person = _Person(
      story: _story,
      game: game,
      onPick: _pick,
      onProfile: () {
        Navigator.of(context).pop();
        widget.actions.openProfile(_story);
      },
      onRemove: () {
        Navigator.of(context).pop();
        widget.actions.remove(_story);
      },
      scrolls: !compact,
    );
    final colors = context.chessColors;
    final card = Material(
      type: MaterialType.transparency,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(18),
        ),
        child:
            compact
                ? SizedBox(
                  width: window.width - 16,
                  height: window.height - 48,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: stage,
                        ),
                        person,
                      ],
                    ),
                  ),
                )
                : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 14, 22, 12),
                      child: stage,
                    ),
                    SizedBox(
                      width: 400,
                      height: board + _Stage.chrome + 26,
                      child: person,
                    ),
                  ],
                ),
      ),
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact)
              _RoundButton(
                icon: Icons.chevron_left_rounded,
                label: 'Previous player',
                onPress: at > 0 ? () => _walk(-1) : null,
              ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                card,
                Positioned(
                  right: compact ? 8 : -58,
                  top: compact ? 8 : 0,
                  child: _RoundButton(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    margin: 0,
                    onPress: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
            if (!compact)
              _RoundButton(
                icon: Icons.chevron_right_rounded,
                label: 'Next player',
                onPress:
                    at >= 0 && at < stories.length - 1 ? () => _walk(1) : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPress,
    this.margin = 7,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPress;
  final double margin;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      child: Visibility(
        visible: onPress != null,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: DesktopKeyboardAction(
          label: label,
          focusRingRadius: 22,
          onPress: onPress,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.panel,
                border: Border.all(color: colors.edge),
              ),
              child: Icon(icon, size: 22, color: colors.foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// The board between its two players, and the way through the moves.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.story,
    required this.game,
    required this.ply,
    required this.line,
    required this.size,
    required this.onStep,
    required this.onOpen,
    this.closeRoom = 0,
  });

  static const _side = 40.0;
  static const _controls = 48.0;

  /// Everything but the board.
  static const chrome = _side * 2 + _controls;

  final FavoriteStory story;
  final StoryGame? game;
  final int? ply;
  final _Line? line;
  final double size;

  /// Kept free at the end of the top line, for the close button on it.
  final double closeRoom;
  final Future<void> Function({int by, bool toStart, bool toEnd}) onStep;
  final ValueChanged<StoryGame> onOpen;

  @override
  Widget build(BuildContext context) {
    final game = this.game;
    if (game == null) {
      return SizedBox(
        width: size,
        height: size + chrome,
        child: Center(
          child: Text(
            'No games yet',
            style: TextStyle(color: context.chessColors.metadata),
          ),
        ),
      );
    }
    if (game.result == null) {
      return LiveStory(
        game: game,
        batch: _batchOf(game),
        active: true,
        builder: (context, game, _) => _board(context, game, live: true),
      );
    }
    return _board(context, game, live: false);
  }

  Widget _board(BuildContext context, StoryGame game, {required bool live}) {
    final colors = context.chessColors;
    final position =
        ply == null || line == null || ply! >= line!.length
            ? null
            : line![ply!];
    final atEnd = position == null;
    Widget side({required bool mine}) => SizedBox(
      height: _side,
      child: StoryPlayerLine(
        player: mine ? game.me : game.opponent,
        size: 15,
        trailing:
            live && game.result == null
                ? StoryClock(game: game, isWhite: mine == game.isWhite)
                : Text(
                  mine
                      ? game.score
                      : StoryGame(
                        game: game.game,
                        isWhite: !game.isWhite,
                      ).score,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: mine ? FontWeight.w700 : FontWeight.w500,
                    color: mine ? colors.foreground : colors.secondary,
                  ),
                ),
      ),
    );
    Widget step(IconData icon, String label, VoidCallback? onPress) =>
        DesktopKeyboardAction(
          label: label,
          focusRingRadius: 8,
          onPress: onPress,
          child: SizedBox.square(
            dimension: 40,
            child: Icon(
              icon,
              size: 20,
              color: colors.foreground.withValues(
                alpha: onPress == null ? .25 : .8,
              ),
            ),
          ),
        );
    return SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(right: closeRoom),
            child: side(mine: false),
          ),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onOpen(game),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: StoryBoard(
                  game: game,
                  size: size,
                  fen: position?.fen,
                  lastMove: position?.move,
                  isEnd: atEnd,
                ),
              ),
            ),
          ),
          side(mine: true),
          SizedBox(
            height: _controls,
            child: Row(
              children: [
                if (!live) ...[
                  step(
                    Icons.skip_previous_rounded,
                    'First position',
                    ply == 0 ? null : () => unawaited(onStep(toStart: true)),
                  ),
                  step(
                    Icons.chevron_left_rounded,
                    'Move back',
                    ply == 0 ? null : () => unawaited(onStep(by: -1)),
                  ),
                  step(
                    Icons.chevron_right_rounded,
                    'Next move',
                    atEnd ? null : () => unawaited(onStep(by: 1)),
                  ),
                  step(
                    Icons.skip_next_rounded,
                    'Last position',
                    atEnd ? null : () => unawaited(onStep(toEnd: true)),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    live
                        ? storyEventLine(game)
                        // On a phone the opening would be three letters.
                        : size < 400
                        ? ''
                        : game.game.openingName ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.secondary),
                  ),
                ),
                const SizedBox(width: 10),
                if (live)
                  Center(
                    widthFactor: 1,
                    child: StoryWatchButton(
                      height: 38,
                      onPress: () => onOpen(game),
                    ),
                  )
                else
                  DesktopHeaderActionButton(
                    label: 'Open game',
                    icon: Icons.open_in_new_rounded,
                    onPress: () => onOpen(game),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Who it is, what they did, and every game behind it, newest first.
class _Person extends StatelessWidget {
  const _Person({
    required this.story,
    required this.game,
    required this.onPick,
    required this.onProfile,
    required this.onRemove,
    required this.scrolls,
  });

  final FavoriteStory story;
  final StoryGame? game;

  /// Whether the games scroll on their own; a phone scrolls the whole card.
  final bool scrolls;
  final ValueChanged<StoryGame> onPick;
  final VoidCallback onProfile;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final live = story.live;
    Widget words(String text, String? detail) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: BalancedText(
            text,
            maxLines: 4,
            style: TextStyle(
              fontSize: 25,
              height: 1.14,
              letterSpacing: -.3,
              fontWeight: FontWeight.w700,
              color: colors.foreground,
            ),
          ),
        ),
        if ((detail ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            // "Tie-break" stays whole.
            detail!.replaceAll('-', '\u2011'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: colors.secondary),
          ),
        ],
      ],
    );
    final newest = story.games.reversed.toList();
    final rows = [
      for (final (index, one) in newest.indexed) ...[
        if (index == 0 || newest[index - 1].eventName != one.eventName)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Text(
              one.eventName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.secondary,
              ),
            ),
          ),
        _GameRow(
          game: one,
          selected: one.game.gameId == game?.game.gameId,
          onPress: () => onPick(one),
        ),
      ],
    ];
    return ColoredBox(
      color: storyTone(context, story.player.fideId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 210,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 168, child: StoryPhoto(player: story.player)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 6, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DesktopKeyboardAction(
                                label: 'Open ${story.player.fullName}',
                                onPress: onProfile,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: StoryName(
                                    player: story.player,
                                    size: 15,
                                  ),
                                ),
                              ),
                            ),
                            StoryHeart(followed: true, onPress: onRemove),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child:
                                live == null
                                    ? words(
                                      story.line.text,
                                      storyDetail(
                                        context,
                                        story,
                                        DateTime.now(),
                                      ),
                                    )
                                    : LiveStory(
                                      game: live,
                                      batch: _batchOf(live),
                                      active: true,
                                      builder:
                                          (context, game, text) =>
                                              words(text, storyEventLine(game)),
                                    ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (scrolls)
            Expanded(
              child: DesktopScrollHost(
                child: ListView(
                  physics: const DesktopScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                  children: rows,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
        ],
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow({
    required this.game,
    required this.selected,
    required this.onPress,
  });

  final StoryGame game;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return DesktopKeyboardAction(
      label: StoryScores.label(game),
      selected: selected,
      focusRingRadius: 8,
      onPress: onPress,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color:
                selected
                    ? colors.foreground.withValues(alpha: .13)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              StoryScore(game: game, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: StoryPlayerLine(
                  player: game.opponent,
                  trailing: Text(
                    storyRoundName(game.game),
                    maxLines: 1,
                    style: TextStyle(fontSize: 13, color: colors.secondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
