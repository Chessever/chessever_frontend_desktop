import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class PrepTestSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => BoardSettingsNew(
    showEvaluationBar: false,
    gamesListViewModeIndex: GamesListViewMode.chessBoardGrid.index,
  );
  @override
  Future<void> setGamesListViewModeIndex(int index) async {
    state = AsyncValue.data(
      state.requireValue.copyWith(gamesListViewModeIndex: index),
    );
  }
}

class PrepTestEngine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false);
}

LocalChessSource samplePrepGames(String path, {bool tournaments = false}) {
  final lichess = path.contains('lichess');
  final online = lichess || path.contains('chess.pgn');
  final count = online ? (lichess ? 96 : 48) : 130;
  const opponents = [
    (
      'Fabiano Caruana',
      'USA',
      '2798',
      'B90',
      '1-0',
      '1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6 6. Be3 e5 7. Nb3 Be6',
    ),
    (
      'Hikaru Nakamura',
      'USA',
      '2780',
      'C65',
      '1/2-1/2',
      '1. e4 e5 2. Nf3 Nc6 3. Bb5 Nf6 4. O-O Nxe4 5. d4 Nd6 6. Bxc6 dxc6',
    ),
    (
      'Gukesh D',
      'IND',
      '2764',
      'D35',
      '1-0',
      '1. d4 d5 2. c4 e6 3. Nc3 Nf6 4. cxd5 exd5 5. Bg5 Be7',
    ),
    (
      'Anish Giri',
      'NED',
      '2750',
      'A15',
      '0-1',
      '1. c4 Nf6 2. g3 e5 3. Bg2 c6 4. Nf3 e4 5. Nd4 d5',
    ),
  ];
  LocalChessGame game(int i) {
    final (name, fed, elo, _, _, _) = opponents[i % opponents.length];
    final (_, _, _, eco, result, moves) =
        opponents[(i + i ~/ 4) % opponents.length];
    final event =
        online && !tournaments
            ? 'Rated blitz game'
            : i < 2
            ? 'Norway Chess'
            : i < 4
            ? 'Grand Chess Tour'
            : i < 10
            ? 'Masters Open'
            : 'Invitational ${1 + (i - 10) ~/ 10}';
    final date = DateTime(2026, 12, 8)
        .subtract(Duration(days: i))
        .toIso8601String()
        .substring(0, 10)
        .replaceAll('-', '.');
    final md = {
      'Event': event,
      'Date': date,
      'White': i.isEven ? 'Magnus Carlsen' : name,
      'Black': i.isOdd ? 'Magnus Carlsen' : name,
      'WhiteFed': i.isEven ? 'NOR' : fed,
      'BlackFed': i.isOdd ? 'NOR' : fed,
      'WhiteTitle': 'GM',
      'BlackTitle': 'GM',
      'WhiteElo': i.isEven ? '2778' : elo,
      'BlackElo': i.isOdd ? '2778' : elo,
      'ECO': eco,
      'Result': result,
      'TimeControl': online ? '180+2' : '5400+30',
    };
    final pgn = [
      for (final h in md.entries) '[${h.key} "${h.value}"]',
      '',
      '$moves $result',
    ].join('\n');
    return LocalChessGame(
      id: 'game-$i',
      game: ChessGame(
        gameId: 'game-$i',
        startingFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        metadata: md,
        mainline: const [],
      ),
      rawPgn: pgn,
      sourcePath: path,
      sourceRelativePath: path,
      fileName: 'sample.pgn',
      indexInFile: i,
      fileGameCount: count,
      hasMoves: true,
    );
  }

  return LocalChessSource(
    id: 'sample',
    label: 'Games',
    paths: [path],
    rootPath: 'sample',
    scannedAt: DateTime(2026),
    root: LocalChessFolderNode.fromChildren(
      name: 'games',
      path: 'sample',
      relativePath: '',
      children: [
        LocalChessFileNode(
          name: 'Games',
          path: path,
          relativePath: path,
          extension: '.pgn',
          status: LocalChessFileStatus.parsed,
          games: List.generate(count, game),
          gameCount: count,
          sizeBytes: 1,
          modifiedAt: DateTime(2026),
          pgnOffsetIndex: LocalChessPgnOffsetIndex(
            path: path,
            fileSizeBytes: 1,
            modifiedAt: DateTime(2026),
            totalGames: count,
            checkpointStride: 256,
            checkpointOffsets: [0],
          ),
        ),
      ],
    ),
  );
}
