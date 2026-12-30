import 'dart:async';

import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/favorites/people_wall.dart';
import 'package:chessever/desktop/widgets/favorites/player_card_dialog.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show openTournamentGameTab;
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

  /// The plain list, when nothing about the games can be read.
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
      ref.read(favoriteStoryLiveIdsProvider.notifier).visible = visible;
      if (again) ref.invalidate(favoriteStoriesProvider);
    });
  }

  static Object _idOf(String name, int? fideId) =>
      fideId != null && fideId > 0 ? fideId : name;

  PlayerStandingModel? _playerOf(FavoriteStory story) {
    for (final player in widget.players) {
      if (_idOf(player.name, player.fideId) ==
          _idOf(story.player.name, story.player.fideId)) {
        return player;
      }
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
        setDesktopPlayerFavorite(
          context,
          ref,
          favorite: false,
          playerName: saved?.name ?? story.player.name,
          fideId: story.player.fideId?.toString(),
          memorialSourceIdentity: saved?.memorialSourceIdentity,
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
        setDesktopPlayerFavorite(
          context,
          ref,
          favorite: true,
          playerName: player.name,
          fideId: player.fideId?.toString(),
          countryCode: player.federation,
          rating: suggestion.rating > 0 ? suggestion.rating : player.rating,
          title: player.title,
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(favoriteStoriesProvider);
    final page = loaded.valueOrNull;
    if (page == null) {
      return loaded.hasError
          ? widget.fallback
          : _PeopleSkeleton(count: widget.players.length);
    }
    final followed = {
      for (final player in widget.players) _idOf(player.name, player.fideId),
    };
    final query = widget.query;
    final stories = [
      for (final story in page.stories)
        if (followed.contains(_idOf(story.player.name, story.player.fideId)) &&
            (query.isEmpty ||
                story.player.name.toLowerCase().contains(query) ||
                story.player.fullName.toLowerCase().contains(query)))
          story,
    ];
    if (stories.isEmpty) {
      return query.isEmpty
          ? _PeopleSkeleton(count: widget.players.length)
          : widget.noMatch;
    }
    return PeopleWall(
      stories: stories,
      suggestions: [
        if (query.isEmpty)
          for (final suggestion in page.suggestions)
            if (!followed.contains(
              _idOf(suggestion.player.name, suggestion.player.fideId),
            ))
              suggestion,
      ],
      liveBatch: page.liveBatch,
      active: TickerMode.valuesOf(context).enabled,
      actions: _actions,
    );
  }
}

/// The page before anything is known: the same large cards, empty.
class _PeopleSkeleton extends StatelessWidget {
  const _PeopleSkeleton({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final across = box.maxWidth < 600 ? 1 : (box.maxWidth < 980 ? 3 : 4);
      const gap = PageGrid.space3;
      final width = (box.maxWidth - gap * (across - 1)) / across;
      return Align(
        alignment: Alignment.topLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < count.clamp(1, across); i++) ...[
              if (i > 0) const SizedBox(width: gap),
              Container(
                width: width,
                height:
                    across == 1 ? 190.0.clamp(0, box.maxHeight) : box.maxHeight,
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}
