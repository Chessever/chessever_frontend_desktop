import 'dart:io';

import 'support/current_broadcast_games.dart';
import 'support/phone_screenshots.dart';

import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/panes/collections_pane.dart';
import 'package:chessever/desktop/panes/library_pane.dart'
    show libraryReadOnlyGamesFit;
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/collections_catalog.dart';
import 'package:chessever/desktop/state/collections_covers.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart';
import 'package:chessever/desktop/widgets/collections/collection_reading_views.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/favorites/models/favorite_event.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/svg_asset.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/collections_fakes.dart';

/// Wide enough for the Library's games table to lay out all its columns.
const Size _window = Size(2600, 1400);

class _PhoneBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();

  @override
  Future<void> setGamesListViewModeIndex(int index) async {
    state = AsyncData(
      state.requireValue.copyWith(gamesListViewModeIndex: index),
    );
  }
}

class _PhoneEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

/// The sortable list and its preview, which most of these tests read.
class _ListView extends CollectionsCovers {
  @override
  bool build() => false;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget child, {
  required FakeCollectionsReader reader,
  bool premium = true,
  List<Override> overrides = const [],
  Size window = _window,
  List<FavoriteEvent> starred = const [],
  bool toaster = false,
  double pixelRatio = 1,
  ThemeData? theme,
  GlobalKey? capture,
}) async {
  tester.view.physicalSize = window * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      currentBroadcastGames,
      collectionsReaderProvider.overrideWithValue(reader),
      collectionsCoversProvider.overrideWith(_ListView.new),
      favoriteEventsProvider.overrideWith(() => FakeFavoriteEvents(starred)),
      subscriptionProvider.overrideWith(
        (ref) =>
            FakeSubscription(premium ? premiumSubscription : freeSubscription),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme,
        // The shell's toaster, for the tests that read a toast. [capture]
        // sits above it, so a screenshot has tooltips and toasts.
        builder:
            toaster
                ? (context, app) => RepaintBoundary(
                  key: capture,
                  child: FTheme(
                    data: FThemes.zinc.dark,
                    child: FToaster(child: app!),
                  ),
                )
                : null,
        home: Scaffold(body: child),
      ),
    ),
  );
  await _settle(tester);
  return container;
}

/// Spinners never settle, so the tests pump a fixed while instead.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(finder);
  await _settle(tester);
}

Finder _row(String title) => find.ancestor(
  of: find.textContaining(title, findRichText: true),
  matching: find.byType(CollectionCatalogRow),
);

/// One of the phone's glyphs, by its asset.
Finder _glyph(String asset) => find.byWidgetPredicate(
  (widget) => widget is DesktopIcon && widget.assetPath == asset,
);

/// The catalog's titles from the top, as they are on screen.
List<String> _titles(WidgetTester tester) {
  final rows = tester.widgetList<CollectionCatalogRow>(
    find.byType(CollectionCatalogRow),
  );
  final byTop = {
    for (final row in rows)
      tester.getTopLeft(find.byWidget(row)).dy: row.collection.title,
  };
  return [for (final top in byTop.keys.toList()..sort()) byTop[top]!];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('phone collections', () {
    setUpAll(loadPhoneFonts);
    final shots = Platform.environment['PHONE_SHOTS_DIR'];
    Future<void> capture(WidgetTester tester, String name) async {
      if (shots != null) await capturePhoneShot(tester, shots, name);
    }

    Future<ProviderContainer> phone(
      WidgetTester tester,
      FakeCollectionsReader reader, {
      Collection? book,
      bool premium = true,
      Size size = const Size(390, 760),
    }) => _pump(
      tester,
      CompactWebLayout(
        enabled: true,
        child: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return book == null
                ? const CollectionsPane()
                : const CollectionWorkspacePane(tabId: 't1');
          },
        ),
      ),
      reader: reader,
      window: size,
      toaster: true,
      capture: phoneShotKey,
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Geist'),
      premium: premium,
      overrides: [
        boardSettingsProviderNew.overrideWith(_PhoneBoardSettings.new),
        engineSettingsProviderNew.overrideWith(_PhoneEngineSettings.new),
        if (book != null)
          collectionWorkspaceArgsByTabIdProvider.overrideWith(
            (_) => {
              't1': CollectionWorkspaceArgs(slug: book.slug, title: book.title),
            },
          ),
      ],
    );

    testWidgets('a locked book never requests games or players', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await phone(
        tester,
        reader,
        book: premiumBook,
        premium: false,
        size: const Size(320, 568),
      );
      await tester.tap(find.text('Games'));
      await _settle(tester);
      expect(find.byType(PhoneGameSliver), findsNothing);
      await capture(tester, 'collection-locked');
      await tester.tap(find.text('Players'));
      await _settle(tester);
      expect(reader.gameReads, isEmpty);
      expect(reader.playerReads, isEmpty);
    });
  });

  group('the catalog', () {
    testWidgets('a locked collection shows its contents, never its games', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        premium: false,
      );

      await tester.tap(_row('Zurich 1953'));
      await _settle(tester);

      expect(
        find.text('Read all 210 games in this collection'),
        findsOneWidget,
      );
      expect(find.text('Chapter 1: Openings'), findsOneWidget);
      expect(find.text('2 games'), findsWidgets);
      expect(
        reader.gameReads,
        isEmpty,
        reason: 'games are not asked for while the collection is locked',
      );
    });

    testWidgets('a subscriber the server still reports locked sees the lock', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(tester, const CollectionsPane(), reader: reader);

      await tester.tap(_row('Zurich 1953'));
      await _settle(tester);

      expect(
        find.text('Read all 210 games in this collection'),
        findsOneWidget,
      );
      expect(reader.gameReads, isEmpty);
    });

    testWidgets('a failed catalog offers a retry that works', (tester) async {
      final reader =
          FakeCollectionsReader()..booksError = StateError('offline');
      await _pump(tester, const CollectionsPane(), reader: reader);

      expect(find.text("Couldn't load collections."), findsOneWidget);

      reader.booksError = null;
      await tester.tap(find.text('Try again'));
      await _settle(tester);

      expect(find.byType(CollectionCatalogRow), findsNWidgets(3));
    });
  });

  group('an opened collection', () {
    List<Override> opened(String slug, String title) => [
      collectionWorkspaceArgsByTabIdProvider.overrideWith(
        (ref) => {'t1': CollectionWorkspaceArgs(slug: slug, title: title)},
      ),
    ];

    testWidgets('a locked collection opens on About with the way in', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        premium: false,
        overrides: opened('zurich-1953', 'Zurich 1953'),
      );

      expect(find.text('Premium'), findsOneWidget);
      expect(
        find.text('Read all 210 games in this collection'),
        findsOneWidget,
      );
      expect(find.text('About this collection'), findsOneWidget);

      await tester.tap(find.text('Games'));
      await _settle(tester);
      expect(find.text('Chapter 1: Openings'), findsOneWidget);

      await tester.tap(find.text('Players'));
      await _settle(tester);
      expect(find.text('Chapter 1: Openings'), findsOneWidget);
      expect(reader.gameReads, isEmpty);
      expect(reader.playerReads, isEmpty);
    });

    testWidgets('games the server refuses show the lock, not an error', (
      tester,
    ) async {
      // The detail read came back open, the games read did not.
      final reader = FakeCollectionsReader(lockedSlugs: const {})
        ..gamesError = const CollectionsRequestException(
          'Premium required',
          statusCode: 402,
          code: 'premium_required',
        );
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      expect(find.text('Read all 3 games in this collection'), findsOneWidget);
      expect(find.text("Couldn't load the games."), findsNothing);
    });

    testWidgets('a failed games read can be asked for again', (tester) async {
      final reader =
          FakeCollectionsReader()..gamesError = StateError('offline');
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      expect(find.text("Couldn't load the games."), findsOneWidget);

      reader.gamesError = null;
      await tester.tap(find.text('Try again'));
      await _settle(tester);

      expect(find.text('Larsen, Bent'), findsWidgets);
    });

    testWidgets('the board offers no copy and no save by default', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(),
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );
      await _doubleTap(tester, find.text('Larsen, Bent').first);
      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      // A gamebase before 1.18.0 sends no rules: no `access` means
      // restricted (CONTRACT §12), so the effective gate passes explicit
      // refusals and neither copy nor save is offered.
      expect(args.allowGameCopy, isFalse);
      expect(args.allowGameSave, isFalse);
      expect(args.offersGameCopy, isFalse);
      expect(args.offersGameSave, isFalse);
    });

    testWidgets('the board takes the server\'s copy and save verdicts', (
      tester,
    ) async {
      final book = Collection(
        id: 'c1',
        slug: 'my-60-memorable-games',
        kind: CollectionKind.book,
        title: 'My 60 Memorable Games',
        gameCount: 3,
        access: CollectionAccess.free,
        // Open (CONTRACT §12): the server's verdicts count unchanged.
        copyRules: CollectionCopyRules.defaults.copyWith(
          access: CollectionPgnAccess.open,
        ),
        canCopy: true,
      );
      final container = await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(books: [book]),
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );
      await _doubleTap(tester, find.text('Larsen, Bent').first);
      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.accessContext?.isCollectionContent, isTrue);
      expect(args.offersGameCopy, isTrue);
      expect(args.offersGameSave, isFalse);
    });

    testWidgets('each game keeps its own copy level (CONTRACT §10)', (
      tester,
    ) async {
      const book = Collection(
        id: 'c1',
        slug: 'my-60-memorable-games',
        kind: CollectionKind.book,
        title: 'My 60 Memorable Games',
        gameCount: 3,
        access: CollectionAccess.free,
        copyRules: CollectionCopyRules(
          copy: CollectionActionGroups.buyersOnly,
          save: CollectionActionGroups.buyersOnly,
          analysis: CollectionCopyLevel.moves,
          access: CollectionPgnAccess.open,
        ),
        canCopy: true,
        canSave: true,
      );
      final reader = FakeCollectionsReader(books: const [book])
        ..gameCopy = const {
          'g1': CollectionCopyLevel.none,
          'g2': CollectionCopyLevel.full,
        };
      final container = await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );
      await _doubleTap(tester, find.text('Larsen, Bent').first);
      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      // g0 has no answer of its own: the book's "moves only".
      expect(args.gameListSelectedId, 'g0');
      expect(args.gameCopyLevels, {
        'g0': CollectionCopyLevel.moves,
        'g1': CollectionCopyLevel.none,
        'g2': CollectionCopyLevel.full,
      });
      expect(args.gameCopyLevel, CollectionCopyLevel.moves);
      expect(args.offersGameCopy, isTrue);
      expect(args.offersGameSave, isTrue);
      // Stepping to another game reads that game's level.
      final held = args.copyWith(gameListSelectedId: 'g1');
      expect(held.offersGameCopy, isFalse);
      expect(held.offersGameSave, isFalse);
      expect(
        args.copyWith(gameListSelectedId: 'g2').gameCopyLevel,
        CollectionCopyLevel.full,
      );
    });
  });

  group('under real use', () {
    testWidgets('re-reading a locked collection keeps its way in on screen', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final container = await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        premium: false,
      );
      await tester.tap(_row('Zurich 1953'));
      await _settle(tester);
      expect(find.byType(CollectionLockedContents), findsOneWidget);

      // What confirming a purchase does, read after read.
      container.invalidate(collectionDetailProvider('zurich-1953'));
      await tester.pump();

      expect(
        find.byType(CollectionLockedContents),
        findsOneWidget,
        reason: 'the unlock button started the re-read and must outlive it',
      );
      await _settle(tester);
    });

    testWidgets(
      'the confirm loop holds the collection with nothing on screen',
      (tester) async {
        final reader = FakeCollectionsReader();
        final container = await _pump(
          tester,
          const SizedBox.shrink(),
          reader: reader,
        );
        var looks = 0;
        final confirmed = confirmCollectionPremium(
          container,
          'zurich-1953',
          waits: const [Duration.zero, Duration.zero, Duration.zero],
        );
        // The purchase lands after the second look.
        final watch = container.listen(
          collectionDetailProvider('zurich-1953'),
          (_, next) {
            if (next.hasValue && !next.isLoading && ++looks == 2) {
              reader.lockedSlugs = {};
            }
          },
        );
        addTearDown(watch.close);

        expect(await tester.runAsync(() => confirmed), isTrue);
        expect(reader.detailReads.length, 3);
        expect(container.read(collectionConfirmingProvider), isEmpty);
      },
    );

    test('an author is matched by id, then by name, else kept as given', () {
      const known = [
        CollectionAuthor(id: 'account:a', name: 'Bobby Fischer', bookCount: 2),
        CollectionAuthor(id: 'David Bronstein', name: 'David Bronstein'),
      ];
      expect(
        resolveCollectionAuthor(
          const CollectionAuthor(id: 'account:a', name: 'R. Fischer'),
          known,
        )?.bookCount,
        2,
      );
      expect(
        resolveCollectionAuthor(
          const CollectionAuthor(id: 'x', name: ' bobby fischer '),
          known,
        )?.id,
        'account:a',
      );
      const stranger = CollectionAuthor(id: 'x', name: 'Nobody');
      expect(resolveCollectionAuthor(stranger, known), same(stranger));
      expect(resolveCollectionAuthor(null, known), isNull);
    });

    test('a part stands for the chapters under it', () {
      final games = [
        collectionGameFromCard(sampleCard(0, sectionId: 'c1'), 0)!,
        collectionGameFromCard(sampleCard(1, sectionId: 'c2'), 1)!,
        collectionGameFromCard(sampleCard(2, sectionId: 'c3'), 2)!,
      ];
      const part = CollectionSection(
        id: 'p1',
        kind: CollectionSectionKind.part,
        label: 'Part I',
        children: [
          CollectionSection(
            id: 'c1',
            kind: CollectionSectionKind.chapter,
            label: 'Chapter 1',
            gameCount: 1,
            children: [
              CollectionSection(
                id: 'c2',
                kind: CollectionSectionKind.chapter,
                label: 'Chapter 1.1',
                gameCount: 1,
              ),
            ],
          ),
        ],
      );

      expect(
        scopeCollectionGames(games, section: part).map((game) => game.id),
        ['g0', 'g1'],
      );
      expect(
        scopeCollectionGames(
          games,
          section: part.children.single.children.single,
        ).map((game) => game.id),
        ['g1'],
      );
      expect(scopeCollectionGames(games), same(games));
    });

    test(
      'the games table gives up columns as it narrows, never the players',
      () {
        // Collections beside the rail on a 1440 window.
        expect(libraryReadOnlyGamesFit(508).columns, [
          'number',
          'white',
          'result',
          'black',
          'eco',
        ]);
        // An opened collection on the same window has room for the date.
        expect(libraryReadOnlyGamesFit(643).columns, [
          'number',
          'white',
          'result',
          'black',
          'eco',
          'date',
        ]);
        expect(libraryReadOnlyGamesFit(900).columns.length, 9);
        // The split's own minimum.
        final narrowest = libraryReadOnlyGamesFit(361);
        expect(narrowest.columns, ['number', 'white', 'result', 'black']);
        expect(narrowest.playerWidth, greaterThanOrEqualTo(104));
        // The players take up what the columns left.
        expect(libraryReadOnlyGamesFit(508).playerWidth, closeTo(142.5, 0.01));
      },
    );
  });

  group('sorting the catalog', () {
    const table = Size(1400, 800);

    testWidgets('a reverse the server refuses still lets the header go back', (
      tester,
    ) async {
      // Today's server: it knows name, and no direction.
      final reader =
          FakeCollectionsReader()
            ..orderError =
                (query) =>
                    query.parameters.containsKey('order')
                        ? FakeCollectionsReader.unknownOrder
                        : null;
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
        toaster: true,
      );
      const byName = [
        'Candidates Tournament 1962',
        'My 60 Memorable Games',
        'Zurich 1953',
      ];

      await tester.tap(find.text('COLLECTION'));
      await _settle(tester);
      expect(_titles(tester), byName);

      await tester.tap(find.text('COLLECTION'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {
        'sort': 'name',
        'order': 'desc',
      });
      expect(_titles(tester), byName, reason: 'refused: still A to Z');
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      expect(
        find.text('Sorting by name in reverse is not available yet.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);

      await tester.tap(find.text('COLLECTION'));
      await _settle(tester);
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      expect(_titles(tester).first, 'My 60 Memorable Games');
    });
  });

  group('a collection\'s games query', () {
    test('reads the collection in its own order, never a book order', () {
      // The games endpoint refuses `lastGameAdded` with a 400 before it
      // checks Premium, which read "Couldn't load the games." on every book.
      final query = collectionGamesQueryFor(text: '  ', filter: GameFilter());

      expect(query.sort, 'default');
      expect(query.parameters, isEmpty);
      expect(
        query.isActive,
        isFalse,
        reason: 'an untouched book reads its full game list',
      );
    });

    test('filters still map onto the API\'s own names', () {
      final query = collectionGamesQueryFor(
        text: ' carlsen ',
        filter: GameFilter(
          result: GameResultFilter.draw,
          eco: GameEcoFilter.forCode('b90'),
          minYear: 1990,
          maxYear: 2000,
        ),
        now: DateTime(2026),
      );

      expect(query.parameters, {
        'q': 'carlsen',
        'eco': 'B90',
        'result': '1/2-1/2',
        'minYear': 1990,
        'maxYear': 2000,
      });
    });

    test('an unknown order falls back to the collection\'s own', () {
      for (final sort in ['lastGameAdded', 'publishedAt', 'stars', 'views']) {
        final asked = collectionGamesSearch(
          CollectionSearchQuery(eco: 'B90', sort: sort, order: 'desc'),
        );
        expect(asked.parameters, {'eco': 'B90'}, reason: sort);
      }
      const newest = CollectionSearchQuery(sort: 'newest');
      expect(identical(collectionGamesSearch(newest), newest), isTrue);
    });
  });

  group('the catalog query', () {
    test('untouched filters ask for latest game additions', () {
      final query = collectionQueryFor(text: '  ', filter: GameFilter());

      expect(query.parameters, {'sort': 'lastGameAdded'});
    });

    test('each header state sends its own sort and order', () {
      Map<String, dynamic> sent(CollectionCatalogSort sort) =>
          collectionQueryFor(
            text: '',
            filter: GameFilter(),
            sort: sort,
          ).parameters;

      expect(sent(const CollectionCatalogSort.standard()), {
        'sort': 'lastGameAdded',
      });
      // The natural direction is the server's default for the column.
      for (final column in CollectionSortColumn.values) {
        expect(sent(CollectionCatalogSort.natural(column)), {
          'sort': column.api,
        });
      }
      expect(
        sent(
          const CollectionCatalogSort.by(
            CollectionSortColumn.name,
            ascending: false,
          ),
        ),
        {'sort': 'name', 'order': 'desc'},
      );
      expect(
        sent(
          const CollectionCatalogSort.by(
            CollectionSortColumn.author,
            ascending: false,
          ),
        ),
        {'sort': 'author', 'order': 'desc'},
      );
      for (final column in [
        CollectionSortColumn.games,
        CollectionSortColumn.views,
        CollectionSortColumn.stars,
      ]) {
        expect(sent(CollectionCatalogSort.by(column, ascending: true)), {
          'sort': column.api,
          'order': 'asc',
        });
      }
    });

    test(
      'an order counts as one filter, and its natural form is one query',
      () {
        const byName = CollectionSearchQuery(sort: 'name');

        expect(byName.filterCount, 1);
        expect(
          const CollectionSearchQuery(sort: 'name', order: 'desc').filterCount,
          1,
        );
        expect(byName.isActive, isTrue);
        expect(byName, const CollectionSearchQuery(sort: 'name', order: 'asc'));
        expect(
          byName.hashCode,
          const CollectionSearchQuery(sort: 'name', order: 'asc').hashCode,
        );
        expect(
          byName,
          isNot(const CollectionSearchQuery(sort: 'name', order: 'desc')),
        );
        expect(byName.withText('tal').parameters, {'q': 'tal', 'sort': 'name'});
        // The dated sorts have their direction in their name.
        expect(
          const CollectionSearchQuery(sort: 'newest', order: 'asc').parameters,
          {'sort': 'newest'},
        );
      },
    );

    test('a header cycles natural, reversed, then back to the team\'s', () {
      const team = CollectionCatalogSort.standard();
      for (final column in CollectionSortColumn.values.where(
        (column) => column != CollectionSortColumn.lastGameAdded,
      )) {
        final first = team.after(column);
        expect(first, CollectionCatalogSort.natural(column));
        expect(
          first.ascending,
          column == CollectionSortColumn.name ||
              column == CollectionSortColumn.author,
          reason: '${column.api}: names from A, counts from the largest',
        );
        final second = first.after(column);
        expect(second.column, column);
        expect(second.ascending, !first.ascending);
        expect(second.after(column), team);
      }
      // Another column starts in its own direction, whatever this one was.
      expect(
        const CollectionCatalogSort.by(
          CollectionSortColumn.name,
          ascending: false,
        ).after(CollectionSortColumn.stars),
        CollectionCatalogSort.natural(CollectionSortColumn.stars),
      );
    });

    test('a refused order is stepped over, never asked for twice', () {
      const team = CollectionCatalogSort.standard();
      final stars = CollectionCatalogSort.natural(CollectionSortColumn.stars);
      const starsUp = CollectionCatalogSort.by(
        CollectionSortColumn.stars,
        ascending: true,
      );
      final byGames = CollectionCatalogSort.natural(CollectionSortColumn.games);

      expect(team.after(CollectionSortColumn.stars, refused: {stars}), starsUp);
      expect(stars.after(CollectionSortColumn.stars, refused: {starsUp}), team);
      // Nothing left to offer: the order in force stays, even another
      // column's.
      expect(
        byGames.after(CollectionSortColumn.stars, refused: {stars, starsUp}),
        byGames,
      );
      expect(
        collectionSortFailedMessage(stars, refused: true),
        'Sorting by stars is not available yet.',
      );
      expect(
        collectionSortFailedMessage(starsUp, refused: true),
        'Sorting by stars in reverse is not available yet.',
      );
      expect(
        collectionSortFailedMessage(stars, refused: false),
        'Could not sort by stars. Try again.',
      );
    });

    test('filters map onto the API\'s own names', () {
      final query = collectionQueryFor(
        text: ' carlsen ',
        filter: GameFilter(
          result: GameResultFilter.draw,
          eco: GameEcoFilter.forCode('b90'),
          minYear: 1990,
          maxYear: 2000,
        ),
        now: DateTime(2026),
      );

      expect(query.parameters, {
        'q': 'carlsen',
        'eco': 'B90',
        'result': '1/2-1/2',
        'minYear': 1990,
        'maxYear': 2000,
        'sort': 'lastGameAdded',
      });
    });
  });
}
