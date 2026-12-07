import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider;

import '../core/position.dart' show TesseraPiece;

import 'glyphs.dart';
import 'images.dart';
import 'motion.dart';
import 'paper.dart';
import 'sets/crossstitch.dart';
import 'sets/bauhaus.dart';
import 'sets/marble.dart';
import 'sets/felt.dart';
import 'sets/leaded.dart';
import 'sets/machined.dart';
import 'sets/cloisonne.dart';
import 'sets/delft.dart';
import 'sets/woodcut.dart';

/// How a piece set paints its geometry: tones, outline, light.
@immutable
final class PieceSkin {
  const PieceSkin({
    required this.whiteBody,
    required this.whiteShade,
    required this.whiteInk,
    required this.whiteSeam,
    required this.blackBody,
    required this.blackShade,
    required this.blackInk,
    required this.blackRim,
    required this.blackSeam,
    this.outline = 3.4,
    this.rim = 2.6,
    this.contactShadow = 0.16,
  });

  final ui.Color whiteBody;
  final ui.Color whiteShade;
  final ui.Color whiteInk;
  final ui.Color whiteSeam;
  final ui.Color blackBody;
  final ui.Color blackShade;
  final ui.Color blackInk;

  /// Light caught on the lit edge of black pieces. It is what separates a
  /// black piece from a dark square without a halo.
  final ui.Color blackRim;
  final ui.Color blackSeam;

  /// Outline width in glyph units (the glyph box is 100 wide).
  final double outline;

  /// Rim light width in glyph units.
  final double rim;

  /// Opacity of the tight contact shadow under the plinth. 0 disables it.
  final double contactShadow;
}

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the unit box `0..100`,
/// already scaled by the caller. [pixelSize] is the size of that box on the
/// device; use it to choose the level of detail (a piece must still read at
/// 20 device pixels).
typedef TesseraPiecePainter =
    void Function(
      ui.Canvas canvas,
      int kindIndex, {
      required bool black,
      required double pixelSize,
    });

/// A piece set: how its pieces look, move and sound. Rasterized on demand
/// by [PieceAtlas].
@immutable
final class TesseraPieceSet {
  TesseraPieceSet._({
    required this.id,
    required this.geometry,
    required this.skin,
    this.painter,
    this.motion = TesseraMotion.classic,
    this.sounds = const TesseraSoundSet('packages/tessera_chess/assets/sfx'),
    List<TesseraImage>? images,
  }) : _images = images;

  /// A set drawn by [painter]. Each piece is painted once per square size
  /// into a shared atlas, so the painter may be detailed: it never runs per
  /// frame.
  TesseraPieceSet.custom({
    required String id,
    required TesseraPiecePainter painter,
    TesseraMotion motion = TesseraMotion.classic,
    TesseraSoundSet sounds = const TesseraSoundSet(
      'packages/tessera_chess/assets/sfx',
    ),
  }) : this._(
         id: id,
         geometry: FacetGeometry.all,
         skin: _facetSkin,
         painter: painter,
         motion: motion,
         sounds: sounds,
       );

  /// A set drawn from images, one per piece: a PNG, WebP or JPEG set such
  /// as the lichess sets. [image] names the image of piece [kind]
  /// (`TesseraPiece.pawn` .. `TesseraPiece.king`) of each side.
  ///
  /// Each image is decoded once, at [resolution] (the device pixel ratio
  /// asked of resolution-aware assets; [TesseraImage.resolutionScale] when
  /// null), and the twelve are packed at their own size into one texture
  /// every board shares at every size. Boards sample it with mipmaps, so a
  /// board still costs one atlas draw and draws the same pixels an image
  /// drawn into its square would. Until all twelve have loaded the board
  /// shows no pieces (as a board waiting for its images would), and it
  /// repaints when they arrive.
  factory TesseraPieceSet.images({
    required String id,
    required ImageProvider Function(int kind, {required bool black}) image,
    double? resolution,
    TesseraMotion motion = TesseraMotion.classic,
    TesseraSoundSet sounds = const TesseraSoundSet(
      'packages/tessera_chess/assets/sfx',
    ),
  }) {
    // Atlas order: white P N B R Q K, then black.
    final images = [
      for (var i = 0; i < 12; i++)
        TesseraImage.of(
          image(i % 6 + TesseraPiece.pawn, black: i >= 6),
          resolution: resolution,
        ),
    ];
    return TesseraPieceSet._(
      id: id,
      geometry: FacetGeometry.all,
      skin: _facetSkin,
      painter: (canvas, kindIndex, {required black, required pixelSize}) {
        final img = images[kindIndex + (black ? 6 : 0)].image;
        if (img == null) return;
        canvas.drawImageRect(
          img,
          ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          const ui.Rect.fromLTWH(0, 0, 100, 100),
          ui.Paint()
            ..filterQuality = ui.FilterQuality.high
            ..isAntiAlias = true,
        );
      },
      motion: motion,
      sounds: sounds,
      images: images,
    );
  }

  /// Stable key used by the atlas cache.
  final String id;

  /// The images of an image set ([TesseraPieceSet.images]), in atlas order.
  final List<TesseraImage>? _images;

  /// Whether every image this set paints from has loaded. Always true for
  /// sets drawn from outlines.
  bool get isReady {
    final images = _images;
    if (images == null) return true;
    var ready = true;
    for (final i in images) {
      // Asking every image starts every load at once.
      if (i.image == null) ready = false;
    }
    return ready;
  }

  /// Whether this set paints from images ([TesseraPieceSet.images]).
  bool get usesImages => _images != null;

  /// Loads every image this set paints from. Boards repaint by themselves
  /// when images arrive; await this only where a board gets one frame (an
  /// offscreen capture) or to show the first frame complete.
  Future<void> precache() async {
    final images = _images;
    if (images == null) return;
    await Future.wait([for (final i in images) i.load()]);
  }

  /// The decoded images of a ready image set, in atlas order.
  List<ui.Image> get _decoded => [
    for (final i in _images ?? const <TesseraImage>[])
      if (i.image case final image?) image,
  ];

  /// Distinguishes rasterizations of the same set before and after an image
  /// was replaced.
  int get revision {
    final images = _images;
    if (images == null) return 0;
    var r = 0;
    for (final i in images) {
      r = r * 31 + i.revision;
    }
    return r;
  }

  /// Pawn, knight, bishop, rook, queen, king.
  final List<PieceGlyph> geometry;
  final PieceSkin skin;

  /// Paints a piece directly, for sets not built from glyph outlines.
  final TesseraPiecePainter? painter;

  /// How this set's pieces travel, land, fall and promote.
  final TesseraMotion motion;

  /// What this set sounds like.
  final TesseraSoundSet sounds;

  /// Lit from the upper left: a shaded facet on the right, a rim of light on
  /// black pieces, construction seams from medium sizes up.
  static final TesseraPieceSet facet = TesseraPieceSet._(
    id: 'facet',
    geometry: FacetGeometry.all,
    skin: _facetSkin,
  );

  static const PieceSkin _facetSkin = PieceSkin(
    whiteBody: ui.Color(0xFFF5F3EF),
    whiteShade: ui.Color(0xFFCCC5BA),
    whiteInk: ui.Color(0xFF161514),
    whiteSeam: ui.Color(0x8C161514),
    blackBody: ui.Color(0xFF2E2A27),
    blackShade: ui.Color(0xFF181614),
    blackInk: ui.Color(0xFF090808),
    blackRim: ui.Color(0xE6C4B8A6),
    blackSeam: ui.Color(0x99A0968A),
  );

  /// Linocut print: flat paper and ink, no shading, seams carved in the
  /// opposite tone.
  static final TesseraPieceSet ink = TesseraPieceSet._(
    id: 'ink',
    geometry: FacetGeometry.all,
    skin: const PieceSkin(
      whiteBody: ui.Color(0xFFFAF9F6),
      whiteShade: ui.Color(0xFFFAF9F6),
      whiteInk: ui.Color(0xFF141312),
      whiteSeam: ui.Color(0xFF141312),
      blackBody: ui.Color(0xFF151413),
      blackShade: ui.Color(0xFF151413),
      blackInk: ui.Color(0xFF080707),
      blackRim: ui.Color(0x00000000),
      blackSeam: ui.Color(0xE6FAF9F6),
      outline: 4.2,
      rim: 0,
      contactShadow: 0,
    ),
  );

  /// Cut paper: each piece two or three layers of paper stacked with a
  /// little air between them, symmetric layers cut on a fold. The queen is
  /// a pleated fan, the king a pleated mantle under its cross.
  static final TesseraPieceSet kirigami = TesseraPieceSet._(
    id: 'kirigami',
    geometry: FacetGeometry.all,
    skin: _facetSkin,
    painter: paintPaperPiece,
    motion: const TesseraMotion(
      flight: TesseraFlight.float,
      capture: TesseraCapture.fold,
      promotion: TesseraPromotion.flip,
    ),
    sounds: const TesseraSoundSet.builtIn('kirigami'),
  );

  /// Woodcut: see `lib/src/art/sets/woodcut.dart`.
  static final TesseraPieceSet woodcut = woodcutPieces;

  /// Delft: see `lib/src/art/sets/delft.dart`.
  static final TesseraPieceSet delft = delftPieces;

  /// Cloisonné: see `lib/src/art/sets/cloisonne.dart`.
  static final TesseraPieceSet cloisonne = cloisonnePieces;

  /// Machined: see `lib/src/art/sets/machined.dart`.
  static final TesseraPieceSet machined = machinedPieces;

  /// Leaded: see `lib/src/art/sets/leaded.dart`.
  static final TesseraPieceSet leaded = leadedPieces;

  /// Felt: see `lib/src/art/sets/felt.dart`.
  static final TesseraPieceSet felt = feltPieces;

  /// Marble: see `lib/src/art/sets/marble.dart`.
  static final TesseraPieceSet marble = marblePieces;

  /// Bauhaus: see `lib/src/art/sets/bauhaus.dart`.
  static final TesseraPieceSet bauhaus = bauhausPieces;

  /// Cross-stitch: see `lib/src/art/sets/crossstitch.dart`.
  static final TesseraPieceSet crossstitch = crossstitchPieces;

  static final List<TesseraPieceSet> all = [
    kirigami,
    woodcut,
    delft,
    cloisonne,
    machined,
    leaded,
    felt,
    marble,
    bauhaus,
    crossstitch,
  ];

  late final List<ResolvedGlyph> _resolved = [
    for (final g in geometry) ResolvedGlyph(g),
  ];

  /// Paints piece [kindIndex] (0 = pawn .. 5 = king) into the unit box
  /// `0..100`, already scaled by the caller. [pixelSize] is the size of that
  /// box on the device and selects the level of detail.
  void paintGlyph(
    ui.Canvas canvas,
    int kindIndex, {
    required bool black,
    required double pixelSize,
  }) {
    final paint = painter;
    if (paint != null) {
      paint(canvas, kindIndex, black: black, pixelSize: pixelSize);
      return;
    }
    final g = _resolved[kindIndex];
    final unitsPerPixel = 100 / pixelSize;
    // Strokes never go under ~1.1 device pixels, or they shimmer away.
    final outline = math.max(skin.outline, 1.15 * unitsPerPixel);
    final showSeams = pixelSize >= 34;
    final showDetails = pixelSize >= 52;
    final showRim = black && skin.rim > 0 && pixelSize >= 20;

    if (skin.contactShadow > 0 && pixelSize >= 26) {
      canvas.drawOval(
        const ui.Rect.fromLTRB(22, 86.5, 78, 93.5),
        ui.Paint()
          ..color = ui.Color.fromRGBO(0, 0, 0, skin.contactShadow)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 1.6),
      );
    }

    final fill = ui.Paint()..isAntiAlias = true;
    canvas.drawPath(
      g.body,
      fill..color = black ? skin.blackBody : skin.whiteBody,
    );
    canvas.drawPath(
      g.shaded,
      fill..color = black ? skin.blackShade : skin.whiteShade,
    );

    if (showRim) {
      // The silhouette minus itself shifted down-right leaves a sliver along
      // every upper-left edge: light from one direction, never a halo. It is
      // offset past the inner half of the outline so the outline can't hide it.
      final band = math.max(skin.rim * 0.5, 0.8 * unitsPerPixel);
      final d = outline / 2 + band;
      final crescent = ui.Path.combine(
        ui.PathOperation.difference,
        g.body,
        g.body.shift(ui.Offset(d * 0.8, d)),
      );
      canvas.save();
      canvas.clipPath(g.lit);
      canvas.drawPath(crescent, fill..color = skin.blackRim);
      canvas.restore();
      canvas.save();
      canvas.clipPath(g.shaded);
      canvas.drawPath(
        crescent,
        fill..color = skin.blackRim.withValues(alpha: skin.blackRim.a * 0.4),
      );
      canvas.restore();
    }

    if (showSeams || showDetails) {
      canvas.save();
      canvas.clipPath(g.body);
      final seam =
          ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeCap = ui.StrokeCap.round
            ..strokeWidth = math.max(1.6, 0.9 * unitsPerPixel)
            ..color = black ? skin.blackSeam : skin.whiteSeam;
      if (showSeams) canvas.drawPath(g.seams, seam);
      if (showDetails) canvas.drawPath(g.details, seam);
      canvas.restore();
    }

    canvas.drawPath(
      g.body,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = outline
        ..strokeJoin = ui.StrokeJoin.round
        ..color = black ? skin.blackInk : skin.whiteInk,
    );
  }
}

/// All twelve pieces of a set rasterized at one pixel size, in one texture.
///
/// Drawing every piece of a board from one texture is what lets a board be
/// a single `drawRawAtlas` call.
final class PieceAtlas {
  PieceAtlas._(
    this.image,
    this.cell,
    this.pad, {
    this.columns = 6,
    this.filterQuality = ui.FilterQuality.low,
    this.sources,
  });

  final ui.Image image;

  /// Device pixels per square in this atlas.
  final double cell;
  final double pad;

  /// Cells per row: 6 (white above black) for drawn sets, 4 for image sets,
  /// whose larger cells would make a 6-wide texture too wide.
  final int columns;

  /// How boards sample this atlas. Drawn sets are rasterized near the size
  /// they are drawn at and want [ui.FilterQuality.low]; an image set is
  /// packed once at its own size and minified with mipmaps
  /// ([ui.FilterQuality.medium]).
  final ui.FilterQuality filterQuality;

  /// The twelve images of an image set, in atlas order; null for drawn
  /// sets. A piece in motion or fading, and every piece on squares under
  /// [drawApartBelow], is drawn straight from its image, sampled as any
  /// image drawn into a square is.
  final List<ui.Image>? sources;

  double get _stride => cell + pad * 2;

  ui.Image? _shadow;

  /// Every piece as a soft dark silhouette, laid out like [image]: the
  /// shadow a piece throws once it is lifted off the board. Built on first
  /// use; the blur stays inside each piece's margin, so cells do not bleed.
  ui.Image get shadow => _shadow ??= _buildShadow();

  ui.Image _buildShadow() {
    final recorder = ui.PictureRecorder();
    final sigma = cell * 0.035;
    ui.Canvas(recorder).drawImage(
      image,
      ui.Offset.zero,
      ui.Paint()
        ..colorFilter = const ui.ColorFilter.mode(
          ui.Color(0xFF000000),
          ui.BlendMode.srcIn,
        )
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
    final picture = recorder.endRecording();
    final out = picture.toImageSync(image.width, image.height);
    picture.dispose();
    return out;
  }

  /// Source rect of atlas cell [index] (`TesseraPiece.atlasIndex`).
  double srcLeft(int index) => (index % columns) * _stride + pad;
  double srcTop(int index) => (index ~/ columns) * _stride + pad;

  static const double _padding = 2;

  // ~12% steps, so a piece is never drawn more than ~12% smaller than the
  // size it was rasterized at. Downscaling a little keeps edges crisp.
  static const List<double> _buckets = [
    12, 14, 16, 18, 20, 22, 24, 27, 30, 34, 38, 42, 48, 54, 60, 68, 76, 86, //
    96, 108, 122, 138, 156, 176, 200, 226, 256, 290, 330, 372, 420, 480,
  ];

  /// The rasterization size used for a square of [devicePixels].
  static double bucketFor(double devicePixels) {
    for (final b in _buckets) {
      if (b >= devicePixels) return b;
    }
    return (devicePixels / 32).ceil() * 32.0;
  }

  static final LinkedHashMap<(String, double, int), PieceAtlas> _cache =
      LinkedHashMap();

  /// Blank atlases, by cell size, for image sets still loading.
  static final Map<double, PieceAtlas> _blank = {};
  static const int _cacheLimit = 10;

  /// Squares narrower than this many logical pixels draw an image set's
  /// pieces one by one, each straight from its image ([sources]).
  ///
  /// A sprite sheet drawn far below its own size is sampled without the
  /// mipmaps an image drawn into a rectangle is minified with, so tiny
  /// pieces would alias; and a copy scaled ahead to the square cannot land
  /// on the same pixels once the board sits between device pixels. Above
  /// this size the sheet is sharp and one draw serves every piece. 16 is
  /// where chessground makes the same switch.
  static const double drawApartBelow = 16;

  /// The atlas for [set] at a square of [devicePixels], built on first use.
  ///
  /// Building records twelve vector glyphs and rasterizes them on the GPU
  /// with `toImageSync`, well under a millisecond, and the result is shared
  /// by every board of that size. An image set is packed once at its own
  /// size and shared by every board of every size.
  static PieceAtlas of(TesseraPieceSet set, double devicePixels) {
    final cell = bucketFor(devicePixels);
    if (!set.isReady) {
      return _blank[cell] ??= _build(_nothing, cell);
    }
    if (set.usesImages) {
      final native = _nativeFor(set);
      if (native != null) return native;
    }
    final key = (set.id, cell, set.revision);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final atlas = _build(set, cell);
    _cache[key] = atlas;
    if (_cache.length > _cacheLimit) {
      // Not disposed here: a retained board layer may still draw this image
      // (on the web an explicit dispose can free it under that picture).
      // The image is released once nothing references it.
      _cache.remove(_cache.keys.first);
    }
    return atlas;
  }

  static PieceAtlas _build(TesseraPieceSet set, double cell) {
    const pad = _padding;
    final stride = cell + pad * 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var i = 0; i < 12; i++) {
      canvas.save();
      canvas.translate((i % 6) * stride + pad, (i ~/ 6) * stride + pad);
      canvas.scale(cell / 100);
      set.paintGlyph(canvas, i % 6, black: i >= 6, pixelSize: cell);
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync((stride * 6).ceil(), (stride * 2).ceil());
    picture.dispose();
    return PieceAtlas._(image, cell, pad);
  }

  /// Image sets packed at their own size, by (id, revision). A null value
  /// marks a set that cannot be packed (images of different or non-square
  /// sizes, or a texture too large), which falls back to rasterizing per
  /// size like a drawn set.
  static final LinkedHashMap<(String, int), PieceAtlas?> _native =
      LinkedHashMap();

  /// Widest texture an image atlas may use. 4096 is supported by every
  /// WebGL 2 and Metal/Vulkan/GL device Flutter runs on.
  static const int _maxNativeTexture = 4096;

  static PieceAtlas? _nativeFor(TesseraPieceSet set) {
    final key = (set.id, set.revision);
    if (_native.containsKey(key)) {
      final hit = _native.remove(key);
      _native[key] = hit;
      return hit;
    }
    final atlas = _buildNative(set._decoded);
    _native[key] = atlas;
    if (_native.length > 3) _native.remove(_native.keys.first);
    return atlas;
  }

  static PieceAtlas? _buildNative(List<ui.Image> images) {
    if (images.length != 12) return null;
    final edge = images.first.width;
    if (images.any((i) => i.width != edge || i.height != edge)) return null;
    // Mipmapped sampling reads from reduced levels; enough empty texels that
    // a reduced level never mixes in a neighbouring piece.
    final pad = math.max(2, (edge / 4).ceil());
    final stride = edge + pad * 2;
    const columns = 4;
    if (stride * columns > _maxNativeTexture) return null;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var i = 0; i < 12; i++) {
      canvas.drawImage(
        images[i],
        ui.Offset(
          ((i % columns) * stride + pad).toDouble(),
          ((i ~/ columns) * stride + pad).toDouble(),
        ),
        ui.Paint(),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(stride * columns, stride * 3);
    picture.dispose();
    return PieceAtlas._(
      image,
      edge.toDouble(),
      pad.toDouble(),
      columns: columns,
      filterQuality: ui.FilterQuality.medium,
      sources: images,
    );
  }

  static final TesseraPieceSet _nothing = TesseraPieceSet.custom(
    id: '_nothing',
    painter: (canvas, kindIndex, {required black, required pixelSize}) {},
  );

  @visibleForTesting
  static void clearCache() {
    for (final a in _cache.values) {
      a.image.dispose();
    }
    _cache.clear();
    for (final a in _blank.values) {
      a.image.dispose();
    }
    _blank.clear();
    for (final a in _native.values) {
      a?.image.dispose();
    }
    _native.clear();
  }
}
