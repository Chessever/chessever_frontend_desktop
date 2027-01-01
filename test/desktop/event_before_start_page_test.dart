import 'dart:async';

import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/events/what_to_watch_games.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../support/world_rapid_blitz_2026.dart';

const _groupId = 'fide_world_rapid_blitz_championships_2026';

/// Some days before the first round, whenever this runs.
final _shift = worldRapidBlitzMorningShift();

final _broadcast = GroupBroadcast(
  id: _groupId,
  createdAt: DateTime(2026),
  name: kWorldRapidBlitzName,
  search: const [],
);

class _Tours implements TourRepository {
  _Tours({Duration? shift}) : shift = shift ?? _shift;

  final Duration shift;

  @override
  Future<List<Tour>> getTourByGroupId(String groupId) async => [
    for (final model in worldRapidBlitzCategories(shift: shift)) model.tour,
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rounds implements RoundRepository {
  _Rounds({this.answer, this.untimed = false, Duration? shift})
    : shift = shift ?? _shift;

  /// Adds a round the organizer has not timed yet.
  final bool untimed;

  final Duration shift;

  /// Holds the rounds back until it completes.
  final Future<void>? answer;
  int requests = 0;

  @override
  Future<Map<String, List<Round>>> getRoundsByTourIds(List<String> ids) async {
    requests++;
    await answer;
    final rounds = worldRapidBlitzRounds(shift: shift);
    if (!untimed) return rounds;
    return {
      ...rounds,
      'rapid-open-1-30': [
        ...rounds['rapid-open-1-30']!,
        Round(
          id: 'untimed',
          slug: 'round-14',
          tourId: 'rapid-open-1-30',
          tourSlug: 'slug',
          name: 'Round 14',
          createdAt: DateTime(1970),
          url: '',
        ),
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoStars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _NoStore implements CombinedTournamentStore {
  @override
  Future<bool?> read(String eventId) async => false;
  @override
  Future<void> write(String eventId, bool selected) async {}
}

class _Screen extends GamesTourScreenProvider {
  _Screen(Ref ref) : super.loading(ref: ref) {
    state = AsyncData(
      GamesScreenModel(
        gamesTourModels: [],
        pinnedGamedIs: [],
        isSearchMode: false,
      ),
    );
  }
}

class _Rows extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _Rows(List<Games> games) : super(AsyncData(games));
  @override
  bool get isCatalogComplete => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Board extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(showEvaluationBar: false);
}

class _Engine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false);
}

Future<void> _close(WidgetTester tester) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  // Its shared clock runs until the last reader has gone.
  container.dispose();
  await tester.pump(const Duration(seconds: 30));
}

void main() {
  group('the event open in Games', () {
    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      int games = 0,
      List<Games> played = const [],
      Duration? sinceStart,
      List<String> live = const [],
      DateTime? firstRound,
      _Rounds? rounds,
    }) async {
      tester.view.physicalSize = const Size(1280, 900) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final shift =
          sinceStart == null
              ? _shift
              : DateTime.now()
                  .toUtc()
                  .subtract(sinceStart)
                  .difference(DateTime.utc(2026, 12, 26, 11, 5));
      final categories = worldRapidBlitzCategories(shift: shift);
      final container = ProviderContainer(
        overrides: [
          selectedBroadcastModelProvider.overrideWith((ref) => _broadcast),
          combinedTournamentStoreProvider.overrideWithValue(_NoStore()),
          tourRepositoryProvider.overrideWithValue(_Tours(shift: shift)),
          roundRepositoryProvider.overrideWithValue(
            rounds ?? _Rounds(shift: shift),
          ),
          favoriteEventsProvider.overrideWith(_NoStars.new),
          liveTourIdProvider.overrideWith((_) => Stream.value(const [])),
          liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
          boardSettingsProviderNew.overrideWith(_Board.new),
          engineSettingsProviderNew.overrideWith(_Engine.new),
          gamesTourScreenProvider.overrideWith((ref) => _Screen(ref)),
          watchReaderProvider.overrideWithValue(const WatchReader()),
          if (played.isNotEmpty)
            gamesTourProvider.overrideWith(
              (ref, tourId) => _Rows([
                for (final game in played)
                  if (game.tourId == tourId) game,
              ]),
            ),
          gamesTourGroupedProvider.overrideWith(
            (ref) => GroupedGamesData(
              filteredRounds: [
                if (played.isNotEmpty)
                  GamesAppBarModel(
                    id: 'r1',
                    name: 'Round 1',
                    startsAt: DateTime.now(),
                    roundStatus: RoundStatus.completed,
                  ),
              ],
              gamesByRound: {
                if (played.isNotEmpty)
                  'r1': [for (final g in played) GamesTourModel.fromGame(g)],
              },
              isKnockoutTournament: false,
              isMultiStageKnockout: false,
              isLoading: false,
              rounds: [
                GamesAppBarModel(
                  id: 'r1',
                  name: 'Round 1',
                  startsAt: firstRound ?? categories.first.tour.dates.first,
                  roundStatus: RoundStatus.upcoming,
                ),
              ],
              allGames: [for (final g in played) GamesTourModel.fromGame(g)],
              providerGameCount: games,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(tourDetailScreenProvider.notifier)
          .setDataState(
            TourDetailViewModel(
              aboutTourModel: AboutTourModel.fromTour(
                categories
                    .firstWhere((model) => model.tour.id == 'rapid-women')
                    .tour,
              ),
              liveTourIds: live,
              tours: categories,
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            home: Scaffold(body: child),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
    }

    const view = TournamentGamesView(tabId: 'tab', tournamentId: _groupId);

    testWidgets('waits for a first round later than the date', (tester) async {
      final firstRound = DateTime.now().add(const Duration(hours: 2));
      await pump(
        tester,
        view,
        sinceStart: const Duration(hours: 3),
        firstRound: firstRound,
        rounds: _Rounds(
          shift: firstRound.toUtc().difference(
            DateTime.utc(2026, 12, 26, 11, 5),
          ),
        ),
      );
      expect(find.byType(EventBeforeStartView), findsOneWidget);
      expect(find.text('Round 1 starts'), findsOneWidget);
      expect(find.text('Starting now'), findsNothing);
      await _close(tester);
    });

    testWidgets('a chess.com event shows chess.com ratings on its cards', (
      tester,
    ) async {
      // 3+0 Thursday, 31 December 2026: the page has the id of the whole
      // event, the ratings belong to the section that is open.
      await pump(
        tester,
        view,
        played: [
          Games.fromJson({
            'id': 'chess.com:191473855729',
            'round_id': 'r1',
            'round_slug': 'round-1',
            'tour_id': 'rapid-women',
            'tour_slug': 'rapid-women',
            'status': '1-0',
            'last_move': 'e2e4',
            'players': [
              for (final (name, id, fide, online) in [
                ('Nakamura, Hikaru', 2016192, 2800, 3415),
                ('Alappatt, Steve Paul', 30902754, 2111, 2730),
              ])
                {
                  'name': name,
                  'fideId': id,
                  'rating': fide,
                  'onlineRating': online,
                },
            ],
          }),
        ],
      );
      expect(find.textContaining('3415'), findsOneWidget);
      expect(find.textContaining('2730'), findsOneWidget);
      expect(find.textContaining('2800'), findsNothing);
      await _close(tester);
    });

    testWidgets('a moved start reads the rounds again', (tester) async {
      final rounds = _Rounds();
      await pump(tester, view, rounds: rounds);
      expect(rounds.requests, 1);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EventBeforeStartView)),
      );
      final moved = worldRapidBlitzCategories(
        shift: _shift + const Duration(days: 1),
      );
      container
          .read(tourDetailScreenProvider.notifier)
          .setDataState(
            TourDetailViewModel(
              aboutTourModel: AboutTourModel.fromTour(
                moved
                    .firstWhere((model) => model.tour.id == 'rapid-women')
                    .tour,
              ),
              liveTourIds: const [],
              tours: moved,
            ),
          );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(rounds.requests, 2);
      await _close(tester);
    });

    testWidgets('a page left open stops waiting an hour after the start', (
      tester,
    ) async {
      // The page reads the real clock, so leave a busy machine time to open.
      const left = Duration(seconds: 8);
      final over = DateTime.now().add(left);
      await pump(
        tester,
        const TournamentGamesView(tabId: 'tab', tournamentId: _groupId),
        sinceStart: kEventStartGrace - left,
      );
      expect(find.text('Starting now'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(
          over.difference(DateTime.now()) + const Duration(milliseconds: 100),
        ),
      );
      await tester.pump(left);
      await tester.pump();
      expect(find.text('Starting now'), findsNothing);
      expect(find.text('Pairings not published yet'), findsOneWidget);
      await _close(tester);
    });
  });
}
