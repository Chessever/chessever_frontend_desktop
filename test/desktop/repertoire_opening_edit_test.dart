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
}
