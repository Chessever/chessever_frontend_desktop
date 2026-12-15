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

    test(
      'fast flick released slightly short of a knight destination lands instead of cancelling',
      () {
        // g1 -> f3 fast flick released just short of f3 (on f2's top edge,
        // 0.56 squares below f3 centre) in 40ms. Pullback must not yank the
        // release backwards out of f3's snap band.
        final g1 = _center(Square.g1);
        final f3 = _center(Square.f3);
        final release = f3 + const Offset(0, 0.56 * _squareSize);
        const releaseTime = Duration(milliseconds: 40);
        final intent = dragIntentFor(
          releaseOffset: release,
          timeStamp: releaseTime,
          samples: [DragPointerSample(g1, Duration.zero)],
          squareSize: _squareSize,
        );
        expect(intent.isFast, isTrue);
        expect(
          resolveDragDropSquare(
            pointerSquare: Square.f2,
            origin: Square.g1,
            intentOffset: intent.offset,
            releaseOffset: release,
            validDestinations: {Square.f3, Square.h3},
            squareCenter: _center,
            squareSize: _squareSize,
          ),
          Square.f3,
        );
      },
    );

    test(
      'fast flick released slightly past e4 lands on e4 instead of pulling back to e3',
      () {
        // e2 -> e4 fast flick released 0.60 squares past e4 centre (in e5) in
        // 40ms. Pulling 1.25 squares back used to land closer to e3 and play
        // the wrong move.
        final e2 = _center(Square.e2);
        final e4 = _center(Square.e4);
        final release = e4 + const Offset(0, -0.60 * _squareSize);
        const releaseTime = Duration(milliseconds: 40);
        final intent = dragIntentFor(
          releaseOffset: release,
          timeStamp: releaseTime,
          samples: [DragPointerSample(e2, Duration.zero)],
          squareSize: _squareSize,
        );
        expect(intent.isFast, isTrue);
        expect(
          resolveDragDropSquare(
            pointerSquare: Square.e5,
            origin: Square.e2,
            intentOffset: intent.offset,
            releaseOffset: release,
            validDestinations: {Square.e3, Square.e4},
            squareCenter: _center,
            squareSize: _squareSize,
          ),
          Square.e4,
        );
      },
    );

    test(
      'fast flick released slightly beside e4 lands on e4 instead of pulling back to e3',
      () {
        final e2 = _center(Square.e2);
        final e4 = _center(Square.e4);
        final release = e4 + const Offset(0.56 * _squareSize, 0);
        const releaseTime = Duration(milliseconds: 45);
        final intent = dragIntentFor(
          releaseOffset: release,
          timeStamp: releaseTime,
          samples: [DragPointerSample(e2, Duration.zero)],
          squareSize: _squareSize,
        );
        expect(intent.isFast, isTrue);
        expect(
          resolveDragDropSquare(
            pointerSquare: Square.f4,
            origin: Square.e2,
            intentOffset: intent.offset,
            releaseOffset: release,
            validDestinations: {Square.e3, Square.e4},
            squareCenter: _center,
            squareSize: _squareSize,
          ),
          Square.e4,
        );
      },
    );

    test(
      'fast flick with large overshoot snaps to the last crossed legal square',
      () {
        // e2 -> e4 flick overshooting 1.30 squares past e4 centre in 60ms.
        final e2 = _center(Square.e2);
        final e4 = _center(Square.e4);
        final release = e4 + const Offset(0, -1.30 * _squareSize);
        const releaseTime = Duration(milliseconds: 60);
        final intent = dragIntentFor(
          releaseOffset: release,
          timeStamp: releaseTime,
          samples: [
            DragPointerSample(e2, Duration.zero),
            DragPointerSample(e4, const Duration(milliseconds: 35)),
          ],
          squareSize: _squareSize,
        );
        expect(intent.isFast, isTrue);
        expect(
          resolveDragDropSquare(
            pointerSquare: Square.e5,
            origin: Square.e2,
            intentOffset: intent.offset,
            releaseOffset: release,
            validDestinations: {Square.e3, Square.e4},
            squareCenter: _center,
            squareSize: _squareSize,
          ),
          Square.e4,
        );
      },
    );

    test(
      'drag that launches fast then decelerates uses recent release speed',
      () {
        final e2 = _center(Square.e2);
        final e4 = _center(Square.e4);
        final release = e4 + const Offset(0, -2);
        final intent = dragIntentFor(
          releaseOffset: release,
          timeStamp: const Duration(milliseconds: 90),
          samples: [
            DragPointerSample(e2, Duration.zero),
            DragPointerSample(e4, const Duration(milliseconds: 45)),
            DragPointerSample(e4, const Duration(milliseconds: 70)),
          ],
          squareSize: _squareSize,
        );
        expect(intent.isFast, isFalse);
        expect(intent.offset, release);
      },
    );
  });
}
