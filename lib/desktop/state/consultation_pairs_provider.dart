import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/consultation_pairs.dart';

/// Reads one tour's raw `info.consultationPairs` value (null when absent).
/// Overridden in tests; the app reads the one JSON key, not the whole row.
final consultationPairsSourceProvider =
    Provider<Future<Object?> Function(String tourId)>(
      (ref) => _fetchConsultationPairs,
    );

Future<Object?> _fetchConsultationPairs(String tourId) async {
  final rows = await Supabase.instance.client
      .from('tours')
      .select('consultation_pairs:info->consultationPairs')
      .eq('id', tourId)
      .limit(1);
  if (rows.isEmpty) return null;
  return rows.first['consultation_pairs'];
}

/// A tour's consultation pairs (`tours.info.consultationPairs`).
///
/// Every tour without the key, a failed read and a malformed map give
/// [ConsultationPairs.none], which renders every side exactly as before. A
/// successful read is kept for the session (the map is written once per
/// event); a failure is not cached, so the next watch reads again.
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
        return ConsultationPairs.none;
      }
    });

/// The consultation pairs of [tourId], or [ConsultationPairs.none] while
/// they load, when they fail, and when [tourId] is empty.
ConsultationPairs watchConsultationPairs(WidgetRef ref, String? tourId) {
  final id = tourId?.trim() ?? '';
  if (id.isEmpty) return ConsultationPairs.none;
  return ref.watch(consultationPairsForTourProvider(id)).valueOrNull ??
      ConsultationPairs.none;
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
