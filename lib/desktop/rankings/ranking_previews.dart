part of 'rankings_reader.dart';

enum _Origin { response, disk, release }

typedef _SavedRanking =
    ({DateTime saved, String? revision, Object data, _Origin origin});

/// Synchronous first paint for the twelve cards, the federation directory
/// and a bounded number of recently viewed first pages. Only responses
/// verified by the source carry a publication revision and go to disk.
class RankingPreviews {
  RankingPreviews({
    DateTime Function()? now,
    String? Function(String)? read,
    void Function(String, String)? write,
    void Function(String)? remove,
    String release = const String.fromEnvironment('CHESSEVER_RANKINGS_START'),
  }) : _now = now ?? DateTime.now,
       _releaseText = release,
       _read = read ?? storage.read,
       _write = write ?? storage.write,
       _remove = remove ?? storage.remove;

  final DateTime Function() _now;
  final String? Function(String) _read;
  final void Function(String, String) _write;
  final void Function(String) _remove;
  final String _releaseText;
  late final _release = _decodeRelease();
  final _memory = <String, _SavedRanking>{};
  static const _prefix = 'chessever.rankings.v2.';
  static const _pageLimit = 12;

  // Only web releases carry this small, public snapshot. Keep it separate
  // from the user's verified rows until the API confirms its revision.
  Map<String, dynamic>? _decodeRelease() {
    if (_releaseText.isEmpty || _releaseText.length > 32768) return null;
    try {
      return jsonDecode(_releaseText) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  DateTime? _releaseTime() {
    final saved = _release?['saved'];
    if (saved is! int) return null;
    final age = _now().millisecondsSinceEpoch - saved;
    if (age < 0 || age >= const Duration(days: 35).inMilliseconds) return null;
    return DateTime.fromMillisecondsSinceEpoch(saved, isUtc: true);
  }

  // A top ten is enough to paint the hub. Never substitute it for the
  // directory, country lookup, search, or the full standings.
  List<RankedFederation>? releaseTopTen() {
    final saved = _releaseTime();
    final now = _now().toUtc();
    if (saved == null || saved.year != now.year || saved.month != now.month) {
      return null;
    }
    try {
      final rows = _release!['federations'] as List;
      if (rows.length != 10) return null;
      final entries = <RankedFederation>[];
      for (final row in rows) {
        final identity = federationIdentities.entries.firstWhere(
          (e) => e.value.$1 == row['code'],
        );
        if (row['rank'] != entries.length + 1) return null;
        entries.add(
          RankedFederation.fromJson({
            'code': identity.value.$1,
            'name': identity.value.$2,
            'slug': identity.key,
            'rank': row['rank'],
            'topTenAverage': row['topTenAverage'],
          }),
        );
      }
      return _validFederations(entries) ? List.unmodifiable(entries) : null;
    } catch (_) {
      return null;
    }
  }

  static String pageKey(RankingQuery query) {
    // Match preloadRankings. Older snapshots lack the first-page summary.
    final countryVersion =
        countryRankingSummaryCodes.contains(query.country) ? 'v3' : 'v2';
    final path =
        query.country == null
            ? 'category/${query.category}'
            : 'country-$countryVersion/${query.country}';
    final params = [
      if (query.country != null && query.list != RankingList.classical)
        'list=${query.list.name}',
      if (query.all) 'scope=all',
    ];
    return 'page.$path${params.isEmpty ? '' : '?${params.join('&')}'}';
  }

  int _maxLength(String key) =>
      key == 'federations' || key.startsWith('page.') ? 131072 : 8192;

  T? _load<T extends Object>(
    String key,
    T? Function(Map<String, dynamic>) decode,
  ) {
    final now = _now().toUtc();
    var entry = _memory[key];
    if (entry == null) {
      try {
        final text = _read('$_prefix$key');
        if (text == null || text.length > _maxLength(key)) return null;
        final json = jsonDecode(text) as Map<String, dynamic>;
        final revision = _revision(json['revision']);
        if (revision == null) return null;
        final saved = DateTime.fromMillisecondsSinceEpoch(
          json['saved'] as int,
          isUtc: true,
        );
        final data = decode(json);
        if (data == null) return null;
        entry = (
          saved: saved,
          revision: revision,
          data: data,
          origin: _Origin.disk,
        );
        _memory[key] = entry;
      } catch (_) {
        return null;
      }
    }
    final age = now.difference(entry.saved);
    // Junior eligibility also changes each January, independently of an import.
    if (age.isNegative ||
        (entry.origin == _Origin.release && _releaseTime() == null) ||
        (entry.revision == null && age >= const Duration(seconds: 30)) ||
        (entry.saved.year != now.year &&
            (key.contains('-junior-prospects') ||
                key.contains('-girls-prospects')))) {
      _memory.remove(key);
      return null;
    }
    return entry.data as T;
  }

  void _save(
    String key,
    String? revision,
    Object data,
    Map<String, Object?> Function() encode,
  ) {
    final saved = _now().toUtc();
    // An unverified fallback may fill a cold card, but must never replace
    // verified rows already on screen, even for the short in-memory window.
    if (revision == null &&
        _memory[key]?.revision != null &&
        _memory[key]?.origin != _Origin.release) {
      return;
    }
    _memory[key] = (
      saved: saved,
      revision: revision,
      data: data,
      origin: _Origin.response,
    );
    if (key.startsWith('page.')) {
      final pages = _memory.keys.where((k) => k.startsWith('page.'));
      if (pages.length > _pageLimit) _memory.remove(pages.first);
    }
    if (revision == null) return;
    try {
      final text = jsonEncode({
        'saved': saved.millisecondsSinceEpoch,
        'revision': revision,
        ...encode(),
      });
      if (text.length > _maxLength(key)) return;
      if (key.startsWith('page.')) {
        const index = '${_prefix}pages';
        final prior = jsonDecode(_read(index) ?? '[]') as List;
        final pages =
            prior
                .whereType<String>()
                .where((k) => k.startsWith('page.') && k != key)
                .toSet()
                .toList();
        pages.add(key);
        while (pages.length > _pageLimit) {
          _remove('$_prefix${pages.removeAt(0)}');
        }
        _write(index, jsonEncode(pages));
      }
      _write('$_prefix$key', text);
    } catch (_) {
      // Browsers may disable storage or run out of quota.
    }
  }

  bool _validPlayers(RankingList list, List<RankedPlayer> rows) =>
      rows.isNotEmpty &&
      rows.length <= 100 &&
      rows.map((p) => p.id).toSet().length == rows.length &&
      rows.every(
        (p) =>
            p.id > 0 && p.name.trim().isNotEmpty && (p.rating(list) ?? 0) > 0,
      );

  List<RankedPlayer> _decodePlayers(Map<String, dynamic> json) =>
      List<RankedPlayer>.unmodifiable(
        (json['rows'] as List).cast<Map<String, dynamic>>().map(
          RankedPlayer.fromJson,
        ),
      );

  List<RankedPlayer>? players(RankingCategory category) {
    List<RankedPlayer>? decode(Map<String, dynamic> json) {
      final rows = _decodePlayers(json);
      return rows.length == rankingPreviewSize &&
              _validPlayers(category.list, rows)
          ? rows
          : null;
    }

    final cached = _load(category.slug, decode);
    if (cached != null) return cached;
    final saved = _releaseTime();
    final revision = _revision(_release?['revision']);
    if (saved == null || revision == null) return null;
    if ((category.group == RankingGroup.juniors ||
            category.group == RankingGroup.girls) &&
        saved.year != _now().toUtc().year) {
      return null;
    }
    try {
      final rows = decode({'rows': _release!['cards'][category.slug]});
      if (rows == null) return null;
      _memory[category.slug] = (
        saved: saved,
        revision: revision,
        data: rows,
        origin: _Origin.release,
      );
      return rows;
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> _playerFields(RankedPlayer p) => {
    'fideid': p.id,
    'name': p.name,
    'country': p.federation,
    'title': p.title,
    'rating': p.classical,
    'rapid_rating': p.rapid,
    'blitz_rating': p.blitz,
    'profilePath': p.profilePath,
  };

  void _rememberPlayers(
    RankingCategory category,
    List<RankedPlayer> rows,
    String? revision,
  ) {
    if (rows.length != rankingPreviewSize ||
        !_validPlayers(category.list, rows)) {
      return;
    }
    _save(
      category.slug,
      revision,
      rows,
      () => {'rows': rows.map(_playerFields).toList()},
    );
  }

  RankingPlayers? page(RankingQuery query) => _load(pageKey(query), (json) {
    final rows = _decodePlayers(json);
    final cursor = json['nextCursor'] as String?;
    if (!_validPlayers(query.list, rows) ||
        (cursor != null && (cursor.isEmpty || cursor.length > 512))) {
      return null;
    }
    final summarized = countryRankingSummaryCodes.contains(query.country);
    final summary = summarized ? _summaryText(json['summary']) : null;
    if (summarized && summary == null) return null;
    return (players: rows, nextCursor: cursor, summary: summary);
  });

  void _rememberPage(RankingQuery query, RankingPlayers page, String revision) {
    if (!_validPlayers(query.list, page.players)) return;
    _save(
      pageKey(query),
      revision,
      page,
      () => {
        'nextCursor': page.nextCursor,
        if (page.summary != null) 'summary': page.summary,
        'rows': [
          for (final p in page.players)
            {
              ..._playerFields(p),
              'rank': p.listRank,
              'birthday': p.birthYear,
              if (p.inactive) 'flag': 'i',
              for (final list in RankingList.values) ...{
                '${list == RankingList.classical ? '' : '${list.name}_'}peak_rating':
                    p.peak(list).rating,
                '${list == RankingList.classical ? '' : '${list.name}_'}peak_rating_period':
                    p.peak(list).period?.toIso8601String(),
              },
            },
        ],
      },
    );
  }

  bool _validFederations(List<RankedFederation> rows) =>
      rows.length >= 10 &&
      rows.length <= 512 &&
      rows.map((f) => f.code).toSet().length == rows.length &&
      rows.every(
        (f) =>
            f.name.isNotEmpty &&
            f.slug.isNotEmpty &&
            RegExp(r'^[A-Z]{3}$').hasMatch(f.code),
      ) &&
      rows.where((f) => (f.rank ?? 0) > 0 && (f.average ?? 0) > 0).length >= 10;

  List<RankedFederation>? federations() => _load('federations', (json) {
    final rows = List<RankedFederation>.unmodifiable(
      (json['rows'] as List).cast<Map<String, dynamic>>().map(
        RankedFederation.fromJson,
      ),
    );
    return _validFederations(rows) ? rows : null;
  });

  void _rememberFederations(List<RankedFederation> entries, String? revision) {
    if (!_validFederations(entries)) return;
    _save(
      'federations',
      revision,
      entries,
      () => {
        'rows': [
          for (final f in entries)
            {
              'code': f.code,
              'slug': f.slug,
              'name': f.name,
              'rank': f.rank,
              'topTenAverage': f.average,
            },
        ],
      },
    );
  }
}
