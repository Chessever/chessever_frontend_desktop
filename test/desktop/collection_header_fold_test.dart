import 'package:chessever/desktop/panes/collections_pane.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/library/library_cloud_rows.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/collections_fakes.dart';
import 'support/current_broadcast_games.dart';

/// A collection with enough games for its table to scroll.
class _LongBook extends FakeCollectionsReader {
  @override
  Future<List<CollectionGame>> searchGames(
    String slug, {
    CollectionSearchQuery search = const CollectionSearchQuery(),
    String? playerKey,
  }) async {
    gameReads.add(slug);
    return [
      for (var i = 0; i < 80; i++)
        collectionGameFromCard(sampleCard(i, sectionId: 's1'), i)!,
    ];
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      currentBroadcastGames,
      collectionsReaderProvider.overrideWithValue(_LongBook()),
      favoriteEventsProvider.overrideWith(FakeFavoriteEvents.new),
      subscriptionProvider.overrideWith(
        (ref) => FakeSubscription(premiumSubscription),
      ),
      collectionWorkspaceArgsByTabIdProvider.overrideWith(
        (ref) => {
          't1': const CollectionWorkspaceArgs(
            slug: 'my-60-memorable-games',
            title: 'My 60 Memorable Games',
          ),
        },
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: CollectionWorkspacePane(tabId: 't1')),
      ),
    ),
  );
  await _settle(tester);
}

final _reveal = find.byKey(const ValueKey('collapsed-header-reveal'));
final _search = find.byKey(const ValueKey('collapsed-header-search'));

ScrollPosition _gamesTable(WidgetTester tester) =>
    Scrollable.of(
      tester.element(find.byKey(libraryDatabaseSavedRowKey('g0'))),
    ).position;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the games table folds the collection header into its bar', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(CollapsingHeaderLayout), findsOneWidget);
    expect(_reveal, findsNothing);
    final fieldTop = tester.getTopLeft(find.byType(TextField)).dy;
    final table = _gamesTable(tester);

    table.jumpTo(240);
    await _settle(tester);

    // Folded: the bar keeps the title, the tabs and the search button.
    expect(_reveal.hitTestable(), findsOneWidget);
    expect(_search.hitTestable(), findsOneWidget);
    expect(
      find.widgetWithText(DesktopToolbarPillButton, 'Players').hitTestable(),
      findsOneWidget,
    );
    expect(find.byType(TextField).hitTestable(), findsNothing);

    // Picking another game resets the preview's notation to its top; the
    // header stays folded, since only the table drives it.
    await tester.tap(find.byKey(libraryDatabaseSavedRowKey('g12')));
    await _settle(tester);
    expect(_reveal.hitTestable(), findsOneWidget);

    // The bar's search drops the header back with the field focused.
    await tester.tap(_search);
    await _settle(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode?.hasFocus, isTrue);
    expect(tester.getTopLeft(find.byType(TextField)).dy, fieldTop);

    // Back at the top of the list the header is docked again.
    FocusManager.instance.primaryFocus?.unfocus();
    table.jumpTo(0);
    await _settle(tester);
    expect(_reveal, findsNothing);
  });

  testWidgets('switching tabs from the folded bar opens the header', (
    tester,
  ) async {
    await _pump(tester);
    _gamesTable(tester).jumpTo(240);
    await _settle(tester);
    expect(_reveal.hitTestable(), findsOneWidget);

    await tester.tap(
      find.widgetWithText(DesktopToolbarPillButton, 'Players').hitTestable(),
    );
    await _settle(tester);

    expect(find.text('PLAYER'), findsOneWidget);
    expect(_reveal, findsNothing);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });
}
