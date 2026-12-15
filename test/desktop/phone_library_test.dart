import 'dart:io';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/state/my_likes_provider.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/my_databases_focus.dart';
import 'package:chessever/desktop/widgets/library/phone_library_heart.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/phone_screenshots.dart';

final _now = DateTime.utc(2026, 6, 14);
LibraryFolder _folder(
  String id,
  String title, {
  bool shared = false,
  bool group = false,
  String? parent,
}) => LibraryFolder(
  id: id,
  userId: 'reader',
  name: title,
  color: '#0FB4E5',
  icon: 'folder',
  orderIndex: 0,
  createdAt: _now,
  updatedAt: _now,
  isLikedGames: id == 'likes',
  parentId: parent,
  nodeType: group ? kLibraryNodeTypeFolder : kLibraryNodeTypeDatabase,
  isSubscribed: shared,
  ownerDisplayName: shared ? 'Alex Rivera' : null,
);

class _Repo extends LibraryRepository {
  @override
  Future<int> getAnalysisCountInFolder(String folderId) async =>
      switch (folderId) {
        'likes' => 4,
        'classics' => 5,
        'endgames' => 62,
        'games' => 113,
        _ => 12,
      };
  @override
  Future<List<LibraryFolder>> getSubscribedBooks() async => [
    _folder('shared', 'Model games', shared: true),
  ];
}

class _Registry extends StateNotifier<LocalLibraryRegistryState>
    implements LocalLibraryRegistryNotifier {
  _Registry()
    : super(
        LocalLibraryRegistryState(
          loaded: true,
          entries: [
            LocalLibraryEntry(
              path: '/test/Candidates.pgn',
              addedAt: _now,
              indexedAt: _now,
              gameCount: 56,
            ),
          ],
        ),
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Focus extends StateNotifier<MyDatabasesFocusState>
    implements MyDatabasesFocusNotifier {
  _Focus()
    : super(
        MyDatabasesFocusState(
          loaded: true,
          pinnedDatabaseKeys: {'cloud:classics'},
        ),
      );
  @override
  Future<void> recordSuccessfulOpen(String key, {DateTime? openedAt}) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 450));
  await t.pump(const Duration(milliseconds: 300));
}

Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is PhoneEventButton && w.label == label);
Future<ProviderContainer> _open(
  WidgetTester t, {
  Size size = const Size(390, 760),
  VoidCallback? onBack,
  bool offline = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(_Repo()),
        myLikesViewProvider.overrideWithValue(
          const AsyncValue.data(
            MyLikesData(
              sections: [],
              openableAnalyses: [],
              totalLiked: 0,
              visibleCount: 0,
              lockedCount: 0,
            ),
          ),
        ),
        myLikesTagCountsProvider.overrideWithValue(const {}),
        libraryCloudRevisionProvider.overrideWithValue((
          userId: "reader",
          revision: 0,
        )),
        libraryFoldersStreamProvider.overrideWith(
          (_) =>
              offline
                  ? Stream.error(StateError('offline'))
                  : Stream.value([
                    _folder('likes', 'Internal archive'),
                    _folder('classics', 'Classic games'),
                    _folder('games', 'My tournament games'),
                    _folder('endgames', 'Endgame studies'),
                    _folder('folder', 'Opening preparation', group: true),
                    _folder('spanish', 'Ruy Lopez', parent: 'folder'),
                    _folder('italian', 'Italian Game', parent: 'folder'),
                  ]),
        ),
        twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
        localLibraryRegistryProvider.overrideWith((_) => _Registry()),
        myDatabasesFocusProvider.overrideWith((_) => _Focus()),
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
                    onPane: (_) {},
                    onBotvinnik: () {},
                    onSearch: () {},
                    onProfile: ({onTodayOptions}) {},
                    child: const LibraryPane(),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await _settle(t);
  return ProviderScope.containerOf(
    t.element(find.byType(LibraryPane)),
    listen: false,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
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
  Future<void> capture(WidgetTester tester, String name) async {
    if (shots != null) {
      await capturePhoneShot(tester, shots, name);
    }
  }

  testWidgets(
    'One tap opens folders and databases, Back follows the folder hierarchy',
    (t) async {
      var backs = 0;
      final container = await _open(t, onBack: () => backs++);
      expect(find.byType(PhoneLibraryHeart), findsOneWidget);
      expect(find.text('Internal archive'), findsNothing);
      expect(find.text('My Likes'), findsOneWidget);
      expect(find.text('ChessEver Database'), findsOneWidget);
      expect(find.text('Ruy Lopez'), findsNothing);
      expect(find.text('Classic games'), findsOneWidget);
      await capture(t, 'library');
      await t.tap(find.text('Opening preparation'));
      await _settle(t);
      expect(find.text('Ruy Lopez'), findsOneWidget);
      expect(find.text('My Likes'), findsNothing);
      await capture(t, 'library-folder');
      await t.tap(_button('Back'));
      await _settle(t);
      expect(backs, 0);
      await t.tap(_button('Back'));
      expect(backs, 1);
      await t.tap(find.text('Classic games'));
      await _settle(t);
      final id = container.read(desktopTabsProvider).activeId;
      expect(
        container.read(databaseWorkspaceArgsByTabIdProvider)[id]?.folderId,
        'classics',
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Search finds a nested game database and clears on cancel', (
    t,
  ) async {
    await _open(t);
    await t.enterText(find.byType(TextField), 'Ruy');
    await _settle(t);
    expect(find.text('Ruy Lopez'), findsOneWidget);
    expect(find.text('ChessEver Database'), findsNothing);
    await capture(t, 'library-search');
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(find.text('ChessEver Database'), findsOneWidget);
    await t.tap(_button('Filter library'));
    await _settle(t);
    await capture(t, 'library-sources');
    await t.tap(find.text('Local'));
    await _settle(t);
    expect(find.text('My Likes'), findsNothing);
    expect(find.text('Classic games'), findsNothing);
    expect(find.textContaining('Candidates'), findsWidgets);
    await capture(t, 'library-local');
  });
  testWidgets(
    'Cloud keeps folders closed and search matches the displayed title',
    (t) async {
      await _open(t);
      await t.tap(_button('Filter library'));
      await _settle(t);
      await t.tap(find.text('Cloud'));
      await _settle(t);
      expect(find.text('Opening preparation'), findsOneWidget);
      expect(find.text('Ruy Lopez'), findsNothing);
      expect(find.textContaining('Candidates'), findsNothing);
      await capture(t, 'library-cloud');
      await t.enterText(find.byType(TextField), 'ChessEver Database');
      await _settle(t);
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && w.data == 'ChessEver Database',
        ),
        findsOneWidget,
      );
      expect(find.text('Classic games'), findsNothing);
    },
  );
  testWidgets('My Likes opened externally returns through the shell', (
    t,
  ) async {
    var backs = 0;
    final container = await _open(t, onBack: () => backs++);
    openLibraryDestination(container.read, kMyLikesDestinationId);
    await _settle(t);
    expect(find.byType(MyLikesView), findsOneWidget);
    await t.tap(_button('Back'));
    await _settle(t);
    expect(backs, 1);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Add, master information, and options preserve the existing commands',
    (t) async {
      await _open(t);
      await t.tap(_button('Add to library'));
      await _settle(t);
      for (final label in [
        'New database',
        'New folder',
        'Paste PGN',
        'Import chess files',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await capture(t, 'library-add');
      await t.tapAt(const Offset(200, 80));
      await _settle(t);
      await t.tap(_button('Database sources and preview'));
      await _settle(t);
      expect(find.text('TWIC'), findsOneWidget);
      await capture(t, 'library-info');
      await t.tapAt(const Offset(200, 80));
      await _settle(t);
      await t.tap(_button('Actions for Classic games'));
      await _settle(t);
      expect(find.text('Preview database'), findsOneWidget);
      await capture(t, 'library-actions');
    },
  );
  for (final size in [const Size(320, 568), const Size(740, 360)]) {
    testWidgets('Library and master destination fit $size', (t) async {
      final c = await _open(t, size: size);
      expect(t.takeException(), isNull);
      await t.tap(find.text('ChessEver Database'));
      await _settle(t);
      final id = c.read(desktopTabsProvider).activeId;
      expect(
        c.read(databaseWorkspaceArgsByTabIdProvider)[id]?.source,
        DatabaseWorkspaceSource.twic,
      );
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Personal likes returns to Library and Board opens a fresh board',
    (t) async {
      var backs = 0;
      final container = await _open(t, onBack: () => backs++);
      await t.tap(find.text('My Likes'));
      await _settle(t);
      expect(find.byType(MyLikesView), findsOneWidget);
      await t.tap(_button('Back'));
      await _settle(t);
      expect(backs, 0);
      expect(find.text('ChessEver Database'), findsOneWidget);
      await t.tap(_button('Open board'));
      await _settle(t);
      expect(container.read(desktopTabsProvider).active?.kind, TabKind.board);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Cloud failure keeps the system cards and a retry action', (
    t,
  ) async {
    await _open(t, offline: true);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('My Likes'), findsOneWidget);
    expect(find.text('ChessEver Database'), findsOneWidget);
  });
}
