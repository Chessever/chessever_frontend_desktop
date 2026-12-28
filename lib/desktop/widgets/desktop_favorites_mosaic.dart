import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  @override
  bool operator ==(Object other) =>
      other is MosaicFace &&
      other.fideId == fideId &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(fideId, photoUrl);
}

/// The most faces the mosaic shows, and how many players it draws: the rest
/// stand in for those without a photo.
const int _kMaxFaces = 14;
const int _kMaxPlayers = 28;

/// How many of the rating list's top players the fallback draws from.
const int _kTopPlayerPool = 40;

/// The day's draw of [fideIds]: shuffled, but the same at every visit that
/// day, so the browser still has the photos and no face changes its place.
@visibleForTesting
List<String> mosaicDraw(Iterable<String> fideIds, DateTime day) {
  final seed = day.year * 400 + day.month * 31 + day.day;
  final drawn =
      fideIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
  int place(String id) => math.Random(seed ^ id.hashCode32).nextInt(1 << 31);
  final places = {for (final id in drawn) id: place(id)};
  return (drawn.toList()..sort((a, b) {
        final order = places[a]!.compareTo(places[b]!);
        return order != 0 ? order : a.compareTo(b);
      }))
      .take(_kMaxPlayers)
      .toList(growable: false);
}

extension on String {
  /// The same on every platform and in every run, unlike [hashCode].
  int get hashCode32 =>
      codeUnits.fold(7, (hash, unit) => (hash * 31 + unit) & 0x3fffffff);
}

/// The players behind Home's Favorites tile: the reader's favorites, or the
/// rating list's top players with none (or when the argument is false, as in
/// the signed-out preview).
final desktopMosaicPlayersProvider = FutureProvider.autoDispose
    .family<List<String>, bool>((ref, useFavorites) async {
      // One draw per session: the mosaic keeps its faces while the reader
      // moves around, and re-draws only when the favorites change.
      ref.keepAlive();

      var ids = const <String>[];
      if (useFavorites) {
        try {
          final favorites = await ref.watch(favoritePlayersProviderNew.future);
          ids = [
            for (final player in favorites) usableFideId(player.fideId) ?? '',
          ];
        } catch (_) {
          // The rating list stands in.
        }
      }
      if (!ids.any((id) => id.isNotEmpty)) {
        try {
          ids = await MosaicTopPlayers().read();
        } catch (_) {
          return const <String>[];
        }
      }
      return mosaicDraw(ids, DateTime.now());
    });

/// The rating list's top players, kept on the device: they are the same for
/// everybody, and a day old is fresh enough for a decoration.
@visibleForTesting
class MosaicTopPlayers {
  MosaicTopPlayers({
    Future<List<String>> Function()? fetch,
    DateTime Function()? now,
  }) : _fetch = fetch ?? _fetchFromServer,
       _now = now ?? DateTime.now;

  final Future<List<String>> Function() _fetch;
  final DateTime Function() _now;

  static const _key = 'home.mosaic.top_players.v1';
  static const _fresh = Duration(days: 1);
  static const _usable = Duration(days: 14);

  Future<List<String>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final now = _now();
    final kept = prefs.getStringList(_key) ?? const <String>[];
    final at = kept.isEmpty ? null : DateTime.tryParse(kept.first);
    final age = at == null ? null : now.difference(at);
    if (age == null || age.isNegative || age > _usable || kept.length < 2) {
      return _refresh(prefs, now);
    }
    if (age > _fresh) {
      // For the next visit; the faces on screen stay.
      unawaited(_refresh(prefs, now).catchError((_) => const <String>[]));
    }
    return kept.sublist(1);
  }

  Future<List<String>> _refresh(SharedPreferences prefs, DateTime now) async {
    final ids = await _fetch();
    if (ids.isNotEmpty) {
      await prefs.setStringList(_key, [now.toIso8601String(), ...ids]);
    }
    return ids;
  }

  static Future<List<String>> _fetchFromServer() async => [
    for (final row in await PlayersRepository().fetchPlayersPage(
      pageSize: _kTopPlayerPool,
    ))
      if (usableFideId(row['fideId']?.toString()) case final id?) id,
  ];
}

/// Which players turned out to have no photo, and which addresses changed.
@immutable
class MosaicPhotos {
  const MosaicPhotos({
    this.absent = const [],
    this.addresses = const {},
    this.storedAt = FidePhotoService.storedPhotoUrl,
  });

  /// In the order they were found out.
  final List<String> absent;
  final Map<String, String> addresses;
  final String Function(String fideId) storedAt;

  String addressOf(String fideId) => addresses[fideId] ?? storedAt(fideId);

  /// One face per place, or null where nobody is left to show. A player
  /// without a photo is replaced in their own place; nobody else moves.
  List<MosaicFace?> facesFor(List<String> players) {
    final places = players.take(_kMaxFaces).toList();
    final spares = players.skip(_kMaxFaces).toList();
    for (final id in absent) {
      spares.remove(id);
      final place = places.indexOf(id);
      if (place < 0) continue;
      final spare = spares.where((id) => !absent.contains(id)).firstOrNull;
      spares.remove(spare);
      places[place] = spare ?? '';
    }
    final shown = places.where((id) => id.isNotEmpty).toList();
    return [
      for (final (place, id) in places.indexed)
        if (id.isNotEmpty)
          MosaicFace(fideId: id, photoUrl: addressOf(id))
        else if (shown.isNotEmpty)
          MosaicFace(
            fideId: shown[place % shown.length],
            photoUrl: addressOf(shown[place % shown.length]),
          )
        else
          null,
    ];
  }
}

final mosaicPhotosProvider =
    StateNotifierProvider<MosaicPhotosNotifier, MosaicPhotos>(
      (ref) => MosaicPhotosNotifier(),
    );

class MosaicPhotosNotifier extends StateNotifier<MosaicPhotos> {
  MosaicPhotosNotifier({
    Future<String?> Function(String fideId)? lookUp,
    MosaicPhotos start = const MosaicPhotos(),
  }) : _lookUp = lookUp ?? _askService,
       super(start);

  final Future<String?> Function(String fideId) _lookUp;
  final _asking = <String>{};

  @visibleForTesting
  MosaicPhotos get current => state;

  static Future<String?> _askService(String fideId) =>
      FidePhotoService.getPhotoUrlOrNull(fideId, checkSize: false);

  /// The photo at [address] did not load. The photo service fetches one that
  /// was never stored, so it is asked once; then a spare takes the place.
  Future<void> failed(String fideId, String address) async {
    if (address != state.addressOf(fideId) ||
        state.absent.contains(fideId) ||
        _asking.contains(fideId)) {
      return;
    }
    String? found;
    if (!state.addresses.containsKey(fideId)) {
      _asking.add(fideId);
      found = await _lookUp(fideId);
      _asking.remove(fideId);
      if (!mounted) return;
    }
    final has = found != null && found.isNotEmpty;
    state = MosaicPhotos(
      absent: has ? state.absent : [...state.absent, fideId],
      addresses:
          has
              ? {
                ...state.addresses,
                // Mostly the same address, but with a photo behind it now.
                fideId: found == address ? '$found&fetched=1' : found,
              }
              : state.addresses,
      storedAt: state.storedAt,
    );
  }
}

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
    final players =
        ref
            .watch(desktopMosaicPlayersProvider(widget.useFavorites))
            .valueOrNull ??
        const <String>[];
    final faces = ref.watch(mosaicPhotosProvider).facesFor(players);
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
                    child: switch (faces.isEmpty
                        ? null
                        : faces[cell.faceIndex]) {
                      null => const _Disc(),
                      final face => _FaceCircle(
                        face: face,
                        // Every circle decodes at the largest one's
                        // size: the 0.88 to 1.0 size variation made
                        // up to ten decodes and cache entries of the
                        // same photo.
                        decodeDiameter: layout.cellSize,
                        devicePixelRatio: dpr,
                      ),
                    },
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
class _FaceCircle extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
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
          errorBuilder: (context, error, stackTrace) {
            final photos = ref.read(mosaicPhotosProvider.notifier);
            scheduleMicrotask(() => photos.failed(face.fideId, face.photoUrl));
            return const _Disc();
          },
        ),
      ),
    );
  }
}
