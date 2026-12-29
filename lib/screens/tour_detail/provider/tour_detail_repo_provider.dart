import 'dart:async';
import 'dart:convert';

import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final tourDetailRepoProvider = AutoDisposeProvider<_TourDetailRepo>((ref) {
  return _TourDetailRepo();
});

class _TourDetailRepo {
  static const _prefix = 'selected_tour_';

  Future<void> saveSelectedTourId({
    required String groupEventId,
    required String tourId,
  }) async {
    final db = AppDatabase.instance;
    await db.setString('$_prefix$groupEventId', tourId);
  }

  Future<String?> getSelectedTourId(String groupEventId) async {
    final db = AppDatabase.instance;
    return await db.getString('$_prefix$groupEventId');
  }

  /// Optional: clear tourId for a given groupEventId
  Future<void> clearSelectedTourId(String groupEventId) async {
    final db = AppDatabase.instance;
    await db.remove('$_prefix$groupEventId');
  }
}

/// The sections the reader picked from an event's Section list, and when.
/// How long a pick counts is up to [sectionToOpen]: one in a league can count
/// for months.
class SectionPicks {
  SectionPicks({required AppDatabase? store, DateTime Function()? now})
    : _database = store,
      _now = now ?? DateTime.now {
    unawaited(_load());
  }

  static const _key = 'picked_event_sections';
  static const _keptFor = Duration(days: 400);
  static const _kept = 200;

  final AppDatabase? _database;
  final DateTime Function() _now;
  final Map<String, DateTime> _picks = {};

  bool _fresh(DateTime at) => _now().difference(at) <= _keptFor;

  Future<void> _load() async {
    try {
      final raw = await _database?.getString(_key);
      if (raw == null) return;
      for (final MapEntry(:key, :value)
          in (jsonDecode(raw) as Map<String, dynamic>).entries) {
        final at = DateTime.tryParse('$value');
        // A pick made while this was read is the newer one.
        if (at != null && _fresh(at)) _picks.putIfAbsent(key, () => at);
      }
    } catch (_) {
      // Without the stored picks an event opens on its default section.
    }
  }

  /// Known at once; storing it may take longer.
  void save(String sectionId) {
    _picks[sectionId] = _now();
    _picks.removeWhere((_, at) => !_fresh(at));
    if (_picks.length > _kept) {
      final latest = _picks.values.sorted((a, b) => b.compareTo(a));
      _picks.removeWhere((_, at) => at.isBefore(latest[_kept - 1]));
    }
    unawaited(_store());
  }

  Future<void> _store() async {
    try {
      await _database?.setString(
        _key,
        jsonEncode({
          for (final MapEntry(:key, :value) in _picks.entries)
            key: value.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {
      // It still counts until the app is closed.
    }
  }

  /// The latest pick among an event's sections.
  SectionPick? among(Iterable<String> sectionIds) {
    SectionPick? latest;
    for (final id in sectionIds) {
      final at = _picks[id];
      if (at == null) continue;
      if (latest == null || at.isAfter(latest.at)) latest = (id: id, at: at);
    }
    return latest;
  }
}

final sectionPicksProvider = Provider<SectionPicks>(
  (_) => SectionPicks(store: AppDatabase.instance),
);
