import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/library_auth_provider.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/collections_fakes.dart';

/// The cloud and ChessEver database workspaces fold their title and search
/// rows into a one-line bar while the games table scrolls, and open them
/// again at the table's top.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      anonKey: 'placeholder-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (_) async => throw StateError('No network in tests'),
      ),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  void desktopView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  CollapsingHeaderPhase phase(WidgetTester tester) =>
      CollapsingHeaderController.maybeOf(
        tester.element(find.byType(ListView).first),
      )!.phase;

  Future<void> scrollTableTo(WidgetTester tester, double pixels) async {
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      ),
    );
    scrollable.position.jumpTo(pixels);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  bool barShown(WidgetTester tester) =>
      find
          .byKey(const ValueKey('collapsed-header-reveal'))
          .hitTestable()
          .evaluate()
          .isNotEmpty;

  testWidgets('cloud database workspace folds its header while scrolling', (
    tester,
  ) async {
    desktopView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_SavedRows(80)),
          libraryFolderAuthenticatedUserIdProvider.overrideWithValue(
            'account-a',
          ),
          libraryCloudChangeStreamFactoryProvider.overrideWithValue(
            (_) => const Stream<void>.empty(),
          ),
          databaseWorkspaceArgsByTabIdProvider.overrideWith(
            (ref) => <String, DatabaseWorkspaceArgs>{
              'tab-1': const DatabaseWorkspaceArgs.folder(
                folderId: 'folder-mehmet',
                title: 'Mehmet prep',
                isSubscribed: false,
              ),
            },
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DatabaseWorkspacePane(tabId: 'tab-1')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(phase(tester), CollapsingHeaderPhase.expanded);
    expect(barShown(tester), isFalse);
    final openTop = tester.getTopLeft(find.byType(ListView).first).dy;

    await scrollTableTo(tester, 400);
    expect(phase(tester), CollapsingHeaderPhase.collapsed);
    expect(barShown(tester), isTrue);
    expect(
      find.byKey(const ValueKey('collapsed-header-search')).hitTestable(),
      findsOneWidget,
    );
    final foldedTop = tester.getTopLeft(find.byType(ListView).first).dy;
    expect(foldedTop, lessThan(openTop - 50));

    // The bar's search button brings the search field back, focused.
    await tester.tap(find.byKey(const ValueKey('collapsed-header-search')));
    await tester.pumpAndSettle();
    expect(phase(tester), CollapsingHeaderPhase.peeking);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'database-workspace-folder-search-folder-mehmet',
    );

    // Back at the top the header is open again.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await scrollTableTo(tester, 0);
    await tester.pumpAndSettle();
    expect(phase(tester), CollapsingHeaderPhase.expanded);
    expect(barShown(tester), isFalse);
  });

  testWidgets('ChessEver database workspace keeps Filters in its folded bar', (
    tester,
  ) async {
    desktopView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseWorkspaceArgsByTabIdProvider.overrideWith(
            (_) => const {'master': DatabaseWorkspaceArgs.twic()},
          ),
          gamebaseRepositoryProvider.overrideWithValue(_Archive()),
          twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
          subscriptionProvider.overrideWith(
            (_) => FakeSubscription(SubscriptionState(isSubscribed: true)),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DatabaseWorkspacePane(tabId: 'master')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(phase(tester), CollapsingHeaderPhase.expanded);

    await scrollTableTo(tester, 300);
    expect(phase(tester), CollapsingHeaderPhase.collapsed);
    expect(barShown(tester), isTrue);
    expect(find.text('Filters').hitTestable(), findsOneWidget);

    await scrollTableTo(tester, 0);
    await tester.pumpAndSettle();
    expect(phase(tester), CollapsingHeaderPhase.expanded);
  });
}

class _SavedRows extends LibraryRepository {
  _SavedRows(this.count);

  final int count;

  @override
  Future<List<SavedAnalysis>> getSavedAnalyses({
    String? folderId,
    bool? isFavorite,
  }) async => [for (var i = 0; i < count; i++) _game('game-$i')];
}

SavedAnalysis _game(String id) => SavedAnalysis(
  id: id,
  userId: 'account-a',
  folderId: 'folder-mehmet',
  title: '$id vs Opponent',
  chessGame: ChessGame(
    gameId: id,
    startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    metadata: const <String, dynamic>{
      'White': 'Alpha',
      'Black': 'Beta',
      'Result': '1-0',
    },
    mainline: const <ChessMove>[],
  ),
  analysisState: const <String, dynamic>{},
  variationComments: const <String, String>{},
  lastViewedPosition: 0,
  tags: const <String>[],
  isFavorite: false,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

class _Archive extends Fake implements GamebaseRepository {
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
    return GamebaseGlobalSearchResponse(
      status: 'success',
      results: [
        for (var i = 0; i < pageSize; i++)
          GamebaseSearchResult(
            resource: 'game',
            id: 'game-$pageNumber-$i',
            score: 1,
            label: 'White $i - Black $i',
            preview: {
              'white': 'White $pageNumber.$i',
              'black': 'Black $pageNumber.$i',
              'result': '1-0',
              'eco': 'C67',
              'event': 'Norway Chess',
              'date': '2026-06-01',
              'timeControl': 'CLASSICAL',
            },
          ),
      ],
      metadata: GamebasePaginationMetadata(
        pageNumber: pageNumber,
        pageSize: pageSize,
        totalCount: 60,
        hasMoreValue: pageNumber < 3,
      ),
    );
  }
}
