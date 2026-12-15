import 'dart:io';

import 'support/current_broadcast_games.dart';
import 'support/phone_screenshots.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/phone_standing_row.dart';
import 'package:chessever/desktop/panes/collections_pane.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:chessever/desktop/panes/library_pane.dart'
    show LibraryReadOnlyGamesPreview, libraryReadOnlyGamesFit;
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/collections_catalog.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collections/collection_catalog_row.dart';
import 'package:chessever/desktop/widgets/collections/collection_reading_views.dart';
import 'package:chessever/desktop/widgets/desktop_icon.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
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

Finder _in(Finder row, Finder what) => find.descendant(of: row, matching: what);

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

/// Where a text is drawn, not the box it was given: a count set from the
/// right fills its column, and only its glyphs say where it ends. [of]
/// narrows it to one part of the text.
Rect _ink(WidgetTester tester, Finder finder, {String? of}) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final text = paragraph.text.toPlainText();
  final start = of == null ? 0 : text.indexOf(of);
  final end = of == null ? text.length : start + of.length;
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: end),
  );
  return boxes
      .map((box) => box.toRect())
      .reduce((a, b) => a.expandToInclude(b))
      .shift(paragraph.localToGlobal(Offset.zero));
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

    testWidgets('browse, search and switch to an author on the phone', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final container = await phone(tester, reader, premium: false);
      expect(find.text(freeBook.title), findsOneWidget);
      expect(find.text(premiumBook.title), findsOneWidget);
      await capture(tester, 'collections');
      await tester.tap(find.bySemanticsLabel('Collection options'));
      await _settle(tester);
      expect(find.text('Refresh'), findsOneWidget);
      await capture(tester, 'collections-options');
      await tester.tapAt(const Offset(60, 32));
      await _settle(tester);
      await tester.tap(find.bySemanticsLabel('Search collections'));
      await _settle(tester);
      await tester.enterText(find.byType(EditableText), 'Zurich');
      await _settle(tester);
      expect(reader.bookQueries.last.text, 'Zurich');
      expect(find.text(freeBook.title), findsNothing);
      await capture(tester, 'collections-search');
      await tester.tap(find.bySemanticsLabel('Close search'));
      await _settle(tester);
      await tester.tap(find.text('About'));
      await _settle(tester);
      await capture(tester, 'collections-about');
      await tester.tap(find.text('Authors'));
      await _settle(tester);
      await capture(tester, 'authors');
      await tester.tap(find.text('Bobby Fischer'));
      await _settle(tester);
      expect(find.text(freeBook.title), findsOneWidget);
      expect(find.text(premiumBook.title), findsNothing);
      await capture(tester, 'author-books');
      await tester.tap(find.text('About'));
      await _settle(tester);
      expect(find.text('Eleventh World Chess Champion.'), findsOneWidget);
      await capture(tester, 'author-about');
      await tester.tap(find.bySemanticsLabel('Back'));
      await _settle(tester);
      expect(find.text('David Bronstein'), findsOneWidget);
      await tester.tap(find.text('Collections').last);
      await _settle(tester);
      await tester.tap(find.text(freeBook.title));
      await _settle(tester);
      expect(
        container
            .read(collectionWorkspaceArgsByTabIdProvider)
            .values
            .single
            .slug,
        freeBook.slug,
      );
    });

    testWidgets(
      'narrow catalog can retry, then follow a request to show authors',
      (tester) async {
        final reader =
            FakeCollectionsReader()..booksError = StateError('offline');
        final container = await phone(
          tester,
          reader,
          size: const Size(320, 568),
        );
        expect(find.bySemanticsLabel('Back'), findsOneWidget);
        reader.booksError = null;
        await tester.tap(find.text('Try again'));
        await _settle(tester);
        expect(find.text(freeBook.title), findsOneWidget);
        container.read(collectionsCatalogRequestProvider.notifier).state =
            'authors';
        await _settle(tester);
        expect(find.text('Bobby Fischer'), findsOneWidget);
        expect(find.text(freeBook.title), findsNothing);
      },
    );

    testWidgets('missing book arguments and failed reads both keep Back', (
      tester,
    ) async {
      final reader = FakeCollectionsReader(books: const []);
      final container = await phone(tester, reader, book: freeBook);
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(find.text("Couldn't load this collection."), findsOneWidget);
      container.read(collectionWorkspaceArgsByTabIdProvider.notifier).state =
          {};
      await _settle(tester);
      expect(find.text('This collection is no longer open'), findsOneWidget);
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
    });

    testWidgets('swipe to players and open a game with the filtered rail', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final container = await phone(tester, reader, book: freeBook);
      expect(find.byType(PhoneGameSliver), findsOneWidget);
      await capture(tester, 'collection-games');
      for (final mode in ['large', 'pairings', 'grid']) {
        await tester.tap(find.byType(PhoneGameViewButton));
        await _settle(tester);
        expect(
          tester
              .widget<PhoneGameSliver>(find.byType(PhoneGameSliver))
              .itemCount,
          3,
        );
        if (mode != 'grid') await capture(tester, 'collection-$mode');
      }
      await tester.dragFrom(const Offset(300, 350), const Offset(-240, 0));
      await _settle(tester);
      expect(find.byType(PhoneStandingFrame), findsWidgets);
      await capture(tester, 'collection-players');
      await tester.tap(find.byType(PhoneStandingFrame).first);
      await _settle(tester);
      expect(
        tester.widget<PhoneGameSliver>(find.byType(PhoneGameSliver)).itemCount,
        2,
      );
      await capture(tester, 'collection-filter');
      await tester.tap(find.byKey(const ValueKey('collection-game-g0')));
      await _settle(tester);
      final args =
          container.read(boardTabGameArgsByTabIdProvider).values.single;
      expect(args.databaseGames.map((game) => game.id), ['g0', 'g1']);
      expect(args.pgn, sampleCard(0).pgn!.trim());
      expect(args.accessContext?.isCollectionContent, isTrue);
      expect(args.offersGameCopy, isFalse);
      expect(args.offersGameSave, isFalse);
      expect(reader.views, [freeBook.slug]);
    });

    testWidgets('book details and chapter picker preserve scope', (
      tester,
    ) async {
      await phone(tester, FakeCollectionsReader(), book: freeBook);
      await tester.tap(find.text('About'));
      await _settle(tester);
      await capture(tester, 'collection-about');
      await tester.tap(find.text('Games'));
      await _settle(tester);
      await tester.tap(find.text('All games'));
      await _settle(tester);
      await capture(tester, 'collection-chapters');
      await tester.tap(find.textContaining('Openings'));
      await _settle(tester);
      await capture(tester, 'collection-chapter-one');
      expect(
        tester.widget<PhoneGameSliver>(find.byType(PhoneGameSliver)).itemCount,
        2,
      );
    });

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
    testWidgets('narrow catalog keeps publication sorting available', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: const Size(740, 700),
      );
      expect(find.text('PUBLISHED'), findsNothing);
      await tester.tap(find.text('Sort'));
      await _settle(tester);
      await tester.tap(find.text('Published: oldest first'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {
        'sort': 'publishedAt',
        'order': 'asc',
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'shows publication and addition dates with working chronological sorts',
      (tester) async {
        final reader = FakeCollectionsReader(
          books: [
            Collection(
              id: 'old',
              slug: 'old',
              kind: CollectionKind.book,
              title: 'Older collection',
              publishedAt: DateTime.utc(2026, 10, 2, 12),
              lastGameAddedAt: DateTime.utc(2026, 11, 2, 12),
            ),
            Collection(
              id: 'new',
              slug: 'new',
              kind: CollectionKind.book,
              title: 'Newer collection',
              publishedAt: DateTime.utc(2026, 10, 5, 12),
              lastGameAddedAt: DateTime.utc(2026, 11, 1, 12),
            ),
          ],
        );
        await _pump(tester, const CollectionsPane(), reader: reader);
        expect(reader.bookQueries.first.parameters, {'sort': 'lastGameAdded'});
        expect(_titles(tester), ['Older collection', 'Newer collection']);
        expect(find.text('Oct 2, 2026'), findsOneWidget);
        expect(find.text('Nov 2, 2026'), findsOneWidget);
        await tester.tap(find.text('PUBLISHED'));
        await _settle(tester);
        expect(reader.bookQueries.last.parameters, {'sort': 'publishedAt'});
        expect(_titles(tester), ['Newer collection', 'Older collection']);
        await tester.tap(find.text('LAST GAME ADDED'));
        await _settle(tester);
        expect(_titles(tester), ['Older collection', 'Newer collection']);
        await tester.tap(find.text('LAST GAME ADDED'));
        await _settle(tester);
        expect(reader.bookQueries.last.parameters, {
          'sort': 'lastGameAdded',
          'order': 'asc',
        });
        expect(_titles(tester), ['Newer collection', 'Older collection']);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('selecting a collection previews its games in the table', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(tester, const CollectionsPane(), reader: reader);

      await tester.tap(_row('My 60 Memorable Games'));
      await _settle(tester);

      expect(reader.gameReads, ['my-60-memorable-games']);
      expect(find.text('About collections'), findsNothing);
      // The Library table shows full names and omits the Saved column.
      expect(find.text('Larsen, Bent'), findsWidgets);
      expect(find.text('White'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
    });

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

    testWidgets('search narrows the catalog after a beat', (tester) async {
      final reader = FakeCollectionsReader();
      await _pump(tester, const CollectionsPane(), reader: reader);

      await tester.enterText(find.byType(TextField).first, 'zurich');
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        reader.bookQueries.where((q) => q.text == 'zurich'),
        isEmpty,
        reason: 'not asked for on every keystroke',
      );
      await _settle(tester);

      expect(reader.bookQueries.last.text, 'zurich');
      expect(find.byType(CollectionCatalogRow), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'nothing like this');
      await _settle(tester);

      expect(find.text('No matches'), findsOneWidget);
      expect(find.text('Try another search or clear filters.'), findsOneWidget);
    });

    testWidgets('an author in the rail narrows the catalog and can be left', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(tester, const CollectionsPane(), reader: reader);

      await tester.tap(find.text('Bobby Fischer').first);
      await _settle(tester);

      expect(
        reader.bookQueries.last.authorId,
        'account:0123456789abcdef0123456789abcdef',
      );
      expect(find.byType(CollectionCatalogRow), findsOneWidget);
      expect(find.text('Eleventh World Chess Champion.'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

      await tester.tap(find.text('All collections'));
      await _settle(tester);

      expect(find.byType(CollectionCatalogRow), findsNWidgets(3));
      expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    });

    testWidgets('an author without a catalog identity is matched by name', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(tester, const CollectionsPane(), reader: reader);

      await tester.tap(find.text('David Bronstein').first);
      await _settle(tester);

      expect(reader.bookQueries.last.authorId, isEmpty);
      expect(reader.bookQueries.last.author, 'David Bronstein');
      expect(find.text('No author description available yet.'), findsOneWidget);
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

    testWidgets('a bad search explains itself instead of failing', (
      tester,
    ) async {
      final reader =
          FakeCollectionsReader()
            ..booksError = const CollectionsRequestException(
              'Invalid eco',
              statusCode: 400,
            );
      await _pump(tester, const CollectionsPane(), reader: reader);

      expect(find.text('Check your search'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a server that predates collections says so, with no retry', (
      tester,
    ) async {
      final reader =
          FakeCollectionsReader()
            ..booksError = const CollectionsRequestException(
              'Collections are not available here yet',
              statusCode: 403,
              code: kCollectionsNotAvailable,
            );
      await _pump(tester, const CollectionsPane(), reader: reader);

      expect(find.text('Collections are not available yet'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a double click opens the collection in its own tab', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        const CollectionsPane(),
        reader: FakeCollectionsReader(),
      );

      await _doubleTap(tester, _row('My 60 Memorable Games'));

      final tabs = container.read(desktopTabsProvider).tabs;
      final opened = tabs.singleWhere(
        (tab) => tab.kind == TabKind.collectionWorkspace,
      );
      expect(opened.title, 'My 60 Memorable Games');
      expect(
        container.read(collectionWorkspaceArgsByTabIdProvider)[opened.id]?.slug,
        'my-60-memorable-games',
      );

      // Opening it again brings that tab forward instead of a second one.
      await _doubleTap(tester, _row('My 60 Memorable Games'));
      expect(
        container
            .read(desktopTabsProvider)
            .tabs
            .where((tab) => tab.kind == TabKind.collectionWorkspace),
        hasLength(1),
      );
    });
  });

  group('an opened collection', () {
    List<Override> opened(String slug, String title) => [
      collectionWorkspaceArgsByTabIdProvider.overrideWith(
        (ref) => {'t1': CollectionWorkspaceArgs(slug: slug, title: title)},
      ),
    ];

    testWidgets('opens on its games and counts one read', (tester) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      expect(find.text('Larsen, Bent'), findsWidgets);
      expect(
        find.text('by Bobby Fischer · 3 games · Simon & Schuster · 1969'),
        findsOneWidget,
      );
      expect(find.text('Collection'), findsOneWidget);
      expect(reader.views, ['my-60-memorable-games']);
      // The count the server answered replaces the catalog's.
      expect(find.text('1285'), findsOneWidget);
    });

    testWidgets('an event collection is not counted as a read', (tester) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('candidates-1962', 'Candidates Tournament 1962'),
      );

      expect(reader.views, isEmpty);
      expect(find.text('Event collection'), findsOneWidget);
      // Its rounds can be picked from.
      expect(find.text('All games'), findsOneWidget);
    });

    testWidgets('a round narrows the games and All games restores them', (
      tester,
    ) async {
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(),
        overrides: opened('candidates-1962', 'Candidates Tournament 1962'),
      );
      expect(find.text('2'), findsOneWidget, reason: 'two games are listed');

      await tester.tap(find.text('All games'));
      await _settle(tester);
      await tester.tap(find.text('Round 2').last);
      await _settle(tester);

      expect(
        find.widgetWithText(DesktopToolbarPillButton, 'Round 2'),
        findsOneWidget,
      );
      expect(find.text('2'), findsNothing, reason: 'one game is left');
      // The selected game also shows both full names on its board.
      final round = tester.widget<LibraryReadOnlyGamesPreview>(
        find.byType(LibraryReadOnlyGamesPreview),
      );
      expect(round.rows.single.id, 'g1');
      expect(find.text('Tal, Mikhail'), findsWidgets);

      await tester.tap(
        find.widgetWithText(DesktopToolbarPillButton, 'Round 2'),
      );
      await _settle(tester);
      await tester.tap(find.text('All games').last);
      await _settle(tester);

      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('a player\'s games are one double click away, and back', (
      tester,
    ) async {
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(),
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      await tester.tap(find.text('Players'));
      await _settle(tester);
      expect(find.text('Larsen, Bent'), findsOneWidget);
      expect(find.text('PLAYER'), findsOneWidget);

      await _doubleTap(tester, find.text('Larsen, Bent'));

      // Back on Games, narrowed to the two games Larsen played, with a pill
      // that names him and clears the scope.
      final scope = find.widgetWithText(
        DesktopToolbarPillButton,
        'Larsen, Bent',
      );
      expect(scope, findsOneWidget);
      final games = tester.widget<LibraryReadOnlyGamesPreview>(
        find.byType(LibraryReadOnlyGamesPreview),
      );
      expect(games.rows.map((row) => row.id), unorderedEquals(['g0', 'g2']));
      expect(
        find.text('3'),
        findsNothing,
        reason: 'only two rows are numbered',
      );

      await tester.tap(scope);
      await _settle(tester);

      expect(scope, findsNothing);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('search inside a collection is answered by the server', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: reader,
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );
      final readsBefore = reader.gameReads.length;

      await tester.enterText(find.byType(TextField).first, 'no such player');
      await _settle(tester);

      expect(reader.gameReads.length, readsBefore + 1);
      expect(find.text('No games match this search.'), findsOneWidget);
    });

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

    testWidgets('a game opens on the board as the collection published it', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(),
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      await _doubleTap(tester, find.text('Larsen, Bent').first);

      final boards = container.read(boardTabGameArgsByTabIdProvider);
      expect(boards, hasLength(1));
      final args = boards.values.single;
      expect(args.pgn, sampleCard(0).pgn!.trim());
      expect(args.databaseTitle, 'My 60 Memorable Games');
      // Previous and next walk the three games the table listed.
      expect(args.databaseGames.map((g) => g.id), ['g0', 'g1', 'g2']);
      expect(args.databaseGames.first.pgn, sampleCard(0).pgn!.trim());
      expect(args.accessContext?.isCollectionContent, isTrue);
      // Not the reader's record: Save has nothing to write back to.
      expect(args.librarySaveOrigin, isNull);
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
    testWidgets('the preview steps the game from its own move controls', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        const CollectionWorkspacePane(tabId: 't1'),
        reader: FakeCollectionsReader(),
        overrides: opened('my-60-memorable-games', 'My 60 Memorable Games'),
      );

      String boardFen() =>
          tester
              .widget<cg.StaticChessboard>(find.byType(cg.StaticChessboard))
              .fen;
      final start = boardFen();
      final next = find.bySemanticsLabel('Next move (→)');
      expect(next, findsOneWidget);

      await tester.tap(next);
      await _settle(tester);
      final afterOne = boardFen();
      expect(afterOne, isNot(start));

      // A quick double click on a control is two steps, never "open".
      await _doubleTap(tester, next);
      expect(boardFen(), isNot(afterOne));
      expect(container.read(boardTabGameArgsByTabIdProvider), isEmpty);

      await tester.tap(find.bySemanticsLabel('First move (Shift+←)'));
      await _settle(tester);
      expect(boardFen(), start);
    });
  });

  group('under real use', () {
    testWidgets(
      'starring preserves chronological order and reaches the server',
      (tester) async {
        final reader = FakeCollectionsReader();
        await _pump(
          tester,
          const CollectionsPane(),
          reader: reader,
          overrides: [
            currentBroadcastGames,
            collectionStarAccountProvider.overrideWithValue(() => true),
          ],
        );
        final last = _row('Candidates Tournament 1962');
        expect(
          tester.getTopLeft(last).dy,
          greaterThan(tester.getTopLeft(_row('Zurich 1953')).dy),
        );

        await tester.tap(_in(last, _glyph(SvgAsset.starIcon)));
        await _settle(tester);

        // Starring does not override the latest-game order.
        expect(
          tester.getTopLeft(_row('Candidates Tournament 1962')).dy,
          greaterThan(tester.getTopLeft(_row('My 60 Memorable Games')).dy),
        );
        expect(reader.stars, [('candidates-1962', true)]);
      },
    );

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

    testWidgets('a credit opens the author as the catalog knows them', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      final container = await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
      );

      // All an opened collection's credit carries: an id and a name.
      container
          .read(collectionsAuthorRequestProvider.notifier)
          .state = const CollectionAuthor(
        id: 'account:0123456789abcdef0123456789abcdef',
        name: 'Bobby Fischer',
      );
      await _settle(tester);

      expect(find.byType(CollectionCatalogRow), findsOneWidget);
      expect(find.text('1 collection · 60 games'), findsOneWidget);
      expect(find.text('Eleventh World Chess Champion.'), findsOneWidget);
      expect(find.text('0 collections'), findsNothing);
    });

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

    testWidgets('the games fit a 1440 window without running off the table', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: const Size(1440, 900),
      );

      await tester.tap(_row('My 60 Memorable Games'));
      await _settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('White'), findsOneWidget);
      expect(find.text('Black'), findsOneWidget);
      expect(find.text('Event'), findsNothing);
    });
  });

  group('the catalog table', () {
    testWidgets(
      'a narrow pane gives up VIEWS, then AUTHOR, and stays aligned',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          // The rail folded away, so the catalog has the window to itself.
          'split_view::collections_pane.main':
              '{"weights":[0.2,0.8],"collapsed":[0]}',
        });
        final widths = <String, List<String>>{};
        for (final width in [800.0, 700.0, 620.0]) {
          await _pump(
            tester,
            const CollectionsPane(),
            reader: FakeCollectionsReader(),
            window: Size(width, 800),
          );
          expect(tester.takeException(), isNull, reason: 'at $width');
          widths['$width'] = [
            for (final label in [
              'COLLECTION',
              'AUTHOR',
              'GAMES',
              'VIEWS',
              'STARS',
            ])
              if (find.text(label).evaluate().isNotEmpty) label,
          ];
          expect(
            tester.getRect(find.text('GAMES')).right,
            closeTo(_ink(tester, find.text('3 games')).right, 0.01),
          );
          expect(
            tester.getRect(find.text('STARS')).right,
            closeTo(_ink(tester, find.text('37')).right, 0.01),
          );
          await tester.pumpWidget(const SizedBox.shrink());
        }

        expect(widths['800.0'], [
          'COLLECTION',
          'AUTHOR',
          'GAMES',
          'VIEWS',
          'STARS',
        ]);
        expect(widths['700.0'], ['COLLECTION', 'AUTHOR', 'GAMES', 'STARS']);
        expect(widths['620.0'], ['COLLECTION', 'GAMES', 'STARS']);
      },
    );
  });

  group('sorting the catalog', () {
    const table = Size(1400, 800);

    int turns(WidgetTester tester) =>
        tester
            .widget<RotatedBox>(
              find
                  .ancestor(
                    of: _glyph(SvgAsset.arrowDown),
                    matching: find.byType(RotatedBox),
                  )
                  .first,
            )
            .quarterTurns;

    testWidgets('a header asks the server: natural, reversed, the team\'s', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
      );
      const team = [
        'My 60 Memorable Games',
        'Zurich 1953',
        'Candidates Tournament 1962',
      ];
      expect(_titles(tester), team);
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      var asked = reader.bookQueries.length;

      // Counts start from the largest.
      await tester.tap(find.text('GAMES'));
      await _settle(tester);
      expect(reader.bookQueries.length, asked + 1, reason: 'read again');
      expect(reader.bookQueries.last.parameters, {'sort': 'games'});
      expect(_titles(tester), [
        'Zurich 1953',
        'My 60 Memorable Games',
        'Candidates Tournament 1962',
      ]);
      expect(turns(tester), 0, reason: 'pointing down');
      // Before a label set from the right, so the label keeps its edge.
      expect(
        tester.getRect(_glyph(SvgAsset.arrowDown)).right,
        lessThan(_ink(tester, find.text('GAMES')).left),
      );

      await tester.tap(find.text('GAMES'));
      await _settle(tester);
      expect(reader.bookQueries.length, asked + 2);
      expect(reader.bookQueries.last.parameters, {
        'sort': 'games',
        'order': 'asc',
      });
      expect(_titles(tester), [
        'Candidates Tournament 1962',
        'My 60 Memorable Games',
        'Zurich 1953',
      ]);
      expect(turns(tester), 2, reason: 'turned over');

      await tester.tap(find.text('GAMES'));
      await _settle(tester);
      expect(_titles(tester), team);
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      expect(
        reader.bookQueries.last.sort,
        'lastGameAdded',
        reason: 'chronological default restored',
      );
      asked = reader.bookQueries.length;

      // Names start from A.
      await tester.tap(find.text('COLLECTION'));
      await _settle(tester);
      expect(reader.bookQueries.length, asked + 1);
      expect(reader.bookQueries.last.parameters, {'sort': 'name'});
      expect(_titles(tester), [
        'Candidates Tournament 1962',
        'My 60 Memorable Games',
        'Zurich 1953',
      ]);
      expect(turns(tester), 2, reason: 'ascending');
      // After a label set from the left.
      expect(
        tester.getRect(_glyph(SvgAsset.arrowDown)).left,
        greaterThan(_ink(tester, find.text('COLLECTION')).right),
      );

      await tester.tap(find.text('COLLECTION'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {
        'sort': 'name',
        'order': 'desc',
      });
      expect(turns(tester), 0);

      // Another column starts over in its own natural direction.
      await tester.tap(find.text('STARS'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {'sort': 'stars'});
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
    });

    testWidgets('the headers are buttons a keyboard reaches', (tester) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
      );
      final handle = tester.ensureSemantics();

      expect(
        tester.getSemantics(find.bySemanticsLabel('Sort by stars')),
        matchesSemantics(
          label: 'Sort by stars',
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      Focus.of(tester.element(find.text('STARS'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);

      expect(reader.bookQueries.last.parameters, {'sort': 'stars'});
      expect(
        tester.getSemantics(find.bySemanticsLabel('Sort by stars')),
        matchesSemantics(
          label: 'Sort by stars',
          value: 'Descending',
          isButton: true,
          isFocusable: true,
          isFocused: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('starred collections keep the latest-game order', (
      tester,
    ) async {
      await _pump(
        tester,
        const CollectionsPane(),
        reader: FakeCollectionsReader(),
        window: table,
        starred: [starredCollection('candidates-1962')],
      );
      expect(_titles(tester).first, 'My 60 Memorable Games');

      await tester.tap(find.text('STARS'));
      await _settle(tester);

      // The server's order, row for row: the starred one has no stars.
      expect(_titles(tester), [
        'My 60 Memorable Games',
        'Zurich 1953',
        'Candidates Tournament 1962',
      ]);
    });

    testWidgets('an order the server does not know goes back, with one toast', (
      tester,
    ) async {
      final reader =
          FakeCollectionsReader()
            ..orderError =
                (query) =>
                    query.sort == 'stars'
                        ? FakeCollectionsReader.unknownOrder
                        : null;
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
        toaster: true,
      );
      await tester.tap(find.text('GAMES'));
      await _settle(tester);
      const byGames = [
        'Zurich 1953',
        'My 60 Memorable Games',
        'Candidates Tournament 1962',
      ];
      expect(_titles(tester), byGames);

      await tester.tap(find.text('STARS'));
      await tester.pump();
      // The rows it had stay while the new order is read.
      expect(_titles(tester), byGames);
      await _settle(tester);

      expect(reader.bookQueries.last.parameters, {'sort': 'stars'});
      expect(
        find.text('Sorting by stars is not available yet.'),
        findsOneWidget,
      );
      // Back on GAMES, which was never read again.
      expect(_titles(tester), byGames);
      expect(
        tester.getRect(_glyph(SvgAsset.arrowDown)).right,
        lessThan(_ink(tester, find.text('GAMES')).left),
      );
      expect(reader.bookQueries.where((q) => q.sort == 'games'), hasLength(1));
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      expect(find.text('Sorting by stars is not available yet.'), findsNothing);

      // The next press asks the server again instead of answering from
      // memory: it may have learned the order since.
      final asked = reader.bookQueries.length;
      await tester.tap(find.text('STARS'));
      await _settle(tester);
      expect(reader.bookQueries.length, asked + 1);
      expect(reader.bookQueries.last.parameters, {'sort': 'stars'});
      expect(
        find.text('Sorting by stars is not available yet.'),
        findsOneWidget,
      );
      expect(_titles(tester), byGames);
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);

      // The server learns the order: the same header now sorts.
      reader.orderError = null;
      await tester.tap(find.text('STARS'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {'sort': 'stars'});
      expect(find.textContaining('is not available yet'), findsNothing);
      expect(
        tester.getRect(_glyph(SvgAsset.arrowDown)).right,
        lessThan(_ink(tester, find.text('STARS')).left),
      );
    });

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

    testWidgets('a read that fails for another reason can be asked again', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
        toaster: true,
      );
      reader.orderError = (query) => StateError('offline');

      await tester.tap(find.text('VIEWS'));
      await _settle(tester);

      expect(find.text('Could not sort by views. Try again.'), findsOneWidget);
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      expect(find.byType(CollectionCatalogRow), findsNWidgets(3));
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);

      reader.orderError = null;
      await tester.tap(find.text('VIEWS'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {'sort': 'views'});
      expect(_titles(tester).first, 'My 60 Memorable Games');
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
    });

    testWidgets('clearing the filters clears the order with them', (
      tester,
    ) async {
      final reader = FakeCollectionsReader();
      await _pump(
        tester,
        const CollectionsPane(),
        reader: reader,
        window: table,
      );

      await tester.tap(find.text('Filters'));
      await _settle(tester);
      await tester.enterText(find.byType(EditableText).last, 'B90');
      await tester.tap(find.text('Apply'));
      await _settle(tester);
      await tester.tap(find.text('GAMES'));
      await _settle(tester);
      expect(reader.bookQueries.last.parameters, {
        'eco': 'B90',
        'sort': 'games',
      });
      expect(reader.bookQueries.last.filterCount, 2);

      // An order alone is not a filter to clear: applying nothing keeps it.
      await tester.tap(find.text('Filters'));
      await _settle(tester);
      await tester.tap(find.text('Apply'));
      await _settle(tester);
      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);

      await tester.tap(find.text('Filters'));
      await _settle(tester);
      await tester.tap(find.text('Clear all'));
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await _settle(tester);

      expect(_glyph(SvgAsset.arrowDown), findsOneWidget);
      expect(_titles(tester), [
        'My 60 Memorable Games',
        'Zurich 1953',
        'Candidates Tournament 1962',
      ]);
      // forui's text field in a dialog trips a semantics assert under test.
    }, semanticsEnabled: false);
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
