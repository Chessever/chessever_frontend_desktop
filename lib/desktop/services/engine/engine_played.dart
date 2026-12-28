import 'dart:async';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/move_count_queue.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef EnginePlayedPosition = ({String fen, String line});

class EnginePlayed {
  const EnginePlayed(this.counts, this.total);

  final Map<String, int> counts;
  final int total;

  String? labelFor(String? uci, {bool isCastling = false}) {
    if (uci == null || total <= 0) return null;
    final alternate =
        isCastling ? GamebaseRepository.alternateCastlingUci(uci) : null;
    final percent = (counts[uci] ?? counts[alternate] ?? 0) / total * 100;
    return percent > 0 && percent < 0.1
        ? '<0.1%'
        : '${percent.toStringAsFixed(1)}%';
  }
}

final enginePlayedProvider = FutureProvider.autoDispose.family<
  EnginePlayed?,
  EnginePlayedPosition
>((ref, position) async {
  final repository = ref.watch(gamebaseRepositoryProvider);
  if (!repository.isConfigured) return null;
  final queue = ref.watch(moveCountQueueProvider);
  var left = false;
  Future<GamebaseResponse>? question;
  ref.onDispose(() {
    left = true;
    if (question case final asked?) {
      queue.withdraw(MoveCountAsker.toby, asked);
    }
  });
  await Future<void>.delayed(queue.currentRest);
  if (left) return null;

  final moves =
      position.line.isEmpty ? const <String>[] : position.line.split(' ');
  question = queue.ask(
    asker: MoveCountAsker.toby,
    fen: position.fen,
    moves: moves,
    send:
        () =>
            repository.getEngineMoveAggregates(fen: position.fen, moves: moves),
  );
  final response = await question;
  if (left) return null;
  final counts = {for (final move in response.data.moves) move.uci: move.total};
  final total = counts.values.fold(0, (sum, count) => sum + count);
  final lease = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 2), lease.close);
  ref.onDispose(timer.cancel);
  return total > 0 ? EnginePlayed(Map.unmodifiable(counts), total) : null;
});
