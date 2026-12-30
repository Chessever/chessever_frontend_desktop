import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:chessever/utils/fide_time_control_pool.dart';

/// The FIDE rating lists a game can belong to, and what the app calls them.
///
/// The rule in this file is the phone's
/// (`chessever-frontend` `lib/screens/standings/utils/fide_rating_change.dart`,
/// and its `docs/agents/clocks-and-ratings.md`: the section decides the list,
/// never the event label alone). [ratingPoolForGame] and [isUnplayedGame] are
/// ported line for line: change one repo, change the other.
const scorecardRatingPools = {
  'standard': 'Classical',
  'rapid': 'Rapid',
  'blitz': 'Blitz',
};

// "Time forfeit" is PGN's word for a loss on the clock: a played game.
final _unplayedTermination = RegExp(
  r'\[Termination\s+"(?![^"]*\btime\s+forfeit\b)'
  r'[^"]*\b(?:forfeit|unplayed|walkover|abandoned)\b[^"]*"\]',
  caseSensitive: false,
);
final _resultStillOpen = RegExp(r'\[Result\s+"\*"\]');
// chess.com's whole record of a game nobody moved in.
final _noShowTermination = RegExp(
  r'\[Termination\s+"(?:timeout|resigned|aborted)"\]',
  caseSensitive: false,
);
final _pgnHeaderLine = RegExp(r'^\s*\[[^\n]*\]\s*$', multiLine: true);
final _pgnComment = RegExp(r'\{[^}]*\}');
final _sanMove = RegExp(
  r'(?:^|[\s.])(?:[KQRBN][a-h]?[1-8]?x?)?[a-h](?:x[a-h])?[1-8](?:=[QRBN])?'
  r'[+#!?]*(?=\s|$)',
);

/// Whether a PGN holds a second move: Black's reply to the first.
bool _pgnHasReply(String pgn) {
  final moves = pgn
      .replaceAll(_pgnHeaderLine, ' ')
      .replaceAll(_pgnComment, ' ');
  final first = _sanMove.firstMatch(moves);
  return first != null && _sanMove.hasMatch(moves.substring(first.end));
}

final _playedMove = RegExp(r'(?:^|\s)1\s*\.{1,3}\s*(?:[a-hKQRBN]|[O0]-[O0])');

/// A finished game one side never played: a forfeit, a walkover, or a game
/// that ended after White's first move with Black still to reply.
///
/// FIDE rates a game only when both players have made a move (Rating
/// Regulations B.02, 5.1), and Lichess publishes no rating change for one
/// that has fewer than two. The tournament still counts its point.
///
/// The one-move case is read from the position: Black to move on move 1.
/// A result with no move at all is unplayed only when its PGN says so; a
/// board that was simply not relayed looks the same otherwise.
///
/// Give it a row that carries its PGN and its final position. The score
/// card's rows do (`getEventGamesByPlayer`). A tournament list row has no
/// PGN and keeps the position it was loaded with when only its result is
/// patched in: ask [isUnplayedListGame] about a row that may be one.
bool isUnplayedGame(GamesTourModel game) {
  if (game.isDoubleForfeit) return true;
  if (!game.gameStatus.isFinished) return false;
  final fen = game.fen?.trim().split(RegExp(r'\s+'));
  final fullMove = fen != null && fen.length >= 6 ? int.tryParse(fen[5]) : null;
  // Both sides have moved: rated, whatever word the termination carries.
  if (fullMove != null && fullMove >= 2) return false;
  final pgn = game.pgn ?? '';
  if (pgn.isNotEmpty && _pgnHasReply(pgn)) return false;
  if (_unplayedTermination.hasMatch(pgn)) return true;
  // A row loaded while the game was live keeps that position and PGN when
  // only its result is patched in. Its position is not the final one.
  if (_resultStillOpen.hasMatch(pgn) || pgn.trimRight().endsWith('*')) {
    return false;
  }
  if (!game.hasStarted) {
    return !_playedMove.hasMatch(pgn) && _noShowTermination.hasMatch(pgn);
  }
  return fullMove == 1 && fen![1] == 'b';
}

/// Whether [isUnplayedGame] cannot answer for this row as it stands: a
/// finished game with no PGN whose position is the start, or White's first
/// move. Its PGN tells a forfeit from a board that was not relayed, and its
/// stored position may be the one it had when it was loaded.
///
/// The phone loads the PGN of exactly these rows with its tournament list
/// (`tourIndexNeedsPgn`). The desktop list loads no PGN at all, so the
/// standings fetch these few rows themselves.
bool unplayedCheckNeedsFreshRow(GamesTourModel game) {
  if (game.isDoubleForfeit || !game.gameStatus.isFinished) return false;
  if (game.source != GameSource.supabase) return false;
  if (game.hasStarted) {
    final fen = game.fen?.trim().split(RegExp(r'\s+'));
    final blackToReply =
        fen != null && fen.length >= 6 && fen[1] == 'b' && fen[5] == '1';
    if (!blackToReply) return false;
  }
  // Asked last: every row of a card is asked on every build, and almost
  // none gets this far.
  return (game.pgn ?? '').trim().isEmpty;
}

/// [isUnplayedGame] for a row that may be a tournament list row.
///
/// [fresh] is the same game read again with its PGN
/// (`GameRepository.getGamesForUnplayedCheck`). A row that cannot say and
/// has no fresh copy is taken as played, as every result was before: a game
/// is left out of a rating change on evidence, never on a stale position.
bool isUnplayedListGame(GamesTourModel game, {GamesTourModel? fresh}) {
  if (!unplayedCheckNeedsFreshRow(game)) return isUnplayedGame(game);
  return fresh != null && isUnplayedGame(fresh);
}

enum TournamentGameRecord { played, resultOnly, unplayed }

/// List views look up one side per board. The record check also verifies
/// the opponent, colour and outcome before accepting a result without moves.
OfficialRoundResult? officialPairingForGame(
  GamesTourModel game,
  Map<String, OfficialRoundResults> byRound,
) {
  final round = byRound[game.roundId];
  if (round == null || round.tourId != game.tourId || game.hasStarted) {
    return null;
  }
  return findOfficialRoundResult(
    [round],
    playerName: game.whitePlayer.name,
    playerFideId: game.whitePlayer.fideId,
    roundId: game.roundId,
  );
}

final _bareUnplayed = RegExp(
  r'\[Termination\s+"Unplayed"\]',
  caseSensitive: false,
);

/// Lichess also writes "Unplayed" for boards outside broadcast coverage.
/// Only a matching ordinary pairing can disambiguate that tag. Never infer
/// that a recorded first move, an explicit walkover or a bye was rated.
TournamentGameRecord tournamentGameRecord(
  GamesTourModel game, {
  GamesTourModel? fresh,
  OfficialRoundResult? official,
}) {
  final row = unplayedCheckNeedsFreshRow(game) ? fresh ?? game : game;
  if (official != null &&
      !row.hasStarted &&
      row.gameStatus.isFinished &&
      !row.isDoubleForfeit &&
      row.gameStatus == game.gameStatus &&
      row.source == GameSource.supabase &&
      official.tourId == row.tourId &&
      official.roundId == row.roundId &&
      (official.color == 'white' || official.color == 'black')) {
    final white = official.color == 'white';
    final player = white ? row.whitePlayer : row.blackPlayer;
    final opponent = white ? row.blackPlayer : row.whitePlayer;
    final points = switch (row.gameStatus) {
      GameStatus.whiteWins => white ? 1 : 0,
      GameStatus.blackWins => white ? 0 : 1,
      GameStatus.draw => .5,
      _ => null,
    };
    if (official.points == points &&
        officialResultMatchesPlayer(
          official,
          playerName: player.name,
          playerFideId: player.fideId,
        ) &&
        officialResultMatchesPlayer(
          official,
          opponent: true,
          playerName: opponent.name,
          playerFideId: opponent.fideId,
        )) {
      if (official.nonPlayed) return TournamentGameRecord.unplayed;
      if (_onlyResultRecorded(row)) return TournamentGameRecord.resultOnly;
    }
  }
  return isUnplayedListGame(game, fresh: fresh)
      ? TournamentGameRecord.unplayed
      : TournamentGameRecord.played;
}

bool _onlyResultRecorded(GamesTourModel game) {
  final fen = game.fen?.trim() ?? '';
  if (fen.isNotEmpty &&
      !fen.startsWith('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w ')) {
    return false;
  }
  final pgn = game.pgn ?? '';
  if (_unplayedTermination.hasMatch(pgn.replaceAll(_bareUnplayed, '')) ||
      _noShowTermination.hasMatch(pgn) ||
      _resultStillOpen.hasMatch(pgn)) {
    return false;
  }
  final text =
      pgn.replaceAll(_pgnHeaderLine, '').replaceAll(_pgnComment, '').trim();
  return text.isEmpty || GameStatus.fromString(text) == game.gameStatus;
}

final _namedRatingFormat = RegExp(
  r'\b(blitz|rapid|fast[\s_-]+classic(?:al)?|classical)\b',
  caseSensitive: false,
);

String? _namedPool(String? label) {
  final pools = {
    for (final match in _namedRatingFormat.allMatches(label ?? ''))
      switch (match.group(1)!.toLowerCase()) {
        'blitz' => 'blitz',
        'rapid' => 'rapid',
        _ => 'standard',
      },
  };
  return pools.length == 1 ? pools.single : null;
}

/// Keep separate FIDE rating lists separate, even inside a single event.
///
/// The most specific statement wins: the round's name, then the game's own
/// `[TimeControl]` tag, then the stage's name, then the game's section (its
/// clock, its FIDE label), and only last the event's one label for all of its
/// sections. That label is wrong for classical sections the data hub reads
/// as rapid, which gave a 2523 player the K of a 2201 rapid rating.
String ratingPoolForGame(
  GamesTourModel game, {
  String? roundName,
  String? stageName,
}) {
  // Mixed-format broadcasts can give every board the enclosing event's
  // default pool. The explicit round format also distinguishes Fast Classic
  // from a rapid game with a similarly short first time-control period.
  final namedPool =
      _namedPool(roundName) ?? _namedPool(game.roundSlug?.replaceAll('_', '-'));
  if (namedPool != null) return namedPool;
  // A knockout tour can contain classical games and rapid/blitz tiebreaks.
  // Complex tags, and tags that read two ways, are left to the section.
  final taggedPool = fidePoolFromPgnTimeControlTag(game.pgn);
  if (taggedPool != null) return taggedPool;
  // Only a broadcast row describes its section. An imported PGN keeps its
  // own TimeControl header as the clock text, in seconds ("60+0" is bullet).
  final ofSection = game.source == GameSource.supabase;
  final pool =
      _namedPool(stageName) ??
      resolveTourFidePool(
        declared: ofSection ? game.fideTimeControl : null,
        clockText: ofSection ? game.timeControlText : null,
        eventLabel: game.timeControl,
        sectionName: ofSection ? game.sectionName : null,
      );
  // Ten minutes flat is rapid or blitz as its section has it, and a
  // tiebreak of that length inside a classical section is blitz.
  return pool == 'standard' && isTenMinuteFlatPgnTimeControlTag(game.pgn)
      ? 'blitz'
      : pool;
}

/// `standard`, `rapid` or `blitz` for whatever [ratingPoolForGame] answered.
///
/// The event label is free text on some rows ("bullet", a raw clock), and the
/// resolver hands it back as it found it. `chess_players` has three lists.
String normalizedRatingPool(String pool) =>
    normalizeFidePool(pool) ?? 'standard';
