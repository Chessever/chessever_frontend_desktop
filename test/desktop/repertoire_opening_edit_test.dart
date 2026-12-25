import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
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
}
