import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/src/art/svg_path.dart';
import 'package:tessera_chess/src/render/shapes.dart';
import 'package:tessera_chess/tessera_chess.dart';

int sq(String name) => TesseraSquare.parse(name)!;

void main() {
  group('TesseraPosition', () {
    test('parses the initial position', () {
      final p = TesseraPosition.initial;
      expect(p[sq('a1')], TesseraPiece.rook);
      expect(p[sq('e1')], TesseraPiece.king);
      expect(p[sq('d8')], TesseraPiece.queen | TesseraPiece.blackBit);
      expect(p[sq('e4')], TesseraPiece.none);
      expect(p.pieceCount, 32);
      expect(p.kingSquare(TesseraSide.black), sq('e8'));
    });

    test('rejects malformed boards instead of throwing in a feed', () {
      expect(TesseraPosition.tryParse('8/8/8'), isNull);
      expect(TesseraPosition.tryParse('9/8/8/8/8/8/8/8'), isNull);
      expect(
        TesseraPosition.tryParse('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNX'),
        isNull,
      );
      expect(TesseraPosition.tryParse('7/8/8/8/8/8/8/8'), isNull);
      expect(TesseraPosition.tryParse(''), isNull);
    });

    test('interns positions by board field', () {
      final a = TesseraPosition.fromFen(TesseraPosition.initialFen);
      final b = TesseraPosition.fromFen(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR b - - 7 30',
      );
      expect(identical(a, b), isTrue);
    });

    test('play handles castling, en passant and promotion', () {
      final castled = TesseraPosition.fromFen(
        '4k3/8/8/8/8/8/8/R3K2R',
      ).play(sq('e1'), sq('g1'));
      expect(castled[sq('g1')], TesseraPiece.king);
      expect(castled[sq('f1')], TesseraPiece.rook);
      expect(castled[sq('h1')], TesseraPiece.none);

      final ep = TesseraPosition.fromFen(
        '4k3/8/8/3pP3/8/8/8/4K3',
      ).play(sq('e5'), sq('d6'));
      expect(ep[sq('d5')], TesseraPiece.none);
      expect(ep[sq('d6')], TesseraPiece.pawn);

      final promoted = TesseraPosition.fromFen(
        '4k3/P7/8/8/8/8/8/4K3',
      ).play(sq('a7'), sq('a8'));
      expect(promoted[sq('a8')], TesseraPiece.queen);
    });
  });

  group('diffPositions', () {
    test('a quiet move is one motion', () {
      final a = TesseraPosition.initial;
      final b = a.play(sq('e2'), sq('e4'));
      final d = diffPositions(a, b);
      expect(d.motions.single.from, sq('e2'));
      expect(d.motions.single.to, sq('e4'));
      expect(d.vanished, isEmpty);
      expect(d.isAnimatable, isTrue);
    });

    test('a capture vanishes the captured piece', () {
      final a = TesseraPosition.fromFen('4k3/8/8/3p4/4P3/8/8/4K3');
      final d = diffPositions(a, a.play(sq('e4'), sq('d5')));
      expect(d.isCapture, isTrue);
      expect(d.vanished.single.$1, sq('d5'));
      expect(d.motions.single.to, sq('d5'));
    });

    test('castling is two motions', () {
      final a = TesseraPosition.fromFen('4k3/8/8/8/8/8/8/R3K2R');
      final d = diffPositions(a, a.play(sq('e1'), sq('c1')));
      expect(d.isCastle, isTrue);
      expect(d.motions, hasLength(2));
    });

    test('en passant vanishes the pawn beside the destination', () {
      final a = TesseraPosition.fromFen('4k3/8/8/3pP3/8/8/8/4K3');
      final d = diffPositions(a, a.play(sq('e5'), sq('d6')));
      expect(d.vanished.single.$1, sq('d5'));
    });

    test('promotion morphs the pawn instead of conjuring a queen', () {
      final a = TesseraPosition.fromFen('1n2k3/P7/8/8/8/8/8/4K3');
      final d = diffPositions(
        a,
        a.play(sq('a7'), sq('b8'), promotion: TesseraPiece.knight),
      );
      final m = d.motions.single;
      expect(m.from, sq('a7'));
      expect(m.to, sq('b8'));
      expect(m.morphTo, TesseraPiece.knight);
      expect(d.appeared, isEmpty);
      expect(d.isPromotion, isTrue);
    });

    test('loading a different game is cut, not animated', () {
      final a = TesseraPosition.initial;
      final b = TesseraPosition.fromFen('8/8/8/8/8/8/8/4K2k');
      expect(diffPositions(a, b).isAnimatable, isFalse);
    });
  });

  group('TesseraMove', () {
    test('round-trips UCI', () {
      expect(TesseraMove.tryUci('e7e8q')!.uci, 'e7e8q');
      expect(TesseraMove.tryUci('e2e4')!.promotion, isNull);
      expect(TesseraMove.tryUci('e2e9'), isNull);
      expect(TesseraMove.tryUci('e7e8k'), isNull);
      expect(TesseraMove.tryUci(null), isNull);
    });
  });

  group('parseSvgPath', () {
    test('absolute and relative lines with implicit lineto', () {
      final a = parseSvgPath('M0 0 L10 0 10 10 Z').getBounds();
      expect(a.width, 10);
      expect(a.height, 10);
      final b = parseSvgPath('m5 5 h10 v10 h-10z').getBounds();
      expect(b.left, 5);
      expect(b.right, 15);
      expect(b.bottom, 15);
    });

    test('arcs draw a full circle', () {
      final b =
          parseSvgPath(
            'M36 35.5 A14 14 0 1 0 64 35.5 A14 14 0 1 0 36 35.5 Z',
          ).getBounds();
      expect(b.width, closeTo(28, 0.5));
      expect(b.height, closeTo(28, 0.5));
    });

    test('compact number syntax', () {
      final b = parseSvgPath('M0,0L1e1-5L.5.5z').getBounds();
      expect(b.right, 10);
      expect(b.top, -5);
    });

    test('rejects garbage', () {
      expect(() => parseSvgPath('10 10'), throwsFormatException);
      expect(() => parseSvgPath('M0 0 Z 5'), throwsFormatException);
    });
  });

  group('shapes', () {
    test('knight arrows bend, others do not', () {
      expect(arrowBends(TesseraArrow(sq('g1'), sq('f3'))), isTrue);
      expect(arrowBends(TesseraArrow(sq('e2'), sq('e4'))), isFalse);
    });

    test('arrow outlines stay inside the board', () {
      const size = 40.0;
      final path = arrowPath(const Offset(20, 300), const Offset(20, 60), size);
      final bounds = path.getBounds();
      expect(bounds.isEmpty, isFalse);
      expect(bounds.top, greaterThanOrEqualTo(60));
      expect(bounds.bottom, lessThanOrEqualTo(300));
    });
  });

  group('review regressions', () {
    test('play() castles a king dropped on its own rook', () {
      final p = TesseraPosition.fromFen(
        '4k3/8/8/8/8/8/8/R3K2R',
      ).play(sq('e1'), sq('h1'));
      expect(p.boardFen, '4k3/8/8/8/8/8/8/R4RK1');
      final q = TesseraPosition.fromFen(
        '4k3/8/8/8/8/8/8/R3K2R',
      ).play(sq('e1'), sq('a1'));
      expect(q.boardFen, '4k3/8/8/8/8/8/8/2KR3R');
    });

    test('play() does not invent castling or en passant', () {
      // King two files over with no rook in the corner: just a king move.
      final noRook = TesseraPosition.fromFen(
        '4k3/8/8/8/8/8/8/4K3',
      ).play(sq('e1'), sq('g1'));
      expect(noRook.boardFen, '4k3/8/8/8/8/8/8/6K1');
      // A diagonal pawn step onto an empty square with no enemy pawn beside
      // it removes nothing else.
      final noPawn = TesseraPosition.fromFen(
        '4k3/8/8/3NP3/8/8/8/4K3',
      ).play(sq('e5'), sq('d6'));
      expect(noPawn[sq('d5')], TesseraPiece.knight);
      // A two-file king step off the e-file is a king move, not castling.
      final offFile = TesseraPosition.fromFen(
        '4k3/8/8/8/8/8/8/R2K3R',
      ).play(sq('d1'), sq('f1'));
      expect(offFile.boardFen, '4k3/8/8/8/8/8/8/R4K1R');
      // En passant only from the fifth rank: a diagonal pawn capture onto an
      // empty square elsewhere leaves the pawn beside it alone.
      final notFifth = TesseraPosition.fromFen(
        '4k3/8/8/8/3pP3/8/8/4K3',
      ).play(sq('e4'), sq('d5'));
      expect(notFifth[sq('d4')], TesseraPiece.pawn | TesseraPiece.blackBit);
    });

    test(
      'stepping back over a promotion is an un-promotion, not a capture',
      () {
        final before = TesseraPosition.fromFen('4k3/1P6/8/8/8/8/8/4K3');
        final after = before.play(sq('b7'), sq('b8'));
        final back = diffPositions(after, before);
        expect(back.isCapture, isFalse);
        expect(back.isPromotion, isFalse);
        final m = back.motions.single;
        expect(m.from, sq('b8'));
        expect(m.to, sq('b7'));
        expect(m.morphTo, TesseraPiece.pawn);
        // Forward it is still a promotion.
        expect(diffPositions(before, after).isPromotion, isTrue);
      },
    );

    test('a king move plus another piece is not castling', () {
      final a = TesseraPosition.fromFen('4k3/8/8/8/8/8/8/4K1N1');
      final b = TesseraPosition.fromFen('4k3/8/8/8/8/5N2/8/3K4');
      expect(diffPositions(a, b).isCastle, isFalse);
      final castle = TesseraPosition.fromFen('4k3/8/8/8/8/8/8/4K2R');
      expect(
        diffPositions(castle, castle.play(sq('e1'), sq('g1'))).isCastle,
        isTrue,
      );
    });
  });

  group('TesseraPremoves', () {
    int sq(String n) => TesseraSquare.parse(n)!;
    Set<String> dests(String fen, String from) => {
      for (final s in TesseraPremoves.dests(
        TesseraPosition.fromFen(fen),
        sq(from),
      ))
        TesseraSquare.name(s),
    };

    test('pawns step, step twice from home, and may capture diagonally', () {
      expect(dests(TesseraPosition.initialFen, 'e2'), {'e3', 'e4', 'd3', 'f3'});
      expect(dests(TesseraPosition.initialFen, 'a7'), {'a6', 'a5', 'b6'});
      expect(dests('4k3/8/8/8/3P4/8/8/4K3', 'd4'), {'d5', 'c5', 'e5'});
    });

    test('sliders reach their whole lines, through pieces', () {
      // The rook on a1 is boxed in now, but the opponent may take the pawn.
      final rook = dests(TesseraPosition.initialFen, 'a1');
      expect(rook, containsAll(['a2', 'a8', 'b1', 'h1']));
      expect(rook.length, 14);
      expect(dests('4k3/8/8/8/3Q4/8/8/4K3', 'd4').length, 27);
    });

    test(
      'knights jump; kings step and castle from e1/e8 to a rook at home',
      () {
        expect(dests(TesseraPosition.initialFen, 'g1'), {'e2', 'f3', 'h3'});
        expect(dests('r3k2r/8/8/8/8/8/8/R3K2R', 'e1'), {
          'd1',
          'f1',
          'd2',
          'e2',
          'f2',
          'g1',
          'c1',
        });
        // No rook on h8: only the queenside castle.
        expect(dests('r3k3/8/8/8/8/8/8/4K3', 'e8'), contains('c8'));
        expect(dests('r3k3/8/8/8/8/8/8/4K3', 'e8'), isNot(contains('g8')));
        // A king off e1 does not castle.
        expect(dests('4k3/8/8/8/8/8/8/R2K3R', 'd1'), isNot(contains('b1')));
      },
    );

    test('a chain is valid up to the first move its piece cannot make', () {
      final p = TesseraPosition.fromFen('k7/8/8/8/8/8/8/K4BN1');
      TesseraMove m(String uci) => TesseraMove.tryUci(uci)!;
      final chain = [m('g1f3'), m('f3e5'), m('f1c4')];
      expect(TesseraPremoves.validLength(p, chain), 3);
      expect(TesseraPremoves.after(p, chain).boardFen, 'k7/8/8/4N3/2B5/8/8/K7');
      // The bishop is gone: the third move is void, the knight's stand.
      final taken = TesseraPosition.fromFen('k7/8/8/8/8/8/8/K4rN1');
      expect(TesseraPremoves.validLength(taken, chain), 2);
      // The knight is gone: nothing stands.
      final none = TesseraPosition.fromFen('k7/8/8/8/8/8/8/K4Br1');
      expect(TesseraPremoves.validLength(none, chain), 0);
      // A move off the piece's pattern breaks the chain too.
      expect(TesseraPremoves.validLength(p, [m('g1f3'), m('f3f5')]), 1);
    });

    test('an empty square has nothing to premove', () {
      expect(TesseraPremoves.dests(TesseraPosition.initial, sq('e4')), isEmpty);
    });
  });
}
