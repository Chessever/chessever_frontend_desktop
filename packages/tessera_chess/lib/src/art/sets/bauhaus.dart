// Bauhaus: chess pieces assembled from primitive shapes like a Bauhaus
// building toy, and printed as a two-colour poster on a board printed in two
// inks.
//
// Nothing is drawn freehand. The pawn is a circle on a collar on a
// trapezoid; the rook square merlons behind a band on a block; the bishop a
// compass-drawn mitre (two arcs over a half circle) cut through by a
// diagonal; the knight a quarter-circle neck edged by a quarter-ring mane,
// and a tapered block for the head printed as one with a triangle ear, the
// ear's back running straight on from the back of the head; the queen five
// triangles standing square to an arched band, all from one compass centre,
// an orb on the centre point; the king a cross behind a dome with a half
// sun rising in it.
//
// The print shows how each piece was put together. A white piece is the
// bare sheet under one poster-weight keyline, and wherever a primitive lies
// over another its edge is printed too, at the same weight. A black piece
// is the same build in negative: solid blocks, each knocked out of the ones
// behind it by a hairline of bare sheet that runs right through the rim, so
// it reads as blocks stacked, not as a silhouette. Every piece but the pawn
// carries one whole primitive in the second ink: ochre on white, reversed
// out to the sheet on black, always inside a full keyline. On black the
// bishop's diagonal is a true cut, the band running out through the rim on
// both sides; on white it stops inside the keyline.
//
// The stock is uncoated, and at reading sizes it shows. Its tooth breaks
// every tone; the sheet clouds where its fibres lie thick; a flood of ink
// lies in clouds too, and a black solid starves to a fine grain where the
// bare sheet comes up through it. None of it moves an edge: the keylines
// stay as sharp as the geometry.
//
// The board is two inks on one sheet, concrete and an iron-oxide red, the
// red a flood that lies in clouds, with the tooth over both at large sizes.
// The plates are printed in register: a misregistered checkerboard does not
// read as a print, it reads as a grid.
//
// Every piece lives in a 100 x 100 box, plinths on one floor at y = 90.
// Prints cast no shadow, so the pieces have none.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

/// Printed geometry. A piece moves like a sprung block from a Bauhaus
/// building toy: quick off the mark, a little past its square and back, and
/// it lands like a stamp. A captured piece is reduced to a point, the way a
/// Bauhaus diagram reduces form, and a promoted pawn is printed over.
final TesseraPieceSet bauhausPieces = TesseraPieceSet.custom(
  id: 'bauhaus',
  painter: _paintPiece,
  motion: const TesseraMotion(
    // A Bauhaus toy is sprung, not weighed: quick off the mark, a little
    // past its square, and back.
    flight: TesseraFlight.spring,
    // A printing block meets the sheet: pressed, then lifted to rest.
    landing: TesseraLanding.press,
    // Shrinks to a point while turning a quarter: the geometric exit.
    capture: TesseraCapture.shrink,
    // The new piece is pressed onto the square like a print.
    promotion: TesseraPromotion.press,
    tempo: 0.9,
  ),
  sounds: const TesseraSoundSet.builtIn('bauhaus'),
);

/// Concrete and iron-oxide red on one sheet.
const TesseraBoardTheme bauhausBoard = TesseraBoardTheme(
  id: 'bauhaus',
  light: _Ink.concrete,
  dark: _Ink.red,
  paintSurface: _paintSurface,
  // The last move is overprinted in the third ink, a deep ochre, nearly
  // solid. Its value sits between the two squares, so it is a step lighter
  // on the red and a step darker on the concrete: it reads by value, not
  // by hue alone.
  lastMove: Color(0xEB977335),
  // The selected square is a screen of the bare sheet: a value step up.
  selected: Color(0x80F4F2EC),
  destination: Color(0x6B1D1C1A),
  premove: Color(0x611D1C1A),
  // Check is a deep vermilion, a warm red that lifts off the oxide by
  // value first and by warmth after.
  check: Color(0xFFC4573A),
  veil: Color(0x4D1D1C1A),
  arrows: [
    Color(0xD9A9843F),
    Color(0xD9C4573A),
    Color(0xD91D1C1A),
    Color(0xD9F4F2EC),
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Ink {
  /// The sheet: an uncoated poster stock, a hair off neutral.
  static const sheet = Color(0xFFF4F2EC);

  /// Key plate: a warm print black.
  static const black = Color(0xFF1D1C1A);

  /// The key plate where it floods a solid at reading size: laid a little
  /// heavier, so with the sheet coming up through its clouds and grain it
  /// averages the keyline's black.
  static const blackFlood = Color(0xFF161513);

  /// The second ink on the pieces.
  static const ochre = Color(0xFFA9843F);

  /// The board's two inks: a concrete grey, and an iron-oxide red, the
  /// earth red of the Dessau colour plans. It is deeper and flatter than a
  /// terracotta, and red rather than orange or crimson.
  static const concrete = Color(0xFFB3ADA2);
  static const red = Color(0xFF7F3D37);
}

// ---------------------------------------------------------------- geometry

Path _rect(double l, double t, double r, double b) =>
    Path()..addRect(Rect.fromLTRB(l, t, r, b));

Path _disc(double cx, double cy, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

Path _polygon(List<Offset> pts) {
  final p = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 1; i < pts.length; i++) {
    p.lineTo(pts[i].dx, pts[i].dy);
  }
  return p..close();
}

double _rad(double deg) => deg * math.pi / 180;

Offset _dir(double deg) => Offset(math.cos(_rad(deg)), math.sin(_rad(deg)));

/// A pie sector, angles in degrees clockwise from +x, as the screen turns.
Path _pie(Offset c, double r, double startDeg, double sweepDeg) =>
    Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(
        Rect.fromCircle(center: c, radius: r),
        _rad(startDeg),
        _rad(sweepDeg),
        false,
      )
      ..close();

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

/// A primitive shape. [at] draws it grown by `e` glyph units (shrunk when
/// negative) exactly as a mitred stroke `2e` wide would grow its outline,
/// so a black piece built from grown primitives stands the same size as a
/// white one drawn with a centred keyline.
sealed class _Prim {
  const _Prim();
  Path at(double e);
}

final class _Box extends _Prim {
  const _Box(this.l, this.t, this.r, this.b);
  final double l, t, r, b;

  @override
  Path at(double e) => _rect(l - e, t - e, r + e, b + e);
}

final class _Disc extends _Prim {
  const _Disc(this.cx, this.cy, this.r);
  final double cx, cy, r;

  @override
  Path at(double e) => _disc(cx, cy, r + e);
}

/// A convex polygon.
final class _Poly extends _Prim {
  const _Poly(this.pts);
  final List<Offset> pts;

  @override
  Path at(double e) {
    if (e == 0) return _polygon(pts);
    final n = pts.length;
    var centre = Offset.zero;
    for (final p in pts) {
      centre += p;
    }
    centre /= n.toDouble();
    // Outward unit normal of edge k (pts[k] to pts[k + 1]).
    final normals = <Offset>[
      for (var k = 0; k < n; k++)
        () {
          final a = pts[k];
          final b = pts[(k + 1) % n];
          final d = b - a;
          var nn = Offset(d.dy, -d.dx) / d.distance;
          final mid = (a + b) / 2;
          final out = mid - centre;
          if (nn.dx * out.dx + nn.dy * out.dy < 0) nn = -nn;
          return nn;
        }(),
    ];
    return _polygon([
      for (var k = 0; k < n; k++)
        () {
          final n1 = normals[(k - 1 + n) % n];
          final n2 = normals[k];
          final dot = n1.dx * n2.dx + n1.dy * n2.dy;
          return pts[k] + (n1 + n2) * (e / (1 + dot));
        }(),
    ]);
  }
}

/// A quarter or half circle whose straight edges run through its centre.
final class _Sector extends _Prim {
  const _Sector(this.c, this.r, this.start, this.sweep);
  final Offset c;
  final double r, start, sweep;

  @override
  Path at(double e) {
    if (e <= 0) return _pie(c, r + e, start, sweep);
    // A mitred outline: the arc grows, each straight edge steps out
    // square, and a corner under 180 degrees at the centre stays square.
    final d0 = _dir(start);
    final d1 = _dir(start + sweep);
    final n0 = _dir(start - 90);
    final n1 = _dir(start + sweep + 90);
    final parts = [
      _pie(c, r + e, start, sweep),
      _polygon([c, c + d0 * (r + e), c + d0 * (r + e) + n0 * e, c + n0 * e]),
      _polygon([c, c + d1 * (r + e), c + d1 * (r + e) + n1 * e, c + n1 * e]),
      if (sweep < 180) _polygon([c, c + n0 * e, c + (n0 + n1) * e, c + n1 * e]),
    ];
    return _union(parts);
  }
}

/// A sector of a ring. Growing it widens the ring and carries each radial
/// end out by the same distance at mid-radius, true to well under a device
/// pixel at these sizes.
final class _Ring extends _Prim {
  const _Ring(this.c, this.r0, this.r1, this.start, this.sweep);
  final Offset c;
  final double r0, r1, start, sweep;

  @override
  Path at(double e) {
    final turn = e / ((r0 + r1) / 2) * 180 / math.pi;
    return Path()
      ..arcTo(
        Rect.fromCircle(center: c, radius: r1 + e),
        _rad(start - turn),
        _rad(sweep + 2 * turn),
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: c, radius: r0 - e),
        _rad(start + sweep + turn),
        -_rad(sweep + 2 * turn),
        false,
      )
      ..close();
  }
}

/// A compass-drawn mitre: a pointed arch of two arcs of [radius] springing
/// at height [cy] over a half circle, [half] half-wide. Growing it grows
/// both arcs about their own centres, so it stays exact.
final class _Mitre extends _Prim {
  const _Mitre(this.cx, this.cy, this.half, this.radius);
  final double cx, cy, half, radius;

  @override
  Path at(double e) {
    final h = half + e;
    final off = radius - half;
    final arch = Path.combine(
      PathOperation.intersect,
      _disc(cx + off, cy, radius + e),
      _disc(cx - off, cy, radius + e),
    );
    final top = Path.combine(
      PathOperation.intersect,
      arch,
      _rect(cx - h - 1, 0, cx + h + 1, cy),
    );
    return Path.combine(
      PathOperation.union,
      top,
      _pie(Offset(cx, cy), h, 0, 180),
    );
  }
}

/// Two primitives printed as one (the king's cross).
final class _Both extends _Prim {
  const _Both(this.a, this.b);
  final _Prim a, b;

  @override
  Path at(double e) => Path.combine(PathOperation.union, a.at(e), b.at(e));
}

/// A truncated triangle along [a]..[b]: [ha] half-wide at [a], [hb] at [b].
_Poly _taper(Offset a, double ha, Offset b, double hb) {
  final d = b - a;
  final n = Offset(-d.dy, d.dx) / d.distance;
  return _Poly([a + n * ha, b + n * hb, b - n * hb, a - n * ha]);
}

/// An isosceles triangle [half] half-wide at the base and [h] tall, its
/// base centred on [base], turned [tiltDeg] about that point.
_Poly _spike(Offset base, double half, double h, double tiltDeg) {
  final along = _dir(tiltDeg);
  final up = _dir(tiltDeg - 90);
  return _Poly([base - along * half, base + up * h, base + along * half]);
}

/// A band [width] wide through [c] at [deg] degrees, long enough to cross
/// any piece.
Path _strip(Offset c, double deg, double width) {
  final along = _dir(deg) * 60;
  final across = _dir(deg + 90) * (width / 2);
  return _polygon([
    c - along + across,
    c + along + across,
    c + along - across,
    c - along - across,
  ]);
}

Offset _o(double x, double y) => Offset(x, y);

/// Which plate prints a primitive.
enum _Tone {
  /// The piece's own colour: the sheet on white, the black on black.
  body,

  /// The second ink: ochre on white, reversed out to the sheet on black.
  accent,

  /// A small mark in the joints' ink (the knight's eye).
  mark,
}

/// One primitive of a piece.
final class _Part {
  const _Part(this.prim, [this.tone = _Tone.body]);
  final _Prim prim;
  final _Tone tone;
}

/// A piece: its primitives back to front, and optionally a true cut, a band
/// at [cutAngle] degrees and [cutWidth] wide through [cutAt], opening the
/// rim of [cutThrough].
final class _Piece {
  const _Piece(
    this.parts, {
    this.cutThrough,
    this.cutAt = Offset.zero,
    this.cutAngle = 0,
    this.cutWidth = 0,
  });
  final List<_Part> parts;
  final _Prim? cutThrough;
  final Offset cutAt;
  final double cutAngle;
  final double cutWidth;
}

/// Every plinth stands on one floor.
_Box _plinth(double half, [double cx = 50]) =>
    _Box(cx - half, 83, cx + half, 90);

/// The knight leans its head forward, so the whole build stands this far
/// right of centre: its ink, not its plinth, is centred on the square.
const double _kx = 4;

/// The queen's arched band and the points standing on it share one
/// compass centre.
const Offset _crown = Offset(50, 75);

/// Point [k] of the queen's crown (-2..2), square to the band's arc. The
/// fan is narrow, so it stands as a coronet, not a sunburst.
_Poly _ray(int k) {
  final a = 14.0 * k;
  final base = _crown + _dir(a - 90) * 33;
  return _spike(base, 5.5, k == 0 ? 21 : (k.abs() == 1 ? 19 : 17), a);
}

/// The knight's head: a tapered block, and a triangle ear whose back runs
/// straight on from the back of the head, from the poll (the head's top back
/// corner) up to the tip. Head and ear print as one block, so the silhouette
/// is one clean line where they meet, with no step and no stray miter.
final _Prim _horseHead = () {
  final head = _taper(_o(54 + _kx, 38), 12, _o(15 + _kx, 61), 7);
  final poll = head.pts[0];
  final back = poll - head.pts[3];
  final up = back / back.distance;
  final tip = poll + up * ((poll.dy - 19.5) / -up.dy);
  return _Both(_Poly([_o(38.5 + _kx, 37), tip, poll]), head);
}();

/// Pawn, knight, bishop, rook, queen, king, at reading sizes.
final List<_Piece> _pieces = [
  // A circle on a collar on a trapezoid.
  _Piece([
    _Part(_Poly([_o(31, 84), _o(69, 84), _o(59, 59), _o(41, 59)])),
    const _Part(_Disc(50, 44.5, 15)),
    const _Part(_Box(34.5, 56, 65.5, 62.5)),
    _Part(_plinth(24)),
  ]),
  // A quarter-circle neck edged by a quarter-ring mane, and the head with
  // its ear in line with the back of the head.
  _Piece([
    const _Part(_Sector(Offset(37 + _kx, 84), 40, 270, 90)),
    const _Part(_Ring(Offset(37 + _kx, 84), 32.5, 40, 270, 90), _Tone.accent),
    _Part(_horseHead),
    const _Part(_Disc(43 + _kx, 40, 2.9), _Tone.mark),
    _Part(_plinth(30, 50 + _kx)),
  ]),
  // A ball on a compass-drawn mitre, cut through on the diagonal, over a
  // collar and a trapezoid.
  _Piece(
    [
      const _Part(_Disc(50, 19, 5.8)),
      const _Part(_Mitre(50, 44, 16, 23)),
      _Part(_Poly([_o(33, 84), _o(67, 84), _o(58, 62), _o(42, 62)])),
      const _Part(_Box(36, 58.5, 64, 64.5)),
      _Part(_plinth(25)),
    ],
    cutThrough: const _Mitre(50, 44, 16, 23),
    cutAt: const Offset(50, 42),
    cutAngle: -38,
    cutWidth: 8,
  ),
  // Square merlons behind a band that stands proud of them, on a block,
  // a square window.
  _Piece([
    for (final l in const [25.0, 44.5, 64.0]) _Part(_Box(l, 21, l + 11, 35)),
    const _Part(_Box(29, 41, 71, 84)),
    const _Part(_Box(22, 33, 78, 43)),
    const _Part(_Box(43, 56, 57, 70), _Tone.accent),
    _Part(_plinth(29)),
  ]),
  // Five isosceles points standing on an arched band, each square to the
  // arc, so the crown fans out from one compass centre; an orb on the
  // centre point; a column pinched under the band.
  _Piece([
    for (final k in const [-2, 2, -1, 1, 0]) _Part(_ray(k)),
    const _Part(_Disc(50, 15.5, 5.6), _Tone.accent),
    _Part(_Poly([_o(32, 84), _o(68, 84), _o(58, 48), _o(42, 48)])),
    const _Part(_Ring(_crown, 26, 34, 270 - 42, 84)),
    _Part(_plinth(29)),
  ]),
  // A cross behind a dome; in the dome a half sun rising off the band.
  _Piece([
    const _Part(_Both(_Box(45.5, 7, 54.5, 36), _Box(37, 13, 63, 22))),
    const _Part(_Sector(Offset(50, 48), 18.5, 180, 180)),
    const _Part(_Sector(Offset(50, 48), 8.5, 180, 180), _Tone.accent),
    _Part(_Poly([_o(31, 84), _o(69, 84), _o(59, 51), _o(41, 51)])),
    const _Part(_Box(29, 48, 71, 55)),
    _Part(_plinth(29)),
  ]),
];

/// The pieces at feed sizes, where only the silhouette reads: chunkier
/// parts and openings sized in device pixels ([u] glyph units each).
_Piece _smallPiece(int kind, double u) => switch (kind) {
  0 => _Piece([
    _Part(_Poly([_o(30, 84), _o(70, 84), _o(58, 57), _o(42, 57)])),
    const _Part(_Disc(50, 44, 17)),
    _Part(_plinth(25)),
  ]),
  1 => _Piece([
    _Part(_Poly([_o(33 + _kx, 35), _o(40 + _kx, 17), _o(50 + _kx, 31)])),
    const _Part(_Sector(Offset(37 + _kx, 84), 40.5, 270, 90)),
    _Part(_taper(_o(54 + _kx, 38), 14, _o(15 + _kx, 61), 8)),
    _Part(_plinth(30, 50 + _kx)),
  ]),
  2 => _Piece([
    const _Part(_Disc(50, 17.5, 7)),
    const _Part(_Mitre(50, 45, 18, 25)),
    _Part(_Poly([_o(31, 84), _o(69, 84), _o(58, 60), _o(42, 60)])),
    _Part(_plinth(26)),
  ]),
  3 => () {
    // Crenels at least three device pixels wide, so a gap survives the
    // keyline on both sides.
    final gap = math.max(11.0, 3.2 * u);
    final w = (56 - 2 * gap) / 3;
    return _Piece([
      for (var k = 0; k < 3; k++)
        _Part(_Box(22 + k * (w + gap), 19, 22 + k * (w + gap) + w, 35)),
      const _Part(_Box(27, 40, 73, 84)),
      const _Part(_Box(22, 32, 78, 44)),
      _Part(_plinth(29)),
    ]);
  }(),
  // Three tall points with deep V gaps, the outer two standing nearly
  // upright like the large crown's, on a band over a pinched waist.
  4 => _Piece([
    _Part(_Poly([_o(27, 48), _o(21, 19), _o(41, 48)])),
    _Part(_Poly([_o(59, 48), _o(79, 19), _o(73, 48)])),
    _Part(_Poly([_o(38, 48), _o(50, 16), _o(62, 48)])),
    const _Part(_Disc(50, 15.5, 7)),
    _Part(_Poly([_o(30, 84), _o(70, 84), _o(59, 50), _o(41, 50)])),
    const _Part(_Box(21, 42, 79, 52)),
    _Part(_plinth(29)),
  ]),
  _ => _Piece([
    const _Part(_Both(_Box(44, 8, 56, 36), _Box(35, 13.5, 65, 25.5))),
    const _Part(_Sector(Offset(50, 51), 20, 180, 180)),
    _Part(_Poly([_o(30, 84), _o(70, 84), _o(59, 54), _o(41, 54)])),
    const _Part(_Box(27, 48, 73, 56)),
    _Part(_plinth(29)),
  ]),
};

// ---------------------------------------------------------------- pieces

/// Level of detail from the device-pixel size of a square: one keylined
/// silhouette below 34 px, joints and the second ink from 34, the stock
/// and the ink lying on it from 80.
int _lod(double px) => px >= 80 ? 2 : (px >= 34 ? 1 : 0);

void _paintPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final lod = _lod(pixelSize);
  final u = 100 / pixelSize; // glyph units per device pixel
  // One keyline weight for the whole print: poster weight, centred on each
  // edge, never under one and a half device pixels. Under 20 px squares it
  // stops growing, so the ink keeps clear of the atlas cell's edge.
  final key = lod == 0 ? (1.5 * u).clamp(4.0, 8.0) : math.max(3.6, 1.5 * u);
  final half = key / 2;
  final fill = Paint()..isAntiAlias = true;
  final keyline =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = key
        ..strokeJoin = StrokeJoin.miter
        ..strokeMiterLimit = 4
        ..color = _Ink.black;

  if (lod == 0) {
    // Feed sizes: the silhouette alone, keylined, both sides one size.
    final body = _union(
      _smallPiece(kindIndex, u).parts.map((p) => p.prim.at(0)),
    );
    c.drawPath(body, fill..color = black ? _Ink.black : _Ink.sheet);
    c.drawPath(body, keyline);
    return;
  }

  final piece = _pieces[kindIndex];
  Path? behind;
  // Black: the inside of the solids, two device pixels clear of the rim,
  // where the ink may starve without nibbling the silhouette.
  Path? solid;
  // At reading size the sheet and the ochre lie under the lay's clouds, so
  // they are laid that much lighter and average their own colour.
  final lay = lod == 2 ? _Stock.layDepth / 2 : 0.0;
  final sheet = _underLay(_Ink.sheet, lay);
  final ochre = _underLay(_Ink.ochre, lay);
  if (!black) {
    // The sheet under the keyline, primitive by primitive, back to front:
    // each is filled and its own outline printed, and the ones in front
    // cover what they hide. Where a primitive lies over others its edge
    // stays as a joint, where it is the silhouette it is the keyline, and
    // both are the same weight from the same exact geometry, so they meet
    // flush.
    for (final part in piece.parts) {
      final shape = part.prim.at(0);
      fill.color = switch (part.tone) {
        _Tone.body => sheet,
        _Tone.accent => ochre,
        _Tone.mark => _Ink.black,
      };
      c.drawPath(shape, fill);
      if (part.tone == _Tone.mark) continue;
      c.drawPath(shape, keyline);
      // The printed area, for the stock's tooth.
      if (lod == 2) {
        final grown = part.prim.at(half);
        behind =
            behind == null
                ? grown
                : Path.combine(PathOperation.union, behind, grown);
      }
    }
  } else {
    // Solid blocks, each grown by half the keyline so the side stands the
    // same size as white, each knocked out of the blocks behind it by a
    // hairline of sheet. The hairline follows the grown edge, so it runs
    // right through the rim. The second ink is reversed out to the sheet
    // inside a full keyline's width of black.
    final hairline =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.2, 1.1 * u)
          ..color = _Ink.sheet;
    final flood = lod == 2 ? _Ink.blackFlood : _Ink.black;
    for (var i = 0; i < piece.parts.length; i++) {
      final part = piece.parts[i];
      if (part.tone == _Tone.mark) {
        c.drawPath(part.prim.at(0), fill..color = _Ink.sheet);
        continue;
      }
      final grown = part.prim.at(half);
      c.drawPath(grown, fill..color = flood);
      if (part.tone == _Tone.accent) {
        c.drawPath(part.prim.at(-half), fill..color = _Ink.sheet);
      } else if (behind != null) {
        c.save();
        c.clipPath(behind);
        c.drawPath(grown, hairline);
        c.restore();
      }
      behind =
          behind == null
              ? grown
              : Path.combine(PathOperation.union, behind, grown);
      if (lod == 2 && part.tone == _Tone.body) {
        final inside = part.prim.at(half - 2 * u);
        solid =
            solid == null
                ? inside
                : Path.combine(PathOperation.union, solid, inside);
      }
    }
  }

  // A cut, printed in the second ink with the keyline down both sides. On
  // black it is a true cut, the sheet running out through the rim. On white
  // the ochre stops inside the rim's keyline, so the silhouette stays
  // closed even on an ochre last-move square.
  final through = piece.cutThrough;
  if (through != null) {
    final band = _strip(piece.cutAt, piece.cutAngle, piece.cutWidth);
    c.save();
    c.clipPath(through.at(black ? half : -half));
    c.drawPath(band, fill..color = black ? _Ink.sheet : ochre);
    // On a black solid the keyline is the solid's own ink.
    if (black && lod == 2) keyline.color = _Ink.blackFlood;
    c.drawPath(band, keyline);
    c.restore();
  }

  if (lod == 2) _paintStock(c, kindIndex, black, u, behind!, solid);
}

/// The print on uncoated stock, over a finished piece at reading size.
/// Every pass is a texture inside the printed area; no edge moves, so the
/// keylines stay as sharp as the geometry.
///
/// Each piece is pulled from its own part of the sheet, so no two kinds
/// share a cloud. The pieces of one kind are one print, so every texture
/// here is kept too fine or too faint for that to show.
void _paintStock(
  Canvas c,
  int kind,
  bool black,
  double u,
  Path printed,
  Path? solid,
) {
  final sx = (kind * 23 + (black ? 61 : 0)) % _Stock.size;
  final sy = (kind * 41 + (black ? 19 : 0)) % _Stock.size;
  // The ink lay: a few glyph units per texel, sampled smooth, so the cloud
  // runs a dozen units across a piece.
  const lay = 2.2;
  if (black) {
    // A flood of black never lies quite even on uncoated stock: it thins in
    // clouds, and the sheet comes up through it.
    c.drawPath(
      printed,
      _texture(_Stock.layLight, lay, sx, sy, 1, smooth: true),
    );
    // Where it starves, a fine grain of bare stock. It stops short of the
    // rim, where the ink squeezes out solid under the block's edge.
    if (solid != null) {
      c.drawPath(solid, _texture(_Stock.starve, u, sx, sy, 1));
    }
  } else {
    // The bare sheet is not even either: its fibres cloud it, and the ochre
    // plate lies heavier in places.
    c.drawPath(printed, _texture(_Stock.layDark, lay, sx, sy, 1, smooth: true));
  }
  // The tooth, one texel per device pixel whatever the piece's size, over
  // everything as a dither.
  c.drawPath(printed, _texture(_Stock.tooth, u, sx, sy, 0.9));
}

/// A paint that prints [tile], [texel] glyph units to a texel, shifted by
/// ([sx], [sy]) whole texels.
Paint _texture(
  Image tile,
  double texel,
  int sx,
  int sy,
  double strength, {
  bool smooth = false,
}) {
  final m = Float64List.fromList([
    texel, 0, 0, 0, //
    0, texel, 0, 0,
    0, 0, 1, 0,
    -sx * texel, -sy * texel, 0, 1,
  ]);
  return Paint()
    ..shader = ImageShader(
      tile,
      TileMode.repeated,
      TileMode.repeated,
      m,
      filterQuality: smooth ? FilterQuality.medium : FilterQuality.none,
    )
    ..color = Color.fromRGBO(0, 0, 0, strength);
}

/// [ink] laid lighter by [depth], the lay's mean darkening, so that under
/// the lay it averages [ink].
Color _underLay(Color ink, double depth) {
  if (depth == 0) return ink;
  final k = 1 - depth;
  return Color.from(
    alpha: ink.a,
    red: (ink.r / k).clamp(0, 1),
    green: (ink.g / k).clamp(0, 1),
    blue: (ink.b / k).clamp(0, 1),
  );
}

// ---------------------------------------------------------------- texture

/// The stock and the ink on it, as tiles that repeat without a seam, each
/// built once.
abstract final class _Stock {
  static const int size = 128;

  /// The tooth of uncoated stock, as a stochastic screen prints it: every
  /// texel a little darker than the paper, by an even random amount. One
  /// device pixel per texel.
  static final Image tooth = _tile(() {
    final rng = math.Random(1923);
    return Float32List.fromList([
      for (var i = 0; i < size * size; i++)
        0.1 * ((rng.nextDouble() * 8).floor() + 0.5) / 8,
    ]);
  }(), const Color(0xFF000000));

  /// The ink lay, 0..1: a flood of ink on uncoated stock lies in clouds, a
  /// broad one with a finer one in it.
  static final Float32List _lay = () {
    final rng = math.Random(1919);
    Float32List noise() {
      final a = Float32List(size * size);
      for (var i = 0; i < a.length; i++) {
        a[i] = rng.nextDouble();
      }
      return a;
    }

    final broad = _standard(_blur(noise(), 4, 3));
    final fine = _standard(_blur(noise(), 1, 2));
    final out = Float32List(size * size);
    for (var i = 0; i < out.length; i++) {
      out[i] = (0.5 + (0.85 * broad[i] + 0.5 * fine[i]) / 4).clamp(0, 1);
    }
    return out;
  }();

  /// How deep the lay darkens at its heaviest. It averages half of this.
  static const double layDepth = 0.075;

  /// The lay as a darkening: the sheet's fibres, and a plate lying heavier.
  static final Image layDark = _tile(
    Float32List.fromList([for (final v in _lay) layDepth * v]),
    const Color(0xFF000000),
  );

  /// The lay as the sheet coming up through a black that has thinned. It is
  /// kept faint: every black piece of a kind is the same print, so a cloud
  /// that showed would repeat across the board like a decal.
  static final Image layLight = _tile(
    Float32List.fromList([for (final v in _lay) 0.04 * v * v]),
    _Ink.sheet,
  );

  /// Ink starvation, as a print grain: every texel of a black solid lets a
  /// little of the bare sheet through, a random amount, a touch more where
  /// the lay runs thin. Dense and shallow, with no texel standing out, so it
  /// reads as grain, never as dust, and has no feature to repeat. One device
  /// pixel per texel.
  static final Image starve = () {
    final rng = math.Random(1928);
    final a = Float32List(size * size);
    for (var i = 0; i < a.length; i++) {
      final r = rng.nextDouble();
      a[i] = 0.07 * r * r * (0.6 + 0.8 * _lay[i]);
    }
    return _tile(a, _Ink.sheet);
  }();

  /// A blur on the torus: [passes] box blurs [r] texels wide, each way,
  /// each a running sum, so its cost does not grow with [r].
  static Float32List _blur(Float32List a, int r, int passes) {
    var src = a;
    final w = 2 * r + 1;
    for (var p = 0; p < passes * 2; p++) {
      // Even passes run along the rows, odd ones down the columns: texel k
      // of line j is at j * line + k * step.
      final step = p.isEven ? 1 : size;
      final line = p.isEven ? size : 1;
      final dst = Float32List(size * size);
      for (var j = 0; j < size; j++) {
        final o = j * line;
        var s = 0.0;
        for (var k = -r; k <= r; k++) {
          s += src[o + (k % size) * step];
        }
        for (var k = 0; k < size; k++) {
          dst[o + k * step] = s / w;
          s +=
              src[o + ((k + r + 1) % size) * step] -
              src[o + ((k - r) % size) * step];
        }
      }
      src = dst;
    }
    return src;
  }

  /// [a] shifted and scaled, in place, to mean 0, standard deviation 1.
  static Float32List _standard(Float32List a) {
    var mean = 0.0;
    for (final v in a) {
      mean += v;
    }
    mean /= a.length;
    var variance = 0.0;
    for (final v in a) {
      variance += (v - mean) * (v - mean);
    }
    final sd = math.sqrt(variance / a.length);
    for (var i = 0; i < a.length; i++) {
      a[i] = (a[i] - mean) / sd;
    }
    return a;
  }

  /// A tile of [ink], each texel at the opacity [alpha] gives it.
  static Image _tile(Float32List alpha, Color ink) {
    final buckets = <int, List<double>>{};
    for (var i = 0; i < alpha.length; i++) {
      final a = (alpha[i] * 255).round();
      if (a <= 0) continue;
      (buckets[a] ??= <double>[])
        ..add(i % size + 0.5)
        ..add(i ~/ size + 0.5);
    }
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final dot =
        Paint()
          ..isAntiAlias = false
          ..strokeCap = StrokeCap.square
          ..strokeWidth = 1;
    for (final MapEntry(key: a, value: pts) in buckets.entries) {
      c.drawRawPoints(
        PointMode.points,
        Float32List.fromList(pts),
        dot..color = ink.withAlpha(a),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size, size);
    picture.dispose();
    return image;
  }
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: a concrete plate and a
/// red plate on one sheet, in register, with the stock's tooth coming up
/// as the squares grow. Baked once per size.
void _paintSurface(Canvas c, double side) {
  final sq = side / 8;
  final board = Rect.fromLTWH(0, 0, side, side);
  final red = Path();
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      if ((file + rank).isOdd) continue;
      red.addRect(Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq));
    }
  }
  c.save();
  c.clipRect(board);
  c.drawRect(board, Paint()..color = _Ink.concrete);
  final grain = _smooth(40, 110, sq);
  // The red plate is inked so that under the clouds of its lay it averages
  // the theme's red: the lay moves it both ways, not only darker.
  c.drawPath(
    red,
    Paint()..color = _underLay(_Ink.red, _Stock.layDepth / 2 * grain),
  );
  if (grain > 0) {
    // The red is a flood of ink, and lies a little heavier in clouds. The
    // cloud is turned off the grid, so where the tile repeats it never
    // lines up with the squares.
    c.drawPath(
      red,
      Paint()
        ..shader = ImageShader(
          _Stock.layDark,
          TileMode.repeated,
          TileMode.repeated,
          _turned(sq / 30, 17),
          filterQuality: FilterQuality.medium,
        )
        ..color = Color.fromRGBO(0, 0, 0, grain),
    );
    // The tooth over both plates, as a dither.
    c.drawRect(
      board,
      Paint()
        ..shader = ImageShader(
          _Stock.tooth,
          TileMode.repeated,
          TileMode.repeated,
          _turned(1, 0),
        )
        ..color = Color.fromRGBO(0, 0, 0, grain),
    );
  }
  c.restore();
}

/// A texture matrix: [scale] device pixels to a texel, turned [deg].
Float64List _turned(double scale, double deg) {
  final cos = math.cos(_rad(deg)) * scale;
  final sin = math.sin(_rad(deg)) * scale;
  return Float64List.fromList([
    cos, sin, 0, 0, //
    -sin, cos, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);
}
