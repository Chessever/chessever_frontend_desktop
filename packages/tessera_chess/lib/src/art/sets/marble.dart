// Marble: pietra dura, the Florentine craft of cutting polished stone and
// fitting stones of different colours together so tightly that the joints
// vanish.
//
// A piece is a profile sawn from one slab and polished flat on its face.
// White pieces are statuary marble, a white with soft grey veins that braid,
// sink and surface again; black pieces are Marquina, a black limestone
// crossed by crisp white calcite. Three rules of the craft shape every piece:
//
//  * It is built of stones, not painted. Each piece is set with courses of
//    the opposite stone the way a Florentine facade is banded: a fillet
//    across the plinth like the floor's joints, a collar under the head, the
//    rook's door and string course, the bishop's slit, the royal lozenges.
//    They are flush with the face and sit in a fine joint; at full size a
//    broad course shows its own stone, a soft wisp of calcite dying out in
//    Marquina or a breath of mist in statuary.
//  * The cutter chooses where in the slab each piece comes from. Its main
//    vein runs continuously through the body along a line that suits the
//    piece (across the knight's neck, level through the rook like a building
//    stone) and clears every head, eye and inlay by a margin. Only a faint
//    vein crosses a head, where one would otherwise be blank stone.
//  * Stone is brittle, so nothing thin sticks out. The cross is stout, the
//    crown points end in beads, the ear is a rounded stub, and every piece
//    stands on a heavy plinth.
//
// The face carries one broad, low sheen from the upper-left light, the same
// polish the floor has, and a thin eased edge (the arris) that catches the
// light only where it faces it. White stone lets a little warm light through
// to its far edges. There is no side, no rim, no gloss streak: a piece is a
// flat stone with a tight shadow cast down and to the right.
//
// Every piece lives in a 100 x 100 box, base at y = 88.5. Below 30 device
// pixels a piece is its silhouette and the rook's door; the courses, eye and
// jewels come in from 30, the main vein from ~36, the full stone (clouds,
// branches, warmth, the inlays' own veins and joints) from 64 and the
// plinth fillet only at hero sizes, from 108.
//
// The floor is two stones: honey Botticino, laid down in soft beds and thin
// laminae, against Verde Alpi, a green serpentine breccia (angular clasts
// healed by paler seams and cut by the odd bold calcite vein). Every square
// is cut from a different part of its slab, the squares are divided by thin
// fillets of white marble, and the floor carries the pieces' polish.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

/// Polished stone pieces. Dense and heavy: they are pushed across the
/// polished floor without lifting and stop dead, a taken piece tips over on
/// its plinth, and a promoted pawn sinks into the floor while the new stone
/// rises out of it.
final TesseraPieceSet marblePieces = TesseraPieceSet.custom(
  id: 'marble',
  painter: paintMarblePiece,
  motion: const TesseraMotion(
    // Too heavy to lift for a move: slow to start and stop, slid across
    // polished stone with no arc.
    flight: TesseraFlight.heavy,
    // Stone on polished stone has no give and no bounce.
    landing: TesseraLanding.click,
    // A struck stone piece does not break, it is knocked over.
    capture: TesseraCapture.topple,
    // Pieces and floor are the same material: the new piece comes up out
    // of the square as if cut from it.
    promotion: TesseraPromotion.rise,
    tempo: 1.15,
  ),
  sounds: const TesseraSoundSet.builtIn('marble'),
);

/// Botticino and Verde Alpi squares divided by white marble fillets.
const TesseraBoardTheme marbleBoard = TesseraBoardTheme(
  id: 'marble',
  light: _Stone.botticino,
  dark: _Stone.verde,
  paintSurface: paintMarbleSurface,
  // Highlights lay green chalcedony, the translucent stone pietra dura cuts
  // for leaves, over the square. Verde comes up a lighter, cooler jade
  // (about 2:1 brighter) and honey turns pale celadon, so the two squares
  // of a move read as one stone; the clasts and veins show through it. A
  // warm stone would muddy the green to olive, a pale veil would fog it.
  lastMove: Color(0x7378D0A6),
  selected: Color(0x9478D0A6),
  destination: Color(0x5C0B1510),
  premove: Color(0x590B1510),
  // Rosso: a red stone, laid at 62% over the floor.
  check: Color(0xFFA63A29),
  veil: Color(0x4D0B120E),
  arrows: [
    Color(0xD9B0442E), // rosso
    Color(0xD9CFA143), // giallo di Siena
    Color(0xD9607C8C), // bardiglio
    Color(0xD9EFEAE0), // statuario
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Stone {
  // Statuary marble, veined warm like Calacatta so it belongs to the
  // Botticino floor rather than reading as grey porcelain.
  static const statuario = Color(0xFFF4F2EE);
  static const statuarioVein = Color(0xFF7A6A55);
  static const statuarioMist = Color(0xFFB3A48C);
  static const statuarioWarm = Color(0xFFE4C6A3);
  static const statuarioCloudWarm = Color(0xFFEBE1D2);
  static const statuarioCloudCool = Color(0xFFE2DDD3);

  // Nero Marquina.
  static const marquina = Color(0xFF151413);
  static const marquinaVein = Color(0xFFEDE8E0);
  static const marquinaCloud = Color(0xFF2B2826);
  static const marquinaArris = Color(0xFF7A736B);
  static const marquinaArrisPeak = Color(0xFF948C83);

  // Bardiglio, a grey marble, for the knight's mane; on a black knight a
  // dark grey stone a step off Marquina, so it reads as an inlay and never
  // as a gloss streak.
  static const bardiglio = Color(0xFF8D9297);
  static const bardiglioDark = Color(0xFF3A3633);

  // The floor.
  static const botticino = Color(0xFFDAC7A2);
  static const botticinoPale = Color(0xFFE9DCBE);
  static const botticinoDeep = Color(0xFFC6AD84);
  // Verde Alpi, honed a step lighter than raw serpentine so Marquina still
  // stands off it (about 2.3:1) while statuary keeps above 7:1.
  static const verde = Color(0xFF375645);
  static const verdeDeep = Color(0xFF274336);
  static const verdePale = Color(0xFF486C57);
  static const verdeMatrix = Color(0xFF6E8F78);
  // Calcite healed into serpentine: a pale green-white, not a glassy white.
  static const calcite = Color(0xFFCFDACB);
  static const fillet = Color(0xFFF2EFE8);

  /// The shadow a piece throws on the floor: a dark neutral.
  static const shadow = Color(0x700B0907);
}

Color _alpha(Color c, double a) => c.withValues(alpha: (c.a * a).clamp(0, 1));

Color _scale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// ---------------------------------------------------------------- geometry

Path _circle(double cx, double cy, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

Path _rrect(double l, double t, double r, double b, double radius) =>
    Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

Path _and(Path a, Path b) => Path.combine(PathOperation.intersect, a, b);

/// [p] turned by [angle] radians about [center].
Path _turned(Path p, Offset center, double angle) {
  final cs = math.cos(angle);
  final sn = math.sin(angle);
  return p.transform(
    Float64List.fromList([
      cs, sn, 0, 0, //
      -sn, cs, 0, 0,
      0, 0, 1, 0,
      center.dx - cs * center.dx + sn * center.dy,
      center.dy - sn * center.dx - cs * center.dy,
      0,
      1,
    ]),
  );
}

Offset _cubic(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final m = 1 - t;
  return p0 * (m * m * m) +
      p1 * (3 * m * m * t) +
      p2 * (3 * m * t * t) +
      p3 * (t * t * t);
}

/// Continues [p] (already at `pts.first`) smoothly through [pts].
void _through(Path p, List<Offset> pts) {
  for (var i = 1; i < pts.length - 1; i++) {
    final m = Offset.lerp(pts[i], pts[i + 1], 0.5)!;
    p.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
  }
  p.lineTo(pts.last.dx, pts.last.dy);
}

/// A ribbon of [halfWidths] either side of the line through [pts].
Path _ribbon(List<Offset> pts, List<double> halfWidths) {
  final n = pts.length;
  final left = <Offset>[];
  final right = <Offset>[];
  for (var i = 0; i < n; i++) {
    var d = pts[math.min(n - 1, i + 1)] - pts[math.max(0, i - 1)];
    final len = d.distance;
    d = len == 0 ? const Offset(1, 0) : d / len;
    final nrm = Offset(-d.dy, d.dx) * halfWidths[i];
    left.add(pts[i] + nrm);
    right.add(pts[i] - nrm);
  }
  final p = Path()..moveTo(left.first.dx, left.first.dy);
  _through(p, left);
  p.lineTo(right.last.dx, right.last.dy);
  _through(p, right.reversed.toList());
  return p..close();
}

/// A ribbon along [pts] that swells to [half] in the middle and tapers to
/// nothing at both ends: an incised line or a laid sliver.
Path _taper(List<Offset> pts, double half, {double power = 0.6}) =>
    _ribbon(pts, [
      for (var i = 0; i < pts.length; i++)
        half * math.pow(math.sin(math.pi * i / (pts.length - 1)), power),
    ]);

/// Points along a Catmull-Rom spline through [knots], about [step] apart.
List<Offset> _spline(List<Offset> knots, {double step = 1.2}) {
  final pts = <Offset>[];
  final n = knots.length;
  for (var i = 0; i < n - 1; i++) {
    final p0 = knots[math.max(0, i - 1)];
    final p1 = knots[i];
    final p2 = knots[i + 1];
    final p3 = knots[math.min(n - 1, i + 2)];
    final m = math.max(2, ((p2 - p1).distance / step).ceil());
    for (var k = 0; k < m; k++) {
      final t = k / m;
      final t2 = t * t;
      final t3 = t2 * t;
      pts.add(
        (p1 * 2 +
                (p2 - p0) * t +
                (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
                (p1 * 3 - p0 - p2 * 3 + p3) * t3) *
            0.5,
      );
    }
  }
  pts.add(knots.last);
  return pts;
}

// ---------------------------------------------------------------- veins

/// One vein: a line that wanders through the stone, pinching, swelling, and
/// in places sinking out of sight before it surfaces again.
final class _Vein {
  _Vein(this.points, this.widths);

  final List<Offset> points;

  /// Half widths, tapered.
  final List<double> widths;

  /// The vein as a filled ribbon, [grow] times as wide. Where the vein is
  /// visible it is never thinner than [minHalf].
  Path ribbon({double grow = 1, double minHalf = 0}) => _ribbon(points, [
    for (final w in widths)
      w <= 0 ? 0 : math.max(w * grow, minHalf * _smooth(0, 0.12, w)),
  ]);

  double angleAt(int i) {
    final a = points[math.max(0, i - 1)];
    final b = points[math.min(points.length - 1, i + 1)];
    return math.atan2(b.dy - a.dy, b.dx - a.dx);
  }
}

/// The half widths of a vein of [n] points: pinching and swelling, tapered
/// at the ends (only at the tip for a [branch]), and with [sink] fading in
/// and out along its length.
List<double> _profile(
  math.Random rng,
  int n,
  double width, {
  bool branch = false,
  bool sink = false,
}) {
  final widths = <double>[];
  var w = 1.0;
  var dw = 0.0;
  var e = 1.0;
  var de = 0.0;
  for (var i = 0; i < n; i++) {
    dw = dw * 0.8 + (rng.nextDouble() - 0.5) * 0.22;
    w = (w + dw).clamp(0.4, 1.6);
    if (sink) {
      de = de * 0.9 + (rng.nextDouble() - 0.5) * 0.08;
      e = (e + de).clamp(-0.3, 1.2);
    }
    final t = i / (n - 1);
    final ends = branch ? (1 - t) / 0.4 : math.min(t, 1 - t) / 0.12;
    widths.add(width * w * _smooth(0, 1, ends) * _smooth(0, 0.7, e));
  }
  return widths;
}

/// A vein laid along [lane], a line the cutter chose through the piece: it
/// wanders off the lane a little and, if [crisp], breaks at small angles
/// the way calcite fills a crack. [shift] lays it beside the lane, for the
/// second thread of a braided vein.
_Vein _alongLane(
  math.Random rng,
  List<Offset> lane,
  double width, {
  bool sink = false,
  bool crisp = false,
  double shift = 0,
}) {
  final pts = _spline(lane);
  final n = pts.length;
  final out = <Offset>[];
  var off = shift;
  var doff = 0.0;
  for (var i = 0; i < n; i++) {
    var d = pts[math.min(n - 1, i + 1)] - pts[math.max(0, i - 1)];
    d = d / d.distance;
    doff = doff * 0.86 + (rng.nextDouble() - 0.5) * (crisp ? 0.1 : 0.16);
    off += doff + (shift - off) * 0.06;
    var p = pts[i] + Offset(-d.dy, d.dx) * off;
    if (crisp) {
      p += Offset(rng.nextDouble() - 0.5, rng.nextDouble() - 0.5) * 0.4;
    }
    out.add(p);
  }
  return _Vein(out, _profile(rng, n, width, sink: sink));
}

/// Walks a vein from [start] along [angle] for [length]. A healed
/// [fracture] runs straight and breaks at angles; a vein laid down in the
/// bed meanders.
_Vein _walk(
  math.Random rng,
  Offset start,
  double angle,
  double length,
  double width, {
  double wander = 0.1,
  double step = 1.4,
  bool branch = false,
  bool sink = false,
  bool fracture = false,
}) {
  final n = math.max(4, (length / step).round());
  final drift = fracture ? wander * 0.3 : wander;
  final kinks = fracture ? 0.07 : 0.025;
  final kink = fracture ? 0.9 : 0.5;
  final pts = <Offset>[start];
  var a = angle;
  var da = 0.0;
  var p = start;
  for (var i = 0; i < n; i++) {
    da = da * 0.88 + (rng.nextDouble() - 0.5) * drift;
    if (rng.nextDouble() < kinks) a += (rng.nextDouble() - 0.5) * kink;
    a += da + (angle - a) * 0.04;
    p += Offset(math.cos(a), math.sin(a)) * step;
    pts.add(p);
  }
  return _Vein(pts, _profile(rng, n + 1, width, branch: branch, sink: sink));
}

/// The branches [parent] throws, down to capillaries (level 2).
void _branches(
  math.Random rng,
  List<(_Vein, int)> out,
  _Vein parent,
  int level, {
  required int count,
  required double length,
  required double spread,
  bool sink = false,
  bool fracture = false,
}) {
  if (level > 2) return;
  for (var k = 0; k < count; k++) {
    final j = (parent.points.length * (0.15 + rng.nextDouble() * 0.7)).floor();
    final side = rng.nextBool() ? 1.0 : -1.0;
    final v = _walk(
      rng,
      parent.points[j],
      parent.angleAt(j) + side * (0.25 + rng.nextDouble() * spread),
      length * (0.5 + rng.nextDouble() * 0.6),
      math.max(parent.widths[j], 0.2) * 0.55,
      wander: 0.1,
      branch: true,
      sink: sink,
      fracture: fracture,
    );
    out.add((v, level));
    _branches(
      rng,
      out,
      v,
      level + 1,
      count: 1,
      length: length * 0.5,
      spread: spread,
      sink: sink,
      fracture: fracture,
    );
  }
}

/// Veins laid across [area] along [grain], as if [area] were a window on a
/// larger slab: each one enters on one side and leaves on the other.
List<_Vein> _veinsAcross(
  math.Random rng,
  Rect area,
  double grain, {
  required int count,
  required double width,
  bool sink = false,
  bool fracture = false,
}) {
  final dir = Offset(math.cos(grain), math.sin(grain));
  final across = Offset(-dir.dy, dir.dx);
  final c = area.center;
  var lo = double.infinity;
  var hi = -double.infinity;
  var back = double.infinity;
  var front = -double.infinity;
  for (final p in [
    area.topLeft,
    area.topRight,
    area.bottomLeft,
    area.bottomRight,
  ]) {
    final q = p - c;
    final x = q.dx * across.dx + q.dy * across.dy;
    final y = q.dx * dir.dx + q.dy * dir.dy;
    lo = math.min(lo, x);
    hi = math.max(hi, x);
    back = math.min(back, y);
    front = math.max(front, y);
  }
  return [
    for (var k = 0; k < count; k++)
      _walk(
        rng,
        c +
            across *
                (lo + (hi - lo) * (k + 0.2 + rng.nextDouble() * 0.6) / count) +
            dir * (back - 4),
        grain + (rng.nextDouble() - 0.5) * 0.3,
        (front - back) + 8,
        width * (0.7 + rng.nextDouble() * 0.6),
        wander: 0.06,
        sink: sink,
        fracture: fracture,
      ),
  ];
}

// ---------------------------------------------------------------- pieces

const double _foot = 88.5;

/// Top of the plinth every piece stands on.
const double _slabTop = 82.5;

/// The plinth every piece stands on, its top corners eased.
Path _slab(double half) =>
    Path()..addRRect(
      RRect.fromLTRBAndCorners(
        50 - half,
        _slabTop,
        50 + half,
        _foot,
        topLeft: const Radius.circular(2.6),
        topRight: const Radius.circular(2.6),
        bottomLeft: const Radius.circular(1.2),
        bottomRight: const Radius.circular(1.2),
      ),
    );

/// Where the plinth fillet comes in: the atlas bucket above 96 px, so a
/// board of 90 px squares (painted from the 96 bucket) keeps a clean plinth.
const double _filletPx = 108;

/// The course of the opposite stone let into the plinth: the same fillet
/// that divides the floor's squares. Fine, and shown only at hero sizes,
/// so with the plinth's edge and the shadow it never stacks into a stripe.
Path _plinthFillet(Path body) =>
    _and(body, Path()..addRect(const Rect.fromLTRB(0, 84.5, 100, 85.3)));

/// A body that spreads onto the plinth in a concave foot and narrows to a
/// waist at [waistY].
Path _stem(double baseHalf, double waistHalf, double waistY) {
  final rise = _slabTop + 0.5 - waistY;
  final run = baseHalf - waistHalf;
  return Path()
    ..moveTo(50 - baseHalf, _slabTop + 0.5)
    ..cubicTo(
      50 - baseHalf + run * 0.62,
      _slabTop - rise * 0.04,
      50 - waistHalf,
      waistY + rise * 0.42,
      50 - waistHalf,
      waistY,
    )
    ..lineTo(50 + waistHalf, waistY)
    ..cubicTo(
      50 + waistHalf,
      waistY + rise * 0.42,
      50 + baseHalf - run * 0.62,
      _slabTop - rise * 0.04,
      50 + baseHalf,
      _slabTop + 0.5,
    )
    ..close();
}

/// A collar: a course of stone round the waist, its corners only eased.
Path _collar(double half, double top, double bottom) =>
    _rrect(50 - half, top, 50 + half, bottom, 1.1);

/// A lozenge, [r] from its centre to each point.
Path _lozenge(double cx, double cy, double r) =>
    Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.86, cy)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.86, cy)
      ..close();

enum _Kind {
  /// The opposite stone, polished with the face.
  opposite,

  /// Bardiglio, a grey marble, honed matte.
  grey,

  /// A soft dark stone for the knight's eye: never pure black or white.
  eye,

  /// A line incised in the face and filled, like a cheek's contour.
  line,
}

/// A stone set into a piece, shown from [minPx] device pixels.
final class _Inlay {
  const _Inlay(this.path, this.kind, {this.minPx = 30, this.course = false});

  final Path path;
  final _Kind kind;
  final double minPx;

  /// A course broad enough to show its own stone at full size: a wisp of
  /// calcite in Marquina, a breath of mist in statuary.
  final bool course;
}

/// One piece as the cutter sees it: the profile, the stones set into it,
/// the head the veins keep clear of, and the lines in the slab its veins
/// follow.
final class _Cut {
  _Cut({
    required this.body,
    required this.inlays,
    required this.head,
    required this.statuario,
    required this.marquina,
    required this.mist,
    this.thread = const [],
  });

  final Path body;
  final List<_Inlay> inlays;

  /// Where no bold vein may run: the head, the face, the cross.
  final Path head;

  /// The main vein's line through a white piece, and through a black one.
  final List<Offset> statuario;
  final List<Offset> marquina;

  /// A faint vein sunk in a white piece, away from the main one, so the
  /// rest of the stone is stone too. Empty for none.
  final List<Offset> mist;

  /// A fine grey vein let across a white head too small for a mist, so it
  /// is not blank stone. Empty for none.
  final List<Offset> thread;

  late final Rect bounds = body.getBounds();

  final Map<int, (Path, Path)> _edges = {};

  /// Strips [e] wide along the face's edge: the one facing the upper-left
  /// light and the one turned from it. Cached per width.
  (Path, Path) edges(double e) {
    final key = (e * 40).round();
    return _edges.putIfAbsent(key, () {
      final w = key / 40;
      return (
        _minus(body, body.shift(Offset(w, w))),
        _minus(body, body.shift(Offset(-w, -w))),
      );
    });
  }

  final Map<int, Path> _arrises = {};

  /// A strip [e] wide where the face's edge looks up at the light, which
  /// stands high to the upper left: a vertical side gets about half of it.
  /// Cached per width.
  Path arris(double e) {
    final key = (e * 40).round();
    return _arrises.putIfAbsent(key, () {
      final w = key / 40;
      return _minus(body, body.shift(Offset(w * 0.55, w)));
    });
  }
}

/// Pawn, knight, bishop, rook, queen, king.
final List<_Cut> _cuts = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];

_Cut _pawn() {
  final head = _circle(50, 38.5, 12.2);
  final collar = _collar(11.5, 51, 55.6);
  final body = _union([_slab(19.5), _stem(15.5, 6.2, 55), collar, head]);
  return _Cut(
    body: body,
    inlays: [
      _Inlay(collar, _Kind.opposite, course: true),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    head: head,
    statuario: const [
      Offset(30, 92),
      Offset(39, 81),
      Offset(47, 72),
      Offset(54, 64),
      Offset(62, 58),
    ],
    marquina: const [
      Offset(63, 93),
      Offset(55, 79),
      Offset(48, 68),
      Offset(43, 59),
    ],
    // The head is small and the stem already carries the main vein: a
    // mist across either would read as a crease.
    mist: const [],
    // So the head gets a fine vein instead: the stem's vein surfacing again
    // past the collar, wavering up across the ball and sinking before it
    // reaches the far side. One smooth arc across a ball reads as a seam.
    thread: const [
      Offset(58.5, 51.5),
      Offset(55, 47.5),
      Offset(54, 43),
      Offset(50.5, 39.5),
      Offset(48.5, 35),
      Offset(44.5, 31.5),
    ],
  );
}

_Cut _knight() {
  // A horse's head and neck in one block, held up, with the round of the
  // jaw cut clear of the throat. The ear is a short rounded stub and the
  // muzzle blunt: a thin point would snap off under the saw.
  const crest1 = [
    Offset(50.8, 16.2),
    Offset(60, 18.5),
    Offset(69, 27),
    Offset(71.5, 41),
  ];
  const crest2 = [
    Offset(71.5, 41),
    Offset(73.5, 52),
    Offset(72.5, 70),
    Offset(70, 83),
  ];
  final head =
      Path()
        ..moveTo(31, 83)
        // Chest, rising into the front of the neck and up to the throat.
        ..cubicTo(30.5, 76.5, 33, 70.5, 38.6, 66.4)
        ..cubicTo(42.2, 64, 45.4, 62.4, 46.8, 58.6)
        // The jowl: the round back of the jaw, then the jaw to the chin.
        ..cubicTo(46, 62.4, 41.2, 63.4, 37.2, 61.6)
        ..cubicTo(34.6, 60.4, 32.2, 58.2, 29.4, 57.2)
        ..cubicTo(26.8, 56.3, 24.2, 56.4, 22.2, 55.8)
        // The lower lip, the mouth, the upper lip.
        ..cubicTo(20.3, 55.2, 19.3, 53.8, 19.6, 52.2)
        ..lineTo(22.4, 50.9)
        ..lineTo(17.9, 49.8)
        // The muzzle, then the long straight face to the brow.
        ..cubicTo(15.6, 49, 14.9, 45.8, 15.9, 43.5)
        ..cubicTo(17, 41.2, 19.2, 39.6, 21.5, 38)
        ..cubicTo(26, 33.8, 31, 29.2, 35.5, 25)
        ..cubicTo(38, 22.5, 40, 19.5, 41.3, 16.5)
        // The ear: a short stub, rounded.
        ..cubicTo(42.2, 13.5, 43.2, 10.6, 44.8, 8.6)
        ..cubicTo(46.2, 7, 48.6, 7.6, 49, 9.8)
        ..cubicTo(49.4, 12, 49.8, 14.2, crest1[0].dx, crest1[0].dy)
        ..cubicTo(
          crest1[1].dx,
          crest1[1].dy,
          crest1[2].dx,
          crest1[2].dy,
          crest1[3].dx,
          crest1[3].dy,
        )
        ..cubicTo(
          crest2[1].dx,
          crest2[1].dy,
          crest2[2].dx,
          crest2[2].dy,
          crest2[3].dx,
          crest2[3].dy,
        )
        ..close();
  final body = _union([_slab(21), head]);

  // The mane: one sliver of grey marble laid along the crest.
  final crest = [
    for (var i = 0; i <= 16; i++)
      _cubic(crest1[0], crest1[1], crest1[2], crest1[3], i / 16),
    for (var i = 1; i <= 16; i++)
      _cubic(crest2[0], crest2[1], crest2[2], crest2[3], i / 16),
  ];
  final mane = _taper([
    for (var i = 3; i <= 25; i++)
      () {
        final d = crest[i + 1] - crest[i - 1];
        return crest[i] + Offset(-d.dy, d.dx) / d.distance * 4.6;
      }(),
  ], 1.15);

  // A small almond eye set along the line of the face.
  final eye = _turned(
    Path()
      ..moveTo(33.4, 31.6)
      ..quadraticBezierTo(36.4, 29.4, 39.4, 31.6)
      ..quadraticBezierTo(36.4, 33.5, 33.4, 31.6)
      ..close(),
    const Offset(36.4, 31.6),
    -0.62,
  );
  final nostril = _turned(
    Path()..addOval(
      Rect.fromCenter(
        center: const Offset(19.6, 45.6),
        width: 2.6,
        height: 1.5,
      ),
    ),
    const Offset(19.6, 45.6),
    -0.9,
  );
  // The contour of the cheek, from behind the eye round to the throat.
  final cheek = _taper(
    _spline(const [
      Offset(41.5, 36.5),
      Offset(48.5, 41.5),
      Offset(51, 49),
      Offset(48.6, 55.4),
      Offset(46.4, 58),
    ], step: 0.8),
    0.55,
    power: 0.45,
  );
  return _Cut(
    body: body,
    inlays: [
      _Inlay(eye, _Kind.eye),
      _Inlay(mane, _Kind.grey, minPx: 44),
      _Inlay(cheek, _Kind.line, minPx: 52),
      _Inlay(nostril, _Kind.eye, minPx: 80),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    // The face, the jaw and the eye: everything left of the cheek line.
    head:
        Path()
          ..moveTo(12, 30)
          ..lineTo(46, 12)
          ..lineTo(46, 34)
          ..lineTo(53, 46)
          ..lineTo(50, 60)
          ..lineTo(12, 62)
          ..close(),
    // Across the neck, never along the mane.
    statuario: const [
      Offset(71, 22),
      Offset(63.5, 35),
      Offset(58, 49),
      Offset(54.5, 63),
      Offset(51, 77),
      Offset(49, 93),
    ],
    marquina: const [
      Offset(76, 38),
      Offset(66, 50),
      Offset(57, 61),
      Offset(48.5, 72),
      Offset(39, 86),
    ],
    // Low on the neck, under the jaw, never across the face.
    mist: const [
      Offset(40, 80),
      Offset(48, 72),
      Offset(57, 66),
      Offset(66, 62),
    ],
  );
}

_Cut _bishop() {
  final mitre =
      Path()
        ..moveTo(39, 57)
        ..cubicTo(33.5, 46, 38.5, 32.5, 50, 21.2)
        ..cubicTo(61.5, 32.5, 66.5, 46, 61, 57)
        ..close();
  final ball = _circle(50, 16.4, 4.9);
  final collar = _collar(11.5, 56.4, 61.4);
  final slit = _ribbon(
    const [Offset(56.6, 35.6), Offset(51, 41.2), Offset(45.6, 46.6)],
    const [1.05, 1.9, 1.05],
  );
  final body = _union([_slab(18.5), _stem(14.5, 5.6, 61), collar, mitre, ball]);
  return _Cut(
    body: body,
    inlays: [
      _Inlay(slit, _Kind.opposite),
      _Inlay(collar, _Kind.opposite, course: true),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    head: _union([mitre, ball]),
    statuario: const [
      Offset(68, 93),
      Offset(58.5, 80),
      Offset(52.5, 71),
      Offset(48.5, 63),
    ],
    marquina: const [
      Offset(34, 93),
      Offset(43, 81),
      Offset(49, 71),
      Offset(52.5, 62),
    ],
    mist: const [
      Offset(61, 25),
      Offset(60, 37),
      Offset(57, 48),
      Offset(53, 58),
    ],
  );
}

_Cut _rook() {
  final tower =
      Path()
        ..moveTo(31.5, _slabTop + 0.5)
        ..cubicTo(34, _slabTop - 1, 35, 76, 35.2, 70)
        ..lineTo(35.6, 39)
        ..lineTo(64.4, 39)
        ..lineTo(64.8, 70)
        ..cubicTo(65, 76, 66, _slabTop - 1, 68.5, _slabTop + 0.5)
        ..close();
  final corbel =
      Path()
        ..moveTo(31, 30.5)
        ..lineTo(69, 30.5)
        ..lineTo(69, 35.5)
        ..lineTo(65.5, 40)
        ..lineTo(34.5, 40)
        ..lineTo(31, 35.5)
        ..close();
  final door =
      Path()
        ..moveTo(45, 77)
        ..lineTo(45, 67)
        ..arcToPoint(const Offset(55, 67), radius: const Radius.circular(5))
        ..lineTo(55, 77)
        ..close();
  final merlons = _union([
    _rrect(31, 19, 40, 31.5, 1.3),
    _rrect(45.5, 19, 54.5, 31.5, 1.3),
    _rrect(60, 19, 69, 31.5, 1.3),
  ]);
  final body = _union([_slab(21.5), tower, corbel, merlons]);
  return _Cut(
    body: body,
    inlays: [
      _Inlay(door, _Kind.opposite, minPx: 0, course: true),
      // A string course under the parapet, as on a Florentine palazzo.
      _Inlay(
        _and(body, Path()..addRect(const Rect.fromLTRB(0, 43.2, 100, 45.6))),
        _Kind.opposite,
        minPx: 40,
      ),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    head: merlons,
    // Level, like a building stone laid on its bed.
    statuario: const [
      Offset(27, 57),
      Offset(39, 53),
      Offset(51, 56.5),
      Offset(62, 52.5),
      Offset(73, 49),
    ],
    marquina: const [
      Offset(28, 82),
      Offset(36, 67),
      Offset(45.5, 55.5),
      Offset(57, 49),
      Offset(72, 46),
    ],
    mist: const [
      Offset(55, 84),
      Offset(61, 73),
      Offset(66, 64),
      Offset(72, 58),
    ],
  );
}

_Cut _queen() {
  const tips = [
    Offset(29.5, 23.5),
    Offset(39.5, 18),
    Offset(50, 15),
    Offset(60.5, 18),
    Offset(70.5, 23.5),
  ];
  const valleys = [
    Offset(35.8, 31.2),
    Offset(45, 29),
    Offset(55, 29),
    Offset(64.2, 31.2),
  ];
  final crown =
      Path()
        ..moveTo(44.6, 54)
        ..cubicTo(43.6, 46, 38.5, 39, 31.8, 34.5)
        ..lineTo(tips[0].dx, tips[0].dy);
  for (var k = 0; k < 4; k++) {
    crown
      ..lineTo(valleys[k].dx, valleys[k].dy)
      ..lineTo(tips[k + 1].dx, tips[k + 1].dy);
  }
  crown
    ..lineTo(68.2, 34.5)
    ..cubicTo(61.5, 39, 56.4, 46, 55.4, 54)
    ..close();
  final beads = _union([for (final t in tips) _circle(t.dx, t.dy, 4)]);
  final collar = _collar(11.5, 52.8, 57.6);
  final body = _union([
    _slab(20.5),
    _stem(15.5, 5.8, 57),
    collar,
    crown,
    beads,
  ]);
  return _Cut(
    body: body,
    inlays: [
      // The crown's one jewel.
      _Inlay(_lozenge(50, 39, 3.6), _Kind.opposite),
      _Inlay(collar, _Kind.opposite, course: true),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    head: beads,
    statuario: const [
      Offset(37, 93),
      Offset(43.5, 80),
      Offset(48, 68),
      Offset(51, 58),
      Offset(54.5, 48),
      Offset(59.5, 38),
      Offset(65, 27),
    ],
    marquina: const [
      Offset(61, 93),
      Offset(55.5, 78),
      Offset(51.5, 65),
      Offset(48, 54),
      Offset(43, 45),
      Offset(37, 36),
      Offset(30.5, 27),
    ],
    mist: const [
      Offset(31, 27),
      Offset(38, 33),
      Offset(42, 41),
      Offset(45, 52),
    ],
  );
}

_Cut _king() {
  final crown =
      Path()
        ..moveTo(44.2, 55)
        ..cubicTo(43.2, 47, 38, 41, 32.5, 37)
        ..cubicTo(33, 30, 41, 26.5, 50, 26.5)
        ..cubicTo(59, 26.5, 67, 30, 67.5, 37)
        ..cubicTo(62, 41, 56.8, 47, 55.8, 55)
        ..close();
  // A stout cross: a slender one would not survive the saw.
  final cross = _union([
    _rrect(45, 5.4, 55, 29, 1.6),
    _rrect(39.4, 10.6, 60.6, 19.2, 1.6),
  ]);
  final collar = _collar(12, 53.6, 58.4);
  final body = _union([_slab(21), _stem(15.5, 6, 58), collar, crown, cross]);
  return _Cut(
    body: body,
    inlays: [
      // The crown's jewel, and a second set where the arms of the cross meet.
      _Inlay(_lozenge(50, 41, 3.6), _Kind.opposite),
      _Inlay(_lozenge(50, 14.9, 2.7), _Kind.opposite, minPx: 40),
      _Inlay(collar, _Kind.opposite, course: true),
      _Inlay(_plinthFillet(body), _Kind.opposite, minPx: _filletPx),
    ],
    head: cross,
    statuario: const [
      Offset(63, 93),
      Offset(56.5, 80),
      Offset(52, 68),
      Offset(49, 58),
      Offset(45.5, 49),
      Offset(40, 41.5),
      Offset(33.5, 35),
    ],
    marquina: const [
      Offset(38, 93),
      Offset(44.5, 78),
      Offset(49.5, 65),
      Offset(53.5, 53),
      Offset(58.5, 44),
      Offset(64.5, 35),
    ],
    mist: const [
      Offset(56, 29),
      Offset(61, 36),
      Offset(65, 44),
      Offset(68, 52),
    ],
  );
}

/// A soft patch in the stone: centre, radii, angle, and which tone.
typedef _Cloud = (Offset, double, double, double, bool);

/// The veins of one piece in one stone, fixed per piece so every atlas
/// build is identical.
final class _Veining {
  _Veining(this.bold, this.faint, this.fine, this.clouds);

  /// The main vein, its second thread and its branches, by level.
  final List<(_Vein, int)> bold;

  /// Veins too faint to matter where they run: statuary mist, and the fine
  /// craze of fractures in Marquina.
  final List<(_Vein, int)> faint;

  /// A fine grey vein across a small white head ([_Cut.thread]).
  final List<(_Vein, int)> fine;
  final List<_Cloud> clouds;

  static final Map<(int, bool), _Veining> _cache = {};

  static _Veining of(int kind, bool black) =>
      _cache.putIfAbsent((kind, black), () {
        final cut = _cuts[kind];
        final rng = math.Random(4211 * (kind + 1) + (black ? 97 : 13));
        final area = cut.bounds.inflate(3);
        final bold = <(_Vein, int)>[];
        final faint = <(_Vein, int)>[];
        if (black) {
          // Marquina: one bold calcite vein along the cut, the branches it
          // throws, and a craze of fine fractures across it.
          final main = _alongLane(rng, cut.marquina, 0.6, crisp: true);
          bold.add((main, 0));
          _branches(
            rng,
            bold,
            main,
            1,
            // A pawn's stem is short: one branch, or the vein crosses
            // itself into a mark.
            count: kind == 0 ? 1 : 2,
            length: 26,
            spread: 0.7,
            fracture: true,
          );
          final across =
              math.atan2(
                cut.marquina.last.dy - cut.marquina.first.dy,
                cut.marquina.last.dx - cut.marquina.first.dx,
              ) +
              math.pi / 2 +
              (rng.nextDouble() - 0.5) * 0.5;
          for (final v in _veinsAcross(
            rng,
            area,
            across,
            count: 3,
            width: 0.2,
            fracture: true,
          )) {
            faint.add((v, 2));
          }
        } else {
          // Statuary: one main vein of two braided threads that sink and
          // surface again, with soft branches.
          final main = _alongLane(rng, cut.statuario, 0.95, sink: true);
          bold
            ..add((main, 0))
            ..add((
              _alongLane(rng, cut.statuario, 0.36, sink: true, shift: 2.4),
              1,
            ));
          _branches(
            rng,
            bold,
            main,
            1,
            count: 2,
            length: 24,
            spread: 0.5,
            sink: true,
          );
          if (cut.mist.isNotEmpty) {
            faint.add((_alongLane(rng, cut.mist, 0.6, sink: true), 0));
          }
        }
        final clouds = <_Cloud>[
          for (var i = 0; i < 6; i++)
            (
              Offset(
                area.left + rng.nextDouble() * area.width,
                area.top + rng.nextDouble() * area.height,
              ),
              11 + rng.nextDouble() * 14,
              6 + rng.nextDouble() * 8,
              rng.nextDouble() * math.pi,
              i.isEven,
            ),
        ];
        // Drawn from its own seed, so the rest of the stone is unchanged.
        final fine = <(_Vein, int)>[
          if (!black && cut.thread.isNotEmpty)
            (
              _alongLane(
                math.Random(577 * (kind + 1)),
                cut.thread,
                0.3,
                sink: true,
                crisp: true,
              ),
              1,
            ),
        ];
        return _Veining(bold, faint, fine, clouds);
      });
}

/// Level of detail from the device-pixel size of the box.
int _lod(double px) => px >= 64 ? 2 : (px >= 30 ? 1 : 0);

const _white = Color(0xFFFFFFFF);

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels.
void paintMarblePiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final cut = _cuts[kindIndex];
  final px = pixelSize;
  final lod = _lod(px);
  final u = 100 / px; // box units per device pixel
  final body = cut.body;
  final fill = Paint()..isAntiAlias = true;
  final stone = black ? _Stone.marquina : _Stone.statuario;
  final other = black ? _Stone.statuario : _Stone.marquina;

  // 1. The shadow on the floor: tight, down and to the right, from the one
  // light. Never under about a device pixel, so it still parts a white
  // piece from a pale square.
  final drop = Offset(math.max(0.9, 0.85 * u), math.max(1.25, 1.1 * u));
  c.drawPath(
    body.shift(drop),
    Paint()
      ..color = _alpha(_Stone.shadow, lod == 0 ? 0.75 : 1)
      ..maskFilter =
          lod == 2 ? const MaskFilter.blur(BlurStyle.normal, 0.7) : null,
  );

  // 2. The polished face.
  c.drawPath(body, fill..color = stone);

  final shown = [
    for (final inlay in cut.inlays)
      if (px >= inlay.minPx) inlay,
  ];
  final opposite = _union([
    for (final inlay in shown)
      if (inlay.kind == _Kind.opposite) inlay.path,
  ]);

  if (lod >= 1) {
    final veining = _Veining.of(kindIndex, black);
    c.save();
    c.clipPath(body);
    if (lod == 2) _paintClouds(c, veining.clouds, black);
    _paintVeins(c, cut, veining, black, u, px);
    if (!black && lod == 2) _paintWarmth(c, cut);
    // One broad, low sheen: the face mirrors the upper-left light with a
    // wide falloff and no edge, the same polish as the floor.
    _sheen(c, cut.bounds, black ? 0.075 : 0.5);
    c.restore();
  }

  // 3. The stones set into the face. Under 64 px a white course on a black
  // piece is set a step down from full statuary, so it never outshines the
  // stone it is set into.
  final inlaid = black && lod == 1 ? const Color(0xFFD6D0C6) : other;
  for (final inlay in shown) {
    if (inlay.kind == _Kind.opposite) {
      c.drawPath(inlay.path, fill..color = inlaid);
    }
  }
  if (lod >= 1 && shown.any((i) => i.kind == _Kind.opposite)) {
    c.save();
    c.clipPath(opposite);
    _sheen(c, cut.bounds, black ? (lod == 2 ? 0.34 : 0.2) : 0.075);
    c.restore();
    if (lod == 2) _paintCourses(c, cut, shown, black, u);
  }
  for (final inlay in shown) {
    final color = switch (inlay.kind) {
      _Kind.opposite => null,
      _Kind.grey => black ? _Stone.bardiglioDark : _Stone.bardiglio,
      _Kind.eye => black ? const Color(0xFF8E8780) : const Color(0xFF4E5359),
      _Kind.line => black ? const Color(0xFF4A4542) : const Color(0xCC8F949A),
    };
    if (color != null) c.drawPath(inlay.path, fill..color = color);
  }

  // 4. The arris, the eased edge of the face: it catches the light where it
  // faces it, in whichever stone it runs through. White stone turns a shade
  // darker on the edges turned away; black stone lets them fall into its
  // shadow. Polished Marquina still catches the light on its lit edge, and
  // that edge is what parts a black piece from the dark green floor.
  if (lod == 0) {
    final (lit, shade) = cut.edges(math.max(0.8, 0.9 * u));
    c.drawPath(
      black ? lit : shade,
      fill..color = black ? const Color(0xD97A736B) : const Color(0x664A3E33),
    );
    return;
  }
  final (lit, shade) = cut.edges(math.max(0.9, (black ? 1.0 : 0.85) * u));
  final whiteParts = black ? opposite : _minus(body, opposite);
  final blackParts = black ? _minus(body, opposite) : opposite;
  c.save();
  c.clipPath(whiteParts);
  c.drawPath(shade, fill..color = const Color(0x524A3E33));
  c.drawPath(lit, fill..color = _alpha(_white, 0.9));
  c.restore();
  // Marquina's lit edge is strongest high on the piece where it looks up at
  // the light, and dies away down the piece and round the far side, so it
  // reads as light caught on an edge and never as an outline. At full size
  // the light stands higher (a vertical side gets half the strip of a top)
  // and the strip is softened inward, crisp only at the silhouette, which
  // the clip keeps: a narrow strip blurred loses more than a broad one, so
  // the edge also fades as it turns from the light.
  final b = cut.bounds;
  final arris = _Stone.marquinaArris;
  c.save();
  c.clipPath(blackParts);
  c.drawPath(
    lod == 2 ? cut.arris(math.max(1.15, 1.2 * u)) : lit,
    Paint()
      ..isAntiAlias = true
      ..shader = Gradient.linear(
        b.topLeft,
        b.bottomRight,
        [
          lod == 2 ? _Stone.marquinaArrisPeak : arris,
          arris,
          _alpha(arris, lod == 2 ? 0.45 : 0.62),
          _alpha(arris, lod == 2 ? 0.12 : 0.3),
        ],
        const [0.08, 0.3, 0.56, 0.86],
      )
      ..maskFilter =
          lod == 2 ? const MaskFilter.blur(BlurStyle.normal, 0.55) : null,
  );
  c.restore();
}

/// The stones set into a face at full size: each broad course shows its own
/// stone (a wisp of calcite in Marquina, a breath of mist in statuary),
/// and every inlay sits in a fine joint.
void _paintCourses(
  Canvas c,
  _Cut cut,
  List<_Inlay> shown,
  bool black,
  double u,
) {
  c.save();
  c.clipPath(cut.body);
  final joint =
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.4 * u
        ..color = black ? const Color(0x1FFFFFFF) : const Color(0x40000000);
  for (final inlay in shown) {
    if (inlay.kind != _Kind.opposite) continue;
    if (inlay.course) {
      final b = inlay.path.getBounds();
      c.save();
      c.clipPath(inlay.path);
      if (black) {
        // Statuary: a soft cloud of mist off the course's centre.
        c.drawOval(
          Rect.fromCenter(
            center: b.center + Offset(b.width * 0.16, b.height * 0.12),
            width: b.width * 0.6,
            height: b.height * 0.85,
          ),
          Paint()
            ..color = _alpha(_Stone.statuarioMist, 0.34)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
        );
      } else {
        // Marquina: a wisp of calcite that drifts along the course at a
        // shallow angle, swelling and sinking out of sight, soft and well
        // below the main veins. Laid across a narrow course it would read
        // as a crack.
        final wide = b.width > b.height;
        final lane =
            wide
                ? [
                  Offset(b.left - 1, b.top + b.height * 0.74),
                  Offset(b.left + b.width * 0.3, b.top + b.height * 0.58),
                  Offset(b.left + b.width * 0.58, b.top + b.height * 0.5),
                  Offset(b.left + b.width * 0.86, b.top + b.height * 0.22),
                  Offset(b.right + 1, b.top - 1),
                ]
                : [
                  Offset(b.left - 1, b.top + b.height * 0.82),
                  Offset(b.left + b.width * 0.28, b.top + b.height * 0.7),
                  Offset(b.left + b.width * 0.5, b.top + b.height * 0.58),
                  Offset(b.left + b.width * 0.7, b.top + b.height * 0.56),
                  Offset(b.right + 1, b.top + b.height * 0.36),
                ];
        final drawn = _alongLane(
          math.Random((b.left * 13 + b.top * 7).round()),
          lane,
          0.42,
          sink: true,
        );
        // It dies out inside the stone: a line right across a small dark
        // stone reads as a reflection.
        final n = drawn.widths.length;
        final wisp = _Vein(drawn.points, [
          for (var k = 0; k < n; k++)
            drawn.widths[k] * (1 - _smooth(0.42, 0.9, k / (n - 1))),
        ]);
        c.drawPath(
          wisp.ribbon(minHalf: 0.3 * u),
          Paint()
            ..color = _alpha(_Stone.marquinaVein, 0.26)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.3),
        );
      }
      c.restore();
    }
    c.drawPath(inlay.path, joint);
  }
  c.restore();
}

/// A broad, soft reflection of the upper-left light across [b], peaking at
/// [peak] opacity with a long, even falloff.
void _sheen(Canvas c, Rect b, double peak) {
  c.drawRect(
    b,
    Paint()
      ..shader = Gradient.linear(
        b.topLeft,
        b.bottomRight,
        [
          _alpha(_white, peak * 0.55),
          _alpha(_white, peak),
          _alpha(_white, peak * 0.72),
          _alpha(_white, peak * 0.32),
          _alpha(_white, peak * 0.08),
          const Color(0x00FFFFFF),
        ],
        const [0.0, 0.14, 0.28, 0.42, 0.56, 0.7],
      ),
  );
}

void _paintClouds(Canvas c, List<_Cloud> clouds, bool black) {
  for (final (o, rx, ry, a, first) in clouds) {
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(a);
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
      Paint()
        ..color =
            black
                ? _alpha(_Stone.marquinaCloud, first ? 0.7 : 0.4)
                : (first
                    ? _Stone.statuarioCloudWarm
                    : _Stone.statuarioCloudCool)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    c.restore();
  }
}

/// Light carried through white stone comes out warm where the stone is
/// thin and far from the light: along the lower-right edges, and a little
/// across the lower-right of the whole face.
void _paintWarmth(Canvas c, _Cut cut) {
  final b = cut.bounds;
  c.drawRect(
    b,
    Paint()
      ..shader = Gradient.linear(
        b.topLeft,
        b.bottomRight,
        [
          const Color(0x00E7C49B),
          _alpha(_Stone.statuarioWarm, 0.06),
          _alpha(_Stone.statuarioWarm, 0.2),
        ],
        const [0.45, 0.72, 1.0],
      ),
  );
  c.drawPath(
    cut.edges(5).$2,
    Paint()
      ..color = _alpha(_Stone.statuarioWarm, 0.55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8),
  );
}

/// The veins, in a layer each, faded out where they near a head or an inlay
/// so the cutter's rule holds whatever the wander.
void _paintVeins(
  Canvas c,
  _Cut cut,
  _Veining veining,
  bool black,
  double u,
  double px,
) {
  final levels =
      black
          ? [
            0.86 * _smooth(40, 130, px),
            0.6 * _smooth(72, 150, px),
            0.4 * _smooth(96, 180, px),
          ]
          : [
            0.76 * _smooth(34, 76, px),
            0.5 * _smooth(60, 130, px),
            0.3 * _smooth(96, 180, px),
          ];
  if (levels[0] <= 0) return;
  final area = cut.bounds.inflate(6);
  final clear =
      Paint()
        ..blendMode = BlendMode.dstOut
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.3);
  void keepClear({required bool head, double margin = 2.4}) {
    if (head) {
      c.drawPath(cut.head, clear..style = PaintingStyle.fill);
      c.drawPath(
        cut.head,
        clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
    for (final inlay in cut.inlays) {
      c.drawPath(inlay.path, clear..style = PaintingStyle.fill);
      c.drawPath(
        inlay.path,
        clear
          ..style = PaintingStyle.stroke
          ..strokeWidth = margin * 2,
      );
    }
  }

  void paint(
    List<(_Vein, int)> veins,
    double strength, {
    bool mist = false,
    bool fine = false,
  }) {
    for (final (v, level) in veins) {
      final a = strength * levels[level];
      if (a <= 0.01) continue;
      if (black) {
        _paintCalcite(c, v, level, a, u, px);
      } else if (fine) {
        // A small vein: mostly the mist round it, the line itself faint
        // and soft, so on a ball it reads as stone and not as a seam.
        c.drawPath(
          v.ribbon(grow: 4.2, minHalf: 0.5 * u),
          Paint()
            ..color = _alpha(_Stone.statuarioMist, a * 0.62)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1),
        );
        c.drawPath(
          v.ribbon(minHalf: 0.3 * u),
          Paint()
            ..color = _alpha(_Stone.statuarioVein, a * 0.62)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.3),
        );
      } else if (mist) {
        // A vein sunk deep in the stone: a cloud of grey, no line.
        c.drawPath(
          v.ribbon(grow: 3.2, minHalf: 0.5 * u),
          Paint()
            ..color = _alpha(_Stone.statuarioMist, a)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
        );
      } else {
        _paintGrey(c, v, level, a, u, px);
      }
    }
  }

  c.saveLayer(area, Paint());
  paint(veining.bold, 1);
  keepClear(head: true);
  c.restore();

  c.saveLayer(area, Paint());
  // Statuary mist stays a breath in the stone, never above about 0.35.
  paint(veining.faint, black ? 1 : 0.46, mist: !black);
  // The head's fine vein, well under the main vein's strength.
  paint(veining.fine, 1, fine: true);
  // Fine fractures stay off small faces; statuary mist may cross them.
  keepClear(head: black, margin: 1.6);
  c.restore();
}

/// Statuary veins: a grey mist in the stone round a soft grey core.
void _paintGrey(Canvas c, _Vein v, int level, double a, double u, double px) {
  final minHalf = 0.36 * u;
  if (px >= 64 && level < 2) {
    c.drawPath(
      v.ribbon(grow: 3.4, minHalf: minHalf),
      Paint()
        ..color = _alpha(_Stone.statuarioMist, a * 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
  }
  c.drawPath(
    v.ribbon(minHalf: minHalf),
    Paint()
      ..color = _alpha(_Stone.statuarioVein, a)
      ..maskFilter =
          px >= 64 ? const MaskFilter.blur(BlurStyle.normal, 0.3) : null,
  );
}

/// Marquina veins: crisp white calcite, faintly recrystallised round the
/// boldest.
void _paintCalcite(
  Canvas c,
  _Vein v,
  int level,
  double a,
  double u,
  double px,
) {
  final minHalf = 0.32 * u;
  if (px >= 96 && level == 0) {
    c.drawPath(
      v.ribbon(grow: 2.4, minHalf: minHalf),
      Paint()
        ..color = _alpha(_Stone.marquinaVein, a * 0.1)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
    );
  }
  c.drawPath(
    v.ribbon(minHalf: minHalf),
    Paint()..color = _alpha(_Stone.marquinaVein, a),
  );
}

// ---------------------------------------------------------------- board

/// The floor, [side] device pixels square: 64 stones, each cut from a
/// different part of its slab, divided by white marble fillets and polished
/// as one surface. Baked once per size.
void paintMarbleSurface(Canvas c, double side) {
  final sq = side / 8;
  final u = 100 / sq; // square units per device pixel
  // The beds, clasts and mottle fade out on feed-card squares; the tonal
  // pair, the calcite veins and the fillets carry the board there.
  final detail = _smooth(18, 76, sq);
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + rank).isOdd;
      final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
      // Seeded per square, not per size: a square is the same stone on
      // every board.
      final rng = math.Random(7919 + rank * 8 + file);
      c.save();
      c.clipRect(r);
      c.translate(r.left, r.top);
      c.scale(sq / 100);
      if (light) {
        _botticino(c, rng, detail);
      } else {
        _verdeAlpi(c, rng, u, detail);
      }
      c.restore();
      if (detail > 0) {
        // The crystal body of the stone: a soft mottle a few device pixels
        // across, paler and deeper in balance, at every size the same.
        final shift = Float64List.fromList([
          1, 0, 0, 0, //
          0, 1, 0, 0,
          0, 0, 1, 0,
          rng.nextDouble() * _Mottle.size,
          rng.nextDouble() * _Mottle.size,
          0,
          1,
        ]);
        c.drawRect(
          r,
          Paint()
            ..shader = ImageShader(
              _Mottle.image,
              TileMode.repeated,
              TileMode.repeated,
              shift,
            )
            ..color = Color.fromRGBO(0, 0, 0, detail * (light ? 1 : 0.6)),
        );
      }
    }
  }

  // Fillets of white marble between the squares, flush with the floor.
  final jw = (sq * 0.012).clamp(0.6, 2.2);
  final joint =
      Paint()..color = _alpha(_Stone.fillet, 0.58 + 0.27 * _smooth(18, 90, sq));
  for (var i = 1; i < 8; i++) {
    c.drawRect(Rect.fromLTWH(i * sq - jw / 2, 0, jw, side), joint);
    c.drawRect(Rect.fromLTWH(0, i * sq - jw / 2, side, jw), joint);
  }

  // The floor is polished as one surface: one broad sheen from the upper
  // left, the same polish the pieces carry.
  c.drawRect(
    Rect.fromLTWH(0, 0, side, side),
    Paint()
      ..shader = Gradient.linear(
        Offset.zero,
        Offset(side, side),
        const [
          Color(0x2BFFFFFF),
          Color(0x1FFFFFFF),
          Color(0x10FFFFFF),
          Color(0x05FFFFFF),
          Color(0x00FFFFFF),
        ],
        const [0.0, 0.16, 0.34, 0.5, 0.66],
      ),
  );
}

/// The base tone of a square: each stone a shade off its neighbours, with a
/// slow drift across it.
void _ground(Canvas c, math.Random rng, Color base, double spread) {
  final f = 1 + (rng.nextDouble() - 0.5) * spread;
  final a = rng.nextDouble() * math.pi * 2;
  final d = Offset(math.cos(a), math.sin(a)) * 60;
  c.drawRect(
    const Rect.fromLTWH(0, 0, 100, 100),
    Paint()
      ..shader = Gradient.linear(
        const Offset(50, 50) - d,
        const Offset(50, 50) + d,
        [_scale(base, f * 1.025), _scale(base, f * 0.975)],
      ),
  );
}

/// Botticino: a honey limestone laid down in soft beds, paler and deeper,
/// all running one way through a square, with rounder clouds across them.
void _botticino(Canvas c, math.Random rng, double detail) {
  _ground(c, rng, _Stone.botticino, 0.05);
  // The bedding, turned as the inlayer set this square.
  final bed =
      (rng.nextBool() ? 0.0 : math.pi / 2) + (rng.nextDouble() - 0.5) * 0.5;
  final dir = Offset(math.cos(bed), math.sin(bed));
  final nrm = Offset(-dir.dy, dir.dx);
  // Broad beds, paler and deeper.
  for (var k = 0; k < 3; k++) {
    final across = -50 + rng.nextDouble() * 100;
    final thick = 16 + rng.nextDouble() * 22;
    final pale = rng.nextBool();
    final a = 0.3 + rng.nextDouble() * 0.3;
    c.save();
    c.translate(50, 50);
    c.rotate(bed + (rng.nextDouble() - 0.5) * 0.12);
    c.drawRect(
      Rect.fromCenter(center: Offset(0, across), width: 240, height: thick),
      Paint()
        ..color = _alpha(
          pale ? _Stone.botticinoPale : _Stone.botticinoDeep,
          a * (0.45 + 0.55 * detail),
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 + thick * 0.25),
    );
    c.restore();
  }
  // The laminae inside them: thin layers that thicken, thin out and sink
  // from sight, all running the same way.
  final laminae = 3 + rng.nextInt(4);
  for (var k = 0; k < laminae; k++) {
    final v = _walk(
      rng,
      const Offset(50, 50) + nrm * ((rng.nextDouble() - 0.5) * 100) - dir * 76,
      bed + (rng.nextDouble() - 0.5) * 0.08,
      152,
      0.8 + rng.nextDouble() * 1.8,
      wander: 0.02,
      step: 2,
      sink: true,
    );
    final pale = rng.nextDouble() < 0.4;
    c.drawPath(
      v.ribbon(),
      Paint()
        ..color = _alpha(
          pale ? _Stone.botticinoPale : _Stone.botticinoDeep,
          (0.24 + rng.nextDouble() * 0.24) * detail,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.9),
    );
  }
  // The fiorito: rounder clouds of paler and deeper stone across the beds.
  for (var k = 0; k < 3; k++) {
    final pale = k.isEven;
    final o = Offset(rng.nextDouble() * 100, rng.nextDouble() * 100);
    final rx = 14 + rng.nextDouble() * 18;
    final ry = 8 + rng.nextDouble() * 10;
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(bed + (rng.nextDouble() - 0.5) * 0.8);
    c.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
      Paint()
        ..color = _alpha(
          pale ? _Stone.botticinoPale : _Stone.botticinoDeep,
          0.4 * (0.4 + 0.6 * detail),
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    c.restore();
  }
}

/// [poly] cut down to the side of the bisector of [a] and [b] nearer [a].
List<Offset> _clipToward(List<Offset> poly, Offset a, Offset b) {
  final mid = (a + b) / 2;
  final d = b - a;
  double side(Offset p) => (p.dx - mid.dx) * d.dx + (p.dy - mid.dy) * d.dy;
  final out = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final p = poly[i];
    final q = poly[(i + 1) % poly.length];
    final sp = side(p);
    final sq = side(q);
    if (sp <= 0) out.add(p);
    if ((sp <= 0) != (sq <= 0)) out.add(Offset.lerp(p, q, sp / (sp - sq))!);
  }
  return out;
}

/// The edge of a clast from [p] to [q], broken off the straight twice over.
/// It is seeded by its two ends, so the clasts either side of an edge draw
/// exactly the same line. Also returns two numbers for the edge itself.
(List<Offset>, double, double) _roughEdge(Offset p, Offset q) {
  int key(Offset o) =>
      ((o.dx * 32).round() * 92821) ^ ((o.dy * 32).round() * 68917);
  final kp = key(p);
  final kq = key(q);
  final flip = kp > kq;
  final lo = flip ? kq : kp;
  final hi = flip ? kp : kq;
  final rng = math.Random((lo * 31 + hi) & 0x3fffffff);
  var pts = flip ? [q, p] : [p, q];
  for (var level = 0; level < 2; level++) {
    final next = <Offset>[pts.first];
    for (var i = 0; i < pts.length - 1; i++) {
      final s = pts[i];
      final t = pts[i + 1];
      final d = t - s;
      final m =
          Offset.lerp(s, t, 0.38 + rng.nextDouble() * 0.24)! +
          Offset(-d.dy, d.dx) * ((rng.nextDouble() - 0.5) * 0.2);
      next
        ..add(m)
        ..add(t);
    }
    pts = next;
  }
  final a = rng.nextDouble();
  final b = rng.nextDouble();
  return (flip ? pts.reversed.toList() : pts, a, b);
}

/// Verde Alpi: a green serpentine broken into angular clasts and healed by
/// paler serpentine run round some of them, then cut again by the odd bold
/// vein of white calcite.
void _verdeAlpi(Canvas c, math.Random rng, double u, double detail) {
  _ground(c, rng, _Stone.verde, 0.06);
  // The clasts: cells round scattered centres, with a crushed zone of small
  // ones somewhere in the square.
  final scattered = 8 + rng.nextInt(4);
  final seeds = <Offset>[
    for (var i = 0; i < scattered; i++)
      Offset(-25 + rng.nextDouble() * 150, -25 + rng.nextDouble() * 150),
  ];
  final crush = Offset(12 + rng.nextDouble() * 76, 12 + rng.nextDouble() * 76);
  final crushed = 4 + rng.nextInt(5);
  for (var i = 0; i < crushed; i++) {
    seeds.add(
      crush +
          Offset(rng.nextDouble() - 0.5, rng.nextDouble() - 0.5) *
              (16 + rng.nextDouble() * 16),
    );
  }
  final edges = <(int, int), (List<Offset>, double, double)>{};
  final soft = MaskFilter.blur(BlurStyle.normal, 0.5 + 0.5 * detail);
  // How far the clasts' own tones show. On a square under about 40 px they
  // would only read as camouflage blotches, so there the stone is carried
  // by its calcite alone; the tones come in by about 50 px.
  final clast = _smooth(0.35, 0.55, detail);
  final drift2 = detail * detail;
  for (var i = 0; i < seeds.length; i++) {
    var poly = const [
      Offset(-40, -40),
      Offset(140, -40),
      Offset(140, 140),
      Offset(-40, 140),
    ];
    for (var j = 0; j < seeds.length && poly.length >= 3; j++) {
      if (j != i) poly = _clipToward(poly, seeds[i], seeds[j]);
    }
    // Every cell draws the same numbers, drawn or not, so a square is the
    // same stone at every size.
    final pick = rng.nextDouble();
    final f = rng.nextDouble() - 0.5;
    final turn = rng.nextDouble() * math.pi * 2;
    if (poly.length < 3 || clast <= 0) continue;
    final path = Path()..moveTo(poly.first.dx, poly.first.dy);
    for (var e = 0; e < poly.length; e++) {
      final p = poly[e];
      final q = poly[(e + 1) % poly.length];
      final edge = _roughEdge(p, q);
      final (pts, _, _) = edge;
      for (var k = 1; k < pts.length; k++) {
        path.lineTo(pts[k].dx, pts[k].dy);
      }
      final kp = (p.dx * 8).round() * 4099 + (p.dy * 8).round();
      final kq = (q.dx * 8).round() * 4099 + (q.dy * 8).round();
      edges[(math.min(kp, kq), math.max(kp, kq))] = edge;
    }
    path.close();
    // Most clasts are welded into the ground and show only by the seams
    // round them; some are distinctly deeper or paler.
    if (pick < 0.42) continue;
    final tone =
        Color.lerp(
          _Stone.verde,
          pick < 0.74
              ? _Stone.verde
              : (pick < 0.9 ? _Stone.verdeDeep : _Stone.verdePale),
          clast,
        )!;
    // A clast is not flat: its stone drifts a shade across it.
    final base = _scale(tone, 1 + f * 0.08 * drift2);
    final box = path.getBounds();
    final drift =
        Offset(math.cos(turn), math.sin(turn)) * (box.longestSide / 2);
    c.drawPath(
      path,
      Paint()
        ..shader = Gradient.linear(box.center - drift, box.center + drift, [
          _scale(base, 1 + 0.06 * drift2),
          _scale(base, 1 - 0.06 * drift2),
        ])
        ..maskFilter = soft,
    );
  }
  // The paler serpentine that healed the breccia, run round some clasts
  // and not others, swelling and pinching along each seam.
  final net = detail * detail;
  final seam = Paint()..isAntiAlias = true;
  for (final (pts, a, b) in edges.values) {
    if (a > 0.42) continue;
    final w = 0.22 + a * 2.4;
    final half = [
      for (var k = 0; k < pts.length; k++)
        w *
            (0.25 + 0.75 * math.sin(math.pi * k / (pts.length - 1))) *
            (0.7 + 0.6 * b),
    ];
    c.drawPath(
      _ribbon(pts, half),
      seam
        ..color = _alpha(_Stone.verdeMatrix, (0.26 + a * 0.7) * net)
        ..maskFilter =
            w > 0.6 ? const MaskFilter.blur(BlurStyle.normal, 0.35) : null,
    );
  }
  // The calcite that healed the last fractures: broken at angles, swelling
  // and thinning along its length the way a healed crack does. It is the
  // one mark that says marble at every size, so it never thins below about
  // half a device pixel, but under about 40 px it sinks to half strength
  // and keeps its swell, or a pale even line on green reads as a river on a
  // map.
  final feed = 0.5 + 0.5 * _smooth(24, 46, 100 / u);
  final roll = rng.nextDouble();
  final count = roll < 0.6 ? 0 : (roll < 0.95 ? 1 : 2);
  final veins = _veinsAcross(
    rng,
    const Rect.fromLTWH(0, 0, 100, 100),
    rng.nextDouble() * math.pi,
    count: count,
    width: 0.95,
    fracture: true,
  );
  final minHalf = 0.55 * u;
  for (final v in veins) {
    final phase = rng.nextDouble();
    final waves = 1.2 + rng.nextDouble() * 1.4;
    final n = v.widths.length;
    // Between 0.35 and 1.1 of the vein's own width, in slow swells.
    double swell(int k) {
      final s = math.sin(math.pi * 2 * (k / (n - 1) * waves + phase));
      return 0.35 + 0.75 * (0.5 + 0.5 * s);
    }

    final healed = _Vein(v.points, [
      for (var k = 0; k < n; k++) v.widths[k] * swell(k),
    ]);
    if (detail > 0) {
      c.drawPath(
        healed.ribbon(grow: 2.6, minHalf: minHalf),
        Paint()
          ..color = _alpha(_Stone.calcite, 0.12 * detail)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
      );
    }
    // The floor follows the swell too, from half to the full minimum.
    final widths = healed.widths;
    c.drawPath(
      _ribbon(v.points, [
        for (var k = 0; k < n; k++)
          widths[k] <= 0
              ? 0
              : math.max(
                widths[k],
                minHalf *
                    (0.5 + 0.5 * (swell(k) - 0.35) / 0.75) *
                    _smooth(0, 0.12, widths[k]),
              ),
      ]),
      Paint()
        ..color = _alpha(_Stone.calcite, 0.64 * math.max(detail, 0.6) * feed),
    );
  }
}

/// A tile of soft mottle, repeated across the floor in device pixels: the
/// grain of the stone, felt rather than seen.
abstract final class _Mottle {
  static const double size = 128;
  static Image? _image;

  static Image get image => _image ??= _build();

  static Image _build() {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rng = math.Random(31);
    final paint =
        Paint()
          ..isAntiAlias = true
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6);
    for (var i = 0; i < 2600; i++) {
      final o = Offset(rng.nextDouble() * size, rng.nextDouble() * size);
      final r = 0.5 + rng.nextDouble() * 1.1;
      final a = 0.016 + rng.nextDouble() * 0.026;
      paint.color =
          i.isEven
              ? Color.fromRGBO(255, 251, 242, a)
              : Color.fromRGBO(46, 34, 22, a);
      // Wrapped copies, so the tile repeats without a seam.
      for (final w in const [
        Offset.zero,
        Offset(-size, 0),
        Offset(0, -size),
        Offset(-size, -size),
        Offset(size, 0),
        Offset(0, size),
        Offset(size, size),
        Offset(size, -size),
        Offset(-size, size),
      ]) {
        final p = o + w;
        if (p.dx < -6 || p.dy < -6 || p.dx > size + 6 || p.dy > size + 6) {
          continue;
        }
        c.drawCircle(p, r, paint);
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.toInt(), size.toInt());
    picture.dispose();
    return image;
  }
}
