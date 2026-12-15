import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_admission.dart';
import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/library/library_cloud_rows.dart';
import 'package:chessever/desktop/widgets/library/phone_library_game_card.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/collections_fakes.dart';
import 'support/phone_screenshots.dart';

typedef _Player = (String, String, int);
const _carlsen = ('Magnus Carlsen', 'NOR', 2831);
const _caruana = ('Fabiano Caruana', 'USA', 2792);
const _gukesh = ('Gukesh Dommaraju', 'IND', 2783);
const _nakamura = ('Hikaru Nakamura', 'USA', 2802);

SavedAnalysis _game(
  int id,
  _Player white,
  _Player black,
  String event,
  String result,
  String eco,
  List<String> tags,
) {
  final date = DateTime.utc(2026, 6, 15 - id);
  return SavedAnalysis(
    id: 'game-$id',
    userId: 'account',
    folderId: 'games',
    title: '${white.$1} vs ${black.$1}',
    chessGame: ChessGame(
      gameId: 'game-$id',
      startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      metadata: {
        'White': white.$1,
        'WhiteFed': white.$2,
        'WhiteElo': white.$3,
        'WhiteTitle': 'GM',
        'Black': black.$1,
        'BlackFed': black.$2,
        'BlackElo': black.$3,
        'BlackTitle': 'GM',
        'Result': result,
        'ECO': eco,
        'Event': event,
        'Date': '2026.06.${15 - id}',
      },
      mainline: const <ChessMove>[],
    ),
    analysisState: const {},
    variationComments: const {},
    lastViewedPosition: 0,
    tags: tags,
    isFavorite: false,
    createdAt: date,
    updatedAt: date,
  );
}

class _Repository extends LibraryRepository {
  final games = [
    _game(1, _carlsen, _caruana, 'Norway Chess', '1-0', 'C67', [
      'Good Defense',
      'Endgame',
    ]),
    _game(2, _gukesh, _nakamura, 'Grand Chess Tour Rapid', '1/2-1/2', 'D37', [
      'Opening',
    ]),
    _game(3, _caruana, _nakamura, 'US Championship', '0-1', 'C44', [
      'Endgame',
      'Comeback',
    ]),
    _game(4, _carlsen, _gukesh, 'World Blitz Championship', '1-0', 'B90', [
      'Wild Game',
    ]),
    _game(5, _nakamura, _carlsen, 'Norway Chess', '0-1', 'A17', []),
  ];
  bool fail = false;
  @override
  Future<List<SavedAnalysis>> getSavedAnalyses({
    String? folderId,
    bool? isFavorite,
  }) async {
    if (fail) throw StateError('offline');
    return games;
  }

  @override
  Future<List<SavedAnalysis>> getSharedFolderAnalysesPaginated({
    required String folderId,
    int limit = 30,
    int offset = 0,
  }) async => games;
}

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is PhoneEventButton && widget.label == label,
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump(const Duration(milliseconds: 250));
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  _Repository? repository,
  bool subscribed = false,
  bool premium = true,
  Size size = const Size(390, 760),
  VoidCallback? onBack,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final data = repository ?? _Repository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(data),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(
            premium ? premiumSubscription : freeSubscription,
          ),
        ),
        desktopEntitlementProvider.overrideWithValue(
          const DesktopEntitlementSnapshot(accountId: 'account'),
        ),
        libraryFolderAuthenticatedUserIdProvider.overrideWithValue('account'),
        libraryCloudChangeStreamFactoryProvider.overrideWithValue(
          (_) => const Stream.empty(),
        ),
        libraryFoldersStreamProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        databaseWorkspaceArgsByTabIdProvider.overrideWith(
          (ref) => {
            'tab': DatabaseWorkspaceArgs.folder(
              folderId: 'games',
              title: 'Classic games',
              isSubscribed: subscribed,
            ),
          },
        ),
      ],
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: CompactWebLayout(
                  enabled: true,
                  child: PhoneWebActions(
                    onBack: onBack,
                    onBotvinnik: () {},
                    onPane: (_) {},
                    onProfile: ({onTodayOptions}) {},
                    onSearch: () {},
                    child: const DatabaseWorkspacePane(tabId: 'tab'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(DatabaseWorkspacePane)),
    listen: false,
  );
}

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
    await loadPhoneFonts();
  });
  tearDownAll(() => Supabase.instance.dispose());
  final shots = Platform.environment['PHONE_SHOTS_DIR'];

  testWidgets(
    'phone database combines tags and search, opens just the matching games',
    (tester) async {
      int backs = 0;
      final container = await _open(tester, onBack: () => backs++);
      expect(find.byType(PhoneLibraryGameCard), findsNWidgets(5));
      expect(find.text('5 games'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-games');
      }
      await tester.tap(_button('Back'));
      expect(backs, 1);
      await tester.tap(
        find.descendant(
          of: find.byType(PhoneLibraryTagFilter),
          matching: find.text('Endgame'),
        ),
      );
      await _settle(tester);
      expect(find.text('2 games'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-tag');
      }
      await tester.tap(find.bySemanticsLabel('Search classic games'));
      await _settle(tester);
      await tester.enterText(find.byType(EditableText), 'Magnus');
      await _settle(tester);
      expect(find.text('1 game'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-search');
      }
      await tester.enterText(find.byType(EditableText), 'none');
      await _settle(tester);
      expect(find.text('No matching games'), findsOneWidget);
      await tester.tap(_button('Close search'));
      await _settle(tester);
      expect(find.text('2 games'), findsOneWidget);
      await tester.tap(find.byKey(libraryDatabaseSavedRowKey('game-1')));
      await _settle(tester);
      final opened =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(opened.gameListSelectedId, 'game-1');
      expect(opened.databaseGames, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'holding a saved game offers existing cloud actions and never opens the board',
    (tester) async {
      final container = await _open(tester);
      await tester.longPress(find.byType(PhoneLibraryGameCard).first);
      await _settle(tester);
      expect(find.text('Delete game'), findsOneWidget);
      expect(find.text('Copy PGN'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-actions');
      }
      expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);
    },
  );

  testWidgets('read-only subscriptions cannot paste or delete', (tester) async {
    await _open(tester, subscribed: true);
    expect(_button('Add games'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Game actions').first);
    await _settle(tester);
    expect(find.text('Delete game'), findsNothing);
    expect(find.text('Paste games'), findsNothing);
    expect(find.text('Copy PGN'), findsOneWidget);
  });

  testWidgets('retry replaces the load error, and an empty list hides search', (
    tester,
  ) async {
    final repo = _Repository()..fail = true;
    await _open(tester, repository: repo);
    expect(find.text('Could not load this database'), findsOneWidget);
    repo.fail = false;
    repo.games.clear();
    await tester.tap(find.text('Retry'));
    await _settle(tester);
    expect(find.text('This database is empty'), findsOneWidget);
    expect(find.bySemanticsLabel('Search classic games'), findsNothing);
  });
  testWidgets(
    'the database menu, filters and search stay available on phones',
    (tester) async {
      await _open(tester);
      await tester.tap(_button('Database options'));
      await _settle(tester);
      expect(find.text('Sort by'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-menu');
      }
      await tester.tapAt(const Offset(12, 10));
      await _settle(tester);
      await tester.tap(_button('Filter games'));
      await _settle(tester);
      expect(find.text('Apply'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-filters');
      }
      await tester.tap(find.text('Apply'));
      await _settle(tester);
      await tester.tap(find.bySemanticsLabel('Search classic games'));
      await _settle(tester);
      await tester.enterText(find.byType(EditableText), 'Magnus');
      await _settle(tester);
      expect(find.text('3 games'), findsOneWidget);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'database-search-all');
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final premium in [true, false]) {
    testWidgets('structured filters respect Premium ($premium)', (
      tester,
    ) async {
      final container = await _open(tester, premium: premium);
      final surfaces = <String>[];
      addTearDown(
        registerDesktopPaywallPresenter(container, (
          decision, {
          context,
          resume,
          required surface,
        }) async {
          surfaces.add(surface);
          return false;
        }),
      );
      await tester.tap(_button('Filter games'));
      await _settle(tester);
      await tester.tap(find.text('1-0'));
      await _settle(tester);
      await tester.tap(find.text('Apply'));
      await _settle(tester);
      if (premium) {
        expect(surfaces, isEmpty);
        expect(find.text('2 games'), findsOneWidget);
        await tester.tap(find.text('Clear filters (1)'));
        await _settle(tester);
      } else {
        expect(surfaces, ['cloud_database_filter']);
        expect(find.text('Clear filters (1)'), findsNothing);
      }
      expect(find.text('5 games'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('database fits $size', (tester) async {
      await _open(tester, size: size);
      expect(find.byType(PhoneLibraryGameCard), findsWidgets);
      await tester.tap(_button('Filter games'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
