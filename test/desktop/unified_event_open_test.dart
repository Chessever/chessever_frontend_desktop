import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/shell/command_palette.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/widgets/search/search_result_model.dart';

/// One event, one view. A Home card (For You, Current, Past) and a global
/// search row for the same event must land on the same Events page tab with
/// the same address, even when the search row carries only part of the
/// event.
void main() {
  // What Home's For You / Current / Past lists hold for the event.
  final homeCard = GroupEventCardModel(
    id: 'event-1',
    title: '12th Serbian Cup',
    dates: 'May 21 - 24, 2026',
    maxAvgElo: 2351,
    timeUntilStart: 'Ongoing',
    tourEventCategory: TourEventCategory.ongoing,
    timeControl: 'Standard',
    endDate: DateTime.utc(2026, 5, 24),
    startDate: DateTime.utc(2026, 5, 21),
    location: 'Belgrade',
  );

  // What a search index row may hold: the id and the title, nothing else.
  const searchRow = GroupEventCardModel(
    id: 'event-1',
    title: '12th Serbian Cup',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.upcoming,
    timeControl: '',
    endDate: null,
    startDate: null,
  );

  testWidgets(
    'global search opens the same Events page as a Home card, from partial data',
    (tester) async {
      final fromCard = await _openFromHomeCard(tester, homeCard);
      final fromSearch = await _openFromGlobalSearch(tester, searchRow);

      expect(fromCard.kind, TabKind.eventDetail);
      expect(fromSearch.kind, TabKind.eventDetail);
      expect(fromCard.path, '/events/serbian-cup/games');
      expect(fromSearch.path, fromCard.path);
      expect(fromSearch.location, fromCard.location);
      expect(fromSearch.primaryTour, fromCard.primaryTour);
      expect(fromSearch.primaryTour, 'tour-1');
      // The broadcast workspace is never shown on either path, not even
      // for a frame while the address resolves.
      expect(fromCard.tournamentDetailTabs, 0);
      expect(fromSearch.tournamentDetailTabs, 0);
      expect(fromCard.visited, [TabKind.eventDetail]);
      expect(fromSearch.visited, [TabKind.eventDetail]);
    },
  );

  testWidgets(
    'a search row with full data opens the same Events page as a Home card',
    (tester) async {
      final fromCard = await _openFromHomeCard(tester, homeCard);
      final fromSearch = await _openFromGlobalSearch(tester, homeCard);

      expect(fromSearch.kind, TabKind.eventDetail);
      expect(fromSearch.path, fromCard.path);
      expect(fromSearch.location, fromCard.location);
      expect(fromSearch.visited, [TabKind.eventDetail]);
    },
  );

  testWidgets(
    'a new-tab open from partial data lands on the same Events page',
    (tester) async {
      final fromCard = await _openFromHomeCard(tester, homeCard);
      final inNewTab = await _openFromHomeCard(
        tester,
        searchRow,
        openInNewTab: true,
      );
      expect(inNewTab.kind, TabKind.eventDetail);
      expect(inNewTab.path, fromCard.path);
      expect(inNewTab.location, fromCard.location);
      expect(inNewTab.tournamentDetailTabs, 0);
      expect(inNewTab.visited, [TabKind.eventDetail]);
    },
  );

  testWidgets('Enter before the results land opens the player it names', (
    tester,
  ) async {
    final container = _container([
      supabaseCombinedSearchProvider.overrideWith(
        (_, _) async => EnhancedSearchResult(
          tournamentResults: [
            const SearchResult(
              tournament: searchRow,
              score: 200,
              matchedText: 'Carlsen, Magnus',
              type: SearchResultType.tournament,
            ),
          ],
          playerResults: [
            const SearchResult(
              tournament: searchRow,
              score: 90,
              matchedText: 'Carlsen, Magnus',
              type: SearchResultType.player,
              player: SearchPlayer(
                id: '1503014',
                name: 'Carlsen, Magnus',
                tournamentId: '',
                tournamentName: '',
                fideId: 1503014,
              ),
            ),
          ],
        ),
      ),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: CommandPalette(
            onSelectPane: (_) {},
            onAction: (_) {},
            onDismiss: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Carlsen');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(
      container.read(desktopTabsProvider).active?.kind,
      TabKind.playerProfile,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });
}

typedef _Opened =
    ({
      TabKind? kind,
      String path,
      EventLocation? location,
      String? primaryTour,
      int tournamentDetailTabs,
      List<TabKind?> visited,
    });

ProviderContainer _container([List<Override> extra = const []]) =>
    ProviderContainer(
      overrides: [
        ...extra,
        groupBroadcastRepositoryProvider.overrideWithValue(_PrimaryTour()),
        desktopEventsReaderProvider.overrideWithValue(
          DesktopEventsReader(
            MockClient((request) async {
              if (request.url.path.endsWith('/resolve')) {
                return http.Response(
                  '{"path":"/events/serbian-cup/games"}',
                  200,
                );
              }
              return http.Response('{}', 404);
            }),
          ),
        ),
      ],
    );

/// Every kind the active tab takes while the event opens, so a brief stop on
/// the broadcast workspace before the Events page cannot go unnoticed.
List<TabKind?> _recordKinds(ProviderContainer container) {
  final kinds = <TabKind?>[];
  final sub = container.listen(
    desktopTabsProvider.select((state) => state.active?.kind),
    (_, kind) => kinds.add(kind),
  );
  addTearDown(sub.close);
  return kinds;
}

_Opened _read(ProviderContainer container, List<TabKind?> visited) {
  final tabs = container.read(desktopTabsProvider);
  final active = tabs.active;
  return (
    kind: active?.kind,
    path: container.read(desktopWebLocationProvider),
    location:
        active == null
            ? null
            : container.read(eventLocationByTabProvider)[active.id],
    primaryTour:
        active == null
            ? null
            : container.read(eventPreviewByTabProvider)[active.id]?.primaryTour,
    tournamentDetailTabs:
        tabs.tabs.where((tab) => tab.kind == TabKind.tournamentDetail).length,
    visited: List.unmodifiable(visited),
  );
}

/// The call Home's event cards make (`TournamentsPane.openTournament`).
Future<_Opened> _openFromHomeCard(
  WidgetTester tester,
  GroupEventCardModel event, {
  bool openInNewTab = false,
}) async {
  final container = _container();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Consumer(
          builder:
              (context, ref, _) => TextButton(
                onPressed:
                    () => setActiveTournament(
                      ref,
                      event,
                      openInNewTab: openInNewTab,
                    ),
                child: const Text('Open card'),
              ),
        ),
      ),
    ),
  );
  final visited = _recordKinds(container);
  await tester.tap(find.text('Open card'));
  await tester.pump();
  expect(
    container.read(desktopTabsProvider).active?.kind,
    TabKind.eventDetail,
    reason: 'the Events page shows while the address resolves',
  );
  await tester.pumpAndSettle();
  final opened = _read(container, visited);
  await tester.pumpWidget(const SizedBox.shrink());
  return opened;
}

/// The real global search palette, picking the event's row.
Future<_Opened> _openFromGlobalSearch(
  WidgetTester tester,
  GroupEventCardModel event,
) async {
  final container = _container([
    supabaseCombinedSearchProvider.overrideWith(
      (_, _) async => EnhancedSearchResult(
        tournamentResults: [
          SearchResult(
            tournament: event,
            score: 90,
            matchedText: event.title,
            type: SearchResultType.tournament,
          ),
        ],
        playerResults: const [],
      ),
    ),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: CommandPalette(
          onSelectPane: (_) {},
          onAction: (_) {},
          onDismiss: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.enterText(find.byType(TextField), 'Serbian');
  await tester.pump(const Duration(milliseconds: 280));
  await tester.pumpAndSettle();
  final visited = _recordKinds(container);
  await tester.tap(find.text(event.title).first);
  await tester.pump();
  expect(
    container.read(desktopTabsProvider).active?.kind,
    TabKind.eventDetail,
    reason: 'search shows the Events page while the address resolves',
  );
  await tester.pumpAndSettle();
  final opened = _read(container, visited);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 350));
  return opened;
}

class _PrimaryTour implements GroupBroadcastRepository {
  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupId,
  ) async => (id: 'tour-1', slug: 'serbian-cup');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
