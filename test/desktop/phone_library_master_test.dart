import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';

import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

class _Archive extends Fake implements GamebaseRepository {
  final queries = <String>[];
  final List<int> pages = [];
  int searches = 0;
  bool fail = false;
  bool paging = false;
  bool backedOut = false;

  static const players = [
    ('Carlsen, Magnus', 'NOR', 2831),
    ('Caruana, Fabiano', 'USA', 2792),
    ('Gukesh D', 'IND', 2783),
    ('Abdusattorov, Nodirbek', 'UZB', 2780),
    ('Nakamura, Hikaru', 'USA', 2802),
    ('Firouzja, Alireza', 'FRA', 2760),
  ];
  static const games = [
    (0, 1, '1-0', 'Norway Chess', 'C67'),
    (2, 3, '1/2-1/2', 'Tata Steel Masters', 'B12'),
    (4, 5, '1-0', 'Sinquefield Cup', 'E15'),
    (1, 4, '1/2-1/2', 'US Championship', 'A34'),
    (5, 0, '0-1', 'Grand Chess Tour', 'C42'),
    (2, 1, '0-1', 'Candidates Tournament', 'D43'),
    (3, 0, '1/2-1/2', 'Norway Chess', 'B90'),
  ];

  @override
  Future<GamebaseGlobalSearchResponse> globalSearch({
    required String query,
    List<String>? resources,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    queries.add(query);
    pages.add(pageNumber);
    if (fail) throw StateError('Offline');
    final rows = <GamebaseSearchResult>[];
    for (var i = 0; i < games.length; i++) {
      final (first, second, score, event, eco) = games[i];
      if (query.contains('Carlsen') && first != 0 && second != 0) continue;
      if (query.contains('event:') && !query.contains(event)) continue;
      if (query == 'missing') continue;
      final white = players[first], black = players[second];
      rows.add(
        GamebaseSearchResult(
          resource: 'game',
          id: 'game-$pageNumber-$i',
          score: 1,
          label: '${white.$1} - ${black.$1}',
          preview: {
            'white': white.$1,
            'black': black.$1,
            'whiteFed': white.$2,
            'blackFed': black.$2,
            'whiteTitle': 'GM',
            'blackTitle': 'GM',
            'whiteElo': white.$3,
            'blackElo': black.$3,
            'result': score,
            'eco': eco,
            'event': event,
            'date': '2026-06-0${7 - i}',
            'timeControl': 'CLASSICAL',
          },
        ),
      );
    }
    return GamebaseGlobalSearchResponse(
      status: 'success',
      results: rows,
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        totalCount: rows.length,
        totalCountIsEstimate: !query.contains('event:'),
        hasMoreValue: paging && pageNumber == 1,
      ),
    );
  }

  @override
  Future<GamebaseEventSearchResponse> searchEvents({
    required String query,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    searches++;
    return GamebaseEventSearchResponse(
      status: 'success',
      events:
          query == 'missing'
              ? const []
              : const [
                GamebaseEventSearchItem(
                  id: 'norway',
                  event: 'Norway Chess',
                  gameCount: 2,
                ),
                GamebaseEventSearchItem(
                  id: 'tour',
                  event: 'Grand Chess Tour',
                  gameCount: 1,
                ),
              ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        hasMoreValue: false,
      ),
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 320));
}

Future<_Archive> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 760),
  bool fail = false,
  bool paging = false,
}) async {
  final archive =
      _Archive()
        ..fail = fail
        ..paging = paging;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseWorkspaceArgsByTabIdProvider.overrideWith(
          (_) => const {'master': DatabaseWorkspaceArgs.twic()},
        ),
        gamebaseRepositoryProvider.overrideWithValue(archive),
        twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
        subscriptionProvider.overrideWith(
          (_) => FakeSubscription(SubscriptionState(isSubscribed: true)),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return RepaintBoundary(key: phoneShotKey, child: child!);
        },
        home: Scaffold(
          body: CompactWebLayout(
            enabled: true,
            child: PhoneWebActions(
              onBack: () => archive.backedOut = true,
              onProfile: ({onTodayOptions}) {},
              onBotvinnik: () {},
              onSearch: () {},
              onPane: (_) {},
              child: const DatabaseWorkspacePane(tabId: 'master'),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return archive;
}

void main() {
  setUpAll(loadPhoneFonts);
  final dir = Platform.environment['PHONE_SHOTS_DIR'];
  Future<void> shoot(WidgetTester tester, String name) async {
    if (dir != null) await capturePhoneShot(tester, dir, name);
  }

  Finder button(String label) =>
      find.byWidgetPredicate((w) => w is PhoneEventButton && w.label == label);

  testWidgets(
    'phone master searches the archive and scopes the board to the chosen event',
    (tester) async {
      final archive = await _pump(tester);
      expect(find.text('ChessEver Database'), findsOneWidget);
      expect(find.text('7.1M games'), findsOneWidget);
      expect(archive.searches, 0);
      await shoot(tester, 'master');
      await tester.enterText(find.byType(TextField), 'Carlsen');
      await tester.pump(const Duration(milliseconds: 150));
      expect(archive.queries, ['*']);
      await _settle(tester);
      expect(find.text('~3 games'), findsOneWidget);
      expect(archive.searches, 1);
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(3));
      await shoot(tester, 'master-search');
      await tester.tap(find.text('Norway Chess').first);
      await _settle(tester);
      expect(archive.queries.last, 'Carlsen event:"Norway Chess"');
      expect(find.text('2 games'), findsOneWidget);
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(2));
      await shoot(tester, 'master-event');

      final root = ProviderScope.containerOf(
        tester.element(find.byType(DatabaseWorkspacePane)),
      );
      await tester.tap(find.byType(PhoneLibraryGameCard).first);
      await _settle(tester);
      final board = root.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(board.accessContext?.feature, DesktopFeature.twic);
      expect(board.databaseGames.length, 2);
      // A later free session cannot open even a retained archive board.
      (root.read(subscriptionProvider.notifier) as FakeSubscription).set(
        SubscriptionState(),
      );
      await _settle(tester);
      expect(admitBoardGameOpen(root, board, interactive: false), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search, filters and held game actions keep a usable Back button',
    (tester) async {
      final archive = await _pump(tester);
      await tester.longPress(find.byType(PhoneLibraryGameCard).first);
      await _settle(tester);
      expect(find.text('Copy PGN'), findsOneWidget);
      expect(find.text('Share game'), findsOneWidget);
      await shoot(tester, 'master-actions');
      await tester.tapAt(const Offset(8, 50));
      await _settle(tester);
      await tester.tap(button('Filter games'));
      await _settle(tester);
      expect(find.text('Apply'), findsOneWidget);
      expect(find.text('Filter games'), findsOneWidget);
      await shoot(tester, 'master-filters');
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'missing');
      await _settle(tester);
      expect(find.text('No games found'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await _settle(tester);
      expect(find.text('7.1M games'), findsOneWidget);
      await tester.tap(button('Back'));
      await _settle(tester);
      expect(archive.backedOut, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow phone recovers failed archive and fetches the next page on scroll',
    (tester) async {
      final archive = await _pump(
        tester,
        size: const Size(320, 568),
        fail: true,
        paging: true,
      );
      expect(find.text('Retry'), findsOneWidget);
      archive.fail = false;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(find.byType(PhoneLibraryGameCard), findsWidgets);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -310));
      await _settle(tester);
      expect(archive.pages, contains(2));
      // The search and filter fold away with the header while the list
      // scrolls; the folded bar brings them back.
      await tester.tap(find.byKey(const ValueKey('discovery-reveal')));
      await _settle(tester);
      await tester.tap(button('Filter games'));
      await _settle(tester);
      await tester.tap(find.text('Rapid'));
      await tester.tap(find.text('Apply'));
      await _settle(tester);
      expect(find.byType(PhoneLibraryGameCard), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
