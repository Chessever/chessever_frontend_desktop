import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/shell/command_palette.dart';
import 'package:chessever/desktop/widgets/desktop_modal.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/widgets/search/search_result_model.dart';

void main() {
  final events = <WebEvent>[];
  setUp(() {
    events.clear();
    WebEvent.debugSink = (event, _) => events.add(event);
  });
  tearDown(() => WebEvent.debugSink = null);

  for (final reduce in [false, true]) {
    testWidgets(
      'palette uses short enter and exit or instant reduced motion ($reduce)',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: Builder(
                  builder:
                      (context) => TextButton(
                        onPressed:
                            () => CommandPalette.show(
                              context,
                              onSelectPane: (_) {},
                              onAction: (_) {},
                            ),
                        child: const Text('Search'),
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Search'));
        await tester.pump();
        final route =
            ModalRoute.of(tester.element(find.byType(CommandPalette)))!;
        expect(route, isA<DesktopDialogRoute<void>>());
        expect(
          route.transitionDuration,
          Duration(milliseconds: reduce ? 0 : 250),
        );
        expect(
          route.reverseTransitionDuration,
          Duration(milliseconds: reduce ? 0 : 150),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tapAt(const Offset(4, 4));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(CommandPalette), findsNothing);
      },
    );
  }

  testWidgets('Rankings activates from the command palette', (tester) async {
    DesktopPane? opened;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CommandPalette(
              onSelectPane: (pane) => opened = pane,
              onAction: (_) {},
              onDismiss: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final rankings = find.text('Open Rankings');
    await tester.scrollUntilVisible(
      rankings,
      120,
      scrollable:
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
    );
    await tester.pump();
    await tester.tap(rankings);
    await tester.pump();
    expect(opened, DesktopPane.rankings);
    expect(events, [WebEvent.searchResultSelect]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('command palette scrollbar thumb is attached to its list', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CommandPalette(
              onSelectPane: (_) {},
              onAction: (_) {},
              onDismiss: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar).first);
    final listView = tester.widget<ListView>(find.byType(ListView).first);

    expect(scrollbar.controller, isNotNull);
    expect(scrollbar.controller, same(listView.controller));
    expect(listView.primary, isFalse);
    expect(scrollbar.interactive, isTrue);
  });

  testWidgets(
    'phone palette scrolls through every result group above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.reset);
      var dismissals = 0;

      const event = GroupEventCardModel(
        id: 'test-event',
        title: 'Rapid Championship',
        dates: 'Dec 3',
        maxAvgElo: 2600,
        timeUntilStart: '',
        tourEventCategory: TourEventCategory.live,
        timeControl: 'Rapid',
        endDate: null,
        startDate: null,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseCombinedSearchProvider.overrideWith(
              (_, _) async => EnhancedSearchResult(
                tournamentResults: List.filled(
                  10,
                  const SearchResult(
                    tournament: event,
                    score: 90,
                    matchedText: 'Rapid Championship',
                    type: SearchResultType.tournament,
                  ),
                ),
                playerResults: const [
                  SearchResult(
                    tournament: event,
                    score: 80,
                    matchedText: 'Sample Player',
                    type: SearchResultType.player,
                    player: SearchPlayer(
                      id: 'sample-player',
                      name: 'Sample Player',
                      tournamentId: 'test-event',
                      tournamentName: 'Rapid Championship',
                    ),
                  ),
                ],
              ),
            ),
          ],
          child: MaterialApp(
            home: CommandPalette(
              onSelectPane: (_) {},
              onAction: (_) {},
              onDismiss: () => dismissals++,
            ),
          ),
        ),
      );
      await tester.pump();
      final field = find.byType(TextField);
      await tester.enterText(field, 'Rapid');
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();

      expect(find.text('Rapid Championship').first, findsOneWidget);
      expect(find.text('Live · Dec 3 · Rapid'), findsWidgets);
      final list = find.byType(ListView);
      expect(list, findsOneWidget);
      expect(tester.getRect(list).bottom, lessThanOrEqualTo(568 - 280));
      final player = find.text('Sample Player');
      await tester.scrollUntilVisible(
        player,
        120,
        scrollable:
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      expect(player.hitTestable(), findsOneWidget);
      expect(
        tester.widget<TextField>(field).textInputAction,
        TextInputAction.search,
      );

      final clear = find.byIcon(Icons.backspace_outlined);
      expect(tester.getSize(clear).shortestSide, greaterThan(0));
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller?.text, isEmpty);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(dismissals, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  testWidgets('phone keyboard search opens the full results once', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    final selected = <DesktopPane>[];
    var dismissals = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CommandPalette(
            onSelectPane: selected.add,
            onAction: (_) {},
            onDismiss: () => dismissals++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), '  World Cup  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(CommandPalette)),
    );
    expect(container.read(desktopGlobalSearchQueryProvider), 'World Cup');
    expect(selected, [DesktopPane.tournaments]);
    expect(events, [WebEvent.searchSubmit]);
    expect(dismissals, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'phone palette lists the named player above events and clears the dock',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.reset);

      GroupEventCardModel event(String id, String title) => GroupEventCardModel(
        id: id,
        title: title,
        dates: 'Dec 15',
        maxAvgElo: 2700,
        timeUntilStart: '',
        tourEventCategory: TourEventCategory.completed,
        timeControl: 'Blitz',
        endDate: null,
        startDate: null,
      );
      final titled = event('titled', 'Titled Tuesday December 15 2026');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseCombinedSearchProvider.overrideWith(
              (_, _) async => EnhancedSearchResult(
                tournamentResults: [
                  for (var i = 0; i < 10; i++)
                    SearchResult(
                      tournament: event('e$i', 'Titled Tuesday $i'),
                      score: 100,
                      matchedText: 'Titled Tuesday $i',
                      type: SearchResultType.tournament,
                    ),
                ],
                playerResults: [
                  SearchResult(
                    tournament: titled,
                    score: 80,
                    matchedText: 'Carlsen, Magnus',
                    type: SearchResultType.player,
                    player: const SearchPlayer(
                      id: 'carlsen',
                      name: 'Carlsen, Magnus',
                      tournamentId: 'titled',
                      tournamentName: 'Titled Tuesday',
                    ),
                  ),
                ],
              ),
            ),
          ],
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
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();

      final player = find.text('Carlsen, Magnus');
      expect(player.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(player).dy,
        lessThan(tester.getTopLeft(find.text('Titled Tuesday 0')).dy),
      );
      // Progress is the field's spinner alone: nothing covers a row.
      expect(find.text('Searching…'), findsNothing);
      // The panel ends above the floating dock.
      expect(
        tester.getRect(find.byType(ListView)).bottom,
        lessThanOrEqualTo(852 - commandPaletteCompactDockClearance - 12),
      );
      for (final label in ['Clear search', 'Close search']) {
        expect(
          tester.getSize(find.byKey(ValueKey('command-palette-$label'))),
          const Size.square(44),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  test('a player name leads the phone palette, an event name does not', () {
    expect(
      commandPalettePlayersLead(
        query: 'Carlsen',
        playerNames: ['Carlsen, Magnus'],
        eventNames: ['Titled Tuesday December 15 2026'],
      ),
      isTrue,
    );
    expect(
      commandPalettePlayersLead(
        query: 'magnus carl',
        playerNames: ['Nepomniachtchi, Ian', 'Carlsen, Magnus'],
        eventNames: const [],
      ),
      isTrue,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Norway',
        playerNames: ['Carlsen, Magnus'],
        eventNames: ['Norway Chess 2026'],
      ),
      isFalse,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Tata Steel',
        playerNames: ['Steel, Tata'],
        eventNames: ['Tata Steel Chess 2027'],
      ),
      isFalse,
    );
    expect(
      commandPalettePlayersLead(
        query: 'Carlsen',
        playerNames: const [],
        eventNames: ['Titled Tuesday'],
      ),
      isFalse,
    );
  });

  test('command palette routes local intake through PGN import only', () {
    expect(
      debugCommandPaletteEntryTitles(),
      containsAll(<String>['Open PGN on Board…', 'Import PGN in Library…']),
    );

    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Browse Local Chess Folder…')),
    );
    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Open Local Chess Files…')),
    );
    expect(
      debugCommandPaletteActionForTitle('Import PGN in Library…'),
      CommandAction.openLocalChessFiles,
    );
    expect(
      debugCommandPaletteEntryTitles(),
      isNot(contains('Open Opening Explorer')),
    );
  });

  test(
    'command palette retains hidden destinations without number shortcuts',
    () {
      for (final title in [
        'Open News',
        'Open Countrymen',
        'Open Favorites',
        'Open Collections',
        // Home's Discovery grid is Repertoire's door; the palette still
        // opens it.
        'Open Repertoire',
      ]) {
        expect(debugCommandPaletteEntryTitles(), contains(title));
        expect(
          debugCommandPaletteShortcutForTitle(title, isMacOS: false),
          isNull,
        );
        expect(
          debugCommandPaletteShortcutForTitle(title, isMacOS: true),
          isNull,
        );
      }
      const expected = {
        'Open Home': 1,
        'Open Events': 2,
        'Open Rankings': 4,
        'Open Library': 5,
        'Open Prepare': 6,
        'Open Board': 7,
        'Open Play': 8,
      };
      for (final entry in expected.entries) {
        expect(
          debugCommandPaletteShortcutForTitle(entry.key, isMacOS: false),
          'Ctrl+${entry.value}',
        );
        expect(
          debugCommandPaletteShortcutForTitle(entry.key, isMacOS: true),
          '⌘${entry.value}',
        );
      }
      expect(
        debugCommandPaletteShortcutForTitle(
          'Open Board Editor',
          isMacOS: false,
        ),
        isNull,
      );
    },
  );

  test('command palette arrow navigation wraps one row at a time', () {
    expect(
      nextCommandPaletteHighlight(current: null, itemCount: 5, direction: 1),
      0,
    );
    expect(
      nextCommandPaletteHighlight(current: null, itemCount: 5, direction: -1),
      4,
    );
    expect(
      nextCommandPaletteHighlight(current: 0, itemCount: 5, direction: -1),
      4,
    );
    expect(
      nextCommandPaletteHighlight(current: 4, itemCount: 5, direction: 1),
      0,
    );
    expect(
      nextCommandPaletteHighlight(current: null, itemCount: 0, direction: 1),
      isNull,
    );
  });

  test('command palette page navigation jumps by a larger clamped step', () {
    expect(
      pageCommandPaletteHighlight(current: null, itemCount: 20, direction: 1),
      3,
    );
    expect(
      pageCommandPaletteHighlight(current: null, itemCount: 20, direction: -1),
      16,
    );
    expect(
      pageCommandPaletteHighlight(current: 3, itemCount: 20, direction: 1),
      7,
    );
    expect(
      pageCommandPaletteHighlight(current: 3, itemCount: 20, direction: -1),
      0,
    );
    expect(
      pageCommandPaletteHighlight(current: 18, itemCount: 20, direction: 1),
      19,
    );
    expect(
      pageCommandPaletteHighlight(current: null, itemCount: 0, direction: 1),
      isNull,
    );
  });
}
