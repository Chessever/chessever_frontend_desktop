// Kirigami: pieces cut from two or three layers of paper, a board of pasted
// paper tiles, and the marks paper takes (a turned corner, a crease, a cut).
//
// Every piece lives in a 100 x 100 box, base at y = 89, light from the upper
// left. A piece is a stack of flat cut layers; each layer above casts a
// tight down-right shadow onto the layers under it, and the whole stack casts
// one onto the board. Symmetric layers were cut on a fold, so each carries a
// vertical crease: the left half faces the light, the right half turns away.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'board_theme.dart';

// ---------------------------------------------------------------- palette

/// The papers a piece is cut from, and the shadows it throws.
abstract final class PaperPieces {
  /// Back layer to front layer.
  static const white = [
    Color(0xFFE4E0D8),
    Color(0xFFF1EFEA),
    Color(0xFFFCFBF8),
  ];
  static const black = [
    Color(0xFF141211),
    Color(0xFF23201E),
    Color(0xFF332F2B),
  ];

  /// Shadow a white layer casts onto the white layer under it: warm, not grey.
  /// The plain reverse of each paper, seen when a piece folds over.
  static const whiteReverse = Color(0xFFE6E2DA);
  static const blackReverse = Color(0xFF4C4640);

  static const whiteInterShadow = Color(0x4D5A3A28);
  static const blackInterShadow = Color(0x99000000);

  /// Shadow a piece casts onto the board: a dark warm neutral, so it sits on
  /// any of the paper boards.
  static const boardShadow = Color(0x661E120C);
}

/// The colours a paper board is made of, derived from its theme.
final class PaperColors {
  PaperColors._(
    this.light,
    this.dark,
    this.backing,
    this.lightReverse,
    this.darkReverse,
    this.fibre,
    this.shade,
  );

  factory PaperColors.of(TesseraBoardTheme theme) =>
      _cache.putIfAbsent(theme.id, () {
        const white = Color(0xFFFFFFFF);
        const black = Color(0xFF000000);
        // The undyed sheet: a warm paper, so a turned reverse stays in the
        // tile's own hue instead of greying toward mauve.
        const sheet = Color(0xFFF3E5D3);
        return PaperColors._(
          theme.light,
          theme.dark,
          theme.backing,
          // Single-sided dyed paper: the reverse is the sheet, paler.
          Color.lerp(theme.light, sheet, 0.30)!,
          Color.lerp(theme.dark, sheet, 0.24)!,
          Color.lerp(theme.light, white, 0.72)!,
          Color.lerp(theme.dark, black, 0.78)!,
        );
      });

  static final Map<String, PaperColors> _cache = {};

  final Color light;
  final Color dark;

  /// The card the tiles are pasted on, seen where a corner turns or a tile
  /// is cut.
  final Color backing;
  final Color lightReverse;
  final Color darkReverse;

  /// Light fibres and the lit edge of a fold.
  final Color fibre;

  /// Dark fibres, creases and the shade under a lifted flap.
  final Color shade;

  Color tile(bool lightTile) => lightTile ? light : dark;
  Color reverse(bool lightTile) => lightTile ? lightReverse : darkReverse;
}

Color _scale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// ---------------------------------------------------------------- geometry

Path _poly(List<double> xy) {
  final p = Path()..moveTo(xy[0], xy[1]);
  for (var i = 2; i < xy.length; i += 2) {
    p.lineTo(xy[i], xy[i + 1]);
  }
  return p..close();
}

Path _circle(double cx, double cy, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

/// A fold line. The side [shade] points to turns away from the light.
final class _Crease {
  const _Crease(this.a, this.b, this.shade, {this.amount = 1});
  final Offset a;
  final Offset b;
  final Offset shade;
  final double amount;

  Path halfPlane() {
    var d = b - a;
    d = d / d.distance;
    final n = shade / shade.distance;
    final p0 = a - d * 400;
    final p1 = a + d * 400;
    return Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p1.dx + n.dx * 400, p1.dy + n.dy * 400)
      ..lineTo(p0.dx + n.dx * 400, p0.dy + n.dy * 400)
      ..close();
  }

  /// Thin strip on the lit side of the fold: the ridge catching light.
  Path ridge(double width) {
    var d = b - a;
    d = d / d.distance;
    final n = shade / shade.distance;
    final p0 = a - d * 400;
    final p1 = a + d * 400;
    final lit = -n * width;
    return Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p1.dx + lit.dx, p1.dy + lit.dy)
      ..lineTo(p0.dx + lit.dx, p0.dy + lit.dy)
      ..close();
  }
}

const _vertical = _Crease(Offset(50, 0), Offset(50, 100), Offset(1, 0));

/// One flat cut layer.
final class _Layer {
  _Layer(
    this.path, {
    this.tone = 1,
    this.creases = const [_vertical],
    this.height = 1,
    this.facets = const [],
  });
  final Path path;

  /// 0 back paper, 1 middle, 2 front.
  final int tone;
  final List<_Crease> creases;

  /// Height above the layer under it, in shadow steps.
  final double height;

  /// Extra facets (accordion pleats): region and brightness multiplier.
  final List<(Path, double)> facets;

  // Cut edges: the paper's thickness, lit on the upper left and in shade on
  // the lower right. Cached per device-pixel offset (atlas builds repeat).
  final Map<double, (Path, Path)> _edges = {};
  (Path, Path) edges(double e) => _edges.putIfAbsent(
    e,
    () => (
      _minus(path, path.shift(Offset(-e, -e))),
      _minus(path, path.shift(Offset(e, e))),
    ),
  );
}

final class _Piece {
  _Piece(this.layers);
  final List<_Layer> layers;

  late final Path silhouette = _union(layers.map((l) => l.path));
  late final List<Path> below = [
    for (var i = 0; i < layers.length; i++)
      _union(layers.take(i).map((l) => l.path)),
  ];
}

/// Pawn, knight, bishop, rook, queen, king.
final List<_Piece> _pieces = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];

_Piece _pawn() {
  // A tent cut on the fold, with a notch so it stands on two feet, and a
  // disc pasted over its apex.
  final tent =
      Path()
        ..moveTo(29, 89)
        ..lineTo(44, 89)
        ..quadraticBezierTo(50, 84, 56, 89)
        ..lineTo(71, 89)
        ..lineTo(53.5, 45)
        ..lineTo(46.5, 45)
        ..close();
  return _Piece([
    _Layer(tent, tone: 0),
    _Layer(_circle(50, 43, 13), tone: 2, height: 1.2),
  ]);
}

_Piece _knight() {
  // The one piece not cut on a fold: a freehand profile in three plates.
  final eye = _circle(43.5, 33.5, 2.9);
  final neck = _minus(
    _poly([
      25, 89, 77, 89, 76, 79, 73, 62, 70, 47, 65, 33, 62, 23, //
      60, 15, 54, 22, 24, 41, 17, 50, 19, 56, 24, 59, 37, 58, //
      47, 52, 43, 63, 31, 74, 27, 82,
    ]),
    eye,
  );
  final head = _minus(
    _poly([
      60, 15, 62.5, 25, 60.5, 37, 47, 52, 37, 58, 24, 59, 19, 56, //
      17, 50, 24, 41, 54, 22,
    ]),
    eye,
  );
  // Mane: a strip along the back of the neck, its outer edge cut in teeth.
  final back = [
    const Offset(61, 22),
    const Offset(65, 33),
    const Offset(70, 47),
    const Offset(73, 62),
    const Offset(74.5, 72),
  ];
  final outer = <Offset>[];
  final inner = <Offset>[];
  const teeth = 6;
  for (var i = 0; i <= teeth * 2; i++) {
    final t = i / (teeth * 2);
    final p = _along(back, t);
    final dir = _tangent(back, t);
    final n = Offset(dir.dy, -dir.dx); // outward (to the right of travel)
    final out = i.isEven ? 4.2 : 0.6;
    outer.add(p + n * out);
    inner.add(p - n * 6.5);
  }
  final mane = Path()..moveTo(outer.first.dx, outer.first.dy);
  for (final p in outer.skip(1)) {
    mane.lineTo(p.dx, p.dy);
  }
  for (final p in inner.reversed) {
    mane.lineTo(p.dx, p.dy);
  }
  mane.close();
  return _Piece([
    _Layer(
      neck,
      tone: 0,
      creases: const [_Crease(Offset(62, 22), Offset(50, 89), Offset(1, -0.1))],
    ),
    _Layer(
      head,
      tone: 1,
      height: 1.1,
      creases: const [
        _Crease(Offset(58, 19), Offset(19, 53), Offset(0.7, 0.8), amount: 0.9),
      ],
    ),
    _Layer(
      mane,
      tone: 2,
      height: 1.0,
      creases: const [
        _Crease(Offset(61, 22), Offset(74.5, 72), Offset(1, -0.25)),
      ],
    ),
  ]);
}

Offset _along(List<Offset> pts, double t) {
  final seg = (t * (pts.length - 1)).clamp(0.0, pts.length - 1.0001);
  final i = seg.floor();
  final f = seg - i;
  return Offset.lerp(pts[i], pts[i + 1], f)!;
}

Offset _tangent(List<Offset> pts, double t) {
  final seg = (t * (pts.length - 1)).clamp(0.0, pts.length - 1.0001);
  final i = seg.floor();
  final d = pts[i + 1] - pts[i];
  return d / d.distance;
}

_Piece _bishop() {
  final leaf =
      Path()
        ..moveTo(50, 25)
        ..cubicTo(41, 34, 30, 50, 36.5, 72)
        ..lineTo(38.5, 80)
        ..lineTo(34, 89)
        ..lineTo(66, 89)
        ..lineTo(61.5, 80)
        ..lineTo(63.5, 72)
        ..cubicTo(70, 50, 59, 34, 50, 25)
        ..close();
  final slit = _poly([60.6, 36.2, 63.4, 39.0, 49.4, 54.6, 46.6, 51.8]);
  return _Piece([
    _Layer(_minus(leaf, slit), tone: 0),
    _Layer(_poly([31.5, 69.5, 68.5, 69.5, 66, 76.5, 34, 76.5]), tone: 1),
    _Layer(_circle(50, 21, 5.6), tone: 2, height: 1.1),
  ]);
}

_Piece _rook() {
  final slab = _poly([
    25, 89, 75, 89, 72, 40, 72, 22, 62, 22, 62, 30.5, 56, 30.5, 56, 22, //
    44, 22, 44, 30.5, 38, 30.5, 38, 22, 28, 22, 28, 40,
  ]);
  final slot =
      Path()..addRRect(
        RRect.fromLTRBR(46.5, 53, 53.5, 73, const Radius.circular(3.5)),
      );
  return _Piece([
    _Layer(_minus(slab, slot), tone: 0),
    _Layer(
      _poly([24.5, 38, 75.5, 38, 75.5, 46.5, 24.5, 46.5]),
      tone: 2,
      height: 1.1,
    ),
  ]);
}

_Piece _queen() {
  // A pleated fan on a stand: mountain folds run out to the five points,
  // valley folds between them. The rivet and the points' beads are punched
  // discs pasted on top.
  const pivot = Offset(50, 70);
  Offset at(double deg, double r) {
    final a = deg * math.pi / 180;
    return pivot + Offset(math.cos(a), math.sin(a)) * r;
  }

  // Opened to 84 degrees, so the points stay inside the square (beads span
  // about 13..87) and the top bead stands level with the bishop's.
  const big = 52.0;
  const small = 40.0;
  const first = -132.0;
  const pitch = 21.0;
  final peaks = [for (var k = 0; k < 5; k++) at(first + k * pitch, big)];
  final valleys = [
    for (var k = 0; k < 4; k++) at(first + pitch / 2 + k * pitch, small),
  ];
  final start = at(first, 9);
  final end = at(first + 4 * pitch, 9);
  final fan = Path()..moveTo(start.dx, start.dy);
  for (var k = 0; k < 5; k++) {
    fan.lineTo(peaks[k].dx, peaks[k].dy);
    if (k < 4) fan.lineTo(valleys[k].dx, valleys[k].dy);
  }
  fan
    ..lineTo(end.dx, end.dy)
    ..arcToPoint(start, radius: const Radius.circular(9))
    ..close();
  final facets = <(Path, double)>[];
  for (var k = 0; k < 4; k++) {
    // Peak-to-valley facets slope away from the light.
    facets.add((
      _poly([
        pivot.dx,
        pivot.dy,
        peaks[k].dx,
        peaks[k].dy,
        valleys[k].dx,
        valleys[k].dy,
      ]),
      0.86,
    ));
  }
  final beads = _union([
    for (var k = 0; k < 5; k++)
      _circle(
        at(first + k * pitch, big - 1.5).dx,
        at(first + k * pitch, big - 1.5).dy,
        3.4,
      ),
  ]);
  final stand = _poly([36, 89, 64, 89, 57.5, 67, 42.5, 67]);
  return _Piece([
    _Layer(stand, tone: 0),
    _Layer(fan, tone: 1, creases: const [], facets: facets, height: 1.1),
    _Layer(
      _union([beads, _circle(pivot.dx, pivot.dy, 5.2)]),
      tone: 2,
      height: 1.0,
    ),
  ]);
}

_Piece _king() {
  // The queen's fan held up opens into points; the king's hangs down from
  // its rivet like a pleated mantle and stands on its hem. The cross is
  // pasted over the rivet.
  const pivot = Offset(50, 36);
  const hem = 89.0;
  const angles = [-28.0, -21.0, -14.0, -7.0, 0.0, 7.0, 14.0, 21.0, 28.0];
  Offset ray(double deg, double y) =>
      Offset(pivot.dx + (y - pivot.dy) * math.tan(deg * math.pi / 180), y);
  final edge = [
    for (var k = 0; k < angles.length; k++)
      ray(angles[k], k.isEven ? hem : hem - 2.6),
  ];
  final start = ray(angles.last, pivot.dy + 7);
  final end = ray(angles.first, pivot.dy + 7);
  final mantle = Path()..moveTo(start.dx, start.dy);
  for (final p in edge.reversed) {
    mantle.lineTo(p.dx, p.dy);
  }
  mantle
    ..lineTo(end.dx, end.dy)
    ..arcToPoint(start, radius: const Radius.circular(7.2))
    ..close();
  // Valley-to-mountain facets (left of each mountain fold) face the light.
  final facets = <(Path, double)>[
    for (var k = 1; k < edge.length; k += 2)
      (
        _poly([
          pivot.dx,
          pivot.dy,
          edge[k].dx,
          edge[k].dy,
          edge[k + 1].dx,
          edge[k + 1].dy,
        ]),
        0.84,
      ),
  ];
  final cross = _union([
    Path()..addRect(const Rect.fromLTRB(45, 5, 55, 36)),
    Path()..addRect(const Rect.fromLTRB(36, 11.5, 64, 21.5)),
  ]);
  return _Piece([
    _Layer(mantle, tone: 1, creases: const [], facets: facets),
    // A boss, wider than the cross's stem, that the mantle hangs from.
    _Layer(_circle(50, 36, 7.5), tone: 2, height: 1.0),
    _Layer(cross, tone: 2, height: 1.2),
  ]);
}

// ---------------------------------------------------------------- pieces

/// Level of detail from the device-pixel size of a square: one flat cut
/// with its fold below 26 px, layers from 26, fibres and lit ridges from 44.
int _lod(double px) => px >= 44 ? 2 : (px >= 26 ? 1 : 0);

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels.
void paintPaperPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final piece = _pieces[kindIndex];
  final tones = black ? PaperPieces.black : PaperPieces.white;
  final lod = _lod(pixelSize);
  final u = 100 / pixelSize; // glyph units per device pixel

  // The stack's shadow on the board: tight, down and to the right.
  final shift = Offset(math.max(2.0, u), math.max(2.8, u * 1.2));
  final shadow = Paint()..color = PaperPieces.boardShadow;
  if (lod > 0) shadow.maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1);
  c.drawPath(piece.silhouette.shift(shift), shadow);

  if (lod == 0) {
    _paintFlat(c, piece, black, u);
    return;
  }
  for (var i = 0; i < piece.layers.length; i++) {
    final layer = piece.layers[i];
    if (i > 0) {
      final step = const Offset(1.25, 1.75) * layer.height;
      final sh = Offset(math.max(step.dx, u), math.max(step.dy, u));
      c.save();
      c.clipPath(piece.below[i]);
      c.drawPath(
        layer.path.shift(sh),
        Paint()
          ..color =
              black
                  ? PaperPieces.blackInterShadow
                  : PaperPieces.whiteInterShadow
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            lod == 2 ? 0.9 : 0.5,
          ),
      );
      c.restore();
    }
    _paintLayer(c, layer, tones[layer.tone], black, lod, u);
  }
}

void _paintLayer(
  Canvas c,
  _Layer layer,
  Color tone,
  bool black,
  int lod,
  double u,
) {
  final fill = Paint()..isAntiAlias = true;
  c.drawPath(layer.path, fill..color = tone);
  c.save();
  c.clipPath(layer.path);
  for (final (region, mul) in layer.facets) {
    // Dark paper shows a fold less; push its pleats further apart.
    c.drawPath(
      region,
      fill..color = _scale(tone, black ? mul - (1 - mul) * 0.8 : mul),
    );
  }
  final shadeMul = black ? 0.70 : 0.885;
  for (final crease in layer.creases) {
    c.drawPath(
      crease.halfPlane(),
      fill..color = _scale(tone, 1 - (1 - shadeMul) * crease.amount),
    );
    if (lod == 2) {
      c.drawPath(
        crease.ridge(math.max(0.7, 0.9 * u)),
        fill..color = black ? const Color(0x22FFF1E6) : const Color(0x66FFFFFF),
      );
    }
  }
  if (lod == 2) _paintTooth(c, layer.path, black, u);
  c.restore();
  final (shaded, litWhite) = layer.edges(math.max(0.75, 1.0 * u));
  c.drawPath(
    shaded,
    fill..color = black ? const Color(0xB3000000) : const Color(0x473A2418),
  );
  // Black paper's cut edge is what keeps it off a madder tile: a thicker,
  // brighter lip than white paper needs.
  final lit = black ? layer.edges(math.max(1.0, 1.4 * u)).$2 : litWhite;
  c.drawPath(
    lit,
    fill..color = black ? const Color(0xB3A89C90) : const Color(0xE6FFFFFF),
  );
}

/// The tooth of the sheet: short fibres a shade off the paper, seeded by the
/// layer so every atlas build is identical.
void _paintTooth(Canvas c, Path layer, bool black, double u) {
  final b = layer.getBounds();
  final rng = math.Random((b.left * 31 + b.top * 17 + b.width * 7).round());
  final count = (b.width * b.height / 14).round();
  final stroke =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.35, 0.8 * u);
  for (var i = 0; i < count; i++) {
    final p = Offset(
      b.left + rng.nextDouble() * b.width,
      b.top + rng.nextDouble() * b.height,
    );
    final a = rng.nextDouble() * math.pi;
    final len = 1.0 + rng.nextDouble() * 2.6;
    final d = Offset(math.cos(a), math.sin(a)) * len;
    final dark = rng.nextBool();
    stroke.color =
        black
            ? (dark
                ? const Color(0x1F000000)
                : Color.fromRGBO(
                  255,
                  240,
                  226,
                  0.02 + rng.nextDouble() * 0.025,
                ))
            : (dark
                ? Color.fromRGBO(120, 92, 70, 0.02 + rng.nextDouble() * 0.022)
                : const Color(0x59FFFFFF));
    c.drawLine(p, p + d, stroke);
  }
}

/// Smallest sizes: one flat silhouette, the fold, and the lit edge that keeps
/// a black piece off a dark tile. No layer shadows; at 20 px they are mud.
void _paintFlat(Canvas c, _Piece piece, bool black, double u) {
  final tones = black ? PaperPieces.black : PaperPieces.white;
  final fill = Paint()..isAntiAlias = true;
  final body = piece.silhouette;
  c.drawPath(body, fill..color = tones[1]);
  c.save();
  c.clipPath(body);
  // The king's mantle is pleated, not folded once; at this size it reads
  // as the plain vertical fold every other piece shows.
  final creases = piece.layers.first.creases;
  for (final crease in creases.isEmpty ? const [_vertical] : creases) {
    c.drawPath(
      crease.halfPlane(),
      fill..color = _scale(tones[1], black ? 0.72 : 0.88),
    );
  }
  c.restore();
  final e = math.max(0.75, 1.0 * u);
  if (black) {
    c.drawPath(
      _minus(body, body.shift(Offset(e, e))),
      fill..color = const Color(0xC0A89C90),
    );
  } else {
    c.drawPath(
      _minus(body, body.shift(Offset(-e, -e))),
      fill..color = const Color(0x4D3A2418),
    );
  }
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: 64 paper tiles pasted
/// edge to edge on a card. Each tile was folded once corner to corner and
/// opened, so it carries a soft crease from its lower-left to its upper-right
/// corner, and has the fibres of real paper. Baked once per size.
void paintPaperSurface(Canvas c, double side, PaperColors colors) {
  final sq = side / 8;
  final rng = math.Random(11);
  // Which way each tile was folded. Its own seed, so the pattern is the same
  // at every board size.
  final folds = math.Random(29);
  c.drawRect(Rect.fromLTWH(0, 0, side, side), Paint()..color = colors.backing);
  final tooth = _Tooth.of(colors);
  // On feed-card squares the tooth would read as scratches: let it go.
  final toothAlpha = _smooth(24, 70, sq);
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + rank).isOdd;
      final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
      final jitter = 1 + (rng.nextDouble() - .5) * 0.04;
      _paintTile(
        c,
        r,
        _scale(colors.tile(light), jitter),
        light,
        colors,
        tooth,
        toothAlpha,
        rng,
        rising: folds.nextBool(),
      );
    }
  }
}

void _paintTile(
  Canvas c,
  Rect r,
  Color base,
  bool light,
  PaperColors colors,
  Image tooth,
  double toothAlpha,
  math.Random rng, {
  required bool rising,
}) {
  c.drawRect(r, Paint()..color = base);
  if (rising) {
    // Folded lower-left to upper-right: the upper facet faces the light,
    // the lower one turns away.
    final upper =
        Path()
          ..moveTo(r.left, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.left, r.bottom)
          ..close();
    final lower =
        Path()
          ..moveTo(r.right, r.top)
          ..lineTo(r.right, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..close();
    c.drawPath(upper, Paint()..color = _scale(base, 1.028));
    c.drawPath(lower, Paint()..color = _scale(base, 0.968));
  }
  // Folded upper-left to lower-right, the crease points at the light and
  // both facets take it equally: only the ridge shows.
  if (toothAlpha > 0) {
    // One fibre texture for every tile, shifted so neighbours differ. Fibre
    // lengths are physical (device pixels), so a small board has the same
    // tooth as a large one.
    final shift = Float64List.fromList([
      1, 0, 0, 0, //
      0, 1, 0, 0,
      0, 0, 1, 0,
      rng.nextDouble() * _Tooth.size, rng.nextDouble() * _Tooth.size, 0, 1,
    ]);
    c.drawRect(
      r,
      Paint()
        ..shader = ImageShader(
          tooth,
          TileMode.repeated,
          TileMode.repeated,
          shift,
        )
        ..color = Color.fromRGBO(0, 0, 0, toothAlpha),
    );
  }
  final sq = r.width;
  // The crease ridge: a lit hairline on the upper facet's side.
  if (sq >= 40) {
    const w = 1.1;
    c.drawPath(
      rising
          ? (Path()
            ..moveTo(r.left, r.bottom)
            ..lineTo(r.right, r.top)
            ..lineTo(r.right - w, r.top)
            ..lineTo(r.left, r.bottom - w)
            ..close())
          : (Path()
            ..moveTo(r.left, r.top)
            ..lineTo(r.right, r.bottom)
            ..lineTo(r.right - w, r.bottom)
            ..lineTo(r.left, r.top + w)
            ..close()),
      Paint()
        ..color = _alpha(
          colors.fibre,
          (light ? 0.18 : 0.09) * (rising ? 1 : 0.55),
        ),
    );
  }
  // Cut edges of the tile: one device pixel of paper thickness.
  if (sq >= 24) {
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, r.width, 1),
      Paint()..color = _alpha(colors.fibre, 0.12),
    );
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, 1, r.height),
      Paint()..color = _alpha(colors.fibre, 0.08),
    );
    c.drawRect(
      Rect.fromLTWH(r.left, r.bottom - 1, r.width, 1),
      Paint()..color = _alpha(colors.shade, 0.16),
    );
    c.drawRect(
      Rect.fromLTWH(r.right - 1, r.top, 1, r.height),
      Paint()..color = _alpha(colors.shade, 0.12),
    );
  }
}

/// A square of paper fibres, repeated across the board's tiles.
abstract final class _Tooth {
  static const double size = 192;
  static final LinkedHashMap<String, Image> _images = LinkedHashMap();

  static Image of(PaperColors colors) {
    final key = '${colors.fibre.toARGB32()}-${colors.shade.toARGB32()}';
    final hit = _images[key];
    if (hit != null) return hit;
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rng = math.Random(23);
    final count = (size * size / 55).round();
    final paint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final p = Offset(rng.nextDouble() * size, rng.nextDouble() * size);
      final a = rng.nextDouble() * math.pi * 2;
      final len = 1.5 + rng.nextDouble() * 4.5;
      final d = Offset(math.cos(a), math.sin(a)) * len;
      final bend = Offset(-d.dy, d.dx) * (rng.nextDouble() - .5) * 0.6;
      final alpha = 0.03 + rng.nextDouble() * 0.045;
      paint
        ..strokeWidth = 0.6 + rng.nextDouble() * 0.6
        ..color =
            rng.nextDouble() < 0.5
                ? _alpha(colors.fibre, alpha * 1.6)
                : _alpha(colors.shade, alpha * 1.4);
      // Wrapped copies, so the texture tiles without seams.
      for (final wrap in const [
        Offset.zero,
        Offset(-size, 0),
        Offset(0, -size),
      ]) {
        final q = p + wrap;
        c.drawPath(
          Path()
            ..moveTo(q.dx, q.dy)
            ..quadraticBezierTo(
              q.dx + d.dx / 2 + bend.dx,
              q.dy + d.dy / 2 + bend.dy,
              q.dx + d.dx,
              q.dy + d.dy,
            ),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.toInt(), size.toInt());
    picture.dispose();
    _images[key] = image;
    if (_images.length > 4) _images.remove(_images.keys.first);
    return image;
  }
}

// ---------------------------------------------------------------- marks

/// Leg of the turned corner, as a share of the square. Feed-card squares get
/// a larger corner so the last move still reads at 20 device pixels. The
/// folded flap reaches (1 - leg) of the way in, so it stays clear of the
/// pieces' upper-right points (only a rook's merlon corner touches it).
double _dogEarLeg(double devSq) => devSq < 56 ? 0.32 : 0.28;

/// The last move's mark on its destination: the tile's upper-right corner
/// turned down like a page, its pale reverse up, the card showing where it
/// was. [phi] runs 0 (flat) to 1 (folded down flat). [px] is one device
/// pixel in the canvas's units.
void paintDogEar(
  Canvas c,
  Rect r,
  PaperColors colors,
  bool lightTile,
  double phi,
  double px,
) {
  if (phi <= 0) return;
  final leg = r.width * _dogEarLeg(r.width / px);
  final a = Offset(r.right - leg, r.top);
  final b = Offset(r.right, r.top + leg);
  final corner = r.topRight;
  final foot = Offset.lerp(a, b, 0.5)!;
  final k = math.cos(phi * math.pi);
  final tip = foot + (corner - foot) * k;
  final rise = math.sin(phi * math.pi); // height of the flap off the tile

  final hole =
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(b.dx, b.dy)
        ..close();
  c.drawPath(hole, Paint()..color = colors.backing);
  // The tile's cut edge along the fold throws a sliver of shade into the hole.
  c.save();
  c.clipPath(hole);
  c.drawLine(
    a + Offset(px * 1.2, px * 1.6),
    b + Offset(px * 1.2, px * 1.6),
    Paint()
      ..strokeWidth = px * 2.2
      ..color = const Color(0x8C000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, px * 1.2),
  );
  c.restore();

  final flap =
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(b.dx, b.dy)
        ..close();
  // Shadow of the flap: long while it stands, tight once it lies down.
  final off =
      const Offset(1.0, 1.4) * px +
      const Offset(0.5, 0.8) * (rise * leg * 0.35);
  c.save();
  c.clipRect(r);
  c.drawPath(
    flap.shift(off),
    Paint()
      ..color = _alpha(colors.shade, 0.42 - 0.12 * rise)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, px * (1.0 + 2.5 * rise)),
  );
  c.restore();
  final face =
      k > 0
          // Still showing its front, turning away from the light.
          ? _scale(colors.tile(lightTile), 0.78 + 0.22 * k)
          : _scale(colors.reverse(lightTile), 0.9 + 0.1 * (-k));
  c.drawPath(flap, Paint()..color = face);
  // The fold: a bright lip along the bend.
  c.drawLine(
    a,
    b,
    Paint()
      ..strokeWidth = px * 1.2
      ..color = _alpha(colors.fibre, 0.4 * (1 - k.abs() * 0.3)),
  );
}

/// The last move's mark on its origin: the corner was turned and folded
/// back, leaving a crease across it and slightly brighter, broken fibres.
void paintCreaseScar(Canvas c, Rect r, PaperColors colors, double px) {
  final leg = r.width * _dogEarLeg(r.width / px);
  final a = Offset(r.right - leg, r.top);
  final b = Offset(r.right, r.top + leg);
  final corner =
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(r.right, r.top)
        ..lineTo(b.dx, b.dy)
        ..close();
  if (r.width / px < 40) {
    // On feed-card squares two one-pixel creases read as a scratch: show
    // the corner as turned back instead, a shaded wedge with no hairline.
    c.drawPath(corner, Paint()..color = _alpha(colors.shade, 0.22));
    return;
  }
  c.drawPath(corner, Paint()..color = _alpha(colors.fibre, 0.1));
  final n = Offset(px, px) * 0.75;
  c.drawLine(
    a + n,
    b + n,
    Paint()
      ..strokeWidth = px * 1.1
      ..color = _alpha(colors.shade, 0.42),
  );
  c.drawLine(
    a - n,
    b - n,
    Paint()
      ..strokeWidth = px * 1.0
      ..color = _alpha(colors.fibre, 0.38),
  );
}

/// The flap angle a check's cut tile rests at.
const double paperCutRest = 1.05;

/// Check: the king's tile has been cut corner to corner in an X and its four
/// flaps stand up on their hinges (the tile edges), opening a dark star of
/// card under the king. [theta] is the flap angle in radians; 0 is flat.
void paintCutTile(
  Canvas c,
  Rect r,
  PaperColors colors,
  bool lightTile,
  double theta,
  double px,
) {
  if (theta <= 0) return;
  final mid = r.center;
  final open = 1 - math.cos(theta); // how far each tip has swung to its hinge
  final rise = math.sin(theta); // how high the tips stand off the card
  Offset tip(Offset hingeMid) => mid + (hingeMid - mid) * open;
  Path tri(Offset a, Offset b, Offset c) =>
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close();
  final base = colors.tile(lightTile);
  // Hinged at the top and left, a flap tilts away from the upper-left light;
  // hinged at the bottom and right it turns toward it.
  final corners = [
    (r.topLeft, r.topRight, tip(r.topCenter), 0.74),
    (r.topRight, r.bottomRight, tip(r.centerRight), 1.12),
    (r.bottomRight, r.bottomLeft, tip(r.bottomCenter), 1.16),
    (r.bottomLeft, r.topLeft, tip(r.centerLeft), 0.80),
  ];
  c.save();
  c.clipRect(r);
  c.drawRect(r, Paint()..color = colors.backing);
  final reach =
      const Offset(0.55, 0.8) * (rise * r.width * 0.09) + Offset(px, px);
  for (final (a, b, t, _) in corners) {
    c.drawPath(
      tri(a, b, t).shift(reach),
      Paint()
        ..color = const Color(0xA6000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, px * (1 + 2.5 * rise)),
    );
  }
  for (final (a, b, t, light) in corners) {
    c.drawPath(
      tri(a, b, t),
      Paint()..color = _scale(base, 1 + (light - 1) * rise),
    );
  }
  // Lit lips on the cut edges of the two flaps that face the light.
  final lip =
      Paint()
        ..strokeWidth = px * 1.2
        ..strokeCap = StrokeCap.round
        ..color = _alpha(colors.fibre, 0.5 * rise);
  for (final (a, b, t, light) in corners) {
    if (light < 1) continue;
    c.drawLine(a, t, lip);
    c.drawLine(b, t, lip);
  }
  c.restore();
}
