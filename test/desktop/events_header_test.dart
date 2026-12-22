import 'dart:async';

import 'package:chessever/widgets/search/search_result_model.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/desktop/widgets/player_search_failed_notice.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/desktop/panes/tournaments_pane.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/desktop/widgets/desktop_collection_cards.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/repository/favorites/models/favorite_player.dart';
import 'package:chessever/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _BotvinnikOff extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}

class _ForYou extends StateNotifier<ForYouState> implements ForYouNotifier {
  _ForYou() : super(const ForYouState(isLoading: true));

  void publish(ForYouState value) => state = value;

  @override
  Future<void> refreshIfStale({
    Duration maxAge = const Duration(minutes: 5),
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _FavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _BroadcastStorage extends GroupBroadcastLocalStorage {
  _BroadcastStorage({
    required super.ref,
    required super.category,
    required this.fetch,
  });
  final Future<List<GroupBroadcast>> Function() fetch;
  @override
  Future<List<GroupBroadcast>> fetchGroupBroadcasts() => fetch();
  @override
  Future<List<GroupBroadcast>> refresh() => fetch();
}

class _LiveFirstStore implements TournamentLiveFirstStore {
  @override
  Future<bool?> read() async => false;

  @override
  Future<void> write(bool value) async {}
}

void main() {
  test('broadcast format chips accept web time controls', () {
    expect(broadcastFormat('Standard'), 'standard');
    expect(broadcastFormat('classical'), 'standard');
    expect(broadcastFormat('90+30'), 'standard');
    expect(broadcastFormat('600+5'), 'rapid');
    expect(broadcastFormat('5 min'), 'blitz');
    expect(broadcastFormat('1+0'), isNull);
    expect(broadcastFormat(null), isNull);
  });

  test('Upcoming starts today UTC, falls back to end and respects pins', () {
    final today = DateTime.utc(2026, 12, 13);
    GroupBroadcast event(
      String id, {
      int? start,
      int? end,
      bool pinned = false,
    }) => GroupBroadcast(
      id: id,
      name: id,
      createdAt: today,
      search: const [],
      dateStart: start == null ? null : today.add(Duration(days: start)),
      dateEnd: end == null ? null : today.add(Duration(days: end)),
      pinnedAt: pinned ? today : null,
    );
    final cards = upcomingBroadcastCards([
      event('later', start: 3),
      event('old', start: -1, end: 2),
      event('fallback', end: 1),
      event('today', start: 0),
      event('unknown'),
      event('pinned', start: 4, pinned: true),
    ], today.add(const Duration(hours: 18)));
    expect(cards.map((c) => c.id), ['pinned', 'today', 'fallback', 'later']);
  });

  test(
    'Upcoming filters raw broadcast formats without adding live events',
    () async {
      final start = DateTime.now().toUtc().add(const Duration(days: 2));
      final container = ProviderContainer(
        overrides: [
          groupBroadcastLocalStorage.overrideWith(
            (ref, category) => _BroadcastStorage(
              ref: ref,
              category: category,
              fetch:
                  () async => [
                    for (final control in ['90+30', 'Rapid', 'Blitz'])
                      GroupBroadcast(
                        id: control,
                        name: control,
                        createdAt: start,
                        search: const [],
                        dateStart: start,
                        timeControl: control,
                      ),
                  ],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedGroupCategoryProvider.notifier).state =
          GroupEventCategory.upcoming;
      container
          .read(currentPastAppliedFilterProvider.notifier)
          .state = defaultFilterPopupState.copyWith(
        formatsAndStates: {'standard', 'rapid'},
      );
      final events = container.listen(groupEventScreenProvider, (_, _) {});
      await container.pump();
      expect(events.read().requireValue.map((card) => card.id), [
        '90+30',
        'Rapid',
      ]);
    },
  );

  setUpAll(() async {
    for (final entry
        in {
          FThemes.zinc.dark.typography.defaultFontFamily:
              'packages/forui/assets/fonts/inter/Inter-Regular.ttf',
          'Geist': 'assets/fonts/Geist-VariableFont_wght.ttf',
          'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
        }.entries) {
      final loader = FontLoader(entry.key)
        ..addFont(rootBundle.load(entry.value));
      await loader.load();
    }
  });

  testWidgets('a failed search offers a retry instead of "no matches"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const event = GroupEventCardModel(
      id: 'cup',
      title: 'Zzqx Cup',
      dates: 'Dec 3',
      maxAvgElo: 2600,
      timeUntilStart: '',
      tourEventCategory: TourEventCategory.completed,
      timeControl: 'Rapid',
      endDate: null,
      startDate: null,
    );
    var answer = const EnhancedSearchResult(
      tournamentResults: [],
      playerResults: [],
      playersFailed: true,
    );
    final container = ProviderContainer(
      overrides: [
        botvinnikEnabledProvider.overrideWith(_BotvinnikOff.new),
        forYouEventsProvider.overrideWith((_) => _ForYou()),
        liveGroupBroadcastIdsProvider.overrideWith(
          (_) => Stream.value(const <String>[]),
        ),
        tournamentLiveEventPrefetchProvider.overrideWith((_) {}),
        tournamentLiveFirstStoreProvider.overrideWithValue(_LiveFirstStore()),
        favoritePlayersProviderNew.overrideWith(_Favorites.new),
        favoriteEventsProvider.overrideWith(_FavoriteEvents.new),
        effectiveCountryProvider.overrideWithValue(const AsyncValue.loading()),
        desktopGlobalSearchQueryProvider.overrideWith((_) => 'zzqx'),
        supabaseCombinedSearchProvider.overrideWith((_, _) async => answer),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (_, child) => FTheme(data: FThemes.zinc.dark, child: child!),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const Scaffold(body: TournamentsPane(tabId: 'events'));
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text("Search didn't finish"), findsOneWidget);
    expect(find.textContaining('No matches'), findsNothing);

    // Events arrived, players did not: both are said.
    answer = const EnhancedSearchResult(
      tournamentResults: [
        SearchResult(
          tournament: event,
          score: 100,
          matchedText: 'Zzqx Cup',
          type: SearchResultType.tournament,
        ),
      ],
      playerResults: [],
      playersFailed: true,
    );
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Zzqx Cup'), findsOneWidget);
    expect(find.byType(PlayerSearchFailedNotice), findsOneWidget);

    answer = EnhancedSearchResult.empty();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PlayerSearchFailedNotice), findsNothing);
    expect(find.text('No matches for "zzqx"'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets(
    'collection header stays above toolbar across modes and feed states',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final forYou = _ForYou();
      var result = Completer<List<GroupBroadcast>>();
      final container = ProviderContainer(
        overrides: [
          botvinnikEnabledProvider.overrideWith(_BotvinnikOff.new),
          forYouEventsProvider.overrideWith((_) => forYou),
          groupBroadcastLocalStorage.overrideWith(
            (ref, category) => _BroadcastStorage(
              ref: ref,
              category: category,
              fetch: () => result.future,
            ),
          ),
          liveGroupBroadcastIdsProvider.overrideWith(
            (_) => Stream.value(const <String>[]),
          ),
          tournamentLiveEventPrefetchProvider.overrideWith((_) {}),
          tournamentLiveFirstStoreProvider.overrideWithValue(_LiveFirstStore()),
          favoritePlayersProviderNew.overrideWith(_Favorites.new),
          favoriteEventsProvider.overrideWith(_FavoriteEvents.new),
          effectiveCountryProvider.overrideWithValue(
            const AsyncValue.loading(),
          ),
        ],
      );
      addTearDown(container.dispose);
      // Keep the controlled notifier alive while Current/Past stop watching it.
      final forYouSubscription = container.listen(
        forYouEventsProvider,
        (_, _) {},
      );
      addTearDown(forYouSubscription.close);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
            ),
            builder:
                (_, child) => FTheme(data: FThemes.zinc.dark, child: child!),
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const Scaffold(
                  backgroundColor: kBackgroundColor,
                  body: TournamentsPane(tabId: 'events'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      final cards = find.byType(DesktopCollectionCards);
      final tabs = find.byType(DesktopSegmentedTabs<GroupEventCategory>);
      void expectHeader([Rect? original]) {
        expect(cards, findsOneWidget);
        final rect = tester.getRect(cards);
        expect(rect.bottom, lessThanOrEqualTo(tester.getTopLeft(tabs).dy));
        if (original != null) expect(rect, original);
        expect(tester.takeException(), isNull);
      }

      expectHeader();
      final headerRect = tester.getRect(cards);
      final headerElement = tester.element(cards);
      for (final category in ['Current', 'Upcoming', 'Past', 'For You']) {
        await tester.tap(find.text(category));
        await tester.pump(const Duration(milliseconds: 400));
        if (!result.isCompleted) {
          result.complete(const []);
          await tester.pump();
          await tester.pump();
        }
        if (category == 'Current') {
          expect(
            tester
                .widget<DesktopSegmentedTabs<GroupEventCategory>>(tabs)
                .tabs
                .map((t) => t.label),
            ['Past', 'Current', 'Upcoming'],
          );
          for (final label in ['Rapid', 'Classical']) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
          }
        }
        if (category == 'Upcoming' || category == 'Past') {
          expect(
            container.read(currentPastAppliedFilterProvider).formatsAndStates,
            {'rapid', 'standard'},
          );
          if (category == 'Upcoming') {
            expect(find.text('Live first'), findsNothing);
          }
          if (category == 'Past') {
            for (final label in ['Rapid', 'Classical']) {
              await tester.tap(find.text(label));
              await tester.pumpAndSettle();
            }
            expect(
              container.read(currentPastAppliedFilterProvider).formatsAndStates,
              isEmpty,
            );
          }
        }
        expectHeader(headerRect);
        expect(tester.element(cards), same(headerElement));
      }

      forYou.publish(const ForYouState(error: 'temporary feed error'));
      await tester.pump();
      expectHeader(headerRect);
      forYou.publish(const ForYouState(isLoading: false, hasMore: false));
      await tester.pump();
      expectHeader(headerRect);

      result = Completer<List<GroupBroadcast>>();
      await tester.tap(find.text('Current'));
      await tester.pump();
      result.completeError(StateError('temporary event error'));
      await tester.pump();
      await tester.pump();
      expectHeader(headerRect);

      result = Completer<List<GroupBroadcast>>()..complete(const []);
      container.invalidate(groupEventScreenProvider);
      await tester.pump();
      await tester.pump();
      expectHeader(headerRect);

      // A narrower pane wraps the Discovery grid; it still sits above the
      // toolbar with nothing overflowing.
      tester.view.physicalSize = const Size(900, 600);
      await tester.pump();
      expectHeader();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Discovery folds only for a list that still scrolls, unfolds at top',
    () {
      bool next(bool folded, double pixels, {double max = 2000}) =>
          nextDiscoveryFolded(
            folded: folded,
            pixels: pixels,
            minScrollExtent: 0,
            maxScrollExtent: max,
            foldRoom: 226,
          );
      // A small nudge keeps the grid; scrolling on folds it.
      expect(next(false, 10), isFalse);
      expect(next(false, 40), isTrue);
      // Folded stays folded until the very top.
      expect(next(true, 5), isTrue);
      expect(next(true, 0), isFalse);
      // A list that would fit once the grid folds never folds.
      expect(next(false, 120, max: 200), isFalse);
    },
  );
}
