import 'package:chessever/desktop/panes/repertoire_pane.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/authentication/model/app_user.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/collections_fakes.dart';

const _account = 'user-1';
final _user = AppUser(id: _account, createdAt: DateTime.utc(2026));

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _check(String id) => _key('repertoire-opening-check-$id');
final _save = _key('repertoire-save-opening');
final _close = _key('repertoire-opening-close');

/// The tick of a saved opening in the section on top.
Finder _savedCheck(OpeningSearchSelection selection) =>
    _check('saved:${RepertoireOpening(selection).id}');

List<EcoBrowseNode> get _roots => ecoFilterBrowseTree()['A']!;

class _EmptyFeed extends RepertoireFeedNotifier {
  @override
  RepertoireFeedState build(RepertoireFeedKey arg) =>
      const RepertoireFeedState(loaded: true);
}

/// Opens Repertoire with [saved] openings and the opening picker over it.
Future<ProviderContainer> _openPicker(
  WidgetTester tester, {
  List<OpeningSearchSelection> saved = const [],
  bool premium = true,
}) async {
  final prefs = (await SharedPreferencesService.instance.ensureInitialized())!;
  await prefs.clear();
  await prefs.setString(
    repertoireOpeningsStorageKey(_account),
    RepertoireState(
      openings: [for (final s in saved) RepertoireOpening(s)],
    ).encode(),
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
        (ref) =>
            FakeSubscription(premium ? premiumSubscription : freeSubscription),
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
  await tester.tap(
    find.text(saved.isEmpty ? 'Add to Repertoire' : 'Add').first,
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(
    find.text(saved.isEmpty ? 'Add opening…' : 'Add or edit openings…'),
  );
  await tester.pumpAndSettle();
  return container;
}

List<OpeningSearchSelection> _openings(ProviderContainer c) => [
  for (final o in c.read(myRepertoireProvider(_account)).openings) o.selection,
];

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a save keeps the picker open to keep choosing', (tester) async {
    final c = await _openPicker(tester);
    await _tap(tester, _check(_roots[0].suggestion.id));
    await _tap(tester, _save);
    expect(_openings(c), hasLength(1));
    // Still on the picker, with the added opening marked.
    expect(find.text('Opening added'), findsOneWidget);
    expect(_save, findsOneWidget);
    expect(
      find.text('In your Repertoire', skipOffstage: false),
      findsOneWidget,
    );
    await _tap(tester, _check(_roots[1].suggestion.id));
    expect(find.text('Add 1 opening'), findsOneWidget);
    await _tap(tester, _save);
    expect(_openings(c), hasLength(2));
    expect(_save, findsOneWidget);
    // Done leaves.
    await _tap(tester, _close);
    expect(_save, findsNothing);
    expect(_openings(c), hasLength(2));
  });

  testWidgets('Select all ticks every search match and adds them in one save', (
    tester,
  ) async {
    final c = await _openPicker(tester);
    await tester.enterText(find.byType(TextField), 'Najdorf');
    await tester.pumpAndSettle();
    final matches = searchOpeningSuggestions('Najdorf', limit: 24);
    final ids = {for (final m in matches) RepertoireOpening(m.selection).id};
    await _tap(tester, _key('repertoire-opening-select-all'));
    expect(find.text('${ids.length} selected'), findsOneWidget);
    expect(find.text('Add ${ids.length} openings'), findsOneWidget);
    await _tap(tester, _save);
    expect(_openings(c).map((s) => RepertoireOpening(s).id).toSet(), ids);
    expect(find.text('${ids.length} openings added'), findsOneWidget);
    // Everything matched is now saved; nothing is left to select.
    expect(
      tester
          .widget<DesktopDialogButton>(_key('repertoire-opening-select-all'))
          .onPress,
      isNull,
    );
  });

  testWidgets(
    'edit mode lists saved openings ticked, adds and removes in one save, '
    'and Undo puts the removed back',
    (tester) async {
      final first = _roots[0].suggestion.selection;
      final second = _roots[1].suggestion.selection;
      final c = await _openPicker(tester, saved: [first, second]);
      expect(find.text('Edit openings'), findsOneWidget);
      expect(
        find.text('In your Repertoire', skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.widget<FCheckbox>(_savedCheck(first)).value, isTrue);
      expect(tester.widget<FCheckbox>(_savedCheck(first)).enabled, isTrue);

      // Untick a saved one, tick a new one.
      await _tap(tester, _savedCheck(first));
      expect(find.text('Will be removed'), findsWidgets);
      await _tap(tester, _check(_roots[2].suggestion.id));
      expect(find.text('Save 1 added, 1 removed'), findsOneWidget);
      // Nothing is written before the save.
      expect(_openings(c), hasLength(2));
      await _tap(tester, _save);
      final ids = _openings(c).map((s) => RepertoireOpening(s).id).toList();
      expect(ids, [
        RepertoireOpening(second).id,
        RepertoireOpening(_roots[2].suggestion.selection).id,
      ]);
      expect(find.text('1 opening added, 1 opening removed'), findsOneWidget);

      await _tap(tester, _key('repertoire-opening-undo'));
      expect(
        _openings(c).map((s) => RepertoireOpening(s).id),
        contains(RepertoireOpening(first).id),
      );
      expect(find.text('Restored 1 opening'), findsOneWidget);
      expect(_save, findsOneWidget);
    },
  );

  testWidgets(
    'Cancel drops unsaved ticks and leaves the repertoire as it was',
    (tester) async {
      final first = _roots[0].suggestion.selection;
      final c = await _openPicker(tester, saved: [first]);
      await _tap(tester, _savedCheck(first));
      await _tap(tester, _check(_roots[3].suggestion.id));
      expect(find.text('Cancel'), findsOneWidget);
      await _tap(tester, _close);
      expect(_save, findsNothing);
      expect(_openings(c).map((s) => RepertoireOpening(s).id), [
        RepertoireOpening(first).id,
      ]);
    },
  );

  testWidgets('Esc closes the picker without saving', (tester) async {
    final first = _roots[0].suggestion.selection;
    final c = await _openPicker(tester, saved: [first]);
    await _tap(tester, _check(_roots[3].suggestion.id));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_save, findsNothing);
    expect(_openings(c), hasLength(1));
  });

  testWidgets('Shift-click ticks every row between two clicks', (tester) async {
    await _openPicker(tester);
    await _tap(tester, _check(_roots[1].suggestion.id));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _tap(tester, _check(_roots[4].suggestion.id));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    for (var i = 0; i < 6; i++) {
      expect(
        tester
            .widget<FCheckbox>(
              find.byKey(
                ValueKey('repertoire-opening-check-${_roots[i].suggestion.id}'),
                skipOffstage: false,
              ),
            )
            .value,
        i >= 1 && i <= 4,
        reason: 'row $i',
      );
    }
    expect(find.text('4 selected'), findsOneWidget);
    expect(find.text('Add 4 openings'), findsOneWidget);
  });

  testWidgets('picks a save could not keep stay ticked and are marked', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final pick = _roots[0].suggestion;
    final kept = _roots[1].suggestion;
    final saved = <OpeningSearchSelection>[];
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
                            () => showRepertoireOpeningPicker(
                              context,
                              onSave: (add, remove) async {
                                // The first saves; the second fails.
                                saved.add(add.first);
                                return (
                                  added: 1,
                                  removed: const <OpeningSearchSelection>[],
                                  saved: [...saved],
                                  room: null,
                                  failed: add.skip(1).toList(),
                                  limited: const <OpeningSearchSelection>[],
                                );
                              },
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
    await _tap(tester, _check(pick.id));
    await _tap(tester, _check(kept.id));
    await _tap(tester, _save);
    expect(saved.single.filter, pick.filter);
    expect(find.textContaining('Couldn’t save 1 opening'), findsOneWidget);
    expect(find.text('Not saved'), findsOneWidget);
    expect(tester.widget<FCheckbox>(_check(kept.id)).value, isTrue);
    expect(find.text('Add 1 opening'), findsOneWidget);
  });

  test(
    'applyEdits writes adds and removals at once and stops at the limit',
    () async {
      final prefs =
          (await SharedPreferencesService.instance.ensureInitialized())!;
      await prefs.clear();
      final first = _roots[0].suggestion.selection;
      await prefs.setString(
        repertoireOpeningsStorageKey(_account),
        RepertoireState(
          openings: [
            for (final s in [
              first,
              ..._roots.skip(1).take(2).map((n) => n.suggestion.selection),
            ])
              RepertoireOpening(s),
          ],
        ).encode(),
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final notifier = c.read(myRepertoireProvider(_account).notifier);
      // Three saved, room for one more on the free plan; one removal frees
      // another, so two of the three adds fit.
      final adds = [
        for (final n in _roots.skip(3).take(3)) n.suggestion.selection,
      ];
      final edit = await notifier.applyEdits(
        add: adds,
        removeIds: {RepertoireOpening(first).id},
        premium: false,
      );
      expect(edit.failed, isFalse);
      expect(edit.removed.single.id, RepertoireOpening(first).id);
      expect(edit.added, hasLength(2));
      expect(edit.limited.single.filter, adds.last.filter);
      expect(c.read(myRepertoireProvider(_account)).openings, hasLength(4));
    },
  );
}
