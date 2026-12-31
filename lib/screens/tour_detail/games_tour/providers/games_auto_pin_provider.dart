import 'dart:async';

import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/providers/auto_pin_preferences_provider.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/local_storage/auto_pin_preferences/auto_pin_preferences_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:country_code/country_code.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final autoPinLogicProvider = AutoDisposeProvider<_AutoPinLogController>(
  (ref) => _AutoPinLogController(ref),
);

/// Manual pins and overrides are stored under each source tour in the group.
/// A retained controller may outlive the selection that created it.
Set<String> pinGroupTourIds(TourDetailViewModel? detail, String tourId) {
  final group =
      detail?.tours
          .where((item) => item.tour.id == tourId)
          .firstOrNull
          ?.tour
          .groupBroadcastId;
  return {
    tourId,
    if (detail != null && group != null && group.isNotEmpty)
      for (final item in detail.tours)
        if (item.tour.groupBroadcastId == group) item.tour.id,
  };
}

/// A shared broadcast can contain independent sections. Only knockout stages
/// eligible for the round picker need their boards loaded for pins.
final pinSiblingStageIdsProvider = Provider.autoDispose
    .family<Set<String>, String>((ref, tourId) {
      final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
      if (detail == null || detail.aboutTourModel.id != tourId) return const {};
      final group = pinGroupTourIds(detail, tourId);
      if (group.length < 2 ||
          !ref.watch(
            knockoutTournamentStateProvider(
              tourId,
            ).select((state) => state.isKnockout),
          )) {
        return const {};
      }
      final selected =
          detail.tours.where((item) => item.tour.id == tourId).firstOrNull;
      if (selected == null) return const {};
      return {
        for (final item in detail.tours)
          if (item.tour.id != tourId &&
              group.contains(item.tour.id) &&
              isKnockoutStageOfSection(selected.tour, item.tour))
            item.tour.id,
      };
    });

class _AutoPinLogController {
  _AutoPinLogController(this.ref);

  final Ref ref;

  AutoPinPreferencesRepository get _repo =>
      AutoPinPreferencesRepository(AppDatabase.instance);

  String? get _userId => ref.read(currentUserProvider)?.id;

  Future<(bool, List<String>)> getAutoPinnedGames(String tourId) async {
    final shouldHidePin = await _repo.getTournamentAutoPinDisabled(
      tourId,
      _userId,
    );
    if (shouldHidePin) {
      return (true, <String>[]);
    }

    final prefs = await ref.read(autoPinPreferencesProvider.future);

    if (!prefs.favoritePlayersAutoPinEnabled &&
        !prefs.countrymenAutoPinEnabled) {
      return (false, <String>[]);
    }

    final gamesList = _getAllGamesIncludingStages(tourId);

    final allPinIds = <String>{};

    // Favorite players auto-pin
    if (prefs.favoritePlayersAutoPinEnabled) {
      final players = await ref.read(tournamentFavoritePlayersProvider.future);
      final favPlayers = gamesList
          .where((games) {
            return players.any(
                  (player) =>
                      player.name == games.whitePlayer.name &&
                      (player.countryCode.isEmpty ||
                          CountryCodeMatcher.matches(
                            games.whitePlayer.countryCode,
                            player.countryCode,
                          )),
                ) ||
                players.any(
                  (player) =>
                      player.name == games.blackPlayer.name &&
                      (player.countryCode.isEmpty ||
                          CountryCodeMatcher.matches(
                            games.blackPlayer.countryCode,
                            player.countryCode,
                          )),
                );
          })
          .map((e) => e.gameId);
      allPinIds.addAll(favPlayers);
    }

    // Countrymen auto-pin
    if (prefs.countrymenAutoPinEnabled) {
      final countryCode = await _resolveCountryCode();
      if (countryCode != null && countryCode.isNotEmpty) {
        final countryGames =
            gamesList
                .where((game) {
                  return CountryCodeMatcher.matches(
                        game.whitePlayer.countryCode,
                        countryCode,
                      ) ||
                      CountryCodeMatcher.matches(
                        game.blackPlayer.countryCode,
                        countryCode,
                      );
                })
                .map((e) => e.gameId)
                .toList();

        // Skip if every game matches (entire field is same country)
        if (countryGames.length < gamesList.length) {
          allPinIds.addAll(countryGames);
        }
      }
    }

    return (false, allPinIds.toList());
  }

  Future<String?> _resolveCountryCode() async {
    // Get country code directly from SQLite (fast, async)
    // This ensures auto-pin works even while Supabase is syncing
    final db = AppDatabase.instance;
    final cachedCountryCode = await db.getString('selected_country_code');

    if (cachedCountryCode != null && cachedCountryCode.isNotEmpty) {
      debugPrint('🎯 Auto-pin: Using cached country code: $cachedCountryCode');
      return cachedCountryCode;
    }

    // Fallback: wait for provider to load if no cache
    final countryAsync = ref.read(countryDropdownProvider);
    if (countryAsync.hasValue && countryAsync.value != null) {
      final countryCode = countryAsync.value!.countryCode;
      debugPrint('🎯 Auto-pin: Using provider country code: $countryCode');
      return countryCode;
    }

    // Wait up to 3 seconds for country to load
    debugPrint('⚠️ Auto-pin: Country not cached, waiting for provider...');
    var attempts = 0;
    while (attempts < 30) {
      await Future.delayed(const Duration(milliseconds: 100));
      final retry = ref.read(countryDropdownProvider);
      if (retry.hasValue && retry.value != null) {
        final countryCode = retry.value!.countryCode;
        debugPrint('🎯 Auto-pin: Provider loaded, using: $countryCode');
        return countryCode;
      }
      attempts++;
    }

    debugPrint('❌ Auto-pin: Country still not loaded after 3s');
    return null;
  }

  /// Collects games from the main tour AND all stages in multi-stage knockouts
  List<GamesTourModel> _getAllGamesIncludingStages(String tourId) {
    final allGames = <GamesTourModel>[];

    // Get games from the main/selected tour using the raw games provider
    final mainGamesRaw =
        ref.read(gamesTourProvider(tourId)).valueOrNull ?? const <Games>[];
    final mainGames =
        mainGamesRaw
            .map((game) {
              try {
                return GamesTourModel.fromGame(game);
              } catch (_) {
                return null;
              }
            })
            .whereType<GamesTourModel>()
            .toList();
    allGames.addAll(mainGames);

    final stages = ref.read(pinSiblingStageIdsProvider(tourId));
    if (stages.isEmpty) return allGames;

    // Collect games from ALL stages
    final stageGamesSet = <String>{}; // Track game IDs to avoid duplicates
    for (final game in mainGames) {
      stageGamesSet.add(game.gameId);
    }

    for (final stageTourId in stages) {
      final stageGamesRaw =
          ref.read(gamesTourProvider(stageTourId)).valueOrNull ??
          const <Games>[];
      for (final rawGame in stageGamesRaw) {
        final GamesTourModel game;
        try {
          game = GamesTourModel.fromGame(rawGame);
        } catch (_) {
          continue;
        }
        if (!stageGamesSet.contains(game.gameId)) {
          allGames.add(game);
          stageGamesSet.add(game.gameId);
        }
      }
    }

    debugPrint(
      '🎯 Auto-pin: Collected ${allGames.length} total games from all stages',
    );
    return allGames;
  }

  Future<void> enableAutoPin(String tourId) async {
    await _repo.setTournamentAutoPinDisabled(tourId, false, _userId);
  }

  Future<void> disableAutoPin(String tourId) async {
    await _repo.setTournamentAutoPinDisabled(tourId, true, _userId);
  }
}

class CountryCodeMatcher {
  static bool matches(String code1, String code2) {
    if (code1.isEmpty || code2.isEmpty) return false;

    final c1 = code1.toUpperCase().trim();
    final c2 = code2.toUpperCase().trim();

    if (c1 == c2) return true;

    final iso3_1 = _normalizeToIso3(c1);
    final iso3_2 = _normalizeToIso3(c2);
    if (iso3_1.isNotEmpty && iso3_1 == iso3_2) return true;

    final iso2_1 = _normalizeToIso2(c1);
    final iso2_2 = _normalizeToIso2(c2);
    if (iso2_1.isNotEmpty && iso2_1 == iso2_2) return true;

    // 4️⃣ Cross comparison (ISO2 of one vs ISO3 of another)
    if (iso2_1.isNotEmpty && iso2_1 == _normalizeToIso2(iso3_2)) return true;
    if (iso3_1.isNotEmpty && iso3_1 == _normalizeToIso3(iso2_2)) return true;

    return false;
  }

  static String _normalizeToIso3(String code) {
    final upper = code.toUpperCase().trim();

    if (upper.length == 3) return upper; // Already ISO3

    if (upper.length == 2) {
      try {
        final data = CountryCode.tryParse(upper);
        return data?.alpha3 ?? '';
      } catch (_) {
        return '';
      }
    }

    return '';
  }

  static String _normalizeToIso2(String code) {
    final upper = code.toUpperCase().trim();

    if (upper.length == 2) return upper; // Already ISO2

    if (upper.length == 3) {
      try {
        final data = CountryCode.tryParse(upper);
        return data?.alpha2 ?? '';
      } catch (_) {
        return '';
      }
    }

    return '';
  }
}
