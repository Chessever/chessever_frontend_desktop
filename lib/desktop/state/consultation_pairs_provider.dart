import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/repository/supabase/tour/loaded_tour_consultation_pairs.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/consultation_pairs.dart';

/// Reads one tour's raw `info.consultationPairs` value (null when absent).
/// Overridden in tests. The app answers from a tour row it has already read
/// in full ([LoadedTourConsultationPairs]) and otherwise reads only the one
/// JSON key, every tour asked for in the same frame in one request.
final consultationPairsSourceProvider =
    Provider<Future<Object?> Function(String tourId)>(
      (ref) => _ConsultationPairsReader.instance.read,
    );

/// Coalesces the reads started in one frame into one `tours` request.
class _ConsultationPairsReader {
  _ConsultationPairsReader._();

  static final _ConsultationPairsReader instance = _ConsultationPairsReader._();

  /// Tour ids per request: short ids, well inside a URL's length.
  static const int _chunk = 100;

  final Map<String, Completer<Object?>> _pending =
      <String, Completer<Object?>>{};
  bool _scheduled = false;

  Future<Object?> read(String tourId) {
    final id = tourId.trim();
    if (LoadedTourConsultationPairs.has(id)) {
      return Future<Object?>.value(LoadedTourConsultationPairs.raw(id));
    }
    final completer = _pending.putIfAbsent(id, Completer<Object?>.new);
    if (!_scheduled) {
      _scheduled = true;
      // A microtask, not a timer: every read a frame's build starts lands in
      // the one request, and no timer outlives a test.
      scheduleMicrotask(_flush);
    }
    return completer.future;
  }

  Future<void> _flush() async {
    _scheduled = false;
    final batch = Map<String, Completer<Object?>>.of(_pending);
    _pending.clear();
    final ids = batch.keys.toList(growable: false);
    for (var start = 0; start < ids.length; start += _chunk) {
      final chunk = ids.sublist(start, math.min(start + _chunk, ids.length));
      try {
        final rows = await Supabase.instance.client
            .from('tours')
            .select('id,consultation_pairs:info->consultationPairs')
            .inFilter('id', chunk);
        final byId = <String, Object?>{
          for (final row in rows)
            if (row['id'] is String)
              row['id'] as String: row['consultation_pairs'],
        };
        for (final id in chunk) {
          batch[id]!.complete(byId[id]);
        }
      } catch (error, stackTrace) {
        for (final id in chunk) {
          batch[id]!.completeError(error, stackTrace);
        }
      }
    }
  }
}

/// How long a failed read waits before it is tried again, while a widget
/// still shows that tour.
const Duration consultationPairsRetryDelay = Duration(seconds: 30);

/// A tour's consultation pairs (`tours.info.consultationPairs`).
///
/// Every tour without the key, a failed read and a malformed map give
/// [ConsultationPairs.none], which renders every side exactly as before. A
/// successful read is kept for the session (the map is written once per
/// event). A failure is read again after [consultationPairsRetryDelay] for as
/// long as anything watches the tour.
final consultationPairsForTourProvider = FutureProvider.autoDispose
    .family<ConsultationPairs, String>((ref, tourId) async {
      final id = tourId.trim();
      if (id.isEmpty) return ConsultationPairs.none;
      final read = ref.watch(consultationPairsSourceProvider);
      try {
        final raw = await read(id);
        ref.keepAlive();
        return ConsultationPairs.parse(raw);
      } catch (_) {
        final retry = Timer(consultationPairsRetryDelay, ref.invalidateSelf);
        ref.onDispose(retry.cancel);
        return ConsultationPairs.none;
      }
    });

/// The consultation pairs of [tourId], or [ConsultationPairs.none] while
/// they load, when they fail, and when [tourId] is empty.
///
/// Watches only the parsed value: a tour without pairs stays the one const
/// [ConsultationPairs.none] from loading to loaded (and through retries), so
/// its watchers never rebuild for it.
ConsultationPairs watchConsultationPairs(WidgetRef ref, String? tourId) {
  final id = tourId?.trim() ?? '';
  if (id.isEmpty) return ConsultationPairs.none;
  return ref.watch(
    consultationPairsForTourProvider(
      id,
    ).select((value) => value.valueOrNull ?? ConsultationPairs.none),
  );
}

/// Like [watchConsultationPairs], but null until the first read of [tourId]
/// settles (a failed read settles as [ConsultationPairs.none]). For a
/// surface that must not act on a side's name before it knows whether the
/// side is a pair.
ConsultationPairs? watchConsultationPairsOrNull(WidgetRef ref, String tourId) {
  final id = tourId.trim();
  if (id.isEmpty) return ConsultationPairs.none;
  return ref.watch(
    consultationPairsForTourProvider(
      id,
    ).select((value) => value.hasValue ? value.value : null),
  );
}

/// The pairs of [tourId] if a widget has already loaded them, else
/// [ConsultationPairs.none]. Starts no read: for labels built without a
/// [WidgetRef] (drag chips) next to rows that watch the same tour.
ConsultationPairs loadedConsultationPairs(
  BuildContext context,
  String? tourId,
) {
  final id = tourId?.trim() ?? '';
  if (id.isEmpty) return ConsultationPairs.none;
  final container = ProviderScope.containerOf(context, listen: false);
  final provider = consultationPairsForTourProvider(id);
  if (!container.exists(provider)) return ConsultationPairs.none;
  return container.read(provider).valueOrNull ?? ConsultationPairs.none;
}

/// The tour id whose consultation pairs apply to [game]: only ChessEver
/// broadcast rows carry a real tour id. Gamebase, TWIC and local rows give
/// null, so no read is made for them.
String? consultationPairsTourIdFor(GamesTourModel? game) {
  if (game == null || game.source != GameSource.supabase) return null;
  final id = game.tourId.trim();
  return id.isEmpty ? null : id;
}

/// The tour id whose consultation pairs apply to an event rail row: only a
/// row known to come from a ChessEver broadcast. TWIC and Gamebase rows (an
/// event name in `tourId`), local files and rows of unknown origin give null,
/// so no read is made for them.
String? consultationPairsTourIdForSummary(TournamentGameSummary game) {
  if (game.localPgnSource != null || game.gameSource != GameSource.supabase) {
    return null;
  }
  final id = game.tourId.trim();
  return id.isEmpty ? null : id;
}

/// [game] with each side's pair attached ([PlayerCard.consultationPair]), or
/// [game] itself when neither side is a pair.
GamesTourModel withConsultationPairs(
  GamesTourModel game,
  ConsultationPairs pairs,
) {
  if (pairs.isEmpty) return game;
  final white = pairs.lookup(game.whitePlayer.name);
  final black = pairs.lookup(game.blackPlayer.name);
  if (white == game.whitePlayer.consultationPair &&
      black == game.blackPlayer.consultationPair) {
    return game;
  }
  return game.copyWith(
    whitePlayer: game.whitePlayer.withConsultationPair(white),
    blackPlayer: game.blackPlayer.withConsultationPair(black),
  );
}
