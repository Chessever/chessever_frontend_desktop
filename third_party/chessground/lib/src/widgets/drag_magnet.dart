import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';

/// One pointer sample recorded while a piece is being dragged or flicked.
///
/// [offset] is board-local (the same coordinate space [_squareAt] style
/// helpers use, i.e. relative to the board's top-left corner) and
/// [timeStamp] is the originating [PointerEvent.timeStamp].
@immutable
class DragPointerSample {
  const DragPointerSample(this.offset, this.timeStamp);

  final Offset offset;
  final Duration timeStamp;
}

/// How far (in squares, centre-to-centre) a release may be from a valid
/// destination's centre and still be magnet-snapped onto it.
///
/// 0.85 means a valid square magnetises a band about a third of a square
/// wide past each of its edges: releasing just past (or just short of) a
/// destination still lands the move, and the drag target visibly sticks to
/// the destination inside that band. Releasing at the centre of the next
/// square over (distance 1.0) is a deliberate miss and cancels - unless
/// the drag was a fast flick, whose trajectory intent point is pulled
/// back towards the destination and can still be inside the radius.
const double kDragMagnetSnapRadiusSquares = 0.85;

/// How long before release the pointer trajectory is sampled to estimate
/// flick velocity / the intent point.
const Duration kDragIntentWindow = Duration(milliseconds: 140);

/// How far back along the flick velocity the intent point is pulled.
///
/// Browsers deliver hover/move events at frame rate, so a fast flick's
/// pointer-up can land noticeably past the square the user was aiming at
/// by the time the event is processed. Pulling the intent point back by
/// velocity * 40ms compensates roughly one to two frames of that lag.
const Duration kDragIntentLookback = Duration(milliseconds: 40);

/// Speed (squares per second) above which a drag counts as a flick and the
/// intent point is pulled back along its trajectory.
const double kDragFastSpeedSquaresPerSecond = 1.5;

/// Maximum distance the intent point may be pulled back from the release
/// point, in squares. Caps the correction at extreme velocities so a wild
/// flick cannot teleport the intent point across the board.
const double kDragIntentMaxPullbackSquares = 1.25;

/// The result of folding a release point and its recent trajectory into one
/// board-local "where did the user mean to drop this" point.
@immutable
class DragIntent {
  const DragIntent(this.offset, {required this.isFast});

  /// Board-local intent point. Equal to the release point for slow drags.
  final Offset offset;

  /// Whether the drag was fast enough for trajectory pullback to apply.
  final bool isFast;
}

/// Computes the intent point for a release (or live drag position) at
/// [releaseOffset] / [timeStamp] given the samples recorded for this drag.
///
/// Slow drags return the release point unchanged. Fast flicks return the
/// release point pulled back along the recent velocity by
/// [kDragIntentLookback] (capped at [kDragIntentMaxPullbackSquares]
/// squares), compensating for frame-rate pointer delivery on the web
/// overshooting the aimed square. Samples with a non-positive time delta
/// (coalesced events, fake test clocks) are treated as unknown speed and
/// never trigger pullback.
DragIntent dragIntentFor({
  required Offset releaseOffset,
  required Duration timeStamp,
  required List<DragPointerSample> samples,
  required double squareSize,
}) {
  if (squareSize <= 0 || samples.isEmpty) {
    return DragIntent(releaseOffset, isFast: false);
  }

  final windowStart = timeStamp - kDragIntentWindow;
  DragPointerSample? anchor;
  for (final sample in samples) {
    if (sample.timeStamp >= windowStart && sample.timeStamp < timeStamp) {
      anchor = sample;
      break;
    }
  }
  if (anchor == null) {
    return DragIntent(releaseOffset, isFast: false);
  }

  final dt = timeStamp - anchor.timeStamp;
  if (dt <= Duration.zero) {
    return DragIntent(releaseOffset, isFast: false);
  }

  final velocity = (releaseOffset - anchor.offset) / (dt.inMicroseconds / 1e6);
  final speedSquaresPerSecond = velocity.distance / squareSize;
  if (speedSquaresPerSecond < kDragFastSpeedSquaresPerSecond) {
    return DragIntent(releaseOffset, isFast: false);
  }

  var pullback = velocity * (kDragIntentLookback.inMicroseconds / 1e6);
  final maxPullback = kDragIntentMaxPullbackSquares * squareSize;
  if (pullback.distance > maxPullback) {
    pullback = pullback / pullback.distance * maxPullback;
  }
  return DragIntent(releaseOffset - pullback, isFast: true);
}

/// Resolves the square a drag should land on.
///
/// Rules, in order:
///
/// 1. A release exactly on a valid destination always lands there. The
///    magnet never turns one legal destination into a different legal one,
///    however fast the flick was.
/// 0. A release back on the [origin] square always stays there: dragging a
///    piece home is a deliberate cancel, not a snap onto a neighbour.
/// 2. Otherwise (release on an invalid square or off the board entirely)
///    the nearest valid destination to [intentOffset] wins
///    if it is within [snapRadiusSquares] squares of it. This is the
///    magnet: a fast flick that overshoots its target by a square, or a
///    release that stops just short of it, still completes the move.
/// 3. Failing that, [pointerSquare] is returned unchanged (possibly null,
///    or an invalid square), preserving the cancel-the-drag behaviour.
Square? resolveDragDropSquare({
  required Square? pointerSquare,
  required Square? origin,
  required Offset intentOffset,
  required Set<Square> validDestinations,
  required Offset Function(Square square) squareCenter,
  required double squareSize,
  double snapRadiusSquares = kDragMagnetSnapRadiusSquares,
}) {
  if (pointerSquare != null && validDestinations.contains(pointerSquare)) {
    return pointerSquare;
  }
  // Returning the piece to its origin is a deliberate cancel, never a
  // magnet snap onto the nearest destination a square away.
  if (origin != null && pointerSquare == origin) {
    return pointerSquare;
  }
  if (validDestinations.isEmpty || squareSize <= 0) {
    return pointerSquare;
  }

  final maxDistance = snapRadiusSquares * squareSize;
  Square? nearest;
  var nearestDistance = double.infinity;
  for (final destination in validDestinations) {
    final distance = (squareCenter(destination) - intentOffset).distance;
    if (distance < nearestDistance) {
      nearestDistance = distance;
      nearest = destination;
    }
  }
  if (nearest != null && nearestDistance <= maxDistance) {
    return nearest;
  }
  return pointerSquare;
}
