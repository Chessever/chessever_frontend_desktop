// Delft: tin-glazed earthenware.
//
// Each piece is a small thrown vessel: a foot ring, a bellied body that
// waists in under a collar, and the piece's head on top (the knight's head
// is press-moulded and set on a thrown plinth). It is dipped in tin glaze
// and painted into the raw glaze before firing, the way Delft painters
// worked: a full-strength outline first (the "trek"), then a diluted fill
// laid inside it (the "dikken"). White pieces are painted in cobalt; black
// pieces are glazed in cobalt and painted in white slip. The glaze is wiped
// off the foot so it cannot fuse to the kiln shelf, so a ring of bare buff
// clay shows at the base, and the glaze runs down in the kiln and lies
// thickest in the cove above the foot. One window lights the room, from the
// upper left; its reflection is the only highlight.
//
// A thrown part is a profile turned about the axis x = 50 and seen from a
// little above, so every ring projects as an ellipse (ry = _tilt * r). It is
// lit by a mesh of vertex colours computed from the surface normal,
// multiplied over the glaze and its painting. Pieces live in the 0..100 box,
// base at y = 89.
//
// The board is glazed tiles set in lime: an antimony ochre and a manganese
// brown, each a value step away from both glazes so white and cobalt pieces
// both stand clear on both. Tiles are hand-set, finely crazed, and painted
// at the corners in white slip so the four tiles meeting at an inner joint
// complete one small cross of lilies.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

// ---------------------------------------------------------------- the set

/// Delft pieces: thrown, tin-glazed and hand-painted earthenware.
final TesseraPieceSet delftPieces = TesseraPieceSet.custom(
  id: 'delft',
  painter: _paintDelftPiece,
  motion: const TesseraMotion(
    // Glazed earthenware is carried low and set down, never slid on a tile.
    flight: TesseraFlight.glide,
    // Fired clay meets glazed tile with a small hard rebound.
    landing: TesseraLanding.settle,
    // A taken piece cracks in two along a jagged line, as fired earthenware
    // does (glass shatters; clay splits).
    capture: TesseraCapture.split,
    // The pawn's glaze fuses into the new piece, as in a second firing.
    promotion: TesseraPromotion.dissolve,
    tempo: 1.1,
  ),
  sounds: const TesseraSoundSet.builtIn('delft'),
);

/// Antimony-ochre and manganese tiles set in lime.
const TesseraBoardTheme delftBoard = TesseraBoardTheme(
  id: 'delft',
  light: _antimony,
  dark: _manganese,
  paintSurface: _paintDelftBoard,
  // The last move's tiles take a second coat of their own glaze: each one
  // goes a value deeper in its own hue, the ochre to dark amber and the
  // manganese to umber, rather than turning a new colour. The tone is a
  // warm near-neutral, so where it reaches the lime it reads as shade.
  lastMove: Color(0x9E5C2E12),
  selected: Color(0xA85C2E12),
  // A dab of cobalt.
  destination: Color(0x7012193A),
  premove: Color(0x6612193A),
  // Iron red, the Delft painter's only red.
  check: Color(0xFFB2462D),
  veil: Color(0x521E140D),
  arrows: [
    Color(0xD9223A7C),
    Color(0xD9B2462D),
    Color(0xD94F7A49),
    Color(0xD9EEEFEA),
  ],
);

// ---------------------------------------------------------------- palette

const Color _antimony = Color(0xFFAC7C42);
const Color _manganese = Color(0xFF7E5E43);
const Color _lime = Color(0xFFC6BCA6);
const Color _biscuit = Color(0xFFC59C76);

/// One glaze and the paint laid into it.
final class _Glaze {
  const _Glaze({
    required this.body,
    required this.top,
    required this.shade,
    required this.pool,
    required this.inside,
    required this.paint,
    required this.wash,
    required this.thin,
    required this.gloss,
    required this.occlude,
    required this.bounce,
    required this.fresnel,
    required this.speck,
    required this.cobalt,
  });

  /// The fired glaze.
  final Color body;

  /// Multiply factor in full light. Below 1 on the white glaze, so the
  /// window's reflection is the one thing on it that reaches white.
  final double top;

  /// Multiply factors where the form turns fully from the light.
  final List<double> shade;

  /// Multiply factors where the glaze has pooled deepest.
  final List<double> pool;

  /// Multiply factors on surfaces inside a hollow.
  final List<double> inside;

  /// Decoration laid on full strength (the outline, "trek").
  final Color paint;

  /// Decoration laid diluted (the fill, "dikken").
  final Color wash;

  /// The glaze where it breaks thin over a sharp ridge.
  final Color thin;

  /// The window, reflected.
  final Color gloss;

  /// Shade a part throws onto the part below it.
  final Color occlude;

  /// Light thrown back up by the board onto the lower right of a form.
  final double bounce;

  /// Grazing reflection along the lit silhouette.
  final Color fresnel;

  /// Iron specks and pinholes in the glaze.
  final Color speck;

  final bool cobalt;
}

// Milky tin white, warm rather than blue-grey; its shade never drops below
// about 0.55 relative luminance, so it stays clear of the ochre tile. Where
// it lies thick it shows the trace of cobalt that whitened it: a faint
// blue-grey, never green.
const _Glaze _tin = _Glaze(
  body: Color(0xFFF4F1E9),
  top: 0.95,
  shade: [0.885, 0.88, 0.865],
  pool: [0.90, 0.915, 0.955],
  inside: [0.9, 0.9, 0.89],
  paint: Color(0xFF1F377A),
  wash: Color(0xFF6F8DC4),
  thin: Color(0xFFE6D8BE),
  gloss: Color(0xFFFFFFFF),
  occlude: Color(0x303A2E20),
  bounce: 0.03,
  fresnel: Color(0x00000000),
  speck: Color(0xFF6A5644),
  cobalt: false,
);

// Cobalt fired thick goes blue-black; it shows a brighter, greener blue only
// where it breaks thin over a rim.
const _Glaze _cobalt = _Glaze(
  body: Color(0xFF172757),
  top: 1,
  shade: [0.6, 0.62, 0.7],
  pool: [0.5, 0.56, 0.66],
  inside: [0.42, 0.45, 0.55],
  paint: Color(0xFFEDE8DA),
  wash: Color(0xFF7F92B8),
  thin: Color(0xFF4A7AA6),
  gloss: Color(0xF0D9E6F5),
  occlude: Color(0x8C050915),
  bounce: 0.07,
  fresnel: Color(0x7A4C7EAA),
  speck: Color(0xFF9DB0CC),
  cobalt: true,
);

// ---------------------------------------------------------------- helpers

/// How far the view looks down onto the board: a ring of radius r projects
/// as an ellipse of half-height _tilt * r.
const double _tilt = 0.11;

/// The light, from the upper left and a little in front.
const double _lx = -0.717, _ly = 0.558, _lz = 0.418;

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _mix(double a, double b, double t) => a + (b - a) * t;

Color _scale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

Color _times(Color c, Color f) =>
    Color.from(alpha: c.a, red: c.r * f.r, green: c.g * f.g, blue: c.b * f.b);

Color _factor(List<double> f, [double k = 1]) => Color.from(
  alpha: 1,
  red: (f[0] * k).clamp(0.0, 1.0),
  green: (f[1] * k).clamp(0.0, 1.0),
  blue: (f[2] * k).clamp(0.0, 1.0),
);

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

Path _polygon(List<Offset> pts) => Path()..addPolygon(pts, true);

Path _oval(Offset c, double rx, double ry) =>
    Path()..addOval(Rect.fromCenter(center: c, width: rx * 2, height: ry * 2));

List<Offset> _pairs(List<double> xy) => [
  for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1]),
];

Offset _catmull(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  return (p1 * 2 +
          (p2 - p0) * t +
          (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
          (p1 * 3 - p0 - p2 * 3 + p3) * t3) *
      0.5;
}

/// A smooth curve through [knots], [per] samples a segment.
List<Offset> _spline(List<Offset> knots, int per) {
  if (knots.length == 2) {
    return [
      for (var i = 0; i <= per; i++) Offset.lerp(knots[0], knots[1], i / per)!,
    ];
  }
  final out = <Offset>[];
  for (var i = 0; i < knots.length - 1; i++) {
    final p0 = knots[math.max(0, i - 1)];
    final p1 = knots[i];
    final p2 = knots[i + 1];
    final p3 = knots[math.min(knots.length - 1, i + 2)];
    for (var s = 0; s < per; s++) {
      out.add(_catmull(p0, p1, p2, p3, s / per));
    }
  }
  out.add(knots.last);
  return out;
}

/// Outline of one brush stroke along [spine]: the brush lands pressed
/// ([start] of its full width), swells to [width] at [head], and lifts off
/// to [end].
List<Offset> _stroke(
  List<Offset> spine,
  double width, {
  double head = 0.3,
  double start = 0.6,
  double end = 0,
}) {
  final pts = _spline(spine, 7);
  final n = pts.length;
  final left = <Offset>[];
  final right = <Offset>[];
  var dir = const Offset(1, 0);
  for (var i = 0; i < n; i++) {
    final f = i / (n - 1);
    final w =
        width /
        2 *
        (f < head
            ? _mix(start, 1, math.sin(math.pi / 2 * f / head))
            : _mix(
              end,
              1,
              math
                  .pow(math.cos(math.pi / 2 * (f - head) / (1 - head)), 0.85)
                  .toDouble(),
            ));
    final d = pts[math.min(n - 1, i + 1)] - pts[math.max(0, i - 1)];
    if (d.distance > 1e-9) dir = d / d.distance;
    final nrm = Offset(-dir.dy, dir.dx);
    left.add(pts[i] + nrm * w);
    right.add(pts[i] - nrm * w);
  }
  // The round mark where the brush first touched.
  final d0 = pts[1] - pts[0];
  final dir0 = d0 / d0.distance;
  final n0 = Offset(-dir0.dy, dir0.dx);
  final w0 = width / 2 * start;
  return [
    ...left,
    ...right.reversed,
    for (var k = 1; k < 6; k++)
      pts[0] +
          (-n0 * math.cos(math.pi * k / 6) - dir0 * math.sin(math.pi * k / 6)) *
              w0,
  ];
}

/// A leaf or petal from [base] to [tip], [w] at its widest, bowed sideways
/// by [bow]: the brush pressed down at the base and lifted toward the tip.
List<Offset> _leafShape(Offset base, Offset tip, double w, {double bow = 0}) {
  final d = tip - base;
  final len = d.distance;
  final dir = d / len;
  final n = Offset(-dir.dy, dir.dx);
  const steps = 10;
  final a = <Offset>[];
  final b = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final half = w / 2 * math.pow(math.sin(math.pi * t), 0.8) * (1 - 0.3 * t);
    final p = base + d * t + n * (bow * math.sin(math.pi * t));
    a.add(p + n * half);
    b.add(p - n * half);
  }
  return [...a, ...b.reversed];
}

/// The light on a surface of normal (nx, ny, nz), as multiply factors over
/// the glaze. [pool] is how deep the glaze lies there, 0 to 1.
Color _lit(
  double nx,
  double ny,
  double nz,
  _Glaze g, [
  double pool = 0,
  double flat = 0,
]) {
  final len = math.sqrt(nx * nx + ny * ny + nz * nz);
  final x = nx / len;
  final y = ny / len;
  final z = nz / len;
  final lambert = x * _lx + y * _ly + z * _lz;
  // [flat] lifts the shade on feed-card sizes, where a dark side would
  // sink a white piece into an ochre tile.
  final s = _mix(_smooth(-0.42, 0.92, lambert), 1, flat);
  final bounce = math.max(0.0, x * 0.55 - y * 0.6 + z * 0.3) * g.bounce;
  double ch(int i) => (math.min(g.top, _mix(g.shade[i], g.top, s) + bounce) *
          _mix(1, g.pool[i], pool))
      .clamp(0.0, 1.0);
  return Color.from(alpha: 1, red: ch(0), green: ch(1), blue: ch(2));
}

/// How much the light is evened out at the smallest sizes.
double _flat(_Glaze g, _Lod d) => d.level > 0 ? 0 : (g.cobalt ? 0.1 : 0.45);

/// Glaze runs down in the kiln and pools in the cove above the foot.
double _poolAt(double y) =>
    _smooth(77.5, 80.8, y) * (1 - _smooth(82.0, 83.6, y));

// ---------------------------------------------------------------- parts

/// Level of detail from the device-pixel size of a square.
final class _Lod {
  _Lod(double pixelSize)
    : px = 100 / pixelSize,
      level = pixelSize >= 84 ? 2 : (pixelSize >= 34 ? 1 : 0),
      figures = pixelSize >= 150;

  /// Glyph units per device pixel.
  final double px;

  /// 0: broad silhouette, outline and light. 1: bands, crown dots, mane,
  /// bridle. 2: borders, the window, specks in the glaze.
  final int level;

  /// Whether a sprig or a spray has the pixels to read as one, rather than
  /// as a mark like a letter.
  final bool figures;

  /// A painted line never thinner than about one device pixel.
  double line(double w) => math.max(w, px * 0.9);
}

/// One fired part of a piece.
abstract class _Part {
  Path get outline;

  /// Painting laid into the raw glaze, before the light.
  void Function(Canvas c, _Glaze g, _Lod d)? decor;

  /// Extra modelling drawn into the light layer.
  void Function(Canvas c, _Glaze g, _Lod d)? relief;

  /// The part's light, drawn into a layer that multiplies over its glaze.
  void shade(Canvas c, _Glaze g, _Lod d);

  /// Drawn last, inside the part: hollows, highlights.
  void finish(Canvas c, _Glaze g, _Lod d) {}

  /// Whether the part shades the parts it sits on.
  bool casts = true;

  /// Heights of sharp ridges, where the glaze runs thin.
  List<double> ridges = const [];
}

/// The window's reflection on a turned surface: centred at [uc] (the sine
/// of its angle round the axis), [hw] wide, from [y0] down to [y1]. A
/// [window] shows its four lights on a dome; otherwise it is drawn out
/// into a streak down a wall.
final class _Gloss {
  const _Gloss(
    this.uc,
    this.hw,
    this.y0,
    this.y1, {
    this.window = false,
    this.bars = true,
  });
  final double uc;
  final double hw;
  final double y0;
  final double y1;
  final bool window;

  /// Whether the glazing bars show: only on a dome big enough that four
  /// small lights cannot read as a pair of eyes.
  final bool bars;
}

/// A thrown part: a profile of (radius, y) knots from the bottom up, turned.
class _Turn extends _Part {
  _Turn(List<double> knots, {int per = 5, this.gloss})
    : rings = _spline(_pairs(knots), per);

  _Turn.ball(double cy, double radius, {this.gloss})
    : rings = [
        for (var k = 0; k <= 18; k++)
          Offset(
            radius * math.sin(math.pi * k / 18),
            cy + radius * math.cos(math.pi * k / 18),
          ),
      ];

  /// (radius, y), foot first.
  final List<Offset> rings;
  final _Gloss? gloss;

  late final Path _shape = _envelope(rings);
  @override
  Path get outline => _shape;

  final Map<(int, bool, double), Vertices> _meshes = {};

  /// The visible radius at height [y].
  double rAt(double y) {
    var best = -1.0;
    for (var i = 0; i < rings.length - 1; i++) {
      final a = rings[i];
      final b = rings[i + 1];
      final lo = math.min(a.dy, b.dy);
      final hi = math.max(a.dy, b.dy);
      if (y < lo || y > hi) continue;
      final f = hi - lo < 1e-6 ? 1.0 : (y - a.dy) / (b.dy - a.dy);
      best = math.max(best, _mix(a.dx, b.dx, f));
    }
    if (best >= 0) return best;
    return y > rings.first.dy ? rings.first.dx : rings.last.dx;
  }

  /// The surface point at [u] (sine of the angle from the front) and [y].
  Offset at(double u, double y) {
    final r = rAt(y);
    final v = u.clamp(-1.0, 1.0);
    return Offset(50 + r * v, y + _tilt * r * math.sqrt(1 - v * v));
  }

  /// The surface point [p].dx units round the surface from the front line.
  Offset onSurface(Offset p) {
    final r = math.max(rAt(p.dy), 0.01);
    final phi = (p.dx / r).clamp(-math.pi / 2, math.pi / 2);
    return Offset(50 + r * math.sin(phi), p.dy + _tilt * r * math.cos(phi));
  }

  /// A shape laid on the surface; [pts] in surface units.
  Path laid(List<Offset> pts) => _polygon([for (final p in pts) onSurface(p)]);

  /// A brush stroke laid on the surface; [spine] in surface units.
  Path brush(
    List<Offset> spine,
    double width, {
    double head = 0.3,
    double start = 0.6,
    double end = 0,
  }) => laid(_stroke(spine, width, head: head, start: start, end: end));

  /// A dab of paint on the surface, foreshortened as it turns away.
  Path dab(double sx, double y, double radius) {
    final r = math.max(rAt(y), 0.01);
    final phi = (sx / r).clamp(-1.45, 1.45);
    return _oval(onSurface(Offset(sx, y)), radius * math.cos(phi), radius);
  }

  /// A painted ring round the part between heights [y0] and [y1].
  Path band(double y0, double y1, {double wobble = 0, int seed = 0}) {
    const steps = 32;
    final a = <Offset>[];
    final b = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final u = -1 + 2 * i / steps;
      a.add(at(u, y0 + wobble * math.sin(u * 4.1 + seed * 1.7)));
      b.add(at(u, y1 + wobble * math.sin(u * 3.3 + seed * 2.9 + 1)));
    }
    // Run past the silhouette so the clip, not the band, ends it.
    a
      ..insert(0, a.first - const Offset(3, 0))
      ..add(a.last + const Offset(3, 0));
    b
      ..insert(0, b.first - const Offset(3, 0))
      ..add(b.last + const Offset(3, 0));
    return _polygon([...a, ...b.reversed]);
  }

  Path _streak(_Gloss s) {
    const steps = 14;
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final f = i / steps;
      final y = _mix(s.y0, s.y1, f);
      final w = s.hw * math.pow(math.sin(math.pi * f), 0.6).toDouble();
      left.add(at(s.uc - w, y));
      right.add(at(s.uc + w, y));
    }
    return _polygon([...left, ...right.reversed]);
  }

  Path _pane(double u0, double u1, double y0, double y1) {
    const n = 4;
    return _polygon([
      for (var i = 0; i < n; i++) at(_mix(u0, u1, i / n), y0),
      for (var i = 0; i < n; i++) at(u1, _mix(y0, y1, i / n)),
      for (var i = 0; i < n; i++) at(_mix(u1, u0, i / n), y1),
      for (var i = 0; i < n; i++) at(u0, _mix(y1, y0, i / n)),
    ]);
  }

  /// The window: two lights wide and two high, its glazing bars showing
  /// when there are pixels enough for them.
  List<Path> _window(_Gloss s, bool bars) {
    if (!bars) return [_pane(s.uc - s.hw, s.uc + s.hw, s.y0, s.y1)];
    final gu = s.hw * 0.24;
    final gy = (s.y1 - s.y0) * 0.15;
    final ym = _mix(s.y0, s.y1, 0.44);
    return [
      for (final (u0, u1) in [
        (s.uc - s.hw, s.uc - gu / 2),
        (s.uc + gu / 2, s.uc + s.hw),
      ])
        for (final (y0, y1) in [(s.y0, ym - gy / 2), (ym + gy / 2, s.y1)])
          _pane(u0, u1, y0, y1),
    ];
  }

  double _slope(int i) {
    final a = rings[math.max(0, i - 1)];
    final b = rings[math.min(rings.length - 1, i + 1)];
    final dy = b.dy - a.dy;
    if (dy.abs() < 1e-4) return (b.dx - a.dx).sign * -8;
    return ((b.dx - a.dx) / dy).clamp(-8.0, 8.0);
  }

  /// The front half of the part as a lit triangle mesh, with a skirt past
  /// the silhouette so the antialiased clip makes every edge.
  Vertices _mesh(_Glaze g, int cols, double flat) {
    final n = rings.length;
    final perRow = cols + 3;
    final pos = Float32List((n + 1) * perRow * 2);
    final colors = Int32List((n + 1) * perRow);
    var k = 0;
    for (var i = -1; i < n; i++) {
      final ring = rings[math.max(0, i)];
      final r = ring.dx;
      final y = ring.dy + (i < 0 ? 1.8 : 0);
      final slope = _slope(math.max(0, i));
      final pool = _poolAt(ring.dy);
      final skirt = math.min(1.8, 0.15 * r + 0.25);
      for (var j = -1; j <= cols + 1; j++) {
        final phi = -math.pi / 2 + math.pi * j.clamp(0, cols) / cols;
        final sx = math.sin(phi);
        final cz = math.cos(phi);
        var x = 50 + r * sx;
        if (j < 0) x -= skirt;
        if (j > cols) x += skirt;
        pos[k * 2] = x;
        pos[k * 2 + 1] = y + _tilt * r * cz;
        colors[k] = _lit(sx, slope, cz, g, pool, flat).toARGB32();
        k++;
      }
    }
    final idx = Uint16List(n * (perRow - 1) * 6);
    var m = 0;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < perRow - 1; j++) {
        final a = i * perRow + j;
        final b = a + 1;
        final c = a + perRow;
        final d = c + 1;
        idx
          ..[m++] = a
          ..[m++] = b
          ..[m++] = c
          ..[m++] = b
          ..[m++] = d
          ..[m++] = c;
      }
    }
    return Vertices.raw(
      VertexMode.triangles,
      pos,
      colors: colors,
      indices: idx,
    );
  }

  @override
  void shade(Canvas c, _Glaze g, _Lod d) {
    // Faces turned up to the light (tops, the back of a rim), then the mesh.
    final flat = _flat(g, d);
    c.drawPath(outline, Paint()..color = _lit(0, 1, 0, g, 0, flat));
    final cols = const [10, 16, 22][d.level];
    final mesh = _meshes.putIfAbsent((
      cols,
      g.cobalt,
      flat,
    ), () => _mesh(g, cols, flat));
    c.drawVertices(mesh, BlendMode.dst, Paint());
    relief?.call(c, g, d);
  }

  @override
  void finish(Canvas c, _Glaze g, _Lod d) {
    final s = gloss;
    if (s == null) return;
    final paint = Paint()..color = g.gloss;
    if (s.window && d.level > 0) {
      for (final p in _window(s, d.level == 2 && s.bars)) {
        c.drawPath(p, paint);
      }
    } else if (!s.window && g.cobalt) {
      // On cobalt a flat white streak would read as one more slip stroke.
      // The window's light down a wall is narrower, bluer, and fades in at
      // the shoulder and out toward the belly.
      c.drawPath(
        _streak(_Gloss(s.uc, s.hw * 0.7, s.y0, s.y1)),
        Paint()
          ..shader = Gradient.linear(
            Offset(50, s.y0),
            Offset(50, s.y1),
            const [
              Color(0x00BFD0E8),
              Color(0x99BFD0E8),
              Color(0x59BFD0E8),
              Color(0x00BFD0E8),
            ],
            const [0, 0.25, 0.7, 1],
          ),
      );
    } else {
      c.drawPath(_streak(s), paint);
    }
  }
}

/// The silhouette of a turned solid seen from a little above: the union of
/// every ring's projected disc.
Path _envelope(List<Offset> rings) {
  var rMax = 0.0;
  for (final p in rings) {
    rMax = math.max(rMax, p.dx);
  }
  final xs = <double>[
    for (var i = 0; i <= 44; i++) -rMax + 2 * rMax * i / 44,
    for (final p in rings) ...[p.dx, -p.dx],
  ]..sort();
  final top = <Offset>[];
  final bottom = <Offset>[];
  double? last;
  for (final x in xs) {
    if (last != null && (x - last).abs() < 1e-4) continue;
    last = x;
    var lo = double.infinity;
    var hi = -double.infinity;
    final ax = x.abs();
    for (var i = 0; i < rings.length; i++) {
      final p = rings[i];
      if (p.dx + 1e-6 >= ax) {
        final dy = _tilt * math.sqrt(math.max(0, p.dx * p.dx - x * x));
        lo = math.min(lo, p.dy - dy);
        hi = math.max(hi, p.dy + dy);
      }
      // The side of the frustum between this ring and the next passes
      // through radius |x| somewhere: its contour, not a ring's lens.
      if (i + 1 < rings.length) {
        final q = rings[i + 1];
        final r0 = math.min(p.dx, q.dx);
        final r1 = math.max(p.dx, q.dx);
        if (r1 - r0 > 1e-6 && ax >= r0 && ax <= r1) {
          final y = _mix(p.dy, q.dy, (ax - p.dx) / (q.dx - p.dx));
          lo = math.min(lo, y);
          hi = math.max(hi, y);
        }
      }
    }
    if (lo == double.infinity) continue;
    top.add(Offset(50 + x, lo));
    bottom.add(Offset(50 + x, hi));
  }
  return _polygon([...top, ...bottom.reversed]);
}

/// The light across a vertical wall of radius [r], as a horizontal shader:
/// multiply factors for an outer wall's light layer, finished glaze colour
/// for an inner wall seen over the rim.
Shader _wallShader(double r, double y, _Glaze g, {bool inner = false}) {
  const n = 12;
  final colors = <Color>[];
  final stops = <double>[];
  for (var i = 0; i <= n; i++) {
    final phi = -math.pi / 2 + math.pi * i / n;
    final s = math.sin(phi);
    stops.add((1 + s) / 2);
    colors.add(
      inner
          // The inside of the far wall: it faces back toward the light.
          ? _times(
            _times(g.body, _lit(-s, 0.3, math.cos(phi), g)),
            _factor(g.inside),
          )
          : _lit(s, 0, math.cos(phi), g, _poolAt(y)),
    );
  }
  return Gradient.linear(Offset(50 - r, y), Offset(50 + r, y), colors, stops);
}

/// A press-moulded part in relief: a front face with rounded edges.
final class _Relief extends _Part {
  _Relief(
    this.face, {
    this.depth = 3.2,
    this.topFace = 0,
    this.glints = const [],
  });

  final Path face;

  /// Width of the rounded edge.
  final double depth;

  /// How much of the top faces shows above the front, seen from above.
  final double topFace;

  /// The window's reflection, as stroke outlines.
  final List<List<Offset>> glints;

  @override
  late final Path outline =
      topFace > 0 ? _union([face, face.shift(Offset(0, -topFace))]) : face;

  // The rounded edge: the band facing the light, and the band turned away.
  late final Path _litEdge = _minus(
    face,
    face.shift(Offset(depth * 0.8, depth)),
  );
  late final Path _darkEdge = _minus(
    face,
    face.shift(Offset(-depth * 0.8, -depth)),
  );

  @override
  void shade(Canvas c, _Glaze g, _Lod d) {
    final flat = _flat(g, d);
    c.drawPath(outline, Paint()..color = _lit(0, 1, 0, g, 0, flat));
    c.drawPath(face, Paint()..color = _lit(-0.1, 0.05, 1, g, 0, flat));
    final blur = MaskFilter.blur(BlurStyle.normal, depth * 0.36);
    c.drawPath(
      _litEdge,
      Paint()
        ..color = _lit(-0.85, 0.5, 0.35, g, 0, flat)
        ..maskFilter = blur,
    );
    c.drawPath(
      _darkEdge,
      Paint()
        ..color = _lit(0.8, -0.5, 0.3, g, 0, flat)
        ..maskFilter = blur,
    );
    relief?.call(c, g, d);
    // Glaze pooled where the moulding meets its foot.
    final b = face.getBounds();
    if (b.bottom < 70) return;
    c.drawRect(
      b,
      Paint()
        ..blendMode = BlendMode.multiply
        ..shader = Gradient.linear(
          Offset(0, math.max(b.top, 68)),
          Offset(0, b.bottom),
          [const Color(0xFFFFFFFF), _factor(g.pool)],
        ),
    );
  }

  @override
  void finish(Canvas c, _Glaze g, _Lod d) {
    if (d.level == 0) return;
    final paint = Paint()..color = g.gloss;
    for (final s in glints) {
      c.drawPath(_polygon(s), paint);
    }
  }
}

/// The rook's parapet: a thrown cylinder whose rim is cut into merlons, open
/// on top so its hollow shows between the front and back battlements.
final class _Battlement extends _Turn {
  _Battlement(
    super.knots, {
    required this.rimY,
    required this.notchY,
    required this.rIn,
    super.gloss,
  });

  final double rimY;
  final double notchY;
  final double rIn;

  double get rOut => rings.last.dx;

  // Six merlons round the rim: front gaps at +-30 degrees line up with the
  // back gaps, so each gap is cut clean through.
  late final double _xa = rOut * math.sin(19 * math.pi / 180);
  late final double _xb = rOut * math.sin(41 * math.pi / 180);

  double _arc(double x) =>
      _tilt * rIn * math.sqrt(math.max(0, 1 - (x / rIn) * (x / rIn)));

  late final Path _cut = _minus(super.outline, () {
    final gaps = <Path>[];
    for (final s in const [-1.0, 1.0]) {
      gaps.add(
        _polygon([
          Offset(50 + s * _xa, 0),
          Offset(50 + s * _xb, 0),
          for (var k = 0; k <= 8; k++)
            Offset(
              50 + s * _mix(_xb, _xa, k / 8),
              notchY - _arc(_mix(_xb, _xa, k / 8)),
            ),
        ]),
      );
    }
    return _union(gaps);
  }());

  @override
  Path get outline => _cut;

  late final Path _hollow = _union([
    _oval(Offset(50, rimY), rIn, _tilt * rIn),
    for (final s in const [-1.0, 1.0])
      _polygon([
        for (var k = 0; k <= 8; k++)
          Offset(
            50 + s * _mix(_xa, _xb, k / 8),
            notchY - _arc(_mix(_xa, _xb, k / 8)),
          ),
        for (var k = 8; k >= 0; k--)
          Offset(
            50 + s * _mix(_xa, _xb, k / 8),
            notchY + _arc(_mix(_xa, _xb, k / 8)),
          ),
      ]),
  ]);

  late final Path _rimTop = _minus(
    _oval(Offset(50, rimY), rOut, _tilt * rOut),
    _oval(Offset(50, rimY), rIn, _tilt * rIn),
  );

  @override
  void finish(Canvas c, _Glaze g, _Lod d) {
    c.drawPath(_rimTop, Paint()..color = _times(g.body, _lit(-0.2, 1, 0.1, g)));
    c.drawPath(
      _hollow,
      Paint()..shader = _wallShader(rIn, rimY, g, inner: true),
    );
    // Deeper in, less light reaches.
    c.drawPath(
      _hollow,
      Paint()
        ..shader = Gradient.linear(
          Offset(0, rimY - _tilt * rIn),
          Offset(0, notchY + _tilt * rIn),
          [const Color(0x00000000), const Color(0x4D000000)],
        ),
    );
    if (d.level > 0) {
      // The rim of every merlon, glazed thin where the knife cut it.
      c.drawPath(
        _rimTop,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = d.line(0.5)
          ..color = g.cobalt ? g.paint : g.thin,
      );
    }
    super.finish(c, g, d);
  }
}

/// Half of the queen's coronet: the rim of a thrown cup pinched up into
/// five thick points, each tipped with a dab of paint. The back half shows
/// the inside face of the points behind.
final class _Coronet extends _Part {
  _Coronet({
    required this.front,
    required this.r,
    required this.rimY,
    required this.peak,
    required this.bead,
  }) {
    casts = false;
  }

  final bool front;
  final double r;
  final double rimY;
  final double peak;
  final double bead;
  static const int _n = 5;

  // Points between the front and the sides, a valley straight ahead: the
  // finial stands clear, and the point behind it hides behind it.
  double _lift(double phi) =>
      peak * (1 - math.pow(math.cos(_n / 2 * phi).abs(), 1.25).toDouble());

  Offset _edge(double phi) => Offset(
    50 + r * math.sin(phi),
    rimY - _lift(phi) + _tilt * r * math.cos(phi),
  );

  Offset _rim(double phi) =>
      Offset(50 + r * math.sin(phi), rimY + _tilt * r * math.cos(phi));

  late final double _a0 = front ? -math.pi / 2 : math.pi / 2;

  late final List<Offset> _top = [
    for (var i = 0; i <= 120; i++) _edge(_a0 + math.pi * i / 120),
  ];

  late final Path _wall = _polygon([
    ..._top,
    for (var i = 120; i >= 0; i--) _rim(_a0 + math.pi * i / 120),
  ]);

  late final List<Offset> _beads = [
    for (var k = 0; k < _n; k++)
      if ((math.cos(2 * math.pi * (k + 0.5) / _n) >= 0) == front &&
          math.sin(2 * math.pi * (k + 0.5) / _n).abs() > 0.3)
        _edge(2 * math.pi * (k + 0.5) / _n) - Offset(0, bead * 0.55),
  ];

  @override
  late final Path outline = _union([
    _wall,
    for (final b in _beads) _oval(b, bead, bead),
  ]);

  @override
  void shade(Canvas c, _Glaze g, _Lod d) {
    if (front) {
      c.drawPath(_wall, Paint()..shader = _wallShader(r, rimY, g));
    }
  }

  @override
  void finish(Canvas c, _Glaze g, _Lod d) {
    if (!front) {
      c.drawPath(_wall, Paint()..shader = _wallShader(r, rimY, g, inner: true));
    }
    // The cut rim has thickness: glaze runs thin along it.
    c.drawPath(
      Path()..addPolygon(_top, false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d.line(front ? 0.7 : 0.9)
        ..strokeJoin = StrokeJoin.round
        ..color = g.cobalt ? g.thin : g.thin.withValues(alpha: 0.9),
    );
    // Each point is dabbed with paint.
    for (final b in _beads) {
      c.drawCircle(
        b,
        bead,
        Paint()
          ..shader = Gradient.radial(
            b + Offset(-bead * 0.4, -bead * 0.45),
            bead * 1.7,
            [g.paint, _times(g.paint, _factor(g.shade, 0.9))],
          ),
      );
      if (d.level == 2) {
        c.drawCircle(
          b + Offset(-bead * 0.38, -bead * 0.42),
          bead * 0.3,
          Paint()..color = g.gloss.withValues(alpha: g.gloss.a * 0.85),
        );
      }
    }
  }
}

final class _Model {
  _Model(this.parts, {required this.footR});
  final List<_Part> parts;
  final double footR;
  late final Rect _bounds = parts
      .map((p) => p.outline.getBounds())
      .reduce((a, b) => a.expandToInclude(b))
      .inflate(4);

  /// Paints, in [color], the sliver of the silhouette left uncovered when
  /// the piece is moved by [shift]: the edges facing away from the move.
  void edge(Canvas c, Offset shift, Color color) {
    c.saveLayer(_bounds, Paint());
    final fill = Paint()..color = color;
    for (final p in parts) {
      c.drawPath(p.outline, fill);
    }
    final cut = Paint()..blendMode = BlendMode.dstOut;
    for (final p in parts) {
      c.drawPath(p.outline.shift(shift), cut);
    }
    c.restore();
  }

  /// The painter's outline round the whole silhouette, [width] wide, drawn
  /// before the parts so they cover its inner half.
  void trek(Canvas c, double width, Color color) {
    final line =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2
          ..strokeJoin = StrokeJoin.round
          ..color = color;
    for (final p in parts) {
      c.drawPath(p.outline, line);
    }
  }
}

// ---------------------------------------------------------------- painting

Paint _ink(_Glaze g) => Paint()..color = g.paint;

Paint _washPaint(_Glaze g) => Paint()..color = g.wash;

Paint _line(_Glaze g, double w) =>
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = g.paint;

/// A painted shape the Delft way: diluted fill, then the drawn outline.
void _dikken(Canvas c, Path p, _Glaze g, _Lod d, [double trek = 0.42]) {
  c
    ..drawPath(p, _washPaint(g))
    ..drawPath(p, _line(g, d.line(trek)));
}

/// A wash band between two drawn lines; one solid band when small.
void _paintedBand(
  Canvas c,
  _Turn t,
  _Glaze g,
  _Lod d,
  double y0,
  double y1, {
  int seed = 0,
}) {
  if (d.level == 1) {
    c
      ..drawPath(t.band(y0, y1), _washPaint(g))
      ..drawPath(t.band(y0, y0 + d.line(0.7)), _ink(g));
    return;
  }
  final w = d.line(0.55);
  c
    ..drawPath(t.band(y0, y1, wobble: 0.1, seed: seed), _washPaint(g))
    ..drawPath(t.band(y0, y0 + w, wobble: 0.08, seed: seed + 1), _ink(g))
    ..drawPath(t.band(y1 - w, y1, wobble: 0.08, seed: seed + 2), _ink(g));
}

/// Iron specks and pinholes in the glaze, seeded per piece so no two
/// pieces carry the same ones.
void _specks(Canvas c, _Turn t, _Glaze g, int seed, double y0, double y1) {
  final rng = math.Random(seed);
  for (var i = 0; i < 6; i++) {
    final y = _mix(y0, y1, rng.nextDouble());
    final sx = (rng.nextDouble() * 2 - 1) * t.rAt(y) * 1.25;
    final rad = 0.2 + rng.nextDouble() * 0.2;
    c.drawPath(
      t.dab(sx, y, rad),
      Paint()..color = g.speck.withValues(alpha: 0.5 + 0.35 * rng.nextDouble()),
    );
  }
}

/// Cobalt fires unevenly: the glaze is mottled deeper where it lay thick.
void Function(Canvas, _Glaze, _Lod) _mottle(
  _Turn t,
  int seed,
  double y0,
  double y1,
) => (c, g, d) {
  if (!g.cobalt || d.level == 0) return;
  final rng = math.Random(seed);
  for (var i = 0; i < 5; i++) {
    final y = _mix(y0, y1, rng.nextDouble());
    final sx = (rng.nextDouble() * 2 - 1) * t.rAt(y) * 0.9;
    final p = t.onSurface(Offset(sx, y));
    c.drawOval(
      Rect.fromCenter(
        center: p,
        width: 5 + rng.nextDouble() * 6,
        height: 3 + rng.nextDouble() * 4,
      ),
      Paint()
        ..color = const Color(0xFFC4CAD6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
  }
};

// ---------------------------------------------------------------- feet

/// A thrown foot ring of radius [r] whose front edge stands on y = 89,
/// rising to meet the body at radius [rJoin]. Bare clay at the very
/// bottom, a painted band on the bead.
_Turn _footTurn(double r, double rJoin, {double yJoin = 81.2}) {
  final yb = 89 - _tilt * r - 0.1;
  final t = _Turn([
    r * 0.965, yb, r, yb - 1.4, r * 0.995, yb - 3.2, r * 0.93, yb - 4.6, //
    r * 0.8, yb - 5.6, rJoin, yJoin,
  ]);
  t
    ..ridges = [yb - 3.9]
    ..decor = (c, g, d) {
      if (d.level == 0) {
        // The foot rim, painted: on cobalt it keeps the base off a dark tile.
        if (g.cobalt) {
          c.drawPath(t.band(yb - 3.1, yb - 3.1 + d.line(1.1)), _ink(g));
        }
        return;
      }
      _paintedBand(c, t, g, d, yb - 3.3, yb - 1.2, seed: 1);
      if (d.level < 2) return;
      // The glaze stops short of the shelf in a rolled edge; below it the
      // bare buff body shows.
      c
        ..drawPath(t.band(yb - 0.75, yb + 3), Paint()..color = _biscuit)
        ..drawPath(
          t.band(yb - 1.25, yb - 0.7),
          Paint()..color = _times(g.body, _factor(g.pool, 0.92)),
        );
    };
  return t;
}

/// A collar's edge, drawn.
void Function(Canvas, _Glaze, _Lod) _collarLine(_Turn t, double y) => (
  c,
  g,
  d,
) {
  if (d.level == 0 && !g.cobalt) return;
  final h = d.line(d.level == 0 ? 1.0 : 0.7) / 2;
  c.drawPath(t.band(y - h, y + h), _ink(g));
};

// ---------------------------------------------------------------- pieces

List<_Model> _build(double k) => [
  _pawn(k),
  _knight(k),
  _bishop(k),
  _rook(k),
  _queen(k),
  _king(k),
];

/// Full-size models, and broader ones for feed-card sizes, where a body,
/// a stem and a head need about a fifth more mass to keep their shapes.
final List<_Model> _models = _build(1);
final List<_Model> _broad = _build(1.2);

/// Foot radii grow less than bodies when broadened.
double _fk(double k) => 1 + (k - 1) * 0.3;

_Model _pawn(double k) {
  final foot = _footTurn(19.0 * _fk(k), 12.6 * k);
  final body = _Turn([
    12.6 * k, 81.6, 14.6 * k, 78.8, 15.0 * k, 75.8, 13.6 * k, 71.6, //
    10.6 * k, 67.4, 8.2 * k, 63.8, 7.2 * k, 61.0, 7.2 * k, 59.8,
  ], gloss: const _Gloss(-0.66, 0.05, 64.0, 70.0));
  final collar = _Turn([
    7.3 * k, 60.2, 11.0 * k, 59.6, 12.1 * k, 58.4, 11.7 * k, 57.2, //
    8.2 * k, 56.4, 6.4 * k, 56.0,
  ]);
  final head = _Turn.ball(
    46.2,
    10.8 * k,
    gloss: const _Gloss(-0.5, 0.17, 38.2, 43.0, window: true),
  );
  collar
    ..decor = _collarLine(collar, 58.4)
    ..ridges = [57.3];
  body
    ..relief = _mottle(body, 11, 63, 80)
    ..decor = (c, g, d) {
      if (d.level < 2) return;
      // A painted collar under the neck; below it a sprig of berries, or
      // at board sizes a string of dots round the belly.
      _paintedBand(c, body, g, d, 61.2, 63.4, seed: 4);
      final m = g.cobalt ? -1.0 : 1.0;
      if (!d.figures) {
        for (var j = -4; j <= 4; j++) {
          final sx = (j + (g.cobalt ? 0.5 : 0)) * 4.6;
          c.drawPath(body.dab(sx, 74.4, j.isEven ? 1.1 : 0.8), _ink(g));
        }
        _specks(c, body, g, g.cobalt ? 101 : 1, 64, 80);
        return;
      }
      Offset p(double x, double y) => Offset(m * x, y);
      final stem = body.brush(
        [p(-6.2, 79.0), p(-2.6, 75.4), p(1.4, 72.4), p(4.6, 68.8)],
        0.9,
        head: 0.2,
        start: 0.9,
        end: 0.4,
      );
      c.drawPath(stem, _ink(g));
      for (final (b, tip, bow) in [
        (p(-3.4, 76.2), p(-8.4, 72.4), -0.9 * m),
        (p(0.4, 73.2), p(5.6, 74.8), 0.8 * m),
      ]) {
        _dikken(c, body.laid(_leafShape(b, tip, 3.4, bow: bow)), g, d);
        c.drawPath(
          body.brush([b, Offset.lerp(b, tip, 0.8)!], 0.4, start: 0.8),
          _ink(g),
        );
      }
      for (final (x, y, r) in [
        (4.9, 67.6, 1.25),
        (7.2, 69.4, 1.1),
        (3.0, 65.6, 1.0),
      ]) {
        c.drawPath(body.dab(m * x, y, r), _ink(g));
      }
      _specks(c, body, g, g.cobalt ? 101 : 1, 64, 80);
    };
  head.relief = _mottle(head, 12, 37, 55);
  head.decor = (c, g, d) {
    if (d.level < 2) return;
    _specks(c, head, g, g.cobalt ? 102 : 2, 38, 54);
  };
  return _Model([foot, body, collar, head], footR: 19.0 * _fk(k));
}

_Model _bishop(double k) {
  final foot = _footTurn(19.5 * _fk(k), 12.4 * k);
  final body = _Turn([
    12.4 * k, 81.6, 14.2 * k, 78.8, 14.4 * k, 75.8, 12.6 * k, 71.0, //
    9.6 * k, 65.8, 7.4 * k, 61.4, 6.6 * k, 57.6, 6.6 * k, 55.8,
  ], gloss: const _Gloss(-0.66, 0.05, 60.0, 66.0));
  final collar = _Turn([
    6.8 * k, 56.2, 10.8 * k, 55.6, 11.8 * k, 54.4, 11.4 * k, 53.2, //
    8.0 * k, 52.4, 6.2 * k, 52.0,
  ]);
  final mitre = _Turn([
    6.2 * k, 52.4, 9.4 * k, 50.8, 11.6 * k, 47.2, 12.2 * k, 42.6, //
    11.4 * k, 37.6, 9.4 * k, 33.0, 6.6 * k, 29.2, 3.4 * k, 26.6, 0, 25.6,
  ], gloss: const _Gloss(-0.68, 0.06, 36.0, 46.0));
  final knob = _Turn.ball(
    22.2,
    3.7 * k,
    gloss: const _Gloss(-0.5, 0.2, 19.6, 21.8, window: true, bars: false),
  );
  collar
    ..decor = _collarLine(collar, 54.4)
    ..ridges = [53.3];
  mitre.decor = (c, g, d) {
    // The slit, cut into the mitre and flooded with paint. It runs down to
    // the right, away from the window's reflection on the left.
    final w = const [4.6, 3.0, 2.4][d.level];
    c.drawPath(
      mitre.brush(
        const [Offset(-7.0, 34.6), Offset(-2.4, 38.6), Offset(4.8, 44.4)],
        w,
        head: 0.5,
        start: 0.85,
        end: 0.35,
      ),
      _ink(g),
    );
    if (d.level == 0) {
      if (g.cobalt) c.drawPath(mitre.band(49.4, 49.4 + d.line(1.0)), _ink(g));
      return;
    }
    c.drawPath(mitre.band(49.0, 49.0 + d.line(0.7)), _ink(g));
    if (d.level < 2) return;
    for (final sx in const [-8.0, -4.0, 0.0, 4.0, 8.0]) {
      c.drawPath(mitre.dab(sx, 47.3, 0.62), _ink(g));
    }
  };
  mitre.relief = _mottle(mitre, 21, 28, 50);
  body
    ..relief = _mottle(body, 22, 58, 80)
    ..decor = (c, g, d) {
      if (d.level < 2) return;
      // A ring of stiff upright leaves round the belly, the border Delft
      // took from Chinese vases; each turns away with the surface.
      final m = g.cobalt ? 1.4 : 0.0;
      for (var j = -4; j <= 4; j++) {
        final sx = j * 6.0 + m;
        if (sx.abs() > 18.5) continue;
        final leaf = body.laid(
          _leafShape(Offset(sx, 79.4), Offset(sx + 0.3, 69.6), 4.4),
        );
        _dikken(c, leaf, g, d);
        c.drawPath(
          body.brush([Offset(sx, 78.8), Offset(sx + 0.25, 72.0)], 0.4),
          _ink(g),
        );
      }
      c.drawPath(body.band(66.6, 66.6 + d.line(0.55), wobble: 0.08), _ink(g));
      _specks(c, body, g, g.cobalt ? 103 : 3, 58, 80);
    };
  return _Model([foot, body, collar, mitre, knob], footR: 19.5 * _fk(k));
}

_Model _rook(double k) {
  final kr = 1 + (k - 1) * 0.45;
  final foot = _footTurn(22.5 * _fk(k), 19.0 * kr, yJoin: 81.4);
  final body = _Turn([
    19.0 * kr, 81.6, 18.0 * kr, 76.0, 17.2 * kr, 66.0, 17.2 * kr, 55.0, //
    17.8 * kr, 47.6, 18.6 * kr, 45.4,
  ], gloss: const _Gloss(-0.68, 0.045, 47.0, 79.0));
  final head = _Battlement(
    [
      18.6 * kr, 45.8, 20.8 * kr, 44.6, 21.8 * kr, 42.6, 22.0 * kr, 40.2, //
      22.0 * kr, 32.0, 22.0 * kr, 25.8,
    ],
    rimY: 25.8,
    notchY: 32.0,
    rIn: 17.6 * kr,
    gloss: const _Gloss(-0.66, 0.05, 33.0, 41.0),
  );
  body
    ..relief = _mottle(body, 31, 48, 80)
    ..decor = (c, g, d) {
      // A painted doorway, the way Delft tiles draw a tower.
      final door = <Offset>[
        const Offset(-3.6, 79.6),
        const Offset(-3.6, 71.0),
        for (var k = 1; k < 12; k++)
          Offset(
            -3.6 * math.cos(math.pi * k / 12),
            71.0 - 3.6 * math.sin(math.pi * k / 12),
          ),
        const Offset(3.6, 71.0),
        const Offset(3.6, 79.6),
      ];
      final shape = body.laid(door);
      if (d.level == 0) {
        if (g.cobalt) c.drawPath(body.band(52.6, 52.6 + d.line(1.1)), _ink(g));
        return;
      }
      if (d.level == 1) {
        c
          ..drawPath(shape, _ink(g))
          ..drawPath(body.band(51.0, 51.0 + d.line(0.7)), _ink(g))
          ..drawPath(body.band(57.6, 57.6 + d.line(0.7)), _ink(g));
        return;
      }
      _dikken(c, shape, g, d, 0.6);
      c.drawPath(
        body.brush(const [Offset(0, 79.2), Offset(0, 69.6)], 0.5, start: 0.9),
        _ink(g),
      );
      // A band of panels, hatched and plain by turns, between double lines:
      // the border of a Wanli export dish, laid round a tower.
      final ink = _ink(g);
      final w = d.line(0.45);
      for (final y in const [50.4, 51.6, 59.2, 60.4]) {
        c.drawPath(body.band(y, y + w, wobble: 0.06, seed: y.toInt()), ink);
      }
      const pw = 7.2;
      final shift = g.cobalt ? pw / 2 : 0.0;
      for (var j = -4; j <= 4; j++) {
        final x0 = j * pw - pw / 2 + shift;
        if (x0.abs() > 30) continue;
        for (final dx in const [0.0, 0.9]) {
          c.drawPath(
            body.brush(
              [Offset(x0 + dx, 52.2), Offset(x0 + dx, 58.9)],
              w,
              start: 1,
              end: 0.8,
            ),
            ink,
          );
        }
        final cx = x0 + pw / 2 + 0.45;
        if (j.isEven) {
          c.drawPath(
            body.laid([
              Offset(cx - 2.6, 52.6),
              Offset(cx + 2.6, 52.6),
              Offset(cx + 2.6, 58.6),
              Offset(cx - 2.6, 58.6),
            ]),
            _washPaint(g),
          );
          for (var h = 0; h < 4; h++) {
            final hy = 53.2 + h * 1.6;
            c.drawPath(
              body.brush(
                [Offset(cx - 2.3, hy + 1.4), Offset(cx + 2.3, hy - 0.4)],
                w * 0.9,
                start: 1,
                end: 0.5,
              ),
              ink,
            );
          }
        } else {
          for (final (dx, dy) in const [
            (0.0, -1.3),
            (1.3, 0.0),
            (0.0, 1.3),
            (-1.3, 0.0),
          ]) {
            c.drawPath(body.dab(cx + dx, 55.6 + dy, 0.7), ink);
          }
        }
      }
      _specks(c, body, g, g.cobalt ? 104 : 4, 62, 80);
    };
  head.ridges = [41.6];
  head.relief = _mottle(head, 32, 26, 44);
  head.decor = (c, g, d) {
    if (d.level == 0) {
      if (g.cobalt) c.drawPath(head.band(37.6, 37.6 + d.line(1.1)), _ink(g));
      return;
    }
    _paintedBand(c, head, g, d, 36.4, 39.6, seed: 2);
  };
  return _Model([foot, body, head], footR: 22.5 * _fk(k));
}

_Model _queen(double k) {
  final foot = _footTurn(21.0 * _fk(k), 13.0 * k);
  final body = _Turn([
    13.0 * k, 81.6, 15.0 * k, 78.8, 15.2 * k, 75.8, 13.4 * k, 70.6, //
    10.2 * k, 64.6, 7.8 * k, 58.6, 6.9 * k, 53.6, 7.0 * k, 50.6,
  ], gloss: const _Gloss(-0.66, 0.05, 54.0, 70.0));
  final collar = _Turn([
    7.2 * k, 51.0, 11.4 * k, 50.4, 12.6 * k, 49.2, 12.2 * k, 48.0, //
    8.4 * k, 47.2, 6.4 * k, 46.8,
  ]);
  final r = 18.0 * k;
  const rimY = 31.4;
  // On a feed card the queen must not read as a second toothed block
  // beside the rook: the cup narrows to a thinner stem, and its points
  // stand taller with fuller beads, a spiked goblet.
  final broad = k > 1;
  final cup = _Turn([
    (broad ? 5.6 : 6.4) * k, 47.2, (broad ? 7.4 : 8.4) * k, 45.2, //
    11.4 * k, 41.6, 14.8 * k, 37.0, 17.2 * k, 33.4, r, rimY,
  ], gloss: const _Gloss(-0.72, 0.045, 34.4, 40.9));
  final peak = broad ? 13.6 : 11.0;
  final bead = broad ? 2.8 : 1.7 * k;
  final back = _Coronet(front: false, r: r, rimY: rimY, peak: peak, bead: bead);
  // The crown is closed: a low dome over the cup, the finial seated on it.
  final dome = _Turn([
    r - 1.3, rimY + 0.2, (r - 1.3) * 0.9, rimY - 2.4, //
    (r - 1.3) * 0.66, rimY - 4.6, (r - 1.3) * 0.36, rimY - 5.9, 0, rimY - 6.3,
  ]);
  final finial = _Turn.ball(
    rimY - 6.3 - 4.4 * k,
    5.1 * k,
    gloss: const _Gloss(-0.52, 0.18, 17.0, 19.8, window: true, bars: false),
  );
  final front = _Coronet(front: true, r: r, rimY: rimY, peak: peak, bead: bead);
  collar
    ..decor = _collarLine(collar, 49.2)
    ..ridges = [48.1];
  cup.relief = _mottle(cup, 41, 31, 45);
  cup.decor = (c, g, d) {
    if (d.level == 0) {
      if (g.cobalt) c.drawPath(cup.band(34.8, 34.8 + d.line(1.1)), _ink(g));
      return;
    }
    _paintedBand(c, cup, g, d, 34.4, 37.0, seed: 3);
  };
  body
    ..relief = _mottle(body, 42, 52, 80)
    ..decor = (c, g, d) {
      if (d.level < 2) return;
      // A tulip, the flower Delft sold to all Europe, with two blade leaves.
      final m = g.cobalt ? -1.0 : 1.0;
      Offset p(double x, double y) => Offset(m * x, y);
      c.drawPath(
        body.brush(
          [p(-1.4, 80.0), p(-0.6, 75.6), p(0.4, 71.6), p(0.9, 68.8)],
          0.8,
          head: 0.25,
          start: 0.9,
          end: 0.5,
        ),
        _ink(g),
      );
      for (final (b, tip, bow) in [
        (p(-1.2, 79.0), p(-8.6, 70.6), -1.2 * m),
        (p(-0.8, 77.4), p(6.8, 72.8), 1.0 * m),
      ]) {
        _dikken(c, body.laid(_leafShape(b, tip, 3.0, bow: bow)), g, d);
      }
      // The flower: two outer petals and the one between them.
      for (final (b, tip, w, bow) in [
        (p(0.6, 69.6), p(-3.8, 63.0), 3.6, -0.6 * m),
        (p(1.2, 69.6), p(5.8, 63.2), 3.6, 0.6 * m),
        (p(0.9, 69.8), p(1.0, 61.6), 4.2, 0.0),
      ]) {
        _dikken(c, body.laid(_leafShape(b, tip, w, bow: bow)), g, d, 0.5);
      }
      if (d.figures) {
        for (final (x, y) in const [(-6.8, 64.6), (8.6, 67.6), (-4.4, 60.2)]) {
          c.drawPath(body.dab(m * x, y, 0.6), _ink(g));
        }
      }
      _specks(c, body, g, g.cobalt ? 105 : 5, 54, 80);
    };
  return _Model([
    foot,
    body,
    collar,
    cup,
    back,
    dome,
    finial,
    front,
  ], footR: 21.0 * _fk(k));
}

/// A cross patée, its arms flaring to wide ends; the lower arm the longest.
Path _crossPatee(double k) {
  const cx = 50.0, cy = 13.8;
  final hc = 1.9 * k; // half-width where the arms meet
  final he = 3.5 * k; // half-width at an arm's end
  final arm = 7.6 * k;
  const top = 8.0;
  const foot = 26.2;
  final hb = 2.9 * k;
  Offset q(double x, double y) => Offset(cx + x, cy + y);
  final p = Path()..moveTo(q(-he, top - cy).dx, top);
  void to(Offset ctrl, Offset end) =>
      p.quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
  // Each end swells a little, as a pressed clay edge does.
  to(q(0, top - cy - 0.7), q(he, top - cy));
  to(q(hc * 0.9, -hc * 1.6), q(hc, -hc));
  to(q(hc * 1.6, -hc * 0.9), q(arm, -he));
  to(q(arm + 0.7, 0), q(arm, he));
  to(q(hc * 1.6, hc * 0.9), q(hc, hc));
  to(q(hc * 0.9, hc * 2.4), q(hb, foot - cy));
  p.lineTo(cx - hb, foot);
  to(q(-hc * 0.9, hc * 2.4), q(-hc, hc));
  to(q(-hc * 1.6, hc * 0.9), q(-arm, he));
  to(q(-arm - 0.7, 0), q(-arm, -he));
  to(q(-hc * 1.6, -hc * 0.9), q(-hc, -hc));
  to(q(-hc * 0.9, -hc * 1.6), q(-he, top - cy));
  p.close();
  return p;
}

_Model _king(double k) {
  final foot = _footTurn(22.0 * _fk(k), 13.6 * k);
  final body = _Turn([
    13.6 * k, 81.6, 15.6 * k, 78.8, 15.8 * k, 75.8, 14.0 * k, 70.4, //
    10.8 * k, 64.0, 8.4 * k, 57.6, 7.5 * k, 51.4, 7.6 * k, 47.8,
  ], gloss: const _Gloss(-0.66, 0.05, 52.0, 70.0));
  final collar = _Turn([
    7.8 * k, 48.2, 12.2 * k, 47.6, 13.6 * k, 46.4, 13.2 * k, 45.2, //
    9.0 * k, 44.4, 7.0 * k, 44.0,
  ]);
  final dome = _Turn([
    7.0 * k, 44.4, 10.8 * k, 42.6, 14.0 * k, 39.0, 15.0 * k, 35.0, //
    14.2 * k, 31.2, 11.6 * k, 28.4, 8.0 * k, 26.6, 4.2 * k, 25.8, 0, 25.5,
  ], gloss: const _Gloss(-0.52, 0.16, 28.4, 33.8, window: true, bars: false));
  final cross = _Relief(
    _crossPatee(k),
    depth: 1.6,
    // Its top faces show only at sizes where they can; on a feed card the
    // outline needs that room under the box's top margin.
    topFace: k > 1 ? 0 : 1.2,
    glints: [
      _stroke(
        [Offset(50 - 1.4 * k, 9.8), Offset(50 - 1.5 * k, 12.0)],
        0.9,
        head: 0.5,
        start: 0.3,
      ),
    ],
  );
  collar
    ..decor = _collarLine(collar, 46.4)
    ..ridges = [45.3];
  dome.relief = _mottle(dome, 51, 25, 43);
  dome.decor = (c, g, d) {
    if (d.level == 0) return;
    // The crown's arches, drawn up the dome, with dots between.
    final w = d.level == 1 ? 1.3 : 0.95;
    for (final sx in const [-15.0, -7.5, 0.0, 7.5, 15.0]) {
      c.drawPath(
        dome.brush(
          [Offset(sx, 41.6), Offset(sx * 0.74, 34.2), Offset(sx * 0.3, 27.6)],
          w,
          head: 0.25,
          start: 0.8,
          end: 0.3,
        ),
        _ink(g),
      );
    }
    for (final sx in const [-11.2, -3.75, 3.75, 11.2]) {
      c.drawPath(dome.dab(sx * 0.8, 34.0, d.level == 1 ? 1.0 : 0.8), _ink(g));
    }
    c.drawPath(dome.band(40.8, 40.8 + d.line(0.6), wobble: 0.06), _ink(g));
  };
  body
    ..relief = _mottle(body, 52, 50, 80)
    ..decor = (c, g, d) {
      if (d.level < 2) return;
      // A carnation in the Delft manner, the "anjer" the painters took
      // from Iznik ware: a fringed fan of petals rising from a swollen
      // calyx with two sepals, on a stem with one leaf each side.
      final m = g.cobalt ? -1.0 : 1.0;
      Offset p(double x, double y) => Offset(m * x, y);
      c.drawPath(
        body.brush(
          [p(0.5, 80.6), p(-0.4, 76.6), p(0.1, 72.2)],
          0.9,
          head: 0.2,
          start: 0.9,
          end: 0.5,
        ),
        _ink(g),
      );
      for (final (b, tip, bow) in [
        (p(-0.3, 78.2), p(-7.0, 75.0), -0.9 * m),
        (p(0.0, 75.6), p(6.4, 72.8), 0.9 * m),
      ]) {
        _dikken(c, body.laid(_leafShape(b, tip, 2.7, bow: bow)), g, d);
      }
      // The bloom: nine fringe teeth round a fan, three petals wide.
      const apex = Offset(0, 68.0);
      Offset fan(int i, double r) {
        final a = (-12 - 156 * i / 16) * math.pi / 180;
        return Offset(
          m * (apex.dx + 7.0 * r * math.cos(a)),
          apex.dy + 7.0 * r * math.sin(a),
        );
      }

      _dikken(
        c,
        body.laid([
          p(1.0, 67.4),
          // Each petal's fringe is cut shallow; the partings between the
          // three petals run deeper.
          for (var i = 0; i <= 16; i++)
            fan(i, i.isEven ? 1 : (i == 5 || i == 11 ? 0.62 : 0.84)),
          p(-1.0, 67.4),
        ]),
        g,
        d,
        0.5,
      );
      if (d.px < 0.85) {
        // The petals' parting lines, where there are pixels for them.
        for (final i in const [5, 11]) {
          c.drawPath(
            body.brush([fan(i, 0.3), fan(i, 0.62)], d.line(0.42), head: 0.3),
            _ink(g),
          );
        }
      }
      // The calyx, a slim tube flaring into two pointed sepals.
      final half = _spline([
        const Offset(0, 72.8),
        const Offset(0.8, 72.2),
        const Offset(1.3, 70.9),
        const Offset(1.4, 69.4),
        const Offset(1.25, 68.3),
        const Offset(2.5, 67.0),
        const Offset(0.9, 67.5),
        const Offset(0, 67.7),
      ], 4);
      _dikken(
        c,
        body.laid([
          for (final q in half) p(q.dx, q.dy),
          for (final q in half.reversed) p(-q.dx, q.dy),
        ]),
        g,
        d,
        0.5,
      );
      if (d.figures) {
        for (final (x, y) in const [
          (-7.6, 62.0),
          (7.8, 61.6),
          (8.0, 69.8),
          (-6.6, 69.6),
        ]) {
          c.drawPath(body.dab(m * x, y, 0.62), _ink(g));
        }
      }
      _specks(c, body, g, g.cobalt ? 106 : 6, 52, 80);
    };
  return _Model([foot, body, collar, dome, cross], footR: 22.0 * _fk(k));
}

/// The horse's head and neck, facing left: the one press-moulded piece.
Path _horse() =>
    Path()
      ..moveTo(33.5, 79.2)
      ..cubicTo(31.6, 73.5, 33.0, 67.5, 37.6, 62.6)
      ..cubicTo(39.6, 60.4, 39.8, 58.4, 37.4, 57.6)
      ..cubicTo(34.0, 56.8, 29.6, 57.2, 25.8, 56.2)
      // A blunt muzzle: the chin, the soft upper lip, the round of the nose.
      ..cubicTo(22.8, 55.4, 20.6, 54.4, 19.6, 52.6)
      ..cubicTo(18.6, 51.4, 16.8, 50.6, 16.2, 48.2)
      ..cubicTo(15.6, 45.4, 16.6, 42.4, 19.0, 40.4)
      ..cubicTo(19.6, 39.8, 20.4, 39.2, 21.0, 38.4)
      ..cubicTo(25.6, 33.0, 31.6, 26.4, 36.2, 21.8)
      ..cubicTo(38.4, 19.6, 39.8, 18.0, 40.6, 16.2)
      // The near ear, then the far one behind it.
      ..cubicTo(41.2, 13.2, 42.6, 10.0, 44.6, 7.8)
      ..cubicTo(46.0, 9.6, 47.0, 11.8, 47.4, 14.0)
      ..cubicTo(48.2, 12.0, 49.6, 10.2, 50.8, 9.4)
      ..cubicTo(51.8, 11.6, 52.4, 14.6, 52.2, 18.0)
      // Down the crest of the neck.
      ..cubicTo(59.0, 21.0, 65.4, 27.4, 68.8, 35.8)
      ..cubicTo(71.8, 43.4, 72.8, 52.6, 72.0, 61.0)
      ..cubicTo(71.4, 68.4, 69.6, 74.0, 68.0, 79.2)
      ..quadraticBezierTo(50.8, 80.8, 33.5, 79.2)
      ..close();

_Model _knight(double k) {
  // The moulding sits a little lower than it is drawn, and a little
  // broader on feed cards.
  final sx = 1 + (k - 1) * 0.35;
  const sy = 0.9;
  const ty = 79.6;
  Offset h(double x, double y) =>
      Offset(51.2 + (x - 50) * sx, ty + (y - ty) * sy);
  List<Offset> hs(List<Offset> pts) => [for (final p in pts) h(p.dx, p.dy)];
  final m = Float64List.fromList([
    sx, 0, 0, 0, //
    0, sy, 0, 0,
    0, 0, 1, 0,
    51.2 - 50 * sx, ty - ty * sy, 0, 1,
  ]);
  Path hp(Path p) => p.transform(m);

  final foot = _footTurn(22.5 * _fk(k), 20.4 * _fk(k), yJoin: 80.4);
  final plinth = _Turn([
    20.4 * _fk(k), 80.8, 20.4 * _fk(k), 79.4, 19.6 * _fk(k), 78.4, //
    17.0 * _fk(k), 77.8, 10.0, 77.6,
  ]);

  // The crest of the neck, poll to withers, for the mane.
  final crest = hs(
    _spline(const [
      Offset(52.6, 19.2),
      Offset(59.2, 22.6),
      Offset(65.0, 28.6),
      Offset(68.8, 36.6),
      Offset(71.2, 46.0),
      Offset(71.6, 56.4),
      Offset(70.8, 65.0),
    ], 8),
  );
  Offset along(double t) {
    final f = (t.clamp(0.0, 1.0)) * (crest.length - 1);
    final i = math.min(f.floor(), crest.length - 2);
    return Offset.lerp(crest[i], crest[i + 1], f - i)!;
  }

  Offset inward(double t) {
    final a = along(t - 0.02);
    final b = along(t + 0.02);
    final d = b - a;
    return Offset(-d.dy, d.dx) / d.distance;
  }

  // The jowl stands out of the mould: lit above, shaded below.
  final jowl = hp(_oval(const Offset(41.4, 46.4), 8.4, 9.2));
  final jowlLit = _minus(jowl, jowl.shift(const Offset(1.9, 2.3)));
  final jowlShade = _minus(jowl, jowl.shift(const Offset(-1.9, -2.3)));
  // Where the jaw meets the neck, a groove.
  final groove = _polygon(
    hs(
      _stroke(
        const [
          Offset(37.6, 58.2),
          Offset(45.6, 54.8),
          Offset(49.6, 46.4),
          Offset(48.8, 37.0),
          Offset(45.0, 30.4),
        ],
        2.4,
        head: 0.45,
        start: 0.5,
      ),
    ),
  );
  final socket = hp(_oval(const Offset(36.2, 27.4), 4.6, 3.6));
  final brow = _polygon(
    hs(
      _stroke(
        const [Offset(31.4, 26.0), Offset(35.4, 23.8), Offset(40.4, 23.6)],
        2.0,
        head: 0.5,
        start: 0.5,
      ),
    ),
  );
  final nostril = hp(_oval(const Offset(19.6, 45.4), 2.3, 1.9));
  final head = _Relief(
    hp(_horse()),
    depth: 3.4,
    glints: [
      hs(
        _stroke(
          const [Offset(35.4, 23.0), Offset(28.0, 30.6), Offset(22.8, 36.6)],
          1.3,
          head: 0.45,
          start: 0.25,
        ),
      ),
      hs(
        _stroke(
          const [Offset(35.8, 41.4), Offset(38.8, 38.6)],
          1.0,
          head: 0.5,
          start: 0.3,
        ),
      ),
    ],
  );
  head.relief = (c, g, d) {
    if (d.level == 0) return;
    final blur = MaskFilter.blur(BlurStyle.normal, d.level == 2 ? 1.4 : 1.0);
    // The white glaze needs deeper modelling than its body light gives it.
    Color deep(double f) =>
        g.cobalt ? _factor(g.shade, f + 0.08) : _factor(g.shade, f);
    c
      ..drawPath(
        jowlLit,
        Paint()
          ..color = _lit(-0.8, 0.6, 0.4, g)
          ..maskFilter = blur,
      )
      ..drawPath(
        jowlShade,
        Paint()
          ..color = deep(0.93)
          ..maskFilter = blur,
      )
      ..drawPath(
        groove,
        Paint()
          ..color = deep(0.9)
          ..maskFilter = blur,
      )
      ..drawPath(
        socket,
        Paint()
          ..color = deep(0.96)
          ..maskFilter = blur,
      )
      ..drawPath(
        brow,
        Paint()
          ..color = _lit(-0.6, 0.8, 0.4, g)
          ..maskFilter = blur,
      )
      ..drawPath(
        nostril,
        Paint()
          ..color = deep(0.86)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6),
      );
  };
  head.decor = (c, g, d) {
    final ink = _ink(g);
    // The mane: at the smallest sizes one band along the crest, so the
    // knight's back still reads against any tile.
    if (d.level == 0) {
      c.drawPath(
        _polygon(
          _stroke(
            [for (var i = 0; i <= 6; i++) along(i / 6) + inward(i / 6) * 2.6],
            5.6,
            head: 0.2,
            start: 0.8,
            end: 0.5,
          ),
        ),
        ink,
      );
      c.drawPath(_oval(h(36.0, 28.4), 2.7, 2.5), ink);
      return;
    }
    if (d.level == 2) {
      c.drawPath(
        _polygon(
          _stroke(
            [for (var i = 0; i <= 6; i++) along(i / 6) + inward(i / 6) * 3.0],
            6.2,
            head: 0.15,
            start: 0.7,
            end: 0.3,
          ),
        ),
        _washPaint(g),
      );
    }
    final locks = d.level == 2 ? 8 : 5;
    for (var k = 0; k < locks; k++) {
      final t = (k + 0.3) / locks;
      final base = along(t) + inward(t) * (d.level == 2 ? 6.0 : 5.0);
      final tip = along(t + 0.62 / locks) + inward(t) * 0.1;
      final mid =
          Offset.lerp(base, tip, 0.5)! +
          inward(t) * -0.9 +
          const Offset(0, 0.8);
      c.drawPath(
        _polygon(
          _stroke(
            [base, mid, tip],
            d.level == 2 ? 2.2 : 2.8,
            head: 0.3,
            start: 0.7,
          ),
        ),
        ink,
      );
    }

    // The bridle, painted on as on a Delft horse: noseband and cheekpiece.
    final strap = d.level == 2 ? 2.8 : 1.6;
    final nose = _polygon(
      hs(
        _stroke(
          const [Offset(22.0, 37.2), Offset(25.0, 46.0), Offset(28.6, 56.4)],
          strap,
          head: 0.5,
          start: 0.85,
          end: 0.8,
        ),
      ),
    );
    final cheek = _polygon(
      hs(
        _stroke(
          const [
            Offset(25.2, 45.2),
            Offset(31.8, 40.0),
            Offset(39.4, 33.6),
            Offset(45.6, 22.0),
          ],
          strap,
          head: 0.5,
          start: 0.85,
          end: 0.8,
        ),
      ),
    );
    if (d.level == 1) {
      c
        ..drawPath(nose, ink)
        ..drawPath(cheek, ink);
    } else {
      _dikken(c, nose, g, d, 0.45);
      _dikken(c, cheek, g, d, 0.45);
      for (final (x, y) in const [(25.0, 45.4), (31.8, 40.0), (39.4, 33.6)]) {
        c.drawPath(_oval(h(x, y), 0.95, 0.95), ink);
      }
      // A forelock between the ears.
      for (final (a, b) in const [
        (Offset(44.6, 15.4), Offset(40.4, 21.6)),
        (Offset(46.8, 16.4), Offset(43.2, 22.4)),
      ]) {
        c.drawPath(
          _polygon(hs(_stroke([a, b], 1.2, head: 0.3, start: 0.8))),
          ink,
        );
      }
    }

    // The eye: an open almond with its pupil, painted.
    final a = const Offset(32.6, 29.4);
    final b = const Offset(39.6, 26.8);
    final dir = (b - a) / (b - a).distance;
    final up = Offset(dir.dy, -dir.dx);
    final upper = <Offset>[];
    final lower = <Offset>[];
    for (var i = 0; i <= 10; i++) {
      final t = i / 10;
      final s = math.sin(math.pi * t);
      final p = Offset.lerp(a, b, t)!;
      upper.add(h(p.dx + up.dx * 2.1 * s, p.dy + up.dy * 2.1 * s));
      lower.add(h(p.dx - up.dx * 1.5 * s, p.dy - up.dy * 1.5 * s));
    }
    final almond = _polygon([...upper, ...lower.reversed]);
    final pupil = Offset.lerp(h(a.dx, a.dy), h(b.dx, b.dy), 0.44)!;
    if (g.cobalt) {
      // Slip almond, the glaze left showing as the pupil.
      c
        ..drawPath(almond, ink)
        ..drawCircle(pupil, 1.35, Paint()..color = g.body);
    } else {
      c
        ..drawPath(almond, _line(g, d.line(0.6)))
        ..drawPath(
          _polygon([
            ...upper,
            for (final p in upper.reversed) p + const Offset(0, 0.55),
          ]),
          ink,
        )
        ..drawCircle(pupil, 1.35, ink);
    }
    if (d.level == 2) {
      c.drawCircle(
        pupil + const Offset(-0.45, -0.5),
        0.4,
        Paint()..color = g.cobalt ? g.paint : const Color(0xFFFFFFFF),
      );
      // The nostril, a dab in its hollow.
      c.drawPath(_oval(h(19.8, 45.2), 1.15, 0.85), ink);
    }
  };
  return _Model([foot, plinth, head], footR: 22.5 * _fk(k));
}

// ---------------------------------------------------------------- painter

void _paintDelftPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final d = _Lod(pixelSize);
  final m = (d.level == 0 ? _broad : _models)[kindIndex];
  final g = black ? _cobalt : _tin;

  // Where the foot meets the board: tight, falling away from the window.
  final r = m.footR;
  c.drawOval(
    Rect.fromCenter(
      center: const Offset(52.2, 88.0),
      width: 2 * r + 2.2,
      height: 2 * _tilt * r + 2.4,
    ),
    Paint()
      ..color = const Color(0x7A24160D)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        d.level == 0 ? 0.8 : 1.1,
      ),
  );

  // The white pieces are drawn round in cobalt before they are filled,
  // the first thing a Delft painter does: it holds them off any tile.
  if (!black) {
    final w = switch (d.level) {
      0 => math.max(1.3, d.px * 0.62),
      1 => math.max(0.95, d.px * 0.8),
      _ => math.max(0.75, d.px * 0.9),
    };
    m.trek(c, w, g.paint);
  }

  for (var i = 0; i < m.parts.length; i++) {
    final p = m.parts[i];
    if (i > 0 && p.casts && d.level > 0) {
      // Shade thrown onto the part this one sits on.
      c.save();
      c.clipPath(m.parts[i - 1].outline);
      c.drawPath(
        p.outline.shift(const Offset(0.7, 1.4)),
        Paint()
          ..color = g.occlude
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.9),
      );
      c.restore();
    }
    final o = p.outline;
    c.drawPath(o, Paint()..color = g.body);
    c.save();
    c.clipPath(o);
    if (p is _Turn && d.level > 0) {
      for (final y in p.ridges) {
        final h = d.line(0.5) / 2;
        c.drawPath(p.band(y - h, y + h), Paint()..color = g.thin);
      }
    }
    p.decor?.call(c, g, d);
    c.saveLayer(
      o.getBounds().inflate(4),
      Paint()..blendMode = BlendMode.multiply,
    );
    p.shade(c, g, d);
    c.restore();
    p.finish(c, g, d);
    c.restore();
  }

  // Cobalt reflects the room at a grazing angle: a thin, paler, greener
  // blue along the edges that face the window.
  if (black) {
    final e = math.max(0.6, d.px * 0.8);
    m.edge(c, Offset(e * 0.75, e), g.fresnel);
  }
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: 64 glazed tiles set in
/// lime, a1 dark. Baked once per size.
void _paintDelftBoard(Canvas c, double side) {
  final sq = side / 8;
  final rng = math.Random(1653);
  c.drawRect(Rect.fromLTWH(0, 0, side, side), Paint()..color = _lime);
  // Joints close up on feed-card boards rather than shimmer.
  final joint = sq < 26 ? 0.0 : (sq * 0.024).clamp(1.0, 4.2);
  // The tiles stop short of the edge in a band of lime, so no tile and no
  // painted corner is ever cut by the board's rim.
  final frame = joint * 1.1;
  final fine = _smooth(30, 70, sq);
  final craze = _smooth(64, 140, sq);
  final motif = _smooth(64, 108, sq);
  final crackle = craze > 0 ? _Crackle.image : null;
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + rank).isOdd;
      final cell = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
      final half = joint / 2;
      var r = Rect.fromLTRB(
        cell.left + (file == 0 ? frame : half),
        cell.top + (rank == 7 ? frame : half),
        cell.right - (file == 7 ? frame : half),
        cell.bottom - (rank == 0 ? frame : half),
      );
      // Hand-set: each tile sits a little off true.
      final jx = (rng.nextDouble() - .5) * joint * 0.36;
      final jy = (rng.nextDouble() - .5) * joint * 0.36;
      final turn = (rng.nextDouble() - .5) * (joint > 0 ? 0.006 : 0);
      r = r.shift(Offset(jx, jy));
      final outer = <bool>[
        file == 0 && rank == 7,
        file == 7 && rank == 7,
        file == 7 && rank == 0,
        file == 0 && rank == 0,
      ];
      _paintTile(
        c,
        side,
        cell,
        r,
        turn,
        light,
        rng,
        joint,
        fine,
        craze,
        motif,
        crackle,
        outer,
        (left: file > 0, top: rank < 7, right: file < 7, bottom: rank > 0),
      );
    }
  }
}

void _paintTile(
  Canvas c,
  double side,
  Rect cell,
  Rect r,
  double turn,
  bool light,
  math.Random rng,
  double joint,
  double fine,
  double craze,
  double motif,
  Image? crackle,
  List<bool> outer,
  ({bool left, bool top, bool right, bool bottom}) inner,
) {
  final sq = cell.width;
  final base = light ? _antimony : _manganese;
  // Each firing comes out a hair different, never enough to read as lit.
  final tone = _scale(base, 1 + (rng.nextDouble() - .5) * 0.03);
  final poolX = rng.nextDouble();
  final poolY = rng.nextDouble();
  final cx = rng.nextDouble();
  final cy = rng.nextDouble();
  final lean = rng.nextDouble() - .5;
  final strokes = math.Random(rng.nextInt(1 << 30));
  final rad = Radius.circular(joint > 0 ? sq * 0.045 : 0);
  final big = Radius.circular(joint > 0 ? sq * 0.11 : 0);
  final rr = RRect.fromRectAndCorners(
    r,
    topLeft: outer[0] ? big : rad,
    topRight: outer[1] ? big : rad,
    bottomRight: outer[2] ? big : rad,
    bottomLeft: outer[3] ? big : rad,
  );

  c.save();
  c.translate(r.center.dx, r.center.dy);
  c.rotate(turn);
  c.translate(-r.center.dx, -r.center.dy);

  if (joint > 0) {
    // The joint is recessed: the tile shades the lime beside its lower and
    // right edges.
    c.drawRRect(
      rr.shift(Offset(joint * 0.45, joint * 0.55)),
      Paint()
        ..color = const Color(0x8C2A1C12)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, joint * 0.3),
    );
  }
  c.drawRRect(rr, Paint()..color = tone);
  c.clipRRect(rr);

  if (fine > 0) {
    // Glaze lies a little thicker in one hollow of a hand-pressed tile.
    final deep = light ? const Color(0xFF8E5E26) : const Color(0xFF5A3C2C);
    final pc = Offset(
      r.left + r.width * (0.25 + 0.5 * poolX),
      r.top + r.height * (0.25 + 0.5 * poolY),
    );
    c.drawRect(
      r,
      Paint()
        ..shader = Gradient.radial(pc, sq * 0.55, [
          deep.withValues(alpha: fine * 0.14),
          deep.withValues(alpha: 0),
        ]),
    );
  }

  if (motif > 0) {
    // Corner ornament in one tin-white slip on both glazes, the white the
    // cobalt pieces are painted in, quartered so the four tiles at an inner
    // joint make one star. Corners on the board's edge stay plain.
    for (final (o, sx, sy, ok) in [
      (cell.topLeft, 1.0, 1.0, inner.left && inner.top),
      (cell.topRight, -1.0, 1.0, inner.right && inner.top),
      (cell.bottomLeft, 1.0, -1.0, inner.left && inner.bottom),
      (cell.bottomRight, -1.0, -1.0, inner.right && inner.bottom),
    ]) {
      if (ok) _cornerMotif(c, o, sx, sy, sq, light, motif, strokes);
    }
  }

  if (crackle != null) {
    // Crazing: the glaze shrank more than the body as it cooled. Stained
    // hairlines in the ochre; on the dark glaze the cracks catch light.
    final shift = Float64List.fromList([
      1, 0, 0, 0, //
      0, 1, 0, 0,
      0, 0, 1, 0,
      cx * _Crackle.size, cy * _Crackle.size, 0, 1,
    ]);
    final ink =
        light
            ? Color.fromRGBO(70, 40, 12, 0.12 * craze)
            : Color.fromRGBO(236, 214, 186, 0.13 * craze);
    c.drawRect(
      r,
      Paint()
        ..shader = ImageShader(
          crackle,
          TileMode.repeated,
          TileMode.repeated,
          shift,
        )
        ..colorFilter = ColorFilter.mode(ink, BlendMode.srcIn),
    );
  }

  if (fine > 0) {
    // The window, reflected in the glaze: one broad soft band across the
    // floor, running off the tile diagonals so it grades through tiles of
    // both glazes instead of lifting a whole diagonal. Each tile lies at
    // its own small angle, so the band shifts a hair at every joint.
    const axis = Offset(0.94, 0.342);
    final s0 = side * 0.6 + lean * sq * 0.15;
    final w = side * 0.3;
    final k = fine * 0.04;
    c.drawRect(
      r,
      Paint()
        ..shader = Gradient.linear(
          axis * (s0 - w),
          axis * (s0 + w),
          [
            const Color(0x00FFFFFF),
            Color.fromRGBO(255, 250, 240, k * 0.4),
            Color.fromRGBO(255, 250, 240, k),
            Color.fromRGBO(255, 250, 240, k * 0.4),
            const Color(0x00FFFFFF),
          ],
          const [0, 0.3, 0.5, 0.7, 1],
        ),
    );

    // The glaze rounds over the tile's edge: lit along the top and left,
    // turned away along the bottom and right.
    final e = math.max(1.4, sq * 0.05);
    void lip(Rect band, Offset from, Offset to, Color col) => c.drawRect(
      band,
      Paint()
        ..shader = Gradient.linear(from, to, [col, col.withValues(alpha: 0)]),
    );
    lip(
      Rect.fromLTWH(r.left, r.top, r.width, e),
      r.topLeft,
      r.topLeft + Offset(0, e),
      Color.fromRGBO(255, 246, 228, fine * 0.32),
    );
    lip(
      Rect.fromLTWH(r.left, r.top, e, r.height),
      r.topLeft,
      r.topLeft + Offset(e, 0),
      Color.fromRGBO(255, 246, 228, fine * 0.2),
    );
    lip(
      Rect.fromLTWH(r.left, r.bottom - e, r.width, e),
      r.bottomLeft,
      r.bottomLeft - Offset(0, e),
      Color.fromRGBO(28, 14, 6, fine * 0.34),
    );
    lip(
      Rect.fromLTWH(r.right - e, r.top, e, r.height),
      r.topRight,
      r.topRight - Offset(e, 0),
      Color.fromRGBO(28, 14, 6, fine * 0.24),
    );
  }
  c.restore();
}

/// A quarter of the corner ornament at a tile's corner [o], opening into
/// the tile along ([sx], [sy]): a lily, the Delft tile painter's corner
/// ("lelie"), pointing out along the diagonal. Four tiles make a cross of
/// four lilies, the lime cross of the joint at its heart.
///
/// The slip is laid on nearly opaque and kept to thin strokes, so it reads
/// as paint rather than a veil; where strokes cross it builds up thicker.
/// [strength] fades the whole corner out on small boards; the strokes keep
/// their shape as they fade, and the smallest tiles keep only the middle
/// petal.
void _cornerMotif(
  Canvas c,
  Offset o,
  double sx,
  double sy,
  double sq,
  bool light,
  double strength,
  math.Random rng,
) {
  const slip = Color(0xFFF2EADA);
  // The ochre is the lighter glaze, so it takes the slip a little heavier.
  final ink =
      Paint()..color = slip.withValues(alpha: strength * (light ? 0.8 : 0.66));
  final a = math.pi / 4 + (rng.nextDouble() - .5) * 0.05;
  final along = Offset(sx * math.cos(a), sy * math.sin(a));
  final across = Offset(-along.dy, along.dx);
  // (u out along the diagonal, v across it), in squares.
  Offset q(double u, double v) => o + (along * u + across * v) * (sq * 1.14);
  final w = math.max(1.1, sq * 0.02);
  final reach = 0.165 * (0.97 + 0.06 * rng.nextDouble());
  // The middle petal, pressed at its base and drawn out to a point.
  c.drawPath(_polygon(_leafShape(q(0.052, 0), q(reach, 0), sq * 0.05)), ink);
  // Below about 110 px the curls would clot into a blot, so a small tile
  // keeps the middle petal alone: four of them still make a clean cross.
  if (sq < 110) return;
  // The two side petals swing out and curl back toward the corner.
  for (final m in const [-1.0, 1.0]) {
    c.drawPath(
      _polygon(
        _stroke(
          [
            q(0.072, m * 0.01),
            q(0.096, m * 0.03),
            q(0.104, m * 0.046),
            q(0.092, m * 0.056),
            q(0.08, m * 0.052),
          ],
          w,
          head: 0.35,
          start: 0.7,
          end: 0.3,
        ),
      ),
      ink,
    );
  }
  // The band that ties the three.
  c.drawPath(
    _polygon(_stroke([q(0.066, -0.022), q(0.066, 0.022)], w * 0.9, head: 0.4)),
    ink,
  );
}

/// Crazed glaze: a fine net of slightly curved hairlines, the cells of a
/// few pixels each, repeated across the tiles at a fixed physical size.
/// White on transparent; the tile tints it.
abstract final class _Crackle {
  static const double size = 192;
  static const int _n = 22;
  static Image? _image;
  static Image get image => _image ??= _build();

  static Image _build() {
    final rng = math.Random(29);
    const step = size / _n;
    // Junctions on a jittered lattice that wraps, so the net repeats
    // without a seam.
    final pts = List.generate(
      _n * _n,
      (i) => Offset(
        (i % _n + 0.5 + (rng.nextDouble() - .5) * 0.8) * step,
        (i ~/ _n + 0.5 + (rng.nextDouble() - .5) * 0.8) * step,
      ),
    );
    Offset at(int i, int j) {
      final p = pts[(j % _n) * _n + (i % _n)];
      return p + Offset((i ~/ _n) * size, (j ~/ _n) * size);
    }

    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final ink =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.45
          ..color = const Color(0xFFFFFFFF);
    void crack(Offset a, Offset b, double bend) {
      final m =
          Offset.lerp(a, b, 0.5)! + Offset(-(b - a).dy, (b - a).dx) * bend;
      final path =
          Path()
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(m.dx, m.dy, b.dx, b.dy);
      for (final dx in const [0.0, -size]) {
        for (final dy in const [0.0, -size]) {
          c.drawPath(path.shift(Offset(dx, dy)), ink);
        }
      }
    }

    for (var j = 0; j < _n; j++) {
      for (var i = 0; i < _n; i++) {
        final p = at(i, j);
        // Most junctions crack to the right and down; a few links fail, so
        // cells merge into larger, uneven polygons.
        if (rng.nextDouble() < 0.8) {
          crack(p, at(i + 1, j), (rng.nextDouble() - .5) * 0.5);
        }
        if (rng.nextDouble() < 0.8) {
          crack(p, at(i, j + 1), (rng.nextDouble() - .5) * 0.5);
        }
        if (rng.nextDouble() < 0.18) {
          crack(p, at(i + 1, j + 1), (rng.nextDouble() - .5) * 0.4);
        }
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.toInt(), size.toInt());
    picture.dispose();
    return image;
  }
}
