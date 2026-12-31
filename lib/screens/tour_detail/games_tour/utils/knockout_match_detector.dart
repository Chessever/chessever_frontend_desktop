import 'package:chessever/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Utility class to detect and handle knockout tournament formats
/// where players face each other multiple times in matches
class KnockoutMatchDetector {
  /// Detects if this is a 1v1 match format event (e.g., "12-game Match").
  ///
  /// Returns true when the tour format string contains "match"
  /// (case-insensitive) AND there are exactly 2 unique players.
  static bool isMatchFormat(String? formatString, List<GamesTourModel> games) {
    if (formatString == null || formatString.isEmpty || games.isEmpty) {
      return false;
    }

    if (!formatString.toLowerCase().contains('match')) return false;

    final identities = _ParticipantIdentityRegistry(games);
    // Count unique players
    final players = <String>{};
    for (final game in games) {
      final whiteId = identities.idFor(game.whitePlayer);
      final blackId = identities.idFor(game.blackPlayer);
      if (whiteId == null || blackId == null) continue;
      players.add(whiteId);
      players.add(blackId);
      if (players.length > 2) return false; // early exit
    }

    return players.length == 2;
  }

  /// Detects if games follow a knockout match format
  ///
  /// A knockout match format is identified by:
  /// 1. Multiple games between the same player pairs
  /// 2. Round slugs following patterns like "game-1", "game-2", "tiebreak-*"
  /// 3. Sequential games (game-1, game-2, etc.) for same players
  static bool isKnockoutMatchFormat(List<GamesTourModel> games) {
    if (games.length < 4) return false; // Need at least 2 matches of 2 games

    // Check for game-N pattern in round slugs
    final gamePatternCount =
        games.where((g) {
          final slug = g.roundSlug?.toLowerCase() ?? '';
          return RegExp(r'game-\d+').hasMatch(slug);
        }).length;

    // Check for tiebreak pattern
    final tiebreakPatternCount =
        games.where((g) {
          final slug = g.roundSlug?.toLowerCase() ?? '';
          return slug.contains('tiebreak');
        }).length;

    // If more than 30% of games follow these patterns, likely a knockout format
    final patternRatio =
        (gamePatternCount + tiebreakPatternCount) / games.length;
    if (patternRatio < 0.3) return false;

    // Check for repeated player matchups
    final matchups = <String, int>{};
    final identities = _ParticipantIdentityRegistry(games);
    for (final game in games) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matchups[key] = (matchups[key] ?? 0) + 1;
    }

    // A single unique matchup means a 1v1 match (e.g., World Championship,
    // Gurel vs Van Foreest), NOT a knockout bracket. Knockouts require
    // multiple distinct matchups (e.g., Player A vs B, Player C vs D).
    if (matchups.length <= 1) return false;

    // Count matchups with 2+ games (actual matches)
    final multiGameMatchups =
        matchups.values.where((count) => count >= 2).length;
    final matchupRatio = multiGameMatchups / matchups.length;

    // If more than 50% of matchups have multiple games, it's a knockout format
    return matchupRatio > 0.5;
  }

  /// Whether a tournament already proven to be knockout can safely render
  /// these games as player-pair match sections.
  ///
  /// Unlike [isKnockoutMatchFormat], this deliberately does not require
  /// `game-N` or `tiebreak` round slugs. Current feeds can publish a whole
  /// playoff stage under one generic round. The caller must supply the trusted
  /// tournament-format decision; this method only verifies that every game has
  /// two resolvable participant identities so no board disappears while
  /// grouping.
  static bool canGroupConfirmedKnockout(List<GamesTourModel> games) {
    if (games.isEmpty) return false;
    final matches = groupByMatches(games);
    if (matches.isEmpty) return false;
    final groupedGameCount = matches.values.fold<int>(
      0,
      (count, matchGames) => count + matchGames.length,
    );
    return groupedGameCount == games.length;
  }

  /// Groups games by matches (same player pairs) within the SAME round
  /// This ensures matches from different rounds (e.g., Round 1 vs Round 2) are separate
  /// Returns a map of match key -> list of games in that match
  static Map<String, List<GamesTourModel>> groupByMatches(
    List<GamesTourModel> games,
  ) {
    final matches = <String, List<GamesTourModel>>{};
    final identities = _ParticipantIdentityRegistry(games);

    for (final game in games) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matches.putIfAbsent(key, () => []).add(game);
    }

    for (final matchGames in matches.values) {
      _sortMatchGamesInOrder(matchGames);
    }

    return matches;
  }

  /// A match's games in game order: by `[Round]` game number when the tags
  /// number them (contract §5), else by round slug (game-1, game-2,
  /// tiebreak-1, etc.).
  static void _sortMatchGamesInOrder(List<GamesTourModel> matchGames) {
    final numbers = roundTagGameNumbers(matchGames);
    matchGames.sort((a, b) {
      final aNumber = numbers[a.gameId];
      final bNumber = numbers[b.gameId];
      if (aNumber != null && bNumber != null && aNumber != bNumber) {
        return aNumber.compareTo(bNumber);
      }
      return _compareRoundSlugs(a.roundSlug, b.roundSlug);
    });
  }

  /// Game numbers from the `[Round "A.B"]` tags of one match, when A
  /// numbers its games: at least two tagged games, each with its own A
  /// (contract §5). Empty otherwise: one shared A is a stage (Speed Chess
  /// Championship `05.01`, `05.02`), not a game.
  static Map<String, int> roundTagGameNumbers(List<GamesTourModel> games) {
    final numbers = <String, int>{};
    for (final game in games) {
      final pgn = game.pgn;
      if (pgn == null || pgn.isEmpty) continue;
      final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
      final value = _pgnRoundTagPattern.firstMatch(head)?.group(1)?.trim();
      final first = int.tryParse((value ?? '').split('.').first.trim());
      if (first != null) numbers[game.gameId] = first;
    }
    final distinct = numbers.values.toSet();
    if (numbers.length < 2 || distinct.length != numbers.length) {
      return const <String, int>{};
    }
    return numbers;
  }

  static final RegExp _pgnRoundTagPattern = RegExp(
    r'^\s*\[Round\s+"([^"]*)"\s*\]',
    multiLine: true,
  );

  /// Groups games by MATCHES first (same player pairs across ALL rounds/games)
  /// This is the correct structure for knockout tournaments where:
  /// - Adams vs Alrehaili play Game 1 (round_id: t8DzIZPc)
  /// - Same match Game 2 (round_id: NUcmLDqC)
  /// - Same match Tiebreaks (round_id: xyz)
  /// Returns a map of match key -> all games in that match (across all rounds)
  static Map<String, List<GamesTourModel>> groupByMatchesAcrossAllRounds(
    List<GamesTourModel> allGames,
  ) {
    final matches = <String, List<GamesTourModel>>{};
    final identities = _ParticipantIdentityRegistry(allGames);

    for (final game in allGames) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matches.putIfAbsent(key, () => []).add(game);
    }

    for (final matchGames in matches.values) {
      _sortMatchGamesInOrder(matchGames);
    }

    return matches;
  }

  /// Extracts the tournament round name from tour name
  /// Examples:
  /// - "FIDE World Cup 2025 | Quarterfinals" → "Quarterfinals"
  /// - "Tournament Name | Round 1" → "Round 1"
  /// - "Tournament Name | Semifinals" → "Semifinals"
  /// - "Tournament Name" → "Round 1" (default if no separator found)
  static String extractTournamentRoundName(String tourName) {
    // Look for pipe separator
    if (tourName.contains('|')) {
      final parts = tourName.split('|');
      if (parts.length >= 2) {
        // Return the part after the last pipe, trimmed
        return parts.last.trim();
      }
    }

    // Check if the tour name itself contains round indicators
    final roundMatch = RegExp(
      r'round\s+(\d+)',
      caseSensitive: false,
    ).firstMatch(tourName);
    if (roundMatch != null) {
      return 'Round ${roundMatch.group(1)}';
    }

    // Check for common stage names in the tour name
    final lowerName = tourName.toLowerCase();
    if (lowerName.contains('final') && !lowerName.contains('semifinal')) {
      return 'Finals';
    } else if (lowerName.contains('semifinal')) {
      return 'Semifinals';
    } else if (lowerName.contains('quarterfinal')) {
      return 'Quarterfinals';
    }

    // Default fallback
    return 'Round 1';
  }

  /// Determines the actual tournament round/stage for a match
  /// (e.g., "Round 1", "Quarterfinals", "Semifinals", "Finals")
  /// Currently extracts from roundId, but could be enhanced to detect stage from number of players
  static String getTournamentStage(List<GamesTourModel> matchGames) {
    if (matchGames.isEmpty) return 'Unknown';

    // Try to extract round number from first game's roundId
    final firstGame = matchGames.first;
    final roundId = firstGame.roundId;

    // Check if there's a round number in the roundId
    final match = RegExp(
      r'round[\s-]*(\d+)',
      caseSensitive: false,
    ).firstMatch(roundId);
    if (match != null) {
      return 'Round ${match.group(1)}';
    }

    // Default: return "Round 1" for simplicity
    return 'Round 1';
  }

  /// Creates a match header model for displaying match information
  static MatchHeaderModel createMatchHeader(
    String matchKey,
    List<GamesTourModel> matchGames,
  ) {
    if (matchGames.isEmpty) {
      throw ArgumentError('Match must have at least one game');
    }

    final firstGame = matchGames.first;
    // Calculate match score
    final score = scoreMatchGames(matchGames);

    // Extract base round name (e.g., "Round 1" from "game-1")
    final roundName = _extractBaseRoundName(matchGames);

    return MatchHeaderModel(
      matchKey: matchKey,
      player1Card: firstGame.whitePlayer,
      player2Card: firstGame.blackPlayer,
      player1Score: score.player1Score,
      player2Score: score.player2Score,
      games: matchGames,
      roundName: roundName,
      isComplete: _isMatchComplete(matchGames),
    );
  }

  /// Formats round slug for display
  /// Examples:
  /// - "game-1" -> "Game 1"
  /// - "game-2" -> "Game 2"
  /// - "tiebreak-1-rapid-1" -> "Tiebreak 1 - Rapid 1"
  /// - "tiebreak-2-blitz-1" -> "Tiebreak 2 - Blitz 1"
  static String formatRoundSlug(String? slug) {
    if (slug == null || slug.isEmpty) return '';

    final lower = slug.toLowerCase();

    // Handle standard game format
    if (lower.startsWith('game-')) {
      final num = lower.replaceAll('game-', '');
      return 'Game $num';
    }

    // Handle tiebreak formats
    if (lower.contains('tiebreak')) {
      // Extract tiebreak number and type
      final tiebreakMatch = RegExp(r'tiebreak-(\d+)').firstMatch(lower);
      final rapidMatch = RegExp(r'rapid-(\d+)').firstMatch(lower);
      final blitzMatch = RegExp(r'blitz-(\d+)').firstMatch(lower);
      final armageddonMatch = RegExp(r'armageddon').hasMatch(lower);

      final parts = <String>[];

      if (tiebreakMatch != null) {
        final tbNum = tiebreakMatch.group(1);
        parts.add('Tiebreak $tbNum');
      } else {
        parts.add('Tiebreak');
      }

      if (rapidMatch != null) {
        parts.add('Rapid ${rapidMatch.group(1)}');
      } else if (blitzMatch != null) {
        parts.add('Blitz ${blitzMatch.group(1)}');
      } else if (armageddonMatch) {
        parts.add('Armageddon');
      }

      return parts.join(' - ');
    }

    // Fallback: capitalize first letter of each word
    return slug
        .split(RegExp(r'[-_\s]'))
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase() + s.substring(1))
        .join(' ');
  }

  /// Groups matches by their base round (e.g., all "game-1" matches together)
  static Map<String, List<MatchHeaderModel>> groupMatchesByRound(
    List<MatchHeaderModel> matches,
  ) {
    final grouped = <String, List<MatchHeaderModel>>{};

    for (final match in matches) {
      grouped.putIfAbsent(match.roundName, () => []).add(match);
    }

    return grouped;
  }

  // Private helper methods

  static String? _getMatchupKey(
    PlayerCard player1,
    PlayerCard player2,
    _ParticipantIdentityRegistry identities,
  ) {
    final player1Id = identities.idFor(player1);
    final player2Id = identities.idFor(player2);
    if (player1Id == null || player2Id == null) return null;
    final sorted = [player1Id, player2Id]..sort();
    return '${sorted[0]}|${sorted[1]}';
  }

  static int _compareRoundSlugs(String? a, String? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;

    // Extract numbers and types for sorting
    final aInfo = _parseRoundSlugInfo(a);
    final bInfo = _parseRoundSlugInfo(b);

    // First compare by type priority (game < tiebreak)
    if (aInfo.typePriority != bInfo.typePriority) {
      return aInfo.typePriority.compareTo(bInfo.typePriority);
    }

    // Then compare by main number
    if (aInfo.mainNumber != bInfo.mainNumber) {
      return aInfo.mainNumber.compareTo(bInfo.mainNumber);
    }

    // Then compare by sub number
    return aInfo.subNumber.compareTo(bInfo.subNumber);
  }

  static _RoundSlugInfo _parseRoundSlugInfo(String slug) {
    final lower = slug.toLowerCase();

    // Check if it's a regular game
    if (lower.startsWith('game-')) {
      final num = int.tryParse(lower.replaceAll('game-', '')) ?? 0;
      return _RoundSlugInfo(typePriority: 0, mainNumber: num, subNumber: 0);
    }

    // Check if it's a tiebreak
    if (lower.contains('tiebreak')) {
      final tiebreakMatch = RegExp(r'tiebreak-(\d+)').firstMatch(lower);
      final rapidMatch = RegExp(r'rapid-(\d+)').firstMatch(lower);
      final blitzMatch = RegExp(r'blitz-(\d+)').firstMatch(lower);

      final tiebreakNum = int.tryParse(tiebreakMatch?.group(1) ?? '1') ?? 1;
      final subNum =
          int.tryParse(rapidMatch?.group(1) ?? blitzMatch?.group(1) ?? '1') ??
          1;

      // Priority: 10 for rapid, 20 for blitz, 30 for armageddon
      int typePriority = 10;
      if (blitzMatch != null) typePriority = 20;
      if (lower.contains('armageddon')) typePriority = 30;

      return _RoundSlugInfo(
        typePriority: typePriority + tiebreakNum,
        mainNumber: tiebreakNum,
        subNumber: subNum,
      );
    }

    // A stage-prefixed leg ("finals-game-2", "round-of-16-game-1") is the
    // same game N; a decider named in another language or style
    // ("finals-esitlik-bozma-maclar", "semifinals-playoff", "armageddon")
    // comes after every game of the match.
    final stageGame = RegExp(r'(?:^|-)game-(\d+)$').firstMatch(lower);
    if (stageGame != null) {
      return _RoundSlugInfo(
        typePriority: 0,
        mainNumber: int.parse(stageGame.group(1)!),
        subNumber: 0,
      );
    }
    if (RegExp(
      r'esitlik|playoff|play-off|armageddon|rapid|blitz|sudden-death',
    ).hasMatch(lower)) {
      return _RoundSlugInfo(
        typePriority: lower.contains('armageddon') ? 30 : 10,
        mainNumber: 0,
        subNumber: 0,
      );
    }

    // Fallback
    return _RoundSlugInfo(typePriority: 999, mainNumber: 0, subNumber: 0);
  }

  static ({double player1Score, double player2Score}) scoreMatchGames(
    List<GamesTourModel> games, {
    PlayerCard? player1,
    int Function(GamesTourModel game)? winPoints,
  }) {
    double player1Score = 0.0;
    double player2Score = 0.0;

    if (games.isEmpty) return (player1Score: 0.0, player2Score: 0.0);

    final identities = _ParticipantIdentityRegistry(games, anchor: player1);
    final player1Id = identities.idFor(player1 ?? games.first.whitePlayer);

    for (final game in games) {
      final status = game.effectiveGameStatus;
      final isPlayer1White = identities.idFor(game.whitePlayer) == player1Id;

      final weight = (winPoints?.call(game) ?? 1).toDouble();
      switch (status) {
        case GameStatus.whiteWins:
          if (isPlayer1White) {
            player1Score += weight;
          } else {
            player2Score += weight;
          }
          break;
        case GameStatus.blackWins:
          if (isPlayer1White) {
            player2Score += weight;
          } else {
            player1Score += weight;
          }
          break;
        case GameStatus.draw:
          player1Score += weight / 2;
          player2Score += weight / 2;
          break;
        default:
          break;
      }
    }

    return (player1Score: player1Score, player2Score: player2Score);
  }

  static String _extractBaseRoundName(List<GamesTourModel> games) {
    if (games.isEmpty) return 'Round';

    // Try to find the base round from the first game's round slug
    final firstSlug = games.first.roundSlug?.toLowerCase() ?? '';

    // If it's a "game-N" pattern, extract the round number
    if (firstSlug.startsWith('game-')) {
      return 'Round 1'; // All games in same knockout round are "Round 1"
    }

    // For tournaments with actual round numbers in roundId
    final roundId = games.first.roundId;
    final match = RegExp(
      r'round[\s-]*(\d+)',
      caseSensitive: false,
    ).firstMatch(roundId);
    if (match != null) {
      return 'Round ${match.group(1)}';
    }

    return 'Round 1';
  }

  static bool _isMatchComplete(List<GamesTourModel> games) {
    // A match is complete if all games are finished
    return games.every((g) => g.effectiveGameStatus.isFinished);
  }
}

class _ParticipantIdentityRegistry {
  _ParticipantIdentityRegistry(
    Iterable<GamesTourModel> games, {
    PlayerCard? anchor,
  }) {
    final fideIdsByName = <String, Set<int>>{};
    for (final game in games) {
      for (final player in [game.whitePlayer, game.blackPlayer]) {
        final name = _cleanName(player.name).name;
        final fideId = player.fideId;
        if (name.isEmpty || fideId == null || fideId <= 0) continue;
        fideIdsByName.putIfAbsent(name, () => <int>{}).add(fideId);
      }
    }
    final anchorFideId = anchor?.fideId;
    if (anchor != null && anchorFideId != null && anchorFideId > 0) {
      final name = _cleanName(anchor.name).name;
      fideIdsByName.putIfAbsent(name, () => <int>{}).add(anchorFideId);
    }
    for (final entry in fideIdsByName.entries) {
      if (entry.value.length == 1) {
        _fideIdByName[entry.key] = entry.value.single;
      }
    }
  }

  final Map<String, int> _fideIdByName = <String, int>{};

  String? idFor(PlayerCard player) {
    final (:name, :placeholder) = _cleanName(player.name);
    if (placeholder) return null;
    final fideId =
        (player.fideId != null && player.fideId! > 0)
            ? player.fideId
            : _fideIdByName[name];
    return fideId == null ? 'name:$name' : 'fide:$fideId';
  }
}

final RegExp _nonNameCharacters = RegExp(r'[^a-z0-9?]+');
final RegExp _leadingTitles = RegExp(
  r'^(?:(?:GM|IM|FM|CM|WGM|WIM|WFM|WCM|NM|WNM)\.?\s+)+',
  caseSensitive: false,
);
final RegExp _whitespace = RegExp(r'\s+');

/// Cleaned names by the name as the feed spells it: grouping runs over every
/// game of a round on each rebuild, always for the same few hundred players.
final Map<String, ({String name, bool placeholder})> _cleanNames = {};

({String name, bool placeholder}) _cleanName(String raw) {
  final known = _cleanNames[raw];
  if (known != null) return known;
  final name =
      raw
          .trim()
          .replaceFirst(_leadingTitles, '')
          .toLowerCase()
          .replaceAll('’', "'")
          .replaceAll(_whitespace, ' ')
          .trim();
  if (_cleanNames.length >= 8192) _cleanNames.clear();
  return _cleanNames[raw] = (name: name, placeholder: _isPlaceholder(name));
}

bool _isPlaceholder(String name) {
  final normalized =
      name.toLowerCase().replaceAll(_nonNameCharacters, ' ').trim();
  return normalized.isEmpty ||
      normalized == '?' ||
      normalized == 'tbd' ||
      normalized == 'tba' ||
      normalized == 'unknown' ||
      normalized == 'unknown player' ||
      normalized == 'to be determined' ||
      normalized.startsWith('winner of ') ||
      normalized.startsWith('loser of ');
}

/// Information parsed from a round slug for sorting
class _RoundSlugInfo {
  final int typePriority;
  final int mainNumber;
  final int subNumber;

  _RoundSlugInfo({
    required this.typePriority,
    required this.mainNumber,
    required this.subNumber,
  });
}

/// Semantic treatment for a player's current aggregate match result.
enum MatchPlayerResultTone { neutral, leading, trailing }

/// When the first of [games] started. A game with a time of its own says more
/// than the start of its round.
DateTime? firstGameStart(Iterable<GamesTourModel> games) =>
    _earliest(games.map(_gameStart)) ??
    _earliest(games.map((game) => game.roundStartsAt));

DateTime? _earliest(Iterable<DateTime?> times) => times.nonNulls.fold(
  null,
  (first, time) => first == null || time.isBefore(first) ? time : first,
);

/// A game's own time in the feed is when its board was put online, which can
/// be the evening before. The round's start is the truth then, unless the
/// game was played before that.
DateTime? _gameStart(GamesTourModel game) {
  final online = _pairingStartsAt(game);
  final round = game.roundStartsAt?.toUtc();
  if (online == null || round == null) return online;
  if (round.difference(online) <= const Duration(hours: 1)) return online;
  final last = game.knownLastMoveTime;
  return last != null && last.isBefore(round)
      ? startNearLastMove(online, last)
      : round;
}

DateTime? _pairingStartsAt(GamesTourModel game) {
  final date = game.dateStart;
  final rawTime = game.timeStart?.trim();
  if (date == null || rawTime == null || rawTime.isEmpty) return null;

  final datePart =
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  final parsed = DateTime.tryParse('${datePart}T$rawTime');
  if (parsed == null) return null;
  final hasExplicitZone =
      rawTime.endsWith('Z') ||
      RegExp(r'[+-]\d{2}(?::?\d{2})?$').hasMatch(rawTime);
  if (hasExplicitZone) return parsed.toUtc();
  return DateTime.utc(
    date.year,
    date.month,
    date.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}

/// Model representing a match header with player information and score
class MatchHeaderModel {
  final String matchKey;
  final PlayerCard player1Card;
  final PlayerCard player2Card;
  final double player1Score;
  final double player2Score;
  final List<GamesTourModel> games;
  final String roundName;
  final bool isComplete;

  const MatchHeaderModel({
    required this.matchKey,
    required this.player1Card,
    required this.player2Card,
    required this.player1Score,
    required this.player2Score,
    required this.games,
    required this.roundName,
    required this.isComplete,
  });

  String get player1 => player1Card.name;

  String get player2 => player2Card.name;

  DateTime? get startsAt => firstGameStart(games);

  bool get hasReportedScore =>
      games.any((game) => game.effectiveGameStatus.isFinished);

  String get player1ScoreLabel => _formatScore(player1Score);

  String get player2ScoreLabel => _formatScore(player2Score);

  MatchPlayerResultTone get player1ResultTone =>
      _resultTone(score: player1Score, opponentScore: player2Score);

  MatchPlayerResultTone get player2ResultTone =>
      _resultTone(score: player2Score, opponentScore: player1Score);

  MatchPlayerResultTone _resultTone({
    required double score,
    required double opponentScore,
  }) {
    if (!hasReportedScore || score == opponentScore) {
      return MatchPlayerResultTone.neutral;
    }
    return score > opponentScore
        ? MatchPlayerResultTone.leading
        : MatchPlayerResultTone.trailing;
  }

  static String _formatScore(double score) =>
      score == score.truncateToDouble()
          ? score.toInt().toString()
          : score.toStringAsFixed(1);

  String get matchTitle => '$player1 vs $player2';

  String get scoreDisplay => '$player1ScoreLabel - $player2ScoreLabel';

  String get fullTitle => '$roundName: $matchTitle';
}
