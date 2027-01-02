import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/services/board_analysis_recovery.dart';
import 'package:chessever/desktop/state/board_annotations.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

ChessGame game(String pgn) => ChessGame.fromPgn('recovery', pgn);

BoardAnalysisRecovery recovery(
  ChessGame source, {
  BoardAnnotations annotations = const BoardAnnotations(),
  Map<int, List<int>> userNags = const {},
}) => BoardAnalysisRecovery(
  game: source,
  annotations: annotations,
  userNags: userNags,
  selectedPath: const ['e2e4', 'c7c5'],
  clearedPath: const ['e2e4'],
);

void main() {
  test(
    'clear/restore round trip includes root, nested branches, comments and NAGs',
    () {
      final source = game(
        r'{Root note} 1. e4 $1 {First} e5 (1... c5 $2 {Sicilian} 2. Nf3 (2. Nc3)) 2. Nf3 *',
      );
      final cleared = clearGameAnalysis(source);
      expect(cleared.rootComments, isEmpty);
      expect(gameHasClearableAnalysis(cleared), isFalse);
      final restored = restoreClearedBoardAnalysis(
        checkpoint: source,
        current: cleared,
      );
      expect(restored.toJson(), source.toJson());
      expect(source.mainline.first.comments, contains('First'));
    },
  );

  test(
    'current mainline, newest headers and runtime provenance are authoritative',
    () {
      final source = game(r'1. e4 $1 {kept} e5 {stale} 2. Nf3 *');
      final current = game('1. e4 c5 2. Nf3 d6 *').copyWith(
        metadata: {
          'Result': '*',
          'Event': 'latest',
          ChessGame.metadataIsLiveKey: true,
        },
      );
      final restored = restoreClearedBoardAnalysis(
        checkpoint: source,
        current: current,
      );
      expect(
        restored.mainline.map((move) => move.uci),
        current.mainline.map((move) => move.uci),
      );
      expect(restored.metadata, same(current.metadata));
      expect(restored.mainline.first.comments, contains('kept'));
      expect(restored.mainline[1].comments ?? [], isEmpty);
      final takenBack = current.copyWith(
        mainline: current.mainline.take(1).toList(),
      );
      expect(
        restoreClearedBoardAnalysis(
          checkpoint: source,
          current: takenBack,
        ).mainline,
        hasLength(1),
      );
    },
  );

  test(
    'a different starting position cannot receive checkpoint tree or NAGs',
    () {
      final source = game(r'1. e4 $1 *');
      final current = game(
        '1. d4 *',
      ).copyWith(startingFen: 'different-position');
      expect(
        restoreClearedBoardAnalysis(checkpoint: source, current: current),
        same(current),
      );
      expect(
        restoreBoardAnalysisUserNags(
          checkpoint: recovery(
            source,
            userNags: {
              0: [1],
            },
          ),
          current: current,
          userNags: {
            0: [4],
          },
        ),
        {
          0: [4],
        },
      );
    },
  );

  test(
    'user overlays stay separate, newer quality wins, correction drops stale ply',
    () {
      final source = game('1. e4 e5 *');
      final checkpoint = recovery(
        source,
        userNags: {
          0: [1, 14],
          1: [2],
        },
      );
      final restored = restoreBoardAnalysisUserNags(
        checkpoint: checkpoint,
        current: game('1. e4 c5 *'),
        userNags: {
          0: [4, 18],
        },
      );
      expect(restored, {
        0: [4, 18, 14],
      });
      expect(source.mainline.first.nags, isNull);
    },
  );

  test(
    'game/tab checkpoints survive switching and session clear, not tab close',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final tabs = container.read(desktopTabsProvider.notifier);
      final tabA = tabs.open(TabKind.board, reuseExisting: false);
      final tabB = tabs.open(TabKind.board, reuseExisting: false);
      final source = recovery(game('1. e4 {private A} *'));
      final BoardAnalysisRecoveryOwner a = (tabId: tabA, game: 'game-A');
      final BoardAnalysisRecoveryOwner b = (tabId: tabA, game: 'game-B');
      final BoardAnalysisRecoveryOwner otherTab = (tabId: tabB, game: 'game-A');
      container.read(boardAnalysisRecoveryProvider.notifier).state = {
        a: source,
      };
      expect(container.read(boardAnalysisRecoveryProvider)[b], isNull);
      expect(container.read(boardAnalysisRecoveryProvider)[otherTab], isNull);
      tabs.activate(tabB);
      tabs.activate(tabA);
      container.read(boardPaneSessionByTabIdProvider.notifier).clear(tabA);
      expect(container.read(boardAnalysisRecoveryProvider)[a], same(source));
      tabs.close(tabA);
      expect(container.read(boardAnalysisRecoveryProvider), isEmpty);
      final freshContainer = ProviderContainer();
      addTearDown(freshContainer.dispose);
      expect(freshContainer.read(boardAnalysisRecoveryProvider), isEmpty);
    },
  );

  test(
    'live reconciliation advances recovery and never resurrects removed source branches',
    () {
      const original = '1. e4 e5 (1... c5 2. Nf3) *';
      final checkpoint = recovery(
        game('1. e4 e5 (1... c5 2. Nf3 Nc6 {private suffix}) *'),
      );
      final reconciled = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: original,
        currentGame: checkpoint.game,
        freshGame: game('1. e4 e5 2. Nf3 *'),
        userNags: checkpoint.userNags,
      );
      final followed = checkpoint.followBroadcast(
        game: reconciled.game,
        userNags: reconciled.userNags,
        broadcastPgn: '1. e4 e5 2. Nf3 *',
      );
      final restored = restoreClearedBoardAnalysis(
        checkpoint: followed.game,
        current: game('1. e4 e5 2. Nf3 *'),
      );
      expect(restored.mainline.first.variations, isNull);
      expect(restored.mainline, hasLength(3));
    },
  );
}
