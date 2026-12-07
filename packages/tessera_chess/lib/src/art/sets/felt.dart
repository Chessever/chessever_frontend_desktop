// Felt: stuffed wool-felt appliqué.
//
// Every piece is a small stuffed felt toy, and its shape comes from how a
// toy like that is made. Each part is cut with scissors from thick felt,
// stuffed, and closed with a running stitch a few millimetres in from its
// cut edge, then sewn onto a second, larger piece of felt in a contrasting
// wool. That backing shows as a hand-cut margin all round the piece: it is
// the edge a club player reads a piece by, down to 20 device pixels.
//
// Where a toy needs a neck, thread is wound round the stuffed felt until it
// pinches (the pawn, the bishop). Where it needs courses, it is quilted: a
// stitched row pulls the stuffing down, the felt puffs between rows and the
// outline dips where each row meets it (the rook's tower, the king's cap).
// Heads, finials and the queen's jewels are wet-felted balls. Trims are a
// second felt sewn on along their foot: the battlements, the crowns, the
// knight's mane, which is a strip snipped into a fringe. The bishop's mitre
// is slit and bound like a buttonhole; the knight's eye is a French knot.
//
// White pieces are undyed wool on walnut felt, sewn with charcoal thread.
// Black pieces are charcoal on heather grey, sewn with undyed thread.
//
// The board is a tied quilt: sixty-four squares of oatmeal and damson felt
// pieced over wadding, each square pillowing between its seams, and the
// quilt tied with undyed wool at every corner where four squares meet.
//
// Pieces live in the 0..100 box, base at y = 86.8, light from the upper left.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

// ---------------------------------------------------------------- the set

/// Stuffed felt pieces. Felt grips felt, so a piece is pushed along the
/// quilt and rocks on its base; being stuffed, it gives a little as it is
/// set down; a captured piece is sat on and goes flat; a promoted pawn is
/// unpicked and the new piece stitched in its place.
final TesseraPieceSet feltPieces = TesseraPieceSet.custom(
  id: 'felt',
  painter: paintFeltPiece,
  motion: const TesseraMotion(
    // Felt grips felt: pushed along the quilt, it rocks back on its base as
    // it starts and forward as it stops.
    flight: TesseraFlight.drag,
    // Stuffed, it gives a little as it is set down.
    landing: TesseraLanding.squash,
    // The attacker sits on it and it goes flat.
    capture: TesseraCapture.flatten,
    promotion: TesseraPromotion.unstitch,
    tempo: 1.05,
  ),
  sounds: const TesseraSoundSet.builtIn('felt'),
);

/// A tied quilt of oatmeal and damson felt. Marks are dyes, not washes:
/// the last move is dyed in a deep gorse gold, the colour gorse gives
/// wool in a strong pot, and the selection a step further in a duller
/// bath. The gold darkens oatmeal to honey and lifts the damson to a warm
/// tan, so the mark changes brightness on both felts (about 1.4:1 each),
/// not just hue. The dye is strong and the damson warm, so the origin, at
/// a lighter strength, is the same gold fainter rather than a brown stain.
/// Neither last-move square lands on the brightness of a piece's backing
/// felt (about 1.3:1 either way), so a moved piece keeps its cut edge.
/// Check is madder; arrows are madder, woad, walnut and undyed wool.
const TesseraBoardTheme feltBoard = TesseraBoardTheme(
  id: 'felt',
  light: _Wool.oatmeal,
  dark: _Wool.plum,
  paintSurface: paintFeltBoard,
  lastMove: Color(0x8C99781E),
  selected: Color(0xB39A7A30),
  destination: Color(0x571C1A16),
  premove: Color(0x521C1A16),
  check: Color(0xFFA33F2B),
  veil: Color(0x471C1A16),
  arrows: [
    Color(0xD9A8432E),
    Color(0xD93C5F73),
    Color(0xD95E4532),
    Color(0xD9EDE6D6),
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Wool {
  /// The quilt's two felts: a grey heathered oatmeal and a damson plum,
  /// dyed warm and dull the way wool takes damson skins, nearer an
  /// aubergine brown than a violet.
  static const oatmeal = Color(0xFFB8AE98);
  static const plum = Color(0xFF5C4249);

  /// The undyed wool the quilt is tied with, gone a little grey with
  /// handling, so the ties sit in the quilt instead of shining off it.
  static const yarn = Color(0xFFCFC6B1);
}

/// One colourway of piece felt: the three felts, the thread, and how light
/// falls on them.
final class _Felt {
  const _Felt({
    required this.body,
    required this.trim,
    required this.backing,
    required this.backFuzz,
    required this.thread,
    required this.threadShade,
    required this.twist,
    required this.puffLit,
    required this.puffShade,
    required this.crease,
    required this.wallLit,
    required this.wallShade,
    required this.backWallLit,
    required this.backWallShade,
    required this.cast,
    required this.under,
    required this.setBack,
    required this.slit,
    required this.hole,
    required this.napLit,
    required this.napDark,
    required this.backNapLit,
    required this.backNapDark,
    required this.ballLit,
    required this.ballShade,
  });

  /// The piece's felt, the trim felt sewn over it, and the backing felt it
  /// is sewn onto.
  final Color body;
  final Color trim;
  final Color backing;

  /// The loose fibres at the backing's cut edge: never lighter than the
  /// backing, so the edge reads as hairs, not a halo.
  final Color backFuzz;

  final Color thread;
  final Color threadShade;

  /// The ply of the thread: fine diagonal ridges across each stitch.
  final Color twist;

  /// The stuffing: broad and low, felt has no specular.
  final Color puffLit;
  final Color puffShade;

  /// The valley a quilting row pulls into the stuffing.
  final Color crease;

  /// The cut wall of the felt: a soft matte band, not a bevel.
  final Color wallLit;
  final Color wallShade;
  final Color backWallLit;
  final Color backWallShade;

  /// Shadow the piece casts on the quilt.
  final Color cast;

  /// Shadow a layer casts on the felt under it.
  final Color under;

  /// Felt set back behind a layer sewn over it, deeper in that layer's
  /// shade than the felt right under its edge.
  final Color setBack;

  /// The inside of the bishop's slit: the piece's own felt in deep shade.
  final Color slit;

  /// Where a needle went into the felt.
  final Color hole;

  final Color napLit;
  final Color napDark;
  final Color backNapLit;
  final Color backNapDark;
  final Color ballLit;
  final Color ballShade;

  /// Undyed merino on walnut felt, sewn with charcoal thread. The walnut
  /// sits between the two quilt felts (about 1.9:1 on each) and between
  /// the two gold-dyed squares, so the cut rim shows on all four.
  static const chalk = _Felt(
    body: Color(0xFFEAE2D2),
    trim: Color(0xFFD6CAB2),
    backing: Color(0xFF917956),
    backFuzz: Color(0xFF806A4C),
    thread: Color(0xFF62574D),
    threadShade: Color(0x3D2E2216),
    twist: Color(0x47FFFFFF),
    puffLit: Color(0x29FFFFFF),
    puffShade: Color(0x30574330),
    crease: Color(0x47574330),
    wallLit: Color(0x33FFFFFF),
    wallShade: Color(0x38574330),
    backWallLit: Color(0x1FFFEBD0),
    backWallShade: Color(0x4D23180C),
    cast: Color(0x5C1E160E),
    under: Color(0x4D33261A),
    setBack: Color(0x66704F2E),
    slit: Color(0xFF85796A),
    hole: Color(0x47574330),
    napLit: Color(0x1CFFFFFF),
    napDark: Color(0x0A6B5A44),
    backNapLit: Color(0x17FFF0DA),
    backNapDark: Color(0x0F1E140A),
    ballLit: Color(0x33FFFFFF),
    ballShade: Color(0x3D574330),
  );

  /// Charcoal felt on heather grey, sewn with undyed thread. The grey is
  /// dark enough to stand off oatmeal and damson alike (about 1.9:1 on
  /// oatmeal, 2:1 on damson).
  static const coal = _Felt(
    body: Color(0xFF34312D),
    trim: Color(0xFF48433D),
    backing: Color(0xFF807B73),
    backFuzz: Color(0xFF6D6962),
    thread: Color(0xFFC2B9A8),
    threadShade: Color(0x8C000000),
    twist: Color(0x2E2A2116),
    puffLit: Color(0x17E0D6C6),
    puffShade: Color(0x47000000),
    crease: Color(0x66000000),
    wallLit: Color(0x17E0D6C6),
    wallShade: Color(0x52000000),
    backWallLit: Color(0x24FFFFFF),
    backWallShade: Color(0x47201C18),
    cast: Color(0x661A140E),
    under: Color(0x80000000),
    setBack: Color(0xA0000000),
    slit: Color(0xFF151311),
    hole: Color(0x52000000),
    napLit: Color(0x14DDD4C6),
    napDark: Color(0x14000000),
    backNapLit: Color(0x17FFFFFF),
    backNapDark: Color(0x0F000000),
    ballLit: Color(0x1FE0D6C6),
    ballShade: Color(0x52000000),
  );
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Color _tone(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

Offset _turn(Offset v, double ang) => Offset(
  v.dx * math.cos(ang) - v.dy * math.sin(ang),
  v.dx * math.sin(ang) + v.dy * math.cos(ang),
);

// ---------------------------------------------------------------- geometry

Offset _cubicAt(Offset a, Offset b, Offset c, Offset d, double t) {
  final s = 1 - t;
  return a * (s * s * s) +
      b * (3 * s * s * t) +
      c * (3 * s * t * t) +
      d * (t * t * t);
}

/// A felt outline as the scissors cut it: straight runs and curves, each
/// corner softened, because thick felt never holds a sharp point.
final class _Cutter {
  _Cutter(double x, double y, [double r = 1.6]) {
    to(x, y, r);
  }

  final List<Offset> _p = [];
  final List<double> _r = [];

  void to(double x, double y, [double r = 1.6]) {
    _p.add(Offset(x, y));
    _r.add(r);
  }

  void curve(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y, {
    double r = 0,
    int n = 14,
  }) {
    final a = _p.last;
    final b = Offset(x1, y1);
    final c = Offset(x2, y2);
    final d = Offset(x, y);
    for (var i = 1; i < n; i++) {
      _p.add(_cubicAt(a, b, c, d, i / n));
      _r.add(0);
    }
    to(x, y, r);
  }

  List<Offset> cut() {
    final out = <Offset>[];
    final n = _p.length;
    for (var i = 0; i < n; i++) {
      final v = _p[i];
      final prev = _p[(i - 1 + n) % n];
      final next = _p[(i + 1) % n];
      final din = (v - prev).distance;
      final dout = (next - v).distance;
      if (_r[i] <= 0 || din < 1e-6 || dout < 1e-6) {
        out.add(v);
        continue;
      }
      final rr = math.min(_r[i], math.min(din, dout) * 0.5);
      final a = v + (prev - v) / din * rr;
      final b = v + (next - v) / dout * rr;
      for (var k = 0; k <= 6; k++) {
        final t = k / 6;
        out.add(Offset.lerp(Offset.lerp(a, v, t)!, Offset.lerp(v, b, t)!, t)!);
      }
    }
    return _clean(out);
  }
}

/// Drops repeated points so every edge has a direction.
List<Offset> _clean(List<Offset> pts) {
  final clean = <Offset>[];
  for (final p in pts) {
    if (clean.isEmpty || (p - clean.last).distance > 1e-3) clean.add(p);
  }
  if (clean.length > 2 && (clean.first - clean.last).distance < 1e-3) {
    clean.removeLast();
  }
  return clean;
}

List<Offset> _disc(double cx, double cy, double r) {
  final n = math.max(28, (r * 6).round());
  return [
    for (var i = 0; i < n; i++)
      Offset(
        cx + r * math.cos(2 * math.pi * i / n - math.pi / 2),
        cy + r * math.sin(2 * math.pi * i / n - math.pi / 2),
      ),
  ];
}

Offset _catmull(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  return (p1 * 2 +
          (p2 - p0) * t +
          (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
          (-p0 + p1 * 3 - p2 * 3 + p3) * t3) *
      0.5;
}

/// An open Catmull-Rom curve through [g].
List<Offset> _spline(List<Offset> g, [int per = 8]) {
  final out = <Offset>[];
  for (var i = 0; i < g.length - 1; i++) {
    final p0 = g[math.max(0, i - 1)];
    final p1 = g[i];
    final p2 = g[i + 1];
    final p3 = g[math.min(g.length - 1, i + 2)];
    for (var k = 0; k < per; k++) {
      out.add(_catmull(p0, p1, p2, p3, k / per));
    }
  }
  out.add(g.last);
  return out;
}

/// A closed Catmull-Rom curve through [g].
List<Offset> _loop(List<Offset> g, [int per = 6]) {
  final n = g.length;
  return _clean([
    for (var i = 0; i < n; i++)
      for (var k = 0; k < per; k++)
        _catmull(
          g[(i - 1 + n) % n],
          g[i],
          g[(i + 1) % n],
          g[(i + 2) % n],
          k / per,
        ),
  ]);
}

/// A stuffed outline symmetric about x = 50. [right] runs from the top of
/// the axis down the right flank to the foot of the axis, starting and
/// ending with a level run so the two halves meet without a point.
List<Offset> _lathe(List<Offset> right, [int per = 8]) {
  final half = _spline(right, per);
  return _clean([
    ...half,
    for (var i = half.length - 2; i >= 1; i--)
      Offset(100 - half[i].dx, half[i].dy),
  ]);
}

/// An open polyline measured by arc length.
final class _Track {
  _Track(this.pts) {
    cum.add(0);
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + (pts[i] - pts[i - 1]).distance);
    }
  }

  final List<Offset> pts;
  final List<double> cum = [];
  double get length => cum.last;

  int _seg(double s) {
    var lo = 0;
    var hi = cum.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (cum[mid] <= s) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Offset at(double s) {
    final c = s.clamp(0.0, length);
    final lo = _seg(c);
    final seg = cum[lo + 1] - cum[lo];
    return Offset.lerp(
      pts[lo],
      pts[lo + 1],
      seg <= 0 ? 0 : (c - cum[lo]) / seg,
    )!;
  }

  Offset dir(double s) {
    final d = at(math.min(length, s + 0.6)) - at(math.max(0, s - 0.6));
    return d / math.max(d.distance, 1e-6);
  }
}

double _area(List<Offset> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[i];
    final r = p[(i + 1) % p.length];
    a += q.dx * r.dy - r.dx * q.dy;
  }
  return a / 2;
}

/// Per-vertex inward normals of a closed outline (bisectors, miter-scaled).
List<Offset> _inward(List<Offset> p) {
  final n = p.length;
  final s = _area(p) > 0 ? 1.0 : -1.0;
  Offset normal(Offset a, Offset b) {
    final e = b - a;
    return Offset(-e.dy, e.dx) * (s / e.distance);
  }

  final out = <Offset>[];
  for (var i = 0; i < n; i++) {
    final n1 = normal(p[(i - 1 + n) % n], p[i]);
    final n2 = normal(p[i], p[(i + 1) % n]);
    final m = n1 + n2;
    final ml = m.distance;
    final dir = ml < 1e-6 ? n1 : m / ml;
    final cos = dir.dx * n1.dx + dir.dy * n1.dy;
    out.add(dir / math.max(cos, 0.45));
  }
  return out;
}

/// The outline moved [d] units inward: where the running stitch goes.
List<Offset> _inset(List<Offset> p, double d) {
  final normals = _inward(p);
  return _untangle([for (var i = 0; i < p.length; i++) p[i] + normals[i] * d]);
}

/// How far a hand-cut backing stands out at [p]: never quite even.
double _hand(Offset p) =>
    1 + 0.07 * math.sin(p.dx * 0.29 + 1.3) * math.cos(p.dy * 0.23 + 0.4);

/// The outline grown [m] units outward, by a hand that wavers a little.
List<Offset> _grow(List<Offset> p, double m) {
  final normals = _inward(p);
  return _untangle([
    for (var i = 0; i < p.length; i++) p[i] - normals[i] * (m * _hand(p[i])),
  ]);
}

Offset? _cross(Offset a, Offset b, Offset c, Offset d) {
  final r = b - a;
  final s = d - c;
  final den = r.dx * s.dy - r.dy * s.dx;
  if (den.abs() < 1e-9) return null;
  final q = c - a;
  final t = (q.dx * s.dy - q.dy * s.dx) / den;
  final v = (q.dx * r.dy - q.dy * r.dx) / den;
  if (t <= 0 || t >= 1 || v <= 0 || v >= 1) return null;
  return a + r * t;
}

/// Cuts the little loops an offset makes where it turns a tight corner,
/// as a sewer or a cutter would turn there.
List<Offset> _untangle(List<Offset> pts) {
  var p = pts;
  for (var guard = 0; guard < 40; guard++) {
    final n = p.length;
    List<Offset>? next;
    search:
    for (var i = 0; i < n; i++) {
      for (var k = 2; k < n - 1; k++) {
        final j = (i + k) % n;
        final x = _cross(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]);
        if (x == null) continue;
        final r = [...p.sublist(i), ...p.sublist(0, i)];
        // Keep the longer side of the crossing, drop the loop.
        next =
            k <= n - k
                ? [r[0], x, ...r.sublist(k + 1)]
                : [x, ...r.sublist(1, k + 1)];
        break search;
      }
    }
    if (next == null) return p;
    p = next;
  }
  return p;
}

Path _closed(List<Offset> p) => Path()..addPolygon(p, true);

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

/// A stitch row: a closed loop round a part, or an open line. Rows with a
/// [minPx] are left off below that many device pixels.
final class _Seam {
  const _Seam(this.points, {this.closed = false, this.minPx = 64});
  final List<Offset> points;
  final bool closed;
  final double minPx;
}

/// The longest unbroken stretch of a closed loop whose points pass [keep],
/// as an open line.
List<Offset> _run(List<Offset> loop, bool Function(Offset) keep) {
  final n = loop.length;
  var bestStart = 0;
  var bestLen = 0;
  for (var i = 0; i < n; i++) {
    if (!keep(loop[i]) || keep(loop[(i - 1 + n) % n])) continue;
    var len = 0;
    while (len < n && keep(loop[(i + len) % n])) {
      len++;
    }
    if (len > bestLen) {
      bestLen = len;
      bestStart = i;
    }
  }
  return [for (var k = 0; k < bestLen; k++) loop[(bestStart + k) % n]];
}

/// Running stitches along a seam, as (in, out) needle points, each [len]
/// long with gaps of [gap]. A closed loop gets a whole number of stitches
/// so it never ends on a stub; an open row starts and ends on a stitch.
List<(Offset, Offset)> _running(
  _Seam seam,
  double len,
  double gap,
  math.Random rng,
) {
  final track = _Track(
    seam.closed ? [...seam.points, seam.points.first] : seam.points,
  );
  final total = track.length;
  final period = len + gap;
  final out = <(Offset, Offset)>[];
  if (seam.closed) {
    final n = math.max(3, (total / period).round());
    final per = total / n;
    final l = per * len / period;
    for (var k = 0; k < n; k++) {
      // Sewn by hand: no two stitches quite the same, each up to an eighth
      // longer or shorter than the last.
      final s0 = k * per + (rng.nextDouble() - 0.5) * per * 0.08;
      final sl = l * (0.88 + rng.nextDouble() * 0.24);
      final a = (s0 % total + total) % total;
      out.add((track.at(a), track.at(math.min(total, a + sl))));
    }
  } else {
    final n = math.max(1, ((total + gap) / period).round());
    final l = n == 1 ? math.min(total, len) : (total + gap) / n - gap;
    final g = n == 1 ? 0.0 : (total - n * l) / (n - 1);
    final lead = n == 1 ? (total - l) / 2 : 0.0;
    for (var k = 0; k < n; k++) {
      final s0 = lead + k * (l + g);
      final sl = l * (0.88 + rng.nextDouble() * 0.24);
      out.add((track.at(s0), track.at(math.min(total, s0 + sl))));
    }
  }
  return out;
}

enum _Kind { body, trim, ball }

/// One piece of felt in a piece.
final class _Part {
  _Part(
    this.outline, {
    this.kind = _Kind.body,
    double inset = 2.8,
    List<_Seam>? seams,
    this.creases = const [],
    List<List<Offset>>? quilting,
    this.buttonholes = const [],
    this.recess,
    this.lift = 1,
  }) : center = null,
       radius = 0,
       seams = seams ?? [_Seam(_inset(outline, inset), closed: true)],
       quilting = quilting ?? creases,
       puff = kind == _Kind.body ? _closed(_inset(outline, inset * 0.8)) : null;

  /// A wet-felted ball: shaded round, no cut edge, no seam.
  _Part.ball(Offset c, double r)
    : outline = _disc(c.dx, c.dy, r),
      center = c,
      radius = r,
      kind = _Kind.ball,
      lift = 0.9,
      seams = const [],
      creases = const [],
      quilting = const [],
      buttonholes = const [],
      recess = null,
      puff = null;

  final List<Offset> outline;
  final _Kind kind;
  final Offset? center;
  final double radius;

  /// The stitches that close and sew the part down.
  final List<_Seam> seams;

  /// Quilting rows: stitched lines that pull the stuffing down into a
  /// valley, shaded as creases from 30 px.
  final List<List<Offset>> creases;

  /// The thread of each quilting row, sewn like [seams]. The valley runs
  /// out to the edge, but the thread stops short of the seam there, so no
  /// stitch ever meets another.
  final List<List<Offset>> quilting;

  /// Slits cut through the felt and bound round in buttonhole stitch, as
  /// (from, to) along the cut.
  final List<(Offset, Offset)> buttonholes;

  /// Where the part runs on behind a layer sewn over it, set back and in
  /// that layer's shade: the queen's body inside her crown, seen only
  /// between the points.
  final Rect? recess;

  /// How far the part stands off the felt under it, in shadow steps.
  final double lift;

  /// The stuffed region inside the stitch line.
  final Path? puff;

  late final Path path = _closed(outline);
  late final List<Offset> outward = [
    for (final n in _inward(outline)) -n / math.max(n.distance, 1e-6),
  ];

  /// The fuzz of the cut edge, in glyph units.
  late final Float32List fuzz = _fibres(
    outline,
    outward,
    outline.length * 7 + 3,
  );

  late final Path creasePath = () {
    final p = Path();
    for (final line in creases) {
      p.addPolygon(line, false);
    }
    return p;
  }();

  /// The outline grown outward, for the backing felt.
  List<Offset> grown(double m) =>
      kind == _Kind.ball
          ? _disc(center!.dx, center!.dy, radius + m * _hand(center!))
          : _grow(outline, m);

  // Lit and shaded flanks of the stuffing (geometry only, cached).
  late final (Path, Path, double) pillow = () {
    final region = puff ?? path;
    final b = region.getBounds();
    final size = math.min(b.width, b.height);
    final d = (size * 0.3).clamp(1.2, 8.0);
    return (
      _minus(region, region.shift(Offset(d, d))),
      _minus(region, region.shift(Offset(-d, -d))),
      (size * 0.26).clamp(0.9, 6.0),
    );
  }();

  // Cut walls, cached per width (atlas builds repeat sizes).
  final Map<double, (Path, Path)> _walls = {};
  (Path, Path) walls(double e) => _walls.putIfAbsent(
    e,
    () => (
      _minus(path, path.shift(Offset(e, e))),
      _minus(path, path.shift(Offset(-e, -e))),
    ),
  );
}

/// Thread wound round a stuffed neck until the felt pinches: [strands]
/// turns side by side, centred on [y], [half] wide either side of the axis.
final class _Wrap {
  const _Wrap(this.y, this.half);
  final double y;
  final double half;
  int get strands => 3;
}

/// The backing felt of a piece at one margin.
final class _Backing {
  _Backing(this.path);
  final Path path;

  /// The fuzz of the cut edge, in glyph units.
  late final Float32List fuzz = () {
    final all = <double>[];
    for (final metric in path.computeMetrics()) {
      final pts = <Offset>[];
      final normals = <Offset>[];
      final n = (metric.length / 0.5).ceil();
      for (var k = 0; k < n; k++) {
        final t = metric.getTangentForOffset(metric.length * k / n);
        if (t == null) continue;
        pts.add(t.position);
        normals.add(Offset(t.vector.dy, -t.vector.dx));
      }
      if (pts.length < 3) continue;
      // One test per contour finds which side of it is the felt.
      final probe = pts[0] + normals[0] * 0.4;
      final flip = path.contains(probe) ? -1.0 : 1.0;
      all.addAll(
        _fibres(pts, [for (final v in normals) v * flip], pts.length, 0.5),
      );
    }
    return Float32List.fromList(all);
  }();

  final Map<double, (Path, Path)> _walls = {};
  (Path, Path) walls(double e) => _walls.putIfAbsent(
    e,
    () => (
      _minus(path, path.shift(Offset(e, e))),
      _minus(path, path.shift(Offset(-e, -e))),
    ),
  );
}

final class _Piece {
  _Piece(
    this.parts, {
    this.wraps = const [],
    this.knots = const [],
    this.marks = const [],
  });
  final List<_Part> parts;
  final List<_Wrap> wraps;

  /// French knots: raised beads of thread (the knight's eye).
  final List<Offset> knots;

  /// Single embroidered stitches, from 96 px (the knight's nostril).
  final List<_Seam> marks;

  final Map<int, _Backing> _backings = {};

  /// The backing felt cut [m] units outside every part.
  _Backing backing(double m) => _backings.putIfAbsent(
    (m * 20).round(),
    () => _Backing(_union(parts.map((p) => _closed(p.grown(m))))),
  );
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

/// Where every piece sits. A stuffed foot sags a little wider just above
/// it and tucks under at the corners.
const double _base = 86.8;

/// A trim sewn on along its foot: one row of running stitch [inset] above
/// the lowest edge of [outline], where the outline is below [above].
List<_Seam> _footRow(
  List<Offset> outline,
  double above, [
  double inset = 2.5,
]) => [_Seam(_run(_inset(outline, inset), (p) => p.dy > above))];

/// The pawn is a pouch of felt stuffed and wound shut under a felt ball:
/// no collar, no plinth, just the pinch of the thread and the sag of the
/// stuffing at its foot.
_Piece _pawn() {
  final body = _lathe(const [
    Offset(50, 41.6),
    Offset(55.6, 41.6),
    Offset(56.0, 44.6),
    Offset(56.8, 48.2),
    Offset(59.0, 52.2),
    Offset(62.8, 58.2),
    Offset(66.6, 65.4),
    Offset(69.6, 72.8),
    Offset(71.0, 79.2),
    Offset(70.6, 83.8),
    Offset(68.2, 86.3),
    Offset(64.0, _base),
    Offset(57.0, _base),
    Offset(50, _base),
  ]);
  return _Piece(
    [_Part(body), _Part.ball(const Offset(50, 31.0), 11.8)],
    wraps: const [_Wrap(45.6, 6.4)],
  );
}

/// A hobby horse's head: a plump stuffed muzzle, a round-topped ear, a
/// French-knot eye, a single stitch for a nostril and a fringe of the
/// darker felt down the back of the neck, its tongues combed toward the
/// base and running out short at the foot.
_Piece _knight() {
  // The back of the neck, poll to foot: the line the mane is sewn along.
  const neckPts = [
    Offset(53.2, 16.8),
    Offset(58.4, 18.2),
    Offset(64.0, 21.6),
    Offset(69.0, 27.2),
    Offset(72.8, 34.8),
    Offset(75.0, 44.2),
    Offset(76.0, 55.0),
    Offset(76.2, 66.0),
    Offset(75.8, 75.6),
  ];
  final horse = _loop(const [
    Offset(45.0, _base),
    Offset(31.6, _base),
    Offset(28.2, 86.0),
    Offset(26.4, 83.2),
    Offset(26.0, 78.4),
    Offset(27.6, 72.2),
    Offset(31.2, 67.0),
    Offset(35.6, 63.2),
    Offset(38.6, 60.4),
    // Under the jaw to the chin, round the plump muzzle.
    Offset(35.2, 59.4),
    Offset(29.4, 59.2),
    Offset(23.8, 58.0),
    Offset(19.4, 55.2),
    Offset(16.9, 51.0),
    Offset(16.8, 46.2),
    Offset(18.8, 42.2),
    Offset(22.4, 39.0),
    // The face, up to a round-topped ear.
    Offset(27.4, 34.8),
    Offset(32.2, 29.4),
    Offset(36.6, 23.8),
    Offset(40.4, 19.4),
    Offset(43.2, 15.2),
    Offset(45.4, 11.4),
    Offset(48.0, 9.4),
    Offset(50.8, 10.0),
    Offset(52.0, 13.0),
    ...neckPts,
    Offset(75.2, 82.0),
    Offset(73.6, 85.6),
    Offset(70.2, _base),
    Offset(60.0, _base),
  ]);
  // The mane: a strip of the darker felt laid down the back of the neck,
  // its outer edge snipped into tapering tongues of uneven length, combed
  // over toward the base, the last ones short where the strip runs out.
  final neck = _spline(neckPts, 10);
  final spine = _Track([for (final p in neck) p + const Offset(-0.6, 0)]);
  const reach = [7.4, 10.2, 8.6, 10.8, 9.2, 8.0, 6.0, 3.6];
  final tongues = reach.length;
  const samples = 22;
  const lean = 0.62; // radians the tongues are combed over
  final total = spine.length;
  Offset outAt(double s) {
    final d = spine.dir(s);
    return Offset(d.dy, -d.dx); // off the neck, to the right of travel
  }

  final outer = <Offset>[];
  final inner = <Offset>[];
  final root = <Offset>[];
  for (var i = 0; i <= tongues * samples; i++) {
    final t = i / (tongues * samples);
    final k = math.min(tongues - 1, (t * tongues).floor());
    final f = t * tongues - k;
    // A shallow snip at each end of a tongue, a rounded tip between.
    final tongue =
        0.18 + 0.82 * math.pow(1 - math.pow((2 * f - 1).abs(), 2.2), 0.7);
    final s = t * total;
    final o = outAt(s);
    final d = spine.dir(s);
    final axis = o * math.cos(lean) + d * math.sin(lean);
    outer.add(spine.at(s) + axis * (reach[k] * tongue) - o * 0.4);
    final taper = math.sin(math.pi * (0.08 + 0.88 * t)).clamp(0.0, 1.0);
    inner.add(spine.at(s) - o * (1.4 + 5.2 * taper));
    if (t > 0.06 && t < 0.9) {
      root.add(spine.at(s) - o * (0.3 + 2.6 * taper));
    }
  }
  // Where a combed tongue crosses its neighbour, cut back to the crossing.
  final mane = _untangle([...outer, ...inner.reversed]);

  return _Piece(
    [
      _Part(horse),
      _Part(mane, kind: _Kind.trim, seams: [_Seam(root)], lift: 0.8),
    ],
    knots: const [Offset(38.6, 30.2)],
    marks: const [
      _Seam([Offset(24.8, 46.4), Offset(25.6, 50.4)], minPx: 96),
    ],
  );
}

/// The bishop: a stuffed mitre, slit and bound like a buttonhole, under a
/// felt-ball finial, wound onto a stuffed pouch.
_Piece _bishop() {
  final mitre = _lathe(const [
    Offset(50, 19.4),
    Offset(51.4, 19.8),
    Offset(54.0, 22.6),
    Offset(58.6, 28.2),
    Offset(62.6, 35.2),
    Offset(64.4, 42.4),
    Offset(63.8, 49.2),
    Offset(61.0, 54.8),
    Offset(57.0, 58.6),
    Offset(53.0, 60.0),
    Offset(50, 60.2),
  ]);
  final body = _lathe(const [
    Offset(50, 58.0),
    Offset(55.2, 58.0),
    Offset(55.6, 61.2),
    Offset(57.0, 64.4),
    Offset(60.0, 69.2),
    Offset(64.0, 75.0),
    Offset(66.8, 80.2),
    Offset(67.2, 84.0),
    Offset(65.2, 86.3),
    Offset(61.4, _base),
    Offset(56.0, _base),
    Offset(50, _base),
  ]);
  return _Piece(
    [
      _Part(body),
      _Part(
        mitre,
        buttonholes: const [(Offset(55.0, 34.6), Offset(46.8, 45.4))],
      ),
      _Part.ball(const Offset(50, 16.0), 6.0),
    ],
    wraps: const [_Wrap(61.2, 6.0)],
  );
}

/// Where the rook's quilting rows run.
const double _course0 = 53.4;
const double _course1 = 69.8;

/// The rook: a stuffed tower quilted into three courses, so its sides dip
/// where each row is pulled tight, under a band of battlements in the
/// darker felt, sewn on along its foot.
_Piece _rook() {
  final body = _lathe(const [
    Offset(50, 35.6),
    Offset(64.6, 35.6),
    Offset(65.6, 40.0),
    Offset(66.4, 46.4),
    Offset(66.0, 50.8),
    Offset(64.4, _course0),
    Offset(66.3, 56.8),
    Offset(67.4, 62.0),
    Offset(67.2, 67.0),
    Offset(65.4, _course1),
    Offset(67.6, 73.4),
    Offset(69.0, 78.6),
    Offset(69.2, 83.0),
    Offset(67.6, 86.0),
    Offset(64.4, _base),
    Offset(57.0, _base),
    Offset(50, _base),
  ]);
  // Quilting rows: round the front of the tower, so they sag a little at
  // the middle.
  List<Offset> row(double y, double half) => _spline([
    Offset(50 - half, y - 0.2),
    Offset(50, y + 0.7),
    Offset(50 + half, y - 0.2),
  ], 10);
  const crenel = 6.2;
  const l = 30.4;
  const r = 69.6;
  const merlon = (r - l - 2 * crenel) / 3;
  const top = 16.6;
  const floor = 25.2;
  final band =
      (_Cutter(31.6, 40.6, 2.4)
            ..to(l, top, 3.2)
            ..to(l + merlon, top, 2.6)
            ..to(l + merlon, floor, 2.4)
            ..to(l + merlon + crenel, floor, 2.4)
            ..to(l + merlon + crenel, top, 2.6)
            ..to(r - merlon - crenel, top, 2.6)
            ..to(r - merlon - crenel, floor, 2.4)
            ..to(r - merlon, floor, 2.4)
            ..to(r - merlon, top, 2.6)
            ..to(r, top, 3.2)
            ..to(68.4, 40.6, 2.4))
          .cut();
  return _Piece([
    _Part(
      body,
      // The valleys run out to the dips in the outline; the thread that
      // pulls them stops a stitch's width inside the side seam (at x 61.6
      // and 62.6 on these courses).
      creases: [row(_course0, 12.4), row(_course1, 13.4)],
      quilting: [row(_course0, 9.6), row(_course1, 10.6)],
    ),
    _Part(band, kind: _Kind.trim, seams: _footRow(band, 33.0)),
  ]);
}

/// The queen: a crown of the darker felt with five broad points, a plump
/// felt ball sat on each point, round a tall stuffed body that rises up
/// inside the crown, so between the points you see the queen's own felt.
_Piece _queen() {
  // The skirt below the crown, where the closing seam runs.
  const skirt = [
    Offset(61.4, 61.6),
    Offset(64.2, 68.4),
    Offset(67.8, 75.0),
    Offset(70.6, 80.4),
    Offset(70.8, 84.4),
    Offset(68.6, 86.4),
    Offset(64.4, _base),
    Offset(56.0, _base),
    Offset(50, _base),
  ];
  final sewn = _lathe(const [
    Offset(50, 52.0),
    Offset(59.4, 52.0),
    Offset(59.8, 55.6),
    ...skirt,
  ]);
  // Inside the crown the body runs up under the balls (through their
  // centres) and down inside the outer points, hidden by crown and balls
  // everywhere but in the notches.
  final body = _lathe(const [
    Offset(50, 18.0),
    Offset(53.2, 18.4),
    Offset(56.6, 19.8),
    Offset(61.4, 22.6),
    Offset(66.9, 25.6),
    Offset(71.6, 29.6),
    Offset(71.0, 34.6),
    Offset(68.6, 40.4),
    Offset(66.0, 45.0),
    Offset(63.6, 49.4),
    Offset(61.4, 53.4),
    Offset(60.0, 56.6),
    ...skirt,
  ]);
  final crown =
      (_Cutter(39.4, 57.6, 2.6)
            ..curve(35.6, 49.6, 30.2, 40.8, 26.6, 32.0, r: 3.0)
            ..to(34.0, 38.0, 2.2)
            ..to(38.4, 25.6, 3.0)
            ..to(44.2, 35.8, 2.2)
            ..to(50, 21.4, 3.0)
            ..to(55.8, 35.8, 2.2)
            ..to(61.6, 25.6, 3.0)
            ..to(66.0, 38.0, 2.2)
            ..to(73.4, 32.0, 3.0)
            ..curve(69.8, 40.4, 64.4, 49.6, 60.6, 57.6, r: 2.6))
          .cut();
  return _Piece([
    _Part(
      body,
      seams: [_Seam(_inset(sewn, 2.8), closed: true)],
      // Above the crown's foot the body is behind the crown.
      recess: const Rect.fromLTRB(0, 0, 100, 40.5),
    ),
    _Part(crown, kind: _Kind.trim, seams: _footRow(crown, 42.5, 2.4)),
    _Part.ball(const Offset(27.6, 28.8), 5.9),
    _Part.ball(const Offset(72.4, 28.8), 5.9),
    _Part.ball(const Offset(38.6, 21.6), 6.3),
    _Part.ball(const Offset(61.4, 21.6), 6.3),
    _Part.ball(const Offset(50, 16.3), 6.6),
  ]);
}

/// The king: a felt cross on a stuffed cap that puffs out over a narrow
/// band of the darker felt, quilted down its meridians into three lobes
/// like the arches of a crown, over a broad stuffed body.
_Piece _king() {
  final body = _lathe(const [
    Offset(50, 56.0),
    Offset(60.0, 56.0),
    Offset(60.6, 59.8),
    Offset(62.8, 65.8),
    Offset(66.2, 72.6),
    Offset(69.6, 78.6),
    Offset(71.4, 82.8),
    Offset(70.6, 85.8),
    Offset(67.4, _base),
    Offset(57.0, _base),
    Offset(50, _base),
  ]);
  // The cross: its foot tucked behind the cap.
  final cross =
      (_Cutter(45.2, 9.8, 2.8)
            ..to(54.8, 9.8, 2.8)
            ..to(54.8, 14.4, 1.5)
            ..to(62.4, 14.4, 2.8)
            ..to(62.4, 22.2, 2.8)
            ..to(54.8, 22.2, 1.5)
            ..to(54.8, 31.0, 0)
            ..to(45.2, 31.0, 0)
            ..to(45.2, 22.2, 1.5)
            ..to(37.6, 22.2, 2.8)
            ..to(37.6, 14.4, 2.8)
            ..to(45.2, 14.4, 1.5))
          .cut();
  // Each meridian is pulled tight from the band to the crown of the cap,
  // so the stuffing puffs into three lobes and the outline dips where a
  // meridian meets it.
  final cap = _lathe(const [
    Offset(50, 24.2),
    Offset(53.4, 24.5),
    Offset(56.4, 26.2),
    Offset(57.9, 29.4),
    Offset(60.0, 28.6),
    Offset(63.2, 29.4),
    Offset(65.8, 32.4),
    Offset(67.2, 36.8),
    Offset(67.2, 41.6),
    Offset(65.8, 45.6),
    Offset(62.8, 48.8),
    Offset(57.0, 49.6),
    Offset(50, 49.6),
  ]);
  List<Offset> meridian(double side) => _spline([
    Offset(50 + side * 7.6, 31.4),
    Offset(50 + side * 7.0, 36.0),
    Offset(50 + side * 6.8, 41.0),
    Offset(50 + side * 7.2, 46.6),
  ], 10);
  final band =
      (_Cutter(39.0, 59.8, 2.2)
            ..to(37.0, 46.0, 2.6)
            ..to(63.0, 46.0, 2.6)
            ..to(61.0, 59.8, 2.2))
          .cut();
  return _Piece([
    _Part(body),
    _Part(
      cross,
      seams: const [
        _Seam([Offset(50, 12.6), Offset(50, 26.0)]),
        _Seam([Offset(40.4, 18.3), Offset(59.6, 18.3)]),
      ],
    ),
    _Part(cap, seams: const [], creases: [meridian(-1), meridian(1)]),
    _Part(band, kind: _Kind.trim, seams: _footRow(band, 52.0, 2.4)),
  ]);
}

// ---------------------------------------------------------------- pieces

/// The backing felt's margin round the piece, in glyph units.
const double _margin = 2.4;

/// Paints felt piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box
/// (the caller scales). [pixelSize] is that box in device pixels.
///
/// Below 30 px a piece is its cut felt flat on its backing, the backing
/// never under a device pixel wide. From 30 the stuffing, the layers'
/// shadows, the quilting creases and the thread at the neck as one band;
/// from 40 the eye; from 56 each seam as one fine line of thread; from 64
/// the running stitches (blended toward the felt
/// until about 110), the slit's binding and the wound thread strand by
/// strand; from 96 the ply of the thread, the gathers under a wound neck
/// and the nostril; the nap and the fuzz of the cut edges fade in above
/// that.
void paintFeltPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final piece = _pieces[kindIndex];
  final felt = black ? _Felt.coal : _Felt.chalk;
  final px = pixelSize;
  final u = 100 / px; // glyph units per device pixel
  final m = math.max(_margin, 1.0 * u);
  final back = piece.backing(m);

  // The whole stack's shadow on the quilt: short, down and to the right.
  final cast = Offset(
    (0.8 * u).clamp(1.1, 2.2).toDouble(),
    (1.05 * u).clamp(1.5, 2.8).toDouble(),
  );
  final shadow = Paint()..color = felt.cast;
  if (px >= 30) {
    shadow.maskFilter = MaskFilter.blur(
      BlurStyle.normal,
      math.max(0.6, 0.35 * u),
    );
  }
  c.drawPath(back.path.shift(cast), shadow);

  if (px < 30) {
    _paintSmall(c, piece, felt, back, u);
    return;
  }

  _paintBacking(c, back, felt, u, px, kindIndex);

  for (var i = 0; i < piece.parts.length; i++) {
    final part = piece.parts[i];
    // Each layer throws a tight shadow onto the felt under it.
    if (i > 0) {
      final step = Offset(
        math.max(0.75 * part.lift, 0.85 * u),
        math.max(1.0 * part.lift, 0.85 * u),
      );
      c.drawPath(
        part.path.shift(step),
        Paint()
          ..color = felt.under
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(0.55, 0.45 * u),
          ),
      );
    }
    _paintPart(c, part, felt, u, px, kindIndex * 13 + i);
  }

  final rng = math.Random(kindIndex * 31 + (black ? 7 : 0));
  for (final w in piece.wraps) {
    _paintWrap(c, w, felt, u, px, rng);
  }

  if (px >= 96) {
    final (len, gap, tw) = _thread(u);
    final stitches = <(Offset, Offset)>[];
    for (final s in piece.marks) {
      stitches.addAll(_running(s, len * 3, gap, rng));
    }
    _paintStitches(c, stitches, felt, tw * 0.85, twist: px >= 120);
  }

  if (px >= 40) {
    for (final k in piece.knots) {
      _paintKnot(c, k, felt, u, px);
    }
  }
}

void _paintBacking(
  Canvas c,
  _Backing back,
  _Felt felt,
  double u,
  double px,
  int seed,
) {
  final rng = math.Random(seed * 7 + 3);
  c.drawPath(back.path, Paint()..color = felt.backing);
  final nap = _smooth(64, 150, px);
  if (nap > 0) {
    _paintNap(c, back.path, felt.backNapLit, felt.backNapDark, nap, rng);
  }
  if (px >= 46) {
    c.save();
    c.clipPath(back.path);
    _paintWalls(
      c,
      back.walls(math.max(0.9, 0.85 * u)),
      felt.backWallLit,
      felt.backWallShade,
      u,
    );
    c.restore();
  }
  final fuzz = _smooth(110, 200, px);
  if (fuzz > 0) _paintFuzz(c, back.fuzz, felt.backFuzz, fuzz, u);
}

void _paintPart(
  Canvas c,
  _Part part,
  _Felt felt,
  double u,
  double px,
  int seed,
) {
  final rng = math.Random(seed);
  final tone = part.kind == _Kind.trim ? felt.trim : felt.body;
  c.drawPath(part.path, Paint()..color = tone);

  if (part.kind == _Kind.ball) {
    _paintBall(c, part, felt, u, px, rng);
    return;
  }

  // Everything that shapes the felt stays inside its cut edge: one clip.
  final stuffed = part.kind == _Kind.body;
  final walls = px >= 46;
  if (stuffed || walls || part.creases.isNotEmpty) {
    c.save();
    c.clipPath(part.path);
    // The stuffing rises inside the stitch line: the flank facing the
    // light a shade lighter, the far flank a shade darker, broad and soft.
    if (stuffed) {
      final (lit, shade, blur) = part.pillow;
      final soft = MaskFilter.blur(BlurStyle.normal, blur);
      c.drawPath(
        lit,
        Paint()
          ..color = felt.puffLit
          ..maskFilter = soft,
      );
      c.drawPath(
        shade,
        Paint()
          ..color = felt.puffShade
          ..maskFilter = soft,
      );
    }
    if (part.creases.isNotEmpty) _paintCreases(c, part, felt, u);
    final recess = part.recess;
    if (recess != null) {
      c.drawRect(
        recess,
        Paint()
          ..color = felt.setBack
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(0.6, 0.5 * u),
          ),
      );
    }
    if (walls) {
      _paintWalls(
        c,
        part.walls(math.max(0.8, 0.8 * u)),
        felt.wallLit,
        felt.wallShade,
        u,
      );
    }
    c.restore();
  }

  final nap = _smooth(64, 150, px);
  if (nap > 0) _paintNap(c, part.path, felt.napLit, felt.napDark, nap, rng);

  final fuzz = _smooth(110, 200, px);
  if (fuzz > 0) _paintFuzz(c, part.fuzz, tone, fuzz, u);

  if (px >= 56 && px < 64) {
    // Before single stitches can be told apart, each seam and quilting row
    // reads as one fine line of thread, most of the way to the felt: a
    // device pixel wide, as the first stitches are at 64, and no louder
    // than that dashed row. Smaller than this the line sits a pixel or two
    // inside the backing's rim and reads as a second outline, so the seams
    // are left out there.
    final line =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0 * u, 0.6)
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(felt.thread, tone, 0.7)!;
    for (final s in [
      ...part.seams,
      for (final row in part.quilting) _Seam(row),
    ]) {
      if (s.points.length < 2) continue;
      c.drawPath(Path()..addPolygon(s.points, s.closed), line);
    }
  }

  if (px >= 64) {
    final (len, gap, w) = _thread(u);
    final stitches = <(Offset, Offset)>[];
    for (final s in [
      ...part.seams,
      for (final line in part.quilting) _Seam(line),
    ]) {
      if (px < s.minPx || s.points.length < 2) continue;
      for (final (a, b) in _running(s, len, gap, rng)) {
        // Turn each stitch up to four degrees about its middle.
        final mid = (a + b) / 2;
        final h = _turn((b - a) / 2, (rng.nextDouble() - 0.5) * 0.14);
        stitches.add((mid - h, mid + h));
      }
    }
    _paintStitches(
      c,
      stitches,
      felt,
      w,
      twist: px >= 96,
      fade: 0.45 + 0.55 * _smooth(64, 110, px),
    );
  }

  for (final (a, b) in part.buttonholes) {
    _paintButtonhole(c, a, b, felt, u, px);
  }
}

/// A quilting row pulls the stuffing into a valley: the flank above and to
/// the left of it turns from the light, the flank below and to the right
/// turns toward it, and the valley floor is a soft dark line. The caller
/// clips to the part.
void _paintCreases(Canvas c, _Part part, _Felt felt, double u) {
  final line = part.creasePath;
  final soft = MaskFilter.blur(BlurStyle.normal, math.max(0.7, 0.7 * u));
  final w = math.max(1.6, 1.2 * u);
  c.drawPath(
    line.shift(const Offset(-0.5, -1.1)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 1.6
      ..color = felt.puffShade
      ..maskFilter = soft,
  );
  c.drawPath(
    line.shift(const Offset(0.5, 1.3)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 1.5
      ..color = felt.puffLit
      ..maskFilter = soft,
  );
  c.drawPath(
    line,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.9, 0.85 * u)
      ..color = felt.crease,
  );
}

/// The cut wall of a layer of felt: a soft band where its thickness turns
/// toward the light, and a deeper one where it turns away. Matte, blurred,
/// never a bright rim. The caller clips to the layer.
void _paintWalls(
  Canvas c,
  (Path, Path) walls,
  Color lit,
  Color shade,
  double u,
) {
  final (litBand, shadeBand) = walls;
  final soft = MaskFilter.blur(BlurStyle.normal, math.max(0.45, 0.5 * u));
  c.drawPath(
    shadeBand,
    Paint()
      ..color = shade
      ..maskFilter = soft,
  );
  c.drawPath(
    litBand,
    Paint()
      ..color = lit
      ..maskFilter = soft,
  );
}

/// A wet-felted ball: round, matte, with an all-over nap and no cut edge.
void _paintBall(
  Canvas c,
  _Part part,
  _Felt felt,
  double u,
  double px,
  math.Random rng,
) {
  final ctr = part.center!;
  final r = part.radius;
  c.save();
  c.clipPath(part.path);
  c.drawCircle(
    ctr,
    r,
    Paint()
      ..shader = Gradient.radial(
        ctr + Offset(-0.38 * r, -0.42 * r),
        r * 1.7,
        [felt.ballLit, felt.ballLit.withValues(alpha: 0), felt.ballShade],
        const [0, 0.42, 0.92],
      ),
  );
  c.restore();
  final nap = _smooth(64, 150, px);
  if (nap > 0) {
    _paintNap(c, part.path, felt.napLit, felt.napDark, nap * 1.2, rng);
  }
  final fuzz = _smooth(110, 200, px);
  if (fuzz > 0) {
    _paintFuzz(c, part.fuzz, felt.body, fuzz * 0.6, u);
  }
}

/// The nap of a felt: fine fibres a shade either side of it, from one
/// texture laid on in glyph units, so it grows with the piece.
void _paintNap(
  Canvas c,
  Path region,
  Color lit,
  Color dark,
  double amount,
  math.Random rng,
) {
  const s = _PieceNap.span / _PieceNap.size;
  final shift = Float64List.fromList([
    s, 0, 0, 0, //
    0, s, 0, 0,
    0, 0, 1, 0,
    rng.nextDouble() * _PieceNap.span,
    rng.nextDouble() * _PieceNap.span,
    0,
    1,
  ]);
  c.drawPath(
    region,
    Paint()
      ..shader = ImageShader(
        _PieceNap.of(lit, dark),
        TileMode.repeated,
        TileMode.repeated,
        shift,
      )
      ..color = Color.fromRGBO(0, 0, 0, amount.clamp(0.0, 1.0)),
  );
}

/// The fuzz of a scissor-cut edge: a haze of short fibres lying along the
/// edge, straddling it, standing at most half a unit off it. Laid out once
/// per edge in glyph units and reused at every size.
Float32List _fibres(
  List<Offset> pts,
  List<Offset> outward,
  int seed, [
  double spacing = 0.7,
]) {
  final rng = math.Random(seed);
  final fibres = <double>[];
  for (var i = 0; i < pts.length; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % pts.length];
    final n = outward[i];
    final t = Offset(-n.dy, n.dx);
    final count = ((b - a).distance / spacing).round();
    for (var k = 0; k < math.max(1, count); k++) {
      if (count == 0 && rng.nextDouble() > (b - a).distance / spacing) break;
      final p = Offset.lerp(a, b, k / math.max(1, count))!;
      final len = 0.25 + rng.nextDouble() * 0.35;
      final ang = (rng.nextDouble() * 2 - 1) * 0.7;
      final along = rng.nextBool() ? t : -t;
      final dir = along * math.cos(ang) + n * math.sin(ang).abs() * 0.8;
      final s = p + n * ((rng.nextDouble() - 0.6) * 0.4);
      final e = s + dir * len;
      fibres.addAll([s.dx, s.dy, e.dx, e.dy]);
    }
  }
  return Float32List.fromList(fibres);
}

void _paintFuzz(
  Canvas c,
  Float32List fibres,
  Color tone,
  double amount,
  double u,
) {
  c.drawRawPoints(
    PointMode.lines,
    fibres,
    Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.2, 0.55 * u)
      ..color = tone.withValues(alpha: 0.6 * amount),
  );
}

/// Size of the thread at this scale: stitch length, gap, thread width.
/// Six-strand floss: chunky, a gap a little shorter than the stitch.
(double, double, double) _thread(double u) {
  final len = math.max(4.4, 3.0 * u);
  return (len, len * 0.8, math.max(1.45, 1.0 * u));
}

/// Thread laid between needle holes: the dimple each hole pulls in the
/// felt, the thread's tight shadow, the thread (drawn down toward the
/// holes) and, large, the ply twisting across it.
void _paintStitches(
  Canvas c,
  List<(Offset, Offset)> stitches,
  _Felt felt,
  double w, {
  bool twist = false,
  double fade = 1,
}) {
  if (stitches.isEmpty) return;
  // Small, the thread is blended toward the felt so a row of 1 px stitches
  // stays a quiet line of thread rather than dotted noise.
  final thread = Color.lerp(felt.body, felt.thread, fade)!;
  final hole = felt.hole.withValues(alpha: felt.hole.a * fade);
  final under = felt.threadShade.withValues(alpha: felt.threadShade.a * fade);
  final holes = <double>[];
  final shadow = <double>[];
  final ends = <double>[];
  final belly = <double>[];
  final ply = <double>[];
  final drop = Offset(0.24 * w, 0.34 * w);
  for (final (a, b) in stitches) {
    final d = b - a;
    final l = d.distance;
    if (l < 1e-3) continue;
    final t = d / l;
    final n = Offset(-t.dy, t.dx);
    // The visible stitch runs a..b; round caps add half a width each end.
    final inset = math.min(l * 0.45, w * 0.36);
    final a1 = a + t * inset;
    final b1 = b - t * inset;
    holes.addAll([a.dx, a.dy, b.dx, b.dy]);
    shadow.addAll([
      a1.dx + drop.dx,
      a1.dy + drop.dy,
      b1.dx + drop.dx,
      b1.dy + drop.dy,
    ]);
    ends.addAll([a1.dx, a1.dy, b1.dx, b1.dy]);
    final m0 = Offset.lerp(a1, b1, 0.24)!;
    final m1 = Offset.lerp(a1, b1, 0.76)!;
    belly.addAll([m0.dx, m0.dy, m1.dx, m1.dy]);
    if (twist) {
      // Two strands of the ply, slanting across the thread.
      final count = math.max(2, (l / (w * 1.1)).floor());
      for (var k = 1; k <= count; k++) {
        final p = Offset.lerp(a1, b1, k / (count + 1))!;
        final s0 = p - n * (0.32 * w) - t * (0.22 * w);
        final s1 = p + n * (0.32 * w) + t * (0.22 * w);
        ply.addAll([s0.dx, s0.dy, s1.dx, s1.dy]);
      }
    }
  }
  final pen = Paint()..strokeCap = StrokeCap.round;
  c.drawRawPoints(
    PointMode.points,
    Float32List.fromList(holes),
    pen
      ..strokeWidth = w * 1.05
      ..color = hole,
  );
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(shadow),
    pen
      ..strokeWidth = w * 0.85
      ..color = under,
  );
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(ends),
    pen
      ..strokeWidth = w * 0.62
      ..color = thread,
  );
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(belly),
    pen
      ..strokeWidth = w
      ..color = thread,
  );
  if (ply.isNotEmpty) {
    c.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(ply),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = w * 0.16
        ..color = felt.twist,
    );
  }
}

/// Thread wound round a stuffed neck. From 64 px each turn is a strand,
/// bowing down across the front of the neck; below that the turns read as
/// one quiet band of thread.
void _paintWrap(
  Canvas c,
  _Wrap wrap,
  _Felt felt,
  double u,
  double px,
  math.Random rng,
) {
  final (_, _, tw) = _thread(u);
  final pitch = math.max(1.5, tw * 1.02);
  final h = wrap.half;
  final y0 = wrap.y - pitch * (wrap.strands - 1) / 2;
  if (px < 64) {
    final band = RRect.fromLTRBR(
      50 - h,
      y0 - pitch * 0.5,
      50 + h,
      y0 + pitch * (wrap.strands - 0.5),
      Radius.circular(pitch * 0.5),
    );
    c.drawRRect(
      band,
      Paint()..color = Color.lerp(felt.thread, felt.body, 0.35)!,
    );
    return;
  }
  // The gathers the thread pulls into the stuffed felt below it.
  if (px >= 96) {
    final shade =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(0.9, 0.9 * u)
          ..color = felt.puffShade
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(0.5, 0.5 * u),
          );
    final lit =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(0.8, 0.8 * u)
          ..color = felt.puffLit
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(0.5, 0.5 * u),
          );
    final below = y0 + pitch * (wrap.strands - 0.5);
    for (var k = -2; k <= 2; k++) {
      final x = 50 + k * h * 0.36;
      final reach = 3.6 + (2 - k.abs()) * 0.8 + rng.nextDouble() * 0.8;
      final a = Offset(x, below + 0.3);
      final b = Offset(50 + k * h * 0.62, below + reach);
      c.drawLine(a, b, shade);
      c.drawLine(a + const Offset(0.7, 0.2), b + const Offset(0.7, 0.2), lit);
    }
  }
  final stitches = <(Offset, Offset)>[];
  final paths = <Path>[];
  for (var i = 0; i < wrap.strands; i++) {
    final y = y0 + i * pitch + (rng.nextDouble() - 0.5) * 0.2;
    final a = Offset(50 - h + tw * 0.4, y);
    final b = Offset(50 + h - tw * 0.4, y + (rng.nextDouble() - 0.5) * 0.3);
    paths.add(
      Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(50, y + 1.4, b.dx, b.dy),
    );
    stitches.add((a, b));
  }
  final pen =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
  for (final p in paths) {
    c.drawPath(
      p.shift(Offset(0.24 * tw, 0.34 * tw)),
      pen
        ..strokeWidth = tw * 0.9
        ..color = felt.threadShade,
    );
  }
  for (final p in paths) {
    c.drawPath(
      p,
      pen
        ..strokeWidth = tw
        ..color = felt.thread,
    );
  }
  if (px >= 96) {
    // The ply, slanting across each turn.
    final ply = <double>[];
    for (final p in paths) {
      for (final metric in p.computeMetrics()) {
        final count = (metric.length / (tw * 1.1)).floor();
        for (var k = 1; k < count; k++) {
          final t = metric.getTangentForOffset(metric.length * k / count);
          if (t == null) continue;
          final d = t.vector;
          final n = Offset(-d.dy, d.dx);
          final s0 = t.position - n * (0.32 * tw) - d * (0.22 * tw);
          final s1 = t.position + n * (0.32 * tw) + d * (0.22 * tw);
          ply.addAll([s0.dx, s0.dy, s1.dx, s1.dy]);
        }
      }
    }
    c.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(ply),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = tw * 0.16
        ..color = felt.twist,
    );
  }
}

/// A slit cut through stuffed felt: a narrow opening, the felt's own
/// colour in deep shade inside, its edges bound in thread. Drawn the same
/// way for both colourways, and no heavier than the running stitch.
void _paintButtonhole(
  Canvas c,
  Offset a,
  Offset b,
  _Felt felt,
  double u,
  double px,
) {
  final along = (b - a) / (b - a).distance;
  final across = Offset(-along.dy, along.dx);
  final half = math.max(0.9, 0.55 * u);
  const steps = 16;
  final lens = <Offset>[
    for (var i = 0; i <= steps; i++)
      Offset.lerp(a, b, i / steps)! +
          across * (half * math.pow(math.sin(math.pi * i / steps), 0.45)),
    for (var i = steps - 1; i >= 1; i--)
      Offset.lerp(a, b, i / steps)! -
          across * (half * math.pow(math.sin(math.pi * i / steps), 0.45)),
  ];
  final cut = _closed(lens);
  if (px < 64) {
    c.drawPath(cut, Paint()..color = felt.slit);
    return;
  }
  // The binding: a ridge of thread round the cut, half of it showing
  // outside the opening. Its shadow first, tight and down-right.
  final (_, _, w) = _thread(u);
  final ridge =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = w * 1.1;
  c.drawPath(
    cut.shift(Offset(0.22 * w, 0.32 * w)),
    ridge..color = felt.threadShade,
  );
  c.drawPath(cut, ridge..color = felt.thread);
  if (px >= 120) {
    // Buttonhole stitch packs the thread across the edge: the purl shows
    // as fine ridges across the binding.
    final ticks = <double>[];
    final normals = _inward(lens);
    for (var i = 0; i < lens.length; i++) {
      final p = lens[i];
      final q = lens[(i + 1) % lens.length];
      final n = -normals[i] / math.max(normals[i].distance, 1e-6);
      final count = math.max(1, ((q - p).distance / (w * 0.5)).round());
      for (var k = 0; k < count; k++) {
        final s0 = Offset.lerp(p, q, k / count)!;
        final e = s0 + n * (w * 0.5);
        ticks.addAll([s0.dx, s0.dy, e.dx, e.dy]);
      }
    }
    c.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(ticks),
      Paint()
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = w * 0.16
        ..color = felt.twist,
    );
  }
  c.drawPath(cut, Paint()..color = felt.slit);
}

/// A French knot: a raised bead of thread, its wraps showing large.
void _paintKnot(Canvas c, Offset k, _Felt felt, double u, double px) {
  final r = math.max(1.9, 0.9 * u);
  final p = Paint()..isAntiAlias = true;
  c.drawCircle(k + Offset(0.3 * r, 0.42 * r), r, p..color = felt.threadShade);
  c.drawCircle(k, r, p..color = felt.thread);
  if (px >= 96) {
    final wraps =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.16
          ..color = felt.twist;
    c.drawArc(
      Rect.fromCircle(center: k, radius: r * 0.55),
      0.6,
      3.4,
      false,
      wraps,
    );
  }
}

/// The nap of piece felt: a square of fine fibres, light and dark, that
/// tiles without a seam. One per pair of colours, built once.
abstract final class _PieceNap {
  /// Glyph units one tile covers, and its size in texture pixels.
  static const double span = 48;
  static const double size = 144;
  static final Map<(Color, Color), Image> _images = {};

  static Image of(Color lit, Color dark) =>
      _images.putIfAbsent((lit, dark), () {
        const k = size / span; // texture pixels per glyph unit
        final recorder = PictureRecorder();
        final c = Canvas(recorder);
        final rng = math.Random(5);
        final light = <double>[];
        final shade = <double>[];
        for (var i = 0; i < 1500; i++) {
          final p = Offset(rng.nextDouble() * size, rng.nextDouble() * size);
          final a = rng.nextDouble() * math.pi;
          final d =
              Offset(math.cos(a), math.sin(a)) *
              ((0.5 + rng.nextDouble() * 1.0) * k / 2);
          final into = rng.nextDouble() < 0.6 ? light : shade;
          for (final w in const [
            Offset(-size, -size), Offset(0, -size), Offset(size, -size), //
            Offset(-size, 0), Offset.zero, Offset(size, 0),
            Offset(-size, size), Offset(0, size), Offset(size, size),
          ]) {
            final q = p + w;
            if (q.dx < -16 ||
                q.dy < -16 ||
                q.dx > size + 16 ||
                q.dy > size + 16) {
              continue;
            }
            into.addAll([q.dx - d.dx, q.dy - d.dy, q.dx + d.dx, q.dy + d.dy]);
          }
        }
        final hair =
            Paint()
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 0.3 * k;
        c.drawRawPoints(
          PointMode.lines,
          Float32List.fromList(light),
          hair..color = lit,
        );
        c.drawRawPoints(
          PointMode.lines,
          Float32List.fromList(shade),
          hair..color = dark,
        );
        final picture = recorder.endRecording();
        final image = picture.toImageSync(size.toInt(), size.toInt());
        picture.dispose();
        return image;
      });
}

/// Feed sizes: the cut felt flat on its backing. The backing margin is
/// never under a device pixel, so every piece keeps its edge on both
/// squares; stitches and stuffing would only be mud at 20 px.
void _paintSmall(Canvas c, _Piece piece, _Felt felt, _Backing back, double u) {
  c.drawPath(back.path, Paint()..color = felt.backing);
  final fill = Paint()..isAntiAlias = true;
  for (final part in piece.parts) {
    c.drawPath(
      part.path,
      fill..color = part.kind == _Kind.trim ? felt.trim : felt.body,
    );
    final recess = part.recess;
    if (recess != null) {
      c.save();
      c.clipPath(part.path);
      c.drawRect(recess, Paint()..color = felt.setBack);
      c.restore();
    }
    for (final (a, b) in part.buttonholes) {
      c.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = math.max(1.6, 0.9 * u)
          ..strokeCap = StrokeCap.round
          ..color = felt.slit,
      );
    }
  }
}

// ---------------------------------------------------------------- board

/// The board, [side] device pixels square: a quilt of felt squares pieced
/// edge to edge over wadding and tied at every corner where four squares
/// meet. Each square pillows between its seams (lit toward the upper
/// left), the ties pull a dimple into the wadding, and every square was
/// cut from its own sheet, so the dye differs a hair from its neighbours.
/// Baked once per size.
void paintFeltBoard(Canvas canvas, double side) {
  final sq = side / 8;
  final rng = math.Random(41);

  bool lightAt(int col, int row) => (col + 7 - row).isOdd;

  for (var row = 0; row < 8; row++) {
    for (var col = 0; col < 8; col++) {
      final light = lightAt(col, row);
      final jitter = 1 + (rng.nextDouble() - 0.5) * 0.04;
      canvas.drawRect(
        Rect.fromLTWH(col * sq, row * sq, sq, sq),
        Paint()..color = _tone(light ? _Wool.oatmeal : _Wool.plum, jitter),
      );
    }
  }

  // The nap: pale fibres, one texture shifted per square so neighbours
  // differ. Laid heavier on the oatmeal so both felts show the same nap.
  final nap = _smooth(24, 64, sq);
  if (nap > 0) {
    final image = _Nap.image;
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        final shift = Float64List.fromList([
          1, 0, 0, 0, //
          0, 1, 0, 0,
          0, 0, 1, 0,
          rng.nextDouble() * _Nap.size, rng.nextDouble() * _Nap.size, 0, 1,
        ]);
        canvas.drawRect(
          Rect.fromLTWH(col * sq, row * sq, sq, sq),
          Paint()
            ..shader = ImageShader(
              image,
              TileMode.repeated,
              TileMode.repeated,
              shift,
            )
            ..color = Color.fromRGBO(
              0,
              0,
              0,
              nap * (lightAt(col, row) ? 0.85 : 0.5),
            ),
        );
      }
    }
  }

  // The pillow of each square: the wadding rises between the seams, so a
  // square's upper and left margins face the light and its lower and right
  // margins turn from it.
  final puff = _smooth(12, 40, sq);
  if (puff > 0) {
    const white = Color(0xFFFFFFFF);
    const black = Color(0xFF000000);
    Paint band(Offset from, Offset to, Color c, double a) =>
        Paint()
          ..shader = Gradient.linear(
            from,
            to,
            [
              c.withValues(alpha: a * puff),
              c.withValues(alpha: a * puff * 0.3),
              c.withValues(alpha: 0),
            ],
            const [0, 0.4, 1],
          );
    final top = band(Offset.zero, const Offset(0, 0.3), white, 0.14);
    final left = band(Offset.zero, const Offset(0.3, 0), white, 0.1);
    final bottom = band(const Offset(0, 1), const Offset(0, 0.6), black, 0.18);
    final right = band(const Offset(1, 0), const Offset(0.6, 0), black, 0.12);
    const unit = Rect.fromLTWH(0, 0, 1, 1);
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        canvas.save();
        canvas.translate(col * sq, row * sq);
        canvas.scale(sq);
        canvas.drawRect(unit, top);
        canvas.drawRect(unit, left);
        canvas.drawRect(unit, bottom);
        canvas.drawRect(unit, right);
        canvas.restore();
      }
    }
  }

  // The seams: where two squares are pieced, the felt rolls down into a
  // crease, and the square beyond catches the light on its near lip. Kept
  // down to feed boards: it is what says "quilt" at 22 px.
  if (sq >= 18) {
    final w = math.max(1.0, sq * 0.014);
    final crease = Paint()..color = const Color(0x4D15110B);
    final lip = Paint()..color = const Color(0x1FFFF8EA);
    if (sq >= 48) {
      crease.maskFilter = MaskFilter.blur(BlurStyle.normal, sq * 0.004);
    }
    for (var k = 1; k < 8; k++) {
      final x = k * sq;
      canvas.drawRect(Rect.fromLTWH(x - w / 2, 0, w, side), crease);
      canvas.drawRect(Rect.fromLTWH(0, x - w / 2, side, w), crease);
      canvas.drawRect(Rect.fromLTWH(x + w / 2, 0, w * 0.9, side), lip);
      canvas.drawRect(Rect.fromLTWH(0, x + w / 2, side, w * 0.9), lip);
    }
  }

  // The ties: at every corner where four squares meet, undyed wool is
  // taken down through the quilt and up again, knotted, and its ends cut
  // short. The knot pulls a dimple into the wadding. Below 84 px squares
  // the ties would only be specks between the pieces; the seams carry the
  // quilt there.
  if (sq >= 84) {
    final tw = math.max(1.5, sq * 0.026); // the yarn
    final holes = <double>[];
    final shadow = <double>[];
    final yarn = <double>[];
    final tails = <double>[];
    final tips = <double>[];
    final fray = <double>[];
    final knots = <Offset>[];
    void add(List<double> into, Offset p, Offset q) =>
        into.addAll([p.dx, p.dy, q.dx, q.dy]);
    final drop = Offset(tw * 0.3, tw * 0.42);
    final dimple = sq * 0.2;
    for (var i = 1; i < 8; i++) {
      for (var j = 1; j < 8; j++) {
        final p =
            Offset(i * sq, j * sq) +
            Offset(
              (rng.nextDouble() - 0.5) * sq * 0.014,
              (rng.nextDouble() - 0.5) * sq * 0.014,
            );
        // The dimple: the slope above and left of the knot turns from the
        // light, the slope below and right of it toward it.
        canvas.drawCircle(
          p - Offset(dimple * 0.2, dimple * 0.2),
          dimple,
          Paint()
            ..shader = Gradient.radial(
              p - Offset(dimple * 0.2, dimple * 0.2),
              dimple,
              const [Color(0x3315110B), Color(0x1415110B), Color(0x0015110B)],
              const [0, 0.45, 1],
            ),
        );
        canvas.drawCircle(
          p + Offset(dimple * 0.34, dimple * 0.34),
          dimple * 0.62,
          Paint()
            ..shader = Gradient.radial(
              p + Offset(dimple * 0.34, dimple * 0.34),
              dimple * 0.62,
              const [Color(0x14FFF8EA), Color(0x00FFF8EA)],
            ),
        );
        final ang = -math.pi / 4 + (rng.nextDouble() - 0.5) * 0.4;
        final v = _turn(Offset(sq * 0.046, 0), ang);
        holes.addAll([p.dx - v.dx, p.dy - v.dy, p.dx + v.dx, p.dy + v.dy]);
        add(yarn, p - v * 0.72, p + v * 0.72);
        add(shadow, p - v * 0.72 + drop, p + v * 0.72 + drop);
        // The two cut ends, cut short and splayed across the stitch, a
        // little bent; the wool opens out where the scissors cut it.
        for (final sgn in const [-1.0, 1.0]) {
          final ta = ang + math.pi / 2 * sgn + (rng.nextDouble() - 0.5) * 0.8;
          final d = Offset(math.cos(ta), math.sin(ta));
          final len = sq * (0.045 + rng.nextDouble() * 0.02);
          final bend =
              Offset(-d.dy, d.dx) * (len * (rng.nextDouble() - 0.5) * 0.3);
          final mid = p + d * (len * 0.55) + bend;
          final end = p + d * len + bend * 0.4;
          add(tails, p, mid);
          add(tips, mid, end);
          add(shadow, p + drop, mid + drop);
          add(shadow, mid + drop, end + drop);
          if (sq >= 128) {
            final dir = (end - mid) / math.max((end - mid).distance, 1e-6);
            for (final spread in const [-0.5, 0.0, 0.45]) {
              add(fray, end, end + _turn(dir, spread) * (tw * 0.9));
            }
          }
        }
        knots.add(p);
      }
    }
    final pen = Paint()..strokeCap = StrokeCap.round;
    canvas.drawRawPoints(
      PointMode.points,
      Float32List.fromList(holes),
      pen
        ..strokeWidth = tw * 1.2
        ..color = const Color(0x5215110B),
    );
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(shadow),
      pen
        ..strokeWidth = tw * 0.9
        ..color = const Color(0x52140F08),
    );
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(yarn),
      pen
        ..strokeWidth = tw
        ..color = _Wool.yarn,
    );
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(tails),
      pen
        ..strokeWidth = tw * 0.82
        ..color = _Wool.yarn,
    );
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(tips),
      pen
        ..strokeWidth = tw * 0.64
        ..color = _Wool.yarn,
    );
    if (fray.isNotEmpty) {
      canvas.drawRawPoints(
        PointMode.lines,
        Float32List.fromList(fray),
        pen
          ..strokeWidth = tw * 0.2
          ..color = _Wool.yarn.withValues(alpha: 0.8),
      );
    }
    final knot = Paint()..color = _Wool.yarn;
    final knotShade = Paint()..color = const Color(0x47140F08);
    final knotLit = Paint()..color = const Color(0x66FFFFFF);
    final knotCrease = Paint()..color = const Color(0x2E3A3026);
    for (final k in knots) {
      canvas.drawCircle(k + drop * 0.7, tw * 1.05, knotShade);
      canvas.drawCircle(k, tw * 1.05, knot);
      // The two loops of the knot: a crease across it, a lit turn.
      canvas.drawCircle(k + Offset(tw * 0.32, tw * 0.3), tw * 0.5, knotCrease);
      canvas.drawCircle(k - Offset(tw * 0.34, tw * 0.36), tw * 0.36, knotLit);
    }
  }
}

/// A square of felt nap: short pale fibres, a little bent, and a faint
/// unevenness of density, repeated across the quilt.
abstract final class _Nap {
  static const double size = 160;
  static Image? _image;

  static Image get image => _image ??= _build();

  static Image _build() {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rng = math.Random(17);
    const wraps = [
      Offset(-size, -size), Offset(0, -size), Offset(size, -size), //
      Offset(-size, 0), Offset.zero, Offset(size, 0),
      Offset(-size, size), Offset(0, size), Offset(size, size),
    ];
    // Clouds: felt is never quite even.
    for (var i = 0; i < 26; i++) {
      final p = Offset(rng.nextDouble() * size, rng.nextDouble() * size);
      final r = 10 + rng.nextDouble() * 22;
      final paint =
          Paint()
            ..color = const Color(0x08FFFFFF)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.7);
      for (final w in wraps) {
        c.drawCircle(p + w, r, paint);
      }
    }
    // Fibres: fine, a little bent, lying every way.
    final fibres = <double>[];
    for (var i = 0; i < 3600; i++) {
      final p = Offset(rng.nextDouble() * size, rng.nextDouble() * size);
      final a = rng.nextDouble() * math.pi;
      final len = 1.6 + rng.nextDouble() * 3.0;
      final d = Offset(math.cos(a), math.sin(a)) * (len / 2);
      final bend = Offset(-d.dy, d.dx) * ((rng.nextDouble() - 0.5) * 0.8);
      for (final w in wraps) {
        final q = p + w;
        if (q.dx < -8 || q.dy < -8 || q.dx > size + 8 || q.dy > size + 8) {
          continue;
        }
        final s = q - d;
        final m = q + bend;
        final e = q + d;
        fibres.addAll([s.dx, s.dy, m.dx, m.dy, m.dx, m.dy, e.dx, e.dy]);
      }
    }
    c.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(fibres),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 0.6
        ..color = const Color(0x1EFFFAF0),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.toInt(), size.toInt());
    picture.dispose();
    return image;
  }
}
