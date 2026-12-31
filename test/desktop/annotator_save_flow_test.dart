import 'package:forui/forui.dart';
import 'dart:async';
import 'dart:io';
import 'package:chessever/desktop/services/local_library_writer.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chessever/desktop/state/local_library_registry.dart';
import 'package:chessever/desktop/state/my_databases_focus.dart';
import 'package:chessever/desktop/services/board_opening_metadata.dart';
import 'package:chessever/desktop/services/library_quick_import.dart';
import 'package:chessever/desktop/widgets/library/library_game_dialogs.dart';
import 'package:chessever/desktop/widgets/library/library_save_to_folder_dialog.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/library/providers/library_folders_provider.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/desktop/widgets/pgn_attribution_editor.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/desktop/services/board_report_output.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';

const importedPgn =
    '[White "White"]\n[Black "Black"]\n[Annotator "Original author"]\n'
    '[WhiteTeam "White club"]\n[BlackTeam "Black club"]\n[Source "Original source"]\n'
    '[TimeControl "60+2"]\n\n1. e4 {Original comment [%clk 0:00:59]} e5 *';

class FixtureDatabase implements AppDatabase {
  @override
  Future<T?> getJson<T>(String key) async => null;
  @override
  Future<void> setJson(String key, Object value) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class StoredLibrariesDatabase extends FixtureDatabase {
  StoredLibrariesDatabase(this.libraries);

  List<dynamic> libraries;

  @override
  Future<T?> getJson<T>(String key) async =>
      key == 'desktop.local_libraries.v1' ? libraries as T : null;
  @override
  Future<void> setJson(String key, Object value) async {
    if (key == 'desktop.local_libraries.v1') libraries = value as List<dynamic>;
  }
}

Future<void> openSave(
  WidgetTester tester, {
  AppDatabase? database,
  void Function(ChessGame)? onUpdate,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final db = database ?? FixtureDatabase();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryFoldersStreamProvider.overrideWith((ref) => Stream.value([])),
        myDatabasesFocusProvider.overrideWith(
          (ref) => MyDatabasesFocusNotifier(db),
        ),
        localLibraryRegistryProvider.overrideWith(
          (ref) => LocalLibraryRegistryNotifier(db),
        ),
        libraryRepositoryProvider.overrideWith(
          (ref) => throw StateError('No backend in widget tests'),
        ),
      ],
      child: MaterialApp(
        builder:
            (context, child) => FTheme(
              data: FThemes.zinc.dark,
              child: FToaster(child: child!),
            ),
        home: Scaffold(
          body: Consumer(
            builder:
                (context, ref, _) => TextButton(
                  onPressed:
                      () => unawaited(
                        showLibrarySaveToFolderDialog(
                          context: context,
                          ref: ref,
                          games: [ChessGame.fromPgn('fixture', importedPgn)],
                          updateTarget: LibraryUpdateTarget(
                            title: 'Original',
                            subtitle: 'Fixture',
                            onUpdate: (games) async {
                              onUpdate?.call(games);
                            },
                          ),
                        ),
                      ),
                  child: const Text('Open save'),
                ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open save'));
  await tester.pumpAndSettle();
}

// forui 0.16's FTextField inside a dialog route trips Flutter's semantics
// assert (`node.isMergedIntoParent`) under test, so the tests that open those
// fields run with semantics off, as in library_book_dialog_test. That assert
// also aborts the frame before inactive elements are unmounted, which is what
// made a later tap report "Looking up a deactivated widget's ancestor"; with
// the frame completing, collapsing a section with a focused field is clean.
void main() {
  Future<void> setField(WidgetTester tester, String tag, String value) async {
    final input = find.descendant(
      of: find.byKey(ValueKey('pgn-$tag')),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(input);
    await tester.enterText(input, value);
  }

  test(
    'cloud insert and update payloads retain author edits and explicit team clearing',
    () {
      final original = ChessGame.fromPgn('fixture', importedPgn);
      final draft = PgnAttributionController(original.metadata);
      addTearDown(draft.dispose);
      draft.field('Annotator').text = 'Cloud author';
      draft.field('BlackTeam').text = '';
      final edited = original.copyWith(
        metadata: draft.applyTo(original.metadata),
      );
      final saved = SavedAnalysis(
        id: 'row',
        userId: 'test-user',
        title: 'fixture',
        chessGame: edited,
        analysisState: const {},
        variationComments: const {},
        lastViewedPosition: -1,
        tags: const [],
        isFavorite: false,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      for (final payload in [saved.toSupabaseInsert(), saved.toSupabase()]) {
        final reopened = ChessGame.fromJson(
          payload['chess_game'] as Map<String, dynamic>,
        );
        expect(reopened.metadata['Annotator'], 'Cloud author');
        expect(reopened.metadata.containsKey('BlackTeam'), isFalse);
        expect(reopened.metadata['WhiteTeam'], 'White club');
        expect(reopened.metadata['Source'], 'Original source');
        expect(reopened.mainline.first.clockTime, '0:00:59');
      }
      expect(original.metadata['BlackTeam'], 'Black club');
    },
  );

  test(
    'real local PGN writer persists edited optional tags and clearing at a fresh private path',
    () async {
      final root =
          Platform.environment['CHESSEVER_TEST_TMP'] ??
          Platform.environment['TMPDIR'] ??
          Directory.systemTemp.path;
      final directory = await Directory(root).createTemp('annotator-local-');
      addTearDown(() => directory.delete(recursive: true));
      final original = ChessGame.fromPgn('fixture', importedPgn);
      final draft = PgnAttributionController(original.metadata);
      addTearDown(draft.dispose);
      draft.field('Annotator').text = 'Local author';
      draft.field('Source').text = '';
      final edited = original.copyWith(
        metadata: draft.applyTo(original.metadata),
      );
      final file = File('${directory.path}/attribution.pgn');
      final outcome = await LocalLibraryWriter(
        folderPath: file.path,
      ).writeGames([edited]);
      expect(outcome.writtenPaths, [file.path]);
      expect(outcome.errorMessage, isNull);
      final reopened = ChessGame.fromPgn('reopened', await file.readAsString());
      expect(reopened.metadata['Annotator'], 'Local author');
      expect(reopened.metadata.containsKey('Source'), isFalse);
      expect(reopened.metadata['WhiteTeam'], 'White club');
      expect(reopened.metadata['BlackTeam'], 'Black club');
      expect(reopened.mainline.first.clockTime, '0:00:59');
      expect(exportGameToPgn(reopened), contains('Original comment'));
    },
  );

  testWidgets(
    'the X on a local database only takes it off the list, with Undo',
    semanticsEnabled: false,
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('save-list-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/repertoire.pgn')
        ..writeAsStringSync(importedPgn);
      final db = StoredLibrariesDatabase([
        {'path': file.path, 'addedAt': '2026-12-30T00:00:00.000'},
      ]);
      await openSave(tester, database: db);
      final row = find.text(file.path);
      expect(row, findsOneWidget);

      await tester.ensureVisible(row);
      await tester.tap(find.byKey(ValueKey('save-list-remove-${file.path}')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(row, findsNothing);
      expect(file.readAsStringSync(), importedPgn);
      // Still in the Library, and still off this list after a restart.
      final stored = LocalLibraryEntry.fromJson(
        (db.libraries.single as Map).cast<String, dynamic>(),
      );
      expect(stored.path, file.path);
      expect(stored.hiddenFromSaveList, isTrue);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(row, findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    },
  );

  for (final tag in PgnAttributionController.labels.keys) {
    test(
      'committed clear of $tag rebases cleanly but preserves a later edit',
      () {
        final before = ChessGame.fromPgn('fixture', importedPgn);
        final draft = PgnAttributionController(before.metadata);
        addTearDown(draft.dispose);
        draft.field(tag).text = '';
        final saved = ChessGame.fromPgn(
          'saved',
          exportGameToPgn(
            before.copyWith(metadata: draft.applyTo(before.metadata)),
          ),
        );
        // Every PGN game carries a Site, so a cleared one is written as "?".
        final blank = tag == 'Site' ? '?' : null;
        expect(saved.metadata[tag], blank);
        final rebased = rebaseBoardAfterSavedSnapshot(
          before: before,
          saved: saved,
          current: before,
        );
        expect(rebased.metadata[tag], blank);
        expect(
          shouldConfirmBoardAnalysisDiscard(
            dirtySinceLoad: true,
            currentPgn: exportGameToPgn(rebased),
            lastAppliedPgn: importedPgn,
            lastSavedAnalysisPgn: exportGameToPgn(saved),
          ),
          isFalse,
        );
        final later = before.copyWith(
          metadata: {...before.metadata, tag: 'Later edit', 'isLiveGame': true},
        );
        final preserved = rebaseBoardAfterSavedSnapshot(
          before: before,
          saved: saved,
          current: later,
        );
        expect(preserved.metadata[tag], 'Later edit');
        expect(preserved.metadata['isLiveGame'], isTrue);
        expect(
          shouldConfirmBoardAnalysisDiscard(
            dirtySinceLoad: true,
            currentPgn: exportGameToPgn(preserved),
            lastAppliedPgn: importedPgn,
            lastSavedAnalysisPgn: exportGameToPgn(saved),
          ),
          isTrue,
        );
      },
    );
  }

  testWidgets(
    'update action receives edited and explicitly cleared headers even after both sections collapse',
    semanticsEnabled: false,
    (tester) async {
      ChessGame? saved;
      await openSave(tester, onUpdate: (value) => saved = value);
      await tester.ensureVisible(find.text('Annotator, teams and site'));
      await tester.tap(find.text('Annotator, teams and site'));
      await tester.pumpAndSettle();
      await setField(tester, 'Annotator', 'New author');
      await setField(tester, 'WhiteTeam', 'New white club');
      await setField(tester, 'BlackTeam', '');
      await setField(tester, 'Source', 'New source');
      // The section collapses while one of its fields still has focus.
      final sourceField = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(const ValueKey('pgn-Source')),
          matching: find.byType(EditableText),
        ),
      );
      expect(sourceField.widget.focusNode.hasFocus, isTrue);
      await tester.ensureVisible(find.text('Annotator, teams and site'));
      await tester.tap(find.text('Annotator, teams and site'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pgn-Source')), findsNothing);
      await tester.ensureVisible(find.text('GAME DETAILS'));
      await tester.tap(find.text('GAME DETAILS'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Update game'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.metadata['Annotator'], 'New author');
      expect(saved!.metadata['WhiteTeam'], 'New white club');
      expect(saved!.metadata.containsKey('BlackTeam'), isFalse);
      expect(saved!.metadata['Source'], 'New source');
      expect(saved!.mainline.first.clockTime, '0:00:59');
      expect(exportGameToPgn(saved!), contains('Original comment'));
    },
  );

  testWidgets(
    'untouched collapsed update preserves imported author and teams',
    (tester) async {
      ChessGame? saved;
      await openSave(tester, onUpdate: (value) => saved = value);
      await tester.tap(find.text('Update game'));
      await tester.pumpAndSettle();
      expect(saved!.metadata['Annotator'], 'Original author');
      expect(saved!.metadata['WhiteTeam'], 'White club');
      expect(saved!.metadata['BlackTeam'], 'Black club');
      expect(saved!.metadata['Source'], 'Original source');
    },
  );

  for (final confirm in [false, true]) {
    testWidgets(
      'PGN file metadata dialog ${confirm ? "confirms" : "cancels"} without mutating the input',
      semanticsEnabled: false,
      (tester) async {
        final original = ChessGame.fromPgn('fixture', importedPgn);
        final before = exportGameToPgn(original);
        ChessGame? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () async =>
                            result = await showPgnAttributionDialog(
                              context,
                              original,
                            ),
                    child: const Text('Export'),
                  ),
            ),
          ),
        );
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        expect(find.byType(FDialog), findsOneWidget);
        await tester.tap(find.text('Annotator, teams and site'));
        await tester.pumpAndSettle();
        await setField(tester, 'Annotator', 'File author');
        await setField(tester, 'BlackTeam', '');
        await tester.tap(find.text(confirm ? 'Choose file…' : 'Cancel'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 300));
        expect(exportGameToPgn(original), before);
        if (confirm) {
          expect(result!.metadata['Annotator'], 'File author');
          expect(result!.metadata.containsKey('BlackTeam'), isFalse);
          final pgn = exportGameToPgn(result!);
          final current = rebaseBoardAfterSavedSnapshot(
            before: original,
            saved: result!,
            current: original,
          );
          expect(
            shouldConfirmBoardAnalysisDiscard(
              dirtySinceLoad: true,
              currentPgn: exportGameToPgn(current),
              lastAppliedPgn: before,
              lastSavedAnalysisPgn: pgn,
            ),
            isFalse,
          );
        } else {
          expect(result, isNull);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('a pasted game counts as a repeat whatever its notes and spelling', () {
    ChessGame game(String pgn) => ChessGame.fromPgn('paste', pgn);
    const tags = '[Event "Cup"]\n[White "Carlsen, M"]\n[Black "So, W"]\n';
    final saved = libraryRepeatKey(game('$tags\n1. e4 e5 2. Nf3 1-0'));
    expect(
      libraryRepeatKey(
        game('$tags[Annotator "Me"]\n\n1. e4 {Best.} e5 (1... c5) 2. Nf3 1-0'),
      ),
      saved,
    );
    expect(libraryRepeatKey(game('$tags\n1. e4 e5 2. Nc3 1-0')), isNot(saved));
    expect(
      libraryRepeatKey(
        game('${tags.replaceFirst('Cup', 'Open')}\n1. e4 e5 2. Nf3 1-0'),
      ),
      isNot(saved),
    );
  });

  test(
    'a saved title follows the details unless the reader named the game',
    () {
      ChessGame game(String white, String black) => ChessGame.fromPgn(
        'title',
        '[White "$white"]\n[Black "$black"]\n\n'
            '1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6 *',
      );
      final named = game('Carlsen, Magnus', 'So');
      String title(String title, ChessGame before) =>
          libraryTitleAfterEdit(title: title, before: before, after: named);
      expect(
        title('Carlsen vs So', game('Carlsen', 'So')),
        'Carlsen, Magnus vs So',
      );
      expect(
        title('My best endgame', game('Carlsen', 'So')),
        'My best endgame',
      );
      // An analysis nobody has named is called after its opening.
      final own = game('?', '?');
      expect(savedGameTitle(own), contains('Najdorf'));
      expect(title(savedGameTitle(own), own), 'Carlsen, Magnus vs So');
      expect(title('? vs ?', own), 'Carlsen, Magnus vs So');
    },
  );
}
