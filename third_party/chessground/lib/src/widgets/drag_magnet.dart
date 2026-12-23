import 'dart:math' as math;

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

/// The same distance for a release that was not a flick. A slow drop is a
/// deliberate one, so it must be closer to the destination to snap onto it.
const double kDragMagnetSlowSnapRadiusSquares = 0.7;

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
  const DragIntent(
    this.offset, {
    required this.isFast,
    this.velocity = Offset.zero,
  });

  /// Board-local intent point. Equal to the release point for slow drags.
  final Offset offset;

  /// Whether the drag was fast enough for trajectory pullback to apply.
  final bool isFast;

  /// Release velocity in logical pixels per second; zero for slow drags.
  final Offset velocity;
}

/// Minimum sample age used to compute recent flick velocity, avoiding noisy
/// sub-frame spikes while still preferring release-end motion over launch speed
/// when a user accelerates and then slows down near the target square.
const Duration _kDragIntentMinSampleAge = Duration(milliseconds: 16);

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
  final preferredCutoff = timeStamp - _kDragIntentMinSampleAge;
  DragPointerSample? anchor;
  // Prefer the most recent sample at least 16 ms old within the window so a
  // drag that launched quickly and decelerated near the target measures
  // release velocity rather than the initial launch spike. Fall back to the
  // oldest in-window sample when every sample is newer than 16 ms.
  for (var i = samples.length - 1; i >= 0; i--) {
    final sample = samples[i];
    if (sample.timeStamp < windowStart) break;
    if (sample.timeStamp >= timeStamp) continue;
    anchor = sample;
    if (sample.timeStamp <= preferredCutoff) break;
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
  return DragIntent(
    releaseOffset - pullback,
    isFast: true,
    velocity: velocity,
  );
}

/// Resolves the square a drag should land on.
///
/// Rules, in order:
///
/// 1. A release exactly on a valid destination always lands there. The
///    magnet never turns one legal destination into a different legal one,
///    however fast the flick was.
/// 2. A release back on the [origin] square always stays there: dragging a
///    piece home is a deliberate cancel, not a snap onto a neighbour.
/// 3. If the actual [releaseOffset] (defaults to [intentOffset]) is itself
///    within [snapRadiusSquares] squares of a valid destination, the nearest
///    valid destination to [releaseOffset] wins immediately. This prevents a
///    fast drag's backwards velocity pullback from yanking a slightly short,
///    lateral, or lightly overshot release off its intended target (or back
///    onto an earlier square like e3 instead of e4).
/// 4. Otherwise, when a fast flick overshot past [snapRadiusSquares]
///    ([intentOffset] differs from [releaseOffset]), the valid destination
///    closest to the overshoot pullback segment `[releaseOffset, intentOffset]`
///    within [snapRadiusSquares] wins (breaking near-ties in favour of the
///    destination closest to [releaseOffset], i.e. the square just crossed).
/// 5. Failing that, [pointerSquare] is returned unchanged (possibly null,
///    or an invalid square), preserving the cancel-the-drag behaviour.
Square? resolveDragDropSquare({
  required Square? pointerSquare,
  required Square? origin,
  required Offset intentOffset,
  Offset? releaseOffset,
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
  final actualRelease = releaseOffset ?? intentOffset;

  Square? nearestToPoint(Offset point) {
    Square? nearest;
    var nearestDistance = double.infinity;
    for (final destination in validDestinations) {
      final distance = (squareCenter(destination) - point).distance;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = destination;
      }
    }
    return nearest != null && nearestDistance <= maxDistance ? nearest : null;
  }

  // Prefer the actual release point first so a fast flick released just short
  // of, beside, or slightly past its target is never pulled backwards away
  // from that target.
  final releaseSnap = nearestToPoint(actualRelease);
  if (releaseSnap != null) {
    return releaseSnap;
  }

  if (intentOffset == actualRelease) {
    return pointerSquare;
  }

  // Genuine fast-flick overshoot (> snapRadiusSquares past every destination):
  // inspect destinations along the pullback segment from release back to
  // intentOffset. Among those within maxDistance of the segment, pick the one
  // closest to actualRelease (the legal square the flick just crossed) rather
  // than an earlier square further back along the ray.
  final segment = intentOffset - actualRelease;
  final segmentLenSq = segment.dx * segment.dx + segment.dy * segment.dy;
  final tieTolerance = 0.15 * squareSize;
  Square? bestOvershoot;
  var bestSegDist = double.infinity;
  var bestReleaseDist = double.infinity;
  for (final destination in validDestinations) {
    final center = squareCenter(destination);
    final toCenter = center - actualRelease;
    final t =
        segmentLenSq > 0
            ? ((toCenter.dx * segment.dx + toCenter.dy * segment.dy) /
                    segmentLenSq)
                .clamp(0.0, 1.0)
            : 0.0;
    final closestOnSegment = actualRelease + segment * t;
    final segDist = (center - closestOnSegment).distance;
    if (segDist > maxDistance) continue;
    final releaseDist = toCenter.distance;
    final clearlyCloserToSegment = segDist + tieTolerance < bestSegDist;
    final nearTieOnSegment = (segDist - bestSegDist).abs() <= tieTolerance;
    if (bestOvershoot == null ||
        clearlyCloserToSegment ||
        (nearTieOnSegment && releaseDist < bestReleaseDist)) {
      bestSegDist = segDist;
      bestReleaseDist = releaseDist;
      bestOvershoot = destination;
    }
  }
  return bestOvershoot ?? pointerSquare;
}

/// How far (in squares) outside a piece's square a press may land and still
/// pick that piece up once the pointer drags.
const double kPickupMagnetReachSquares = 0.4;

/// How much closer (in squares, centre to centre) the picked-up piece must be
/// than the next one. Below this the press is ambiguous and picks up nothing.
const double kPickupMagnetClearSquares = 0.12;

/// Travel (in squares) that turns a press beside a piece into a drag of it.
const double kPickupMagnetDragSquares = 0.15;

/// The grabbable piece a press at board-local [offset] on an empty square
/// meant, or null when none is near enough or two are about as near.
Square? resolvePickupSquare({
  required Offset offset,
  required Iterable<Square> grabbable,
  required Offset Function(Square square) squareCenter,
  required double squareSize,
}) {
  if (squareSize <= 0) return null;
  Square? nearest;
  var nearestDistance = double.infinity;
  var secondDistance = double.infinity;
  for (final square in grabbable) {
    final delta = squareCenter(square) - offset;
    final outside = Offset(
      math.max(0, delta.dx.abs() / squareSize - 0.5),
      math.max(0, delta.dy.abs() / squareSize - 0.5),
    );
    if (outside.distance > kPickupMagnetReachSquares) continue;
    final distance = delta.distance / squareSize;
    if (distance < nearestDistance) {
      secondDistance = nearestDistance;
      nearestDistance = distance;
      nearest = square;
    } else if (distance < secondDistance) {
      secondDistance = distance;
    }
  }
  final clear = secondDistance - nearestDistance >= kPickupMagnetClearSquares;
  return clear ? nearest : null;
}

/// Whether a press at board-local [offset] is close enough to [square] to
/// have been meant for it.
bool isWithinPickupReach({
  required Offset offset,
  required Square square,
  required Offset Function(Square square) squareCenter,
  required double squareSize,
}) {
  final delta = squareCenter(square) - offset;
  final limit = (0.5 + kPickupMagnetReachSquares) * squareSize;
  return delta.dx.abs() <= limit && delta.dy.abs() <= limit;
}

/// Speed (squares per second) a release needs to count as a flick that was
/// let go a little short of its target.
const double kShortFlickSpeedSquaresPerSecond = 6;

/// How far (in squares) beyond the release a short flick may reach.
const double kShortFlickReachSquares = 0.75;

/// The valid destination a fast flick released short of was heading for, or
/// null when the release was not fast or the target is not clear.
///
/// [velocity] is in logical pixels per second.
Square? resolveShortFlick({
  required Offset releaseOffset,
  required Offset velocity,
  required Set<Square> validDestinations,
  required Offset Function(Square square) squareCenter,
  required double squareSize,
}) {
  if (squareSize <= 0) return null;
  final speed = velocity.distance / squareSize;
  if (speed < kShortFlickSpeedSquaresPerSecond) return null;
  final reach =
      math.min(speed * kDragIntentLookback.inMicroseconds / 1e6,
          kShortFlickReachSquares) *
      squareSize;
  final aim = releaseOffset + velocity / velocity.distance * reach;
  Square? nearest;
  var nearestDistance = double.infinity;
  var secondDistance = double.infinity;
  for (final destination in validDestinations) {
    final distance = (squareCenter(destination) - aim).distance / squareSize;
    if (distance < nearestDistance) {
      secondDistance = nearestDistance;
      nearestDistance = distance;
      nearest = destination;
    } else if (distance < secondDistance) {
      secondDistance = distance;
    }
  }
  final clear = secondDistance - nearestDistance >= kPickupMagnetClearSquares;
  return clear && nearestDistance <= 0.6 ? nearest : null;
}
