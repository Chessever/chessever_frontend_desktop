import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/fide_rating_history_service.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';

const _asset = 'assets/data/memorial-player-ratings.json';

Future<Map<String, dynamic>>? _file;

/// A Memorial player's published ratings, up to the last list of their life.
///
/// They come from the reviewed lists the app carries, because some players
/// never had a FIDE ID and some old IDs belong to somebody else today. A
/// player added after those lists is read by FIDE ID like a current player,
/// when the ID is known to be their own. Null when there is neither.
final memorialRatingHistoryProvider = FutureProvider.autoDispose
    .family<FideRatingHistory?, String>((ref, sourceIdentity) async {
      final player = await findBundledMemorialPlayerBySourceIdentity(
        sourceIdentity,
      );
      if (player == null) return null;
      final Map<String, dynamic> players;
      try {
        players =
            await (_file ??= rootBundle
                .loadString(_asset, cache: false)
                .then((source) => compute(_decode, source)));
      } catch (_) {
        // After a dropped connection the next visit tries again.
        _file = null;
        rethrow;
      }
      final row = players[player.routeId];
      if (row is Map<String, dynamic>) {
        ref.keepAlive();
        return _parse(row);
      }
      final fideId = int.tryParse(player.fideId ?? '') ?? 0;
      if (player.fideIdStatus != 'valid' || fideId <= 0) return null;
      final history = await ref.watch(fideRatingHistoryProvider(fideId).future);
      return _until(history, player.deathDate?.trim() ?? '');
    });

Map<String, dynamic> _decode(String source) =>
    jsonDecode(source) as Map<String, dynamic>;

/// One point a month, as the chart of a current player has: a rating holds
/// until the next list that changed it.
FideRatingHistory _parse(Map<String, dynamic> row) {
  // A list such as 199601, counted in months. The first lists came out once a
  // year and name no month (197000); they stand at their January.
  int months(int list) => list ~/ 100 * 12 + math.max<int>(list % 100, 1) - 1;

  final end = months(row['end'] as int) + 1;
  final result = <FideRatingHistoryType, List<FideRatingHistoryPoint>>{};
  for (final type in FideRatingHistoryType.values) {
    final runs = ((row[type.name] as List?) ?? const []).cast<List<dynamic>>();
    final points = <FideRatingHistoryPoint>[];
    for (final (index, run) in runs.indexed) {
      final rating = run[1] as int?;
      if (rating == null) continue;
      final next =
          index + 1 < runs.length ? months(runs[index + 1][0] as int) : end;
      for (var month = months(run[0] as int); month < next; month++) {
        points.add(
          FideRatingHistoryPoint(
            month: DateTime.utc(month ~/ 12, month % 12 + 1),
            rating: rating,
            games: null,
          ),
        );
      }
    }
    if (points.isNotEmpty) result[type] = points;
  }
  return FideRatingHistory(result);
}

/// [history] without the lists that still carried the player after [death],
/// which is `YYYY`, `YYYY-MM` or a full date.
FideRatingHistory _until(FideRatingHistory history, String death) {
  final last = death.substring(0, math.min(death.length, 7));
  bool alive(DateTime month) =>
      month.toIso8601String().substring(0, last.length).compareTo(last) <= 0;
  return FideRatingHistory({
    for (final type in FideRatingHistoryType.values)
      type: [
        for (final point in history.seriesFor(type))
          if (alive(point.month)) point,
      ],
  });
}
