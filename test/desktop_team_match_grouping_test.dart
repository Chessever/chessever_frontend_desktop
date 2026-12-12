import 'package:chessever/desktop/widgets/desktop_team_match_grouping.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _player(String name, String? team, {String country = 'USA'}) {
  return PlayerCard(
    name: name,
    federation: country,
    title: 'GM',
    rating: 2700,
    countryCode: country,
    team: team,
  );
}

GamesTourModel _game({
  required String id,
  required String? whiteTeam,
  required String? blackTeam,
  required GameStatus status,
  int board = 1,
  String whiteCountry = 'USA',
  String blackCountry = 'USA',
}) {
  return GamesTourModel(
    gameId: id,
    whitePlayer: _player('White $id', whiteTeam, country: whiteCountry),
    blackPlayer: _player('Black $id', blackTeam, country: blackCountry),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    boardNr: board,
  );
}

void main() {
  test('groups reversed-color boards into the same team match', () {
    final groups = buildDesktopTeamMatchGroups([
      _game(
        id: 'board-1',
        whiteTeam: 'Team A',
        blackTeam: 'Team B',
        status: GameStatus.whiteWins,
        board: 1,
      ),
      _game(
        id: 'board-2',
        whiteTeam: 'Team B',
        blackTeam: 'Team A',
        status: GameStatus.whiteWins,
        board: 2,
      ),
      _game(
        id: 'board-3',
        whiteTeam: 'Team A',
        blackTeam: 'Team B',
        status: GameStatus.draw,
        board: 3,
      ),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.leftTeam, 'Team A');
    expect(groups.single.rightTeam, 'Team B');
    expect(groups.single.games.map((game) => game.game.gameId), [
      'board-1',
      'board-2',
      'board-3',
    ]);
    expect(groups.single.score.left, 1.5);
    expect(groups.single.score.right, 1.5);
  });

  test('does not split team names that contain vs', () {
    final groups = buildDesktopTeamMatchGroups([
      _game(
        id: 'board-1',
        whiteTeam: 'Team vs Shadows',
        blackTeam: 'Rivals Club',
        status: GameStatus.blackWins,
      ),
      _game(
        id: 'board-2',
        whiteTeam: 'Rivals Club',
        blackTeam: 'Team vs Shadows',
        status: GameStatus.blackWins,
      ),
      _game(
        id: 'other',
        whiteTeam: 'Knights',
        blackTeam: 'Bishops',
        status: GameStatus.ongoing,
      ),
    ]);

    expect(groups, hasLength(2));
    expect(groups.first.leftTeam, 'Team vs Shadows');
    expect(groups.first.rightTeam, 'Rivals Club');
    expect(groups.first.games.map((game) => game.game.gameId), [
      'board-1',
      'board-2',
    ]);
    expect(groups.first.score.left, 1.0);
    expect(groups.first.score.right, 1.0);
    expect(groups.last.leftTeam, 'Knights');
    expect(groups.last.rightTeam, 'Bishops');
  });

  test('resolves team flags from player country codes', () {
    final groups = buildDesktopTeamMatchGroups([
      _game(
        id: 'board-1',
        whiteTeam: 'Jamaica',
        blackTeam: 'Uzbekistan',
        whiteCountry: 'JM',
        blackCountry: 'UZ',
        status: GameStatus.ongoing,
      ),
      _game(
        id: 'board-2',
        whiteTeam: 'Uzbekistan',
        blackTeam: 'Jamaica',
        whiteCountry: 'UZ',
        blackCountry: 'JM',
        status: GameStatus.ongoing,
        board: 2,
      ),
    ]);

    expect(groups, hasLength(1));
    expect(
      desktopTeamMatchFlagCode(
        teamName: groups.single.leftTeam,
        players: groups.single.leftPlayers,
      ),
      'JM',
    );
    expect(
      desktopTeamMatchFlagCode(
        teamName: groups.single.rightTeam,
        players: groups.single.rightPlayers,
      ),
      'UZ',
    );
  });

  test('falls back to the team name when players have no country', () {
    expect(
      desktopTeamMatchFlagCode(
        teamName: 'United States of America',
        players: [
          PlayerCard(
            name: 'Player',
            federation: '',
            title: '',
            rating: 0,
            countryCode: '',
            team: 'United States of America',
          ),
        ],
      ),
      'United States of America',
    );
  });

  test('centers a short team-match board row in the Games grid', () {
    expect(
      desktopCenteredSparseRowPadding(
        availableWidth: 1000,
        itemCount: 4,
        columns: 5,
        spacing: 10,
      ),
      101,
    );
    expect(desktopCenteredSparseRowColumns(itemCount: 4, columns: 5), 4);
    expect(
      desktopCenteredSparseRowPadding(
        availableWidth: 1000,
        itemCount: 5,
        columns: 5,
        spacing: 10,
      ),
      0,
    );
  });

  group('desktopRoundHasTeamPairings', () {
    test('accepts a round where every board names two teams', () {
      expect(
        desktopRoundHasTeamPairings([
          _game(
            id: 'b1',
            whiteTeam: 'Team A',
            blackTeam: 'Team B',
            status: GameStatus.ongoing,
          ),
          _game(
            id: 'b2',
            whiteTeam: 'Team B',
            blackTeam: 'Team A',
            status: GameStatus.ongoing,
            board: 2,
          ),
        ]),
        isTrue,
      );
    });

    // German 2nd Bundesliga North (tour CHQY9tmm), Round 4: a
    // "12-team round-robin" whose games carry no team labels. Grouping by the
    // old federation fallback produced matches like "GRE vs ESP".
    test('rejects a team event whose boards carry no team labels', () {
      final round = [
        _game(
          id: 'vlachos-yuffa',
          whiteTeam: null,
          blackTeam: null,
          whiteCountry: 'GRE',
          blackCountry: 'ESP',
          status: GameStatus.ongoing,
        ),
        _game(
          id: 'malek-friedmann',
          whiteTeam: '',
          blackTeam: '',
          whiteCountry: 'POL',
          blackCountry: 'GER',
          status: GameStatus.ongoing,
          board: 2,
        ),
      ];
      expect(desktopRoundHasTeamPairings(round), isFalse);
    });

    test('rejects a round where any board lacks a team', () {
      expect(
        desktopRoundHasTeamPairings([
          _game(
            id: 'b1',
            whiteTeam: 'Team A',
            blackTeam: 'Team B',
            status: GameStatus.ongoing,
          ),
          _game(
            id: 'b2',
            whiteTeam: 'Team A',
            blackTeam: null,
            status: GameStatus.ongoing,
            board: 2,
          ),
        ]),
        isFalse,
      );
    });

    test('rejects teammate boards and an empty round', () {
      expect(
        desktopRoundHasTeamPairings([
          _game(
            id: 'b1',
            whiteTeam: 'Group A',
            blackTeam: 'group a',
            status: GameStatus.ongoing,
          ),
        ]),
        isFalse,
      );
      expect(desktopRoundHasTeamPairings(const []), isFalse);
    });
  });
}
