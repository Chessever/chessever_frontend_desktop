import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/repository/supabase/players/players_repository.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';

/// One player's photo in the mosaic.
@immutable
class MosaicFace {
  const MosaicFace({required this.fideId, required this.photoUrl});

  final String fideId;
  final String photoUrl;
}

/// The most faces the mosaic draws from, and how many candidates it checks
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
final desktopMosaicFacesProvider = FutureProvider.autoDispose
    .family<List<MosaicFace>, bool>((ref, useFavorites) async {
      // One draw per session: the mosaic keeps its faces while the reader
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
          return const <MosaicFace>[];
        }
      }

      ids.shuffle(math.Random());
      final candidates = ids.take(_kMaxCandidates).toList(growable: false);
      final faces = <MosaicFace>[];
      final seenUrls = <String>{};
      // Ask for as many as are still missing: Home is most visitors' first
      // page, and nearly every player asked for has a photo.
      for (var asked = 0; asked < candidates.length;) {
        final next = candidates.skip(asked).take(_kMaxFaces - faces.length);
        asked += next.length;
        final urls = await Future.wait([
          for (final id in next)
            FidePhotoService.getPhotoUrlOrNull(id, checkSize: false),
        ]);
        for (final (i, id) in next.indexed) {
          final url = urls[i];
          if (url == null || url.isEmpty || !seenUrls.add(url)) continue;
          faces.add(MosaicFace(fideId: id, photoUrl: url));
        }
        if (faces.length == _kMaxFaces) break;
      }
      return faces;
    });

/// The mosaic's tilt, as the phone's Favorites card and Home before 22.65.1.
const double kMosaicTilt = -8 * math.pi / 180;

/// One drift loop: the strip slides one pattern width in this time.
const Duration _kDriftLoop = Duration(seconds: 45);

/// Space between circles.
const double _kCellSpacing = 4;

/// One circle of the mosaic, in strip coordinates (before the drift).
@immutable
class MosaicCell {
  const MosaicCell({
    required this.row,
    required this.offset,
    required this.diameter,
    required this.faceIndex,
  });

  final int row;

  /// Top-left corner.
  final Offset offset;
  final double diameter;

  /// Which face this circle shows, an index into the face list.
  final int faceIndex;
}

/// The mosaic's geometry for a box: staggered rows of circles on one step,
/// each row repeating the faces with a period of [patternWidth], so sliding
/// the strip left by exactly that width shows the same picture again.
@immutable
class MosaicLayout {
  const MosaicLayout({
    required this.rows,
    required this.cellSize,
    required this.step,
    required this.patternWidth,
    required this.stripHeight,
    required this.cells,
  });

  final int rows;
  final double cellSize;

  /// Centre-to-centre distance along a row.
  final double step;

  /// How far the strip slides in one loop.
  final double patternWidth;

  /// Height the rows take; the strip is centred in the box on it.
  final double stripHeight;

  final List<MosaicCell> cells;
}

/// Lays the mosaic out for a [size] box and [faceCount] faces.
///
/// The phone's rule: rows of equal circles, odd rows shifted half a step, a
/// small deterministic size variation (0.88 to 1.0) so it does not read as a
/// stamp, and every row a seamless loop of the faces. Each row starts its
/// faces further along the list, so a face never sits straight above itself.
///
/// With [tilt] the rows are fitted to the height that keeps the tilted strip
/// inside the box, so no circle is cut by the top or bottom edge.
@visibleForTesting
MosaicLayout layoutMosaic({
  required Size size,
  required int faceCount,
  double tilt = 0,
  double targetCell = 52,
  bool loop = true,
}) {
  final count = math.max(1, faceCount);
  final sinT = math.sin(tilt.abs());
  final cosT = math.cos(tilt);
  // A box W×h' turned by tilt stands h'·cos + W·sin tall.
  final usable = math.max(8.0, (size.height - size.width * sinT) / cosT - 2);
  final rows =
      (usable / (targetCell + _kCellSpacing))
          .round()
          .clamp(2, math.max(2, math.min(5, count + 1)))
          .toInt();
  final cell = math.max(4.0, (usable - (rows - 1) * _kCellSpacing) / rows);
  final step = cell + _kCellSpacing;
  final patternWidth = count * step;
  // When drifting, build enough columns to cover the box plus one full pattern
  // beyond it; when static (e.g. the 34x34 sticky toolbar dock chip), cover
  // only the visible box so we don't mount dozens of offscreen image widgets.
  final columns = ((size.width + (loop ? patternWidth : 0)) / step).ceil() + 2;
  // Rows start their faces this far along the list.
  final rowShift = math.max(1, (count / rows).ceil());
  final cells = <MosaicCell>[];
  for (var row = 0; row < rows; row++) {
    final stagger = row.isOdd ? step / 2 : 0.0;
    final y = row * step;
    for (var i = 0; i < columns; i++) {
      final patternIndex = i % count;
      final variation = 0.88 + ((patternIndex * 7 + row * 13) % 10) / 10 * 0.12;
      final diameter = cell * variation;
      final inset = (cell - diameter) / 2;
      cells.add(
        MosaicCell(
          row: row,
          offset: Offset(i * step + stagger + inset, y + inset),
          diameter: diameter,
          faceIndex: (patternIndex + row * rowShift) % count,
        ),
      );
    }
  }
  return MosaicLayout(
    rows: rows,
    cellSize: cell,
    step: step,
    patternWidth: patternWidth,
    stripHeight: rows * cell + (rows - 1) * _kCellSpacing,
    cells: List.unmodifiable(cells),
  );
}

/// Home's Favorites art: the phone's player mosaic. Staggered rows of photo
/// circles, tilted, sliding left in one seamless loop.
///
/// The strip drifts only while [animate] (the tile's hover): a drift that
/// never stops would redraw the pane every frame on renderers without a
/// raster cache. Reduced motion holds it still. The circles are built once
/// per box and face set; a frame only moves the strip.
///
/// [feather] fades the mosaic's own pixels in from the left over a long ramp
/// and out at the right over a short one, so faces arrive and leave by
/// dissolving rather than at a hard edge.
class DesktopFavoritesMosaic extends ConsumerStatefulWidget {
  const DesktopFavoritesMosaic({
    super.key,
    required this.useFavorites,
    this.animate = false,
    this.tilt = kMosaicTilt,
    this.feather = true,
    this.featherColor,
    this.targetCell = 52,
  });

  /// False shows only the rating list's top players (signed-out preview).
  final bool useFavorites;
  final bool animate;
  final double tilt;
  final bool feather;

  /// Surface colour the feather dissolves into (avoids an offscreen ShaderMask
  /// saveLayer on every scroll frame).
  final Color? featherColor;
  final double targetCell;

  @override
  ConsumerState<DesktopFavoritesMosaic> createState() =>
      _DesktopFavoritesMosaicState();
}

class _DesktopFavoritesMosaicState extends ConsumerState<DesktopFavoritesMosaic>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: _kDriftLoop,
  );
  bool _hasAnimated = false;

  void _syncDrift() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _drift
        ..stop()
        ..value = 0;
    } else if (widget.animate) {
      _hasAnimated = true;
      // Resumes from where a paused drift stopped.
      if (!_drift.isAnimating) _drift.repeat();
    } else {
      _drift.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncDrift();
  }

  @override
  void didUpdateWidget(DesktopFavoritesMosaic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _syncDrift();
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final faces =
        ref
            .watch(desktopMosaicFacesProvider(widget.useFavorites))
            .valueOrNull ??
        const <MosaicFace>[];
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget mosaic = ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (!size.width.isFinite ||
              !size.height.isFinite ||
              size.width < 8 ||
              size.height < 8) {
            return const SizedBox.shrink();
          }
          // While the faces load (or none could be found) the same lattice
          // stands in quiet discs, so the tile never jumps from empty.
          final count = faces.isEmpty ? 6 : faces.length;
          final layout = layoutMosaic(
            size: size,
            faceCount: count,
            tilt: widget.tilt,
            targetCell: widget.targetCell,
            loop: widget.animate || _hasAnimated,
          );
          final strip = RepaintBoundary(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final cell in layout.cells)
                  Positioned(
                    left: cell.offset.dx,
                    top: cell.offset.dy,
                    width: cell.diameter,
                    height: cell.diameter,
                    child:
                        faces.isEmpty
                            ? const _Disc()
                            : _FaceCircle(
                              face: faces[cell.faceIndex],
                              // Every circle decodes at the largest one's
                              // size: the 0.88 to 1.0 size variation made
                              // up to ten decodes and cache entries of the
                              // same photo.
                              decodeDiameter: layout.cellSize,
                              devicePixelRatio: dpr,
                            ),
                  ),
              ],
            ),
          );
          // The strip starts half a step left of the box so the staggered
          // rows' first circles are not sliced at the left edge.
          return OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: layout.stripHeight,
            maxHeight: layout.stripHeight,
            child: Transform.translate(
              offset: Offset(0, (size.height - layout.stripHeight) / 2),
              child: Transform.rotate(
                angle: widget.tilt,
                child: AnimatedBuilder(
                  animation: _drift,
                  child: strip,
                  builder:
                      (context, child) => Transform.translate(
                        offset: Offset(
                          -layout.step / 2 - _drift.value * layout.patternWidth,
                          0,
                        ),
                        child: child,
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (widget.feather) {
      final surface = widget.featherColor ?? context.chessColors.panel;
      // Paint a foreground gradient matching the opaque tile surface instead
      // of a dstIn ShaderMask, eliminating an offscreen saveLayer on every
      // scroll frame in Skwasm.
      mosaic = Stack(
        fit: StackFit.expand,
        children: [
          mosaic,
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    surface,
                    surface.withValues(alpha: 0.95),
                    surface.withValues(alpha: 0.8),
                    surface.withValues(alpha: 0.55),
                    surface.withValues(alpha: 0.3),
                    surface.withValues(alpha: 0.1),
                    surface.withValues(alpha: 0.0),
                    surface.withValues(alpha: 0.0),
                    surface,
                  ],
                  stops: const [0, 0.08, 0.18, 0.3, 0.42, 0.54, 0.66, 0.9, 1],
                ),
              ),
            ),
          ),
        ],
      );
    }
    return RepaintBoundary(child: mosaic);
  }
}

/// The stand-in circle while faces load.
class _Disc extends StatelessWidget {
  const _Disc();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.chessColors.hover,
      ),
    );
  }
}

/// A photo cut to a circle, with a faint lip of light on its edge.
class _FaceCircle extends StatelessWidget {
  const _FaceCircle({
    required this.face,
    required this.decodeDiameter,
    required this.devicePixelRatio,
  });

  final MosaicFace face;

  /// The diameter the photo is decoded for, at least the circle's own.
  final double decodeDiameter;
  final double devicePixelRatio;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.12),
        ),
      ),
      child: ClipOval(
        child: Image.network(
          // The photo at the circle's size, not the 300 px source.
          fidePhotoRendition(
            face.photoUrl,
            (decodeDiameter * devicePixelRatio).ceil(),
          )!,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.35),
          filterQuality: FilterQuality.medium,
          cacheWidth: (decodeDiameter * devicePixelRatio).ceil().clamp(16, 512),
          gaplessPlayback: true,
          frameBuilder:
              (context, child, frame, synchronous) =>
                  synchronous || frame != null ? child : const _Disc(),
          errorBuilder: (context, error, stackTrace) => const _Disc(),
        ),
      ),
    );
  }
}
