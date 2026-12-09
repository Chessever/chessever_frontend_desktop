import 'dart:io';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Board save has no local-PGN scope or whole-database upload path', () {
    final pane = File('lib/desktop/panes/board_pane.dart').readAsStringSync();
    final menu =
        File('lib/desktop/widgets/board_context_menu.dart').readAsStringSync();
    expect(pane, isNot(contains('showBoardSaveScopeDialog')));
    expect(pane, isNot(contains('saveSourceDatabaseToCloud')));
    expect(menu, isNot(contains('Save entire PGN to cloud')));
    expect(menu, isNot(contains('onSaveSourceDatabaseToCloud')));
    expect(
      File('lib/desktop/widgets/board_save_scope_dialog.dart').existsSync(),
      isFalse,
    );
    // Keep the real single-game destination flow and existing save safeguards.
    expect(pane, contains('games: [gameSnapshot]'));
    expect(pane, contains('LibrarySaveDestinationMode.cloudAndLocal'));
    expect(pane, contains('unawaited(saveGameToLibraryAction())'));
    final saveEntry = pane.substring(
      pane.indexOf('Future<void> saveGameToLibraryAction()'),
      pane.indexOf('Future<void> savePgnAction()'),
    );
    // A collection game is saved only where the collection allows this
    // reader (CONTRACT §8); the refusal is the save half of the old export
    // refusal.
    expect(saveEntry, contains('if (refuseCollectionSave()) return;'));
    expect(saveEntry, contains('runBoardSave(saveGameToLibraryActionImpl)'));
  });

  test('annotated Event games save a detached user copy', () {
    expect(
      shouldUsePristineEventSourceForLibrarySave(
        canSaveSource: true,
        dirtySinceLoad: false,
        hasUserNags: false,
        hasCompletedReport: false,
      ),
      isTrue,
    );
    expect(
      shouldUsePristineEventSourceForLibrarySave(
        canSaveSource: true,
        dirtySinceLoad: true,
        hasUserNags: false,
        hasCompletedReport: false,
      ),
      isFalse,
    );
    expect(
      shouldUsePristineEventSourceForLibrarySave(
        canSaveSource: true,
        dirtySinceLoad: false,
        hasUserNags: true,
        hasCompletedReport: false,
      ),
      isFalse,
    );
    expect(
      shouldUsePristineEventSourceForLibrarySave(
        canSaveSource: true,
        dirtySinceLoad: false,
        hasUserNags: false,
        hasCompletedReport: true,
      ),
      isFalse,
    );
  });
}
