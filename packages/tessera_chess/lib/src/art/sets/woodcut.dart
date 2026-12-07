// Woodcut: pieces cut into a cherry block and printed in sumi on
// usuzumi-gami, the grey Edo paper repulped from old written sheets, which
// keeps flecks of their ink. The board is one plank of sugi: its dark
// squares inked so the grain prints (mokume-zuri), its light squares printed
// from a pale tint block with the same plank pressed blind into them
// (karazuri).
//
// Pieces live in the 0..100 box, base near y = 89, lit by one light from the
// upper left and a little in front. A piece is a turned stack seen from a
// little above, so every band is an ellipse, or a form whittled flat with the
// knife (the knight's head, the king's block, the queen's points). The
// carver cuts where the light falls:
//
//  * a black piece is solid sumi, opened on its lit side by V-gouge cuts that
//    follow the form: down the length of a tall turned part, round a band,
//    across a knife-cut plane. They crowd at the lit edge and run out before
//    the middle; the shaded half stays solid but for one cut of light thrown
//    back from the board;
//  * a white piece is the block cleared to bare paper, its shade left
//    standing: a solid wedge of ink down the dark edge, tapered strokes across
//    the form reaching back into the light, ink under every overhang and a
//    wedge of shadow on the ground.
//
// Joints are cut between the parts, and a black piece gets a gouged channel
// so it prints apart from the inked plank. Under 34 px a piece prints as its
// solids alone: the silhouette, the white piece's wedge of shade, the
// bishop's slit and the knight's eye.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

// ---------------------------------------------------------------- palette

/// Sumi: pine soot in hide glue, warm where it runs thin.
const Color _sumi = Color(0xFF1C1815);

/// Usuzumi-gami, the bare sheet: grey with a little green in it. White
/// pieces are this paper, the brightest thing on the board.
const Color _sheet = Color(0xFFD9DACF);

/// The light squares: the sheet under one pass of a pale usuzumi tint block.
const Color _tint = Color(0xFFA9ABA0);

/// The plank's earlywood: thin sumi, gone a little brown.
const Color _early = Color(0xFF7D776C);

/// Latewood, standing proud on the block: about two-thirds sumi.
const Color _late = Color(0xFF4A443C);

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// The tone of [c], 0 (black) to 255 (white).
double _luma(Color c) => 255 * (0.299 * c.r + 0.587 * c.g + 0.114 * c.b);

// One light: from the left, above, and a little in front.
const double _lx = -0.75;
const double _ly = -0.5;
const double _lz = 0.43;

double _lambert(double nx, double ny, double nz) =>
    (nx * _lx + ny * _ly + nz * _lz) / math.sqrt(nx * nx + ny * ny + nz * nz);

// ---------------------------------------------------------------- the set

/// Woodblock pieces: lifted like a block and pressed onto the sheet.
final TesseraPieceSet woodcutPieces = TesseraPieceSet.custom(
  id: 'woodcut',
  painter: paintWoodcutPiece,
  motion: const TesseraMotion(
    flight: TesseraFlight.hop,
    landing: TesseraLanding.press,
    capture: TesseraCapture.sink,
    promotion: TesseraPromotion.press,
    tempo: 1.08,
  ),
  sounds: const TesseraSoundSet.builtIn('woodcut'),
);

/// One plank printed in sumi on usuzumi-gami: inked grain on the dark
/// squares, a pale tint block with blind grain on the light ones. Marks are
/// the pigments a printer keeps beside the sumi: yellow ochre, bengara red.
const TesseraBoardTheme woodcutBoard = TesseraBoardTheme(
  id: 'woodcut',
  light: _tint,
  dark: Color(0xFF6B655C),
  paintSurface: paintWoodcutBoard,
  // Ochre as a thin wash, not a flood: a tonal mark on the grey sheet.
  lastMove: Color(0x5CB08C47),
  selected: Color(0x52B08C47),
  destination: Color(0x701C1815),
  premove: Color(0x591C1815),
  check: Color(0xFF9A3322),
  veil: Color(0x4D1C1815),
  arrows: [
    Color(0xD9A97F2E),
    Color(0xD99C3B27),
    Color(0xD9385868),
    Color(0xD95A6638),
  ],
);

// ---------------------------------------------------------------- shapes

List<Offset> _line(Offset a, Offset b, {int n = 8}) => [
  for (var i = 0; i <= n; i++) Offset.lerp(a, b, i / n)!,
];

List<Offset> _quad(Offset a, Offset c, Offset b, {int n = 10}) => [
  for (var i = 0; i <= n; i++)
    Offset.lerp(Offset.lerp(a, c, i / n)!, Offset.lerp(c, b, i / n)!, i / n)!,
];

/// Points on an ellipse round [c], angles in radians.
List<Offset> _arc(
  Offset c,
  double rx,
  double ry,
  double from,
  double to, {
  int n = 16,
}) => [
  for (var i = 0; i <= n; i++)
    c +
        Offset(
          rx * math.cos(from + (to - from) * i / n),
          ry * math.sin(from + (to - from) * i / n),
        ),
];

List<Offset> _circle(Offset c, double r, {int n = 32}) => [
  for (var i = 0; i < n; i++)
    c +
        Offset(math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)) *
            r,
];

Path _poly(List<Offset> pts) => Path()..addPolygon(pts, true);

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

/// A Catmull-Rom curve through [k].
List<Offset> _catmull(List<Offset> k, {int per = 10}) {
  final out = <Offset>[];
  for (var i = 0; i < k.length - 1; i++) {
    final p0 = k[math.max(0, i - 1)];
    final p1 = k[i];
    final p2 = k[i + 1];
    final p3 = k[math.min(k.length - 1, i + 2)];
    for (var j = 0; j < per; j++) {
      final t = j / per;
      final t2 = t * t;
      final t3 = t2 * t;
      out.add(
        (p1 * 2 +
                (p2 - p0) * t +
                (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
                (p1 * 3 - p0 - p2 * 3 + p3) * t3) *
            0.5,
      );
    }
  }
  out.add(k.last);
  return out;
}

List<Offset> _densify(List<Offset> k, double step) {
  final out = <Offset>[];
  for (var i = 0; i < k.length - 1; i++) {
    final n = math.max(1, ((k[i + 1] - k[i]).distance / step).ceil());
    for (var j = 0; j < n; j++) {
      out.add(Offset.lerp(k[i], k[i + 1], j / n)!);
    }
  }
  out.add(k.last);
  return out;
}

/// The closed polygon [poly] resampled about every [step] units.
List<Offset> _resample(List<Offset> poly, double step) {
  final out = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i];
    final b = poly[(i + 1) % poly.length];
    final n = math.max(1, ((b - a).distance / step).ceil());
    for (var j = 0; j < n; j++) {
      out.add(Offset.lerp(a, b, j / n)!);
    }
  }
  return out;
}

/// The knife never runs quite true: [poly] resampled and every point nudged
/// a fraction of a unit along its normal, seeded so every build cuts it the
/// same way.
Path _knife(List<Offset> poly, double seed) {
  final pts = _resample(poly, 0.8);
  final n = pts.length;
  final out = <Offset>[];
  var s = seed;
  for (var i = 0; i < n; i++) {
    final prev = pts[(i - 1 + n) % n];
    final next = pts[(i + 1) % n];
    var d = next - prev;
    final len = d.distance;
    d = len == 0 ? Offset.zero : d / len;
    s += (pts[i] - prev).distance;
    final off = 0.15 * math.sin(s * 0.5) + 0.07 * math.sin(s * 1.45 + 1.3);
    out.add(pts[i] + Offset(-d.dy, d.dx) * off);
  }
  return _poly(out);
}

// ---------------------------------------------------------------- cuts

/// How the gouge travels: in at a point, open, out at a point; or a flick,
/// widest where it bites and running out to nothing.
enum _Stroke { gouge, flick }

/// One cut of the carving plan.
final class _Cut {
  const _Cut(
    this.line,
    this.width, {
    this.lod = 1,
    this.stroke = _Stroke.gouge,
  });

  /// Centreline, in glyph units.
  final List<Offset> line;

  /// Widest the cut opens.
  final double width;

  /// Lowest level of detail it is cut at.
  final int lod;
  final _Stroke stroke;

  /// The cut as a filled outline, never narrower than [minWidth].
  Path outline(double minWidth) {
    final pts = line;
    final n = pts.length;
    final at = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      at[i] = at[i - 1] + (pts[i] - pts[i - 1]).distance;
    }
    final total = at.last;
    final w = math.max(width, minWidth);
    final ws = <double>[
      for (var i = 0; i < n; i++)
        w *
            switch (stroke) {
              _Stroke.gouge =>
                math.pow(math.min(1.0, at[i] / total / 0.3), 0.7) *
                    math.pow(math.min(1.0, (1 - at[i] / total) / 0.24), 0.55),
              _Stroke.flick =>
                math.pow(math.min(1.0, at[i] / total / 0.1), 0.6) *
                    math.pow(1 - at[i] / total, 0.75),
            },
    ];
    final out = Path();
    _ribbon(out, pts, ws, 0);
    return out;
  }
}

/// Adds a cut along [pts], [ws] wide at each point, to [into]: one closed
/// shape for every stretch wider than [min], each run out to a point.
void _ribbon(Path into, List<Offset> pts, List<double> ws, double min) {
  final n = pts.length;
  var i = 0;
  while (i < n) {
    if (ws[i] <= min) {
      i++;
      continue;
    }
    var j = i;
    while (j + 1 < n && ws[j + 1] > min) {
      j++;
    }
    final left = <Offset>[];
    final right = <Offset>[];
    for (var k = math.max(0, i - 1); k <= math.min(n - 1, j + 1); k++) {
      final w = k < i || k > j ? 0.0 : ws[k];
      var d = pts[math.min(n - 1, k + 1)] - pts[math.max(0, k - 1)];
      final len = d.distance;
      if (len == 0) continue;
      d = d / len;
      final half = Offset(-d.dy, d.dx) * (w / 2);
      left.add(pts[k] + half);
      right.add(pts[k] - half);
    }
    if (left.length >= 2) {
      into.addPolygon([...left, ...right.reversed], true);
    }
    i = j + 1;
  }
}

/// [_ribbon] round a closed loop: starts where the cut is shut, so a run
/// across the loop's seam stays one cut.
void _loopRibbon(Path into, List<Offset> pts, List<double> ws, double min) {
  var start = -1;
  for (var i = 0; i < ws.length; i++) {
    if (ws[i] <= min) {
      start = i;
      break;
    }
  }
  if (start < 0) {
    // Open all the way round.
    _ribbon(into, [...pts, pts.first], [...ws, ws.first], min);
    return;
  }
  final p = [...pts.sublist(start), ...pts.sublist(0, start + 1)];
  final w = [...ws.sublist(start), ...ws.sublist(0, start + 1)];
  _ribbon(into, p, w, min);
}

// ---------------------------------------------------------------- turning

/// A turned part: its half-width down its height, seen from a little above,
/// so its bottom edge and every band round it is the front of an ellipse.
final class _Lathe {
  /// [knots] are (half-width, y) top to bottom.
  _Lathe(
    List<Offset> knots, {
    bool smooth = true,
    this.cap = true,
    this.e = 0.13,
  }) : _pts = _monotone(smooth ? _catmull(knots) : _densify(knots, 0.6));

  /// A turned ball.
  _Lathe.ball(double cy, double r)
    : cap = false,
      e = 0.13,
      _pts = [
        for (var k = 0; k <= 48; k++)
          Offset(
            r * math.sin(math.pi * k / 48),
            cy - r * math.cos(math.pi * k / 48),
          ),
      ];

  final List<Offset> _pts;

  /// Whether its top face shows.
  final bool cap;

  /// The ellipse's depth to its width.
  final double e;

  static List<Offset> _monotone(List<Offset> pts) {
    final out = <Offset>[pts.first];
    for (final p in pts.skip(1)) {
      if (p.dy > out.last.dy + 0.01) out.add(p);
    }
    return out;
  }

  double get top => _pts.first.dy;
  double get bottom => _pts.last.dy;
  double get topHw => _pts.first.dx;
  double get bottomHw => _pts.last.dx;

  double hw(double y) {
    if (y <= top) return topHw;
    if (y >= bottom) return bottomHw;
    var lo = 0;
    var hi = _pts.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_pts[mid].dy <= y) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = _pts[lo];
    final b = _pts[hi];
    return a.dx + (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy);
  }

  /// How fast it widens going down: above 0 its surface faces up.
  double slope(double y) {
    final a = math.max(top, y - 0.5);
    final b = math.min(bottom, y + 0.5);
    if (b - a < 1e-6) return 0;
    return ((hw(b) - hw(a)) / (b - a)).clamp(-4.0, 4.0);
  }

  /// The front of the band round it at [y], from angle [from] to [to]
  /// (0 at the right, pi at the left).
  List<Offset> band(double y, double from, double to, {int n = 18}) {
    final h = hw(y);
    return _arc(Offset(50, y), h, e * h, from, to, n: n);
  }

  List<Offset> outline() {
    final out = <Offset>[
      for (final p in _pts.reversed) Offset(50 - p.dx, p.dy),
      if (cap && topHw > 0.5)
        for (var k = 1; k < 24; k++)
          Offset(
            50 + topHw * math.cos(math.pi + math.pi * k / 24),
            top + e * topHw * math.sin(math.pi + math.pi * k / 24),
          ),
      for (final p in _pts) Offset(50 + p.dx, p.dy),
      for (var k = 1; k < 24; k++)
        Offset(
          50 + bottomHw * math.cos(math.pi * k / 24),
          bottom + e * bottomHw * math.sin(math.pi * k / 24),
        ),
    ];
    return out;
  }
}

// ---------------------------------------------------------------- carving

/// What one part's carving adds at one size: shapes cleared to paper and
/// shapes left in ink.
final class _Carver {
  _Carver({
    required this.black,
    required this.p,
    required this.lod,
    required this.u,
    required this.key,
    required this.seed,
  }) : minW = 0.55 * u;

  final bool black;

  /// The pitch between parallel cuts.
  final double p;
  final int lod;

  /// Glyph units per device pixel.
  final double u;

  /// The ink a black piece keeps along its lit edge before the cuts begin.
  final double key;
  final int seed;

  /// Narrower than this a cut prints as grey, not as a cut.
  final double minW;

  final Path paper = Path();
  final Path ink = Path();

  /// A feature cut in the opposite tone: paper on black, ink on white.
  Path get mark => black ? paper : ink;

  void add(Path into, _Cut cut) {
    if (cut.lod <= lod) into.addPath(cut.outline(minW), Offset.zero);
  }

  void fill(Path into, List<Offset> poly, {int lod = 0}) {
    if (lod <= this.lod) into.addPolygon(poly, true);
  }

  void ribbon(Path into, List<Offset> pts, List<double> ws) =>
      _ribbon(into, pts, ws, minW);

  /// A row of tapered cuts in from [edge] along [dir], one every [p].
  void comb(
    Path into,
    List<Offset> edge,
    Offset dir, {
    required double Function(double t) length,
    required double Function(double t) width,
    double inset = 0,
    double from = 0,
    double to = 1,
    double jitter = 0.2,
    double pitch = 1,
    int lod = 1,
  }) {
    if (lod > this.lod) return;
    final rng = math.Random(seed * 131 + edge.length * 7 + (from * 97).round());
    final at = <double>[0];
    for (var i = 1; i < edge.length; i++) {
      at.add(at.last + (edge[i] - edge[i - 1]).distance);
    }
    final total = at.last;
    Offset point(double s) {
      var i = 1;
      while (i < at.length - 1 && at[i] < s) {
        i++;
      }
      final t = ((s - at[i - 1]) / math.max(1e-6, at[i] - at[i - 1])).clamp(
        0.0,
        1.0,
      );
      return Offset.lerp(edge[i - 1], edge[i], t)!;
    }

    final d = dir / dir.distance;
    for (
      var s = total * from + p * pitch * (0.3 + 0.4 * rng.nextDouble());
      s < total * to;
      s += p * pitch * (0.92 + 0.16 * rng.nextDouble())
    ) {
      final t = s / total;
      final len = length(t) * (1 + jitter * (rng.nextDouble() * 2 - 1));
      if (len < 0.8) continue;
      final q = point(s) + d * inset;
      add(
        into,
        _Cut(
          _line(q, q + d * len, n: 8),
          width(t),
          lod: lod,
          stroke: _Stroke.flick,
        ),
      );
    }
  }
}

/// The carving of a turned part. A black piece gets its cuts on the lit
/// side, a white piece its wedge of shade and strokes reaching into the
/// light.
void _carveLathe(
  _Lathe l,
  _Carver c, {
  bool reflect = false,
  bool meridian = false,
}) {
  final rng = math.Random(c.seed * 977 + 13);
  final p = c.p;
  if (!c.black) {
    c.ink.addPath(_wedge(l, c.lod == 0 ? -0.02 : -0.1), Offset.zero);
  }
  if (c.lod == 0) return;
  final into = c.black ? c.paper : c.ink;

  // A black piece's tall parts are cut along their length; a white
  // piece's shade is always laid in strokes across the form.
  if (meridian && c.black) {
    _carveMeridians(l, c, rng, reflect: reflect);
    return;
  }

  // A band: a few cuts along it, following its ellipse across the light.
  final first = l.top + p * (0.5 + 0.25 * rng.nextDouble());
  for (
    var y = first;
    y < l.bottom - p * 0.25;
    y += p * (0.9 + 0.2 * rng.nextDouble())
  ) {
    final hw = l.hw(y);
    if (hw < 1.8) continue;
    final s = l.slope(y);
    // Lines further up take a little more light; each cut its own length.
    final shift = (rng.nextDouble() - 0.5) * 0.1 + 0.07 * (1 - y / 90);
    const n = 32;
    final pts = <Offset>[];
    final ws = <double>[];
    for (var k = 0; k <= n; k++) {
      final th = math.pi * (1 - k / n);
      final cs = math.cos(th);
      final sn = math.sin(th);
      pts.add(Offset(50 + hw * cs, y + l.e * hw * sn));
      final lam = _lambert(cs, -s, sn) + shift;
      if (c.black) {
        final inFromLeft = hw * (1 + cs);
        final across = (1 + cs) / 2;
        ws.add(
          p *
              0.6 *
              _smooth(0.5, 0.8, lam) *
              _smooth(c.key * 0.5, c.key + 1.0, inFromLeft) *
              (1 - _smooth(0.33, 0.45, across)),
        );
      } else {
        ws.add(p * 0.64 * (1 - _smooth(-0.06, 0.27, lam)));
      }
    }
    c.ribbon(into, pts, ws);
  }

  // Where a top face shows, the arris between it and the side.
  if (l.cap && l.topHw > 4) {
    final y = l.top + 0.35;
    if (c.black) {
      c.add(c.paper, _Cut(l.band(y, 0.94 * math.pi, 0.6 * math.pi), p * 0.48));
    } else {
      c.add(
        c.ink,
        _Cut(
          l.band(y, 0.03 * math.pi, 0.42 * math.pi),
          p * 0.5,
          stroke: _Stroke.flick,
        ),
      );
    }
  }
}

/// A tall turned part is cut along its length: lines that follow its
/// profile down, packed at the edge where the surface turns away, each
/// opening where the light is strong and running out where it fails.
void _carveMeridians(
  _Lathe l,
  _Carver c,
  math.Random rng, {
  bool reflect = false,
}) {
  final p = c.p;
  var hwMax = 0.0;
  for (var y = l.top; y <= l.bottom; y += 0.5) {
    hwMax = math.max(hwMax, l.hw(y));
  }
  if (hwMax < 2) return;
  // Each line at a fixed turn round the axis, given as its cosine.
  final lines = <double>[];
  // Where the form closes to a point (a ball, the mitre's tip) the lines
  // would crowd into one bright patch: they run out well before it, and
  // a ball's are spaced wider.
  final pole = l.topHw < 0.5;
  final spacing = pole && l.bottomHw < 0.5 ? 1.18 : 1.0;
  if (c.black) {
    for (
      var off = c.key + p * 0.55;
      off < hwMax * 0.92;
      off += p * spacing * (0.94 + 0.12 * rng.nextDouble())
    ) {
      lines.add(-1 + off / hwMax);
    }
  } else {
    for (
      var off = math.min(6.2, 0.4 * hwMax) + p * 0.15;
      off < hwMax * 0.86;
      off += p * (0.94 + 0.12 * rng.nextDouble())
    ) {
      lines.add(1 - off / hwMax);
    }
  }
  final into = c.black ? c.paper : c.ink;
  for (final cs in lines) {
    final sn = math.sqrt(math.max(0, 1 - cs * cs));
    final shift = (rng.nextDouble() - 0.5) * 0.08;
    final pts = <Offset>[];
    final ws = <double>[];
    for (var y = l.top; y <= l.bottom + 0.01; y += 0.5) {
      final h = l.hw(y);
      pts.add(Offset(50 + h * cs, y + l.e * h * sn));
      final lam = _lambert(cs, -l.slope(y), sn) + shift + 0.06 * (1 - y / 90);
      final ends =
          _smooth(l.top, l.top + 2.4, y) *
          _smooth(l.bottom + 0.4, l.bottom - 1.8, y) *
          (pole
              ? _smooth(0.3, 0.72, h / hwMax)
              : _smooth(0.16, 0.5, h / hwMax));
      if (c.black) {
        ws.add(
          p *
              0.62 *
              math.pow(_smooth(0.45, 0.88, lam), 1.2) *
              ends *
              _smooth(c.key * 0.6, c.key + 0.8, h * (1 + cs)) *
              // Run out before the middle: the right half stays solid.
              (1 - _smooth(0.36, 0.46, (1 + cs) / 2)),
        );
      } else {
        ws.add(p * 0.62 * (1 - _smooth(-0.06, 0.27, lam)) * ends);
      }
    }
    c.ribbon(into, pts, ws);
  }

  // Light thrown back up from the board: one faint cut low on the shaded
  // side, the only cut there.
  if (reflect && c.black && c.lod == 2) {
    final cs = 1 - (c.key + 0.9) / hwMax;
    final sn = math.sqrt(math.max(0, 1 - cs * cs));
    final y0 = l.top + (l.bottom - l.top) * 0.5;
    final y1 = l.top + (l.bottom - l.top) * 0.88;
    c.add(
      c.paper,
      _Cut([
        for (var y = y0; y <= y1; y += 0.6)
          Offset(50 + l.hw(y) * cs, y + l.e * l.hw(y) * sn),
      ], p * 0.26),
    );
  }
}

/// The solid shade down a turned part's dark edge: everywhere its surface
/// turns further than [solid] from the light, never wider than [maxW].
Path _wedge(_Lathe l, double solid, {double maxW = 6.2}) {
  final r = math.sqrt(_lx * _lx + _lz * _lz);
  final phi = math.atan2(_lz, _lx);
  final inner = <Offset>[];
  final outer = <Offset>[];
  double thAt(double y) {
    final s = l.slope(y);
    final q = (solid * math.sqrt(1 + s * s) + _ly * s) / r;
    if (q <= -1) return 0;
    if (q >= 1) return math.pi;
    return (phi - math.acos(q)).clamp(0.0, math.pi);
  }

  for (var y = l.top; y <= l.bottom + 0.01; y += 0.5) {
    final hw = l.hw(y);
    if (hw < 0.6) continue;
    final x = math.max(50 + hw * math.cos(thAt(y)), 50 + hw - maxW);
    final cth = ((x - 50) / hw).clamp(-1.0, 1.0);
    inner.add(Offset(x, y + l.e * hw * math.sqrt(1 - cth * cth)));
    outer.add(Offset(50 + hw + 3, y));
  }
  if (inner.isEmpty) return Path();
  final th0 = thAt(l.top);
  return _poly([
    ...inner,
    Offset(inner.last.dx, l.bottom + l.e * l.bottomHw + 3),
    Offset(50 + l.bottomHw + 3, l.bottom + l.e * l.bottomHw + 3),
    ...outer.reversed,
    // Along the front of the top face, so a lit top stays paper.
    if (l.topHw > 0.5)
      for (var k = 0; k <= 8; k++)
        Offset(
          50 + l.topHw * math.cos(th0 * k / 8),
          l.top + l.e * l.topHw * math.sin(th0 * k / 8),
        ),
  ]);
}

// ---------------------------------------------------------------- parts

/// One part of a piece: a turned ball, band or body, or a whittled form.
final class _Part {
  _Part(
    List<Offset> outline, {
    this.lathe,
    this.carve,
    this.seed = 0,
    this.reflect = false,
    this.meridian = false,
  }) : path = _knife(outline, seed * 7.3);

  _Part.lathe(
    _Lathe l, {
    int seed = 0,
    bool reflect = false,
    bool meridian = false,
    void Function(_Carver c)? carve,
  }) : this(
         l.outline(),
         lathe: l,
         seed: seed,
         reflect: reflect,
         meridian: meridian,
         carve: carve,
       );

  _Part.path(
    this.path, {
    this.lathe,
    this.carve,
    this.seed = 0,
    this.meridian = false,
  }) : reflect = false;

  final Path path;

  /// How its surface turns, for parts shaded as turned.
  final _Lathe? lathe;

  /// Cuts beyond the turned shading: facets, features.
  final void Function(_Carver c)? carve;
  final int seed;

  /// Whether the board's reflected light reaches its shaded side.
  final bool reflect;

  /// Tall parts are cut along their length; bands across.
  final bool meridian;

  late final Rect bounds = path.getBounds();

  /// The shadow it throws down and to the right onto what it stands on:
  /// itself slid and sheared away from the light. Printed before the part
  /// itself, which covers all of it but the shadow.
  late final Path cast = () {
    final b = bounds;
    final a = 2.6 / math.max(4, b.width);
    final m = Float64List.fromList([
      1, a, 0, 0, //
      0, 1, 0, 0,
      0, 0, 1, 0,
      0.9, 0.4 - a * b.left, 0, 1,
    ]);
    return path.transform(m);
  }();

  late final Rect castBounds = cast.getBounds();
}

/// A piece: its parts, back to front.
final class _Carving {
  _Carving(this.parts, {this.channel});
  final List<_Part> parts;

  /// How much wider (+) or narrower (-) the channel round a black piece is
  /// cut at a point, as a share of its usual width.
  final double Function(Offset p)? channel;

  late final Path silhouette = _union(parts.map((p) => p.path));

  /// Whether [q] lies on any part behind part [i] (any part at all when [i]
  /// is the count of parts).
  bool _behind(int i, Offset q) {
    for (var j = 0; j < i; j++) {
      final part = parts[j];
      if (part.bounds.contains(q) && part.path.contains(q)) return true;
    }
    return false;
  }

  late final Rect bounds = silhouette.getBounds();

  /// The silhouette's edge every 0.6 units, each point with its outward
  /// normal, one list per loop.
  late final List<List<(Offset, Offset)>> rim = () {
    final out = <List<(Offset, Offset)>>[];
    for (final m in silhouette.computeMetrics()) {
      if (m.length < 2) continue;
      final n = math.max(10, (m.length / 0.6).round());
      final loop = <(Offset, Offset)>[];
      for (var i = 0; i < n; i++) {
        final t = m.getTangentForOffset(m.length * i / n);
        if (t == null) continue;
        loop.add((t.position, Offset(-t.vector.dy, t.vector.dx)));
      }
      if (loop.length < 3) continue;
      // One test per loop: which side of it is the piece.
      final (pos, nrm) = loop[loop.length ~/ 3];
      final flip = silhouette.contains(pos + nrm * 0.35);
      out.add([for (final (q, v) in loop) (q, flip ? -v : v)]);
    }
    return out;
  }();

  /// Each part's edge where it lies over the parts behind it: the joint
  /// line, sampled every 0.7 units with where it falls across the piece.
  late final List<List<(Offset, bool, double)>> joints = [
    for (var i = 0; i < parts.length; i++) _jointOf(i),
  ];

  List<(Offset, bool, double)> _jointOf(int i) {
    if (i == 0) return const [];
    final b = parts[i].bounds;
    final out = <(Offset, bool, double)>[];
    for (final m in parts[i].path.computeMetrics()) {
      final n = math.max(10, (m.length / 0.7).round());
      for (var k = 0; k < n; k++) {
        final t = m.getTangentForOffset(m.length * k / n);
        if (t == null) continue;
        final q = t.position;
        out.add((
          q,
          _behind(i, q),
          ((q.dx - b.left) / b.width).clamp(0.0, 1.0),
        ));
      }
    }
    return out;
  }

  /// The block's grain printing through a black piece's solids: broken
  /// hairlines of paper running up the piece, where the soft earlywood sat
  /// low and took less ink. Three strengths, each one path.
  late final List<Path> grain = () {
    final rng = math.Random(bounds.top.round() * 31 + bounds.width.round());
    final out = [Path(), Path(), Path()];
    var x = bounds.left + rng.nextDouble() * 1.5;
    while (x < bounds.right) {
      final phase = rng.nextDouble() * 6.28;
      var y = bounds.top - rng.nextDouble() * 6;
      while (y < bounds.bottom) {
        final len = 5 + rng.nextDouble() * 13;
        final gap = 2 + rng.nextDouble() * 7;
        final path = out[rng.nextInt(3)];
        double at(double y) =>
            x + 0.05 * (y - 50) + 0.4 * math.sin(y * 0.11 + phase);
        path.moveTo(at(y), y);
        for (var s = 1; s <= 3; s++) {
          final py = y + len * s / 3;
          path.lineTo(at(py), py);
        }
        y += len + gap;
      }
      x += 1.9 + rng.nextDouble() * 2.3;
    }
    return out;
  }();

  /// A few specks of paper where the ink did not take: only on the lit
  /// half, where the block was charged thinnest.
  late final List<(Offset, double)> specks = () {
    final rng = math.Random(bounds.left.round() * 17 + bounds.height.round());
    final out = <(Offset, double)>[];
    var tries = 0;
    while (out.length < 5 && tries < 240) {
      tries++;
      final p = Offset(
        bounds.left + rng.nextDouble() * bounds.width,
        bounds.top + rng.nextDouble() * bounds.height,
      );
      if (p.dx >= bounds.center.dx || !_behind(parts.length, p)) continue;
      out.add((p, 0.15 + rng.nextDouble() * 0.15));
    }
    return out;
  }();
}

// ---------------------------------------------------------------- stock

/// The slab every piece stands on: a low turned disc, its top chamfered.
_Part _slab(double hw, int seed) => _Part.lathe(
  _Lathe(
    [Offset(hw - 3.0, 80.4), Offset(hw, 83.0), Offset(hw, 85.8)],
    smooth: false,
    e: 0.12,
  ),
  seed: seed,
);

/// The ring above the slab: a band with both edges bevelled by the chisel.
_Part _ring(double hw, int seed) => _Part.lathe(
  _Lathe([
    Offset(hw - 1.5, 75.6),
    Offset(hw, 77.2),
    Offset(hw, 79.0),
    Offset(hw - 1.5, 80.4),
  ], smooth: false),
  seed: seed,
);

/// A collar: a chisel-bevelled band, its top face showing.
_Part _collar(double hw, double top, int seed) => _Part.lathe(
  _Lathe([
    Offset(hw - 2.0, top),
    Offset(hw, top + 1.7),
    Offset(hw, top + 3.4),
    Offset(hw - 1.8, top + 5.0),
  ], smooth: false),
  seed: seed,
);

/// A body: [knots] are (half-width, y) top to bottom. Its top is hidden
/// under the collar above it.
_Part _body(List<Offset> knots, int seed) => _Part.lathe(
  _Lathe(knots, cap: false),
  seed: seed,
  reflect: true,
  meridian: true,
);

// ---------------------------------------------------------------- pieces

final List<_Carving> _carvings = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];

// The block carver's proportions, not the lathe's: thick waists, big heads,
// wide slabs. A slender Staunton waist prints as a scratch on a feed card.

_Carving _pawn() => _Carving([
  _slab(23.5, 1),
  _ring(19.0, 2),
  _body(const [
    Offset(11.4, 53.0),
    Offset(11.6, 58.0),
    Offset(12.6, 64.0),
    Offset(14.6, 70.0),
    Offset(16.2, 75.6),
  ], 3),
  _collar(15.4, 49.4, 4),
  _Part.lathe(_Lathe.ball(36.0, 14.6), seed: 5, meridian: true),
]);

_Carving _bishop() => _Carving([
  _slab(24, 11),
  _ring(19.5, 12),
  _body(const [
    Offset(11.0, 57.5),
    Offset(11.2, 61.5),
    Offset(12.4, 66.5),
    Offset(14.8, 71.5),
    Offset(16.6, 75.6),
  ], 13),
  _collar(15.2, 53.4, 14),
  _Part.lathe(
    _Lathe(const [
      Offset(0.0, 15.0),
      Offset(6.0, 18.6),
      Offset(12.2, 24.4),
      Offset(16.6, 31.6),
      Offset(18.2, 38.4),
      Offset(17.2, 44.8),
      Offset(14.0, 50.0),
      Offset(10.6, 53.4),
    ], cap: false),
    seed: 15,
    meridian: true,
    carve: (c) {
      // The mitre's slit: one deep cut, kept at every size.
      c.add(
        c.mark,
        _Cut(
          _line(const Offset(64.4, 26.6), const Offset(45.6, 42.8)),
          4.0,
          lod: 0,
        ),
      );
    },
  ),
  _Part.lathe(_Lathe.ball(12.0, 4.6), seed: 16, meridian: true),
]);

_Carving _rook() {
  // The battlements: three merlons, each with a V cut in its crown.
  const top = 16.6;
  const floor = 24.6;
  const bottom = 34.6;
  const hw = 21.6;
  final crown = <Offset>[
    const Offset(50 - hw, bottom),
    const Offset(50 - hw, top),
    for (final (l, r) in const [(28.4, 38.6), (45.0, 55.0), (61.4, 71.6)]) ...[
      if (l != 28.4) Offset(l, floor),
      Offset(l, top),
      Offset((l + r) / 2 - 2.6, top),
      Offset((l + r) / 2, top + 3.2),
      Offset((l + r) / 2 + 2.6, top),
      Offset(r, top),
      if (r != 71.6) Offset(r, floor),
    ],
    const Offset(50 + hw, bottom),
    for (var k = 1; k < 24; k++)
      Offset(
        50 + hw * math.cos(math.pi * k / 24),
        bottom + 0.13 * hw * math.sin(math.pi * k / 24),
      ),
  ];
  return _Carving([
    _slab(25.5, 21),
    _ring(21.0, 22),
    _body(const [
      Offset(15.6, 40.0),
      Offset(15.6, 48.0),
      Offset(16.2, 58.0),
      Offset(17.6, 67.0),
      Offset(18.8, 75.6),
    ], 23),
    // The corbel under the parapet: a cone turned upside down, its face
    // turned from the light.
    _Part.lathe(
      _Lathe(
        const [Offset(21.4, 33.0), Offset(21.4, 34.6), Offset(16.0, 40.8)],
        smooth: false,
        cap: false,
      ),
      seed: 24,
    ),
    _Part(
      crown,
      seed: 25,
      meridian: true,
      lathe: _Lathe(
        const [Offset(hw, top), Offset(hw, bottom)],
        smooth: false,
        cap: false,
      ),
    ),
  ]);
}

_Carving _queen() {
  const tips = [
    Offset(26.2, 17.6),
    Offset(37.0, 13.8),
    Offset(50, 12.0),
    Offset(63.0, 13.8),
    Offset(73.8, 17.6),
  ];
  const valleys = [
    Offset(28.6, 25.4),
    Offset(33.6, 25.8),
    Offset(44.2, 24.0),
    Offset(55.8, 24.0),
    Offset(66.4, 25.8),
    Offset(71.4, 25.4),
  ];
  // Each point's knob, fused to its tip.
  final knobs = <(Offset, double)>[
    for (var i = 0; i < 5; i++)
      () {
        final base = (valleys[i] + valleys[i + 1]) / 2;
        final axis = (tips[i] - base) / (tips[i] - base).distance;
        final r = i == 2 ? 3.4 : (i.isOdd ? 3.1 : 2.9);
        return (tips[i] + axis * (r * 0.3), r);
      }(),
  ];
  const cupTop = 25.0;
  const cupBottom = 37.8;
  const cupHw = 13.4;
  final outline = <Offset>[
    const Offset(50 - cupHw, cupBottom),
    valleys[0],
    for (var i = 0; i < 5; i++) ...[tips[i], valleys[i + 1]],
    const Offset(50 + cupHw, cupBottom),
    for (var k = 1; k < 24; k++)
      Offset(
        50 + cupHw * math.cos(math.pi * k / 24),
        cupBottom + 0.13 * cupHw * math.sin(math.pi * k / 24),
      ),
  ];
  final cup = _Lathe(const [
    Offset(20.6, cupTop),
    Offset(17.4, 31.0),
    Offset(cupHw, cupBottom),
  ], cap: false);
  final path = _union([
    _knife(outline, 31.7),
    for (final (i, (o, r)) in knobs.indexed) _knife(_circle(o, r), i * 5.1),
  ]);

  void carve(_Carver c) {
    final p = c.p;
    for (var i = 0; i < 5; i++) {
      final l = valleys[i];
      final r = valleys[i + 1];
      final t = tips[i];
      final (o, kr) = knobs[i];
      if (c.black) {
        if (i > 2) continue;
        // Cuts down each lit point, beside its left edge.
        final along = (t - l) / (t - l).distance;
        final inward = Offset(along.dy, -along.dx) * -1;
        final w = i == 2 ? 0.38 : 0.56;
        final inset = c.key + 0.5;
        c.add(
          c.paper,
          _Cut(
            _line(
              Offset.lerp(l, t, 0.1)! + inward * inset,
              Offset.lerp(l, t, 0.8)! + inward * inset,
            ),
            p * w,
            stroke: _Stroke.flick,
          ),
        );
        if (i == 1) {
          c.add(
            c.paper,
            _Cut(
              _line(
                Offset.lerp(l, t, 0.16)! + inward * (inset + p),
                Offset.lerp(l, t, 0.6)! + inward * (inset + p),
              ),
              p * 0.42,
              lod: 2,
              stroke: _Stroke.flick,
            ),
          );
        }
        if (i < 2) {
          c.add(
            c.paper,
            _Cut(
              _arc(o, kr * 0.55, kr * 0.55, 3.4, 4.5, n: 8),
              kr * 0.34,
              lod: 2,
            ),
          );
        }
      } else {
        // The points turned from the light print solid.
        if (i == 4) c.fill(c.ink, [l, t, r]);
        if (i == 3) c.fill(c.ink, [(l + r) / 2, t, r]);
        if (i == 2) {
          c.add(
            c.ink,
            _Cut(
              _line(Offset.lerp(r, t, 0.08)!, Offset.lerp(r, t, 0.9)!),
              p * 0.5,
              stroke: _Stroke.flick,
            ),
          );
        }
        if (i >= 2) {
          final f = i == 2 ? 0.2 : 0.38;
          c.ink.addPath(
            Path.combine(
              PathOperation.difference,
              _poly(_circle(o, kr)),
              _poly(_circle(o - Offset(f, f) * kr, kr)),
            ),
            Offset.zero,
          );
        }
      }
    }
    // The rim the points rise from.
    if (c.black) {
      c.add(
        c.paper,
        _Cut(cup.band(cupTop + 0.4, 0.93 * math.pi, 0.62 * math.pi), p * 0.48),
      );
    } else {
      c.add(
        c.ink,
        _Cut(
          cup.band(cupTop + 0.4, 0.03 * math.pi, 0.42 * math.pi),
          p * 0.5,
          stroke: _Stroke.flick,
        ),
      );
    }
  }

  return _Carving(
    [
      _slab(25.5, 31),
      _ring(21.0, 32),
      _body(const [
        Offset(11.8, 41.0),
        Offset(11.6, 46.0),
        Offset(12.4, 54.0),
        Offset(14.8, 63.0),
        Offset(17.4, 70.5),
        Offset(18.6, 75.6),
      ], 33),
      _collar(16.0, 37.8, 34),
      _Part.path(path, lathe: cup, carve: carve, seed: 35, meridian: true),
    ],
    // Narrow round the points, so they stay points on a feed card.
    channel: (q) => -0.35 * (1 - _smooth(22, 28, q.dy)),
  );
}

_Carving _king() {
  // The head: an eight-sided block, wider at the top, chamfered round its
  // top edge, with a stubby cross left standing out of the same wood.
  const bot = 41.2;
  const botHw = 11.6;
  final outline = <Offset>[
    const Offset(50 - botHw, bot),
    const Offset(32.4, 25.4),
    const Offset(35.4, 22.4),
    const Offset(45.6, 22.4),
    const Offset(45.6, 16.6),
    const Offset(39.4, 16.6),
    const Offset(39.4, 10.6),
    const Offset(45.6, 10.6),
    const Offset(45.6, 6.8),
    const Offset(54.4, 6.8),
    const Offset(54.4, 10.6),
    const Offset(60.6, 10.6),
    const Offset(60.6, 16.6),
    const Offset(54.4, 16.6),
    const Offset(54.4, 22.4),
    const Offset(64.6, 22.4),
    const Offset(67.6, 25.4),
    const Offset(50 + botHw, bot),
    for (var k = 1; k < 24; k++)
      Offset(
        50 + botHw * math.cos(math.pi * k / 24),
        bot + 0.13 * botHw * math.sin(math.pi * k / 24),
      ),
  ];

  void carve(_Carver c) {
    final p = c.p;
    if (c.black) {
      // The left face takes the light: cuts in from its edge.
      c.comb(
        c.paper,
        const [Offset(32.4, 25.6), Offset(38.4, 41.0)],
        const Offset(1, 0.06),
        inset: c.key,
        length: (t) => 6.4 - 2.6 * t,
        width: (t) => p * 0.6,
      );
      // The chamfer along the top.
      c.add(
        c.paper,
        _Cut(
          _line(const Offset(36.6, 23.9), const Offset(45.0, 23.9)),
          p * 0.5,
        ),
      );
      c.add(
        c.paper,
        _Cut(
          _line(const Offset(55.0, 23.9), const Offset(59.4, 23.9)),
          p * 0.36,
          lod: 2,
        ),
      );
      // A little light round onto the front.
      c.comb(
        c.paper,
        const [Offset(40.8, 26.6), Offset(43.2, 39.6)],
        const Offset(1, 0.08),
        inset: 0.8,
        length: (t) => 3.0 - 1.4 * t,
        width: (t) => p * 0.42,
        pitch: 1.6,
        lod: 2,
      );
      // The cross's lit edges.
      c.add(
        c.paper,
        _Cut(
          _line(
            Offset(45.6 + c.key + 0.4, 8.6),
            Offset(45.6 + c.key + 0.4, 21),
          ),
          p * 0.5,
        ),
      );
      c.add(
        c.paper,
        _Cut(
          _line(
            Offset(40.4, 10.6 + c.key + 0.4),
            Offset(45.4, 10.6 + c.key + 0.4),
          ),
          p * 0.46,
          stroke: _Stroke.flick,
        ),
      );
    } else {
      // The right face turned from the light, solid; its shade reaching
      // across the front.
      c.fill(c.ink, const [
        Offset(59.6, 25.4),
        Offset(70, 25.4),
        Offset(66, 44),
        Offset(56.4, 44),
      ]);
      c.comb(
        c.ink,
        const [Offset(59.8, 25.8), Offset(56.8, 41.0)],
        const Offset(-1, 0.05),
        length: (t) => 6.8 - 2.0 * t,
        width: (t) => p * 0.64,
      );
      // The cross: shade down the right side of its upright, under its
      // arms and on the end of the right arm, and where it shades the
      // chamfer.
      for (final r in const [
        Rect.fromLTRB(52.7, 6, 56, 10.9),
        Rect.fromLTRB(52.7, 16.3, 54.8, 23),
        Rect.fromLTRB(54.2, 15.0, 62, 17.4),
        Rect.fromLTRB(59.0, 10.3, 62, 17.4),
      ]) {
        c.ink.addRect(r);
      }
      c.fill(c.ink, const [
        Offset(54.2, 22.2),
        Offset(57.6, 22.2),
        Offset(56.2, 24.0),
        Offset(54.2, 24.6),
      ], lod: 1);
      if (c.lod >= 1) c.ink.addRect(const Rect.fromLTRB(38, 15.6, 45.8, 17.4));
    }
  }

  return _Carving([
    _slab(25.5, 41),
    _ring(21.0, 42),
    _body(const [
      Offset(12.0, 45.0),
      Offset(11.8, 50.0),
      Offset(12.6, 57.0),
      Offset(15.2, 65.0),
      Offset(17.8, 71.5),
      Offset(18.8, 75.6),
    ], 43),
    _collar(16.4, 41.2, 44),
    _Part(outline, carve: carve, seed: 45),
  ], channel: (q) => q.dy < 18 ? -0.2 : 0);
}

_Carving _knight() {
  // Raw profile facing left; shifted right so the head's mass and the neck
  // balance over the slab. Every plane is a knife's: a flat nose with its tip
  // chamfered, a flat cheek, the jaw's underside, a mane cut in steps.
  const dx = 1.5;
  Offset k(double x, double y) => Offset(x + dx, y);

  // The back of the neck, poll to the bottom, and where along it the mane
  // is notched.
  final back = _catmull([
    k(55.6, 17.2),
    k(61.8, 21.0),
    k(67.6, 28.6),
    k(71.6, 38.0),
    k(73.6, 48.0),
    k(74.2, 57.0),
    k(73.4, 66.4),
    k(70.6, 75.6),
  ], per: 12);
  final at = <double>[0];
  for (var i = 1; i < back.length; i++) {
    at.add(at.last + (back[i] - back[i - 1]).distance);
  }
  final length = at.last;
  Offset onBack(double s) {
    s = s.clamp(0.0, length);
    var i = 1;
    while (i < at.length - 1 && at[i] < s) {
      i++;
    }
    final t = (s - at[i - 1]) / math.max(1e-6, at[i] - at[i - 1]);
    return Offset.lerp(back[i - 1], back[i], t.clamp(0.0, 1.0))!;
  }

  Offset tangent(double s) {
    final d = onBack(s + 0.6) - onBack(s - 0.6);
    return d / d.distance;
  }

  // Into the neck (the neck lies to the left of the back going down).
  Offset inward(double s) {
    final d = tangent(s);
    return Offset(d.dy, -d.dx) * -1;
  }

  const notches = [7.5, 15.5, 23.5, 31.5];
  const depth = 2.6;
  final backline = <Offset>[];
  {
    var s = 0.0;
    var ni = 0;
    while (s < length) {
      if (ni < notches.length && s >= notches[ni]) {
        final s0 = notches[ni];
        backline
          ..add(onBack(s0))
          ..add(onBack(s0 + 0.5) + inward(s0 + 0.5) * depth);
        s = s0 + 2.8;
        ni++;
        continue;
      }
      backline.add(onBack(s));
      s += 0.8;
    }
    backline.add(onBack(length));
  }

  final outline = <Offset>[
    k(39.6, 9.2),
    k(43.8, 15.8),
    k(50.6, 7.8),
    ...backline,
    for (var i = 1; i < 12; i++)
      k(70.6 - (70.6 - 32.4) * i / 12, 75.6 + 1.8 * math.sin(math.pi * i / 12)),
    k(32.4, 75.6),
    k(31.0, 72.0),
    k(31.6, 68.0),
    k(33.4, 65.0),
    k(36.0, 62.6),
    k(38.6, 58.0),
    k(29.0, 59.4),
    k(19.6, 57.4),
    k(18.4, 54.0),
    k(23.0, 51.8),
    k(16.6, 50.2),
    k(16.8, 46.2),
    k(20.0, 41.2),
    k(36.6, 19.4),
  ];

  final jaw = [k(19.0, 57.8), k(24.4, 52.4), k(38.6, 58.0), k(29.0, 60.4)];
  // The flat cheek stands proud of the neck: its back edge throws a shadow
  // that widens toward the jaw.
  final cheekShade = [
    k(48.4, 30.4),
    k(47.6, 47.0),
    k(38.6, 58.0),
    k(35.6, 63.2),
    k(39.8, 63.6),
    k(43.8, 58.8),
    k(49.6, 47.6),
    k(49.4, 31.0),
  ];
  // The cheek's overhang on the neck: thin where the cheek's edge comes down,
  // opening into a blade under the jaw.
  final undercut = [
    k(47.7, 45.0),
    k(47.2, 49.6),
    k(43.6, 53.6),
    k(38.6, 58.0),
    k(35.0, 64.4),
    k(41.2, 64.6),
    k(45.2, 59.2),
    k(48.4, 52.6),
    k(49.0, 45.2),
  ];
  final rearEar = [k(50.6, 7.0), k(56.4, 17.6), k(52.0, 17.0), k(49.6, 11.4)];
  final backWedge = <Offset>[
    for (var s = 0.0; s <= length; s += 1.0) onBack(s) - inward(s) * 2,
    for (var s = length; s >= 0; s -= 1.0)
      onBack(s) + inward(s) * (3.2 + 1.8 * math.sin(math.pi * s / length)),
  ];

  void carve(_Carver c) {
    final p = c.p;
    if (c.black) {
      // The nose plane faces the light: a comb of cuts in from its edge,
      // slanting with the plane's fall.
      final bridge = (k(20.0, 41.2) - k(36.6, 19.4));
      final down = bridge / bridge.distance;
      final into = Offset(-down.dy, down.dx) * -1;
      c.comb(
        c.paper,
        [k(36.6, 19.4), k(20.0, 41.2)],
        into * 0.94 + down * 0.3,
        inset: c.key,
        length: (t) => 4.9,
        width: (t) => p * 0.62,
        from: 0.03,
        to: 0.97,
      );
      // Its chamfered tip.
      c.comb(
        c.paper,
        [k(19.6, 41.8), k(16.8, 46.2), k(16.6, 49.8)],
        const Offset(1, 0.12),
        inset: c.key,
        length: (t) => 3.2,
        width: (t) => p * 0.5,
      );
      // The light carries across the ridge onto the flat cheek.
      c.comb(
        c.paper,
        [k(40.8, 23.2), k(24.8, 44.0)],
        into,
        inset: 1.0,
        length: (t) => 3.0 - t,
        width: (t) => p * 0.42,
        from: 0.15,
        to: 0.8,
        lod: 2,
      );
      // The chest, round toward the light.
      c.comb(
        c.paper,
        [
          k(36.0, 62.6),
          k(33.4, 65.0),
          k(31.6, 68.0),
          k(31.0, 72.0),
          k(32.0, 75.0),
        ],
        const Offset(1, 0.18),
        inset: c.key,
        length: (t) => 6.2 - 2.4 * t,
        width: (t) => p * 0.6,
      );
      // The front ear's lit edge.
      c.add(c.paper, _Cut(_line(k(40.0, 12.4), k(38.2, 18.6)), p * 0.5));
      // Reflected light low on the neck's back.
      c.add(
        c.paper,
        _Cut(_line(k(70.6, 58.0), k(70.0, 67.0)), p * 0.26, lod: 2),
      );
      // The mane's steps.
      for (final s in notches) {
        final q = onBack(s + 0.5) + inward(s + 0.5) * depth;
        final d = inward(s) * 0.55 + tangent(s) * 0.8;
        c.add(c.paper, _Cut(_line(q, q + d / d.distance * 3.8), 1.1, lod: 2));
      }
    } else {
      // The neck's back turned from the light: solid, the shade reaching
      // round toward the front.
      c.ink.addPolygon(backWedge, true);
      c.fill(c.ink, jaw);
      c.fill(c.ink, rearEar);
      if (c.lod == 1) {
        c.fill(c.ink, cheekShade);
      } else if (c.lod == 2) {
        // The cheek's back edge turns from the light: tapered strokes in
        // from it, shortening toward the jaw, then the whole overhang of the
        // cheek and jaw left standing as one solid undercut on the neck, the
        // knife's clean break between head and neck.
        final edge = _catmull([
          k(48.6, 29.6),
          k(48.4, 38.0),
          k(47.6, 47.0),
          k(43.6, 53.6),
          k(38.6, 58.0),
        ], per: 6);
        c.ribbon(c.ink, edge, [
          for (var i = 0; i < edge.length; i++)
            0.35 + 1.1 * _smooth(0.0, 1.0, i / (edge.length - 1)),
        ]);
        c.comb(
          c.ink,
          edge,
          const Offset(-1, 0.15),
          length: (t) => 6.4 - 3.0 * t,
          width: (t) => p * 0.56,
          from: 0.04,
          to: 0.74,
          lod: 2,
        );
        c.fill(c.ink, undercut);
      }
      if (c.lod >= 1) {
        c.comb(
          c.ink,
          [for (var s = length * 0.2; s <= length * 0.96; s += 1.0) onBack(s)],
          const Offset(-1, 0.22),
          inset: 3.6,
          length: (t) => 6.0 + 2.4 * math.sin(math.pi * t),
          width: (t) => p * 0.64,
        );
      }
      // The mane's steps, cut through the shade.
      for (final s in notches) {
        final q = onBack(s + 0.5) + inward(s + 0.5) * depth;
        final d = inward(s) * 0.55 + tangent(s) * 0.8;
        c.add(c.paper, _Cut(_line(q, q + d / d.distance * 4.6), 1.4));
      }
    }
    // The eye. On black, and on a feed card, one fat cut along the line of
    // the nose, which reads clear of the nose's cuts; a white head larger
    // than that gets an almond under a lid cut.
    if (c.lod == 0 || c.black) {
      c.add(c.mark, _Cut(_line(k(38.9, 28.4), k(35.0, 33.4)), 3.0, lod: 0));
    } else {
      c.add(c.mark, _Cut(_line(k(35.7, 29.6), k(40.8, 27.5)), 2.6));
      c.add(
        c.mark,
        _Cut(_quad(k(35.4, 28.2), k(38.2, 25.6), k(41.4, 25.9)), 0.9, lod: 2),
      );
    }
    c.add(
      c.mark,
      _Cut(_quad(k(21.8, 45.6), k(24.4, 46.8), k(24.0, 49.6)), 1.8),
    );
  }

  return _Carving(
    [_slab(25.0, 51), _ring(20.5, 52), _Part(outline, carve: carve, seed: 53)],
    // Wide under the jaw, where the plank's ink would close on it.
    channel: (q) => 0.7 * (1 - _smooth(3, 9, (q - k(30.0, 61.0)).distance)),
  );
}

// ---------------------------------------------------------------- painter

/// Level of detail from the device-pixel size of a square: the solid print
/// below 34 px, joints, shadows and the main cuts from 34, every cut and the
/// ink's own texture from 70.
int _lod(double px) => px >= 70 ? 2 : (px >= 34 ? 1 : 0);

/// Paints woodcut piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box
/// (the caller scales). [pixelSize] is that box in device pixels.
void paintWoodcutPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final carving = _carvings[kindIndex];
  final u = 100 / pixelSize; // glyph units per device pixel
  final lod = _lod(pixelSize);
  final p = switch (lod) {
    2 => (2.5 * u).clamp(2.3, 3.3),
    1 => (2.2 * u).clamp(3.6, 6.0),
    _ => 6.0,
  };
  final key = math.max(0.9, 0.75 * u);
  final ink =
      Paint()
        ..isAntiAlias = true
        ..color = _sumi;
  final paper =
      Paint()
        ..isAntiAlias = true
        ..color = _sheet;
  final face = black ? ink : paper;

  if (black) {
    _paintChannel(c, carving, u);
  } else {
    // The piece's shadow on the ground, cut as a wedge off the slab.
    final r = carving.parts.first.bounds.right;
    c.drawPath(
      _knife([
        Offset(r - 1.2, 83.0),
        Offset(r + 4.0, 84.2),
        Offset(r + 6.0, 85.6),
        Offset(r + 5.2, 86.2),
        Offset(r + 3.0, 86.3),
        Offset(r - 1.2, 86.5),
      ], 3.1),
      ink,
    );
  }

  for (var i = 0; i < carving.parts.length; i++) {
    final part = carving.parts[i];
    if (i > 0 && lod >= 1) {
      // Its shadow on what it stands on (on black it stops the cuts there),
      // then the joint cut round it.
      for (var j = 0; j < i; j++) {
        if (!carving.parts[j].bounds.overlaps(part.castBounds)) continue;
        c.save();
        c.clipPath(carving.parts[j].path);
        c.drawPath(part.cast, ink);
        c.restore();
      }
      final w = math.max(1.5, 1.5 * u);
      final pts = <Offset>[];
      final ws = <double>[];
      for (final (q, over, across) in carving.joints[i]) {
        pts.add(q);
        ws.add(
          !over
              ? 0
              : black
              ? w * (1.1 - _smooth(0.42, 0.9, across))
              : w * (0.6 + 0.9 * _smooth(0.3, 0.9, across)),
        );
      }
      final joint = Path();
      _loopRibbon(joint, pts, ws, 0.45 * u);
      c.drawPath(joint, black ? paper : ink);
    }
    c.drawPath(part.path, face);
    final cv = _Carver(
      black: black,
      p: p,
      lod: lod,
      u: u,
      key: key,
      seed: part.seed + kindIndex * 101,
    );
    if (part.lathe != null) {
      _carveLathe(
        part.lathe!,
        cv,
        reflect: part.reflect,
        meridian: part.meridian,
      );
    }
    part.carve?.call(cv);
    c.save();
    c.clipPath(part.path);
    if (black) {
      c.drawPath(cv.paper, paper);
      c.drawPath(cv.ink, ink);
    } else {
      c.drawPath(cv.ink, ink);
      c.drawPath(cv.paper, paper);
    }
    c.restore();
  }

  final sil = carving.silhouette;
  if (lod == 2) {
    // The ink is real: the block's grain prints through a solid in broken
    // hairlines running up the piece, and the sheet shows in a few specks.
    c.save();
    c.clipPath(sil);
    if (black) {
      final hair =
          Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(0.4, 0.55 * u);
      for (final (i, path) in carving.grain.indexed) {
        c.drawPath(
          path,
          hair..color = _sheet.withValues(alpha: 0.06 + 0.04 * i),
        );
      }
    }
    for (final (q, r) in carving.specks) {
      c.drawOval(
        Rect.fromCenter(center: q, width: r * 2.4, height: r * 1.6),
        Paint()..color = _sheet.withValues(alpha: 0.4),
      );
    }
    c.restore();
  }

  if (!black) {
    // The carved contour: a knife line, heavier where the edge turns from
    // the light. On a feed card the line is all that parts paper from tint,
    // so it keeps a hair more weight there, while the shaded side, already
    // carried by the wedge, is cut lighter so the paper still reads.
    final base = math.max(1.25, 1.05 * u);
    final line = lod == 0 ? math.max(1.25, 1.12 * u) : base;
    final shade = lod == 0 ? 1.3 : 1.6;
    c.drawPath(
      sil,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = line * 0.8
        ..color = _sumi,
    );
    final heavy = Path();
    for (final loop in carving.rim) {
      final pts = <Offset>[];
      final ws = <double>[];
      for (final (q, out) in loop) {
        final w =
            base * shade * _smooth(0.0, 0.85, out.dx * 0.62 + out.dy * 0.78);
        pts.add(q - out * (w / 2));
        ws.add(w);
      }
      _loopRibbon(heavy, pts, ws, 0.3 * u);
    }
    c.drawPath(heavy, ink);
  }
}

/// The channel the carver clears round a black piece, so it prints apart
/// from the inked plank: a hairline round the head, opening to a gouge's
/// width only at the slab and where a part overhangs, narrower round fine
/// points, never quite even. It prints in the tint, so on a light square it
/// is gone and only a dark square shows it.
void _paintChannel(Canvas c, _Carving carving, double u) {
  final base = (0.55 * u).clamp(0.9, 2.2);
  final groups = <int, List<Offset>>{};
  var s = carving.bounds.left;
  for (final loop in carving.rim) {
    for (final (q, _) in loop) {
      s += 0.6;
      var r =
          base *
          (0.55 + 0.45 * _smooth(40, 86, q.dy)) *
          (1 + 0.6 * _smooth(79, 86, q.dy) + (carving.channel?.call(q) ?? 0)) *
          (1 + 0.14 * math.sin(s * 0.83) + 0.07 * math.sin(s * 2.3 + 1.1));
      r = math.min(
        r,
        math.min(
          math.min(q.dx - 4.3, 95.7 - q.dx),
          math.min(q.dy - 4.3, 95.7 - q.dy),
        ),
      );
      if (r <= 0) continue;
      groups.putIfAbsent((r / 0.1).round(), () => []).add(q);
    }
  }
  c.saveLayer(
    carving.bounds.inflate(12),
    Paint()..color = const Color(0xA6000000),
  );
  final dot =
      Paint()
        ..isAntiAlias = true
        ..strokeCap = StrokeCap.round
        ..color = _tint;
  for (final MapEntry(key: r, value: pts) in groups.entries) {
    c.drawPoints(PointMode.points, pts, dot..strokeWidth = r * 0.2);
  }
  c.drawPath(carving.silhouette, Paint()..color = _tint);
  c.restore();
}

// ---------------------------------------------------------------- board

/// The board, [side] device pixels square: one plank, inked on the dark
/// squares so its grain prints, pressed blind into the tinted light squares.
/// Baked once per size.
void paintWoodcutBoard(Canvas canvas, double side) {
  final sq = side / 8;
  final full = Rect.fromLTWH(0, 0, side, side);
  final dark = Path();
  final light = Path();
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
      // a1 (file 0, rank 0) is dark.
      ((file + rank).isEven ? dark : light).addRect(r);
    }
  }
  final rings = _rings(side);
  final bands =
      [for (final ring in rings) _band(ring, side)].whereType<_Ring>().toList();

  // 1. The tint block over the whole sheet.
  canvas.drawRect(full, Paint()..color = _tint);

  // 2. Karazuri: the plank pressed into the light squares without ink. A
  // band of latewood stands proud and dents the sheet: shade on the dent's
  // upper-left wall, light on its lower-right lip.
  final blind = _smooth(12, 44, sq);
  if (blind > 0) {
    final e = math.max(0.7, sq * 0.007);
    final shade = Paint()..color = _sumi.withValues(alpha: 0.045 * blind);
    final lip =
        Paint()
          ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.12 * blind);
    canvas.save();
    canvas.clipPath(light);
    for (final ring in bands) {
      canvas.drawPath(ring.core, shade);
      canvas.drawPath(ring.core.shift(Offset(e, e)), lip);
    }
    canvas.restore();
  }

  // 3. Mokume-zuri: the dark squares inked. Earlywood, worn low, takes a
  // thin tone; latewood prints dense and crisp. On a small board the printer
  // charges the block thinner across the grain but a little deeper over all,
  // so the grain stays a quiet stripe behind the pieces rather than a zebra
  // and the inked squares still stand well apart from the tint.
  final fade = _smooth(22, 60, sq);
  final earlyInk = Color.lerp(_early, _late, 0.5 * (1 - fade))!;
  final lateInk = Color.lerp(Color.lerp(_early, _late, 0.8)!, _late, fade)!;
  canvas.save();
  canvas.clipPath(dark);
  canvas.drawRect(full, Paint()..color = earlyInk);
  final turn =
      Paint()
        ..isAntiAlias = true
        ..color = Color.lerp(earlyInk, lateInk, _turn)!;
  for (final ring in bands) {
    canvas.drawPath(ring.half, turn);
  }
  final late =
      Paint()
        ..isAntiAlias = true
        ..color = lateInk;
  for (final ring in bands) {
    canvas.drawPath(ring.core, late);
  }
  // Each square inked to the same depth: where a square's run of grain
  // would print lighter or darker than the plank as a whole, the printer
  // charges that square of the block a touch more or less.
  {
    const n = 24;
    final jitter = math.Random(77);
    final early = _luma(earlyInk);
    final lateLuma = _luma(lateInk);
    final sheet = _luma(_sheet);
    double tone(double ink) => early + (lateLuma - early) * ink;
    final means = <(Rect, double)>[];
    var total = 0.0;
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        if ((file + rank).isOdd) continue;
        final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
        var sum = 0.0;
        for (var i = 0; i < n; i++) {
          for (var j = 0; j < n; j++) {
            final x = r.left + r.width * (i + jitter.nextDouble()) / n;
            final y = r.top + r.height * (j + jitter.nextDouble()) / n;
            final (u, v) = _fromBoard(x, y, side);
            final t = tone(_inkAt(rings, u, v));
            sum += t + _barenShift(x / side, y / side, t);
          }
        }
        means.add((r, sum / (n * n)));
        total += sum / (n * n);
      }
    }
    final target = total / means.length;
    for (final (r, m) in means) {
      final darker = m > target;
      final alpha =
          darker
              ? (target - m) / (_luma(_late) - m)
              : (target - m) / (sheet - m);
      if (alpha <= 0.002) continue;
      canvas.drawRect(
        r,
        Paint()..color = (darker ? _late : _sheet).withValues(alpha: alpha),
      );
    }
  }
  final salt = _smooth(16, 56, sq);
  if (salt > 0) {
    canvas.drawRect(
      full,
      Paint()
        ..shader = ImageShader(
          _Tiles.salt,
          TileMode.repeated,
          TileMode.repeated,
          _identity,
        )
        ..color = Color.fromRGBO(0, 0, 0, salt),
    );
  }
  canvas.restore();

  // 4. The baren never presses evenly: one slow mottle over the whole
  // plank, a little more ink here, a little less there.
  canvas.drawImageRect(
    _Tiles.mottle,
    const Rect.fromLTWH(0.5, 0.5, 5, 5),
    full,
    Paint()..filterQuality = FilterQuality.medium,
  );

  // 5. The inked squares' edges: ink pools against the knife's edge of a
  // relief, heaviest where the baren pushed it, broken where it did not;
  // and here and there an edge starved of ink.
  if (sq >= 26) {
    final rng = math.Random(907);
    final pool = Path();
    final starve = <Rect>[];
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        if ((file + rank).isOdd) continue;
        final r = Rect.fromLTWH(file * sq, (7 - rank) * sq, sq, sq);
        // Right, bottom, top, left: the baren travelled down and right.
        const weight = [1.0, 0.85, 0.35, 0.3];
        for (var edge = 0; edge < 4; edge++) {
          var t = rng.nextDouble() * 0.3;
          while (t < 0.95) {
            final len = 0.15 + rng.nextDouble() * 0.5;
            final end = math.min(0.98, t + len);
            if (rng.nextDouble() < 0.35 + 0.5 * weight[edge]) {
              final w = (0.5 + rng.nextDouble()) * weight[edge];
              pool.addPolygon(_edgeSliver(r, edge, t, end, w), true);
            }
            t = end + 0.04 + rng.nextDouble() * 0.2;
          }
        }
        if (rng.nextDouble() < 0.16) {
          final edge = rng.nextBool() ? 2 : 3;
          final d = sq * (0.07 + rng.nextDouble() * 0.05);
          starve.add(
            edge == 2
                ? Rect.fromLTWH(r.left, r.top, r.width, d)
                : Rect.fromLTWH(r.left, r.top, d, r.height),
          );
        }
      }
    }
    canvas.drawPath(pool, Paint()..color = _sumi.withValues(alpha: 0.32));
    // Starved: the sheet shows through in specks, thickest at the edge.
    for (final r in starve) {
      final top = r.width > r.height;
      for (var k = 0; k < 3; k++) {
        final f = 1 - k / 3;
        final band =
            top
                ? Rect.fromLTWH(r.left, r.top, r.width, r.height * f)
                : Rect.fromLTWH(r.left, r.top, r.width * f, r.height);
        final m =
            Float64List.fromList(_identity)
              ..[12] = 37.0 * (k + 1)
              ..[13] = 53.0 * (k + 1);
        canvas.drawRect(
          band,
          Paint()
            ..shader = ImageShader(
              _Tiles.salt,
              TileMode.repeated,
              TileMode.repeated,
              m,
            ),
        );
      }
    }
  }

  // 6. The sheet's own kozo fibres and the flecks of old ink it was
  // repulped from: plain in the tinted squares, mostly buried under the
  // inked ones.
  final tooth = _smooth(18, 60, sq);
  if (tooth > 0) {
    for (final (squares, strength) in [(light, tooth), (dark, 0.4 * tooth)]) {
      canvas.save();
      canvas.clipPath(squares);
      canvas.drawRect(
        full,
        Paint()
          ..shader = ImageShader(
            _Tiles.fibre,
            TileMode.repeated,
            TileMode.repeated,
            _identity,
          )
          ..color = Color.fromRGBO(0, 0, 0, strength),
      );
      canvas.restore();
    }
  }
}

/// A sliver of pooled ink along [edge] of [r] (0 right, 1 bottom, 2 top,
/// 3 left) from [t0] to [t1] of its length, [w] pixels at its widest.
List<Offset> _edgeSliver(Rect r, int edge, double t0, double t1, double w) {
  final pts = <Offset>[];
  const n = 8;
  Offset on(double t, double d) => switch (edge) {
    0 => Offset(r.right - d, r.top + r.height * t),
    1 => Offset(r.left + r.width * t, r.bottom - d),
    2 => Offset(r.left + r.width * t, r.top + d),
    _ => Offset(r.left + d, r.top + r.height * t),
  };
  for (var i = 0; i <= n; i++) {
    pts.add(on(t0 + (t1 - t0) * i / n, 0));
  }
  for (var i = n; i >= 0; i--) {
    final f = math.sin(math.pi * i / n);
    pts.add(on(t0 + (t1 - t0) * i / n, w * math.pow(f, 0.6)));
  }
  return pts;
}

final Float64List _identity = Float64List.fromList([
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

// ---------------------------------------------------------------- the plank

/// Across-grain position of the log's pith: just below the board's bottom
/// edge, so the rings rise from rank one in arches and run on up the board
/// as long, slowly sloping lines.
const double _pith = 1.06;

/// How deep under the face the pith runs, along the plank: shallowest under
/// the b-file, so the arches peak there, off to one side and low.
double _depth(double u) =>
    0.03 +
    0.7 * (u - 0.2) * (u - 0.2) +
    0.01 * math.sin(2 * math.pi * 1.7 * u + 0.5);

/// The grain's slow wander across the plank.
double _wander(double u, double v) =>
    0.008 * math.sin(2 * math.pi * (0.9 * u + 0.6 * v) + 1.1) +
    0.004 * math.sin(2 * math.pi * (2.3 * u - 0.5 * v) + 2.3) +
    0.002 * math.sin(2 * math.pi * (5.1 * u + 1.3 * v) + 0.7);

/// The plank lies a little askew on the board, so no ring runs along a rank.
const double _slant = -0.045;

/// Plank (u along the grain, v across it) to board pixels.
Offset _toBoard(double u, double v, double side) {
  final du = u - 0.5;
  final dv = v + _wander(u, v) - 0.5;
  return Offset(
    (0.5 + du * math.cos(_slant) - dv * math.sin(_slant)) * side,
    (0.5 + du * math.sin(_slant) + dv * math.cos(_slant)) * side,
  );
}

/// Board pixels back to the plank.
(double, double) _fromBoard(double x, double y, double side) {
  final px = x / side - 0.5;
  final py = y / side - 0.5;
  final u = px * math.cos(_slant) + py * math.sin(_slant) + 0.5;
  final w = -px * math.sin(_slant) + py * math.cos(_slant) + 0.5;
  var v = w;
  for (var i = 0; i < 4; i++) {
    v = w - _wander(u, v);
  }
  return (u, v);
}

/// One growth ring of the log: its latewood lies between [rIn] and [rOut].
/// Each ring wanders a little on its own, and its latewood swells, pinches
/// and now and then breaks along its length, as a ridge of the block takes
/// the ink unevenly.
final class _Growth {
  _Growth(this.rIn, this.rOut, math.Random rng)
    : _wa = 0.0012 + 0.0026 * rng.nextDouble(),
      _wf = 1.1 + 2.4 * rng.nextDouble(),
      _wp = rng.nextDouble() * 2 * math.pi,
      _f1 = 1.3 + 2.2 * rng.nextDouble(),
      _p1 = rng.nextDouble() * 2 * math.pi,
      _f2 = 4.5 + 5.0 * rng.nextDouble(),
      _p2 = rng.nextDouble() * 2 * math.pi,
      _f3 = 0.8 + 1.6 * rng.nextDouble(),
      _p3 = rng.nextDouble() * 2 * math.pi,
      half = 0.4 + 0.3 * rng.nextDouble();

  final double rIn;
  final double rOut;
  final double _wa, _wf, _wp, _f1, _p1, _f2, _p2, _f3, _p3;

  /// The wood turning from early to late beside the latewood, as a share
  /// of its width.
  final double half;

  double swell(double u) =>
      (0.68 +
          0.24 * math.sin(2 * math.pi * _f1 * u + _p1) +
          0.12 * math.sin(2 * math.pi * _f2 * u + _p2)) *
      // Here and there the ridge never touched the paper.
      _smooth(0.985, 0.94, math.sin(2 * math.pi * _f3 * u + _p3));

  /// Where the face cuts the latewood at [u]: its edge nearest the bark and
  /// its full width across the plank, or null where the ring never reaches
  /// the face.
  (double, double)? at(double u) {
    final d = _depth(u);
    if (d >= rOut) return null;
    final vo = _pith - math.sqrt(rOut * rOut - d * d);
    var t = _pith - math.sqrt(math.max(0, rIn * rIn - d * d)) - vo;
    // At an arch's tip the face only grazes the ring: never let the
    // latewood there print as a slab.
    if (d >= rIn) t = math.min(t, 3 * (rOut - rIn));
    return (vo + _wa * math.sin(2 * math.pi * _wf * u + _wp), t);
  }
}

/// The log's rings, pith outward, spaced for a board of [side] pixels.
List<_Growth> _rings(double side) {
  final rng = math.Random(1871);
  // Real spacing on a big board; never under ~4.6 px, so a feed-card board
  // still prints grain rather than a grey.
  final step = math.max(0.0105, 4.6 / side);
  final out = <_Growth>[];
  var r = 0.05;
  var good = true;
  while (r < 1.32) {
    // Good years and lean years come in runs.
    if (rng.nextDouble() < (good ? 0.14 : 0.2)) good = !good;
    final growth =
        good ? 1.3 + 0.6 * rng.nextDouble() : 0.45 + 0.25 * rng.nextDouble();
    final gap = step * growth;
    // The latewood is a steady share of each ring, so a run of lean years
    // prints finer, never darker.
    final late = gap * (0.36 + 0.14 * rng.nextDouble());
    out.add(_Growth(r + gap - late, r + gap, rng));
    r += gap;
  }
  return out;
}

/// One growth ring as the face cuts it, in board pixels: [core] is its
/// latewood, printing solid; [half] the wood turning from early to late
/// beside it, printing half dense.
typedef _Ring = ({Path core, Path half});

_Ring? _band(_Growth ring, double side) {
  const n = 200;
  const u0 = -0.1;
  const u1 = 1.1;
  final rOut = ring.rOut;
  double z(double u) => _depth(u);
  final us = [for (var i = 0; i <= n; i++) u0 + (u1 - u0) * i / n];
  final core = Path();
  final half = Path();
  var any = false;
  var i = 0;
  while (i <= n) {
    if (z(us[i]) >= rOut) {
      i++;
      continue;
    }
    final run = <double>[];
    if (i > 0) {
      // Where the ring leaves the face.
      var lo = us[i - 1];
      var hi = us[i];
      for (var k = 0; k < 18; k++) {
        final mid = (lo + hi) / 2;
        if (z(mid) >= rOut) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      run.add(hi);
    }
    while (i <= n && z(us[i]) < rOut) {
      run.add(us[i]);
      i++;
    }
    if (i <= n) {
      var lo = us[i - 1];
      var hi = us[i];
      for (var k = 0; k < 18; k++) {
        final mid = (lo + hi) / 2;
        if (z(mid) < rOut) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      run.add(lo);
    }
    if (run.length < 2) continue;
    final outer = <Offset>[];
    final inner = <Offset>[];
    final turn = <Offset>[];
    var onBoard = false;
    for (final u in run) {
      final (vo, t) = ring.at(u) ?? (_pith, 0.0);
      final m = ring.swell(u);
      if (vo < 1.02) onBoard = true;
      outer.add(_toBoard(u, vo, side));
      inner.add(_toBoard(u, vo + t * m, side));
      turn.add(_toBoard(u, vo + t * m * (1 + ring.half), side));
    }
    if (!onBoard) continue;
    core.addPolygon([...outer, ...inner.reversed], true);
    half.addPolygon([...inner, ...turn.reversed], true);
    any = true;
  }
  return any ? (core: core, half: half) : null;
}

/// How much ink the plank prints at (u, v): 1 on latewood, part on the
/// wood turning to it, 0 on earlywood.
double _inkAt(List<_Growth> rings, double u, double v) {
  final d = _depth(u);
  final r = math.sqrt((_pith - v) * (_pith - v) + d * d);
  var lo = 0;
  var hi = rings.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (rings[mid].rOut < r) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo >= rings.length) return 0;
  final ring = rings[lo];
  final at = ring.at(u);
  if (at == null) return 0;
  final (vo, t) = at;
  final m = ring.swell(u);
  final dv = v - vo;
  if (dv < 0) return 0;
  if (dv < t * m) return 1;
  if (dv < t * m * (1 + ring.half)) return _turn;
  return 0;
}

/// How far the wood turning to latewood prints toward it.
const double _turn = 0.42;

// ---------------------------------------------------------------- textures

/// The baren's pressure over the board, six by six: -1 a little less ink,
/// 1 a little more.
final List<double> _baren = () {
  final rng = math.Random(613);
  return [for (var i = 0; i < 36; i++) rng.nextDouble() * 2 - 1];
}();

/// How far the baren's mottle moves a tone [y] (0..255) at board fraction
/// ([x], [z]): the stretched 6 x 6 image, sampled as the GPU samples it.
double _barenShift(double x, double z, double y) {
  double shift(int i, int j) {
    final v = _baren[j.clamp(0, 5) * 6 + i.clamp(0, 5)];
    return v > 0
        ? 0.035 * v * (_luma(_sumi) - y)
        : -0.04 * v * (_luma(_sheet) - y);
  }

  final tx = 5 * x;
  final ty = 5 * z;
  final i = tx.floor();
  final j = ty.floor();
  final fx = tx - i;
  final fy = ty - j;
  final top = shift(i, j) * (1 - fx) + shift(i + 1, j) * fx;
  final bottom = shift(i, j + 1) * (1 - fx) + shift(i + 1, j + 1) * fx;
  return top * (1 - fy) + bottom * fy;
}

/// Small textures, built once. Their marks are physical (device pixels), so
/// a small board has the same tooth as a large one.
abstract final class _Tiles {
  static Image? _salt;
  static Image? _fibre;
  static Image? _mottle;

  /// Ink that did not quite take: paper specks and streaks along the grain.
  static Image get salt =>
      _salt ??= _build(128, 29, (c, rng, put) {
        final p = Paint()..isAntiAlias = true;
        for (var i = 0; i < 230; i++) {
          final o = Offset(rng.nextDouble() * 128, rng.nextDouble() * 128);
          final r = 0.35 + rng.nextDouble() * 0.6;
          p.color = _sheet.withValues(alpha: 0.16 + rng.nextDouble() * 0.32);
          put(o, 2, (at) => c.drawCircle(at, r, p));
        }
        final s =
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 150; i++) {
          final o = Offset(rng.nextDouble() * 128, rng.nextDouble() * 128);
          final a = -0.045 + (rng.nextDouble() - 0.5) * 0.06;
          final d =
              Offset(math.cos(a), math.sin(a)) * (3 + rng.nextDouble() * 11);
          s
            ..strokeWidth = 0.5 + rng.nextDouble() * 0.7
            ..color =
                rng.nextBool()
                    ? _sheet.withValues(alpha: 0.05 + rng.nextDouble() * 0.07)
                    : _sumi.withValues(alpha: 0.08 + rng.nextDouble() * 0.1);
          put(o, 16, (at) => c.drawLine(at, at + d, s));
        }
      });

  /// Kozo fibres in the sheet and flecks of the old ink it was made from.
  static Image get fibre =>
      _fibre ??= _build(192, 41, (c, rng, put) {
        final s =
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round;
        // A fibre is long and soft and wanders: two bends, the pale ones
        // only a breath brighter than the sheet they lie in.
        for (var i = 0; i < 140; i++) {
          final o = Offset(rng.nextDouble() * 192, rng.nextDouble() * 192);
          final a = rng.nextDouble() * math.pi * 2;
          final d =
              Offset(math.cos(a), math.sin(a)) * (12 + rng.nextDouble() * 22);
          final side = Offset(-d.dy, d.dx);
          final b1 = side * ((rng.nextDouble() - 0.5) * 0.6);
          final b2 = side * ((rng.nextDouble() - 0.5) * 0.6);
          s
            ..strokeWidth = 0.5 + rng.nextDouble() * 0.6
            ..color =
                rng.nextDouble() < 0.62
                    ? const Color(
                      0xFFDDDED3,
                    ).withValues(alpha: 0.035 + rng.nextDouble() * 0.035)
                    : _sumi.withValues(alpha: 0.04 + rng.nextDouble() * 0.04);
          put(o, 36, (at) {
            final c1 = at + d / 3 + b1;
            final c2 = at + d * (2 / 3) + b2;
            final end = at + d;
            c.drawPath(
              Path()
                ..moveTo(at.dx, at.dy)
                ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy),
              s,
            );
          });
        }
        final f = Paint()..isAntiAlias = true;
        for (var i = 0; i < 34; i++) {
          final o = Offset(rng.nextDouble() * 192, rng.nextDouble() * 192);
          final r = 0.35 + rng.nextDouble() * 0.6;
          f.color = _sumi.withValues(alpha: 0.24 + rng.nextDouble() * 0.24);
          put(
            o,
            2,
            (at) => c.drawOval(
              Rect.fromCenter(center: at, width: r * 2.6, height: r * 1.6),
              f,
            ),
          );
        }
      });

  /// The baren's mottle: six by six cells of a little more or a little less
  /// ink, drawn stretched over the board so it is one slow swell.
  static Image get mottle {
    assert(_baren.length == 36);
    final cached = _mottle;
    if (cached != null) return cached;
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 6; x++) {
        final v = _baren[y * 6 + x];
        c.drawRect(
          Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
          Paint()
            ..color =
                v > 0
                    ? _sumi.withValues(alpha: 0.035 * v)
                    : _sheet.withValues(alpha: -0.04 * v),
        );
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(6, 6);
    picture.dispose();
    return _mottle = image;
  }

  /// Records a [size] tile; `put(o, reach, draw)` draws a mark at [o] and at
  /// each wrapped copy within [reach] of an edge, so the tile has no seam.
  static Image _build(
    int size,
    int seed,
    void Function(
      Canvas c,
      math.Random rng,
      void Function(Offset o, double reach, void Function(Offset at) draw) put,
    )
    paint,
  ) {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final s = size.toDouble();
    void put(Offset o, double reach, void Function(Offset at) draw) {
      for (final dx in const [-1.0, 0.0, 1.0]) {
        for (final dy in const [-1.0, 0.0, 1.0]) {
          final at = o + Offset(dx * s, dy * s);
          if (at.dx < -reach || at.dx > s + reach) continue;
          if (at.dy < -reach || at.dy > s + reach) continue;
          draw(at);
        }
      }
    }

    paint(c, math.Random(seed), put);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size, size);
    picture.dispose();
    return image;
  }
}
