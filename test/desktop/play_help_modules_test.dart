import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('play help modules', () {
    test('everything starts off', () {
      const modules = PlayHelpModules();
      expect(modules.anyOn, isFalse);
      expect(modules.needsStockfish, isFalse);
      expect(modules.arrows, PlayHelpArrows.off);
    });

    test('the bars, marks and Stockfish arrows need Stockfish', () {
      const modules = PlayHelpModules(
        evalBar: true,
        tobyBar: true,
        moveMarks: true,
        arrowEvals: true,
        arrows: PlayHelpArrows.stockfish,
      );
      expect(modules.needsStockfish, isTrue);
    });

    test('Toby arrows alone need no Stockfish', () {
      const modules = PlayHelpModules(arrows: PlayHelpArrows.toby);
      expect(modules.needsStockfish, isFalse);
    });

    test('the old threat flag no longer gates Stockfish', () {
      // The threat toggle is in the tool rail; Stockfish runs only while
      // it is on (playStockfishDemandProvider).
      const modules = PlayHelpModules(threats: true);
      expect(modules.needsStockfish, isFalse);
      // Nor does it count as help: nothing would be shown for it.
      expect(modules.anyOn, isFalse);
      expect(modules.chosenModules, isEmpty);
      expect(modules.copyWith(evalBar: true).anyOn, isTrue);
    });

    test('saved choices read back; unknown values read as off', () {
      const modules = PlayHelpModules(
        engineLines: true,
        moveMarks: true,
        threats: true,
        arrows: PlayHelpArrows.toby,
      );
      expect(PlayHelpModules.fromJson(modules.toJson()), modules);
      expect(
        PlayHelpModules.fromJson(const {'arrows': 'laser', 'evalBar': 'yes'}),
        const PlayHelpModules(),
      );
    });
  });

  group('the engine pane inside a Play game', () {
    ProviderContainer playScope(ProviderContainer root) => ProviderContainer(
      parent: root,
      overrides: [
        boardAnalysisPreferencesProvider.overrideWith(PlayAnalysisSettings.new),
      ],
    );

    test('reads the help modules, not the Board choices', () {
      final root = ProviderContainer();
      addTearDown(root.dispose);
      final play = playScope(root);
      addTearDown(play.dispose);
      root
          .read(playHelpModulesProvider.notifier)
          .set(
            const PlayHelpModules(
              tobyPredictions: true,
              arrows: PlayHelpArrows.toby,
            ),
          );

      final preferences = play.read(boardAnalysisPreferencesProvider);
      expect(preferences.stockfishAnalysis, isFalse);
      expect(preferences.tobyAnalysis, isTrue);
      expect(preferences.stockfishBarChoice, isFalse);
      expect(preferences.arrowChoice, BoardAnalysisArrows.toby);
    });

    test('its switches change the modules and leave the Board alone', () {
      final root = ProviderContainer();
      addTearDown(root.dispose);
      final play = playScope(root);
      addTearDown(play.dispose);
      final boardBefore = root.read(boardAnalysisPreferencesProvider);

      final settings = play.read(boardAnalysisPreferencesProvider.notifier);
      settings.setStockfishAnalysis(true);
      settings.setArrows(BoardAnalysisArrows.stockfish);
      settings.setStockfishBar(true);

      expect(
        root.read(playHelpModulesProvider),
        const PlayHelpModules(
          engineLines: true,
          evalBar: true,
          arrows: PlayHelpArrows.stockfish,
        ),
      );
      final board = root.read(boardAnalysisPreferencesProvider);
      expect(board.stockfishAnalysis, boardBefore.stockfishAnalysis);
      expect(board.arrowChoice, boardBefore.arrowChoice);
      expect(board.stockfishBarChoice, boardBefore.stockfishBarChoice);

      // Pausing hides the engine and Toby in the rail.
      settings.setPaused(true);
      expect(root.read(playHelpModulesProvider).engineLines, isFalse);
      expect(root.read(playHelpModulesProvider).evalBar, isTrue);
    });
  });
}
