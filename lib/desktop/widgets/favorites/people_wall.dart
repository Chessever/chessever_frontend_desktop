import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/favorites/story_parts.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// What the cards can do; the pane supplies it.
@immutable
class PeopleWallActions {
  const PeopleWallActions({
    required this.open,
    required this.openGame,
    required this.openProfile,
    required this.remove,
    required this.openSuggestion,
    required this.add,
  });

  /// Opens the player's card.
  final ValueChanged<FavoriteStory> open;
  final void Function(FavoriteStory story, StoryGame game) openGame;
  final ValueChanged<FavoriteStory> openProfile;
  final ValueChanged<FavoriteStory> remove;
  final ValueChanged<StorySuggestion> openSuggestion;
  final ValueChanged<StorySuggestion> add;
}

/// How many cards of each size a page of [stories] gets.
///
/// The biggest news stands on the first row as large portraits, a player who
/// is playing right now two places wide with the board. Other news of the
/// last days follows on medium cards, and everyone else on small ones.
({int large, int medium}) peopleWallTiers(
  List<FavoriteStory> stories, {
  required int columns,
  required int mediumPerRow,
}) {
  if (columns == 0) {
    // A phone's width: one card a row, small once there is nothing new.
    if (stories.length <= kPeopleAllLarge) {
      return (large: 0, medium: stories.length);
    }
    final news = stories.where((s) => s.live != null || s.line.isNews).length;
    return (large: 0, medium: math.max(math.min(4, stories.length), news));
  }
  var places = 0;
  var large = 0;
  for (final story in stories) {
    final wants = story.live != null ? 2 : 1;
    if (places + wants > columns) break;
    places += wants;
    large++;
  }
  if (stories.length <= kPeopleAllLarge) return (large: large, medium: 0);
  final rest = stories.length - large;
  var medium =
      stories.skip(large).where((s) => s.live != null || s.line.isNews).length;
  // Whole rows: the strongest quiet players fill the last one.
  if (medium % mediumPerRow != 0) {
    medium += mediumPerRow - medium % mediumPerRow;
  }
  return (large: large, medium: math.min(medium, rest));
}

/// With this few favorites nobody gets a medium card: the first row has them
/// all, or nearly.
const kPeopleAllLarge = 6;

/// How many cards stand side by side; 0 columns is a phone's one a row.
({int columns, int mediumPerRow}) peopleWallColumns(
  double width, {
  required bool few,
}) => switch (width) {
  < 600 => (columns: 0, mediumPerRow: 1),
  < 980 => (columns: 3, mediumPerRow: 2),
  >= 1532 when !few => (columns: 5, mediumPerRow: 3),
  _ => (columns: 4, mediumPerRow: 3),
};

/// The Favorites page: everyone you follow, by what they did.
class PeopleWall extends StatefulWidget {
  const PeopleWall({
    super.key,
    required this.stories,
    required this.suggestions,
    required this.liveBatch,
    required this.active,
    required this.actions,
    this.joining = const {},
  });

  static const gap = PageGrid.space4;
  static const mediumHeight = 190.0;

  final List<FavoriteStory> stories;

  /// Who to follow next, best first; the page takes what fits it.
  final List<StorySuggestion> suggestions;
  final LiveGamesBatchKey liveBatch;

  /// Whether the page is on screen; otherwise no game is followed.
  final bool active;
  final PeopleWallActions actions;

  /// Suggested people whose heart is already full: their own card is on its
  /// way ([StorySuggestion.key]).
  final Set<String> joining;

  @override
  State<PeopleWall> createState() => _PeopleWallState();
}

class _PeopleWallState extends State<PeopleWall> {
  static const _gap = PeopleWall.gap;
  static const _smallHeight = 76.0;
  static const _mediumHeight = PeopleWall.mediumHeight;

  /// The room under the full header. The header folds while the page
  /// scrolls, which must not change the cards.
  double? _room;
  Size? _window;

  double _restingRoom(BuildContext context, double height) {
    final window = MediaQuery.sizeOf(context);
    if (window != _window) {
      _window = window;
      _room = height;
    }
    return _room = math.min(_room ?? height, height);
  }

  /// The cards as last built, and for what room. The header slides away
  /// while the page scrolls; that alone must not build every card again.
  Widget? _built;
  (double, double)? _builtFor;

  @override
  void didUpdateWidget(PeopleWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    _built = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final room = width < 600 ? 0.0 : _restingRoom(context, box.maxHeight);
      if (_built case final built? when _builtFor == (width, room)) {
        return built;
      }
      _builtFor = (width, room);
      return _built = _cards(context, width, room);
    },
  );

  Widget _cards(BuildContext context, double width, double room) {
    final stories = widget.stories;
    final few = stories.length <= kPeopleAllLarge;
    final (columns: columns, mediumPerRow: mediumPerRow) = peopleWallColumns(
      width,
      few: few,
    );
    final tiers = peopleWallTiers(
      stories,
      columns: columns,
      mediumPerRow: mediumPerRow,
    );
    final large = stories.take(tiers.large).toList();
    final medium = stories.skip(tiers.large).take(tiers.medium).toList();
    final small = stories.skip(tiers.large + tiers.medium).toList();
    final places = large.fold(0, (sum, s) => sum + (s.live != null ? 2 : 1));
    final hasPlace = few && large.isNotEmpty && places < columns;
    // Suggestions take the free places on the first row: one for a free
    // reader's three. A full row, as while somebody plays, has them under
    // it, small.
    final under = few && !hasPlace && large.isNotEmpty && small.isEmpty;
    final next =
        widget.suggestions
            .take(
              hasPlace
                  ? columns - places
                  : (under ? large.length : (few ? 1 : 2)),
            )
            .toList();
    final column =
        columns == 0 ? width : (width - _gap * (columns - 1)) / columns;
    final portrait = _PortraitSize(
      width: column,
      room: room - (under && next.isNotEmpty ? _smallHeight + _gap : 0),
      // The next row shows under the first one, so the page reads on.
      more: few ? 0 : 92,
    );

    Widget grid(int perRow, double height, List<Widget> cards) => SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: perRow,
        mainAxisExtent: height,
        mainAxisSpacing: _gap,
        crossAxisSpacing: _gap,
      ),
      delegate: SliverChildListDelegate(cards),
    );
    const space = SliverToBoxAdapter(child: SizedBox(height: _gap));
    final actions = widget.actions;
    return DesktopScrollHost(
      child: CustomScrollView(
        physics: const DesktopScrollPhysics(),
        slivers: [
          if (large.isNotEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: portrait.height,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, story) in large.indexed) ...[
                      if (index > 0) const SizedBox(width: _gap),
                      SizedBox(
                        width: story.live != null ? column * 2 + _gap : column,
                        child: _LargeCard(
                          key: _keyOf(story),
                          story: story,
                          size: portrait,
                          batch: widget.liveBatch,
                          active: widget.active,
                          actions: actions,
                        ),
                      ),
                    ],
                    if (hasPlace)
                      for (final suggestion in next) ...[
                        const SizedBox(width: _gap),
                        SizedBox(
                          width: column,
                          child: _LargeSuggestion(
                            suggestion: suggestion,
                            joined: widget.joining.contains(suggestion.key),
                            size: portrait,
                            actions: actions,
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ),
          if (medium.isNotEmpty) ...[
            if (large.isNotEmpty) space,
            grid(mediumPerRow, _mediumHeight, [
              for (final story in medium)
                _MediumCard(
                  key: _keyOf(story),
                  story: story,
                  batch: widget.liveBatch,
                  active: widget.active,
                  actions: actions,
                ),
            ]),
          ],
          if (small.isNotEmpty || (next.isNotEmpty && !hasPlace && !under)) ...[
            space,
            grid(math.max(1, columns), _smallHeight, [
              for (final story in small)
                _SmallCard(key: _keyOf(story), story: story, actions: actions),
              if (!hasPlace && !under)
                for (final suggestion in next)
                  _SmallSuggestion(
                    suggestion: suggestion,
                    joined: widget.joining.contains(suggestion.key),
                    actions: actions,
                  ),
            ]),
          ],
          if (under && next.isNotEmpty) ...[
            space,
            SliverToBoxAdapter(
              child: SizedBox(
                height: _smallHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, suggestion) in next.indexed) ...[
                      if (index > 0) const SizedBox(width: _gap),
                      SizedBox(
                        width:
                            large[index].live != null
                                ? column * 2 + _gap
                                : column,
                        child: _SmallSuggestion(
                          suggestion: suggestion,
                          joined: widget.joining.contains(suggestion.key),
                          actions: actions,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Key _keyOf(FavoriteStory story) =>
      ValueKey('people_${story.player.key}');
}

/// The large card: the photo in its own shape, as far as the window allows,
/// and room for the words under it.
@immutable
class _PortraitSize {
  const _PortraitSize._(this.width, this.photo, this.height);

  factory _PortraitSize({
    required double width,
    required double room,
    required double more,
  }) {
    const words = 224.0;
    final photo =
        (room - more - words - 12)
            .clamp(math.min(250.0, width * 1.25), width * 1.25)
            .toDouble();
    final height =
        more > 0
            ? photo + words
            : math.max(photo + words, math.min(room, photo + words + 76));
    return _PortraitSize._(width, photo, height);
  }

  final double width;
  final double photo;
  final double height;

  double get headline => (width * .102).clamp(24.0, 34.0);
}

/// A card that is one button, with its own buttons on top of it.
class _Card extends StatefulWidget {
  const _Card({
    required this.label,
    required this.tone,
    required this.radius,
    required this.onTap,
    required this.child,
    this.onMenu,
    this.heart,
  });

  final String label;
  final Color tone;
  final double radius;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;
  final Widget child;

  /// Shown while the pointer or the keyboard is on it.
  final Widget? heart;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _hovered = false;
  bool _heartFocused = false;

  @override
  Widget build(BuildContext context) {
    final ink = context.chessColors.foreground;
    return DesktopKeyboardAction(
      label: widget.label,
      excludeChildFocus: false,
      focusRingRadius: widget.radius,
      onPress: widget.onTap,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ClickCursor(
          child: GestureDetector(
            onSecondaryTapDown:
                widget.onMenu == null
                    ? null
                    : (details) => widget.onMenu!(details.globalPosition),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color:
                    _hovered
                        ? Color.alphaBlend(
                          ink.withValues(alpha: .07),
                          widget.tone,
                        )
                        : widget.tone,
                borderRadius: BorderRadius.circular(widget.radius),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  if (widget.heart case final heart?)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onFocusChange:
                            (focused) =>
                                setState(() => _heartFocused = focused),
                        child: AnimatedOpacity(
                          opacity: _hovered || _heartFocused ? 1 : 0,
                          duration: const Duration(milliseconds: 120),
                          child: IgnorePointer(
                            ignoring: !_hovered,
                            child: heart,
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
    );
  }
}

/// The heart, always a heart: full for someone you follow.
class StoryHeart extends StatelessWidget {
  const StoryHeart({
    super.key,
    required this.followed,
    required this.onPress,
    this.onPhoto = false,
  });

  final bool followed;
  final VoidCallback onPress;
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final label = followed ? 'Remove from favorites' : 'Add favorite';
    final colors = context.chessColors;
    return DesktopTooltip(
      message: label,
      child: DesktopKeyboardAction(
        label: label,
        focusRingRadius: 22,
        onPress: onPress,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration:
              onPhoto
                  ? BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: .55),
                  )
                  : null,
          child: Icon(
            followed ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            size: 22,
            color:
                followed
                    ? (onPhoto ? kDangerColor : colors.error)
                    : (onPhoto ? Colors.white : colors.foreground),
          ),
        ),
      ),
    );
  }
}

enum _MenuAction { profile, favorite }

Future<void> _showMenu(
  BuildContext context,
  Offset position, {
  required VoidCallback onProfile,
  required VoidCallback onRemove,
}) async {
  final picked = await showDesktopContextMenu<_MenuAction>(
    context: context,
    position: position,
    width: 238,
    entries: const [
      DesktopContextMenuItem(
        value: _MenuAction.profile,
        icon: Icons.person_outline_rounded,
        label: 'Open profile',
      ),
      DesktopContextMenuDivider(),
      DesktopContextMenuItem(
        value: _MenuAction.favorite,
        icon: Icons.favorite_rounded,
        label: 'Remove from favorites',
        destructive: true,
      ),
    ],
  );
  switch (picked) {
    case _MenuAction.profile:
      onProfile();
    case _MenuAction.favorite:
      onRemove();
    case null:
  }
}

TextStyle _headline(BuildContext context, double size, {bool muted = false}) =>
    TextStyle(
      fontSize: size,
      height: 1.13,
      letterSpacing: -.012 * size,
      fontWeight: FontWeight.w700,
      color:
          muted ? context.chessColors.metadata : context.chessColors.foreground,
    );

/// The quiet line, with a dot while the game is on.
class _Quiet extends StatelessWidget {
  const _Quiet(this.text, {this.live = false, this.size = 14});

  final String? text;
  final bool live;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = this.text;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        if (live) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.chessColors.accent,
            ),
            child: const SizedBox.square(dimension: 8),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: size,
              height: 1.35,
              color: context.chessColors.secondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Name, news and the quiet line under it, from the top down.
class _Words extends StatelessWidget {
  const _Words({
    required this.name,
    required this.text,
    required this.detail,
    this.tight = false,
  });

  final Widget name;
  final Widget text;
  final Widget detail;
  final bool tight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      name,
      SizedBox(height: tight ? 7 : 9),
      Flexible(child: text),
      SizedBox(height: tight ? 3 : 6),
      detail,
    ],
  );
}

/// Which game's board stands in for the photo, while the pointer is on its
/// score.
mixin _Peeking<T extends StatefulWidget> on State<T> {
  int? peeked;

  void peek(int? index) {
    if (peeked != index) setState(() => peeked = index);
  }
}

class _LargeCard extends StatefulWidget {
  const _LargeCard({
    super.key,
    required this.story,
    required this.size,
    required this.batch,
    required this.active,
    required this.actions,
  });

  final FavoriteStory story;
  final _PortraitSize size;
  final LiveGamesBatchKey batch;
  final bool active;
  final PeopleWallActions actions;

  @override
  State<_LargeCard> createState() => _LargeCardState();
}

class _LargeCardState extends State<_LargeCard> with _Peeking {
  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final live = story.live;
    if (live == null) {
      return _card(
        context,
        text: story.line.text,
        detail: storyDetail(context, story, DateTime.now()),
      );
    }
    return LiveStory(
      game: live,
      batch: widget.batch,
      active: widget.active,
      builder:
          (context, game, text) => _card(
            context,
            text: text,
            detail: storyEventLine(game),
            live: game,
          ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String text,
    required String? detail,
    StoryGame? live,
  }) {
    final story = widget.story;
    final actions = widget.actions;
    final size = widget.size;
    final peeked = this.peeked;
    final shown =
        peeked == null || peeked >= story.games.length
            ? null
            : story.games[peeked];
    // The board of a game being played is there already.
    final board =
        shown == null || shown.result == null
            ? null
            : _PeekedBoard(
              game: shown,
              width: size.width,
              height: live == null ? size.photo : null,
            );
    final portrait = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: size.photo,
          child:
              live == null && board != null
                  ? board
                  : StoryPhoto(player: story.player),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Words(
                    name: StoryName(player: story.player, size: 16),
                    text: BalancedText(
                      text,
                      style: _headline(context, size.headline),
                    ),
                    detail: _Quiet(
                      detail,
                      live: live != null && live.result == null,
                    ),
                  ),
                ),
                if (story.games.isNotEmpty)
                  StoryScores(
                    games: story.games,
                    peeked: peeked,
                    onPeek: peek,
                    onOpen: (game) => actions.openGame(story, game),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    return _Card(
      label: '${story.player.fullName}. $text',
      tone: storyTone(context, story.player.fideId),
      radius: 16,
      onTap: () => actions.open(story),
      onMenu:
          (at) => unawaited(
            _showMenu(
              context,
              at,
              onProfile: () => actions.openProfile(story),
              onRemove: () => actions.remove(story),
            ),
          ),
      // A board shown for a score has the names where the heart would be.
      heart:
          board != null
              ? null
              : StoryHeart(
                followed: true,
                onPhoto: live == null,
                onPress: () => actions.remove(story),
              ),
      child:
          live == null
              ? portrait
              : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: portrait),
                  Expanded(
                    child:
                        board ??
                        _LiveBoard(
                          game: live,
                          onWatch: () => actions.openGame(story, live),
                        ),
                  ),
                ],
              ),
    );
  }
}

/// The game being played: both clocks, the board, and the way in.
class _LiveBoard extends StatelessWidget {
  const _LiveBoard({required this.game, required this.onWatch});

  final StoryGame game;
  final VoidCallback onWatch;

  static const line = 40.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final board = math.min(box.maxWidth, box.maxHeight - line * 2 - 64);
      Widget side({required bool mine}) => SizedBox(
        height: line,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: StoryPlayerLine(
            player: mine ? game.me : game.opponent,
            trailing: StoryClock(game: game, isWhite: mine == game.isWhite),
          ),
        ),
      );
      return Column(
        children: [
          side(mine: false),
          StoryBoard(game: game, size: board),
          side(mine: true),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: StoryWatchButton(onPress: onWatch),
          ),
        ],
      );
    },
  );
}

/// A finished game in the photo's place: who against, the last position.
class _PeekedBoard extends StatelessWidget {
  const _PeekedBoard({required this.game, required this.width, this.height});

  final StoryGame game;
  final double width;

  /// The photo's; without it the board takes what its column has.
  final double? height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = height ?? box.maxHeight - 64;
      final board = math.min(box.maxWidth, room - _LiveBoard.line * 2);
      final quiet = TextStyle(
        fontSize: 13,
        color: context.chessColors.secondary,
      );
      Widget side(bool mine) => SizedBox(
        height: _LiveBoard.line,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: StoryPlayerLine(
            player: mine ? game.me : game.opponent,
            trailing: Text(
              mine ? game.eventName : storyRoundName(game.game),
              maxLines: 1,
              style: quiet,
            ),
          ),
        ),
      );
      return Column(
        mainAxisAlignment:
            height == null ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          side(false),
          StoryBoard(game: game, size: board),
          side(true),
        ],
      );
    },
  );
}

class _MediumCard extends StatefulWidget {
  const _MediumCard({
    super.key,
    required this.story,
    required this.batch,
    required this.active,
    required this.actions,
  });

  final FavoriteStory story;
  final LiveGamesBatchKey batch;
  final bool active;
  final PeopleWallActions actions;

  @override
  State<_MediumCard> createState() => _MediumCardState();
}

class _MediumCardState extends State<_MediumCard> with _Peeking {
  static const _photo = 152.0;

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final live = story.live;
    if (live == null) {
      return _card(
        context,
        text: story.line.text,
        detail: storyDetail(context, story, DateTime.now()),
      );
    }
    return LiveStory(
      game: live,
      batch: widget.batch,
      active: widget.active,
      builder:
          (context, game, text) => _card(
            context,
            text: text,
            detail: storyEventLine(game),
            live: game,
          ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String text,
    required String? detail,
    StoryGame? live,
  }) {
    final story = widget.story;
    final actions = widget.actions;
    final peeked = this.peeked;
    final shown =
        peeked == null || peeked >= story.games.length
            ? null
            : story.games[peeked];
    final rival = shown?.opponent;
    final touch = isCompactWebLayout(context);
    return _Card(
      label: '${story.player.fullName}. $text',
      tone: storyTone(context, story.player.fideId),
      radius: 14,
      onTap: () => actions.open(story),
      onMenu:
          (at) => unawaited(
            _showMenu(
              context,
              at,
              onProfile: () => actions.openProfile(story),
              onRemove: () => actions.remove(story),
            ),
          ),
      // A finger points at nothing: there the opened card has the heart.
      heart:
          touch
              ? null
              : StoryHeart(
                followed: true,
                onPress: () => actions.remove(story),
              ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _photo,
            child:
                shown == null
                    ? StoryPhoto(player: story.player)
                    : Center(
                      child: StoryBoard(
                        game: shown.result == null ? live ?? shown : shown,
                        size: _photo,
                      ),
                    ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Words(
                      name: Padding(
                        padding: EdgeInsets.only(right: touch ? 0 : 30),
                        child: StoryName(player: story.player),
                      ),
                      text: BalancedText(
                        text,
                        style: _headline(context, 21),
                        maxLines: 2,
                      ),
                      detail:
                          rival != null
                              ? SizedBox(
                                height: 18,
                                child: StoryPlayerLine(player: rival, size: 13),
                              )
                              : _Quiet(
                                detail,
                                live: live != null && live.result == null,
                                size: 13,
                              ),
                      tight: true,
                    ),
                  ),
                  if (story.games.isNotEmpty)
                    StoryScores(
                      games: story.games,
                      peeked: peeked,
                      maxSize: 22,
                      onPeek: peek,
                      onOpen: (game) => actions.openGame(story, game),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Photo, name and one line: a player with nothing new, or one to follow.
class _SmallRow extends StatelessWidget {
  const _SmallRow({
    required this.player,
    required this.text,
    this.muted = false,
    this.trailing,
  });

  final StoryPlayer player;
  final String text;
  final bool muted;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox.square(
        dimension: 76,
        child: StoryPhoto(player: player, muted: muted),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StoryName(player: player, muted: muted),
            const SizedBox(height: 3),
            Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.25,
                color:
                    muted
                        ? context.chessColors.metadata
                        : context.chessColors.secondary,
              ),
            ),
          ],
        ),
      ),
      if (trailing != null) trailing! else const SizedBox(width: 12),
    ],
  );
}

class _SmallCard extends StatelessWidget {
  const _SmallCard({super.key, required this.story, required this.actions});

  final FavoriteStory story;
  final PeopleWallActions actions;

  @override
  Widget build(BuildContext context) {
    final line = story.line;
    final detail = line.detail;
    // "Beat Omariev on December 22": the date has no line of its own here.
    final dated =
        detail != null && RegExp(r'^[A-Z][a-z]+ \d{1,2}$').hasMatch(detail);
    return _Card(
      label: '${story.player.fullName}. ${line.text}',
      tone: storyTone(context, story.player.fideId),
      radius: 12,
      onTap: () => actions.open(story),
      onMenu:
          (at) => unawaited(
            _showMenu(
              context,
              at,
              onProfile: () => actions.openProfile(story),
              onRemove: () => actions.remove(story),
            ),
          ),
      child: _SmallRow(
        player: story.player,
        text:
            dated
                ? '${line.text} on ${detail.replaceFirst(' ', '\u00A0')}'
                : line.text,
      ),
    );
  }
}

StoryPlayer _suggested(StorySuggestion suggestion) => StoryPlayer(
  name: suggestion.player.name,
  fideId: suggestion.player.fideId,
  title: suggestion.player.title,
  federation: suggestion.player.federation,
  rating: suggestion.rating,
);

class _SmallSuggestion extends StatelessWidget {
  const _SmallSuggestion({
    required this.suggestion,
    required this.joined,
    required this.actions,
  });

  final StorySuggestion suggestion;
  final bool joined;
  final PeopleWallActions actions;

  @override
  Widget build(BuildContext context) {
    final player = _suggested(suggestion);
    return _Card(
      label: '${player.fullName}. ${suggestion.text}',
      tone: storyMutedTone(context),
      radius: 12,
      onTap: () => actions.openSuggestion(suggestion),
      child: _SmallRow(
        player: player,
        text: suggestion.text,
        muted: true,
        trailing: StoryHeart(
          followed: joined,
          onPress: () => actions.add(suggestion),
        ),
      ),
    );
  }
}

class _LargeSuggestion extends StatelessWidget {
  const _LargeSuggestion({
    required this.suggestion,
    required this.joined,
    required this.size,
    required this.actions,
  });

  final StorySuggestion suggestion;
  final bool joined;
  final _PortraitSize size;
  final PeopleWallActions actions;

  @override
  Widget build(BuildContext context) {
    final player = _suggested(suggestion);
    return _Card(
      label: '${player.fullName}. ${suggestion.text}',
      tone: storyMutedTone(context),
      radius: 16,
      onTap: () => actions.openSuggestion(suggestion),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: size.photo,
                child: StoryPhoto(player: player, muted: true),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: _Words(
                    name: StoryName(player: player, size: 16, muted: true),
                    text: BalancedText(
                      suggestion.text,
                      style: _headline(context, size.headline, muted: true),
                    ),
                    detail: _Quiet(suggestion.standing),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 6,
            right: 6,
            child: StoryHeart(
              followed: joined,
              onPhoto: true,
              onPress: () => actions.add(suggestion),
            ),
          ),
        ],
      ),
    );
  }
}
