import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/news/news_content.dart';
import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/state/desktop_account_identity.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';

/// Watched only while Favorites is open. Cached rows can outlive a session.
final newsFavoritesProvider = Provider.autoDispose<AsyncValue<NewsFavorites?>>((
  ref,
) {
  final account = ref.watch(desktopAccountIdentityProvider);
  final user = account.userId;
  if (user == null || account.staleSession || account.isAnonymous) {
    return const AsyncData(null);
  }
  final players = ref.watch(favoritePlayersProviderNew);
  final events = ref.watch(favoriteEventsProvider);
  if (players.hasError) return AsyncError(players.error!, players.stackTrace!);
  if (events.hasError) return AsyncError(events.error!, events.stackTrace!);
  if (!players.hasValue || !events.hasValue) return const AsyncLoading();
  return AsyncData(
    NewsFavorites(user, players.requireValue, events.requireValue),
  );
});

/// Prefer explicit links. Most partner stories only have names in prose.
class NewsFavorites {
  NewsFavorites(
    String user,
    List<FavoritePlayer> players,
    List<FavoriteEvent> events,
  ) {
    for (final player in players) {
      if (player.userId != user) continue;
      final id = player.fideId?.trim();
      if (id != null && id.isNotEmpty) _players.add(id);
      final parts =
          player.playerName
              .split(',')
              .map(normalizeNewsWords)
              .where((s) => s.isNotEmpty)
              .toList();
      if (parts.isEmpty) continue;
      _names.add(parts.join(' '));
      if (parts.length > 1) _names.add(parts.reversed.join(' '));
      final family =
          parts.length > 1 ? parts.first : parts.single.split(' ').last;
      // Only use a surname on its own in headlines, never a short fragment of prose.
      if (family.length >= 5) _headlines.add(family);
    }
    for (final event in events) {
      if (event.userId != user) continue;
      if (event.eventId.isNotEmpty) _events.add(event.eventId);
      final name = normalizeNewsWords(event.eventName);
      if (name.isNotEmpty) _names.add(name);
    }
  }

  final _names = <String>{};
  final _headlines = <String>{};
  final _players = <String>{};
  final _events = <String>{};
  bool get isEmpty => _names.isEmpty && _players.isEmpty && _events.isEmpty;

  bool matches(FeedNews article) {
    if (_events.contains(article.groupBroadcastId)) return true;
    final index = _index(article);
    return index.players.any(_players.contains) ||
        index.events.any(_events.contains) ||
        _headlines.any((word) => index.title.contains(' $word ')) ||
        _names.any((name) => index.text.contains(' $name '));
  }
}

/// A weak index scoped to a fetched article. Searching never fetches an
/// individual story or retains old catalog pages after a refresh.
final _cache = Expando<_ArticleIndex>();
_ArticleIndex _index(FeedNews article) =>
    _cache[article] ??= _ArticleIndex(article);

bool matchesNewsQuery(FeedNews article, String normalizedQuery) =>
    normalizedQuery.isEmpty || _index(article).text.contains(normalizedQuery);

final _playerLink = RegExp(r'/players?/(?:[^/\s)]+/)?([0-9]+)(?=[/?#)\s]|$)');
final _eventLink = RegExp(
  r'/broadcast/[^/\s)]+/([a-zA-Z0-9_-]+)(?=[/?#)\s]|$)',
);

class _ArticleIndex {
  _ArticleIndex(FeedNews article) {
    title = ' ${normalizeNewsWords(article.title)} ';
    text =
        '$title\n ${normalizeNewsWords(article.summary)} \n ${normalizeNewsWords(newsPlainParagraphs(article.content).join(' '))} ';
    final links = '${article.sourceUrl ?? ''}\n${article.content}';
    players = _playerLink.allMatches(links).map((m) => m[1]!).toSet();
    events = _eventLink.allMatches(links).map((m) => m[1]!).toSet();
  }

  late final String title;
  late final String text;
  late final Set<String> players;
  late final Set<String> events;
}
