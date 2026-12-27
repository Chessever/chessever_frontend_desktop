import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/country_man/country_man_repository.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/repository/supabase/players/players_repository.dart';
import 'package:chessever/utils/favorite_constants.dart';
import 'package:chessever/web/visitor_nudge_storage.dart' as storage;

/// The website's setup: a country and up to three players, in the steps of
/// the phone's onboarding. It opens by itself once, right after an account is
/// made, and Home offers it to everyone who follows nobody yet. It never
/// stands between a visitor and the page they came for.
const kWebSetupPlayers = 3;

/// How many games a visitor may start a Library with.
const kVisitorGames = 3;

/// A player picked in the setup.
@immutable
class WebSetupPlayer {
  const WebSetupPlayer({
    required this.fideId,
    required this.name,
    this.title,
    this.federation,
    this.rating,
  });

  final String fideId;
  final String name;
  final String? title;

  /// FIDE's three letters.
  final String? federation;
  final int? rating;

  /// Null for a row without an id or a name.
  static WebSetupPlayer? fromRow(Map<String, dynamic> row) {
    final id = '${row['fideId'] ?? ''}'.trim();
    final name = '${row['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) return null;
    final rating = int.tryParse('${row['rating']}') ?? 0;
    return WebSetupPlayer(
      fideId: id,
      name: name,
      title: row['title']?.toString(),
      federation: row['fed']?.toString(),
      rating: rating > 0 ? rating : null,
    );
  }

  Map<String, Object?> toRow() => {
    'fideId': fideId,
    'name': name,
    'title': title,
    'fed': federation,
    'rating': rating,
  };

  /// As the paywalls' player cards take one.
  FavoritePlayer get asFavorite => FavoritePlayer(
    id: fideId,
    userId: '',
    fideId: fideId,
    playerName: name,
    metadata: {'title': title, 'countryCode': federation, 'rating': rating},
    createdAt: _never,
    updatedAt: _never,
  );
  static final _never = DateTime.utc(2000);
}

@immutable
class WebSetupPicks {
  const WebSetupPicks({this.country, this.players = const []});

  /// ISO code.
  final String? country;
  final List<WebSetupPlayer> players;
}

/// What the browser keeps of the setup. Nothing in it names the reader.
@immutable
class WebSetupMemory {
  const WebSetupMemory({
    this.opened = false,
    this.done = false,
    this.closed = 0,
    this.closedAt = 0,
  });

  /// It opened by itself once.
  final bool opened;

  /// It was finished: Home stops offering it.
  final bool done;

  /// How often Home's card was closed, and when last.
  final int closed;
  final int closedAt;
}

class WebSetupStore extends StateNotifier<WebSetupMemory> {
  WebSetupStore({
    this.read = storage.readVisitorNudge,
    this.write = storage.writeVisitorNudge,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(const WebSetupMemory()) {
    final saved = _load(key);
    state = WebSetupMemory(
      opened: saved['o'] == true,
      done: saved['d'] == true,
      closed: saved['c'] is int ? saved['c'] as int : 0,
      closedAt: saved['t'] is int ? saved['t'] as int : 0,
    );
  }

  static const key = 'chessever:setup:v1';

  /// A visitor's picks while they sign in, which can leave the page.
  static const picksKey = 'chessever:setup-picks:v1';
  static const gamesKey = 'chessever:library-picks:v1';
  static const _picksLast = Duration(minutes: 30);

  /// A closed card comes back once, after two weeks.
  static const _rest = Duration(days: 14);

  final String? Function(String) read;
  final void Function(String, String) write;
  final DateTime Function() _now;

  Map<String, dynamic> _load(String key) {
    try {
      final raw = read(key);
      final saved = raw == null || raw.length > 4000 ? null : jsonDecode(raw);
      if (saved is Map<String, dynamic>) return saved;
    } catch (_) {
      // Denied storage or a corrupt value: as if nothing was kept.
    }
    return const {};
  }

  void _keep(String key, Object value) {
    try {
      write(key, jsonEncode(value));
    } catch (_) {
      // This page still remembers it.
    }
  }

  void _set(WebSetupMemory next) {
    state = next;
    _keep(key, {
      'o': next.opened,
      'd': next.done,
      'c': next.closed,
      't': next.closedAt,
    });
  }

  bool get offered {
    if (state.done || state.closed > 1) return false;
    if (state.closed == 0) return true;
    return _now().millisecondsSinceEpoch - state.closedAt >=
        _rest.inMilliseconds;
  }

  void markOpened() => _set(
    WebSetupMemory(
      opened: true,
      done: state.done,
      closed: state.closed,
      closedAt: state.closedAt,
    ),
  );

  void markDone() => _set(const WebSetupMemory(opened: true, done: true));

  void closeCard() => _set(
    WebSetupMemory(
      opened: state.opened,
      done: state.done,
      closed: state.closed + 1,
      closedAt: _now().millisecondsSinceEpoch,
    ),
  );

  void keepPicks(WebSetupPicks picks) => _keep(picksKey, {
    't': _now().millisecondsSinceEpoch,
    'country': picks.country,
    'players': [for (final player in picks.players) player.toRow()],
  });

  void dropPicks() => _keep(picksKey, const <String, Object?>{});

  /// The games a visitor picked for a Library, kept like the players.
  void keepGames(List<String> ids) => _keep(
    gamesKey,
    ids.isEmpty
        ? const <String, Object?>{}
        : {'t': _now().millisecondsSinceEpoch, 'games': ids},
  );

  /// The games of a visitor who has just signed in. Reading them clears them.
  List<String> takeGames() {
    final saved = _load(gamesKey);
    if (saved.isEmpty) return const [];
    keepGames(const []);
    final at = saved['t'];
    final ids = saved['games'];
    if (at is! int ||
        ids is! List ||
        _now().millisecondsSinceEpoch - at > _picksLast.inMilliseconds) {
      return const [];
    }
    return ids.whereType<String>().take(kVisitorGames).toList();
  }

  /// The picks of a visitor who has just signed in. Reading them clears them.
  WebSetupPicks? takePicks() {
    final saved = _load(picksKey);
    if (saved.isEmpty) return null;
    dropPicks();
    final at = saved['t'];
    if (at is! int ||
        _now().millisecondsSinceEpoch - at > _picksLast.inMilliseconds) {
      return null;
    }
    final players = saved['players'];
    return WebSetupPicks(
      country: saved['country'] as String?,
      players: [
        if (players is List)
          for (final row in players.take(kWebSetupPlayers))
            if (row is Map<String, dynamic>)
              if (WebSetupPlayer.fromRow(row) case final player?) player,
      ],
    );
  }
}

final webSetupStoreProvider =
    StateNotifierProvider<WebSetupStore, WebSetupMemory>(
      (_) => WebSetupStore(),
    );

/// The players a visitor has picked on the Favorites page. Kept above the
/// page, so another tab does not lose them.
final webVisitorPicksProvider = StateProvider<List<WebSetupPlayer>>(
  (_) => const [],
);

/// Browser only: the native desktop app has its own welcome.
final webSetupEnabledProvider = Provider<bool>((_) => kIsWeb);

/// Whether Home offers the setup: to visitors, and to accounts that follow
/// nobody yet.
final webSetupOfferedProvider = Provider<bool>((ref) {
  if (!ref.watch(webSetupEnabledProvider)) return false;
  ref.watch(webSetupStoreProvider);
  if (!ref.read(webSetupStoreProvider.notifier).offered) return false;
  if (ref.watch(webVisitorProvider)) return true;
  return ref.watch(favoritePlayersProviderNew).valueOrNull?.isEmpty ?? false;
});

/// When the signed-in account was made. Null for a visitor.
final webAccountCreatedProvider = Provider<DateTime? Function()>(
  (_) => () {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null || user.isAnonymous) return null;
    return DateTime.tryParse(user.createdAt);
  },
);

/// An account made within this time counts as new.
const kWebSetupNewAccount = Duration(minutes: 15);

/// The country's best players and the world's, or those a search finds.
final webSetupPlayersProvider = FutureProvider.autoDispose
    .family<List<WebSetupPlayer>, ({String country, String query})>((
      ref,
      ask,
    ) async {
      final query = ask.query.trim();
      if (query.isNotEmpty) {
        final found = await ref
            .read(chessPlayerRepositoryProvider)
            .searchPlayersByNameOrTitle(query: query, limit: 30);
        // Part of the search failed, so nobody found is not "no such player".
        if (found.players.isEmpty && !found.complete) {
          throw StateError('Player search did not finish');
        }
        return [
          for (final player in found.players)
            if (WebSetupPlayer.fromRow({
                  'fideId': player.fideid,
                  'name': player.name,
                  'title': player.title,
                  'rating': player.rating,
                  'fed': player.country,
                })
                case final player?)
              player,
        ];
      }
      final rows = await PlayersRepository().fetchOnboardingPlayers(
        countryCode: ask.country,
        countryLimit: 10,
        globalLimit: 20,
      );
      return [
        for (final row in rows)
          if (WebSetupPlayer.fromRow(row) case final player?) player,
      ];
    });

/// The country already on the signed-in account.
final webSetupOwnCountryProvider = Provider<Future<String?> Function()>(
  (ref) => () => ref.read(countryManRepository).getSavedCountryMan(),
);

enum WebSetupSaved {
  all,

  /// The account already follows as many players as it may.
  full,

  failed,
}

/// Saves the picks to the signed-in account. [fresh] is a reader who has just
/// signed in with them: an account that already has a country keeps its own.
Future<WebSetupSaved> saveWebSetup(
  T Function<T>(ProviderListenable<T>) read,
  WebSetupPicks picks, {
  bool fresh = false,
}) async {
  final country = picks.country;
  if (country != null) {
    String? own;
    var known = true;
    if (fresh) {
      try {
        own = await read(webSetupOwnCountryProvider)();
      } catch (_) {
        // It may have one: leave it alone, and still save the players.
        known = false;
      }
    }
    if (known && own == null) {
      read(countryDropdownProvider.notifier).selectCountry(country);
    }
  }
  final favorites = read(favoritePlayersProviderNew.notifier);
  // The last one added leads Favorites, so the first pick goes last.
  for (final player in picks.players.reversed) {
    try {
      await favorites.addFavorite(
        fideId: player.fideId,
        playerName: player.name,
        countryCode: player.federation,
        rating: player.rating,
        title: player.title,
      );
    } on FavoriteLimitExceededException {
      return WebSetupSaved.full;
    } catch (error) {
      debugPrint('[WebSetup] Could not save a player: $error');
      return WebSetupSaved.failed;
    }
  }
  return WebSetupSaved.all;
}
