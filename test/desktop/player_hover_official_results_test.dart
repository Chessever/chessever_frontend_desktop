import 'package:chessever/desktop/widgets/player_hover_preview.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/services/official_round_results.dart';
import 'package:flutter_test/flutter_test.dart';

const player = PlayerHoverPreviewIdentity(name: 'Player', fideId: 1);
OfficialRoundResult outcome({
  String id = 'r2',
  String tour = 'tour',
  String fide = '1',
}) => OfficialRoundResult(
  playerName: 'Player',
  playerFideId: fide,
  roundId: id,
  roundName: 'Round 2',
  roundNumber: 2,
  tourId: tour,
  color: 'black',
  points: 1,
  opponentName: 'Missing opponent',
);
OfficialRoundResults round(OfficialRoundResult r) => OfficialRoundResults(
  roundId: r.roundId,
  roundName: r.roundName,
  roundNumber: r.roundNumber,
  tourId: r.tourId,
  results: [r],
);
const game = TournamentGameSummary(
  id: 'real',
  name: '',
  whitePlayer: 'Player',
  whiteFideId: 1,
  blackPlayer: 'Real opponent',
  tourId: 'tour',
  roundId: 'r1',
  roundLabel: '1',
  hasPgn: true,
);
void main() {
  test(
    'merge requires identity, exact round and tour ownership; games and ambiguity win',
    () {
      List<OfficialRoundResult> merge(
        List<OfficialRoundResults> rounds, {
        List<TournamentGameSummary> games = const [game],
      }) => playerHoverMissingOfficialResults(
        player,
        games,
        rounds,
        tourIds: const ['tour'],
      );
      expect(merge([round(outcome())]).single.roundId, 'r2');
      expect(merge([round(outcome(id: 'r1'))]), isEmpty);
      expect(merge([round(outcome(fide: '999'))]), isEmpty);
      expect(merge([round(outcome(tour: 'foreign'))]), isEmpty);
      expect(merge([round(outcome()), round(outcome())]), isEmpty);
      expect(
        merge([
          OfficialRoundResults(
            roundId: 'wrong',
            roundName: '',
            roundNumber: 2,
            tourId: 'tour',
            results: [outcome()],
          ),
        ]),
        isEmpty,
      );
    },
  );
}
