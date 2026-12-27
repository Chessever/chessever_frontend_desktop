import 'dart:math';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('library preview hides unknown player and metadata placeholders', () {
    final players = debugLibraryPreviewPlayerNames(
      white: '?',
      black: '?',
      fallbackTitle: '? vs ?',
    );

    expect(players.white, '');
    expect(players.black, '');
    final genericPlayers = debugLibraryPreviewPlayerNames(
      white: '',
      black: '',
      fallbackTitle: 'White vs Black',
    );
    expect(genericPlayers.white, '');
    expect(genericPlayers.black, '');
    expect(
      debugLibraryPreviewMetadataLine(
        event: '?',
        date: '????.??.??',
        fallbackTitle: '? vs ?',
      ),
      '',
    );
    expect(
      debugLibraryPreviewMetadataLine(
        event: '',
        date: '',
        fallbackTitle: 'White vs Black',
      ),
      '',
    );
  });

  test('library preview preserves meaningful player and event metadata', () {
    final players = debugLibraryPreviewPlayerNames(
      white: 'Carlsen',
      black: 'Nepo',
      fallbackTitle: 'Carlsen vs Nepo',
    );

    expect(players.white, 'Carlsen');
    expect(players.black, 'Nepo');
    expect(
      debugLibraryPreviewMetadataLine(
        event: 'World Championship',
        date: '2021.12.10',
        fallbackTitle: 'Carlsen vs Nepo',
      ),
      'World Championship  ·  10.12.2021',
    );
  });

  test('formats PGN game dates separately from saved timestamps', () {
    expect(debugLibraryDisplayGameDate('2021.??.??'), '2021');
    expect(debugLibraryDisplayGameDate('2024.06.??'), '06.2024');
    expect(debugLibraryDisplayGameDate('2024.06.15'), '15.06.2024');
    expect(debugLibraryDisplayGameDate('?'), '');
    expect(debugLibraryDisplayGameDate('????.??.??'), '');
  });

  test('sorts library table by explicit reference-style columns', () {
    final rows = <SavedAnalysis>[
      _analysis(
        id: 'low-white',
        white: 'Carlsen',
        black: 'Alpha',
        whiteElo: '2500',
        blackElo: '2100',
        result: '1-0',
        event: 'Zurich',
        eco: 'C50',
        date: '2021.??.??',
        createdAt: DateTime(2026, 1, 2),
        updatedAt: DateTime(2026, 1, 3),
      ),
      _analysis(
        id: 'high-white',
        white: 'Anand',
        black: 'Beta',
        whiteElo: 2700,
        blackElo: 2300,
        result: '0-1',
        event: 'London',
        eco: 'B12',
        date: '2024.06.15',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 4),
      ),
    ];

    debugSortLibraryAnalysesForTest(rows, key: 'eloW', ascending: false);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'white', ascending: true);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'eloB', ascending: true);
    expect(rows.map((row) => row.id), ['low-white', 'high-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'result', ascending: true);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'black', ascending: false);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'eco', ascending: true);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'date', ascending: false);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'event', ascending: true);
    expect(rows.map((row) => row.id), ['high-white', 'low-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'saved', ascending: true);
    expect(rows.map((row) => row.id), ['low-white', 'high-white']);

    debugSortLibraryAnalysesForTest(rows, key: 'number', ascending: true);
    // `#` counts the database's own order: the latest save first.
    expect(rows.map((row) => row.id), ['low-white', 'high-white']);
  });

  test('a file keeps its order when a game is opened or a column ties', () {
    final start = DateTime.utc(2026, 1, 2);
    final names = [for (var i = 1; i <= 300; i++) 'game $i'];
    final rows = [
      for (var i = 0; i < 300; i++)
        _analysis(
          id: names[i],
          white: 'Player ${i % 2}',
          black: 'Opponent',
          whiteElo: '2500',
          blackElo: '2500',
          result: '1-0',
          event: 'One event',
          eco: 'C50',
          date: '2026.01.01',
          createdAt: start.subtract(Duration(microseconds: i)),
          // Opening a game on the phone changes its row.
          updatedAt: i == 41 ? DateTime.utc(2026, 2) : start,
        ),
    ]..shuffle(Random(7));

    debugSortLibraryAnalysesForTest(rows, key: 'number', ascending: true);
    expect(rows.map((row) => row.id), names);

    rows.shuffle(Random(8));
    debugSortLibraryAnalysesForTest(rows, key: 'event', ascending: false);
    expect(rows.map((row) => row.id), names);

    debugSortLibraryAnalysesForTest(rows, key: 'number', ascending: false);
    expect(rows.map((row) => row.id), names.reversed);
  });
}

SavedAnalysis _analysis({
  required String id,
  required String white,
  required String black,
  required Object whiteElo,
  required Object blackElo,
  required String result,
  required String event,
  required String eco,
  required String date,
  required DateTime createdAt,
  required DateTime updatedAt,
}) {
  return SavedAnalysis(
    id: id,
    userId: 'user',
    title: '$white vs $black',
    chessGame: ChessGame(
      gameId: id,
      startingFen: Chess.initial.fen,
      metadata: <String, dynamic>{
        'White': white,
        'Black': black,
        'WhiteElo': whiteElo,
        'BlackElo': blackElo,
        'Result': result,
        'Event': event,
        'ECO': eco,
        'Date': date,
      },
      mainline: const [],
    ),
    analysisState: const {},
    variationComments: const {},
    lastViewedPosition: -1,
    tags: const [],
    isFavorite: false,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}
