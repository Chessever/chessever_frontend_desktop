import 'package:chessever/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever/screens/player_profile/utils/twic_event_identity.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/utils/chess_title_utils.dart';
import 'package:chessever/utils/gamebase_row_player_name.dart';

/// [key] of an archive row as text; null when it is missing, blank or `?`.
String? twicRowText(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim();
  return (value == null || value.isEmpty || value == '?') ? null : value;
}

/// The game card for one Gamebase archive row of Head to Head: a player's
/// game against the other side (`/api/player/{id}/games?opponentId=`), or a
/// federation archive game (`federationGames`).
///
/// The card carries no moves. Opening it reads the full PGN from Gamebase
/// by its id ([GameSource.gamebase]).
GamesTourModel versusArchivePreview(Map<String, dynamic> row) {
  final id = twicRowText(row, 'id') ?? 'unknown';
  final result = row['result']?.toString() ?? '*';
  final timeControl = twicRowText(row, 'timeControl');
  final date = DateTime.tryParse(row['date']?.toString() ?? '');
  final eco = twicRowText(row, 'eco');
  final opening = twicRowText(row, 'opening');
  final variation = twicRowText(row, 'variation');
  final site = twicRowText(row, 'site');
  final rawEvent = twicRowText(row, 'event') ?? 'Gamebase';
  // TWIC rows name the pairing in `event` ("Round 6: A - B") and the real
  // event in the site slug; an explicit canonical name wins over both.
  final event =
      twicRowText(row, 'canonicalEvent') ??
      preferredTwicEventTitle(event: rawEvent, site: site);

  PlayerCard side({required bool white}) {
    final prefix = white ? 'white' : 'black';
    final name =
        (row[prefix]?.toString() ??
                row['${prefix}Name']?.toString() ??
                (white ? 'White' : 'Black'))
            .trim();
    final playerId = twicRowText(row, '${prefix}PlayerId');
    return PlayerCard(
      name: name,
      federation: '',
      title: ChessTitleUtils.listRowTitle(row, isWhite: white),
      rating: (row['${prefix}Elo'] as num?)?.toInt() ?? 0,
      countryCode: twicRowText(row, '${prefix}Fed') ?? '',
      team: null,
      fideId: int.tryParse(row['${prefix}FideId']?.toString() ?? ''),
      gamebasePlayerId: playerId,
      canonicalName: gamebaseRowCanonicalPlayerName(row, isWhite: white),
    );
  }

  final white = side(white: true);
  final black = side(white: false);
  final fen =
      twicRowText(row, 'fen') ??
      twicRowText(row, 'finalFen') ??
      twicRowText(row, 'positionFen');

  return GamesTourModel(
    gameId: id,
    source: GameSource.gamebase,
    whitePlayer: white,
    blackPlayer: black,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.fromString(result),
    roundId: 'versus_archive',
    roundSlug: eco ?? timeControl ?? '',
    tourId: event,
    tourSlug: event,
    lastMove: twicRowText(row, 'lastMove'),
    fen: fen,
    pgn: buildHeaderOnlyPgn(
      whiteName: white.name,
      blackName: black.name,
      result: result,
      event: event,
      site: site,
      date: date,
      eco: eco,
      opening: opening,
      variation: variation,
      fen: fen,
    ),
    lastMoveTime: date,
    eco: eco,
    openingName: opening,
    timeControl: timeControl,
    isOnline: row['isOnline'] == true,
  );
}

/// [game] with the board and card position read from [fullPgn], when that
/// PGN has a final position; [game] as it is otherwise.
GamesTourModel hydrateVersusCardPosition(GamesTourModel game, String? fullPgn) {
  final pgn = fullPgn?.trim();
  final position = resolveFinalPositionFromPgn(pgn);
  if (pgn == null || pgn.isEmpty || position == null) return game;
  return game.copyWith(
    pgn: pgn,
    fen: position.fen,
    lastMove: position.lastMoveUci,
  );
}
