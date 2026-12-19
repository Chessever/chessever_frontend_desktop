import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:dartchess/dartchess.dart' show Square;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/collections_fakes.dart';

const _account = 'user-1';
final _user = AppUser(id: _account, createdAt: DateTime.utc(2026));

Finder _row(String id) => find.byKey(ValueKey('repertoire-opening-$id'));
Finder _check(String id) =>
    find.byKey(ValueKey('repertoire-opening-check-$id'));
Finder _toggle(String id) =>
    find.byKey(ValueKey('repertoire-opening-toggle-$id'));

/// The first top-level family of [volume] that has variations under it.
EcoBrowseNode _familyWithChildren(String volume) =>
    ecoFilterBrowseTree()[volume]!.firstWhere(
      (node) => node.children.isNotEmpty,
    );

class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) =>
      const RepertoireFeedState(loaded: true);
}

/// Opens the picker from a button; [result] receives what it resolves to.
Future<void> _openPicker(
  WidgetTester tester, {
  Set<String> savedIds = const {},
  int? room,
  required void Function(List<OpeningSearchSelection>) result,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: FTheme(
          data: FThemes.zinc.dark,
          child: Scaffold(
            body: Builder(
              builder:
                  (context) => Center(
                    child: GestureDetector(
                      onTap:
                          () async => result(
                            await showRepertoireOpeningPicker(
                              context,
                              savedIds: savedIds,
                              room: room,
                            ),
                          ),
                      child: const Text('open'),
                    ),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

Future<void> _play(WidgetTester tester, Square from, Square to) async {
  final rect = tester.getRect(find.byType(DesktopChessBoard));
  for (final square in [from, to]) {
    await tester.tapAt(
      rect.topLeft +
          Offset(
            (square.file + .5) * rect.width / 8,
            (7.5 - square.rank) * rect.height / 8,
          ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('playing moves finds and saves the matching opening', (
    tester,
  ) async {
    List<OpeningSearchSelection>? added;
    await _openPicker(tester, result: (value) => added = value);
    await _play(tester, Square.e2, Square.e4);
    await _play(tester, Square.c7, Square.c5);
    final position = repertoireLineEnd(['e4', 'c5'])!;
    final match = OpeningLineMatches.atPosition(position)[0];
    expect(find.text('Matching openings'), findsOneWidget);
    expect(
      tester.widget<DesktopChessBoard>(find.byType(DesktopChessBoard)).fen,
      position.fen,
    );
    await tester.tap(_row(match.id));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 opening'));
    await tester.pumpAndSettle();
    expect(added!.single.hierarchyLabel, match.hierarchyLabel);
    expect(added!.single.movePath, match.movePath);
  });

  testWidgets(
    'clicking a catalogue row loads a playable board at different widths',
    (tester) async {
      await _openPicker(tester, result: (_) {});
      final row = ecoFilterBrowseTree()['A']!.firstWhere(
        (node) =>
            node.suggestion.movePath.isNotEmpty &&
            repertoireLineEnd(node.suggestion.movePath) != null,
      );
      await tester.tap(_row(row.suggestion.id));
      await tester.pumpAndSettle();
      final position = repertoireLineEnd(row.suggestion.movePath)!;
      for (final size in const [
        Size(1024, 720),
        Size(768, 640),
        Size(480, 720),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(
          tester.widget<DesktopChessBoard>(find.byType(DesktopChessBoard)).fen,
          position.fen,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byIcon(Icons.undo_rounded));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DesktopChessBoard>(find.byType(DesktopChessBoard)).fen,
        isNot(position.fen),
      );
    },
  );

  testWidgets('an empty field shows the whole tree, every family collapsed', (
    tester,
  ) async {
    await _openPicker(tester, result: (_) {});

    // No empty state: the volumes and their families are listed.
    expect(find.textContaining('Type at least'), findsNothing);
    expect(find.text('Flank Openings'), findsOneWidget);
    final family = _familyWithChildren('A');
    final child = family.children.first.suggestion.id;
    expect(_row(family.suggestion.id), findsOneWidget);
    expect(_row(child), findsNothing);

    // Its arrow opens it, and closes it again.
    await tester.tap(_toggle(family.suggestion.id));
    await tester.pumpAndSettle();
    expect(_row(child), findsOneWidget);
    await tester.tap(_toggle(family.suggestion.id));
    await tester.pumpAndSettle();
    expect(_row(child), findsNothing);
  });

  testWidgets('a search opens the branch that leads to its match', (
    tester,
  ) async {
    await _openPicker(tester, result: (_) {});
    await _type(tester, 'Najdorf');

    final results = searchOpeningSuggestions('Najdorf', limit: 24);
    expect(results, isNotEmpty);
    final match = results.first;
    expect(_row(match.id), findsOneWidget);
    // The rows above it lead from its family down to it.
    final code = ecoFilterBrowseTree()['B']!;
    EcoBrowseNode? find_(List<EcoBrowseNode> nodes, String id) {
      for (final node in nodes) {
        if (node.suggestion.id == id) return node;
        final hit = find_(node.children, id);
        if (hit != null) return hit;
      }
      return null;
    }

    final anchor = find_(code, match.id) ?? find_(code, match.filter.code!);
    expect(anchor, isNotNull);
    for (final ancestor in anchor!.ancestorIds) {
      expect(_row(ancestor), findsOneWidget);
    }
    expect(find.text('Flank Openings'), findsNothing);

    // Clearing the field goes back to the collapsed tree.
    await _type(tester, '');
    expect(find.text('Flank Openings'), findsOneWidget);
    expect(_row(match.id), findsNothing);
  });

  testWidgets('ticks add every opening in one action; a family is one entry', (
    tester,
  ) async {
    List<OpeningSearchSelection>? added;
    await _openPicker(tester, result: (value) => added = value);

    expect(find.text('0 selected'), findsOneWidget);
    final family = _familyWithChildren('A');
    await tester.tap(_check(family.suggestion.id));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    // Ticking a family ticks no child.
    await tester.tap(_toggle(family.suggestion.id));
    await tester.pumpAndSettle();
    final child = family.children.first.suggestion.id;
    expect(
      tester.widget<FCheckbox>(_check(child)).value,
      isFalse,
      reason: 'the family is one entry',
    );

    // A pick found by search stays ticked once the field is cleared.
    await _type(tester, 'Najdorf');
    final line = searchOpeningSuggestions('Najdorf', limit: 24).first;
    await tester.tap(_check(line.id));
    await tester.pumpAndSettle();
    await _type(tester, '');
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Add 2 openings'));
    await tester.pumpAndSettle();
    expect(added, hasLength(2));
    expect(added!.first.filter, family.suggestion.filter);
    expect(added!.last.filter, line.filter);
    expect(added!.last.hierarchyLabel, line.hierarchyLabel);
  });

  testWidgets('a saved opening reads as in Repertoire and cannot be ticked', (
    tester,
  ) async {
    final family = _familyWithChildren('A');
    await _openPicker(
      tester,
      savedIds: {RepertoireOpening(family.suggestion.selection).id},
      result: (_) {},
    );
    final check = tester.widget<FCheckbox>(_check(family.suggestion.id));
    expect(check.value, isTrue);
    expect(check.enabled, isFalse);
    expect(find.text('In Repertoire'), findsOneWidget);
    expect(find.text('0 selected'), findsOneWidget);
  });

  testWidgets('the keyboard walks, opens, ticks and adds', (tester) async {
    List<OpeningSearchSelection>? added;
    await _openPicker(tester, result: (value) => added = value);
    final first = ecoFilterBrowseTree()['A']!.first;
    final family = _familyWithChildren('A');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(tester.widget<FCheckbox>(_check(first.suggestion.id)).value, isTrue);

    // Down to the first family with variations, open it with Right.
    var steps = 0;
    for (final node in ecoFilterBrowseTree()['A']!) {
      if (node == family) break;
      steps++;
    }
    for (var i = 0; i < steps; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(_row(family.children.first.suggestion.id), findsOneWidget);
    // Left closes it again.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_row(family.children.first.suggestion.id), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(added, hasLength(1));
    expect(added!.single.filter, first.suggestion.filter);
  });

  testWidgets('a free reader ticks no more than the room left', (tester) async {
    await _openPicker(tester, room: 1, result: (_) {});
    final roots = ecoFilterBrowseTree()['A']!;
    await tester.tap(_check(roots[0].suggestion.id));
    await tester.pumpAndSettle();
    await tester.tap(_check(roots[1].suggestion.id));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FCheckbox>(_check(roots[1].suggestion.id)).value,
      isFalse,
    );
    expect(find.textContaining('Premium keeps any number'), findsOneWidget);
  });

  testWidgets('Add openings saves every tick to the repertoire at once', (
    tester,
  ) async {
    final prefs =
        (await SharedPreferencesService.instance.ensureInitialized())!;
    await prefs.clear();
    await prefs.setString(
      repertoireOpeningsStorageKey(_account),
      RepertoireState(openings: const []).encode(),
    );
    await prefs.setString(
      repertoirePositionsStorageKey(_account),
      encodeRepertoirePositions(const []),
    );
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(_user),
        subscriptionProvider.overrideWith(
          (ref) => FakeSubscription(premiumSubscription),
        ),
        repertoireFeedProvider.overrideWith(_EmptyFeed.new),
      ],
    );
    addTearDown(container.dispose);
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

    await tester.tap(find.text('Add to Repertoire'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Add opening…'));
    await tester.pumpAndSettle();

    final roots = ecoFilterBrowseTree()['A']!;
    for (final root in roots.take(3)) {
      await tester.tap(_check(root.suggestion.id));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Add 3 openings'));
    await tester.pumpAndSettle();

    final saved = container.read(myRepertoireProvider(_account)).openings;
    expect(saved.map((opening) => opening.selection.filter), [
      for (final root in roots.take(3)) root.suggestion.filter,
    ]);
    expect(find.text('3 openings added'), findsOneWidget);
    // Each saved opening now reads as in Repertoire twice: in the section
    // of saved openings on top and on its own tree row, both still ticked.
    expect(find.text('In your Repertoire'), findsOneWidget);
    expect(find.text('In Repertoire'), findsNWidgets(6));
    expect(
      tester.widget<FCheckbox>(_check(roots.first.suggestion.id)).value,
      isTrue,
    );
    await tester.tap(_check(roots[3].suggestion.id));
    await tester.pumpAndSettle();
    expect(find.text('3 openings added'), findsNothing);
    await tester.tap(find.text('Add 1 opening'));
    await tester.pumpAndSettle();
    expect(find.text('Opening added'), findsOneWidget);
    expect(
      container.read(myRepertoireProvider(_account)).openings,
      hasLength(4),
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Opening added'), findsNothing);
    expect(find.text('All games'), findsWidgets);
    expect(find.text('← All games'), findsNothing);
  });
}
