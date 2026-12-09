import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show desktopScrollMovedWithin;
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/supabase/players/players_repository.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';

/// One player's photo in the scatter.
@immutable
class ScatterFace {
  const ScatterFace({required this.fideId, required this.photoUrl});

  final String fideId;
  final String photoUrl;
}

/// The most faces the scatter ever shows, and how many candidates it checks
/// for a photo (each check is one photo-service call, cached per session).
const int _kMaxFaces = 14;
const int _kMaxCandidates = 28;

/// How many of the rating list's top players the fallback draws from.
const int _kTopPlayerPool = 40;

/// The faces for Home's Favorites tile: the reader's favorites with a FIDE
/// photo, each once, in a shuffled order. With no favorites (or when
/// [useFavorites] is false, as in the signed-out preview) it draws from the
/// top of the rating list instead. Players without a photo are left out
/// rather than shown as initials.
final desktopScatterFacesProvider = FutureProvider.autoDispose
    .family<List<ScatterFace>, bool>((ref, useFavorites) async {
      // One draw per session: the scatter keeps its faces while the reader
      // moves around, and re-draws only when the favorites change.
      ref.keepAlive();

      var ids = <String>[];
      if (useFavorites) {
        try {
          final favorites = await ref.watch(favoritePlayersProviderNew.future);
          ids =
              favorites
                  .map((player) => player.fideId?.trim() ?? '')
                  .where((id) => id.isNotEmpty)
                  .toSet()
                  .toList();
        } catch (_) {
          ids = <String>[];
        }
      }
      if (ids.isEmpty) {
        try {
          final top = await PlayersRepository().fetchPlayersPage(
            pageSize: _kTopPlayerPool,
          );
          ids =
              top
                  .map((row) => row['fideId']?.toString().trim() ?? '')
                  .where((id) => id.isNotEmpty)
                  .toSet()
                  .toList();
        } catch (_) {
          return const <ScatterFace>[];
        }
      }

      ids.shuffle(math.Random());
      final candidates = ids.take(_kMaxCandidates).toList(growable: false);
      final urls = await Future.wait(
        candidates.map((id) async {
          try {
            return await FidePhotoService.getPhotoUrlOrNull(id);
          } catch (_) {
            return null;
          }
        }),
      );
      final faces = <ScatterFace>[];
      final seenUrls = <String>{};
      for (var i = 0; i < candidates.length; i++) {
        final url = urls[i];
        if (url == null || url.isEmpty || !seenUrls.add(url)) continue;
        faces.add(ScatterFace(fideId: candidates[i], photoUrl: url));
        if (faces.length == _kMaxFaces) break;
      }
      return faces;
    });

/// Player photos scattered loosely across a box, each circle its own size
/// and drifting on its own slow path in x and y.
///
/// The layout is drawn once per box size and face set (largest circles
/// first, none touching, none inside [keepClear]) and then only moved, so a
/// frame re-records no widgets: a [Flow] repaints the circles at new
/// offsets. Motion stops for reduced motion, and holds while the page is
/// scrolling so scroll frames never pay for it. None enters [labelClear].
class DesktopFavoritesScatter extends ConsumerWidget {
  const DesktopFavoritesScatter({
    super.key,
    required this.useFavorites,
    this.labelClear = Size.zero,
    this.minDiameterFraction = 0.15,
    this.maxDiameterFraction = 0.3,
    this.maxFaces = _kMaxFaces,
    this.animate = true,
  });

  /// False shows only the rating list's top players (signed-out preview).
  final bool useFavorites;

  /// The bottom-left corner no circle may enter: the tile's label.
  final Size labelClear;

  /// Circle diameters as a fraction of the box's shorter side.
  final double minDiameterFraction;
  final double maxDiameterFraction;

  final int maxFaces;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faces =
        ref.watch(desktopScatterFacesProvider(useFavorites)).valueOrNull ??
        const <ScatterFace>[];
    if (faces.isEmpty) return const SizedBox.expand();
    final shown = faces.take(maxFaces).toList(growable: false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (!size.width.isFinite ||
            !size.height.isFinite ||
            size.width < 8 ||
            size.height < 8) {
          return const SizedBox.shrink();
        }
        final slots = layoutScatter(
          size: size,
          count: shown.length,
          seed: Object.hashAll(shown.map((face) => face.fideId)),
          keepClear: Rect.fromLTWH(
            0,
            size.height - labelClear.height,
            labelClear.width,
            labelClear.height,
          ),
          minDiameter: size.shortestSide * minDiameterFraction,
          maxDiameter: size.shortestSide * maxDiameterFraction,
        );
        return RepaintBoundary(
          child: _DriftingCircles(slots: slots, faces: shown, animate: animate),
        );
      },
    );
  }
}

/// A circle's resting place and its drift.
@immutable
class ScatterSlot {
  const ScatterSlot({
    required this.center,
    required this.diameter,
    required this.depth,
    required this.amplitude,
    required this.cycles,
    required this.phase,
  });

  final Offset center;
  final double diameter;

  /// 0 for the smallest circle, 1 for the largest: smaller ones sit back.
  final double depth;

  /// Drift reach in x and y.
  final Offset amplitude;

  /// Whole sine cycles per loop in x and y, so the loop is seamless.
  final (int, int) cycles;

  /// Starting phase in x and y, in turns.
  final Offset phase;

  Rect get rect => Rect.fromCircle(center: center, radius: diameter / 2);

  /// Where the circle is [t] turns into the loop (0..1).
  Offset offsetAt(double t) {
    final dx =
        amplitude.dx * math.sin(2 * math.pi * (cycles.$1 * t + phase.dx));
    final dy =
        amplitude.dy * math.sin(2 * math.pi * (cycles.$2 * t + phase.dy));
    return Offset(dx, dy);
  }
}

/// Places up to [count] circles across [size]: sizes run from
/// [maxDiameter] down to [minDiameter] with a little jitter, positions lean
/// right (where the art lives) and may bleed past the top and right edges,
/// no two circles come within their drift of each other, and none enters
/// [keepClear]. Deterministic for a given [seed].
@visibleForTesting
List<ScatterSlot> layoutScatter({
  required Size size,
  required int count,
  required int seed,
  required Rect keepClear,
  required double minDiameter,
  required double maxDiameter,
}) {
  final random = math.Random(seed);
  final slots = <ScatterSlot>[];
  if (count <= 0) return slots;
  final maxAmplitude = math.max(2.0, maxDiameter * 0.065);
  final gap = maxAmplitude * 2 + 3;
  final clear = keepClear.isEmpty ? null : keepClear.inflate(gap);
  for (var i = 0; i < count; i++) {
    final rank = count == 1 ? 0.0 : i / (count - 1);
    final diameter =
        (maxDiameter + (minDiameter - maxDiameter) * rank) *
        (0.88 + random.nextDouble() * 0.24);
    final radius = diameter / 2;
    Offset? best;
    var bestRoom = -double.infinity;
    // A handful of tries per circle, keeping the one with the most room:
    // loose, even spacing without a visible grid.
    for (var attempt = 0; attempt < 90; attempt++) {
      final x =
          size.width * (1 - math.pow(random.nextDouble(), 1.2) * 0.98) +
          radius * 0.35;
      final y =
          -radius * 0.3 +
          random.nextDouble() * (size.height - radius * 0.7 + radius * 0.3);
      final center = Offset(
        x.clamp(radius * 0.6, size.width + radius * 0.35),
        y,
      );
      final circle = Rect.fromCircle(center: center, radius: radius);
      if (clear != null && _circleHitsRect(center, radius, clear)) continue;
      if (circle.bottom > size.height + radius * 0.2) continue;
      var room = double.infinity;
      for (final other in slots) {
        final distance =
            (other.center - center).distance - other.diameter / 2 - radius;
        room = math.min(room, distance);
      }
      if (room < gap) continue;
      if (room > bestRoom) {
        bestRoom = room;
        best = center;
      }
      if (attempt >= 14 && best != null) break;
    }
    if (best == null) continue;
    final amplitude = maxAmplitude * (0.55 + random.nextDouble() * 0.45);
    slots.add(
      ScatterSlot(
        center: best,
        diameter: diameter,
        depth: 1 - rank,
        amplitude: Offset(
          amplitude * (0.6 + random.nextDouble() * 0.4),
          amplitude * (0.6 + random.nextDouble() * 0.4),
        ),
        cycles: (1 + random.nextInt(2), 1 + random.nextInt(3)),
        phase: Offset(random.nextDouble(), random.nextDouble()),
      ),
    );
  }
  return slots;
}

bool _circleHitsRect(Offset center, double radius, Rect rect) {
  final nearest = Offset(
    center.dx.clamp(rect.left, rect.right),
    center.dy.clamp(rect.top, rect.bottom),
  );
  return (center - nearest).distance < radius;
}

/// One loop of the drift. Long enough that no circle visibly repeats.
const Duration _kDriftLoop = Duration(seconds: 36);

class _DriftingCircles extends StatefulWidget {
  const _DriftingCircles({
    required this.slots,
    required this.faces,
    required this.animate,
  });

  final List<ScatterSlot> slots;
  final List<ScatterFace> faces;
  final bool animate;

  @override
  State<_DriftingCircles> createState() => _DriftingCirclesState();
}

class _DriftingCirclesState extends State<_DriftingCircles>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _loop = ValueNotifier<double>(0);
  Duration _lastTick = Duration.zero;
  double _elapsedSeconds = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(_DriftingCircles oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    final run = widget.animate && !MediaQuery.disableAnimationsOf(context);
    if (run && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    // Hold still while the page scrolls: the circles move with the page,
    // and the drift waits until it settles.
    if (desktopScrollMovedWithin(const Duration(milliseconds: 160))) return;
    _elapsedSeconds += dt.clamp(0, 0.1);
    final loopSeconds = _kDriftLoop.inMicroseconds / 1e6;
    _loop.value = (_elapsedSeconds % loopSeconds) / loopSeconds;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final count = math.min(widget.slots.length, widget.faces.length);
    return Flow(
      clipBehavior: Clip.none,
      delegate: _DriftDelegate(slots: widget.slots, loop: _loop),
      children: [
        for (var i = 0; i < count; i++)
          _FaceCircle(
            face: widget.faces[i],
            diameter: widget.slots[i].diameter,
            // Smaller circles sit back a little, so the scatter has depth.
            opacity: 0.62 + 0.38 * widget.slots[i].depth,
            devicePixelRatio: dpr,
          ),
      ],
    );
  }
}

class _DriftDelegate extends FlowDelegate {
  _DriftDelegate({required this.slots, required this.loop})
    : super(repaint: loop);

  final List<ScatterSlot> slots;
  final ValueListenable<double> loop;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(slots[i].diameter));

  @override
  void paintChildren(FlowPaintingContext context) {
    final t = loop.value;
    for (var i = 0; i < context.childCount && i < slots.length; i++) {
      final slot = slots[i];
      final origin = slot.rect.topLeft + slot.offsetAt(t);
      context.paintChild(
        i,
        transform: Matrix4.translationValues(origin.dx, origin.dy, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_DriftDelegate oldDelegate) =>
      !identical(oldDelegate.slots, slots) || oldDelegate.loop != loop;

  @override
  bool shouldRelayout(_DriftDelegate oldDelegate) =>
      !identical(oldDelegate.slots, slots);
}

/// A photo cut to a circle, with a faint lip of light on its edge.
class _FaceCircle extends StatelessWidget {
  const _FaceCircle({
    required this.face,
    required this.diameter,
    required this.opacity,
    required this.devicePixelRatio,
  });

  final ScatterFace face;
  final double diameter;
  final double opacity;
  final double devicePixelRatio;

  @override
  Widget build(BuildContext context) {
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: kBlack3Color.withValues(alpha: opacity),
      ),
    );
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: kWhiteColor.withValues(alpha: 0.09)),
      ),
      child: ClipOval(
        child: Image.network(
          face.photoUrl,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.35),
          filterQuality: FilterQuality.medium,
          cacheWidth: (diameter * devicePixelRatio).round().clamp(16, 512),
          opacity: AlwaysStoppedAnimation(opacity),
          gaplessPlayback: true,
          frameBuilder:
              (context, child, frame, synchronous) =>
                  synchronous || frame != null ? child : placeholder,
          errorBuilder: (context, error, stackTrace) => placeholder,
        ),
      ),
    );
  }
}
