
import 'package:chessever/desktop/services/local_path_reveal.dart';
import 'package:chessever/desktop/widgets/library/local_database_show_in_folder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

/// Regression guard for `Show in folder`:
///  - a local database row offers the action,
///  - a cloud database row never offers it (there is no file on this PC),
///  - a database whose file is gone reports the exact path instead of opening
///    an unrelated folder.
enum _TestAction { reveal }

void main() {
  group('show in folder availability', () {
    test('a local database with a real file path offers the action', () {
      expect(
        libraryDatabaseShowsShowInFolder(
          isCloudDatabase: false,
          localPath: r'C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn',
        ),
        isTrue,
      );
    });

    test('a cloud database never offers the action, even with a stray path', () {
      expect(
        libraryDatabaseShowsShowInFolder(
          isCloudDatabase: true,
          localPath: r'C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn',
        ),
        isFalse,
      );
      expect(
        libraryDatabaseShowsShowInFolder(
          isCloudDatabase: false,
          localPath: '   ',
        ),
        isFalse,
      );
      expect(
        libraryDatabaseShowsShowInFolder(
          isCloudDatabase: false,
          localPath: null,
        ),
        isFalse,
      );
    });

    test('a cloud row produces no menu entry at all', () {
      expect(
        localDatabaseShowInFolderMenuItem<_TestAction>(
          value: _TestAction.reveal,
          localPath: r'C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn',
          isCloudDatabase: true,
        ),
        isNull,
      );
    });
  });

  group('missing file message', () {
    testWidgets('a deleted database names its exact path in the toast', (
      tester,
    ) async {
      LocalPathRevealResult? outcome;
      var launches = 0;
      await tester.pumpWidget(
        FTheme(
          data: FThemes.zinc.dark,
          child: FToaster(
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      outcome = await revealLocalDatabasePath(
                        context,
                        r'C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn',
                        isWindows: true,
                        isMacOS: false,
                        isLinux: false,
                        pathExists: (_) async => false,
                        runCommand: (_) async {
                          launches++;
                          return true;
                        },
                        runWindowsReveal: (_) {
                          launches++;
                          return true;
                        },
                      );
                    },
                    child: const Text('show in folder'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('show in folder'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(outcome, isNotNull);
      expect(outcome!.outcome, LocalPathRevealOutcome.missingFile);
      expect(launches, 0);
      expect(
        find.text(
          r'That database file is no longer on this computer: '
          r'C:\Users\Vasif\ChessEver\COMBINED_13402935.pgn',
        ),
        findsOneWidget,
      );

      // Flush forui's auto-dismiss timer so teardown sees no pending Timer.
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a successful reveal shows no error toast', (tester) async {
      LocalPathRevealResult? outcome;
      await tester.pumpWidget(
        FTheme(
          data: FThemes.zinc.dark,
          child: FToaster(
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      outcome = await revealLocalDatabasePath(
                        context,
                        '/home/vasif/Lesson Plans.pgn',
                        isWindows: false,
                        isMacOS: true,
                        isLinux: false,
                        pathExists: (_) async => true,
                        runCommand: (_) async => true,
                      );
                    },
                    child: const Text('reveal'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('reveal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(outcome!.outcome, LocalPathRevealOutcome.revealed);
      expect(find.textContaining('no longer on this computer'), findsNothing);
    });
  });
}
