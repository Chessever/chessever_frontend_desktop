part of 'rankings_reader.dart';

/// Only the twelve three-player cards and the ten displayed federations.
/// These rows are never used as a full list, search result or directory.
class RankingPreviews {
  RankingPreviews({
    DateTime Function()? now,
    String? Function(String)? read,
    void Function(String, String)? write,
  }) : _now = now ?? DateTime.now,
       _read = read ?? storage.read,
       _write = write ?? storage.write;

  final DateTime Function() _now;
  final String? Function(String) _read;
  final void Function(String, String) _write;
  final _memory = <String, ({DateTime saved, List<Object> rows})>{};
  static const _prefix = 'chessever.rankings.preview.v1.';
  // After half an hour show the last good rows while checking for updates.
  // Start clean each UTC month, including the January junior cutoff change.
  static const _fresh = Duration(minutes: 30);

  List<T>? _load<T extends Object>(
    String key,
    T Function(Map<String, dynamic>) decode,
    bool Function(List<T>) valid, {
    bool freshOnly = false,
  }) {
    final now = _now().toUtc();
    var entry = _memory[key];
    if (entry == null) {
      try {
        final text = _read('$_prefix$key');
        if (text == null || text.length > 8192) return null;
        final json = jsonDecode(text) as Map<String, dynamic>;
        final saved = DateTime.fromMillisecondsSinceEpoch(
          json['saved'] as int,
          isUtc: true,
        );
        final rows = List<T>.unmodifiable(
          (json['rows'] as List).cast<Map<String, dynamic>>().map(decode),
        );
        if (!valid(rows)) return null;
        entry = (saved: saved, rows: rows);
        _memory[key] = entry;
      } catch (_) {
        // Storage may be unavailable or contain an interrupted/corrupt write.
        return null;
      }
    }
    final age = now.difference(entry.saved);
    if (age.isNegative ||
        (freshOnly && age >= _fresh) ||
        now.year != entry.saved.year ||
        now.month != entry.saved.month) {
      return null;
    }
    return entry.rows as List<T>;
  }

  void _save<T extends Object>(
    String key,
    List<T> rows,
    Map<String, Object?> Function(T) encode,
  ) {
    final saved = _now().toUtc();
    _memory[key] = (saved: saved, rows: rows);
    try {
      final text = jsonEncode({
        'saved': saved.millisecondsSinceEpoch,
        'rows': rows.map(encode).toList(),
      });
      if (text.length <= 8192) _write('$_prefix$key', text);
    } catch (_) {
      // The in-memory cards still work if browser storage is disabled/full.
    }
  }

  bool _validPlayers(RankingList list, List<RankedPlayer> rows) =>
      rows.length == 3 &&
      rows.map((p) => p.id).toSet().length == 3 &&
      rows.every(
        (p) =>
            p.id > 0 && p.name.trim().isNotEmpty && (p.rating(list) ?? 0) > 0,
      );

  List<RankedPlayer>? players(
    RankingCategory category, {
    bool freshOnly = false,
  }) => _load<RankedPlayer>(
    category.slug,
    RankedPlayer.fromJson,
    (rows) => _validPlayers(category.list, rows),
    freshOnly: freshOnly,
  );

  void _rememberPlayers(RankingCategory category, List<RankedPlayer> rows) {
    if (!_validPlayers(category.list, rows)) return;
    _save(
      category.slug,
      rows,
      (p) => {
        'fideid': p.id,
        'name': p.name,
        'country': p.federation,
        'title': p.title,
        'rating': p.classical,
        'rapid_rating': p.rapid,
        'blitz_rating': p.blitz,
        'profilePath': p.profilePath,
      },
    );
  }

  bool _validFederations(List<RankedFederation> rows) =>
      rows.length == 10 &&
      rows.map((f) => f.code).toSet().length == 10 &&
      rows.every(
        (f) =>
            f.name.isNotEmpty &&
            f.slug.isNotEmpty &&
            (f.rank ?? 0) > 0 &&
            (f.average ?? 0) > 0,
      );

  List<RankedFederation>? federations({bool freshOnly = false}) => _load(
    'federations',
    RankedFederation.fromJson,
    _validFederations,
    freshOnly: freshOnly,
  );

  void _rememberFederations(List<RankedFederation> entries) {
    final rows = List<RankedFederation>.unmodifiable(
      entries.where((f) => f.rank != null && f.average != null).take(10),
    );
    if (!_validFederations(rows)) return;
    _save(
      'federations',
      rows,
      (f) => {
        'code': f.code,
        'slug': f.slug,
        'name': f.name,
        'rank': f.rank,
        'topTenAverage': f.average,
      },
    );
  }
}
