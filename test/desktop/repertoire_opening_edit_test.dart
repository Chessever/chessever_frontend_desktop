import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_opening_picker.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/widgets/search/eco_browse_tree.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _account = 'user-1';

List<EcoBrowseNode> get _roots => ecoFilterBrowseTree()['A']!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  test('a multi-add saves all of its openings or none, and undoes', () async {
    final prefs =
        (await SharedPreferencesService.instance.ensureInitialized())!;
    await prefs.clear();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final notifier = c.read(myRepertoireProvider(_account).notifier);
    List<String> saved() => [
      for (final o in c.read(myRepertoireProvider(_account)).openings) o.id,
    ];
    final picks = [for (final n in _roots.take(6)) n.suggestion.selection];
    final ids = [for (final s in picks) RepertoireOpening(s).id];
    await notifier.applyEdits(add: [picks[0]], premium: false, whole: true);

    // Four more do not fit beside one; the removal in the batch waits too.
    final over = await notifier.applyEdits(
      add: picks.sublist(1),
      removeIds: {ids[0]},
      premium: false,
      whole: true,
    );
    expect(over.limited, isNotEmpty);
    expect(over.added, isEmpty);
    expect(saved(), [ids[0]]);

    // What fits is saved; one saved meanwhile is not saved twice.
    final fits = await notifier.applyEdits(
      add: picks.take(4).toList(),
      premium: false,
      whole: true,
    );
    expect(fits.duplicates, 1);
    expect(saved(), ids.take(4));

    // Undo takes out what that batch added and nothing else.
    await notifier.applyEdits(
      removeIds: {for (final o in fits.added) o.id},
      premium: false,
      whole: true,
    );
    expect(saved(), [ids[0]]);
  });

  group('a reader above the free limit (Premium ended)', () {
    final picks = [
      for (final n in ecoFilterBrowseTree().values.expand((n) => n).take(12))
        n.suggestion.selection,
    ];
    final ids = [for (final s in picks) RepertoireOpening(s).id];

    Future<MyRepertoireNotifier> holding(ProviderContainer c, int count) async {
      final prefs =
          (await SharedPreferencesService.instance.ensureInitialized())!;
      await prefs.clear();
      final notifier = c.read(myRepertoireProvider(_account).notifier);
      await notifier.applyEdits(add: picks.take(count).toList(), premium: true);
      return notifier;
    }

    List<String> saved(ProviderContainer c) => [
      for (final o in c.read(myRepertoireProvider(_account)).openings) o.id,
    ];

    test('Undo brings back what fits and keeps offering the rest', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final notifier = await holding(c, 10);
      final gone = picks.sublist(2, 10);
      await notifier.applyEdits(
        removeIds: ids.sublist(2, 10).toSet(),
        premium: false,
        whole: true,
      );
      final edit = await notifier.applyEdits(add: gone, premium: false);
      expect(saved(c), hasLength(freeRepertoireEntries));

      final undo = openingUndoOutcome(
        back: gone,
        out: const [],
        batch: (
          added: [for (final o in edit.added) o.selection],
          removed: const [],
          now: (saved: const [], room: 0),
          failed: const [],
          limited: edit.limited,
        ),
      );
      expect(undo.back, gone.sublist(2));
      expect(undo.error, contains('Couldn’t restore 6 openings'));

      // Nothing undone: all of it stays on offer, and the reader is told.
      final none = openingUndoOutcome(back: gone, out: [picks[0]], batch: null);
      expect(none.back, gone);
      expect(none.out, [picks[0]]);
      expect(none.error, isNotNull);
    });

    test('a tick is offered only when the save will take it', () async {
      for (final removing in [0, 1, 2, 3]) {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final notifier = await holding(c, 6);
        final fits = repertoireFits(
          repertoireRoom(openings: 6, positions: 0),
          adding: 0,
          removing: removing,
        );
        final edit = await notifier.applyEdits(
          add: [picks[11]],
          removeIds: ids.take(removing).toSet(),
          premium: false,
          whole: true,
        );
        expect(edit.added.isNotEmpty, fits, reason: '$removing removed');
      }
      // Removing alone always saves, still above the limit or not.
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final notifier = await holding(c, 6);
      await notifier.applyEdits(
        removeIds: {ids[0]},
        premium: false,
        whole: true,
      );
      expect(saved(c), ids.sublist(1, 6));
    });
  });
}
