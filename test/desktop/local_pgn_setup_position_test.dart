import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_chess_pgn_fingerprint.dart';
import 'package:chessever/desktop/services/board_tab_pgn_resolver.dart';
import 'package:chessever/desktop/services/pgn_record_boundaries.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';

const _fen = '4k3/8/8/8/8/8/4P3/4K3 w - - 0 1';
String _position(String fen) =>
    '[Event "?"]\n[Date "2023.06.30"]\n'
    '[White "Position"]\n[Black "?"]\n[Result "*"]\n'
    '[SetUp "1"]\n[FEN "$fen"]\n[PlyCount "0"]\n\n*';

void main() {
  test(
    'Board resolver does not fetch remote notation for explicit setup',
    () async {
      final raw = _position(_fen);
      var remoteCalls = 0;
      final result = await resolveBoardTabPgn(
        gameId: 'local-position',
        initialPgn: raw,
        fetchSupabasePgn: (_) async {
          remoteCalls++;
          return '1. d4 *';
        },
        fetchGamebaseGameWithPgn: (_) async {
          remoteCalls++;
          return null;
        },
      );
      expect(result, raw);
      expect(remoteCalls, 0);
    },
  );
  test('date and quoted annotation headers are not notation move hints', () {
    final lines = <PgnByteLine>[];
    PgnByteLineScanner(lines.add).scanBytes(utf8.encode(_position(_fen)));
    expect(lines.where((line) => line.hasMoveHint), isEmpty);
  });

  test('setup-only raw chunk is retained, invalid FEN is not accepted', () {
    LocalChessGame? parse(String raw) => localChessGameFromRawPgnChunk(
      rawPgn: raw,
      sourcePath: 'positions.pgn',
      rootPath: '.',
      indexInFile: 3,
      fileGameCount: 42,
    );
    final row = parse(_position(_fen));
    expect(row, isNotNull);
    expect(row!.hasMoves, isFalse);
    expect(row.game.startingFen, _fen);
    expect(row.indexInFile, 3);
    expect(row.fileGameCount, 42);
    expect(parse(_position('broken')), isNull);
    expect(parse('[White "Empty"]\n\n*'), isNull);
  });

  test(
    'legacy move hint accepts only verified setup, not lost moves or changed FEN',
    () async {
      final directory = await Directory.systemTemp.createTemp('setup-guard-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/position.pgn');
      final raw = _position(_fen);
      await file.writeAsString(raw);
      LocalChessGame row({String? fingerprint}) => LocalChessGame(
        id: 'position',
        game: ChessGame.fromPgn('position', raw),
        rawPgn: '',
        sourcePath: file.path,
        sourceRelativePath: 'position.pgn',
        fileName: 'position.pgn',
        indexInFile: 0,
        fileGameCount: 1,
        hasMoves: true,
        sourceByteStart: 0,
        sourceByteEnd: utf8.encode(raw).length,
        pgnFingerprint: fingerprint ?? '',
      );
      expect(row().rawPgn, raw);
      // Valid different setup with the same sparse identity must not replace it.
      await file.writeAsString(_position(_fen.replaceFirst(' w ', ' b ')));
      expect(() => row().rawPgn, throwsStateError);
      expect(
        () => row(fingerprint: localChessPgnFingerprint(raw)).rawPgn,
        throwsStateError,
      );
      await file.writeAsString(_position('invalid'));
      expect(() => row().rawPgn, throwsStateError);
      await file.writeAsString('[White "Position"]\n\n*');
      expect(() => row().rawPgn, throwsStateError);
    },
  );

}

