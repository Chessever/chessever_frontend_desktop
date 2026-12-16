import 'dart:io';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/my_databases_focus.dart';
import 'package:chessever/desktop/widgets/desktop_header_icon_button.dart'
    as library_ui;
import 'package:chessever/desktop/widgets/library/library_catalog_row.dart';
import 'package:chessever/desktop/widgets/library/library_pinned_card.dart';
import 'package:chessever/l10n/app_localizations.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/phone_screenshots.dart'
    show capturePhoneShot, loadPhoneFonts, phoneShotKey;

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

Finder _source(String label) => find.text(label).first;

DatabaseWorkspaceArgs? _activeDatabase(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(LibraryPane)),
    listen: false,
  );
  final id = container.read(desktopTabsProvider).activeId;
  return container.read(databaseWorkspaceArgsByTabIdProvider)[id];
}

Finder _action(String tooltip) => find.byWidgetPredicate(
  (widget) =>
      widget is library_ui.DesktopHeaderIconButton && widget.message == tooltip,
);

bool _selected(WidgetTester tester, String tooltip) =>
    tester
        .widget<library_ui.DesktopHeaderIconButton>(_action(tooltip))
        .selected;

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

  testWidgets('Home lists nested databases without expanding a second tree', (
    tester,
  ) async {
    final repo = await _home(tester);
    expect(find.byType(LibraryPinnedCard), findsNWidgets(2));
    for (final label in [
      'Library Home',
      'Recent',
      'My Likes',
      'Pinned',
      'Databases',
    ]) {
      expect(find.text(label), findsWidgets);
    }
    expect(_row('Tournament games'), findsOneWidget);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(_row('Candidates.pgn'), findsOneWidget);
    expect(find.textContaining('ManagedPlayer'), findsNothing);
    expect(find.text('Students'), findsOneWidget);
    expect(repo.previews, isEmpty);

    await tester.tap(find.text('Students'));
    await _settle(tester);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(_row('Tournament games'), findsNothing);
    expect(_row('Candidates'), findsNothing);
    expect(repo.previews, isEmpty);
    expect(repo.countRequests.where((id) => id == 'nested'), hasLength(1));

    await tester.tap(_row('Rapid prep'));
    await _settle(tester);
    expect(_activeDatabase(tester)?.folderId, 'nested');
    expect(repo.previews, isEmpty);
    expect(_action('Close preview'), findsNothing);
    expect(find.text('No games yet'), findsNothing);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(_row('Tournament games'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'A click opens a workspace and leaves the catalog intact on resize',
    (tester) async {
      final repo = await _home(tester);
      tester.view.physicalSize = const Size(1830, 932);
      await _settle(tester);
      await tester.tap(_row('Tournament games'));
      await _settle(tester);
      expect(_activeDatabase(tester)?.folderId, 'root');
      expect(repo.previews, isEmpty);
      expect(find.textContaining('Miller'), findsNothing);
      expect(_action('Close preview'), findsNothing);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1024, 720);
      await _settle(tester);
      expect(_row('Tournament games'), findsOneWidget);
      expect(repo.previews, isEmpty);
      expect(_action('Close preview'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.byType(LibraryPinnedCard), findsNWidgets(2));
    },
  );

  testWidgets('Right-click shows actions without opening a database', (
    tester,
  ) async {
    final repo = await _home(tester);
    for (final name in ['Tournament games', 'Candidates.pgn']) {
      await tester.tap(_row(name), buttons: kSecondaryMouseButton);
      await _settle(tester);
      expect(find.text('Pin database'), findsOneWidget);
      expect(find.text('Preview database'), findsNothing);
      expect(_activeDatabase(tester), isNull);
      expect(repo.previews, isEmpty);
      await tester.tapAt(const Offset(8, 8));
      await _settle(tester);
      expect(find.text('Pin database'), findsNothing);
    }
    await tester.tap(_row('Candidates.pgn'));
    await _settle(tester);
    expect(_activeDatabase(tester)?.localPath, '/example/Candidates.pgn');
    expect(_action('Close preview'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Illustrated pins collapse and stay collapsed after a search', (
    tester,
  ) async {
    final repo = await _home(tester);
    final cards = find.byType(LibraryPinnedCard);
    expect(cards, findsNWidgets(2));
    expect(tester.getSize(cards.first).height, 96);
    expect(tester.getTopLeft(cards.first).dy, tester.getTopLeft(cards.last).dy);
    expect(
      find.descendant(of: cards, matching: find.text('Cloud database')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cards, matching: find.text('1 item')),
      findsOneWidget,
    );
    final expandedY = tester.getTopLeft(find.text('Databases')).dy;
    await tester.tap(find.text('Pinned'));
    await _settle(tester);
    expect(cards, findsNothing);
    expect(tester.getTopLeft(find.text('Databases')).dy, lessThan(expandedY));
    await tester.enterText(find.byType(EditableText), 'Rapid');
    await _settle(tester);
    expect(_row('Rapid prep'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '');
    await _settle(tester);
    expect(cards, findsNothing);
    await tester.tap(find.text('Pinned'));
    await _settle(tester);
    expect(cards, findsNWidgets(2));
    expect(tester.getTopLeft(find.text('Databases')).dy, expandedY);
    expect(repo.previews, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('The pinned master database opens its own workspace', (
    tester,
  ) async {
    await _home(tester);
    await tester.tap(
      find.byKey(const ValueKey('library-pin:cloud:$kTwicBookId')),
    );
    await _settle(tester);
    expect(_activeDatabase(tester)?.source, DatabaseWorkspaceSource.twic);
    expect(_action('Close preview'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('View icons can be activated from the keyboard', (tester) async {
    await _home(tester);
    Future<void> activate(String label, LogicalKeyboardKey key) async {
      final icon = find.descendant(
        of: _action(label),
        matching: find.byType(Icon),
      );
      Focus.of(tester.element(icon)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(key);
      await _settle(tester);
    }

    await activate('Grid view', LogicalKeyboardKey.enter);
    expect(_selected(tester, 'Grid view'), isTrue);
    await activate('List view', LogicalKeyboardKey.space);
    expect(_selected(tester, 'List view'), isTrue);
    await activate('Browse folders', LogicalKeyboardKey.enter);
    expect(_row('Students'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Grid view and pinned folders keep the same working catalog', (
    tester,
  ) async {
    final repo = await _home(tester);
    expect(_selected(tester, 'List view'), isTrue);
    expect(_selected(tester, 'Grid view'), isFalse);
    await tester.tap(_action('Grid view'));
    await _settle(tester);
    expect(_selected(tester, 'Grid view'), isTrue);
    expect(_selected(tester, 'List view'), isFalse);
    final tile = find.byKey(const ValueKey('library-tile:cloud:nested'));
    expect(tile, findsOneWidget);
    expect(_row('Rapid prep'), findsNothing);
    await tester.tap(tile);
    await _settle(tester);
    expect(_activeDatabase(tester)?.folderId, 'nested');
    expect(repo.previews, isEmpty);
    await tester.tap(_action('List view'));
    await _settle(tester);
    expect(_selected(tester, 'List view'), isTrue);
    expect(_selected(tester, 'Grid view'), isFalse);
    expect(_row('Rapid prep'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-pin:cloud:mine')));
    await _settle(tester);
    expect(_row('My games'), findsOneWidget);
    expect(_row('Rapid prep'), findsNothing);
    await tester.tap(_action('Back to parent'));
    await _settle(tester);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Column sorting, folder view and narrow windows keep controls accessible',
    (tester) async {
      await _home(tester);
      await tester.tap(find.text('Name'));
      await _settle(tester);
      expect(
        tester.getTopLeft(_row('Candidates')).dy,
        lessThan(tester.getTopLeft(_row('Rapid prep')).dy),
      );
      await tester.tap(find.text('Name'));
      await _settle(tester);
      expect(
        tester.getTopLeft(_row('Rapid prep')).dy,
        lessThan(tester.getTopLeft(_row('Candidates')).dy),
      );
      tester.view.physicalSize = const Size(1024, 720);
      await _settle(tester);
      expect(_selected(tester, 'Browse folders'), isFalse);
      final folderButton = tester.getCenter(_action('Browse folders'));
      await tester.tapAt(folderButton);
      await _settle(tester);
      expect(_selected(tester, 'Show all databases'), isTrue);
      expect(_row('Students'), findsOneWidget);
      expect(_row('Rapid prep'), findsNothing);
      expect(tester.getCenter(_action('Show all databases')), folderButton);
      await tester.tapAt(folderButton);
      await _settle(tester);
      expect(_selected(tester, 'Browse folders'), isFalse);
      expect(_row('Students'), findsNothing);
      expect(_row('Rapid prep'), findsOneWidget);
      expect(_action('Grid view').hitTestable(), findsOneWidget);
      expect(_action('List view').hitTestable(), findsOneWidget);
      await tester.tap(_row('Rapid prep'));
      await _settle(tester);
      expect(_activeDatabase(tester)?.folderId, 'nested');
      expect(_action('Close preview'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Search, storage filters and Recent select the right databases', (
    tester,
  ) async {
    await _home(tester);
    await tester.enterText(find.byType(EditableText), 'ManagedPlayer');
    await _settle(tester);
    expect(_row('ManagedPlayer'), findsNothing);
    expect(find.text('No matching databases'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'rApId');
    await _settle(tester);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(_row('Tournament games'), findsNothing);
    expect(_row('Candidates'), findsNothing);

    await tester.enterText(find.byType(EditableText), '');
    await _settle(tester);
    final headerY = tester.getTopLeft(find.text('Name')).dy;
    await tester.tap(_source('Local'));
    await _settle(tester);
    expect(find.text('Local databases'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Name')).dy, headerY);
    expect(_row('Local'), findsOneWidget);
    expect(_row('Cloud'), findsNothing);
    expect(_row('Candidates'), findsOneWidget);
    expect(_row('Rapid prep'), findsNothing);
    expect(find.textContaining('ManagedPlayer'), findsNothing);

    await tester.tap(_source('Cloud'));
    await _settle(tester);
    expect(find.text('Cloud databases'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Name')).dy, headerY);
    expect(_row('Local'), findsNothing);
    expect(_row('Cloud'), findsWidgets);
    expect(_row('Candidates.pgn'), findsNothing);
    expect(_row('Tournament games'), findsOneWidget);
    expect(_row('Rapid prep'), findsOneWidget);

    await tester.tap(_source('All'));
    await _settle(tester);
    await tester.tap(find.text('Recent'));
    await _settle(tester);
    expect(_row('Rapid prep'), findsOneWidget);
    expect(_row('Tournament games'), findsNothing);
    expect(_row('Candidates'), findsNothing);
    expect(find.textContaining('ManagedPlayer'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // The header's search keeps the app's one search width on every pane
  // width (DesktopButtonMetrics.searchFieldWidth). `LIBRARY_SHOTS_DIR=<dir>`
  // writes Library Home at 1920, 1280 and 768 px.
  for (final size in const [
    Size(1920, 1000),
    Size(1280, 820),
    Size(768, 900),
  ]) {
    testWidgets(
      'Library header search keeps its width at ${size.width.toInt()}px',
      (tester) async {
        await _home(tester, size: size);
        final shots = Platform.environment['LIBRARY_SHOTS_DIR'];
        if (shots != null) {
          await capturePhoneShot(
            tester,
            shots,
            'library-${size.width.toInt()}',
          );
        }
        final field = find.byType(EditableText).first;
        expect(tester.getSize(field).width, lessThan(320));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
