import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/my_databases_focus.dart';
import 'package:chessever/desktop/widgets/library/library_catalog_row.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/phone_screenshots.dart' show loadPhoneFonts, phoneShotKey;

final _date = DateTime.utc(2026, 10, 14);
const _prepPath = '/example/ManagedPlayer.pgn';

LibraryFolder _node(
  String id,
  String name, {
  String? parent,
  bool folder = false,
}) => LibraryFolder(
  id: id,
  name: name,
  userId: 'owner',
  parentId: parent,
  nodeType: folder ? kLibraryNodeTypeFolder : kLibraryNodeTypeDatabase,
  icon: folder ? 'folder' : 'database',
  color: '#0FB4E5',
  orderIndex: 0,
  createdAt: _date,
  updatedAt: _date,
);

class _Cloud extends Fake implements LibraryRepository {
  final previews = <String?>[];
  final countRequests = <String>[];

  @override
  Future<int> getAnalysisCountInFolder(String folderId) async {
    countRequests.add(folderId);
    return folderId == 'root' ? 1 : 0;
  }

  @override
  Future<List<SavedAnalysis>> getSavedAnalyses({
    String? folderId,
    bool? isFavorite,
  }) async {
    previews.add(folderId);
    if (folderId != 'root') return const [];
    return [
      SavedAnalysis(
        id: 'analysis',
        userId: 'owner',
        folderId: folderId,
        title: 'Training game',
        chessGame: ChessGame(
          gameId: 'sample',
          startingFen:
              'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
          metadata: const {
            'White': 'Miller',
            'Black': 'Wilson',
            'Result': '1-0',
          },
          mainline: const <ChessMove>[],
        ),
        analysisState: const {},
        variationComments: const {},
        lastViewedPosition: 0,
        tags: const [],
        isFavorite: false,
        createdAt: _date,
        updatedAt: _date,
      ),
    ];
  }
}

class _Local extends StateNotifier<LocalLibraryRegistryState>
    implements LocalLibraryRegistryNotifier {
  _Local()
    : super(
        LocalLibraryRegistryState(
          loaded: true,
          entries: [
            LocalLibraryEntry(
              path: '/example/Candidates.pgn',
              addedAt: _date,
              indexedAt: _date,
              gameCount: 56,
            ),
            LocalLibraryEntry(
              path: _prepPath,
              addedAt: _date,
              indexedAt: _date,
              playerWorkspaceSource: 'lichess',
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
          pinnedDatabaseKeys: {libraryLocalDatabasePinKey(_prepPath)},
          lastOpenedAtByItemKey: {
            libraryCloudDatabasePinKey('nested'): _date,
            libraryLocalDatabasePinKey(_prepPath): _date,
          },
        ),
      );

  @override
  Future<void> recordSuccessfulOpen(String key, {DateTime? openedAt}) async {
    state = state.copyWith(
      lastOpenedAtByItemKey: {
        ...state.lastOpenedAtByItemKey,
        key: openedAt ?? _date,
      },
    );
  }

  @override
  Future<void> toggleFolderExpanded(
    String folderKey, {
    bool defaultExpanded = false,
  }) async {
    final expanded = !(state.folderExpansion[folderKey] ?? defaultExpanded);
    state = state.copyWith(
      folderExpansion: {...state.folderExpansion, folderKey: expanded},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<_Cloud> _home(
  WidgetTester tester, {
  Size size = const Size(1440, 890),
}) async {
  final repo = _Cloud();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(repo),
        libraryCloudRevisionProvider.overrideWithValue((
          userId: 'owner',
          revision: 0,
        )),
        subscribedBooksProvider.overrideWith((_) async => const []),
        libraryFoldersStreamProvider.overrideWith(
          (_) => Stream.value([
            _node('students', 'Students', folder: true),
            _node('nested', 'Rapid prep', parent: 'students'),
            _node('root', 'Tournament games'),
            _node('mine', 'My Database', folder: true),
            _node('mine2', 'My games', parent: 'mine'),
          ]),
        ),
        twicDatabaseTotalGamesProvider.overrideWith((_) async => 7100000),
        localLibraryRegistryProvider.overrideWith((_) => _Local()),
        myDatabasesFocusProvider.overrideWith((_) => _Focus()),
      ],
      child: WidgetsApp(
        color: const Color(0xff141416),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        textStyle: const TextStyle(
          fontFamily: 'Geist',
          fontSize: 14,
          color: Color(0xfffafafa),
        ),
        pageRouteBuilder:
            <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return RepaintBoundary(
              key: phoneShotKey,
              child: const LibraryPane(),
            );
          },
        ),
      ),
    ),
  );
  await _settle(tester);
  return repo;
}

Finder _row(String name) => find.descendant(
  of: find.byType(LibraryCatalogRowFrame),
  matching: find.textContaining(name),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await loadPhoneFonts();
  });

  testWidgets(
    'Library opens at desktop and tablet width and finds a database',
    (tester) async {
      for (final size in const [Size(1280, 820), Size(768, 900)]) {
        await _home(tester, size: size);
        expect(tester.takeException(), isNull, reason: '$size');
      }
      await tester.enterText(find.byType(EditableText).first, 'rApId');
      await _settle(tester);
      expect(_row('Rapid prep'), findsOneWidget);
      expect(_row('Tournament games'), findsNothing);
    },
  );
}
