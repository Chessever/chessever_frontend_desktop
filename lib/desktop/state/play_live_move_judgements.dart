import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/engine/game_report_book_lookup.dart';
import 'package:chessever/desktop/services/play/engine_installer.dart';
import 'package:chessever/desktop/services/play/play_live_move_classifier.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';
import 'package:chessever/repository/gamebase/move_count_queue.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';

/// The report's verdict on every move of one Play tab's game, judged while
/// the game is played. It lives while the tab has a game (its engine is
/// closed when the game is cleared), so a hidden tab keeps its marks and
/// does not search the game again when it comes back.
final playLiveMoveJudgementsProvider = StateNotifierProvider.autoDispose.family<
  PlayLiveMoveClassifier,
  PlayLiveMoveJudgements,
  String
>((ref, tabId) {
  // Move marks are a help module: off, nothing is searched while the game
  // runs. Turning them on mid-game judges the game so far, then follows it.
  // Once the game is over every move is judged regardless: that is the
  // post-game report the player sees beside the board.
  final marks = ref.watch(playHelpModulesProvider.select((m) => m.moveMarks));
  // Only watched while marks are off, so a game already followed live is not
  // judged again from scratch when it ends.
  final gameOver =
      !marks &&
      ref.read(playSessionArgsByTabIdProvider).containsKey(tabId) &&
      ref.watch(playSessionProviderFor(tabId).select((s) => s.isGameOver));
  final liveHelp = marks || gameOver;
  PlayLiveUciEvaluator? engine;
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final classifier = PlayLiveMoveClassifier(
    openEvaluator: () async {
      if (!liveHelp) return null;
      // The installer finds the bundled Stockfish asynchronously. A game
      // against Maia or Leela may end before anything else asked for it:
      // wait for that first look, or the report would read "no engine".
      try {
        await ref
            .read(engineInstallProvider(BotEngineKind.stockfish).notifier)
            .seeded
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
      if (disposed) return null;
      final path = _stockfishPath(ref, tabId);
      if (path == null) return null;
      final opened = await PlayLiveUciEvaluator.open(
        path,
        arguments: engineLaunchArguments(BotEngineKind.stockfish, path, 0),
        workingDirectory: engineWorkingDirectory(path),
      );
      // Disposed while the engine was starting (a Rematch or New game right
      // after the game ended): nothing will ever close it, so close it now.
      if (disposed) {
        await opened?.close();
        return null;
      }
      engine = opened;
      return engine?.evaluate;
    },
    closeEvaluator: () async => engine?.close(),
    bookLookup: gamebaseBookLookup(
      ref.read(gamebaseRepositoryProvider),
      ref.read(moveCountQueueProvider),
    ),
  );
  // Alive for as long as the tab has a game, watched or not: the shell
  // unmounts hidden tabs, and coming back must not search the game again.
  final keepAlive = ref.keepAlive();
  ref.listen<bool>(
    playSessionArgsByTabIdProvider.select((m) => m.containsKey(tabId)),
    (_, hasGame) {
      if (!hasGame) keepAlive.close();
    },
    fireImmediately: true,
  );
  if (!liveHelp) return classifier;
  ref.listen<PlaySessionState>(playSessionProviderFor(tabId), (previous, next) {
    if (previous != null &&
        identical(previous.history, next.history) &&
        previous.startingFen == next.startingFen) {
      return;
    }
    classifier.sync(playLiveClassifierGame(next.startingFen, next.history));
  }, fireImmediately: true);
  return classifier;
});

/// Stockfish for judging moves: the installed one, else the bot's own when
/// the bot is Stockfish. Leela and Maia are never used to judge: the report
/// is Stockfish's.
String? _stockfishPath(Ref ref, String tabId) {
  final install = ref.read(engineInstallProvider(BotEngineKind.stockfish));
  if (engineReady(install)) return install.binaryPath;
  final args = ref.read(playSessionArgsByTabIdProvider)[tabId];
  if (args != null &&
      args.config.engine == BotEngineKind.stockfish &&
      args.engineBinaryPath.trim().isNotEmpty) {
    return args.engineBinaryPath;
  }
  return null;
}
