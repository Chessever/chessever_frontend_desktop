import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/play/play_elo.dart';
import 'package:chessever/desktop/services/play/play_game_analysis.dart';
import 'package:chessever/desktop/services/play/play_stats_summary.dart';

PlayGameRecord _game(
  int i, {
  required String result,
  required String color,
  String? opening,
  String? eco,
  int opp = 1400,
  String tc = 'blitz',
  DateTime? at,
}) {
  return PlayGameRecord(
    localGameKey: 'g$i',
    source: PlayGameSource.singlePlay,
    playedAt: at ?? DateTime(2026, 11, 1).add(Duration(hours: i)),
    result: result,
    endReason: 'checkmate',
    startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    finalFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    movesUci: List.filled(40, 'e2e4'),
    pgn: '',
    pgnHeaders: const {},
    metadata: const {},
    analysis: const {},
    badgeContributions: const [],
    eco: eco,
    openingName: opening,
    timeCategory: tc,
    humanColor: color,
    opponentElo: opp,
    whiteName: color == 'white' ? 'You' : 'Bot $i',
    blackName: color == 'white' ? 'Bot $i' : 'You',
  );
}

final _games = <PlayGameRecord>[
  _game(
    0,
    result: '1-0',
    color: 'white',
    opening: 'Italian Game: Giuoco Piano',
    eco: 'C50',
    opp: 1300,
  ),
  _game(
    1,
    result: '1-0',
    color: 'white',
    opening: 'Italian Game: Two Knights',
    eco: 'C55',
    opp: 1500,
  ),
  _game(
    2,
    result: '1/2-1/2',
    color: 'white',
    opening: 'Queen\'s Gambit Declined',
    eco: 'D30',
    opp: 1610,
  ),
  _game(
    3,
    result: '0-1',
    color: 'black',
    opening: 'Sicilian Defense: Najdorf',
    eco: 'B90',
    opp: 1450,
  ),
  _game(
    4,
    result: '1-0',
    color: 'black',
    opening: 'Sicilian Defense: Najdorf',
    eco: 'B90',
    opp: 1700,
  ),
  _game(
    5,
    result: '0-1',
    color: 'white',
    opening: null,
    eco: 'A00',
    opp: 1250,
    tc: 'rapid',
  ),
  _game(
    6,
    result: '1-0',
    color: 'white',
    opening: 'Italian Game',
    eco: 'C50',
    opp: 1420,
  ),
  _game(
    7,
    result: '1-0',
    color: 'white',
    opening: 'Italian Game',
    eco: 'C50',
    opp: 1430,
  ),
];

void main() {
  test('summary groups openings by family and colour', () {
    final s = PlayStatsSummary.from(_games, now: DateTime(2026, 11, 2));
    expect(s.overall.games, 8);
    expect(s.overall.wins, 5);
    expect(s.overall.draws, 1);
    expect(s.overall.losses, 2);
    expect(s.asWhite.games, 6);
    expect(s.whiteOpenings.first.name, 'Italian Game');
    expect(s.whiteOpenings.first.record.games, 4);
    expect(s.whiteOpenings.first.record.scorePct, 100);
    expect(s.blackOpenings.single.name, 'Sicilian Defense');
    expect(s.blackOpenings.single.record.scorePct, 50);
    expect(s.whiteOpenings.map((o) => o.name), contains('A00'));
  });

  test('summary tracks streaks, form, strength bands and clocks', () {
    final s = PlayStatsSummary.from(_games, now: DateTime(2026, 11, 2));
    expect(s.bestWinStreak, 2);
    expect(s.current!.kind, PlayStreakKind.win);
    expect(s.current!.length, 2);
    expect(s.form.length, 8);
    expect(s.form.last, PlayStreakKind.win);
    expect(s.bands.map((b) => b.from), [1200, 1400, 1600]);
    expect(s.strongestWin!.opponentElo, 1500);
    expect(s.byTimeControl[RatedTimeControl.rapid]!.games, 1);
    expect(s.performance, isNotNull);
    expect(s.activity.values.fold<int>(0, (a, b) => a + b), 8);
    expect(openingFamily(null, null), isNull);
    expect(openingFamily('  ', 'B01'), 'B01');
  });
}
