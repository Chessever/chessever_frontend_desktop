// Machined: chess pieces milled from solid aluminium, and a plate to play
// them on.
//
// Each piece is a profile cut from plate on a mill, and it is drawn by the
// mill's rules. Outlines are straight passes and true arcs (circles, never
// free curves). An end mill cannot cut a sharp inside corner, so every
// inside corner of the whole set keeps one cutter's radius. Each piece
// carries what a machinist would cut into it: the rook's crenels are
// flat-bottomed slots and its window a pocket; the bishop's mitre is an
// ogive with a slot milled down into it, ending in the cutter's round; the
// queen's crown is a plate milled into five teeth, a round at every root,
// drilled through below; the king's cross is pocketed; the knight's head is
// planes, with a squared muzzle, a slot for a mouth, a drilled and
// countersunk eye and a mane milled down the back of the neck in two
// terraces; the pawn keeps a flange under its head. Every edge is broken by
// a narrow diamond-cut chamfer, and a polished chamfer is a mirror: where it
// faces the light (upper left) it is one bright line, where it faces away
// one dim line. White is clear-anodised aluminium. Black is black-anodised,
// and its chamfers are cut after anodising, so they are bare bright metal,
// as on a black watch case: that is what keeps a black piece legible on a
// dark square.
//
// The board is one plate anodised twice: champagne for the plate's own face,
// brushed along x, and graphite for the dark squares, shallow pockets
// raster-milled across that grain, their inside corners at the cutter's
// radius.
//
// Every piece lives in a 100 x 100 box, base at y = 89, light from the upper
// left.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

/// Milled aluminium pieces. A machined part moves the way it is made: fast
/// and exact, no arc, stopping dead on its square. A captured piece is
/// struck metal on metal and slides off the way the attacker came; a
/// promoted pawn is coined into its new piece under a press.
final TesseraPieceSet machinedPieces = TesseraPieceSet.custom(
  id: 'machined',
  painter: paintMachinedPiece,
  motion: const TesseraMotion(
    // A precision part on a precision plate: a short ease-in-out with no
    // lift, like a carriage on a linear rail running home.
    flight: TesseraFlight.snap,
    // Aluminium on aluminium has no give and no rebound.
    landing: TesseraLanding.click,
    // Two hard parts meet; the struck one is knocked off across the plate.
    capture: TesseraCapture.slide,
    // Stamping is how metal takes a new shape: the new piece is pressed.
    promotion: TesseraPromotion.press,
    // Light metal, tight tolerances: a little quicker than the default.
    tempo: 0.85,
  ),
  sounds: const TesseraSoundSet.builtIn('machined'),
);

/// A champagne-anodised plate with graphite-anodised pockets for the dark
/// squares.
const TesseraBoardTheme machinedBoard = TesseraBoardTheme(
  id: 'machined',
  light: _Plate.champagne,
  dark: _Plate.graphite,
  paintSurface: paintMachinedSurface,
  // Marks are a third anodise, bronze, dyed deep: a mid tone between the
  // two finishes, so it sinks a champagne square and lifts and warms a
  // graphite one by about the same step, and even the move's origin, which
  // takes 60% of it, still reads as bronze on graphite, not as a grey.
  lastMove: Color(0x99A0733E),
  selected: Color(0xA3A0733E),
  destination: Color(0x700E1110),
  premove: Color(0x6612201F),
  // Red anodise, muted: the one warm mark on the plate.
  check: Color(0xFFA9483A),
  veil: Color(0x4D0D0E0D),
  // Plain, Shift, Alt, Ctrl/Cmd: bronze, red, blue and clear anodise, each
  // a dye aluminium really takes, and no two alike in hue.
  arrows: [
    Color(0xD9966C3A),
    Color(0xD9B4513F),
    Color(0xD95C7C94),
    Color(0xD9D7DAD6),
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Plate {
  /// The plate's own face: champagne anodise, aluminium dyed a pale gold.
  static const champagne = Color(0xFFBCA57C);

  /// The pockets: graphite anodise, a hair cool of neutral.
  static const graphite = Color(0xFF4A4D51);

  /// The bright lip of a pocket's lit wall: bare metal.
  static const bare = Color(0xFFEDEDE8);

  /// The shade a pocket's upper-left wall throws on its floor.
  static const wallShade = Color(0xFF111214);
}

/// One anodised finish: the face, the bare-metal chamfers cut through it,
/// and the floor of a pocket.
final class _Finish {
  const _Finish({
    required this.faceHi,
    required this.faceLo,
    required this.flat,
    required this.flatEdge,
    required this.sheen,
    required this.sheenStops,
    required this.edgeDark,
    required this.edgeMid,
    required this.edgeBright,
    required this.floor,
    required this.floorLo,
    required this.bore,
    required this.grain,
  });

  /// The face at its brightest (upper left) and darkest (lower right).
  final Color faceHi;
  final Color faceLo;

  /// The face as one tone and its one edge line, for the smallest sizes.
  final Color flat;
  final Color flatEdge;

  /// The upright bands of light a face brushed along x throws, across the
  /// piece from x = 18 to x = 82, at [sheenStops].
  final List<Color> sheen;
  final List<double> sheenStops;

  /// A chamfer facing away from the light, side-on, and into it.
  final Color edgeDark;
  final Color edgeMid;
  final Color edgeBright;

  /// The floor of a milled pocket at its brightest and darkest: the same
  /// finish, a step down and in the shade of its walls.
  final Color floor;
  final Color floorLo;

  /// The bottom of a drilled blind hole.
  final Color bore;

  /// Strength of the brushed grain on the face.
  final double grain;

  /// Clear anodise: the bare aluminium shows through, so the face falls
  /// from bright to a cool grey across the light, and the brushing throws
  /// two bands: a bright streak toward the light and a dim one beside it,
  /// as a brushed cylinder of bar stock does.
  static const white = _Finish(
    faceHi: Color(0xFFF2F3F2),
    faceLo: Color(0xFFBCC1C3),
    flat: Color(0xFFE6E8E7),
    flatEdge: Color(0xFF6E7272),
    sheen: [
      Color(0x00FFFFFF),
      Color(0xB3FFFFFF),
      Color(0x00FFFFFF),
      Color(0x1F101418),
      Color(0x0A101418),
    ],
    sheenStops: [0, 0.30, 0.52, 0.70, 1],
    edgeDark: Color(0xFF7F8383),
    edgeMid: Color(0xFFBFC2C2),
    edgeBright: Color(0xFFFFFFFF),
    floor: Color(0xFFCDD0CF),
    floorLo: Color(0xFFA9AEB0),
    bore: Color(0xFF26292A),
    grain: 0.75,
  );

  /// Black anodise; its chamfers are bare metal cut through the dye.
  static const black = _Finish(
    faceHi: Color(0xFF333539),
    faceLo: Color(0xFF17181A),
    flat: Color(0xFF1E2022),
    flatEdge: Color(0xFFC9CCCC),
    sheen: [
      Color(0x00FFFFFF),
      Color(0x33FFFFFF),
      Color(0x00FFFFFF),
      Color(0x00000000),
      Color(0x14000000),
    ],
    sheenStops: [0, 0.34, 0.62, 0.74, 1],
    edgeDark: Color(0xFF4C4F52),
    edgeMid: Color(0xFF85888B),
    edgeBright: Color(0xFFE0E2E2),
    floor: Color(0xFF101112),
    floorLo: Color(0xFF101112),
    bore: Color(0xFF050506),
    grain: 0.45,
  );

  Color edge(double s) =>
      s < 0.5
          ? Color.lerp(edgeDark, edgeMid, s * 2)!
          : Color.lerp(edgeMid, edgeBright, (s - 0.5) * 2)!;
}

/// The shade a piece's foot throws on the plate: tight, down and right.
const Color _castShadow = Color(0x590B0C0C);

// ---------------------------------------------------------------- light

/// Light from the upper left, a little more from above than from the side.
const double _lx = -0.6, _ly = -0.8;

/// What a polished 45 degree facet whose edge has outward normal [n] (unit,
/// screen space) reflects: 0 the dark floor, 0.5 side-on, 1 the light
/// itself. Pushed hard toward the ends: a mirror shows the window or the
/// room, little in between.
double _env(Offset n) {
  final t = (n.dx * _lx + n.dy * _ly).clamp(-1.0, 1.0);
  final k = math.pow(t.abs(), 0.5).toDouble();
  return t >= 0 ? 0.5 + 0.5 * k : 0.5 - 0.5 * k;
}

/// A chamfer takes one of a few flat tones, never a ramp: a diamond-cut
/// facet is flat, so it reflects one thing.
const int _levels = 7;

int _level(Offset n) => (_env(n) * (_levels - 1)).round();

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// ---------------------------------------------------------------- geometry

/// The end mill: every inside corner of the set is cut to this radius.
const double _tool = 2.2;

/// The small end mill, for fine features.
const double _fine = 1.2;

/// A profile as the mill cuts it: corner points, each with the radius the
/// corner is cut to (0 sharp), and true arcs sampled finely.
final class _Pen {
  final List<Offset> _p = [];
  final List<double> _r = [];

  void to(double x, double y, [double r = 0]) => _add(Offset(x, y), r);

  void _add(Offset p, double r) {
    if (_p.isNotEmpty && (_p.last - p).distance < 1e-3) {
      _r[_r.length - 1] = math.max(_r.last, r);
      return;
    }
    _p.add(p);
    _r.add(r);
  }

  /// An arc round [c] in screen degrees (0 right, 90 down).
  void arc(Offset c, double radius, double from, double end) {
    final n = math.max(4, ((end - from).abs() / 3).ceil());
    for (var i = 0; i <= n; i++) {
      final a = (from + (end - from) * i / n) * math.pi / 180;
      _add(c + Offset(math.cos(a), math.sin(a)) * radius, 0);
    }
  }

  /// A true arc from the last point through [via] to [end].
  void through(Offset via, Offset end) {
    final a = _p.last;
    final (centre, radius) = _circleThrough(a, via, end);
    _sweep(centre, radius, a, via, end);
  }

  /// A bite from the last point to [end]: the round a cutter leaves,
  /// sagging [sag] below the chord, into the part.
  void scallop(Offset end, double sag) {
    final a = _p.last;
    final d = end - a;
    var n = Offset(-d.dy, d.dx) / d.distance;
    if (n.dy < 0) n = -n;
    final via = (a + end) / 2 + n * sag;
    final (centre, radius) = _circleThrough(a, via, end);
    _sweep(centre, radius, a, via, end);
  }

  void _sweep(Offset c, double radius, Offset a, Offset via, Offset end) {
    double norm(double x) => (x % (2 * math.pi) + 2 * math.pi) % (2 * math.pi);
    final a0 = math.atan2(a.dy - c.dy, a.dx - c.dx);
    final am = math.atan2(via.dy - c.dy, via.dx - c.dx);
    var a1 = math.atan2(end.dy - c.dy, end.dx - c.dx);
    final ccw = norm(am - a0) < norm(a1 - a0);
    a1 = ccw ? a0 + norm(a1 - a0) : a0 - norm(a0 - a1);
    final steps = math.max(4, ((a1 - a0).abs() / (math.pi / 60)).ceil());
    for (var i = 1; i <= steps; i++) {
      final t = a0 + (a1 - a0) * i / steps;
      _add(c + Offset(math.cos(t), math.sin(t)) * radius, 0);
    }
  }

  /// The closed contour, corners cut to their radii.
  List<Offset> closed() => _round(_p, _r);

  /// A right half drawn from the axis at the base to the axis at the top,
  /// mirrored into a closed contour: symmetric parts are cut that way.
  List<Offset> mirrored() {
    final half = _round(_p, _r);
    return [
      ...half,
      for (var i = half.length - 2; i >= 1; i--)
        Offset(100 - half[i].dx, half[i].dy),
    ];
  }
}

(Offset, double) _circleThrough(Offset a, Offset b, Offset c) {
  final d =
      2 * (a.dx * (b.dy - c.dy) + b.dx * (c.dy - a.dy) + c.dx * (a.dy - b.dy));
  final a2 = a.dx * a.dx + a.dy * a.dy;
  final b2 = b.dx * b.dx + b.dy * b.dy;
  final c2 = c.dx * c.dx + c.dy * c.dy;
  final x = (a2 * (b.dy - c.dy) + b2 * (c.dy - a.dy) + c2 * (a.dy - b.dy)) / d;
  final y = (a2 * (c.dx - b.dx) + b2 * (a.dx - c.dx) + c2 * (b.dx - a.dx)) / d;
  final centre = Offset(x, y);
  return (centre, (a - centre).distance);
}

/// Cuts every corner that has a radius: the cutter's circle, tangent to the
/// edges either side. Those edges may be arcs, so the tangent edges are
/// searched outward from the corner.
List<Offset> _round(List<Offset> p, List<double> r) {
  final n = p.length;
  final cuts = <(int, int, List<Offset>)>[];
  var reached = 0;
  for (var i = 1; i < n - 1; i++) {
    if (r[i] <= 0 || i <= reached) continue;
    final cut = _filletAt(p, i, r[i], reached);
    if (cut == null) continue;
    cuts.add(cut);
    reached = cut.$2;
  }
  final out = <Offset>[];
  var k = 0, ci = 0;
  while (k < n) {
    if (ci < cuts.length && k == cuts[ci].$1) {
      out.addAll(cuts[ci].$3);
      k = cuts[ci].$2 + 1;
      ci++;
    } else {
      out.add(p[k]);
      k++;
    }
  }
  return out;
}

(int, int, List<Offset>)? _filletAt(
  List<Offset> p,
  int i,
  double rad,
  int reached,
) {
  for (var d = 0; d <= 60; d++) {
    for (var a = 0; a <= d; a++) {
      final ja = i - 1 - a, kb = i + (d - a);
      if (ja < reached || kb + 1 >= p.length) continue;
      final arc = _tangentArc(p[ja], p[ja + 1], p[kb], p[kb + 1], rad);
      if (arc != null) return (ja + 1, kb, arc);
    }
  }
  return null;
}

List<Offset>? _tangentArc(
  Offset a0,
  Offset a1,
  Offset b0,
  Offset b1,
  double rad,
) {
  final la = (a1 - a0).distance, lb = (b1 - b0).distance;
  if (la < 1e-6 || lb < 1e-6) return null;
  final dA = (a1 - a0) / la, dB = (b1 - b0) / lb;
  final cr = dA.dx * dB.dy - dA.dy * dB.dx;
  if (cr.abs() < 1e-4) return null;
  var nA = Offset(-dA.dy, dA.dx);
  if (nA.dx * dB.dx + nA.dy * dB.dy < 0) nA = -nA;
  var nB = Offset(-dB.dy, dB.dx);
  if (-(nB.dx * dA.dx + nB.dy * dA.dy) < 0) nB = -nB;
  final pA = a0 + nA * rad, pB = b0 + nB * rad;
  final w = pB - pA;
  final s = (w.dx * dB.dy - w.dy * dB.dx) / cr;
  final c = pA + dA * s;
  final tA = c - nA * rad, tB = c - nB * rad;
  final sa = ((tA - a0).dx * dA.dx + (tA - a0).dy * dA.dy) / la;
  final sb = ((tB - b0).dx * dB.dx + (tB - b0).dy * dB.dy) / lb;
  if (sa < -1e-6 || sa > 1 + 1e-6 || sb < -1e-6 || sb > 1 + 1e-6) return null;
  final g0 = math.atan2(tA.dy - c.dy, tA.dx - c.dx);
  var dg = math.atan2(tB.dy - c.dy, tB.dx - c.dx) - g0;
  while (dg > math.pi) {
    dg -= 2 * math.pi;
  }
  while (dg < -math.pi) {
    dg += 2 * math.pi;
  }
  final steps = math.max(3, (dg.abs() / (math.pi / 18)).ceil());
  return [
    for (var k = 0; k <= steps; k++)
      c +
          Offset(math.cos(g0 + dg * k / steps), math.sin(g0 + dg * k / steps)) *
              rad,
  ];
}

List<Offset> _circle(double cx, double cy, double r) {
  final n = math.max(28, (r * 9).round());
  return [
    for (var i = 0; i < n; i++)
      Offset(
        cx + r * math.cos(2 * math.pi * i / n),
        cy + r * math.sin(2 * math.pi * i / n),
      ),
  ];
}

/// The one closed outline of [path], sampled.
List<Offset> _outline(Path path) {
  final out = <Offset>[];
  for (final m in path.computeMetrics()) {
    final n = math.max(8, (m.length / 0.5).ceil());
    for (var i = 0; i < n; i++) {
      out.add(m.getTangentForOffset(m.length * i / n)!.position);
    }
    break;
  }
  return out;
}

/// A pocket's outline: a rectangle, its corners at the cutter's radius.
List<Offset> _rounded(Rect r, double radius) {
  final p =
      _Pen()
        ..arc(Offset(r.right - radius, r.top + radius), radius, -90, 0)
        ..arc(Offset(r.right - radius, r.bottom - radius), radius, 0, 90)
        ..arc(Offset(r.left + radius, r.bottom - radius), radius, 90, 180)
        ..arc(Offset(r.left + radius, r.top + radius), radius, 180, 270);
  return p._p;
}

/// A slot the cutter leaves moving from [a] to [b]: straight sides, a full
/// round at each end.
List<Offset> _slot(Offset a, Offset b, double r) {
  final d = b - a;
  final ang = math.atan2(d.dy, d.dx) * 180 / math.pi;
  final p =
      _Pen()
        ..arc(b, r, ang - 90, ang + 90)
        ..arc(a, r, ang + 90, ang + 270);
  return p._p;
}

/// A closed outline and the outward normal of each of its edges. A hole
/// contour has material outside it: its normals point into the hole.
final class _Contour {
  _Contour(List<Offset> raw, {this.hole = false}) : pts = _dedupe(raw) {
    var area = 0.0;
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % n];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    // Clockwise on screen (y down) has positive area; then the outward
    // normal of an edge is its direction turned a quarter anticlockwise.
    final sign = (area > 0 ? 1.0 : -1.0) * (hole ? -1 : 1);
    normals = [
      for (var i = 0; i < n; i++) _normal(pts[i], pts[(i + 1) % n], sign),
    ];
  }

  final List<Offset> pts;
  final bool hole;

  /// Pointing out of the material, per edge `pts[i] -> pts[i + 1]`.
  late final List<Offset> normals;

  late final Path path = Path()..addPolygon(pts, true);

  static Offset _normal(Offset a, Offset b, double sign) {
    final d = b - a;
    final l = d.distance;
    return l < 1e-9 ? Offset.zero : Offset(d.dy, -d.dx) / l * sign;
  }

  static List<Offset> _dedupe(List<Offset> raw) {
    final out = <Offset>[];
    for (final p in raw) {
      if (out.isEmpty || (p - out.last).distance > 1e-3) out.add(p);
    }
    while (out.length > 2 && (out.first - out.last).distance <= 1e-3) {
      out.removeLast();
    }
    return out;
  }
}

enum _Cut {
  /// Drilled or milled right through: the board shows in it.
  through,

  /// A drilled blind hole: dark at the bottom.
  blind,

  /// A pocket: a floor a step down, walls round it.
  pocket,
}

final class _Feature {
  _Feature(List<Offset> pts, this.cut, {this.minPixels = 0, this.depth = 1})
    : contour = _Contour(pts, hole: true);

  final _Contour contour;
  final _Cut cut;

  /// How many steps down a pocket's floor lies: deeper floors sit further
  /// in the shade of their walls.
  final int depth;

  /// Below this piece size the feature is left out: it would be mud.
  final double minPixels;
}

/// One level of the stock: everything at one height, and what is cut in it.
final class _Part {
  _Part(this.outline, {this.features = const []});

  final _Contour outline;
  final List<_Feature> features;

  Path face(double px) {
    final holes = Path();
    var any = false;
    for (final f in features) {
      if (f.cut == _Cut.through && px >= f.minPixels) {
        holes.addPath(f.contour.path, Offset.zero);
        any = true;
      }
    }
    return any
        ? Path.combine(PathOperation.difference, outline.path, holes)
        : outline.path;
  }
}

final class _Piece {
  _Piece(this.parts);

  /// Lowest level first: a terrace is a part standing on the one before.
  final List<_Part> parts;

  Path silhouette(double px) {
    var out = parts.first.face(px);
    for (final part in parts.skip(1)) {
      out = Path.combine(PathOperation.union, out, part.face(px));
    }
    return out;
  }
}

/// Pawn, knight, bishop, rook, queen, king; and the same cut bolder, for
/// the smallest sizes.
final List<_Piece> _pieces = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];
final List<_Piece> _smallPieces = [
  _pawn(small: true),
  _knight(small: true),
  _bishop(small: true),
  _rook(small: true),
  _queen(small: true),
  _king(small: true),
];

// Every piece stands on the same foot: a plate with a shoulder milled into
// it, the upper step's corners chamfered off, the body rising out of it
// through the cutter's radius.
const double _footTop = 82.0;

void _foot(_Pen p, double half, double bodyAt) {
  p
    ..to(50, 89)
    ..to(50 + half, 89)
    ..to(50 + half, 86.4)
    ..to(50 + half - 2.6, 86.4, _fine)
    ..to(50 + half - 2.6, 83.6)
    ..to(50 + half - 4.2, _footTop)
    ..to(bodyAt, _footTop, _tool);
}

_Piece _pawn({bool small = false}) {
  // A disc for a head on a short neck, a flange under it, and a stem
  // tapered straight down to the foot.
  final k = small ? 1.12 : 1.0;
  double x(double v) => 50 + (v - 50) * k;
  double y(double v) => 89 - (89 - v) * k;
  final r = 12.2 * k, cy = y(40.8), neck = 4.8 * k;
  final meet = math.sqrt(r * r - neck * neck);
  final p = _Pen();
  if (small) {
    p
      ..to(50, 89)
      ..to(x(68.5), 89)
      ..to(x(68.5), y(85))
      ..to(x(65.5), y(_footTop))
      ..to(x(60.8), y(_footTop), _tool);
  } else {
    _foot(p, 18.5, 60.8);
  }
  p
    ..to(x(55.6), y(57.6), _tool)
    ..to(x(59.2), y(57.6))
    ..to(x(60.4), y(56.4))
    ..to(x(60.4), y(55.2))
    ..to(x(59.2), y(54.0))
    ..to(50 + neck, y(54.0), _fine)
    ..to(50 + neck, cy + meet, _fine)
    ..arc(Offset(50, cy), r, math.atan2(meet, neck) * 180 / math.pi, -90);
  return _Piece([_Part(_Contour(p.mirrored()))]);
}

_Piece _rook({bool small = false}) {
  // Three merlons left standing between two flat-bottomed slots, a corbel
  // under them, and a window pocketed into the shaft.
  final p = _Pen();
  if (small) {
    p
      ..to(50, 89)
      ..to(73.5, 89)
      ..to(73.5, 85)
      ..to(70.5, _footTop)
      ..to(66.4, _footTop, _tool);
  } else {
    _foot(p, 23.5, 66.4);
  }
  const top = 19.5, half = 19.6;
  final slot = small ? 7.4 : 6.2;
  final depth = small ? 9.0 : 7.6;
  final merlon = (2 * half - 2 * slot) / 3;
  final s0 = 50 + merlon / 2, s1 = s0 + slot;
  p
    ..to(64.6, 47.6, _tool)
    ..to(50 + half, 43.4)
    ..to(50 + half, top)
    ..to(s1, top)
    ..to(s1, top + depth, _tool)
    ..to(s0, top + depth, _tool)
    ..to(s0, top)
    ..to(50, top);
  return _Piece([
    _Part(
      _Contour(p.mirrored()),
      features: [
        if (!small)
          _Feature(
            _rounded(const Rect.fromLTRB(44.6, 52.5, 55.4, 74.5), _tool),
            _Cut.pocket,
            minPixels: 60,
          ),
      ],
    ),
  ]);
}

_Piece _bishop({bool small = false}) {
  // A pointed mitre of two true arcs on a tapered stem, a disc finial on a
  // short neck, and a slot milled down into the mitre.
  final p = _Pen();
  if (small) {
    p
      ..to(50, 89)
      ..to(70, 89)
      ..to(70, 85)
      ..to(67, _footTop)
      ..to(60.4, _footTop, _tool);
  } else {
    _foot(p, 20, 60.4);
  }
  // The mitre: one arc for its belly, vertical at its widest, then a
  // straight pass tangent to it up to the point: an ogive, so it comes to a
  // point as a mitre does, not round as an egg.
  const bottom = Offset(60.6, 63.0);
  final widest = Offset(small ? 66.0 : 64.6, 50.0);
  const tip = Offset(50, 19.8);
  final a = bottom.dx - widest.dx, b = bottom.dy - widest.dy;
  final mr = -(a * a + b * b) / (2 * a);
  final mc = Offset(widest.dx - mr, widest.dy);
  final toTip = tip - mc;
  final tangentAt =
      math.atan2(toTip.dy, toTip.dx) + math.acos(mr / toTip.distance);
  final shoulder = mc + Offset(math.cos(tangentAt), math.sin(tangentAt)) * mr;
  const neck = 1.9;
  final fin = small ? 5.0 : 4.3, fy = small ? 15.4 : 16.0;
  final ay = tip.dy + (shoulder.dy - tip.dy) * neck / (shoulder.dx - 50);
  final fm = math.sqrt(fin * fin - neck * neck);
  p
    ..to(54.8, bottom.dy, _tool)
    ..to(bottom.dx, bottom.dy)
    ..arc(
      mc,
      mr,
      math.atan2(bottom.dy - mc.dy, bottom.dx - mc.dx) * 180 / math.pi,
      tangentAt * 180 / math.pi,
    )
    ..to(50 + neck, ay, _fine)
    ..to(50 + neck, fy + fm, _fine)
    ..arc(Offset(50, fy), fin, math.atan2(fm, neck) * 180 / math.pi, -90);
  return _Piece([
    _Part(
      _Contour(p.mirrored()),
      features: [
        if (!small)
          _Feature(
            _slot(const Offset(48.2, 50.2), const Offset(68.4, 32.6), 2.2),
            _Cut.pocket,
            minPixels: 40,
          ),
      ],
    ),
  ]);
}

_Piece _queen({bool small = false}) {
  // A goblet of straight passes, the waist cut by a large cutter; the crown
  // a plate milled into five teeth, straight flanks and the cutter's round
  // at every root, drilled through below.
  final p = _Pen();
  if (small) {
    p
      ..to(50, 89)
      ..to(73.5, 89)
      ..to(73.5, 85)
      ..to(70.5, _footTop)
      ..to(65, _footTop, _tool);
  } else {
    _foot(p, 23.5, 65);
  }
  // Each tooth keeps a hair of land at its tip, as a cut tooth does.
  final root = small ? 3.0 : 2.6;
  if (small) {
    p
      ..to(58.4, 58, 6)
      ..to(71.4, 33.4)
      ..to(77.0, 16.6, 1.2)
      ..to(68.0, 27.4, root)
      ..to(63.0, 11.8, 1.2)
      ..to(56.2, 24.4, root)
      ..to(51.3, 7.6)
      ..to(50, 7.6);
  } else {
    p
      ..to(57.6, 60, 7)
      ..to(70.4, 33.6)
      ..to(74.6, 19.6, 0.9)
      ..to(67.6, 28.6, root)
      ..to(62.2, 14.0, 0.9)
      ..to(56.0, 25.6, root)
      ..to(51.0, 10.2)
      ..to(50, 10.2);
  }
  return _Piece([
    _Part(
      _Contour(p.mirrored()),
      features: [
        if (!small)
          for (final x in const [41.0, 50.0, 59.0])
            _Feature(_circle(x, 36.4, 2.25), _Cut.through, minPixels: 64),
      ],
    ),
  ]);
}

_Piece _king({bool small = false}) {
  // A cup of straight passes with a flat-topped rim, and a cross cut from
  // the same plate, its inside corners at the cutter's radius.
  final w = small ? 1.15 : 1.0;
  final p = _Pen();
  if (small) {
    p
      ..to(50, 89)
      ..to(74, 89)
      ..to(74, 85)
      ..to(71, _footTop)
      ..to(66, _footTop, _tool);
  } else {
    _foot(p, 24, 65.4);
  }
  final stem = small ? 5.4 : 4.2;
  final armHalf = small ? 13.4 : 11.6;
  final armTop = small ? 9.8 : 11.6, armBottom = small ? 21.2 : 19.0;
  p
    ..to(50 + 7.6 * w, 59.5, 7)
    ..to(50 + 15.6 * w, 39.6)
    ..to(50 + 15.6 * w, 35.8)
    ..to(50 + 14.0 * w, 34.2)
    ..to(50 + stem, 34.2, _tool)
    ..to(50 + stem, armBottom, _fine)
    ..to(50 + armHalf, armBottom)
    ..to(50 + armHalf, armTop)
    ..to(50 + stem, armTop, _fine)
    ..to(50 + stem, small ? 4.8 : 5.6)
    ..to(50, small ? 4.8 : 5.6);
  // The cross is pocketed: a cross milled a step into the cross, its
  // walls one even thickness, the arm ends at the small cutter's radius.
  const wall = 1.9;
  final inlay =
      _Pen()
        ..to(50, armBottom - wall)
        ..to(50 + armHalf - wall, armBottom - wall, _fine)
        ..to(50 + armHalf - wall, armTop + wall, _fine)
        ..to(50 + stem - wall, armTop + wall)
        ..to(50 + stem - wall, 5.6 + wall, _fine)
        ..to(50, 5.6 + wall);
  final down =
      _Pen()
        ..to(50, armBottom - wall)
        ..to(50 + stem - wall, armBottom - wall)
        ..to(50 + stem - wall, 30.6, _fine)
        ..to(50, 30.6);
  final cross = Path.combine(
    PathOperation.union,
    Path()..addPolygon(inlay.mirrored(), true),
    Path()..addPolygon(down.mirrored(), true),
  );
  return _Piece([
    _Part(
      _Contour(p.mirrored()),
      features: [
        if (!small) _Feature(_outline(cross), _Cut.pocket, minPixels: 80),
      ],
    ),
  ]);
}

/// The back of the knight's neck: one true arc from the foot to the poll.
const Offset _back0 = Offset(68.6, _footTop),
    _backVia = Offset(72.8, 55),
    _back1 = Offset(58.6, 22.4);

_Piece _knight({bool small = false}) {
  // Not cut on an axis: a freehand profile, still only straight passes and
  // true arcs. The head is planes: a straight brow and nose, a squared
  // muzzle with a slot for a mouth, a straight jaw.
  final p = _Pen()..to(24.5, 89);
  if (small) {
    p
      ..to(75.5, 89)
      ..to(75.5, 85)
      ..to(72.5, _footTop)
      ..to(_back0.dx, _back0.dy, _tool);
  } else {
    p
      ..to(75.5, 89)
      ..to(75.5, 86.4)
      ..to(72.9, 86.4, _fine)
      ..to(72.9, 83.6)
      ..to(71.3, _footTop)
      ..to(_back0.dx, _back0.dy, _tool);
  }
  p.through(_backVia, _back1);
  p
    ..to(55.8, 8.6)
    ..to(50.8, 20.0, _fine)
    ..to(40.6, 25.4)
    ..to(22.4, 40.8)
    ..to(18.6, 44.6)
    ..to(18.6, 52.4)
    ..to(21.0, 54.8)
    ..to(31.4, 54.8)
    ..to(40.6, 49.6, 2.6)
    ..to(45.4, 57.6, 3.4)
    ..to(32.0, _footTop, _tool);
  if (small) {
    p
      ..to(27.5, _footTop)
      ..to(24.5, 85);
  } else {
    p
      ..to(28.7, _footTop)
      ..to(27.1, 83.6)
      ..to(27.1, 86.4, _fine)
      ..to(24.5, 86.4);
  }

  // The mane: the back of the neck milled down in two terraces, each a step
  // lower toward the back, cut concentric with it and run out through the
  // back edge. Their walls keep the cutter's radius where they turn.
  final (c, rb) = _circleThrough(_back0, _backVia, _back1);
  List<Offset> terrace(double inset, double yLow, double yHigh) {
    double angleAt(double y) {
      final x = c.dx + math.sqrt(rb * rb - (y - c.dy) * (y - c.dy));
      return math.atan2(y - c.dy, x - c.dx) * 180 / math.pi;
    }

    final a0 = angleAt(yLow), a1 = angleAt(yHigh);
    Offset at(double r, double a) =>
        c +
        Offset(math.cos(a * math.pi / 180), math.sin(a * math.pi / 180)) * r;
    final pen =
        _Pen()
          ..arc(c, rb + 5, a0, a1)
          ..to(at(rb - inset, a1).dx, at(rb - inset, a1).dy, _tool)
          ..arc(c, rb - inset, a1, a0);
    pen._r[pen._r.length - 1] = _tool;
    final back = at(rb + 5, a0);
    pen.to(back.dx, back.dy);
    return pen.closed();
  }

  return _Piece([
    _Part(
      _Contour(p.closed()),
      features: [
        if (!small) ...[
          _Feature(terrace(10.6, 76.6, 26.2), _Cut.pocket, minPixels: 56),
          _Feature(
            terrace(5.2, 71.8, 24.0),
            _Cut.pocket,
            minPixels: 56,
            depth: 2,
          ),
          _Feature(_circle(39.4, 31.6, 2.3), _Cut.blind, minPixels: 40),
          // The mouth: a slot run in well behind the face of the muzzle,
          // clear of its chamfer, the outline left whole: an engraved line,
          // not a notch. Only large enough pieces show it.
          _Feature(
            _slot(const Offset(23.4, 49.6), const Offset(29.0, 49.6), 0.85),
            _Cut.pocket,
            minPixels: 90,
          ),
        ],
      ],
    ),
  ]);
}

// ---------------------------------------------------------------- pieces

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels.
void paintMachinedPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final lod = pixelSize >= 80 ? 2 : (pixelSize >= 34 ? 1 : 0);
  final piece = (lod == 0 ? _smallPieces : _pieces)[kindIndex];
  final f = black ? _Finish.black : _Finish.white;
  final u = 100 / pixelSize; // glyph units per device pixel
  final body = piece.silhouette(pixelSize);

  if (lod == 0) {
    // Too small for a foot to read: a faint shade the whole piece throws,
    // under the one-pixel edge.
    final shift = Offset(math.max(1.3, 0.9 * u), math.max(1.8, 1.15 * u));
    c.drawPath(
      body.shift(shift),
      Paint()..color = _castShadow.withValues(alpha: 0.3),
    );
    _paintFlat(c, body, f, black, u);
    return;
  }

  // The piece stands on the plate: where its foot meets the plate it shades
  // it, a short way down and right, and nowhere else. A shadow cast up the
  // whole body would lift the piece off the plate like a badge. It fades in
  // just above the foot, so where a body meets its foot in an inside corner
  // the shade gathers there with no edge of its own. A layer's bounds are
  // only a hint and round out to whole pixels, so the band is clipped hard
  // where the fade is still clear, and the fade is laid over the whole
  // layer: no row of shade above the band escapes it.
  const foot = Rect.fromLTRB(0, 76, 100, 100);
  c.save();
  c.clipRect(foot);
  c.saveLayer(foot, Paint());
  c.drawPath(
    body.shift(Offset(0.8 * u.clamp(1.0, 2.0), 1.6)),
    Paint()
      ..color = _castShadow
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, lod == 2 ? 0.9 : 0.5),
  );
  c.drawPaint(
    Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = Gradient.linear(
        const Offset(0, 79),
        const Offset(0, 83),
        const [Color(0x00000000), Color(0xFF000000)],
      ),
  );
  c.restore();
  c.restore();

  // The chamfer is one diamond tool, so one narrow width on every edge,
  // never under a device pixel or it shimmers away.
  final w = math.max(1.45, 1.05 * u);
  for (final part in piece.parts) {
    _paintPart(c, part, f, kindIndex, w, u, pixelSize);
  }
}

void _paintPart(
  Canvas c,
  _Part part,
  _Finish f,
  int kind,
  double w,
  double u,
  double px,
) {
  final face = part.face(px);

  // The face: anodised, one broad fall of light across it. Clear anodise
  // only reads as metal once the brushing shows; on a small piece its full
  // fall would just look grey, so there it keeps nearer its flat tone.
  final faceLo =
      identical(f, _Finish.white)
          ? Color.lerp(f.faceLo, f.flat, 0.45 * (1 - _smooth(40, 90, px)))!
          : f.faceLo;
  c.drawPath(
    face,
    Paint()
      ..shader = Gradient.linear(const Offset(30, 10), const Offset(70, 90), [
        f.faceHi,
        faceLo,
      ]),
  );
  // Brushed along x, the face smears the light into an upright streak, a
  // little left of centre, toward the light.
  c.drawPath(
    face,
    Paint()
      ..shader = Gradient.linear(
        const Offset(18, 0),
        const Offset(82, 0),
        f.sheen,
        f.sheenStops,
      ),
  );
  final grain = f.grain * _smooth(56, 110, px);
  if (grain > 0) {
    // The grain of the brushing, one device pixel per line.
    final s = u;
    final matrix = Float64List.fromList([
      s, 0, 0, 0, //
      0, s, 0, 0,
      0, 0, 1, 0,
      kind * 37.0 * s, kind * 23.0 * s, 0, 1,
    ]);
    c.drawPath(
      face,
      Paint()
        ..shader = ImageShader(
          _Grain.image,
          TileMode.repeated,
          TileMode.repeated,
          matrix,
        )
        ..color = Color.fromRGBO(0, 0, 0, grain),
    );
  }

  final shown = [
    for (final ft in part.features)
      if (px >= ft.minPixels) ft,
  ];

  c.save();
  c.clipPath(face);
  // Pockets: a floor a step down, the upper-left wall's shade across it,
  // and the rim's chamfer: dim where it faces away, bright where it faces
  // the light. A pocket that runs out through an edge keeps that edge's
  // chamfer, drawn after it.
  final d = math.max(1.1, 1.0 * u);
  for (final ft in shown) {
    if (ft.cut != _Cut.pocket) continue;
    final floor = ft.contour.path;
    final k = math.pow(0.9, ft.depth - 1).toDouble();
    Color down(Color tone) => Color.from(
      alpha: 1,
      red: tone.r * k,
      green: tone.g * k,
      blue: tone.b * k,
    );
    // The floor takes the same fall of light as the face, a step down.
    c.drawPath(
      floor,
      Paint()
        ..shader = Gradient.linear(const Offset(30, 10), const Offset(70, 90), [
          down(f.floor),
          down(f.floorLo),
        ]),
    );
    c.drawPath(
      Path.combine(
        PathOperation.difference,
        floor,
        floor.shift(Offset(d * 0.8, d)),
      ),
      Paint()..color = const Color(0x3D000000),
    );
    final rim = <int, Path>{};
    _addChamfer(ft.contour, w * 0.85, rim);
    _drawBuckets(c, rim, f);
  }

  // The chamfers round the outline and round every hole.
  final buckets = <int, Path>{};
  _addChamfer(part.outline, w, buckets);
  for (final ft in shown) {
    if (ft.cut != _Cut.pocket) _addChamfer(ft.contour, w * 0.8, buckets);
  }
  _drawBuckets(c, buckets, f);
  c.restore();

  for (final ft in shown) {
    if (ft.cut == _Cut.blind) {
      c.drawPath(ft.contour.path, Paint()..color = f.bore);
    }
  }
}

void _drawBuckets(Canvas c, Map<int, Path> buckets, _Finish f) {
  final paint = Paint()..isAntiAlias = true;
  for (final e in buckets.entries) {
    paint.color = f.edge(e.key / (_levels - 1));
    c.drawPath(e.value, paint);
  }
}

/// Adds the chamfer facet of every edge of [k], [w] wide and on the
/// material's side of it, to the bucket of the light it catches.
void _addChamfer(_Contour k, double w, Map<int, Path> buckets) {
  final pts = k.pts;
  final ns = k.normals;
  final n = pts.length;
  final inner = List<Offset>.filled(n, Offset.zero);
  for (var i = 0; i < n; i++) {
    final n0 = ns[(i - 1 + n) % n], n1 = ns[i];
    var b = n0 + n1;
    final bl = b.distance;
    b = bl < 1e-4 ? n1 : b / bl;
    final cosH = b.dx * n1.dx + b.dy * n1.dy;
    final miter = cosH < 0.4 ? 2.5 : 1 / cosH;
    inner[i] = pts[i] - b * (w * miter);
  }
  for (var i = 0; i < n; i++) {
    final j = (i + 1) % n;
    final a = pts[i], b = pts[j];
    var d = b - a;
    final len = d.distance;
    if (len < 1e-6) continue;
    d = d / len;
    // Overlap neighbours a hair so no seam shows between facets.
    final e = d * 0.12;
    var ia = inner[i], ib = inner[j];
    final along = (ib - ia).dx * d.dx + (ib - ia).dy * d.dy;
    if (along < 0) {
      // The facet pinched to a point on a tight curve.
      ia = ib = Offset.lerp(ia, ib, 0.5)!;
    }
    final level = _level(ns[i]);
    (buckets[level] ??= Path()).addPolygon(
      _clockwise([a - e, b + e, ib + e, ia - e]),
      true,
    );
  }
}

List<Offset> _clockwise(List<Offset> q) {
  var area = 0.0;
  for (var i = 0; i < q.length; i++) {
    final a = q[i], b = q[(i + 1) % q.length];
    area += a.dx * b.dy - b.dx * a.dy;
  }
  return area >= 0 ? q : q.reversed.toList();
}

/// Smallest sizes: one clean fill, and one device-pixel edge: dark on the
/// lower right of white, bright bare metal on the upper left of black.
void _paintFlat(Canvas c, Path body, _Finish f, bool black, double u) {
  final fill = Paint()..isAntiAlias = true;
  c.drawPath(body, fill..color = f.flat);
  final e = math.max(0.8, 1.0 * u);
  final away = black ? Offset(e, e) : Offset(-e, -e);
  c.drawPath(
    Path.combine(PathOperation.difference, body, body.shift(away)),
    fill..color = f.flatEdge,
  );
}

// ---------------------------------------------------------------- texture

/// Brushed grain: one-device-pixel lines along x, each broken into a few
/// runs of slightly different tone, as a brush leaves them. No scratches.
/// Repeats without a seam; shared by the pieces and the plate.
abstract final class _Grain {
  static const int width = 256;
  static const int height = 192;
  static Image? _image;

  static Image get image => _image ??= _build();

  static Image _build() {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rng = math.Random(41);
    final paint = Paint()..isAntiAlias = false;
    double gauss() =>
        (rng.nextDouble() + rng.nextDouble() + rng.nextDouble()) / 1.5 - 1;
    for (var y = 0; y < height; y++) {
      final row = gauss();
      var x = 0.0;
      while (x < width) {
        final len = 30 + rng.nextDouble() * 140;
        final v = (row * 0.75 + gauss() * 0.25).clamp(-1.0, 1.0);
        paint.color =
            v > 0
                ? Color.fromRGBO(255, 255, 255, v * 0.07)
                : Color.fromRGBO(0, 0, 0, -v * 0.075);
        c.drawRect(
          Rect.fromLTWH(x, y.toDouble(), math.min(len, width - x), 1),
          paint,
        );
        x += len;
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: one champagne-anodised
/// plate brushed along x, with the dark squares milled as shallow pockets
/// across that grain and anodised graphite. Baked once per size.
void paintMachinedSurface(Canvas c, double side) {
  final sq = side / 8;
  final rng = math.Random(19);
  final grain = _smooth(24, 90, sq);
  final board = Rect.fromLTWH(0, 0, side, side);

  // The plate, brushed in one pass across every light square.
  c.drawRect(board, Paint()..color = _Plate.champagne);
  if (grain > 0) {
    c.drawRect(
      board,
      Paint()
        ..shader = ImageShader(
          _Grain.image,
          TileMode.repeated,
          TileMode.repeated,
          _identity,
        )
        ..color = Color.fromRGBO(0, 0, 0, grain * 0.8),
    );
  }

  // Brushed metal throws a light back as a streak across its grain. The
  // plate, brushed along x, carries one broad upright band and, past it, a
  // short dim one where the brushing turns the room away. It is the
  // plate's own, so it goes on before the pockets are cut and never lies
  // on their floors. The streak needs room to read as light; on a small
  // board it would only be a lighter file, so it fades out there.
  final streak = _smooth(34, 72, sq);
  if (streak > 0) {
    c.drawRect(
      board,
      Paint()
        ..shader = Gradient.linear(
          Offset.zero,
          Offset(side, 0),
          [
            for (final a in const [0.0, 0.0, 0.18, 0.0, -0.07, 0.0])
              a >= 0
                  ? Color.fromRGBO(255, 255, 255, a * streak)
                  : Color.fromRGBO(0, 0, 0, -a * streak),
          ],
          const [0, 0.12, 0.34, 0.6, 0.74, 1],
        ),
    );
  }

  // The pockets. An end mill can't cut a sharp inside corner, so each
  // pocket's corners inside the plate keep its radius; where a pocket runs
  // off the plate's edge it has no wall and no corner.
  final radius = sq >= 40 ? sq * 0.03 : 0.0;
  final reach = radius + 4;
  final wall = math.max(1.0, sq * 0.01);
  final pockets = Path();
  c.save();
  c.clipRect(board);
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      if ((file + rank).isOdd) continue;
      final top = (7 - rank) * sq;
      final left = file * sq;
      final r = Rect.fromLTRB(
        file == 0 ? left - reach : left,
        rank == 7 ? top - reach : top,
        file == 7 ? left + sq + reach : left + sq,
        rank == 0 ? top + sq + reach : top + sq,
      );
      final pocket = RRect.fromRectAndRadius(r, Radius.circular(radius));
      pockets.addRRect(pocket);
      final tone = 1 + (rng.nextDouble() - 0.5) * 0.016;
      c.drawRRect(
        pocket,
        Paint()
          ..color = Color.from(
            alpha: 1,
            red: (_Plate.graphite.r * tone).clamp(0.0, 1.0),
            green: (_Plate.graphite.g * tone).clamp(0.0, 1.0),
            blue: (_Plate.graphite.b * tone).clamp(0.0, 1.0),
          ),
      );
      if (grain > 0) {
        // Raster-milled across the plate's grain: the lines run along y.
        final ox = rng.nextDouble() * _Grain.width;
        final oy = rng.nextDouble() * _Grain.height;
        final matrix = Float64List.fromList([
          0, 1, 0, 0, //
          -1, 0, 0, 0,
          0, 0, 1, 0,
          left + ox, top + oy, 0, 1,
        ]);
        c.drawRRect(
          pocket,
          Paint()
            ..shader = ImageShader(
              _Grain.image,
              TileMode.repeated,
              TileMode.repeated,
              matrix,
            )
            ..color = Color.fromRGBO(0, 0, 0, grain * 0.55),
        );
      }
      if (sq >= 18) {
        final shape = Path()..addRRect(pocket);
        // The upper-left walls shade the floor beside them, falling off; the
        // lower-right walls face the light and show a lip of bare metal.
        for (final (reachK, alpha) in const [(3.0, 0.14), (1.3, 0.3)]) {
          c.drawPath(
            Path.combine(
              PathOperation.difference,
              shape,
              shape.shift(Offset(wall * reachK, wall * reachK)),
            ),
            Paint()..color = _Plate.wallShade.withValues(alpha: alpha),
          );
        }
        c.drawPath(
          Path.combine(
            PathOperation.difference,
            shape,
            shape.shift(Offset(-wall, -wall)),
          ),
          Paint()..color = _Plate.bare.withValues(alpha: 0.24),
        );
      }
    }
  }
  c.restore();

  // The pockets, milled along y, carry their streak lying down, across the
  // plate's: the cross grain is seen only in the light.
  if (streak > 0) {
    c.drawPath(
      pockets,
      Paint()
        ..shader = Gradient.linear(
          Offset.zero,
          Offset(0, side),
          [
            for (final a in const [0.0, 0.0, 0.078, 0.0, 0.0])
              Color.fromRGBO(255, 255, 255, a * streak),
          ],
          const [0, 0.1, 0.3, 0.56, 1],
        ),
    );
  }

  // One soft fall of light across the whole plate, upper left to lower
  // right. The grain dithers it, so it never bands.
  c.drawRect(
    board,
    Paint()
      ..shader = Gradient.linear(
        Offset.zero,
        Offset(side, side),
        const [Color(0x12FFFFFF), Color(0x00FFFFFF), Color(0x12000000)],
        const [0, 0.5, 1],
      ),
  );
}

final Float64List _identity = Float64List.fromList([
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);
