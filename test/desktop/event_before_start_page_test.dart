import 'dart:async';
import 'dart:convert';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/model/about_tour_model.dart';
import 'package:chessever/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/world_rapid_blitz_2026.dart';

const _groupId = 'fide_world_rapid_blitz_championships_2026';
const _slug = 'fide-world-rapid-blitz-2026';

/// Some days before the first round, whenever this runs.
final _shift = worldRapidBlitzMorningShift();

final _broadcast = GroupBroadcast(
  id: _groupId,
  createdAt: DateTime(2026),
  name: kWorldRapidBlitzName,
  search: const [],
);

class _Groups implements GroupBroadcastRepository {
  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async => _broadcast;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

/// The website's own answer for one tab of the event.
Map<String, dynamic> _details(
  String? section,
  String state,
  bool program,
  String? start,
) => {
  'card': {
    'slug': _slug,
    // The website's own title, spelled unlike the broadcast's.
    'title': 'FIDE World Rapid and Blitz Championships 2026',
    'state': state,
    'start': start,
    'location': 'Istanbul',
  },
  'sections': ['about', 'games', 'schedule'],
  'initialSection': 'about',
  'tour': 'rapid-open-1-30',
  'tours': [
    for (final model in worldRapidBlitzCategories(shift: _shift))
      {'id': model.tour.id, 'slug': model.tour.id, 'title': model.tour.name},
  ],
  'entries': [
    if (section != 'schedule')
      {'title': 'Event overview', 'description': 'Rapid, then blitz.'}
    else if (program)
      {
        'title': 'Opening ceremony',
        'group': 'schedule',
        'cells': ['Dec 26', '13:00', 'Opening ceremony'],
      }
    else
      {
        'title': 'Website round row',
        'group': 'schedule',
        'round': 'r1',
        'cells': ['2026-12-26', '11:05 UTC', 'Website round row'],
      },
  ],
};

Future<_Rounds> _openEvent(
  WidgetTester tester, {
  String path = '',
  String state = 'upcoming',
  bool program = false,
  Future<void>? answer,
  bool untimed = false,
  String? start,
}) async {
  tester.view.physicalSize = const Size(1280, 900) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final rounds = _Rounds(answer: answer, untimed: untimed);
  final container = ProviderContainer(
    overrides: [
      desktopEventsReaderProvider.overrideWithValue(
        DesktopEventsReader(
          MockClient(
            (request) async => http.Response.bytes(
              utf8.encode(
                jsonEncode(
                  _details(
                    request.url.queryParameters['section'],
                    state,
                    program,
                    start,
                  ),
                ),
              ),
              200,
            ),
          ),
        ),
      ),
      groupBroadcastRepositoryProvider.overrideWithValue(_Groups()),
      tourRepositoryProvider.overrideWithValue(_Tours()),
      roundRepositoryProvider.overrideWithValue(rounds),
      favoriteEventsProvider.overrideWith(_NoStars.new),
      liveRoundsIdProvider.overrideWith((_) => Stream.value(const <String>[])),
    ],
  );
  addTearDown(container.dispose);
  final tabId = openEventLocation(
    container,
    parseEventLocation(Uri.parse('/events/$_slug$path'))!,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: Scaffold(body: DesktopEventDetailPane(tabId: tabId)),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull);
  return rounds;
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
  testWidgets('About of an upcoming event counts down to its first round', (
    tester,
  ) async {
    await _openEvent(tester);
    expect(find.byType(EventStartStrip), findsOneWidget);
    expect(find.text('Round 1 starts'), findsOneWidget);
    expect(find.text('Star event'), findsOneWidget);
    expect(find.text('Rapid, then blitz.'), findsOneWidget);
    expect(find.byType(EventScheduleList), findsNothing);
    await _close(tester);
  });

  testWidgets('Schedule lists the days of play in place of one section', (
    tester,
  ) async {
    await _openEvent(tester, path: '/schedule');
    expect(find.byType(EventScheduleList), findsOneWidget);
    expect(find.text('Rounds 14–19, finals'), findsOneWidget);
    expect(find.text('Website round row'), findsNothing);
    // The header's own picker says which section is chosen.
    expect(find.text('Rapid | Open | Boards 1-30'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('Schedule keeps the program the organizer published', (
    tester,
  ) async {
    await _openEvent(tester, path: '/schedule', program: true);
    expect(find.byType(EventScheduleList), findsOneWidget);
    expect(find.text('Organizer’s program'), findsOneWidget);
    expect(find.text('Opening ceremony'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('Schedule keeps the rows it has until the days are read', (
    tester,
  ) async {
    final answer = Completer<void>();
    await _openEvent(tester, path: '/schedule', answer: answer.future);
    expect(find.text('Website round row'), findsOneWidget);
    answer.complete();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Website round row'), findsNothing);
    expect(find.byType(EventScheduleList), findsOneWidget);
    await _close(tester);
  });

  testWidgets('Schedule keeps its rows while a round has no time', (
    tester,
  ) async {
    await _openEvent(tester, path: '/schedule', untimed: true);
    expect(find.text('Website round row'), findsOneWidget);
    expect(find.byType(EventScheduleList), findsNothing);
    await _close(tester);
  });

  testWidgets('an event between rounds that the website calls upcoming asks '
      'for no plan', (tester) async {
    for (final path in ['', '/schedule']) {
      final rounds = await _openEvent(
        tester,
        path: path,
        start: '2020-12-12T10:45:00.000Z',
      );
      expect(find.byType(EventStartPlaceholder), findsNothing);
      expect(find.byType(EventStartStrip), findsNothing);
      expect(find.byType(EventScheduleList), findsNothing);
      expect(rounds.requests, 0);
      await _close(tester);
    }
  });

  testWidgets('an event under way keeps its pages and asks for no plan', (
    tester,
  ) async {
    final rounds = await _openEvent(tester, path: '/schedule', state: 'live');
    expect(find.byType(EventScheduleList), findsNothing);
    expect(find.text('Website round row'), findsOneWidget);
    expect(rounds.requests, 0);
    await _close(tester);
  });

  group('the event open in Games', () {
    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      int games = 0,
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
          gamesTourGroupedProvider.overrideWith(
            (ref) => GroupedGamesData(
              filteredRounds: const [],
              gamesByRound: const {},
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
              allGames: const <GamesTourModel>[],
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

    testWidgets('shows the plan, and a search still says it found nothing', (
      tester,
    ) async {
      await pump(
        tester,
        const TournamentGamesView(tabId: 'tab', tournamentId: _groupId),
      );
      expect(find.byType(EventBeforeStartView), findsOneWidget);
      expect(find.text('Rounds 1–4'), findsOneWidget);
      expect(find.text('Pairings not published yet'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'Carlsen');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(EventBeforeStartView), findsNothing);
      expect(find.text('Clear search'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('games that are out keep the page they had', (tester) async {
      await pump(
        tester,
        const TournamentGamesView(tabId: 'tab', tournamentId: _groupId),
        games: 4,
      );
      expect(find.byType(EventBeforeStartView), findsNothing);
      expect(find.text('Pairings not published yet'), findsOneWidget);
      await _close(tester);
    });

    const view = TournamentGamesView(tabId: 'tab', tournamentId: _groupId);

    testWidgets('a group in play before its planned start has no countdown', (
      tester,
    ) async {
      await pump(tester, view, live: ['rapid-women']);
      expect(find.byType(EventBeforeStartView), findsNothing);
      expect(find.text('Pairings not published yet'), findsOneWidget);
      await _close(tester);
    });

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

    testWidgets('names every section of the picker apart', (tester) async {
      await pump(tester, const Center(child: TournamentCategorySwitcher()));
      expect(find.text('Rapid | Women'), findsOneWidget);
      await tester.tap(find.text('Rapid | Women'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Women'), findsNothing);
      expect(find.text('Blitz | Stage 1 | Women'), findsOneWidget);
      expect(find.text('Rapid | Open | Boards 31+'), findsOneWidget);
      await _close(tester);
    });
  });
}
