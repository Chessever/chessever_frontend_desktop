import 'package:chessground/chessground.dart' as cg;
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import '../services/board_analysis_recovery.dart';
import '../services/engine/game_analysis_report.dart';
import 'board_annotations.dart';
import 'desktop_tabs.dart';

/// The checkpoint's lifetime is the owning shell tab, not a mounted pane or
/// global active game. Returning to a game in that tab may recover it; a closed
/// tab, another tab, detached window or browser reload cannot inherit it.
typedef BoardAnalysisRecoveryOwner = ({String tabId, Object game});

final boardAnalysisRecoveryProvider = StateProvider<
  Map<BoardAnalysisRecoveryOwner, BoardAnalysisRecovery>
>((ref) {
  ref.listen(desktopTabsProvider.select((tabs) => tabs.tabs), (_, tabs) {
    final ids = tabs.map((tab) => tab.id).toSet();
    if (ref.controller.state.keys.every(
      (owner) => owner.tabId == 'board-default' || ids.contains(owner.tabId),
    )) {
      return;
    }
    ref.controller.state = {
      for (final entry in ref.controller.state.entries)
        if (entry.key.tabId == 'board-default' || ids.contains(entry.key.tabId))
          entry.key: entry.value,
    };
  });
  return {};
});

@immutable
class BoardUndoSnapshot {
  const BoardUndoSnapshot({
    required this.game,
    required this.pointer,
    required this.dirtySinceLoad,
    this.shapes,
    this.userNags,
    this.pgnHeaders,
    this.broadcastCut,
    this.annotations,
    this.recovery,
    this.restoreRecovery = false,
    this.report,
    this.restoreReport = false,
  });

  final ChessGame game;
  final ChessMovePointer pointer;
  final bool dirtySinceLoad;
  final Map<String, String>? pgnHeaders;

  /// Only a root-cut edit restores this mode; ordinary edit undos keep it.
  final bool? broadcastCut;

  /// Annotation shapes (arrows + circles) at snapshot time. `null` means
  /// "don't restore" so move-only mutations don't clobber later shape edits.
  final Set<cg.Shape>? shapes;

  /// User-applied NAG codes per half-move at snapshot time. Same
  /// "null = don't restore" rule as [shapes].
  final Map<int, List<int>>? userNags;

  /// Atomic Clear/Restore and graphic undo include every position's ink.
  final BoardAnnotations? annotations;
  final BoardAnalysisRecovery? recovery;
  final bool restoreRecovery;
  final GameAnalysisReport? report;
  final bool restoreReport;
}

@immutable
class BoardPaneSession {
  const BoardPaneSession({
    required this.game,
    required this.pointer,
    required this.pgnHeaders,
    required this.flipped,
    required this.loadedFrom,
    required this.lastAppliedPgn,
    required this.lastAppliedGameId,
    required this.lastAppliedInitialFenKey,
    required this.dirtySinceLoad,
    required this.hasUnseenMoves,
    required this.undoStack,
    this.lastSavedAnalysisPgn,
    this.lastBroadcastPgn,
    this.savedSourceSeedPgn,
    this.hasCommittedSave = false,
    this.detachedSeedPgn,
    this.cutBroadcastGameId,
    this.ownsClipboardPgn = false,
    this.ownsScratchTree = false,
    this.userNags = const <int, List<int>>{},
  });

  final ChessGame game;
  final ChessMovePointer pointer;
  final Map<String, String> pgnHeaders;
  final bool flipped;
  final String? loadedFrom;
  final String? lastAppliedPgn;
  final String? lastAppliedGameId;
  final String? lastAppliedInitialFenKey;
  final bool dirtySinceLoad;
  final bool hasUnseenMoves;
  final List<BoardUndoSnapshot> undoStack;

  /// This retained tree came from an explicit paste into an unbound Board.
  final bool ownsClipboardPgn;

  /// This retained tree was played on a Board that opened empty.
  final bool ownsScratchTree;

  /// Open-time seed superseded by this tab's successful save. Retained remounts
  /// must not reapply it over the committed baseline or post-save edits.
  final String? savedSourceSeedPgn;

  /// Exact successful save baseline, independent of incoming Event PGNs.
  final String? lastSavedAnalysisPgn;

  /// Canonical feed provenance must never become a private saved tree.
  final String? lastBroadcastPgn;

  /// Clean after saving is not the unchanged opening source.
  final bool hasCommittedSave;

  /// Transport seed already represented by the restored working tree.
  final String? detachedSeedPgn;

  /// A private cut owns this tab's notation until Undo or another game opens.
  final String? cutBroadcastGameId;

  /// The tab's user NAGs (`userMoveNagsProvider`) when this was written. They
  /// stay out of [game]: a restore keeps reading them from the provider, so a
  /// copy baked into the tree would show twice and survive being toggled off.
  /// Only the close guard and exports merge them in.
  final Map<int, List<int>> userNags;
}

/// Mounted panes expose a synchronous reader: the retained post-frame session
/// can lag behind a just-completed save or the user's latest edit.
final boardPaneSnapshotReadersProvider = Provider<
  Map<String, ({Object? seed, BoardPaneSession session}) Function()>
>((_) => {});

final boardPaneSessionByTabIdProvider =
    StateProvider<Map<String, BoardPaneSession>>(
      (_) => const <String, BoardPaneSession>{},
    );

extension BoardPaneSessionWriter
    on StateController<Map<String, BoardPaneSession>> {
  void put(String tabId, BoardPaneSession session) {
    state = <String, BoardPaneSession>{...state, tabId: session};
  }

  void clear(String tabId) {
    if (!state.containsKey(tabId)) return;
    state = <String, BoardPaneSession>{...state}..remove(tabId);
  }
}
