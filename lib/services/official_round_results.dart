import 'dart:math' as math;

/// One scored entry from a real game or an official result. Null points are
/// unfinished/unavailable; non-played entries must set rated to false.
///
/// A card can hold games of more than one FIDE rating list (classical games
/// and a rapid playoff, a rapid and a blitz section). Each entry therefore
/// names its own list and carries the rating and K it is counted with; an
/// entry that names none follows the card's.
class ScorecardMetricGame {
  const ScorecardMetricGame({
    required this.points,
    required this.opponentRating,
    this.rated = true,
    this.pool,
    this.playerRating,
    this.kFactor,
  });
  final double? points;
  final double? opponentRating;
  final bool rated;

  /// `standard`, `rapid` or `blitz`: the list this game is rated on.
  final String? pool;

  /// The player's rating and K on that list. Null: the card's.
  final double? playerRating;
  final double? kFactor;
}

/// The estimates of one rating list on a card.
class ScorecardPoolMetrics {
  const ScorecardPoolMetrics({
    required this.games,
    required this.score,
    required this.performanceRating,
    required this.ratingChange,
  });

  /// Rated games on this list, and the points scored in them.
  final int games;
  final double score;
  final int? performanceRating;

  /// Null when any of the list's games has no change to add.
  final int? ratingChange;
}

class ScorecardMetricResult {
  ScorecardMetricResult({
    required this.performanceRating,
    required this.ratingChange,
    required List<int?> gameRatingChanges,
    List<double?> rawGameRatingChanges = const [],
    Map<String, ScorecardPoolMetrics> byPool = const {},
  }) : gameRatingChanges = List.unmodifiable(gameRatingChanges),
       rawGameRatingChanges = List.unmodifiable(rawGameRatingChanges),
       byPool = Map.unmodifiable(byPool);

  /// The card's two estimates. Null when its rated games are on more than
  /// one list: a rating change is a change to one rating, and a performance
  /// is measured against the ratings of one list. Read [byPool] then.
  final int? performanceRating;
  final int? ratingChange;
  final List<int?> gameRatingChanges;

  /// [gameRatingChanges] before rounding, for totals and for checks against
  /// a published figure.
  final List<double?> rawGameRatingChanges;

  /// The estimates of each list, in the order the lists first appear. The
  /// key is the entry's [ScorecardMetricGame.pool], or '' when it named none.
  final Map<String, ScorecardPoolMetrics> byPool;
}

// JavaScript Math.round uses ties towards +infinity (unlike Dart.round).
int _roundLikeWeb(double value) => (value + .5).floor();

bool _usable(double? value) => value != null && value.isFinite && value > 0;

class _PoolTally {
  var opponentRatings = 0.0;
  var score = 0.0;
  var games = 0;
  var rawRatingChange = 0.0;
  var ratedChanges = 0;
}

/// Estimates only: the source's linear performance approximation, not a
/// federation's published performance/rating or its exact rating tables.
///
/// [playerRating] and [kFactor] are the card's, used by every entry that
/// carries none of its own.
ScorecardMetricResult calculateScorecardMetrics({
  required double? playerRating,
  required double? kFactor,
  required Iterable<ScorecardMetricGame> games,
}) {
  final tallies = <String, _PoolTally>{};
  final changes = <int?>[];
  final rawChanges = <double?>[];
  for (final game in games) {
    final score = game.points;
    final rating = game.opponentRating;
    if (!game.rated ||
        score == null ||
        !const [0.0, .5, 1.0].contains(score) ||
        rating == null ||
        !rating.isFinite ||
        rating <= 0) {
      changes.add(null);
      rawChanges.add(null);
      continue;
    }
    final tally = tallies.putIfAbsent(game.pool ?? '', _PoolTally.new);
    tally.opponentRatings += rating;
    tally.score += score;
    tally.games++;
    final ownRating = game.playerRating ?? playerRating;
    final k = game.kFactor ?? kFactor;
    if (!_usable(ownRating) || !_usable(k)) {
      changes.add(null);
      rawChanges.add(null);
      continue;
    }
    final difference = (rating - ownRating!).clamp(-400, 400);
    final expected = 1 / (1 + math.pow(10, difference / 400));
    final change = k! * (score - expected);
    tally.rawRatingChange += change;
    tally.ratedChanges++;
    changes.add(_roundLikeWeb(change));
    rawChanges.add(change);
  }
  final byPool = <String, ScorecardPoolMetrics>{
    for (final MapEntry(key: pool, value: tally) in tallies.entries)
      pool: ScorecardPoolMetrics(
        games: tally.games,
        score: tally.score,
        performanceRating: _performance(tally),
        ratingChange:
            tally.ratedChanges == tally.games
                ? _roundLikeWeb(tally.rawRatingChange)
                : null,
      ),
  };
  final only = byPool.length == 1 ? byPool.values.single : null;
  return ScorecardMetricResult(
    performanceRating: only?.performanceRating,
    ratingChange: only?.ratingChange,
    gameRatingChanges: changes,
    rawGameRatingChanges: rawChanges,
    byPool: byPool,
  );
}

int _performance(_PoolTally tally) {
  final percentage = tally.score / tally.games;
  final delta =
      percentage >= 1
          ? 800
          : percentage <= 0
          ? -800
          : 400 * (2 * percentage - 1);
  return _roundLikeWeb(tally.opponentRatings / tally.games + delta);
}

/// Adapt one player's official results; callers must not pass the whole roster.
ScorecardMetricResult calculateOfficialScorecardMetrics({
  required double? playerRating,
  required double? kFactor,
  required Iterable<OfficialRoundResult> results,
}) => calculateScorecardMetrics(
  playerRating: playerRating,
  kFactor: kFactor,
  games: results.map(
    (r) => ScorecardMetricGame(
      points: r.points,
      opponentRating: r.opponentRating,
      rated: !r.nonPlayed,
    ),
  ),
);

/// Result-only domain data: never a game, never an invented game identifier.
class OfficialRoundResult {
  const OfficialRoundResult({
    required this.playerName,
    this.playerFideId,
    required this.roundId,
    required this.roundName,
    required this.roundNumber,
    this.tourId,
    this.color,
    required this.points,
    required this.opponentName,
    this.opponentFideId,
    this.opponentRating,
    this.opponentTitle,
    this.opponentFed,
    this.opponentRank,
    this.nonPlayed = false,
  });

  final String playerName;
  final String? playerFideId;
  final String roundId;
  final String roundName;
  final int roundNumber;
  final String? tourId;

  /// 'white', 'black', or null for a bye.
  final String? color;
  final double points;
  final String opponentName;
  final String? opponentFideId;
  final double? opponentRating;
  final String? opponentTitle;
  final String? opponentFed;
  final int? opponentRank;
  final bool nonPlayed;
}

class OfficialRoundResults {
  OfficialRoundResults({
    required this.roundId,
    required this.roundName,
    required this.roundNumber,
    this.tourId,
    required List<OfficialRoundResult> results,
  }) : results = List.unmodifiable(results);

  final String roundId;
  final String roundName;
  final int roundNumber;
  final String? tourId;
  final List<OfficialRoundResult> results;
}

/// Match by positive FIDE ID when both sides have one, otherwise exact name.
bool officialResultMatchesPlayer(
  OfficialRoundResult result, {
  required String playerName,
  Object? playerFideId,
  bool opponent = false,
}) {
  final left = _positiveFideId(
    opponent ? result.opponentFideId : result.playerFideId,
  );
  final right = _positiveFideId(playerFideId);
  if (left != null && right != null) return left == right;
  final key = _nameKey(playerName);
  return key.isNotEmpty &&
      key == _nameKey(opponent ? result.opponentName : result.playerName);
}

String? _positiveFideId(Object? value) {
  final text = value?.toString() ?? '';
  if (!RegExp(r'^[0-9]+$').hasMatch(text)) return null;
  final number = int.tryParse(text);
  return number != null && number > 0 ? number.toString() : null;
}

/// Null means absent OR ambiguous. Pass roundId for a per-round lookup.
OfficialRoundResult? findOfficialRoundResult(
  Iterable<OfficialRoundResults> rounds, {
  required String playerName,
  Object? playerFideId,
  String? roundId,
}) {
  OfficialRoundResult? found;
  for (final round in rounds) {
    if (roundId != null && round.roundId != roundId) continue;
    for (final result in round.results) {
      if (!officialResultMatchesPlayer(
        result,
        playerName: playerName,
        playerFideId: playerFideId,
      )) {
        continue;
      }
      if (found != null) return null;
      found = result;
    }
  }
  return found;
}

Map? _record(Object? value) => value is Map ? value : null;
String? _text(Object? value) => value is String ? value : null;
double? _finiteNumber(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
int? _positiveRank(Object? value) =>
    value is num &&
            value.isFinite &&
            value > 0 &&
            value == value.truncateToDouble()
        ? value.toInt()
        : null;
// This checkout has no Unicode normalization dependency. Preserve letters,
// numbers AND combining marks; do not transliterate or fuzzy-match identities.
// Unlike web NFKC, compatibility/composed-vs-decomposed spellings may fail closed.
String _nameKey(Object? value) =>
    value is String
        ? value.toLowerCase().replaceAll(
          RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true),
          '',
        )
        : '';

/// HTTPS mirrors identify the same section; ports and userinfo are forbidden.
String? chessResultsEventKey(Object? value) {
  if (value is! String) return null;
  // Uri canonicalizes :443 away, so validate the original authority too.
  if (!RegExp(
    r'^https://(?:(?:s[123]|www)\.)?chess-results\.com/',
    caseSensitive: false,
  ).hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !RegExp(
        r'^(?:(?:s[123]|www)\.)?chess-results\.com$',
        caseSensitive: false,
      ).hasMatch(uri.host)) {
    return null;
  }
  // Reject an empty userinfo marker too (Uri.userInfo alone cannot detect it).
  if (uri.authority.contains('@')) return null;
  return RegExp(
    r'^/tnr(\d+)\.aspx$',
    caseSensitive: false,
  ).firstMatch(uri.path)?.group(1);
}

// A roster can say "Perets, Dmytro" while the pairing says "Dmytro Perets".
// The same key covers all ways to exchange two intact parts, preserving
// the order within multi-word surnames and given names.
final _word = RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true);
String _nameRotationKey(String name) {
  final words = _word.allMatches(name.toLowerCase()).map((m) => m[0]!).toList();
  var key = words.join(' ');
  for (var i = 1; i < words.length; i++) {
    final rotation = [...words.skip(i), ...words.take(i)].join(' ');
    if (rotation.compareTo(key) < 0) key = rotation;
  }
  return key;
}

bool _isBye(Map? black) => const {
  'bye',
  'notpaired',
  'notpairedbye',
}.contains(_nameKey(black?['name']));

/// Late entries can be reseeded after the pairing sheets were published.
/// Accept different numbers only for a complete permutation of the roster.
/// A single missing or ambiguous identity leaves the strict checks in place.
Map<Map, Map>? _renumberedRound(List<Map> roster, List entries) {
  if (entries.length * 2 < roster.length || entries.length > roster.length) {
    return null;
  }
  final byName = <String, Map>{};
  final numbers = <int>{};
  final ids = <String>{};
  for (final player in roster) {
    final name = _nameRotationKey(_text(player['name']) ?? '');
    final number = _positiveRank(player['startNumber']);
    final id = _positiveFideId(player['fideId']);
    if (name.isEmpty ||
        byName.containsKey(name) ||
        number == null ||
        !numbers.add(number) ||
        id == null ||
        !ids.add(id)) {
      return null;
    }
    byName[name] = player;
  }
  final matched = Map<Map, Map>.identity();
  var changed = false;
  for (final entry in entries) {
    final pairing = _record(entry);
    final white = _record(pairing?['white']);
    final black = _record(pairing?['black']);
    if (white == null || black == null) return null;
    for (final side in [white, if (!_isBye(black)) black]) {
      final number = _positiveRank(side['no']);
      final player = byName.remove(_nameRotationKey(_text(side['name']) ?? ''));
      final rating = _finiteNumber(side['rating']);
      if (player == null ||
          number == null ||
          !numbers.remove(number) ||
          rating == null ||
          rating <= 0 ||
          rating != player['rating'] ||
          (side['fideId'] != null &&
              side['fideId'].toString() != player['fideId'].toString())) {
        return null;
      }
      if (number != player['startNumber']) changed = true;
      matched[side] = player;
    }
  }
  return changed && byName.isEmpty && numbers.isEmpty ? matched : null;
}

List<OfficialRoundResults> normalizeOfficialRoundResults(
  Object? rawTour,
  List<Object?> rawRoundRows,
) {
  final tour = _record(rawTour);
  final event = chessResultsEventKey(_record(tour?['info'])?['standings']);
  final players = tour?['players'];
  final roster = players is List ? players.whereType<Map>().toList() : <Map>[];
  if (event == null || roster.isEmpty) return const [];
  Map? identify(Object? value) {
    final p = _record(value);
    final name = _nameKey(p?['name']);
    if (p == null || name.isEmpty) return null;
    final number = num.tryParse('${p['no']}');
    final matches =
        roster.where((r) {
          final numbered = p['no'] != null && r['startNumber'] != null;
          if (numbered &&
              (number == null ||
                  number != num.tryParse('${r['startNumber']}'))) {
            return false;
          }
          if (p['fideId'] != null &&
              r['fideId'] != null &&
              '${p['fideId']}' != '${r['fideId']}') {
            return false;
          }
          final rosterName = _text(r['name']);
          return _nameKey(rosterName) == name ||
              (numbered &&
                  _positiveRank(number) != null &&
                  rosterName != null &&
                  _nameRotationKey(rosterName) ==
                      _nameRotationKey(p['name'] as String));
        }).toList();
    return matches.length == 1 ? matches.single : null;
  }

  final duplicateRoundIds = <String>{};
  final roundIds = <String>{};
  for (final row in rawRoundRows) {
    final id = _text(_record(row)?['id']);
    if (id != null && !roundIds.add(id)) duplicateRoundIds.add(id);
  }
  final output = <OfficialRoundResults>[];
  for (final rawRound in rawRoundRows) {
    final round = _record(rawRound);
    final table = _record(round?['pairings']);
    final match = RegExp(
      r'(?:^|-)round-(\d+)$',
    ).firstMatch(_text(round?['slug']) ?? '');
    final number = int.tryParse(match?.group(1) ?? '');
    if (round == null ||
        round['id'] is! String ||
        (round['id'] as String).isEmpty ||
        (tour?['id'] != null &&
            round['tour_id'] != null &&
            tour?['id'] != round['tour_id']) ||
        table == null ||
        table['format'] != 'individual' ||
        chessResultsEventKey(table['sourceUrl']) != event ||
        table['pairings'] is! List ||
        (table['pairings'] as List).length > 2000 ||
        number == null ||
        number <= 0 ||
        num.tryParse('${table['round_number']}') != number) {
      continue;
    }
    final roundId = round['id'] as String;
    final roundName = _text(round['name']) ?? 'Round $number';
    final tourId = _text(tour?['id']);
    if (duplicateRoundIds.contains(roundId)) continue;
    final results = <OfficialRoundResult>[];
    final seen = <String>{};
    var valid = true;
    final entries = table['pairings'] as List;
    final renumbered = _renumberedRound(roster, entries);
    for (final entry in entries) {
      final pairing = _record(entry);
      final white = _record(pairing?['white']);
      final black = _record(pairing?['black']);
      final bye = _isBye(black);
      final w = renumbered?[white] ?? identify(white);
      final b = bye ? null : renumbered?[black] ?? identify(black);
      if (white == null ||
          black == null ||
          w == null ||
          (!bye && b == null) ||
          (!bye && _nameKey(w['name']) == _nameKey(b?['name']))) {
        valid = false;
        break;
      }
      if (!seen.add(_nameKey(w['name'])) ||
          (b != null && !seen.add(_nameKey(b['name'])))) {
        valid = false;
        break;
      }
      final raw = (_text(pairing?['result']) ?? '').replaceAll(
        RegExp(r'\s'),
        '',
      );
      final marks =
          bye
              ? const <String, List<double>>{
                '1': [1],
                '½': [.5],
                '0.5': [.5],
                '0': [0],
              }[raw]
              : const <String, List<double>>{
                '1-0': [1, 0],
                '0-1': [0, 1],
                '½-½': [.5, .5],
                '1/2-1/2': [.5, .5],
                '+--': [1, 0],
                '--+': [0, 1],
                '0-0': [0, 0],
                '---': [0, 0],
              }[raw];
      if (marks == null) continue;
      final nonPlayed = bye || const {'+--', '--+', '0-0', '---'}.contains(raw);
      for (var side = 0; side < (bye ? 1 : 2); side++) {
        final player = (side == 0 ? w : b)!;
        final opponent = side == 0 ? b : w;
        final rawOpponent = side == 0 ? black : white;
        results.add(
          OfficialRoundResult(
            playerName: player['name'] as String,
            playerFideId: player['fideId']?.toString(),
            roundId: roundId,
            roundName: roundName,
            roundNumber: number,
            tourId: tourId,
            color:
                bye
                    ? null
                    : side == 0
                    ? 'white'
                    : 'black',
            points: marks[side],
            opponentName: (opponent?['name'] ?? rawOpponent['name']) as String,
            opponentFideId: opponent?['fideId']?.toString(),
            opponentRating: _finiteNumber(rawOpponent['rating']),
            opponentTitle: _text(opponent?['title']),
            opponentFed: _text(opponent?['fed']),
            opponentRank: _positiveRank(opponent?['rank']),
            nonPlayed: nonPlayed,
          ),
        );
      }
    }
    if (valid && results.isNotEmpty) {
      output.add(
        OfficialRoundResults(
          roundId: roundId,
          roundName: roundName,
          roundNumber: number,
          tourId: tourId,
          results: results,
        ),
      );
    }
  }
  return output;
}
