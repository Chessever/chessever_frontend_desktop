// Kirigami concept art: pieces cut from two or three layers of paper, a board
// of pasted paper tiles, and paper-physics effects. Prototype only; nothing
// under lib/ depends on it. Rendered by kirigami_concept_test.dart.
//
// Every piece lives in a 100 x 100 box, base at y = 89, light from the upper
// left. A piece is a stack of flat cut layers; each layer above casts a
// tight down-right shadow onto the layers under it, and the whole stack casts
// one onto the board. Symmetric layers were cut on a fold, so each carries a
// vertical crease: the left half faces the light, the right half turns away.
import 'dart:math' as math;
import 'dart:ui';

// ---------------------------------------------------------------- palette

abstract final class KPaper {
  /// Chipboard the tiles are pasted on; seen only where a tile is turned or
  /// cut. A mid tone, so black and white pieces both stand clear of it.
  static const backing = Color(0xFF5A4639);

  /// Two papers from one red-earth family: a fired-clay sheet and a madder
  /// sheet. Both reverse sides are paler (single-sided dyed paper).
  static const lightTile = Color(0xFFC08262);
  static const darkTile = Color(0xFF7A3C2F);
  static const lightReverse = Color(0xFFD9B29A);
  static const darkReverse = Color(0xFFA56D5C);

  /// Piece papers, back layer to front layer.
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
  static const whiteReverse = Color(0xFFE6E2DA);
  static const blackReverse = Color(0xFF4C4640);

  /// Shadow a white layer casts onto the white layer under it: warm, not grey.
  static const whiteInterShadow = Color(0x4D5A3A28);
  static const blackInterShadow = Color(0x99000000);

  /// Shadow a piece casts onto the board, tinted to the red-earth paper.
  static const boardShadow = Color(0x6B2A0A04);
}

Color kScale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

double kSmooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double kEaseInOut(double t) {
  t = t.clamp(0.0, 1.0);
  return t < .5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;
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
final class KCrease {
  const KCrease(this.a, this.b, this.shade, {this.amount = 1});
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

const _vertical = KCrease(Offset(50, 0), Offset(50, 100), Offset(1, 0));

/// One flat cut layer.
final class KLayer {
  KLayer(
    this.path, {
    this.tone = 1,
    this.creases = const [_vertical],
    this.height = 1,
    this.facets = const [],
  });
  final Path path;

  /// 0 back paper, 1 middle, 2 front.
  final int tone;
  final List<KCrease> creases;

  /// Height above the layer under it, in shadow steps.
  final double height;

  /// Extra facets (accordion pleats): region and brightness multiplier.
  final List<(Path, double)> facets;
}

final class KPiece {
  KPiece(this.layers, {this.crownPivot});
  final List<KLayer> layers;

  /// Pivot the top layer lifts and flutters around (kings).
  final Offset? crownPivot;

  late final Path silhouette = _union(layers.map((l) => l.path));
  late final Path bodyWithoutCrown = _union(
    layers.take(layers.length - 1).map((l) => l.path),
  );
  late final List<Path> below = [
    for (var i = 0; i < layers.length; i++)
      _union(layers.take(i).map((l) => l.path)),
  ];
}

/// Pawn, knight, bishop, rook, queen, king.
final List<KPiece> kPieces = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];

KPiece _pawn() {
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
  return KPiece([
    KLayer(tent, tone: 0),
    KLayer(_circle(50, 43, 13), tone: 2, height: 1.2),
  ]);
}

KPiece _knight() {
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
  return KPiece([
    KLayer(
      neck,
      tone: 0,
      creases: const [KCrease(Offset(62, 22), Offset(50, 89), Offset(1, -0.1))],
    ),
    KLayer(
      head,
      tone: 1,
      height: 1.1,
      creases: const [
        KCrease(Offset(58, 19), Offset(19, 53), Offset(0.7, 0.8), amount: 0.9),
      ],
    ),
    KLayer(
      mane,
      tone: 2,
      height: 1.0,
      creases: const [
        KCrease(Offset(61, 22), Offset(74.5, 72), Offset(1, -0.25)),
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

KPiece _bishop() {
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
  return KPiece([
    KLayer(_minus(leaf, slit), tone: 0),
    KLayer(_poly([31.5, 69.5, 68.5, 69.5, 66, 76.5, 34, 76.5]), tone: 1),
    KLayer(_circle(50, 21, 5.6), tone: 2, height: 1.1),
  ]);
}

KPiece _rook() {
  final slab = _poly([
    25, 89, 75, 89, 72, 40, 72, 22, 62, 22, 62, 30.5, 56, 30.5, 56, 22, //
    44, 22, 44, 30.5, 38, 30.5, 38, 22, 28, 22, 28, 40,
  ]);
  final slot =
      Path()..addRRect(
        RRect.fromLTRBR(46.5, 53, 53.5, 73, const Radius.circular(3.5)),
      );
  return KPiece([
    KLayer(_minus(slab, slot), tone: 0),
    KLayer(
      _poly([24.5, 38, 75.5, 38, 75.5, 46.5, 24.5, 46.5]),
      tone: 2,
      height: 1.1,
    ),
  ]);
}

KPiece _queen() {
  // A pleated fan on a stand: mountain folds run out to the five points,
  // valley folds between them. The rivet and the points' beads are punched
  // discs pasted on top.
  const pivot = Offset(50, 75);
  Offset at(double deg, double r) {
    final a = deg * math.pi / 180;
    return pivot + Offset(math.cos(a), math.sin(a)) * r;
  }

  const big = 57.0;
  const small = 44.0;
  final peaks = [for (var k = 0; k < 5; k++) at(-138 + k * 24, big)];
  final valleys = [for (var k = 0; k < 4; k++) at(-126 + k * 24, small)];
  final start = at(-138, 9);
  final end = at(-42, 9);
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
        at(-138 + k * 24, big - 1.5).dx,
        at(-138 + k * 24, big - 1.5).dy,
        3.7,
      ),
  ]);
  final stand = _poly([35, 89, 65, 89, 57.5, 72, 42.5, 72]);
  return KPiece([
    KLayer(stand, tone: 0),
    KLayer(fan, tone: 1, creases: const [], facets: facets, height: 1.1),
    KLayer(_union([beads, _circle(50, 75, 5.2)]), tone: 2, height: 1.0),
  ]);
}

KPiece _king() {
  // The queen's fan held up opens into points; the king's hangs down from
  // its rivet like a pleated mantle and stands on its hem. The cross is
  // pasted over the rivet.
  const pivot = Offset(50, 36);
  const hem = 89.0;
  const angles = [-24.0, -18.0, -12.0, -6.0, 0.0, 6.0, 12.0, 18.0, 24.0];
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
    Path()..addRect(const Rect.fromLTRB(45.4, 5, 54.6, 36)),
    Path()..addRect(const Rect.fromLTRB(37, 12.5, 63, 21.5)),
  ]);
  return KPiece([
    KLayer(mantle, tone: 1, creases: const [], facets: facets),
    KLayer(_circle(50, 36, 6.0), tone: 2, height: 1.0),
    KLayer(cross, tone: 2, height: 1.2),
  ], crownPivot: const Offset(50, 35));
}

// ---------------------------------------------------------------- pieces

/// Level of detail from the device-pixel size of a square.
int kLod(double px) => px >= 44 ? 2 : (px >= 26 ? 1 : 0);

/// Paints [piece] into the 0..100 box (the caller scales). [px] is the square
/// in device pixels.
///
/// [lift] raises the whole stack (move in flight): its shadow on the board
/// lengthens and softens and its layers part. [crownLift] / [crownRot] raise
/// and turn only the top layer (check).
void kPaintPiece(
  Canvas c,
  KPiece piece,
  bool black,
  double px, {
  double lift = 0,
  double crownLift = 0,
  double crownRot = 0,
  bool boardShadow = true,
}) {
  final tones = black ? KPaper.black : KPaper.white;
  final lod = kLod(px);
  final u = 100 / px; // glyph units per device pixel
  final crownLoose =
      piece.crownPivot != null && (crownLift > 0 || crownRot != 0);

  if (boardShadow) {
    final off = const Offset(2.0, 2.8) * (1 + 3.2 * lift);
    final minOff = Offset(u, u * 1.2);
    final shift = Offset(
      math.max(off.dx, minOff.dx),
      math.max(off.dy, minOff.dy),
    );
    final paint =
        Paint()
          ..color = KPaper.boardShadow.withValues(
            alpha: KPaper.boardShadow.a * (1 - .32 * lift),
          );
    if (lod > 0) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, 1.1 + 2.4 * lift);
    }
    c.drawPath(
      (crownLoose ? piece.bodyWithoutCrown : piece.silhouette).shift(shift),
      paint,
    );
  }

  if (lod == 0) {
    _paintFlat(c, piece, black, u);
    if (crownLoose) {
      _paintCrown(c, piece, black, px, crownLift, crownRot);
    }
    return;
  }

  final n = piece.layers.length;
  for (var i = 0; i < n; i++) {
    final layer = piece.layers[i];
    if (crownLoose && i == n - 1) break;
    if (i > 0) {
      final step = const Offset(1.25, 1.75) * layer.height * (1 + 1.6 * lift);
      final sh = Offset(math.max(step.dx, u), math.max(step.dy, u));
      c.save();
      c.clipPath(piece.below[i]);
      c.drawPath(
        layer.path.shift(sh),
        Paint()
          ..color = black ? KPaper.blackInterShadow : KPaper.whiteInterShadow
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            lod == 2 ? 0.9 + 0.8 * lift : 0.5,
          ),
      );
      c.restore();
    }
    _paintLayer(c, layer, tones[layer.tone], black, lod, u);
  }
  if (crownLoose) {
    _paintCrown(c, piece, black, px, crownLift, crownRot);
  }
}

void _paintLayer(
  Canvas c,
  KLayer layer,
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
      fill..color = kScale(tone, black ? mul - (1 - mul) * 0.8 : mul),
    );
  }
  final shadeMul = black ? 0.70 : 0.885;
  for (final crease in layer.creases) {
    c.drawPath(
      crease.halfPlane(),
      fill..color = kScale(tone, 1 - (1 - shadeMul) * crease.amount),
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
  // Cut edges: paper thickness lit on the upper left, in shade lower right.
  final e = math.max(0.75, 1.0 * u);
  c.drawPath(
    _minus(layer.path, layer.path.shift(Offset(-e, -e))),
    fill..color = black ? const Color(0xB3000000) : const Color(0x473A2418),
  );
  c.drawPath(
    _minus(layer.path, layer.path.shift(Offset(e, e))),
    fill..color = black ? const Color(0x8C9A8E82) : const Color(0xE6FFFFFF),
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
void _paintFlat(Canvas c, KPiece piece, bool black, double u) {
  final tones = black ? KPaper.black : KPaper.white;
  final fill = Paint()..isAntiAlias = true;
  final body = piece.silhouette;
  c.drawPath(body, fill..color = tones[1]);
  c.save();
  c.clipPath(body);
  final main = piece.layers.first.creases;
  for (final crease in main) {
    c.drawPath(
      crease.halfPlane(),
      fill..color = kScale(tones[1], black ? 0.72 : 0.88),
    );
  }
  c.restore();
  final e = math.max(0.75, 1.0 * u);
  if (black) {
    c.drawPath(
      _minus(body, body.shift(Offset(e, e))),
      fill..color = const Color(0xA6A0948A),
    );
  } else {
    c.drawPath(
      _minus(body, body.shift(Offset(-e, -e))),
      fill..color = const Color(0x4D3A2418),
    );
  }
}

void _paintCrown(
  Canvas c,
  KPiece piece,
  bool black,
  double px,
  double crownLift,
  double crownRot,
) {
  final lod = kLod(px);
  final u = 100 / px;
  final top = piece.layers.last;
  final pivot = piece.crownPivot!;
  final tones = black ? KPaper.black : KPaper.white;
  void place() {
    c.translate(pivot.dx, pivot.dy - 3.5 * crownLift);
    c.rotate(crownRot);
    c.translate(-pivot.dx, -pivot.dy);
  }

  // Its shadow falls on the body and, once it rises, past it onto the board.
  final step = const Offset(1.25, 1.75) * top.height * (1 + 5.5 * crownLift);
  c.save();
  c.translate(step.dx, step.dy + 3.5 * crownLift);
  place();
  c.drawPath(
    top.path,
    Paint()
      ..color = KPaper.boardShadow.withValues(alpha: 0.55 - 0.15 * crownLift)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.9 + 1.6 * crownLift),
  );
  c.restore();
  c.save();
  place();
  if (lod == 0) {
    c.drawPath(top.path, Paint()..color = tones[2]);
  } else {
    _paintLayer(c, top, tones[top.tone], black, lod, u);
  }
  c.restore();
}

/// A piece folding shut on its vertical crease: 0 open, 1 the right half
/// laid flat on the left with its plain reverse up.
void kPaintPieceFolded(
  Canvas c,
  KPiece piece,
  bool black,
  double px,
  double fold, {
  bool boardShadow = true,
}) {
  final k = math.cos(fold * math.pi);
  const axis = 50.0;
  final leftClip = const Rect.fromLTRB(-60, -60, axis, 160);
  final rightClip = const Rect.fromLTRB(axis, -60, 160, 160);
  final u = 100 / px;

  void squeeze(double sx) {
    c.translate(axis, 0);
    c.scale(sx, 1);
    c.translate(-axis, 0);
  }

  if (boardShadow) {
    final shadow =
        Paint()
          ..color = KPaper.boardShadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.3);
    c.save();
    c.clipRect(leftClip.shift(const Offset(2, 0)));
    c.drawPath(piece.silhouette.shift(const Offset(2, 2.8)), shadow);
    c.restore();
    // The turning half throws a longer shadow while it stands off the paper.
    final rise = math.sin(fold * math.pi);
    c.save();
    c.translate(2 + 3 * rise, 2.8 + 4 * rise);
    squeeze(k.abs() < 0.02 ? 0.02 * (k.isNegative ? -1 : 1) : k);
    c.clipRect(rightClip);
    c.drawPath(
      piece.silhouette,
      shadow..color = KPaper.boardShadow.withValues(alpha: 0.42 - 0.12 * rise),
    );
    c.restore();
  }

  c.save();
  c.clipRect(leftClip);
  kPaintPiece(c, piece, black, px, boardShadow: false);
  c.restore();

  c.save();
  if (k >= 0) {
    squeeze(math.max(k, 0.015));
    c.clipRect(rightClip);
    kPaintPiece(c, piece, black, px, boardShadow: false);
    // Turning away from the light as it closes.
    c.drawPath(
      piece.silhouette,
      Paint()..color = Color.fromRGBO(0, 0, 0, (1 - k) * (black ? 0.35 : 0.22)),
    );
  } else {
    squeeze(k); // negative: mirrored over the left half
    c.clipRect(rightClip);
    final back = black ? KPaper.blackReverse : KPaper.whiteReverse;
    final face = kScale(back, 0.86 + 0.14 * (-k));
    c.drawPath(piece.silhouette, Paint()..color = face);
    final e = math.max(0.75, u);
    c.drawPath(
      _minus(piece.silhouette, piece.silhouette.shift(Offset(-e, -e))),
      Paint()
        ..color = black ? const Color(0xB3000000) : const Color(0x3D3A2418),
    );
    // The fold itself: a bright spine where the paper bends.
    c.clipPath(piece.silhouette);
    c.drawRect(
      Rect.fromLTRB(axis - 0.2, -60, axis + math.max(0.9, 1.1 * u), 160),
      Paint()
        ..color = black ? const Color(0x55E8DCD0) : const Color(0x99FFFFFF),
    );
  }
  c.restore();
}

// ---------------------------------------------------------------- board

/// The board surface: 64 paper tiles pasted edge to edge on a dark card.
/// Each tile was folded once corner to corner and opened, so it carries a
/// soft mountain crease from its lower-left to its upper-right corner, and
/// has the fibres of real paper. Baked once per size; nothing here animates.
void kPaintBoardSurface(Canvas c, double sq, double dpr, {int seed = 11}) {
  final rng = math.Random(seed);
  final devSq = sq * dpr;
  c.drawRect(
    Rect.fromLTWH(0, 0, sq * 8, sq * 8),
    Paint()..color = KPaper.backing,
  );
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + rank).isOdd;
      final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
      final base = light ? KPaper.lightTile : KPaper.darkTile;
      final jitter = 1 + (rng.nextDouble() - .5) * 0.04;
      _paintTile(c, r, kScale(base, jitter), light, devSq, dpr, rng);
    }
  }
}

void _paintTile(
  Canvas c,
  Rect r,
  Color base,
  bool light,
  double devSq,
  double dpr,
  math.Random rng,
) {
  final fill = Paint()..isAntiAlias = false;
  // Facets either side of the corner-to-corner crease.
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
  c.drawRect(r, fill..color = base);
  c.drawPath(upper, Paint()..color = kScale(base, 1.028));
  c.drawPath(lower, Paint()..color = kScale(base, 0.968));
  c.save();
  c.clipRect(r);
  // Fibres: short, slightly bent strands lighter and darker than the sheet.
  // Their length is physical (device pixels), not a fraction of the square,
  // so a small board has the same tooth as a large one.
  final count = (devSq * devSq / 55).round();
  final px = 1 / dpr;
  for (var i = 0; i < count; i++) {
    final p = Offset(
      r.left + rng.nextDouble() * r.width,
      r.top + rng.nextDouble() * r.height,
    );
    final a = rng.nextDouble() * math.pi * 2;
    final len = (1.5 + rng.nextDouble() * 4.5) * px;
    final d = Offset(math.cos(a), math.sin(a)) * len;
    final bend = Offset(-d.dy, d.dx) * (rng.nextDouble() - .5) * 0.6;
    final lightFibre = rng.nextDouble() < 0.5;
    // On feed-card squares the tooth would read as scratches: let it go.
    final alpha = (0.03 + rng.nextDouble() * 0.045) * kSmooth(24, 70, devSq);
    c.drawPath(
      Path()
        ..moveTo(p.dx, p.dy)
        ..quadraticBezierTo(
          p.dx + d.dx / 2 + bend.dx,
          p.dy + d.dy / 2 + bend.dy,
          p.dx + d.dx,
          p.dy + d.dy,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = px * (0.6 + rng.nextDouble() * 0.6)
        ..strokeCap = StrokeCap.round
        ..color =
            lightFibre
                ? Color.fromRGBO(255, 238, 222, alpha)
                : Color.fromRGBO(50, 14, 6, alpha),
    );
  }
  // The crease ridge: a lit hairline on the upper facet's side.
  if (devSq >= 40) {
    final w = px * 1.1;
    c.drawPath(
      Path()
        ..moveTo(r.left, r.bottom)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right - w, r.top)
        ..lineTo(r.left, r.bottom - w)
        ..close(),
      Paint()..color = Color.fromRGBO(255, 236, 220, light ? 0.13 : 0.07),
    );
  }
  // Cut edges of the tile: one device pixel of paper thickness.
  if (devSq >= 24) {
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, r.width, px),
      Paint()..color = const Color.fromRGBO(255, 236, 220, 0.10),
    );
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, px, r.height),
      Paint()..color = const Color.fromRGBO(255, 236, 220, 0.07),
    );
    c.drawRect(
      Rect.fromLTWH(r.left, r.bottom - px, r.width, px),
      Paint()..color = const Color.fromRGBO(30, 8, 3, 0.16),
    );
    c.drawRect(
      Rect.fromLTWH(r.right - px, r.top, px, r.height),
      Paint()..color = const Color.fromRGBO(30, 8, 3, 0.12),
    );
  }
  c.restore();
}

/// Leg of the turned corner, as a fraction of the square. Feed-card squares
/// get a larger corner so the last move still reads at 20 device pixels.
double kDogEarLeg(double devSq) => devSq < 56 ? 0.43 : 0.36;

/// The last move's mark: the tile's upper-right corner turned down like a
/// page, its pale reverse up, the dark card showing where it was.
/// [phi] runs 0 (flat) to 1 (folded down flat).
void kPaintDogEar(Canvas c, Rect r, bool lightTile, double phi, double dpr) {
  if (phi <= 0) return;
  final px = 1 / dpr;
  final leg = r.width * kDogEarLeg(r.width * dpr);
  final a = Offset(r.right - leg, r.top);
  final b = Offset(r.right, r.top + leg);
  final corner = r.topRight;
  final foot = Offset.lerp(a, b, 0.5)!;
  final k = math.cos(phi * math.pi);
  final tip = foot + (corner - foot) * k;
  final rise = math.sin(phi * math.pi); // height of the flap off the tile
  final tile = lightTile ? KPaper.lightTile : KPaper.darkTile;
  final reverse = lightTile ? KPaper.lightReverse : KPaper.darkReverse;

  final hole =
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(b.dx, b.dy)
        ..close();
  c.drawPath(hole, Paint()..color = KPaper.backing);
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
      ..color = Color.fromRGBO(28, 6, 2, 0.42 - 0.12 * rise)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, px * (1.0 + 2.5 * rise)),
  );
  c.restore();
  final face =
      k > 0
          ? kScale(
            tile,
            0.78 + 0.22 * k,
          ) // still showing its front, turning dark
          : kScale(reverse, 0.9 + 0.1 * (-k));
  c.drawPath(flap, Paint()..color = face);
  // The fold: a bright lip along the bend.
  c.drawLine(
    a,
    b,
    Paint()
      ..strokeWidth = px * 1.2
      ..color = Color.fromRGBO(255, 244, 234, 0.35 * (1 - k.abs() * 0.3)),
  );
}

/// What a turned corner leaves once it is folded back flat: a hairline
/// crease across the corner and slightly brighter, broken fibres beyond it.
void kPaintCreaseScar(Canvas c, Rect r, double strength, double dpr) {
  if (strength <= 0) return;
  final px = 1 / dpr;
  final leg = r.width * kDogEarLeg(r.width * dpr);
  final a = Offset(r.right - leg, r.top);
  final b = Offset(r.right, r.top + leg);
  final corner =
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(r.right, r.top)
        ..lineTo(b.dx, b.dy)
        ..close();
  c.drawPath(
    corner,
    Paint()..color = Color.fromRGBO(255, 238, 224, 0.075 * strength),
  );
  final n = Offset(px, px) * 0.75;
  c.drawLine(
    a + n,
    b + n,
    Paint()
      ..strokeWidth = px * 1.1
      ..color = Color.fromRGBO(35, 8, 3, 0.36 * strength),
  );
  c.drawLine(
    a - n,
    b - n,
    Paint()
      ..strokeWidth = px * 1.0
      ..color = Color.fromRGBO(255, 240, 228, 0.30 * strength),
  );
}

/// Check: the king's tile has been cut corner to corner in an X and its four
/// flaps stand up on their hinges (the tile edges), opening a dark star of
/// card under the king. [theta] is the flap angle in radians; 0 is flat.
void kPaintCutTile(Canvas c, Rect r, bool lightTile, double theta, double dpr) {
  if (theta <= 0) return;
  final px = 1 / dpr;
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
  final base = lightTile ? KPaper.lightTile : KPaper.darkTile;
  // Hinged at the top and left, a flap tilts away from the upper-left light;
  // hinged at the bottom and right it turns toward it.
  final corners = [
    (r.topLeft, r.topRight, tip(r.topCenter), 0.74),
    (r.topRight, r.bottomRight, tip(r.centerRight), 1.12),
    (r.bottomRight, r.bottomLeft, tip(r.bottomCenter), 1.16),
    (r.bottomLeft, r.topLeft, tip(r.centerLeft), 0.80),
  ];
  final flaps = [for (final (a, b, t, l) in corners) (tri(a, b, t), l)];
  c.save();
  c.clipRect(r);
  c.drawRect(r, Paint()..color = KPaper.backing);
  final reach =
      const Offset(0.55, 0.8) * (rise * r.width * 0.09) + Offset(px, px);
  for (final (flap, _) in flaps) {
    c.drawPath(
      flap.shift(reach),
      Paint()
        ..color = const Color(0xA6000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, px * (1 + 2.5 * rise)),
    );
  }
  final rng = math.Random(5);
  for (final (flap, light) in flaps) {
    final tone = kScale(base, 1 + (light - 1) * rise);
    c.drawPath(flap, Paint()..color = tone);
    c.save();
    c.clipPath(flap);
    final count = (r.width * r.width * dpr * dpr / 110).round();
    for (var i = 0; i < count; i++) {
      final p = Offset(
        r.left + rng.nextDouble() * r.width,
        r.top + rng.nextDouble() * r.height,
      );
      final a = rng.nextDouble() * math.pi;
      final d =
          Offset(math.cos(a), math.sin(a)) * (1.5 + rng.nextDouble() * 4) * px;
      c.drawLine(
        p,
        p + d,
        Paint()
          ..strokeWidth = px * 0.8
          ..color =
              rng.nextBool()
                  ? const Color(0x12FFEEDD)
                  : const Color(0x14320E06),
      );
    }
    c.restore();
  }
  // Lit lips on the cut edges of the two flaps that face the light.
  final lip =
      Paint()
        ..strokeWidth = px * 1.2
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(255, 238, 224, 0.45 * rise);
  for (final (a, b, t, light) in corners) {
    if (light < 1) continue;
    c.drawLine(a, t, lip);
    c.drawLine(b, t, lip);
  }
  c.restore();
}
