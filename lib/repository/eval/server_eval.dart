import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/repository/supabase/evals/evals_repository.dart';

/// The shared live-evaluation rules (live-eval contract sections 4 and 6),
/// in one place for the board, the cards and the tab chips on desktop and
/// web: server evals first, deepest wins across every source, and bounded
/// retries while a live position stays on screen.
///
/// Scores are White's point of view only, in and out.

/// Backoff for re-reading a live position whose server row is missing or too
/// shallow yet: 1, 2, 4, 8 seconds, at most four retries.
const List<Duration> liveEvalRetryDelays = <Duration>[
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
];

/// The first [count] fields of [fen] — the key gamebase stores evals under.
String liveEvalFenKey(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  return parts.length <= 4 ? fen.trim() : parts.take(4).join(' ');
}

/// Whether [eval] can stand on its own: deep enough (depth 20, or a mate),
/// at least [desiredLines] lines with moves, and no two lines starting with
/// the same move. Below this bar the local engine still runs, but only to
/// deepen or to add the missing lines — never to replace line 1 shallower.
bool serverEvalIsSufficient(CloudEval? eval, {required int desiredLines}) {
  if (eval == null || eval.pvs.isEmpty) return false;
  final usable = eval.pvs.where((pv) => pv.moves.trim().isNotEmpty).toList();
  if (usable.isEmpty) return false;
  final first = usable.first;
  final mate = first.isMate || first.mate != null || first.cp.abs() >= 100000;
  if (!mate && eval.depth < 20) return false;
  if (usable.length < desiredLines) return false;
  final firstMoves = <String>{};
  for (final pv in usable) {
    if (!firstMoves.add(pv.moves.trim().split(RegExp(r'\s+')).first)) {
      return false;
    }
  }
  return true;
}

/// Deepest wins, then most lines. Null loses to any real evaluation.
CloudEval? pickDeeperCloudEval(CloudEval? a, CloudEval? b) {
  if (a == null) return b;
  if (b == null) return a;
  if (b.depth != a.depth) return b.depth > a.depth ? b : a;
  return b.pvs.length > a.pvs.length ? b : a;
}

typedef ServerEvalFetcher = Future<CloudEval?> Function(String fen);

/// The one reader of server evaluations: gamebase `/api/eval` through the
/// proxy first (a GET only — the write endpoint is never allowlisted), then
/// the server rows in Supabase `evals`. A deeper row from either side wins
/// on the next read, and every adopted server row is offered to [onServerEval]
/// so the local cache stops hiding the server behind an older shallow entry.
class ServerEvalReader {
  ServerEvalReader({
    required this.gamebaseFetcher,
    this.supabaseFetcher,
    this.onServerEval,
    this.gamebaseTimeout = const Duration(milliseconds: 1500),
    this.supabaseTimeout = const Duration(seconds: 3),
  });

  final ServerEvalFetcher gamebaseFetcher;
  final ServerEvalFetcher? supabaseFetcher;
  final void Function(String fen, CloudEval eval)? onServerEval;
  final Duration gamebaseTimeout;
  final Duration supabaseTimeout;

  bool _adoptable(CloudEval? eval) =>
      eval != null &&
      eval.pvs.any((pv) => pv.moves.trim().isNotEmpty || pv.cp.abs() >= 100000);

  Future<CloudEval?> fetch(String fen) async {
    CloudEval? best;
    try {
      final fromGamebase = await Future<CloudEval?>.value(
        gamebaseFetcher(fen),
      ).timeout(gamebaseTimeout, onTimeout: () => null);
      if (_adoptable(fromGamebase)) best = fromGamebase;
    } catch (_) {
      // A failed read is a miss; the retry schedule or the engine follows.
    }
    if (best == null && supabaseFetcher != null) {
      try {
        final fromSupabase = await Future<CloudEval?>.value(
          supabaseFetcher!(fen),
        ).timeout(supabaseTimeout, onTimeout: () => null);
        if (_adoptable(fromSupabase)) best = fromSupabase;
      } catch (_) {
        // Same as above.
      }
    }
    if (best != null) onServerEval?.call(fen, best);
    return best;
  }

  /// Read [fen] now, then retry on [liveEvalRetryDelays] while it stays
  /// current and no sufficient row has arrived. [onResult] hears about every
  /// adoption (the immediate read and each deeper retry hit), deepest wins.
  /// Returns the best row seen, or null when the server never wrote one.
  Future<CloudEval?> fetchLive(
    String fen, {
    required int desiredLines,
    required bool Function() isCurrent,
    void Function(CloudEval eval)? onResult,
    Future<void> Function(Duration delay)? wait,
  }) async {
    var best = await fetch(fen);
    if (best != null) onResult?.call(best);
    if (best != null &&
        serverEvalIsSufficient(best, desiredLines: desiredLines)) {
      return best;
    }
    for (final delay in liveEvalRetryDelays) {
      if (!isCurrent()) return best;
      await (wait?.call(delay) ?? Future.delayed(delay));
      if (!isCurrent()) return best;
      final next = await fetch(fen);
      if (next != null) {
        final deeper = pickDeeperCloudEval(best, next);
        if (!identical(deeper, best)) {
          best = deeper;
          if (best != null) onResult?.call(best);
        }
      }
      if (best != null &&
          serverEvalIsSufficient(best, desiredLines: desiredLines)) {
        return best;
      }
    }
    return best;
  }
}

final serverEvalReaderProvider = Provider<ServerEvalReader>((ref) {
  final gamebase = ref.read(gamebaseRepositoryProvider);
  EvalRepository? evals;
  return ServerEvalReader(
    // An unconfigured build (no proxy env at all) must not burn a DNS lookup
    // per position; its server read is an instant miss.
    gamebaseFetcher:
        gamebase.isConfigured ? gamebase.getEvalByFen : (_) async => null,
    supabaseFetcher: (fen) async {
      // Built lazily: constructing the repository touches the Supabase
      // client, which a not-yet-booted or test container may not have.
      evals ??= EvalRepository(ref);
      return evals!.fetchServerEval(fen);
    },
    onServerEval: (fen, eval) {
      try {
        unawaited(
          ref
              .read(localEvalCacheProvider)
              .save(
                fen,
                eval,
                multiPV: eval.requestedMultiPv ?? eval.pvs.length,
              ),
        );
      } catch (_) {
        // The cache is an optimisation; a read failure changes nothing.
      }
    },
  );
});
