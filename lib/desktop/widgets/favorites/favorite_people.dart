import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/favorites/people_wall.dart';
import 'package:chessever/desktop/widgets/favorites/player_card_dialog.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever/screens/favorites/story/favorite_story.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The Favorites tab: everyone followed, by what they did ([PeopleWall]).
class FavoritePeople extends ConsumerStatefulWidget {
  const FavoritePeople({
    super.key,
    required this.players,
    required this.query,
    required this.fallback,
    required this.noMatch,
  });

  /// The followed players, as they are now: a heart taken off here leaves the
  /// page at once, before the stories are read again.
  final List<PlayerStandingModel> players;

  /// Lower case, trimmed; empty for everyone.
  final String query;

  /// The plain list: when nothing about the games can be read, and while a
  /// long list is waited for.
  final Widget fallback;
  final Widget noMatch;

  @override
  ConsumerState<FavoritePeople> createState() => _FavoritePeopleState();
}

class _FavoritePeopleState extends ConsumerState<FavoritePeople> {
  static const _fresh = Duration(minutes: 2);

  bool _visible = true;
  DateTime _left = DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    if (!visible) _left = DateTime.now();
    final again = visible && DateTime.now().difference(_left) > _fresh;
    // Providers must not change while the tree builds.
    scheduleMicrotask(() {
      if (!mounted) return;
      ref.read(favoriteStoryVisibleProvider.notifier).state = visible;
      if (again) ref.read(favoriteStoriesProvider.notifier).visit();
    });
  }

  /// Whose heart was just pressed, until the list itself says so: saving and
  /// reading the list again takes several requests.
  final _leaving = <String>{};
  final _joining = <String>{};

  @override
  void didUpdateWidget(FavoritePeople oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.players, widget.players)) return;
    final listed = {for (final player in widget.players) storyKeyOf(player)};
    _leaving.retainAll(listed);
    _joining.removeAll(listed);
  }

  /// Marks [person] in [pending] while [change] runs. The mark stays when the
  /// change was saved, and goes at once when it was not.
  Future<void> _mark(
    Set<String> pending,
    String person,
    Future<void> Function() change,
  ) async {
    if (!pending.add(person)) return;
    setState(() {});
    await change();
    if (!mounted) return;
    final saved = ref.read(favoritePlayersProviderNew).valueOrNull;
    final listed =
        saved?.any(
          (one) =>
              StoryPlayer.keyOf(
                name: one.playerName,
                fideId: int.tryParse(one.fideId ?? ''),
                memorialIdentity:
                    one.metadata['memorialSourceIdentity']?.toString(),
              ) ==
              person,
        ) ??
        false;
    if (listed != identical(pending, _joining)) {
      setState(() => pending.remove(person));
    }
  }

  PlayerStandingModel? _playerOf(FavoriteStory story) {
    for (final player in widget.players) {
      if (storyKeyOf(player) == story.player.key) return player;
    }
    return null;
  }

  void _openProfile(FavoriteStory story) {
    final saved = _playerOf(story);
    final player = story.player;
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: saved?.name ?? player.name,
        fideId: player.fideId,
        title: player.title,
        federation: player.federation,
        rating: player.rating > 0 ? player.rating : null,
        gamebasePlayerId: saved?.gamebasePlayerId,
        memorialSourceIdentity: saved?.memorialSourceIdentity,
        memorialRouteId: saved?.memorialRouteId,
      ),
    );
  }

  late final PeopleWallActions _actions = PeopleWallActions(
    open:
        (story) =>
            story.games.isEmpty
                ? _openProfile(story)
                : unawaited(
                  showFavoritePlayerCard(
                    context,
                    story: story,
                    actions: _actions,
                  ),
                ),
    openGame:
        (story, game) => unawaited(
          openTournamentGameTab(
            ref,
            game.game,
            'Favorites',
            eventGames: [for (final one in story.games.reversed) one.game],
            eventGamesContinuation: const BoardTabGamesContinuation.favorites(),
            viewSource: ChessboardView.favScorecard,
            accessContext: desktopFavoritesFeedAccessContext,
          ),
        ),
    openProfile: _openProfile,
    remove: (story) {
      final saved = _playerOf(story);
      unawaited(
        _mark(
          _leaving,
          story.player.key,
          () => setDesktopPlayerFavorite(
            context,
            ref,
            favorite: false,
            playerName: saved?.name ?? story.player.name,
            fideId: story.player.fideId?.toString(),
            memorialSourceIdentity: story.player.memorialIdentity,
          ),
        ),
      );
    },
    openSuggestion: (suggestion) {
      final player = suggestion.player;
      openPlayerProfile(
        ref,
        PlayerProfileArgs(
          playerName: player.name,
          fideId: player.fideId,
          title: player.title,
          federation: player.federation,
          rating: suggestion.rating > 0 ? suggestion.rating : null,
        ),
      );
    },
    add: (suggestion) {
      final player = suggestion.player;
      unawaited(
        _mark(
          _joining,
          suggestion.key,
          () => setDesktopPlayerFavorite(
            context,
            ref,
            favorite: true,
            playerName: player.name,
            fideId: player.fideId?.toString(),
            countryCode: player.federation,
            rating: suggestion.rating > 0 ? suggestion.rating : player.rating,
            title: player.title,
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(favoriteStoriesProvider);
    ref.listen(favoriteStoryVisibleProvider, (_, _) {});
    // Coming back to the tab shows the page as it was, and then the news.
    final page =
        loaded.valueOrNull ?? ref.read(favoriteStoryCacheProvider).page;
    final followed = {
      for (final player in widget.players)
        if (storyKeyOf(player) case final key when !_leaving.contains(key)) key,
    };
    final query = widget.query;
    final known = [
      for (final story in page?.stories ?? const <FavoriteStory>[])
        if (followed.contains(story.player.key)) story,
    ];
    if (known.isEmpty) {
      // Everybody's games take a while for a long list, which shows its
      // people meanwhile.
      return loaded.hasError || followed.length > 40
          ? widget.fallback
          : _PeopleSkeleton(count: math.max(1, followed.length));
    }
    final stories =
        query.isEmpty
            ? known
            : [
              for (final story in known)
                if (story.player.name.toLowerCase().contains(query) ||
                    story.player.fullName.toLowerCase().contains(query))
                  story,
            ];
    if (stories.isEmpty) return widget.noMatch;
    // Somebody just followed keeps their place until their own card is there.
    final shown = {for (final story in known) story.player.key};
    return PeopleWall(
      stories: stories,
      suggestions: [
        if (query.isEmpty)
          for (final suggestion in page!.suggestions)
            if (!shown.contains(suggestion.key)) suggestion,
      ],
      joining: _joining.union(followed),
      liveBatch: page!.liveBatch,
      active: TickerMode.valuesOf(context).enabled,
      actions: _actions,
    );
  }
}

/// The page before anything is known: the same cards, empty.
class _PeopleSkeleton extends StatelessWidget {
  const _PeopleSkeleton({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final color = context.chessColors.panel;
      const gap = PeopleWall.gap;
      final (columns: columns, mediumPerRow: _) = peopleWallColumns(
        box.maxWidth,
        few: count <= kPeopleAllLarge,
      );
      Widget card(double height) => Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
        ),
      );
      if (columns == 0) {
        return ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(height: gap),
          itemBuilder: (_, _) => card(PeopleWall.mediumHeight),
        );
      }
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Align(
        alignment: Alignment.topLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < count.clamp(1, columns); i++) ...[
              if (i > 0) const SizedBox(width: gap),
              SizedBox(width: width, child: card(box.maxHeight)),
            ],
          ],
        ),
      );
    },
  );
}
