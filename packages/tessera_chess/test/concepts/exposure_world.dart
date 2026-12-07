// "Long exposure": a concept world for tessera_chess, rendered by
// exposure_concept_test.dart. Nothing here is used by the package.
//
// The board is an overhead photograph that never stops exposing. The camera
// looks straight down, so the pieces are drawn in plan: each one is the shape
// its top makes seen from above (the king's cross, the queen's coronet, the
// rook's battlement, the bishop's mitre and its cleft, the knight's head, the
// pawn's ball), lit by one low key light from the upper left and casting a
// shadow as long as the piece is tall. Moving pieces carry light: every move
// exposes a streak along its path that is brightest at the head and decays
// over the next plies, so a feed card shows the recent flow of the game.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:tessera_chess/tessera_chess.dart';

// ---------------------------------------------------------------- palette --

/// Every colour in the world: one warm-graphite family for the surface, two
/// matte bodies for the pieces, and light that is near-white at the core and
/// only takes a tint where it falls off.
abstract final class XpPalette {
  static const Color page = Color(0xFF131210);
  static const Color lightSquare = Color(0xFF3B3732);
  static const Color darkSquare = Color(0xFF2A2724);

  /// Light exposed by White's moves: a neutral, slightly warm silver.
  static const Color whiteCore = Color(0xFFFFFCF6);
  static const Color whiteEdge = Color(0xFFA9A091);

  /// Light exposed by Black's moves: tungsten.
  static const Color blackCore = Color(0xFFFFE7CB);
  static const Color blackEdge = Color(0xFFAE6E43);

  /// Sparks of a capture.
  static const Color sparkCore = Color(0xFFFFF4E2);
  static const Color sparkEdge = Color(0xFFB98352);

  /// The held exposure of a check.
  static const Color checkCore = Color(0xFFFFEDDF);
  static const Color checkEdge = Color(0xFFA9573A);
}

final class _Skin {
  const _Skin({
    required this.tones,
    required this.innerLight,
    required this.innerDark,
    required this.lip,
    required this.step,
    required this.domeHigh,
    required this.domeLow,
    required this.floor,
    required this.wallShadow,
    required this.wallLit,
  });

  /// Tops of the four tiers, base to apex.
  final List<Color> tones;

  /// Soft light rolling over the upper-left of every rounded edge.
  final Color innerLight;

  /// Soft falloff on the lower-right of every rounded edge.
  final Color innerDark;

  /// The crisp catch-light on the upper-left rim; it keeps every edge
  /// legible at feed size.
  final Color lip;

  /// Shadow a raised tier casts onto the tier below.
  final Color step;

  final Color domeHigh;
  final Color domeLow;

  /// Recess (rook roof, crown bowl, mitre cleft, nostril).
  final Color floor;
  final Color wallShadow;
  final Color wallLit;
}

const _whiteSkin = _Skin(
  tones: [
    Color(0xFFC9C3B8),
    Color(0xFFD5D0C7),
    Color(0xFFDFDBD3),
    Color(0xFFE9E6E0),
  ],
  innerLight: Color(0x8CFFFFFF),
  innerDark: Color(0x80625A4F),
  lip: Color(0xCCFFFFFF),
  step: Color(0x7A3A332B),
  domeHigh: Color(0xFFFCFBF8),
  domeLow: Color(0xFF9D9589),
  floor: Color(0xFF6B655C),
  wallShadow: Color(0xD9332E28),
  wallLit: Color(0xFFBCB5A9),
);

const _blackSkin = _Skin(
  tones: [
    Color(0xFF1B1917),
    Color(0xFF221F1C),
    Color(0xFF2A2723),
    Color(0xFF332F2A),
  ],
  innerLight: Color(0x66A89B89),
  innerDark: Color(0x99000000),
  lip: Color(0xD9A79A88),
  step: Color(0xB3000000),
  domeHigh: Color(0xFF8B8072),
  domeLow: Color(0xFF0E0D0C),
  floor: Color(0xFF0A0908),
  wallShadow: Color(0xE6000000),
  wallLit: Color(0xFF5A5247),
);

// ------------------------------------------------------------ geometry ----

Path _circle(double x, double y, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

Path _rrect(double l, double t, double w, double h, double r) =>
    Path()..addRRect(RRect.fromLTRBR(l, t, l + w, t + h, Radius.circular(r)));

Path _poly(List<Offset> pts) => Path()..addPolygon(pts, true);

Path _union(Iterable<Path> paths) =>
    paths.reduce((a, b) => Path.combine(PathOperation.union, a, b));

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

Path _and(Path a, Path b) => Path.combine(PathOperation.intersect, a, b);

/// Everything in the glyph box except [p]: used for soft inner shading.
Path _outside(Path p) => _minus(_rrect(-90, -90, 180, 180, 0), p);

Path _rot(Path p, double a) {
  final c = math.cos(a), s = math.sin(a);
  return p.transform(
    Float64List.fromList([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
  );
}

Path _mirrorX(Path p) => p.transform(
  Float64List.fromList([-1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
);

/// A pointed almond (vesica) along the x axis, half-length [a], half-width [b].
Path _vesica(double a, double b) {
  final d = (a * a - b * b) / (2 * b);
  final r = b + d;
  return _and(_circle(0, d, r), _circle(0, -d, r));
}

enum TierKind { flat, dome, recess }

final class PlanTier {
  const PlanTier(
    this.path,
    this.tone, {
    this.kind = TierKind.flat,
    this.minPx = 0,
  });
  const PlanTier.dome(this.path, {this.minPx = 0})
    : tone = 3,
      kind = TierKind.dome;
  const PlanTier.recess(this.path, {this.minPx = 0})
    : tone = 0,
      kind = TierKind.recess;
  final Path path;
  final int tone;
  final TierKind kind;

  /// Drawn only when a square is at least this many device pixels.
  final double minPx;

  PlanTier map(Path Function(Path) f) =>
      PlanTier(f(path), tone, kind: kind, minPx: minPx);
}

/// One piece in plan, in a 100-unit box centred on the origin.
final class PlanPiece {
  PlanPiece._(this.tiers, this.simple, this.height, this.silhouette);

  /// Builds a piece and centres its silhouette in the box.
  factory PlanPiece({
    required List<PlanTier> tiers,
    required List<PlanTier> simple,
    required double height,
  }) {
    final raw = _union([
      for (final t in tiers)
        if (t.kind != TierKind.recess) t.path,
    ]);
    final c = raw.getBounds().center;
    Path centre(Path p) => p.shift(-c);
    return PlanPiece._(
      [for (final t in tiers) t.map(centre)],
      [for (final t in simple) t.map(centre)],
      height,
      centre(raw),
    );
  }

  final List<PlanTier> tiers;

  /// The level of detail below 40 device pixels: silhouette and one mark.
  final List<PlanTier> simple;

  /// 0..1. Sets the length of the cast shadow.
  final double height;
  final Path silhouette;

  /// The silhouette swept along the light: a cast shadow as long as the
  /// piece is tall.
  late final Path castShadow = () {
    const steps = 7;
    final len = 16.0 * height;
    const dir = Offset(0.80, 0.60);
    return _union([
      for (var i = 0; i <= steps; i++)
        silhouette.shift(dir * (len * i / steps)),
    ]);
  }();
}

PlanPiece _pawn() => PlanPiece(
  height: 0.38,
  tiers: [
    PlanTier(_circle(0, 0, 22), 0),
    PlanTier(_circle(0, 0, 16.5), 1, minPx: 44),
    PlanTier.dome(_circle(0, 0, 11.5)),
  ],
  simple: [PlanTier(_circle(0, 0, 22.5), 1), PlanTier.dome(_circle(0, 0, 12))],
);

PlanPiece _rook() {
  final base = _rrect(-30, -30, 60, 60, 9);
  final roof = _rrect(-14, -14, 28, 28, 3);
  // Eight merlons: a corner block and a middle block on every side.
  final gaps = _union([
    for (var side = 0; side < 4; side++)
      for (final at in [-12.5, 12.5])
        _rot(_rrect(at - 3, -28, 6, 15, 0.8), side * math.pi / 2),
  ]);
  final battlement = _minus(_minus(_rrect(-26, -26, 52, 52, 5), roof), gaps);
  return PlanPiece(
    height: 0.56,
    tiers: [PlanTier(base, 0), PlanTier(battlement, 2), PlanTier.recess(roof)],
    simple: [
      PlanTier(_rrect(-30.5, -30.5, 61, 61, 8), 1),
      PlanTier.recess(_rrect(-13, -13, 26, 26, 2.5)),
    ],
  );
}

PlanPiece _bishop() {
  const axis = -math.pi / 4; // the mitre runs bottom-left to top-right
  final base = _rot(_vesica(42, 21.5), axis);
  final top = _rot(_vesica(31, 14.5), axis);
  final cleft = _and(_rot(_rrect(4, -20, 5, 40, 2.5), axis), top);
  final finial = _rot(_circle(-9, 0, 5.6), axis);
  final wideCleft = _and(_rot(_rrect(2, -26, 7, 52, 3.5), axis), base);
  return PlanPiece(
    height: 0.62,
    tiers: [
      PlanTier(base, 0),
      PlanTier(top, 2),
      PlanTier.recess(cleft),
      PlanTier.dome(finial, minPx: 44),
    ],
    simple: [PlanTier(base, 1), PlanTier.recess(wideCleft)],
  );
}

PlanPiece _knight({required bool black}) {
  // The knight on its round base, seen from above: a long, narrow face
  // reaching out past the base, ears laid back with their hollows showing,
  // a tuft of forelock between them. Built facing up (-y), then turned to
  // look across the board: White's knights to the upper left, Black's to the
  // lower left, both facing left as knights in type always have.
  Path mirrored(Path half) => _union([half, _mirrorX(half)]);
  final face = mirrored(
    Path()
      ..moveTo(0, -43)
      ..cubicTo(5.6, -43, 8.3, -40, 8.3, -36)
      ..cubicTo(8.3, -32, 7.1, -29, 7.3, -24)
      ..cubicTo(7.7, -16, 12, -11, 12.6, -5)
      ..lineTo(13, 8)
      ..cubicTo(13, 14, 8.5, 18.5, 0, 19)
      ..close(),
  );
  final ears = mirrored(
    Path()
      ..moveTo(5.5, -10)
      ..quadraticBezierTo(15.5, -11, 20.5, 5.5)
      ..quadraticBezierTo(13.5, 3.5, 7, -2)
      ..close(),
  );
  final hollows = mirrored(
    Path()
      ..moveTo(9.2, -7.6)
      ..quadraticBezierTo(14.6, -7.6, 17, 2.4)
      ..quadraticBezierTo(13, 0.6, 10, -3)
      ..close(),
  );
  final forelock = _poly(const [
    Offset(-3.6, -8),
    Offset(3.6, -8),
    Offset(0, -17),
  ]);
  final nostrils = mirrored(_circle(4.3, -36.5, 1.8));
  final base = _circle(0, 12, 22);
  final turn = black ? -3 * math.pi / 4 : -math.pi / 4;
  Path t(Path p) => _rot(p, turn);
  return PlanPiece(
    height: 0.70,
    tiers: [
      PlanTier(t(base), 0),
      PlanTier(t(face), 1),
      PlanTier(t(ears), 2),
      PlanTier.recess(t(hollows), minPx: 44),
      PlanTier(t(forelock), 3, minPx: 44),
      PlanTier.recess(t(nostrils), minPx: 60),
    ],
    simple: [
      PlanTier(t(_union([base, face, ears])), 1),
      PlanTier.recess(t(hollows)),
    ],
  );
}

PlanPiece _queen() {
  // A crown from above: a rim of eight pearled lobes around a hollow, the
  // ball rising out of it.
  Path crown(double lobe) => _union([
    _circle(0, 0, 27),
    for (var i = 0; i < 8; i++) _rot(_circle(0, -29.5, lobe), i * math.pi / 4),
  ]);
  return PlanPiece(
    height: 0.86,
    tiers: [
      PlanTier(crown(8.2), 1),
      for (var i = 0; i < 8; i++)
        PlanTier.dome(_rot(_circle(0, -30.5, 4.6), i * math.pi / 4), minPx: 44),
      PlanTier.recess(_circle(0, 0, 17.5)),
      PlanTier.dome(_circle(0, 0, 10.5)),
    ],
    simple: [PlanTier(crown(9), 1), PlanTier.dome(_circle(0, 0, 12))],
  );
}

PlanPiece _king() {
  Path cross(double end, double waist, double reach) => _union([
    for (var i = 0; i < 4; i++)
      _rot(
        _poly([
          Offset(-waist, 0),
          Offset(-end, -reach),
          Offset(end, -reach),
          Offset(waist, 0),
        ]),
        i * math.pi / 2,
      ),
  ]);

  final disc = _circle(0, 0, 28.5);
  final arms = cross(11, 7, 41);
  return PlanPiece(
    height: 1.0,
    tiers: [
      PlanTier(_union([disc, arms]), 0),
      PlanTier(_circle(0, 0, 21.5), 1),
      PlanTier(cross(9, 5.2, 37.5), 2),
      PlanTier.dome(_circle(0, 0, 7.5)),
    ],
    simple: [
      PlanTier(_union([disc, arms]), 1),
      PlanTier(cross(9, 5.4, 37), 3),
    ],
  );
}

final List<PlanPiece> _whitePieces = [
  _pawn(),
  _knight(black: false),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];
final List<PlanPiece> _blackPieces = [
  _whitePieces[0],
  _knight(black: true),
  _whitePieces[2],
  _whitePieces[3],
  _whitePieces[4],
  _whitePieces[5],
];

PlanPiece planOf(int code) {
  final kind = TesseraPiece.kindOf(code) - 1;
  return TesseraPiece.isBlack(code) ? _blackPieces[kind] : _whitePieces[kind];
}

// ------------------------------------------------------------- pieces ----

/// Pieces are recorded once per (piece, colour, device size), the way the
/// package's atlas rasterizes each glyph once per size.
final Map<String, Picture> _pieceCache = {};

Color _shift(Color c, double amount) =>
    amount >= 0
        ? Color.lerp(c, const Color(0xFFFFFFFF), amount)!
        : Color.lerp(c, const Color(0xFF000000), -amount)!;

Paint _soft(Color color, double sigma) =>
    Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

Picture _recordPiece(int code, double px) =>
    _recordPlan(planOf(code), TesseraPiece.isBlack(code), px);

/// Paints any plan piece, uncached; for comparing constructions.
void paintPlan(
  Canvas c,
  PlanPiece plan,
  bool black,
  Offset center,
  double sq,
  double dpr,
) {
  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sq / 100);
  c.drawPath(plan.castShadow, _soft(const Color(0xA30A0806), 1.8));
  c.drawPicture(_recordPlan(plan, black, (sq * dpr).roundToDouble()));
  c.restore();
}

Picture _recordPlan(PlanPiece plan, bool black, double px) {
  final s = black ? _blackSkin : _whiteSkin;
  final simple = px < 40;
  final tiers = simple ? plan.simple : plan.tiers;
  final unit = 100 / px; // glyph units per device pixel
  final lip = math.max(simple ? 2.4 : 1.4, 1.05 * unit);
  final rec = PictureRecorder();
  final c = Canvas(rec);
  var first = true;
  for (final tier in tiers) {
    if (px < tier.minPx) continue;
    final p = tier.path;
    switch (tier.kind) {
      case TierKind.recess:
        c.drawPath(p, Paint()..color = s.floor);
        c.save();
        c.clipPath(p);
        // The wall nearest the light throws the floor into shadow; the far
        // wall catches the light.
        c.drawPath(
          _outside(p.shift(const Offset(2.6, 2.6))),
          _soft(s.wallShadow, 1.6),
        );
        c.drawPath(
          _minus(p, p.shift(Offset(-lip, -lip))),
          Paint()..color = s.wallLit,
        );
        c.restore();
      case TierKind.dome:
        c.save();
        c.clipPath(plan.silhouette);
        c.drawPath(p.shift(const Offset(2.2, 1.8)), _soft(s.step, 1.4));
        c.restore();
        final b = p.getBounds();
        final r = b.width / 2;
        c.drawPath(
          p,
          Paint()
            ..shader = Gradient.radial(
              b.center + Offset(-0.38 * r, -0.42 * r),
              r * 1.55,
              [s.domeHigh, s.tones[3], s.domeLow],
              [0, 0.38, 1],
            ),
        );
      case TierKind.flat:
        if (!first) {
          c.save();
          c.clipPath(plan.silhouette);
          c.drawPath(p.shift(const Offset(2.4, 2.0)), _soft(s.step, 1.5));
          c.restore();
        }
        final tone = s.tones[tier.tone];
        final b = p.getBounds();
        c.drawPath(
          p,
          Paint()
            ..shader = Gradient.linear(b.topLeft, b.bottomRight, [
              _shift(tone, black ? 0.03 : 0.04),
              _shift(tone, black ? -0.2 : -0.05),
            ]),
        );
        // Rounded edges: light rolls over the upper left, falls off to the
        // lower right. Soft, clipped to the tier, no outline.
        c.save();
        c.clipPath(p);
        c.drawPath(
          _outside(p.shift(const Offset(-3.4, -3.4))),
          _soft(s.innerDark, 2.6),
        );
        c.drawPath(
          _outside(p.shift(const Offset(2.6, 2.6))),
          _soft(s.innerLight, 1.8),
        );
        c.restore();
        c.drawPath(
          _minus(p, p.shift(Offset(lip, lip))),
          Paint()..color = s.lip,
        );
        first = false;
    }
  }
  return rec.endRecording();
}

void paintPiece(Canvas c, int code, Offset center, double sq, double dpr) {
  final px = (sq * dpr).roundToDouble();
  final pic = _pieceCache['$code@$px'] ??= _recordPiece(code, px);
  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sq / 100);
  c.drawPicture(pic);
  c.restore();
}

/// The piece as light: its own plan and shading in the pale skin, so a
/// strobe image of a black piece still shows its form.
void _paintPieceAsLight(
  Canvas c,
  int code,
  Offset center,
  double sq,
  double dpr,
) {
  final px = (sq * dpr).roundToDouble();
  final pic =
      _pieceCache['L$code@$px'] ??= _recordPlan(planOf(code), false, px);
  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sq / 100);
  c.drawPicture(pic);
  c.restore();
}

void paintCastShadow(Canvas c, int code, Offset center, double sq) {
  final plan = planOf(code);
  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sq / 100);
  c.drawPath(plan.castShadow, _soft(const Color(0xA30A0806), 1.8));
  c.restore();
}

// ------------------------------------------------------------ surface ----

/// The board, baked once per size like the package's shader surfaces: two
/// graphite tones, the key light falling off from the upper left, a little
/// less light in the corners of the frame, and film grain.
Future<Image> bakeSurface(int px, {int seed = 11}) async {
  final side = px.toDouble();
  final sq = side / 8;
  final rec = PictureRecorder();
  final c = Canvas(rec);
  final all = Offset.zero & Size.square(side);
  c.clipRRect(RRect.fromRectAndRadius(all, Radius.circular(side * 0.014)));
  c.drawRect(all, Paint()..color = XpPalette.lightSquare);
  final dark = Paint()..color = XpPalette.darkSquare;
  for (var r = 0; r < 8; r++) {
    for (var f = 0; f < 8; f++) {
      if ((r + f).isOdd) {
        c.drawRect(
          Rect.fromLTRB(
            (f * sq).roundToDouble(),
            (r * sq).roundToDouble(),
            ((f + 1) * sq).roundToDouble(),
            ((r + 1) * sq).roundToDouble(),
          ),
          dark,
        );
      }
    }
  }
  // The same key light that lights the pieces rakes the surface.
  c.drawRect(
    all,
    Paint()
      ..shader = Gradient.linear(
        Offset.zero,
        Offset(side, side),
        [
          const Color(0x14FFF4E4),
          const Color(0x00000000),
          const Color(0x14000000),
        ],
        [0, 0.5, 1],
      ),
  );
  c.drawRect(
    all,
    Paint()
      ..shader = Gradient.radial(
        Offset(side * 0.47, side * 0.45),
        side * 0.78,
        [
          const Color(0x00000000),
          const Color(0x00000000),
          const Color(0x24000000),
        ],
        [0, 0.6, 1],
      ),
  );
  final image = await rec.endRecording().toImage(px, px);
  final data = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
  final bytes = data.buffer.asUint8List();
  final rnd = math.Random(seed);
  // Grain: fine per-pixel noise plus a coarser clump, luminance only.
  final cw = px ~/ 2 + 2;
  final clumps = Float64List(cw * cw);
  for (var i = 0; i < clumps.length; i++) {
    clumps[i] = rnd.nextDouble() - 0.5;
  }
  for (var y = 0; y < px; y++) {
    for (var x = 0; x < px; x++) {
      final i = (y * px + x) * 4;
      if (bytes[i + 3] == 0) continue;
      final n =
          (rnd.nextDouble() - 0.5) * 8 + clumps[(y >> 1) * cw + (x >> 1)] * 4;
      for (var ch = 0; ch < 3; ch++) {
        bytes[i + ch] = (bytes[i + ch] + n).round().clamp(0, 255);
      }
    }
  }
  final completer = Completer<Image>();
  decodeImageFromPixels(
    bytes,
    px,
    px,
    PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

// -------------------------------------------------------------- light ----

/// Square centre in square units, White at the bottom.
Offset squareCenter(int square) => Offset(
  TesseraSquare.file(square) + 0.5,
  7 - TesseraSquare.rank(square) + 0.5,
);

/// One exposed move.
final class Trail {
  Trail({
    required this.from,
    required this.to,
    required this.knight,
    required this.black,
    this.intensity = 1,
    this.progress = 1,
    this.flare = 0,
  });

  final int from;
  final int to;
  final bool knight;
  final bool black;
  double intensity;

  /// How far along the path the head has travelled, 0..1.
  double progress;

  /// Brief overexposure of the head at impact, 0..1.
  double flare;

  Offset get _f => squareCenter(from);
  Offset get _t => squareCenter(to);

  /// The knight's path bends through the corner of its L.
  Offset get _corner {
    final d = _t - _f;
    return d.dx.abs() > d.dy.abs()
        ? Offset(_t.dx, _f.dy)
        : Offset(_f.dx, _t.dy);
  }

  /// Point at parameter [s] (0..1) along the path, in square units.
  Offset at(double s) {
    if (!knight) return Offset.lerp(_f, _t, s)!;
    final u = 1 - s;
    return _f * (u * u) + _corner * (2 * u * s) + _t * (s * s);
  }
}

/// The captured piece, knocked along the line of impact and recorded the way
/// a strobe records a body in flight: a few sharp images, evenly spaced.
final class Ghost {
  Ghost({
    required this.code,
    required this.square,
    required this.direction,
    this.travel = 1,
    this.intensity = 1,
    this.flash = 0,
  });

  final int code;
  final int square;
  final Offset direction;

  /// How far through its flight the knocked piece is, 0..1.
  double travel;
  double intensity;

  /// Extra exposure from the burst, 0..1, on the images just recorded.
  double flash;
}

/// Sparks thrown forward from a capture.
final class Sparks {
  Sparks({
    required this.square,
    required this.direction,
    required this.seed,
    this.grow = 1,
    this.intensity = 1,
  });

  final int square;
  final Offset direction;
  final int seed;
  double grow;
  double intensity;
}

/// The held exposure between a checking piece and the king.
final class Beam {
  Beam({
    required this.from,
    required this.king,
    this.grow = 1,
    this.intensity = 1,
    this.flare = 0,
  });

  final int from;
  final int king;
  double grow;
  double intensity;
  double flare;
}

/// Everything one board shows at one instant.
final class ExposureFrame {
  ExposureFrame({
    required this.position,
    this.trails = const [],
    this.ghosts = const [],
    this.sparks = const [],
    this.beam,
    this.hidden = const {},
    this.moving,
    this.movingAt,
  });

  final TesseraPosition position;
  final List<Trail> trails;
  final List<Ghost> ghosts;
  final List<Sparks> sparks;
  final Beam? beam;

  /// Squares whose piece is not drawn (the mover's origin while it flies).
  final Set<int> hidden;
  final int? moving;
  final Offset? movingAt;
}

const _lanes = [-1.0, -0.62, -0.26, 0.0, 0.26, 0.62, 1.0];
const _laneAlpha = [0.0, 0.3, 0.78, 1.0, 0.78, 0.3, 0.0];

/// A light ribbon: one triangle mesh with per-vertex colour, a hot core that
/// falls off to a tinted edge, added onto what is below. One draw call.
void _ribbon(
  Canvas c,
  List<Offset> pts,
  List<double> widths,
  List<double> alphas,
  Color core,
  Color edge,
) {
  final n = pts.length;
  if (n < 2) return;
  final m = _lanes.length;
  final pos = <Offset>[];
  final cols = <Color>[];
  for (var i = 0; i < n; i++) {
    final d = pts[math.min(n - 1, i + 1)] - pts[math.max(0, i - 1)];
    final len = d.distance;
    final t = len == 0 ? const Offset(1, 0) : d / len;
    final normal = Offset(-t.dy, t.dx);
    for (var j = 0; j < m; j++) {
      pos.add(pts[i] + normal * (_lanes[j] * widths[i] / 2));
      final col = Color.lerp(core, edge, math.min(1, _lanes[j].abs() * 1.5))!;
      cols.add(
        col.withValues(alpha: (alphas[i] * _laneAlpha[j]).clamp(0.0, 1.0)),
      );
    }
  }
  final idx = <int>[];
  for (var i = 0; i < n - 1; i++) {
    for (var j = 0; j < m - 1; j++) {
      final a = i * m + j;
      idx.addAll([a, a + 1, a + m, a + 1, a + m + 1, a + m]);
    }
  }
  c.drawVertices(
    Vertices(VertexMode.triangles, pos, colors: cols, indices: idx),
    BlendMode.dst,
    Paint()..blendMode = BlendMode.plus,
  );
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

void _paintTrail(Canvas c, Trail t, Offset origin, double sq, double dpr) {
  if (t.intensity <= 0.001 || t.progress <= 0.001) return;
  final len = (t._t - t._f).distance * t.progress;
  final n = math.max(10, (len * 16).round());
  final pts = <Offset>[];
  final body = <double>[];
  final core = <double>[];
  final a = <double>[];
  for (var i = 0; i < n; i++) {
    final u = i / (n - 1);
    pts.add(origin + t.at(u * t.progress) * sq);
    final grow = math.pow(u, 0.7).toDouble();
    // A body of light, widest at the head, and inside it a hard filament.
    body.add(
      math.max(5 / dpr, sq * (0.09 + 0.25 * grow) * (1 + 0.6 * t.flare)),
    );
    core.add(math.max(2.2 / dpr, sq * (0.03 + 0.04 * grow)));
    a.add(t.intensity * (0.2 + 0.8 * math.pow(u, 1.25)) * _smooth(0, 0.14, u));
  }
  final hot = t.black ? XpPalette.blackCore : XpPalette.whiteCore;
  final edge = t.black ? XpPalette.blackEdge : XpPalette.whiteEdge;
  _ribbon(c, pts, body, [for (final v in a) v * 0.7], hot, edge);
  _ribbon(c, pts, core, [for (final v in a) v * 0.9], hot, hot);
  if (t.flare > 0) {
    _ribbon(c, pts, body, [for (final v in a) v * t.flare], hot, edge);
  }
}

void _paintSparks(Canvas c, Sparks s, Offset origin, double sq, double dpr) {
  if (s.intensity <= 0.001 || s.grow <= 0.001) return;
  final rnd = math.Random(s.seed);
  final base = math.atan2(s.direction.dy, s.direction.dx);
  final center = origin + squareCenter(s.square) * sq;
  const count = 9;
  for (var k = 0; k < count; k++) {
    // Spread across the fan, then jitter, so no two sparks lie together.
    final spread = (k / (count - 1)) * 2 - 1;
    final angle = base + spread * 1.05 + (rnd.nextDouble() - 0.5) * 0.18;
    final reach = 0.55 + rnd.nextDouble() * 0.5;
    final length = sq * reach * (1 - 0.35 * spread.abs()) * s.grow;
    final bend = (rnd.nextDouble() - 0.5) * 0.3;
    final dir = Offset(math.cos(angle), math.sin(angle));
    final normal = Offset(-dir.dy, dir.dx);
    final p0 = center + dir * (sq * 0.12);
    final p2 = p0 + dir * length;
    final p1 = (p0 + p2) / 2 + normal * (bend * length);
    const n = 12;
    final pts = <Offset>[];
    final w = <double>[];
    final a = <double>[];
    final strength = 0.7 + rnd.nextDouble() * 0.3;
    for (var i = 0; i < n; i++) {
      final u = i / (n - 1);
      final v = 1 - u;
      pts.add(p0 * (v * v) + p1 * (2 * v * u) + p2 * (u * u));
      w.add(math.max(2.4 / dpr, sq * (0.042 - 0.024 * u)));
      // A spark burns brightest just after it leaves and cools to nothing.
      a.add(
        s.intensity * strength * _smooth(0, 0.18, u) * (1 - math.pow(u, 1.8)),
      );
    }
    _ribbon(c, pts, w, a, XpPalette.sparkCore, XpPalette.sparkEdge);
  }
}

void _paintGhost(Canvas c, Ghost g, Offset origin, double sq, double dpr) {
  if (g.intensity <= 0.001 || g.travel <= 0.001) return;
  final tint =
      TesseraPiece.isBlack(g.code)
          ? const Color(0xFFE2B58C)
          : const Color(0xFFE6E1D7);
  final center = origin + squareCenter(g.square) * sq;
  // Three strobe images along the flight, each recorded once it is reached,
  // fainter as the piece flies: the piece itself, translucent and tinted by
  // its side, never a blob of light.
  const images = 3;
  const spacing = 0.27; // squares between images
  for (var i = 1; i <= images; i++) {
    final when = i / images;
    if (g.travel < when - 0.001) break;
    final fresh =
        g.flash * (1 - (g.travel - when).clamp(0.0, 1.0) * 3).clamp(0.0, 1.0);
    final alpha = g.intensity * (0.34 - 0.08 * (i - 1)) + fresh * 0.4;
    final at = center + g.direction * (spacing * i * sq);
    c.saveLayer(
      Rect.fromCircle(center: at, radius: sq * 0.6),
      Paint()
        ..blendMode = BlendMode.plus
        ..colorFilter = ColorFilter.mode(
          tint.withValues(alpha: alpha.clamp(0.0, 1.0)),
          BlendMode.modulate,
        ),
    );
    _paintPieceAsLight(c, g.code, at, sq, dpr);
    c.restore();
  }
}

void _paintBeam(Canvas c, Beam b, Offset origin, double sq, double dpr) {
  if (b.intensity <= 0.001 || b.grow <= 0.001) return;
  final f = squareCenter(b.from);
  final k = squareCenter(b.king);
  const n = 18;
  final pts = <Offset>[];
  final body = <double>[];
  final core = <double>[];
  final a = <double>[];
  for (var i = 0; i < n; i++) {
    final u = i / (n - 1);
    pts.add(origin + Offset.lerp(f, k, u * b.grow)! * sq);
    body.add(math.max(5 / dpr, sq * 0.24 * (1 + 1.1 * b.flare)));
    core.add(math.max(2.4 / dpr, sq * 0.06));
    a.add(b.intensity * (0.8 + 0.2 * u));
  }
  _ribbon(c, pts, body, a, XpPalette.checkCore, XpPalette.checkEdge);
  _ribbon(c, pts, core, a, XpPalette.checkCore, XpPalette.checkCore);
  if (b.flare > 0) {
    _ribbon(
      c,
      pts,
      body,
      [for (final v in a) v * b.flare],
      XpPalette.checkCore,
      XpPalette.checkEdge,
    );
  }
}

/// The checking light rakes the king from the attacker's side: a lit edge on
/// the side that faces the beam, nothing anywhere else.
void _paintKingRake(Canvas c, int kingCode, Beam b, Offset origin, double sq) {
  if (b.grow < 0.999) return;
  final plan = planOf(kingCode);
  final d = squareCenter(b.from) - squareCenter(b.king);
  final dir = d / d.distance;
  final center = origin + squareCenter(b.king) * sq;
  c.save();
  c.translate(center.dx, center.dy);
  c.scale(sq / 100);
  final sil = plan.silhouette;
  final strength = b.intensity * (1 + 0.5 * b.flare);
  c.clipPath(sil);
  c.drawPath(
    _outside(sil.shift(-dir * 7)),
    _soft(
      XpPalette.checkEdge.withValues(alpha: (0.85 * strength).clamp(0.0, 1.0)),
      3.2,
    )..blendMode = BlendMode.plus,
  );
  c.drawPath(
    _outside(sil.shift(-dir * 2.4)),
    _soft(
      XpPalette.checkCore.withValues(alpha: (0.55 * strength).clamp(0.0, 1.0)),
      1.2,
    )..blendMode = BlendMode.plus,
  );
  c.restore();
}

/// Paints one board into [rect], in the order the package would draw it.
void paintExposureBoard(
  Canvas c,
  Rect rect,
  ExposureFrame f,
  Image surface,
  double dpr,
) {
  final sq = rect.width / 8;
  final origin = rect.topLeft;
  // 0. The baked surface: one image.
  c.drawImageRect(
    surface,
    Rect.fromLTWH(0, 0, surface.width.toDouble(), surface.height.toDouble()),
    rect,
    Paint()..filterQuality = FilterQuality.medium,
  );

  final resting = <(int, Offset)>[];
  for (var s = 0; s < 64; s++) {
    final code = f.position[s];
    if (code == 0 || f.hidden.contains(s)) continue;
    resting.add((code, origin + squareCenter(s) * sq));
  }
  if (f.moving != null && f.movingAt != null) {
    resting.add((f.moving!, origin + f.movingAt! * sq));
  }

  c.save();
  c.clipRRect(
    RRect.fromRectAndRadius(rect, Radius.circular(rect.width * 0.014)),
  );
  // 1. Cast shadows: one atlas call.
  for (final (code, at) in resting) {
    paintCastShadow(c, code, at, sq);
  }
  // 2. The exposure: afterimages, streaks, sparks, the check beam. Added.
  for (final g in f.ghosts) {
    _paintGhost(c, g, origin, sq, dpr);
  }
  for (final t in f.trails) {
    _paintTrail(c, t, origin, sq, dpr);
  }
  for (final s in f.sparks) {
    _paintSparks(c, s, origin, sq, dpr);
  }
  final beam = f.beam;
  if (beam != null) _paintBeam(c, beam, origin, sq, dpr);
  c.restore();

  // 3. Bodies: one atlas call.
  for (final (code, at) in resting) {
    paintPiece(c, code, at, sq, dpr);
  }
  // 4. The raking light on a checked king: one added sprite.
  if (beam != null) {
    final king = f.position[beam.king];
    if (king != 0) _paintKingRake(c, king, beam, origin, sq);
  }
}
