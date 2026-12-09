import 'package:chessground/src/widgets/drag_magnet.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

const double _squareSize = 100.0;

/// White-orientation board-local centre of [square].
Offset _center(Square square) => Offset(
      square.file * _squareSize + _squareSize / 2,
      (7 - square.rank) * _squareSize + _squareSize / 2,
);

Square? _resolve({
  required Square? pointerSquare,
  Square? origin = Square.e2,
  required Offset intentOffset,
  required Set<Square> validDestinations,
}) {
  return resolveDragDropSquare(
    pointerSquare: pointerSquare,
    origin: origin,
    intentOffset: intentOffset,
    validDestinations: validDestinations,
    squareCenter: _center,
    squareSize: _squareSize,
  );
}

void main() {
  group('resolveDragDropSquare', () {
    test('release exactly on a valid destination lands there', () {
      expect(
        _resolve(
          pointerSquare: Square.e4,
          intentOffset: _center(Square.e4),
          validDestinations: {Square.e3, Square.e4},
        ),
        Square.e4,
      );
    });

    test(
      'fast flick release on a valid square is never redirected to the pulled-back intent square',
      () {
        // Intent was pulled back to e4, but the release square e5 is itself
        // a valid destination: the magnet must not invent a different move.
        expect(
          _resolve(
            pointerSquare: Square.e5,
            intentOffset: _center(Square.e4),
            validDestinations: {Square.e4, Square.e5},
          ),
          Square.e5,
        );
      },
    );

    test('release just past a valid destination magnet-snaps onto it', () {
      // e5 is invalid for the e2 pawn; the release point sits in e5 within
      // one square of the e4 centre.
      final release = _center(Square.e4) + const Offset(0, -0.75 * _squareSize);
      expect(
        _resolve(
          pointerSquare: Square.e5,
          intentOffset: release,
          validDestinations: {Square.e3, Square.e4},
        ),
        Square.e4,
      );
    });

    test('release far past every valid destination cancels', () {
      // Two squares beyond e4: outside the snap radius.
      final release = _center(Square.e6);
      expect(
        _resolve(
          pointerSquare: Square.e6,
          intentOffset: release,
          validDestinations: {Square.e3, Square.e4},
        ),
        Square.e6,
      );
    });

    test(
      'slow release at the centre of the next square over cancels',
      () {
        // Distance from the e4 centre is exactly one square: outside the
        // 0.85 snap radius, so a deliberate slow release there cancels
        // instead of being magnetised onto e4.
        final release = _center(Square.e5);
        expect(
          _resolve(
            pointerSquare: Square.e5,
            intentOffset: release,
            validDestinations: {Square.e3, Square.e4},
          ),
          Square.e5,
        );
      },
    );

    test('release back on the origin is a cancel, never a snap', () {
      expect(
        _resolve(
          pointerSquare: Square.e2,
          intentOffset: _center(Square.e2),
          validDestinations: {Square.e3, Square.e4},
        ),
        Square.e2,
      );
    });

    test('release just off the board snaps to the nearest edge destination', () {
      // Just above e8 (promotion rank area) for a piece that can reach e8.
      final release = _center(Square.e8) + const Offset(0, -0.6 * _squareSize);
      expect(
        _resolve(
          pointerSquare: null,
          origin: Square.e7,
          intentOffset: release,
          validDestinations: {Square.e8},
        ),
        Square.e8,
      );
    });

    test('release far off the board stays null', () {
      final release = _center(Square.e8) + const Offset(0, -3 * _squareSize);
      expect(
        _resolve(
          pointerSquare: null,
          origin: Square.e7,
          intentOffset: release,
          validDestinations: {Square.e8},
        ),
        isNull,
      );
    });

    test('no valid destinations returns the pointer square unchanged', () {
      expect(
        _resolve(
          pointerSquare: Square.e4,
          intentOffset: _center(Square.e4),
          validDestinations: const {},
        ),
        Square.e4,
      );
    });
  });

  group('dragIntentFor', () {
    test('slow drags keep the release point', () {
      final release = _center(Square.e4);
      final intent = dragIntentFor(
        releaseOffset: release,
        timeStamp: const Duration(milliseconds: 1000),
        samples: [
          DragPointerSample(
            _center(Square.e2),
            const Duration(milliseconds: 0),
          ),
          DragPointerSample(
            _center(Square.e2) + const Offset(0, -40),
            const Duration(milliseconds: 500),
          ),
        ],
        squareSize: _squareSize,
      );
      expect(intent.isFast, isFalse);
      expect(intent.offset, release);
    });

    test('fast flicks pull the intent back along the trajectory', () {
      // e2 -> release 130px past the e4 centre in 80ms: a very fast flick.
      // The pullback (capped at 1.25 squares) lands the intent back near e4,
      // so the resolver snaps overshoot releases onto e4.
      final e4Center = _center(Square.e4);
      final release = e4Center + const Offset(0, -130);
      const releaseTime = Duration(milliseconds: 80);
      final intent = dragIntentFor(
        releaseOffset: release,
        timeStamp: releaseTime,
        samples: [
          DragPointerSample(_center(Square.e2), Duration.zero),
          DragPointerSample(e4Center, const Duration(milliseconds: 50)),
        ],
        squareSize: _squareSize,
      );
      expect(intent.isFast, isTrue);
      expect(
        _resolve(
          pointerSquare: Square.e5,
          intentOffset: intent.offset,
          validDestinations: {Square.e3, Square.e4},
        ),
        Square.e4,
      );
      // Even though the raw release is more than a snap radius from e4.
      expect((release - e4Center).distance, greaterThan(_squareSize));
    });

    test('zero-delta timestamps never trigger pullback', () {
      final release = _center(Square.e4) + const Offset(0, -200);
      final intent = dragIntentFor(
        releaseOffset: release,
        timeStamp: Duration.zero,
        samples: [DragPointerSample(_center(Square.e2), Duration.zero)],
        squareSize: _squareSize,
      );
      expect(intent.isFast, isFalse);
      expect(intent.offset, release);
    });

    test('samples older than the window do not count as a flick', () {
      final release = _center(Square.e4);
      final intent = dragIntentFor(
        releaseOffset: release,
        timeStamp: const Duration(seconds: 2),
        samples: [DragPointerSample(_center(Square.e2), Duration.zero)],
        squareSize: _squareSize,
      );
      expect(intent.isFast, isFalse);
      expect(intent.offset, release);
    });
  });
}
