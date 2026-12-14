import 'dart:ui' show CheckedState;

import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/board_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/collections_fakes.dart';

const _account = 'user-1';

final _user = AppUser(id: _account, createdAt: DateTime.utc(2026));

RepertoireOpening get _najdorf =>
    RepertoireOpening.fromJson({
      'eco': 'B90',
      'label': 'Sicilian Najdorf',
      'moves': [
        'e4',
        'c5',
        'Nf3',
        'd6',
        'd4',
        'cxd4',
        'Nxd4',
        'Nf6',
        'Nc3',
        'a6',
      ],
      'aggregate': false,
    })!;

RepertoirePosition get _carlsbad =>
    RepertoirePosition.fromJson({
      'fen':
          repertoireLineEnd([
            'd4',
            'd5',
            'c4',
            'e6',
            'Nc3',
            'Nf6',
            'cxd5',
            'exd5',
          ])!.fen,
      'title': 'Carlsbad',
      'moves': ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'],
    })!;

RepertoirePosition get _iqp =>
    RepertoirePosition.fromJson({
      'fen': repertoireLineEnd(['d4', 'd5', 'c4', 'e6', 'Nc3', 'c5'])!.fen,
      'title': 'My IQP',
      'moves': ['d4', 'd5', 'c4', 'e6', 'Nc3', 'c5'],
    })!;

/// A feed that answers at once with no game: the pane's own layout is what
/// these tests read.
class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) =>
      const RepertoireFeedState(loaded: true);
}

Future<SharedPreferences> _prefs({
  List<RepertoireOpening> openings = const [],
  List<RepertoirePosition> positions = const [],
}) async {
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  await prefs.setString(
    repertoireOpeningsStorageKey(_account),
    RepertoireState(openings: openings).encode(),
  );
  await prefs.setString(
    repertoirePositionsStorageKey(_account),
    encodeRepertoirePositions(positions),
  );
  return prefs;
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Size size,
  bool premium = false,
  RepertoireFocusRequest? focus,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(_user),
      subscriptionProvider.overrideWith(
        (ref) =>
            FakeSubscription(premium ? premiumSubscription : freeSubscription),
      ),
      repertoireFeedProvider.overrideWith(_EmptyFeed.new),
    ],
  );
  addTearDown(container.dispose);
  if (focus != null) {
    container.read(repertoireFocusRequestProvider.notifier).state = focus;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return FTheme(
              data: FThemes.zinc.dark,
              child: FToaster(
                child: const Scaffold(body: RepertoirePane(tabId: 'tab')),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('nothing saved: a real board, one line and one way in', (
    tester,
  ) async {
    await _prefs();
    await _pump(tester, size: const Size(1400, 900));

    expect(find.text('Follow your openings'), findsOneWidget);
    expect(find.text('Add to Repertoire'), findsOneWidget);
    // No star and no saved list before there is anything to star.
    expect(find.text('Star'), findsNothing);
    expect(find.text('All games'), findsNothing);

    await tester.tap(find.text('Add to Repertoire'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add opening…'), findsOneWidget);
    expect(find.text('Add position…'), findsOneWidget);
  });

  testWidgets('wide: the saved list beside the games, the phone\'s gate', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(tester, size: const Size(1400, 900));

    // The list and the games side by side; no Games/Saved switch.
    expect(
      find.bySemanticsLabel('All games in your repertoire'),
      findsOneWidget,
    );
    expect(find.text('Openings'), findsOneWidget);
    expect(find.text('Positions'), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    expect(
      find.textContaining('2 of $freeRepertoireEntries free'),
      findsOneWidget,
    );

    // A free reader with an opening saved lands on a position's free games.
    expect(find.text('My IQP'), findsNWidgets(2));
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Opening games in Repertoire are Premium'), findsNothing);

    // The whole repertoire and the opening ask for Premium, inline.
    await tester.tap(find.bySemanticsLabel('All games in your repertoire'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Opening games in Repertoire are Premium'),
      findsOneWidget,
    );
    expect(find.text('View plans'), findsOneWidget);

    await tester.tap(find.text('Sicilian Najdorf'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Opening games in Repertoire are Premium'),
      findsOneWidget,
    );
    // The opening's name, code and where its line stops.
    expect(find.text('B90 · After 5...a6'), findsWidgets);
  });

  testWidgets('Premium opens every feed', (tester) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(tester, size: const Size(1400, 900), premium: true);

    expect(find.text('Opening games in Repertoire are Premium'), findsNothing);
    expect(
      find.text('No recent games in your repertoire yet.'),
      findsOneWidget,
    );
    expect(find.text('Newest first'), findsOneWidget);
    expect(find.text('Pace and rating'), findsOneWidget);
    // No allowance line with Premium.
    expect(find.textContaining('of $freeRepertoireEntries free'), findsNothing);
  });

  testWidgets('a repertoire of positions alone shows its games free', (
    tester,
  ) async {
    await _prefs(positions: [_iqp]);
    await _pump(tester, size: const Size(1400, 900));
    expect(find.text('Opening games in Repertoire are Premium'), findsNothing);
    expect(
      find.text('No recent games in your repertoire yet.'),
      findsOneWidget,
    );
  });

  testWidgets('narrow: Games and Saved slide, an entry opens and comes back', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(tester, size: const Size(820, 900), premium: true);

    expect(find.text('Games'), findsWidgets);
    expect(find.text('Saved'), findsWidgets);
    expect(
      find.text('No recent games in your repertoire yet.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Saved').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('Openings'), findsOneWidget);

    await tester.tap(find.text('My IQP'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    // The entry, under its board, with the way back.
    expect(find.text('No recent games here yet.'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DesktopTooltip &&
            widget.message == 'Back to the whole repertoire',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('All games').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(
      find.text('No recent games in your repertoire yet.'),
      findsOneWidget,
    );
  });

  testWidgets('Remove asks first, then removes with Undo', (tester) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    final container = await _pump(tester, size: const Size(1400, 900));

    // Landed on the position.
    await tester.tap(find.text('Remove'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove from Repertoire?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(container.read(repertoirePositionsProvider(_account)), isEmpty);
    expect(find.text('Position removed'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(
      container.read(repertoirePositionsProvider(_account)).single.title,
      'My IQP',
    );
  });

  testWidgets('a link naming an entry opens it', (tester) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(
      tester,
      size: const Size(1400, 900),
      premium: true,
      focus: RepertoireFocusRequest(ecoCode: 'b90'),
    );
    await tester.pump();
    // The Najdorf, named by its code, under its board and its line.
    expect(find.text('No recent games here yet.'), findsOneWidget);
    expect(find.text('Sicilian Najdorf'), findsNWidgets(2));
    expect(find.text('Every game that reached this position'), findsOneWidget);
  });

  testWidgets('the board menu offers Save position to Repertoire', (
    tester,
  ) async {
    var saved = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder:
                  (context, ref, _) => Center(
                    child: TextButton(
                      onPressed:
                          () => showBoardContextMenu(
                            ref,
                            context,
                            position: const Offset(100, 100),
                            onShareGame: () {},
                            onFlipBoard: () {},
                            onToggleBoardFocus: () {},
                            onCopyPgn: () {},
                            onCopyFen: () {},
                            onSavePgn: () {},
                            onSaveGameToLibrary: () {},
                            onOpenBoardSettings: () {},
                            onOpenPositionSetup: () {},
                            canCopyOrSavePgn: true,
                            boardFocusMode: false,
                            onSaveToRepertoire: () => saved++,
                          ),
                      child: const Text('menu'),
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('menu'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Save position to Repertoire…'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(saved, 1);
    // The shortcut map's own load settles before the test ends.
    await tester.pump(const Duration(seconds: 5));
  });

  Finder row(String id) => find.byKey(ValueKey('repertoire_row:$id'));

  double moreOpacity(WidgetTester tester, String id) =>
      tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.descendant(
                    of: row(id),
                    matching: find.byIcon(Icons.more_vert_rounded),
                  ),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;

  /// The row's own focus node: the one its tap target holds.
  FocusNode rowFocus(WidgetTester tester, String title) =>
      Focus.of(tester.element(find.text(title).first));

  testWidgets('More is drawn on touch, and with a mouse on hover or focus', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(tester, size: const Size(1400, 900), premium: true);

    // No mouse: nothing to hover with, so every row shows its More button.
    expect(moreOpacity(tester, _najdorf.id), 1);
    expect(moreOpacity(tester, _iqp.id), 1);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1300, 850));
    addTearDown(mouse.removePointer);
    await tester.pump(const Duration(milliseconds: 300));
    expect(moreOpacity(tester, _najdorf.id), 0);

    // The keyboard reaching the row draws it.
    rowFocus(tester, 'Sicilian Najdorf').requestFocus();
    await tester.pump(const Duration(milliseconds: 300));
    expect(moreOpacity(tester, _najdorf.id), 1);
    expect(moreOpacity(tester, _iqp.id), 0);

    // So does the pointer.
    await mouse.moveTo(tester.getCenter(row(_iqp.id)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(moreOpacity(tester, _iqp.id), 1);

    // Screen readers can remove from the row itself.
    expect(find.bySemanticsLabel('More for My IQP'), findsOneWidget);
  });

  testWidgets('Delete removes the focused row, Undo brings it back', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp, _carlsbad]);
    final container = await _pump(
      tester,
      size: const Size(1400, 900),
      premium: true,
    );

    rowFocus(tester, 'My IQP').requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(
      container
          .read(repertoirePositionsProvider(_account))
          .map((position) => position.title),
      ['Carlsbad'],
    );
    expect(find.text('Position removed'), findsOneWidget);
    // The keyboard moves on to the next row, so Delete can go again.
    expect(rowFocus(tester, 'Carlsbad').hasFocus, isTrue);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(
      container
          .read(repertoirePositionsProvider(_account))
          .map((position) => position.title),
      ['Carlsbad', 'My IQP'],
    );
  });

  testWidgets('Select checks several rows and removes them under one Undo', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp, _carlsbad]);
    final container = await _pump(
      tester,
      size: const Size(1400, 900),
      premium: true,
    );

    await tester.tap(find.byKey(const ValueKey('repertoire_select')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove'), findsOneWidget);
    // Checking replaces the More buttons.
    expect(find.byIcon(Icons.more_vert_rounded), findsNothing);

    await tester.tap(row(_najdorf.id));
    await tester.tap(row(_iqp.id));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove 2'), findsOneWidget);
    expect(
      tester.getSemantics(row(_iqp.id)).flagsCollection.isChecked,
      CheckedState.isTrue,
    );

    await tester.tap(find.text('Remove 2'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(container.read(myRepertoireProvider(_account)).openings, isEmpty);
    expect(
      container
          .read(repertoirePositionsProvider(_account))
          .map((position) => position.title),
      ['Carlsbad'],
    );
    expect(find.text('1 opening and 1 position removed'), findsOneWidget);
    // Back out of selecting once the rows left.
    expect(find.text('Remove 2'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(
      container.read(myRepertoireProvider(_account)).openings.single.id,
      _najdorf.id,
    );
    expect(container.read(repertoirePositionsProvider(_account)), hasLength(2));
  });

  testWidgets('Cmd or Ctrl click starts a selection; Esc leaves it', (
    tester,
  ) async {
    await _prefs(openings: [_najdorf], positions: [_iqp, _carlsbad]);
    final container = await _pump(
      tester,
      size: const Size(1400, 900),
      premium: true,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row(_iqp.id));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove 1'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(row(_carlsbad.id));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove 2'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove 2'), findsNothing);
    expect(find.byKey(const ValueKey('repertoire_select')), findsOneWidget);

    // Delete with rows checked removes the checked rows, not the focused one.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(row(_najdorf.id));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(container.read(myRepertoireProvider(_account)).openings, isEmpty);
    expect(container.read(repertoirePositionsProvider(_account)), hasLength(2));
    expect(find.text('Opening removed'), findsOneWidget);
  });

  testWidgets('the row menu offers Select several and Remove', (tester) async {
    await _prefs(openings: [_najdorf], positions: [_iqp]);
    await _pump(tester, size: const Size(1400, 900), premium: true);

    await tester.tap(find.bySemanticsLabel('More for Sicilian Najdorf'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('See games'), findsOneWidget);
    expect(find.text('Remove opening'), findsOneWidget);
    await tester.tap(find.text('Select several…'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove 1'), findsOneWidget);
  });

  test('a mixed removal names both kinds', () {
    expect(
      repertoireRemovedMessage(openings: 2, positions: 0),
      '2 openings removed',
    );
    expect(
      repertoireRemovedMessage(openings: 1, positions: 3),
      '1 opening and 3 positions removed',
    );
  });

  test('every match the pane keys a feed by is stable', () {
    expect(
      RepertoireFeedKey(_najdorf.match, const RepertoireFeedFilter()),
      RepertoireFeedKey(_najdorf.match, const RepertoireFeedFilter()),
    );
    expect(RepertoireMatch.empty.isEmpty, isTrue);
  });
}
