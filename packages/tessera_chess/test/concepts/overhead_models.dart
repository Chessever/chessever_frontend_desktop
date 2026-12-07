// Plan-view geometry for the "Overhead" concept: every piece is a real
// turned (lathe) object plus a few carved extras, described as a height
// field seen straight down from a camera over the board.
//
// Units: one square = 1.0. x right, y down (screen), z up toward the camera.
// The height field is what a top-down camera sees: for each (x, y), the
// highest point of the solid above it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double smoothstep(double e0, double e1, double x) {
  final t = clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double mix(double a, double b, double t) => a + (b - a) * t;

/// Smooth maximum: joins two carved masses without a hard crease.
double smax(double a, double b, double k) {
  final h = clamp01(0.5 + 0.5 * (a - b) / k);
  return mix(b, a, h) + k * h * (1 - h);
}

/// A turned profile: (z, r) points from the foot up to the finial.
///
/// From above, a lathe object shows, at each distance from its axis, the
/// highest of its rings that reach that far out. [planHeight] is that.
final class Lathe {
  Lathe(List<List<double>> points) {
    final zs = <double>[];
    final rs = <double>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i], b = points[i + 1];
      const steps = 24;
      for (var s = 0; s < steps; s++) {
        final t = s / steps;
        zs.add(mix(a[0], b[0], t));
        rs.add(mix(a[1], b[1], t));
      }
    }
    zs.add(points.last[0]);
    rs.add(points.last[1]);

    // Plan table: max z among profile samples whose radius reaches rho.
    final raw = Float64List(_n + 1);
    for (var k = 0; k <= _n; k++) {
      final rho = k / _n * _maxR;
      var best = 0.0;
      for (var i = 0; i + 1 < zs.length; i++) {
        final r0 = rs[i], r1 = rs[i + 1];
        final z0 = zs[i], z1 = zs[i + 1];
        if (r0 >= rho && z0 > best) best = z0;
        if (r1 >= rho && z1 > best) best = z1;
        if ((r0 - rho) * (r1 - rho) < 0) {
          final t = (rho - r0) / (r1 - r0);
          final z = mix(z0, z1, t);
          if (z > best) best = z;
        }
      }
      raw[k] = best;
    }
    // Round every turned edge a little (a real lathe leaves no knife edge).
    _plan = Float64List(_n + 1);
    const w = 3;
    for (var k = 0; k <= _n; k++) {
      var sum = 0.0, n = 0;
      for (var j = -w; j <= w; j++) {
        final q = k + j;
        if (q < 0 || q > _n) continue;
        sum += raw[q];
        n++;
      }
      _plan[k] = raw[k] <= 0 ? 0 : sum / n;
    }

    // Radius at height, for the 3D (tilted) view: the widest ring at z.
    top = zs.reduce(math.max);
    _rAtZ = Float64List(_nz + 1);
    for (var k = 0; k <= _nz; k++) {
      final z = k / _nz * top;
      var best = 0.0;
      for (var i = 0; i + 1 < zs.length; i++) {
        final z0 = zs[i], z1 = zs[i + 1];
        if ((z0 - z) * (z1 - z) <= 0 && z0 != z1) {
          final t = (z - z0) / (z1 - z0);
          final r = mix(rs[i], rs[i + 1], t);
          if (r > best) best = r;
        }
      }
      _rAtZ[k] = best;
    }
  }

  static const int _n = 2048;
  static const int _nz = 2048;
  static const double _maxR = 0.5;

  late final Float64List _plan;
  late final Float64List _rAtZ;
  late final double top;

  double planHeight(double rho) {
    if (rho >= _maxR) return 0;
    final f = rho / _maxR * _n;
    final i = f.floor();
    final t = f - i;
    return mix(_plan[i], _plan[math.min(i + 1, _n)], t);
  }

  double radiusAt(double z) {
    if (z < 0 || z > top) return 0;
    final f = z / top * _nz;
    final i = f.floor();
    return mix(_rAtZ[i], _rAtZ[math.min(i + 1, _nz)], f - i);
  }
}

/// A rounded slab foot: the base every piece stands on.
List<List<double>> foot(double r, double h) => [
  [0.0, r - 0.014],
  [0.004, r - 0.004],
  [0.012, r],
  [h - 0.016, r],
  [h - 0.006, r - 0.006],
  [h, r - 0.02],
];

List<List<double>> ball(double zc, double radius, {double from = -55}) => [
  for (var a = from; a <= 90.0; a += 7.5)
    [
      zc + radius * math.sin(a * math.pi / 180),
      radius * math.cos(a * math.pi / 180),
    ],
];

/// One piece seen from above.
abstract class PlanPiece {
  /// Footprint radius (the foot).
  double get footRadius;

  /// Highest point.
  double get top;

  /// Height field, piece centred at the origin. White pieces face up (-y).
  double height(double x, double y);

  /// Solid test in the piece's own frame (z up from the board), used to
  /// render the piece tilted (the king toppling).
  bool inside(double x, double y, double z) =>
      math.sqrt(x * x + y * y) < radiusAt(z);

  double radiusAt(double z) => 0;
}

final class PawnPlan extends PlanPiece {
  final Lathe lathe = Lathe([
    ...foot(0.268, 0.062),
    [0.066, 0.232],
    [0.074, 0.236],
    [0.084, 0.232],
    [0.092, 0.214],
    [0.12, 0.178],
    [0.17, 0.142],
    [0.24, 0.116],
    [0.31, 0.100],
    [0.345, 0.098],
    [0.352, 0.15],
    [0.36, 0.163],
    [0.384, 0.163],
    [0.392, 0.152],
    [0.40, 0.10],
    [0.415, 0.086],
    ...ball(0.525, 0.122),
  ]);

  @override
  double get footRadius => 0.268;
  @override
  double get top => lathe.top;
  @override
  double height(double x, double y) =>
      lathe.planHeight(math.sqrt(x * x + y * y));
  @override
  double radiusAt(double z) => lathe.radiusAt(z);
}

/// The rook: a squat turned tower with a crenellated ring, hollow inside.
final class RookPlan extends PlanPiece {
  RookPlan({this.crenels = 6});
  final int crenels;

  final Lathe lathe = Lathe([
    ...foot(0.318, 0.064),
    [0.07, 0.284],
    [0.076, 0.290],
    [0.088, 0.286],
    [0.096, 0.268],
    [0.12, 0.240],
    [0.17, 0.220],
    [0.26, 0.210],
    [0.44, 0.205],
    [0.56, 0.204],
    [0.565, 0.226],
    [0.575, 0.234],
    [0.592, 0.234],
    [0.60, 0.226],
    [0.605, 0.214],
    [0.62, 0.214],
    [0.63, 0.236],
    [0.74, 0.244],
  ]);

  static const double outer = 0.244;
  static const double inner = 0.142;
  static const double wallTop = 0.80;
  static const double crenelFloor = 0.705;
  static const double well = 0.69;

  @override
  double get footRadius => 0.318;
  @override
  double get top => wallTop;

  @override
  double height(double x, double y) {
    final rho = math.sqrt(x * x + y * y);
    final base = lathe.planHeight(rho);
    if (rho > outer) return base;
    if (rho < inner - 0.012) {
      // The well: a shallow dish inside the ring.
      return well + 0.02 * (rho / inner) * (rho / inner);
    }
    // The ring: merlons and crenels. Crenels centred top, bottom and on the
    // diagonals so the ring sits symmetric about the vertical.
    final theta = math.atan2(y, x);
    final period = 2 * math.pi / crenels;
    var a = (theta - math.pi / 2) % period;
    if (a < 0) a += period;
    final fromCrenel = math.min(a, period - a) * rho; // arc distance
    final halfGap = crenels <= 4 ? 0.05 : 0.034;
    final merlon = smoothstep(halfGap - 0.006, halfGap + 0.006, fromCrenel);
    var h = mix(crenelFloor, wallTop, merlon);
    // Round the top edges of the ring, inside and out.
    final edgeOut = smoothstep(0.0, 0.012, outer - rho);
    final edgeIn = smoothstep(0.0, 0.012, rho - inner + 0.012);
    final edge = math.min(edgeOut, edgeIn);
    h = mix(math.max(base, well + 0.02), h, math.sqrt(edge));
    return math.max(h, base);
  }

  @override
  double radiusAt(double z) => lathe.radiusAt(z);
}

/// The bishop: a turned stem carrying a mitre that is a lens in plan, long
/// axis on the "/" diagonal (the way it moves), split by its cleft.
final class BishopPlan extends PlanPiece {
  final Lathe stem = Lathe([
    ...foot(0.296, 0.062),
    [0.068, 0.262],
    [0.076, 0.266],
    [0.086, 0.26],
    [0.094, 0.244],
    [0.13, 0.196],
    [0.19, 0.152],
    [0.27, 0.122],
    [0.37, 0.104],
    [0.43, 0.098],
    [0.436, 0.15],
    [0.444, 0.166],
    [0.464, 0.166],
    [0.472, 0.152],
    [0.478, 0.13],
    [0.484, 0.140],
    [0.494, 0.140],
    [0.50, 0.12],
    [0.51, 0.095],
  ]);

  final Lathe mitre = Lathe([
    [0.51, 0.10],
    [0.56, 0.135],
    [0.63, 0.158],
    [0.71, 0.158],
    [0.79, 0.136],
    [0.87, 0.098],
    [0.93, 0.058],
    [0.965, 0.026],
    [0.975, 0.0],
  ]);

  final Lathe finial = Lathe(ball(1.0, 0.040, from: -70));

  @override
  double get footRadius => 0.296;
  @override
  double get top => 1.04;

  @override
  double height(double x, double y) {
    final rho = math.sqrt(x * x + y * y);
    var h = stem.planHeight(rho);
    // "/" axis in screen space (y down): (1, -1).
    const c = 0.70710678;
    final a = (x - y) * c;
    final b = (x + y) * c;
    final rl = math.sqrt((a / 1.24) * (a / 1.24) + (b / 0.80) * (b / 0.80));
    var m = mitre.planHeight(rl);
    if (m > 0) {
      // The cleft: a V cut along the long axis, deepest near the crown.
      final depth = 0.15 * smoothstep(0.60, 0.94, m);
      final v = clamp01(1 - b.abs() / 0.024);
      m -= depth * v * v;
      h = math.max(h, m);
    }
    final f = finial.planHeight(rho);
    if (f > 0) h = math.max(h, f);
    return h;
  }
}

/// The knight: the one directional piece. A horse's head seen from above:
/// ears, forehead, the long nose, the carved mane running down the neck.
final class KnightPlan extends PlanPiece {
  final Lathe body = Lathe([
    ...foot(0.298, 0.062),
    [0.068, 0.262],
    [0.076, 0.266],
    [0.086, 0.26],
    [0.094, 0.244],
    [0.12, 0.214],
    [0.17, 0.192],
    [0.22, 0.186],
    [0.25, 0.19],
    [0.27, 0.18],
    [0.28, 0.0],
  ]);

  @override
  double get footRadius => 0.298;
  @override
  double get top => 0.98;

  static double _capsule(
    double s,
    double f,
    double f0,
    double f1,
    double r0,
    double r1,
    double z0,
    double z1,
    double zLow,
  ) {
    double dist, r, u;
    if (f < f0) {
      dist = math.sqrt(s * s + (f - f0) * (f - f0));
      r = r0;
      u = 0;
    } else if (f > f1) {
      dist = math.sqrt(s * s + (f - f1) * (f - f1));
      r = r1;
      u = 1;
    } else {
      u = (f - f0) / (f1 - f0);
      r = mix(r0, r1, u);
      dist = s.abs();
    }
    if (dist >= r) return -1;
    final q = dist / r;
    return zLow + (mix(z0, z1, u) - zLow) * math.sqrt(1 - q * q);
  }

  static double _cap(
    double s,
    double f,
    double cs,
    double cf,
    double rs,
    double rf,
    double zLow,
    double zTop,
  ) {
    final a = (s - cs) / rs, b = (f - cf) / rf;
    final e = a * a + b * b;
    if (e >= 1) return -1;
    return zLow + (zTop - zLow) * math.sqrt(1 - e);
  }

  @override
  double height(double x, double y) {
    final s = x;
    final f = -y; // forward
    var h = body.planHeight(math.sqrt(x * x + y * y));

    // Masses of the head, joined smoothly: cranium, the two eye bulges,
    // the face tapering to the muzzle, the neck falling back to the foot.
    final masses = <double>[
      _cap(s, f, 0, -0.012, 0.098, 0.098, 0.50, 0.915),
      _cap(s, f, -0.088, 0.028, 0.040, 0.050, 0.55, 0.835),
      _cap(s, f, 0.088, 0.028, 0.040, 0.050, 0.55, 0.835),
      _capsule(s, f, 0.02, 0.19, 0.080, 0.058, 0.885, 0.755, 0.45),
      _cap(s, f, 0, 0.212, 0.070, 0.060, 0.42, 0.738),
      _capsule(s, f, -0.225, -0.05, 0.108, 0.090, 0.50, 0.86, 0.26),
    ];
    var m = -1.0;
    for (final v in masses) {
      if (v <= 0) continue;
      m = m <= 0 ? v : smax(m, v, 0.028);
    }
    if (m > 0) {
      // Mane: a notched crest down the back of the neck.
      if (f < -0.05 && s.abs() < 0.034) {
        final across = 1 - (s / 0.034) * (s / 0.034);
        final notch = 0.5 + 0.5 * math.cos(2 * math.pi * (f + 0.05) / 0.04);
        final fade =
            smoothstep(-0.275, -0.22, f) * smoothstep(-0.03, -0.075, f);
        m += 0.045 * math.sqrt(across) * (0.35 + 0.65 * notch) * fade;
      }
      // Nostrils.
      for (final side in const [-1.0, 1.0]) {
        final nx = s - side * 0.034, ny = f - 0.238;
        final n = (nx * nx + ny * ny) / (0.017 * 0.017);
        if (n < 1) m -= 0.035 * (1 - n);
      }
      // A faint groove down the nose bridge.
      if (f > 0.03 && f < 0.17) {
        final g = clamp01(1 - s.abs() / 0.014);
        m -= 0.010 * g * smoothstep(0.03, 0.07, f) * smoothstep(0.17, 0.13, f);
      }
      h = math.max(h, m);
    }
    // Ears: two pricked cones behind the forehead.
    for (final side in const [-1.0, 1.0]) {
      final ex = s - side * 0.050, ey = f + 0.058;
      final d = math.sqrt(ex * ex + ey * ey * 0.6);
      const r = 0.037;
      if (d < r) {
        final cone = 0.88 + 0.13 * (1 - d / r);
        h = math.max(h, cone);
      }
    }
    return h;
  }
}

/// The queen: a coronet of beads around a domed crown and a finial ball.
final class QueenPlan extends PlanPiece {
  QueenPlan({this.beads = 8});
  final int beads;

  final Lathe lathe = Lathe([
    ...foot(0.350, 0.068),
    [0.072, 0.31],
    [0.080, 0.316],
    [0.092, 0.31],
    [0.10, 0.288],
    [0.14, 0.236],
    [0.22, 0.18],
    [0.34, 0.145],
    [0.50, 0.124],
    [0.66, 0.116],
    [0.672, 0.17],
    [0.682, 0.182],
    [0.704, 0.182],
    [0.714, 0.17],
    [0.72, 0.13],
    [0.75, 0.124],
    [0.82, 0.14],
    [0.90, 0.168],
    [0.97, 0.198],
    [1.01, 0.214],
    [1.022, 0.212],
    [1.028, 0.196],
    [1.04, 0.184],
    [1.07, 0.158],
    [1.10, 0.118],
    [1.12, 0.07],
    [1.128, 0.03],
    ...ball(1.165, 0.052, from: -40),
  ]);

  @override
  double get footRadius => 0.350;
  @override
  double get top => 1.22;

  @override
  double height(double x, double y) {
    final rho = math.sqrt(x * x + y * y);
    var h = lathe.planHeight(rho);
    // Coronet beads on the rim.
    final theta = math.atan2(y, x);
    final period = 2 * math.pi / beads;
    var a = (theta - math.pi / 2 + period / 2) % period;
    if (a < 0) a += period;
    final k = ((theta - math.pi / 2 + period / 2) / period).floor();
    final ang = math.pi / 2 - period / 2 + (k + 0.5) * period;
    final bx = x - 0.196 * math.cos(ang), by = y - 0.196 * math.sin(ang);
    final d2 = bx * bx + by * by;
    const br = 0.040;
    if (d2 < br * br) {
      final z = 1.085 + math.sqrt(br * br - d2);
      h = math.max(h, z);
    }
    return h;
  }
}

/// The king: the tallest piece, a plain crown rim around a dome, an orb,
/// and a cross pattée that reads as a plus from above.
final class KingPlan extends PlanPiece {
  KingPlan({this.crossScale = 1.0});
  final double crossScale;

  final Lathe lathe = Lathe([
    ...foot(0.372, 0.072),
    [0.076, 0.33],
    [0.084, 0.336],
    [0.096, 0.33],
    [0.104, 0.31],
    [0.15, 0.25],
    [0.24, 0.19],
    [0.38, 0.152],
    [0.58, 0.128],
    [0.76, 0.12],
    [0.772, 0.176],
    [0.782, 0.188],
    [0.806, 0.188],
    [0.816, 0.176],
    [0.822, 0.134],
    [0.86, 0.128],
    [0.94, 0.15],
    [1.03, 0.19],
    [1.10, 0.216],
    [1.122, 0.222],
    [1.136, 0.218],
    [1.142, 0.204],
    [1.15, 0.192],
    [1.19, 0.168],
    [1.24, 0.124],
    [1.27, 0.08],
    [1.286, 0.04],
    [1.29, 0.0],
  ]);

  final Lathe orb = Lathe(ball(1.30, 0.046, from: -50));

  @override
  double get footRadius => 0.372;
  @override
  double get top => 1.46;

  double _crossArm(double along, double across) {
    final len = 0.108 * crossScale;
    if (along.abs() > len) return -1;
    // Pattée: arms flare toward their ends.
    final t = along.abs() / len;
    final half = (0.024 + 0.022 * t * t) * crossScale;
    if (across.abs() > half) return -1;
    // Rounded top edges.
    final e = math.min(half - across.abs(), len - along.abs());
    const b = 0.012;
    final ee = math.min(e, b);
    return 1.44 - b + math.sqrt(b * b - (b - ee) * (b - ee));
  }

  @override
  double height(double x, double y) {
    final rho = math.sqrt(x * x + y * y);
    var h = lathe.planHeight(rho);
    final o = orb.planHeight(rho);
    if (o > h) h = o;
    final c1 = _crossArm(x, y);
    final c2 = _crossArm(y, x);
    final c = math.max(c1, c2);
    if (c > h) h = c;
    return h;
  }

  @override
  double radiusAt(double z) {
    final r = lathe.radiusAt(z);
    if (z > 1.25 && z < 1.35) return math.max(r, 0.046);
    if (z >= 1.35 && z < 1.44) return 0.026;
    return r;
  }

  @override
  bool inside(double x, double y, double z) {
    final rho = math.sqrt(x * x + y * y);
    if (z <= 1.29) return rho < lathe.radiusAt(z);
    final dz = z - 1.30;
    if (rho * rho + dz * dz < 0.046 * 0.046) return true;
    // The finial: a short stem carrying four flat arms (the plus seen from
    // above).
    if (z > 1.30 && z < 1.44 && x.abs() < 0.026 && y.abs() < 0.026) {
      return true;
    }
    if (z > 1.38 && z < 1.44) {
      final arm = 0.108 * crossScale;
      if (x.abs() < arm && y.abs() < 0.036) return true;
      if (y.abs() < arm && x.abs() < 0.036) return true;
    }
    return false;
  }
}
