import 'package:flutter/foundation.dart' show visibleForTesting;

/// The raw `info.consultationPairs` of every tour row this session read in
/// full from Supabase (null when the row has no such key).
///
/// [TourRepository] records each full row it reads, so a tour the app has
/// already loaded never costs a second request just to learn it has no
/// consultation pairs. Rows from local storage are not recorded: a copy
/// cached before the key was written would wrongly say "no pairs".
class LoadedTourConsultationPairs {
  LoadedTourConsultationPairs._();

  static final Map<String, Object?> _byTourId = <String, Object?>{};

  /// Records the full `tours` rows [rows] (each with `id` and `info`).
  static void recordRows(Iterable<Object?> rows) {
    for (final row in rows) {
      if (row is! Map) continue;
      final id = row['id'];
      final info = row['info'];
      if (id is! String || id.trim().isEmpty || info is! Map) continue;
      _byTourId[id.trim()] = info['consultationPairs'];
    }
  }

  /// Whether [tourId]'s full row has been read this session.
  static bool has(String tourId) => _byTourId.containsKey(tourId.trim());

  /// The raw value read for [tourId]; null when absent or not read.
  static Object? raw(String tourId) => _byTourId[tourId.trim()];

  @visibleForTesting
  static void clear() => _byTourId.clear();
}
