// Software renderer for the "Overhead" concept. Everything here is what the
// package would bake once per size into its atlas and surface textures:
// pieces are height fields shaded by one sun (self-shadowing, occlusion,
// stone materials), cast shadows are separate alpha sprites, and the board
// is a stone slab lit by the same sun with a directional falloff.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'overhead_models.dart';

final class Rgb {
  const Rgb(this.r, this.g, this.b);
  final double r, g, b;
  Rgb operator *(double k) => Rgb(r * k, g * k, b * k);
  Rgb mul(Rgb o) => Rgb(r * o.r, g * o.g, b * o.b);
  Rgb operator +(Rgb o) => Rgb(r + o.r, g + o.g, b + o.b);
  static Rgb srgb(int r, int g, int b) =>
      Rgb(toLinear(r), toLinear(g), toLinear(b));
}

double toLinear(int c) {
  final v = c / 255.0;
  return v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double toSrgb(double v) {
  if (v <= 0) return 0;
  if (v >= 1) return 1;
  return v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
}

/// Exposure with a soft shoulder, then sRGB. Display value 0..1.
double tone(double v) {
  const knee = 0.78;
  if (v > knee) {
    v = knee + (1 - knee) * (1 - math.exp(-(v - knee) / (1 - knee)));
  }
  return toSrgb(v);
}

/// The one light: a sun through a window to the upper left.
final class Sun {
  const Sun({
    this.azimuth = -2.20, // direction toward the light, screen space
    this.elevation = 0.89, // ~51 degrees
    this.color = const Rgb(1.0, 0.91, 0.765),
    this.intensity = 1.06,
    this.sky = const Rgb(0.76, 0.82, 0.84),
    this.skyIntensity = 0.40,
    this.softness = 14,
  });

  final double azimuth;
  final double elevation;
  final Rgb color;
  final double intensity;
  final Rgb sky;
  final double skyIntensity;

  /// Penumbra sharpness (larger = sharper).
  final double softness;

  double get lx => math.cos(azimuth);
  double get ly => math.sin(azimuth);
  double get sinE => math.sin(elevation);
  double get cosE => math.cos(elevation);
  double get tanE => math.tan(elevation);
  double get cotE => 1 / math.tan(elevation);

  Sun copyWith({
    double? azimuth,
    double? elevation,
    Rgb? color,
    double? intensity,
  }) => Sun(
    azimuth: azimuth ?? this.azimuth,
    elevation: elevation ?? this.elevation,
    color: color ?? this.color,
    intensity: intensity ?? this.intensity,
    sky: sky,
    skyIntensity: skyIntensity,
    softness: softness,
  );

  String get key =>
      '${azimuth.toStringAsFixed(3)}/${elevation.toStringAsFixed(3)}/'
      '${color.r.toStringAsFixed(2)}${color.g.toStringAsFixed(2)}${color.b.toStringAsFixed(2)}';
}

/// A stone the pieces are cut from.
final class Stone {
  const Stone({
    required this.albedo,
    this.wrap = 0.0,
    this.specular = 0.04,
    this.shininess = 24,
    this.fresnel = 0.0,
    this.veins = 0.0,
  });
  final Rgb albedo;

  /// Light wrapping past the terminator (marble's soft translucency).
  final double wrap;
  final double specular;
  final double shininess;

  /// Strength of the room reflected at grazing angles (polish).
  final double fresnel;

  /// Faint marble veining.
  final double veins;
}

const Stone whiteMarble = Stone(
  albedo: Rgb(0.76, 0.75, 0.72),
  wrap: 0.32,
  specular: 0.10,
  shininess: 28,
  fresnel: 0.10,
  veins: 0.06,
);

const Stone blackStone = Stone(
  albedo: Rgb(0.020, 0.0205, 0.021),
  wrap: 0.0,
  specular: 0.85,
  shininess: 70,
  fresnel: 0.55,
);

/// An RGBA (premultiplied) sprite with the piece centre at (ox, oy) pixels.
final class Sprite {
  Sprite(this.rgba, this.w, this.h, this.ox, this.oy);
  final Uint8List rgba;
  final int w, h;
  final double ox, oy;
}

// ---------------------------------------------------------------- noise

double _hash(int x, int y, int seed) {
  var h = x * 374761393 + y * 668265263 + seed * 2147483647;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0xffffff) / 0xffffff;
}

double vnoise(double x, double y, [int seed = 0]) {
  final xi = x.floor(), yi = y.floor();
  final xf = x - xi, yf = y - yi;
  final u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf);
  final a = _hash(xi, yi, seed), b = _hash(xi + 1, yi, seed);
  final c = _hash(xi, yi + 1, seed), d = _hash(xi + 1, yi + 1, seed);
  return mix(mix(a, b, u), mix(c, d, u), v);
}

double fbm(double x, double y, int seed, [int octaves = 4]) {
  var sum = 0.0, amp = 0.5, norm = 0.0;
  for (var i = 0; i < octaves; i++) {
    sum += amp * vnoise(x, y, seed + i * 17);
    norm += amp;
    amp *= 0.5;
    x *= 2.03;
    y *= 2.03;
  }
  return sum / norm;
}

// ------------------------------------------------------- height grids

/// A height field sampled on a grid over [-half, half]^2.
final class HeightGrid {
  HeightGrid(
    PlanPiece piece, {
    required this.n,
    this.half = 0.5,
    bool flip = false,
  }) : d = 2 * half / n,
       h = Float32List((n + 2 * margin) * (n + 2 * margin)) {
    final stride = n + 2 * margin;
    for (var j = 0; j < stride; j++) {
      final y = -half + (j - margin + 0.5) * d;
      for (var i = 0; i < stride; i++) {
        final x = -half + (i - margin + 0.5) * d;
        final v = piece.height(x, flip ? -y : y);
        h[j * stride + i] = v > 0 ? v : 0;
        if (v > maxH) maxH = v;
      }
    }
  }

  /// A grid built from an explicit sampler (for tilted solids).
  HeightGrid.fromSampler(
    double Function(double x, double y) f, {
    required this.n,
    this.half = 0.5,
  }) : d = 2 * half / n,
       h = Float32List((n + 2 * margin) * (n + 2 * margin)) {
    final stride = n + 2 * margin;
    for (var j = 0; j < stride; j++) {
      final y = -half + (j - margin + 0.5) * d;
      for (var i = 0; i < stride; i++) {
        final x = -half + (i - margin + 0.5) * d;
        final v = f(x, y);
        h[j * stride + i] = v > 0 ? v : 0;
        if (v > maxH) maxH = v;
      }
    }
  }

  static const int margin = 3;
  final int n;
  final double half;
  final double d;
  final Float32List h;
  double maxH = 0;

  int get stride => n + 2 * margin;

  double at(int i, int j) => h[(j + margin) * stride + (i + margin)];

  /// Bilinear height at a point in square units.
  double sample(double x, double y) {
    final fx = (x + half) / d - 0.5 + margin;
    final fy = (y + half) / d - 0.5 + margin;
    final ix = fx.floor(), iy = fy.floor();
    if (ix < 0 || iy < 0 || ix >= stride - 1 || iy >= stride - 1) return 0;
    final tx = fx - ix, ty = fy - iy;
    final s = stride;
    final a = h[iy * s + ix], b = h[iy * s + ix + 1];
    final c = h[(iy + 1) * s + ix], e = h[(iy + 1) * s + ix + 1];
    return (a + (b - a) * tx) + ((c + (e - c) * tx) - (a + (b - a) * tx)) * ty;
  }

  /// Soft shadow toward the sun from (x, y, z): 1 lit .. 0 occluded.
  double shadow(double x, double y, double z, Sun sun, {double bias = 0.004}) {
    final lx = sun.lx, ly = sun.ly, tanE = sun.tanE;
    final step = math.max(d * 1.2, 0.0028);
    final k = sun.softness;
    final lim = half;
    // Only the stretch of the ray over the grid can be occluded: clip the
    // ray to the grid box, and to the height where it clears everything.
    var t0 = 0.0, t1 = (maxH - z - bias) / tanE;
    if (lx.abs() < 1e-9) {
      if (x.abs() > lim) return 1;
    } else {
      final ta = (-lim - x) / lx, tb = (lim - x) / lx;
      t0 = math.max(t0, math.min(ta, tb));
      t1 = math.min(t1, math.max(ta, tb));
    }
    if (ly.abs() < 1e-9) {
      if (y.abs() > lim) return 1;
    } else {
      final ta = (-lim - y) / ly, tb = (lim - y) / ly;
      t0 = math.max(t0, math.min(ta, tb));
      t1 = math.min(t1, math.max(ta, tb));
    }
    if (t0 > t1) return 1;
    var t = math.max(t0, step * 1.5);
    var res = 1.0;
    while (t <= t1) {
      final px = x + lx * t, py = y + ly * t;
      final ray = z + bias + t * tanE;
      final hh = sample(px, py);
      final dz = ray - hh;
      if (dz < 0) return 0;
      final s = k * dz / t;
      if (s < res) res = s;
      t += step;
    }
    return clamp01(res);
  }

  /// Horizon-based ambient occlusion at (x, y, z).
  double occlusion(double x, double y, double z, {double reach = 1.0}) {
    const dirs = 8;
    var occ = 0.0;
    for (var k = 0; k < dirs; k++) {
      final a = k * math.pi * 2 / dirs + 0.3;
      final cx = math.cos(a), cy = math.sin(a);
      var best = 0.0;
      for (final r0 in const [0.010, 0.024, 0.048, 0.090]) {
        final r = r0 * reach;
        final hh = sample(x + cx * r, y + cy * r);
        final slope = (hh - z) / r;
        if (slope > best) best = slope;
      }
      occ += best / math.sqrt(1 + best * best);
    }
    return occ / dirs;
  }
}

// --------------------------------------------------------- piece sprite

/// Renders one piece, lit by [sun], at [px] pixels per square.
Sprite renderPiece(
  PlanPiece piece,
  Stone m,
  Sun sun, {
  required int px,
  bool flip = false,
  int ss = 3,
  HeightGrid? grid,
}) {
  final g = grid ?? HeightGrid(piece, n: px * ss, flip: flip);
  final size = g.n ~/ ss;
  final out = Uint8List(size * size * 4);
  final cosE = sun.cosE, sinE = sun.sinE;
  final lx = sun.lx * cosE, ly = sun.ly * cosE, lz = sinE;
  // Half vector for a camera looking straight down.
  var hx = lx, hy = ly, hz = lz + 1;
  final hl = math.sqrt(hx * hx + hy * hy + hz * hz);
  hx /= hl;
  hy /= hl;
  hz /= hl;
  final lxy = math.sqrt(sun.lx * sun.lx + sun.ly * sun.ly);
  final inv = 1.0 / (2 * g.d);
  const eps = 0.0015;
  final ssn = ss * ss;
  // Room light reflected by polished sides: bright on the window side.
  const window = Rgb(1.0, 0.95, 0.86);
  const room = Rgb(0.035, 0.037, 0.036);

  for (var py = 0; py < size; py++) {
    for (var pxi = 0; pxi < size; pxi++) {
      var r = 0.0, gg = 0.0, b = 0.0, cover = 0;
      for (var sy = 0; sy < ss; sy++) {
        for (var sx = 0; sx < ss; sx++) {
          final i = pxi * ss + sx, j = py * ss + sy;
          final z = g.at(i, j);
          if (z <= eps) continue;
          cover++;
          final x = -g.half + (i + 0.5) * g.d;
          final y = -g.half + (j + 0.5) * g.d;
          final gx = (g.at(i + 1, j) - g.at(i - 1, j)) * inv;
          final gy = (g.at(i, j + 1) - g.at(i, j - 1)) * inv;
          var nx = -gx, ny = -gy, nz = 1.0;
          final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
          nx /= nl;
          ny /= nl;
          nz /= nl;
          final ndl = nx * lx + ny * ly + nz * lz;
          final diffuse = math.max(0.0, (ndl + m.wrap) / (1 + m.wrap));
          final sh = diffuse > 0 ? g.shadow(x, y, z, sun) : 0.0;
          final occ = g.occlusion(x, y, z);
          final ao = 1 - 0.85 * occ;
          // Lower parts of the piece sit nearer the board and get its bounce.
          final skyAmt = sun.skyIntensity * ao * (0.5 + 0.5 * nz);
          final bounce = 0.10 * ao * (1 - nz);
          var vein = 1.0;
          if (m.veins > 0) {
            final vn = fbm(x * 9 + z * 3, y * 9 - z * 2, 7, 3);
            final line = (math.sin((x * 14 + y * 6 + vn * 5) * 2.2)).abs();
            vein = 1 - m.veins * math.pow(1 - line, 10).toDouble();
          }
          final sunAmt = sun.intensity * diffuse * sh;
          double lit(double alb, double sunC, double skyC) =>
              alb * vein * (sunC * sunAmt + skyC * skyAmt + 0.55 * bounce);
          var cr = lit(m.albedo.r, sun.color.r, sun.sky.r);
          var cg = lit(m.albedo.g, sun.color.g, sun.sky.g);
          var cb = lit(m.albedo.b, sun.color.b, sun.sky.b);
          // Specular from the sun.
          final ndh = nx * hx + ny * hy + nz * hz;
          if (ndh > 0 && sh > 0) {
            final s =
                m.specular * math.pow(ndh, m.shininess) * sh * sun.intensity;
            cr += s * sun.color.r;
            cg += s * sun.color.g;
            cb += s * sun.color.b;
          }
          // Polish: the room seen in the steep sides.
          if (m.fresnel > 0) {
            final f = m.fresnel * math.pow(1 - nz, 3.0) * ao;
            final side = math.sqrt(nx * nx + ny * ny);
            var facing = 0.0;
            if (side > 1e-4) {
              facing = clamp01((nx * sun.lx + ny * sun.ly) / (side * lxy));
            }
            final w = facing * facing;
            cr += f * mix(room.r, window.r, w) * 0.55;
            cg += f * mix(room.g, window.g, w) * 0.55;
            cb += f * mix(room.b, window.b, w) * 0.55;
          }
          r += tone(cr);
          gg += tone(cg);
          b += tone(cb);
        }
      }
      final o = (py * size + pxi) * 4;
      if (cover == 0) continue;
      final a = cover / ssn;
      // Premultiplied: average colour of covered samples times coverage.
      out[o] = (r / cover * a * 255).round().clamp(0, 255);
      out[o + 1] = (gg / cover * a * 255).round().clamp(0, 255);
      out[o + 2] = (b / cover * a * 255).round().clamp(0, 255);
      out[o + 3] = (a * 255).round().clamp(0, 255);
    }
  }
  return Sprite(out, size, size, size / 2, size / 2);
}

// -------------------------------------------------------- shadow sprite

/// Shade cast by [piece] on the board, plus contact occlusion at its foot,
/// as a premultiplied dark sprite. Independent of the piece's colour.
Sprite renderShadow(
  PlanPiece piece,
  Sun sun, {
  required int px,
  bool flip = false,
  int ss = 2,
  HeightGrid? grid,
  Rgb tint = const Rgb(0.018, 0.022, 0.024),
  double strength = 1.0,
  double? footOverride,
}) {
  final g = grid ?? HeightGrid(piece, n: px * ss, flip: flip);
  final reach = g.maxH * sun.cotE;
  final sx = -sun.lx * reach, sy = -sun.ly * reach;
  final pad = 0.08;
  final hf = g.half;
  final x0 = math.min(-hf, -hf + sx) - pad, x1 = math.max(hf, hf + sx) + pad;
  final y0 = math.min(-hf, -hf + sy) - pad, y1 = math.max(hf, hf + sy) + pad;
  final w = ((x1 - x0) * px).ceil(), h = ((y1 - y0) * px).ceil();
  final out = Uint8List(w * h * 4);
  final sunGround = sun.intensity * sun.sinE;
  final skyGround = sun.skyIntensity;
  final full = sunGround + skyGround;
  final tr = toSrgb(tint.r), tg = toSrgb(tint.g), tb = toSrgb(tint.b);
  final lx = sun.lx, ly = sun.ly;
  // Ray from a ground point toward the sun crosses the footprint only if
  // its line passes within the foot radius of the axis.
  final foot = (footOverride ?? piece.footRadius) + 0.02;
  for (var j = 0; j < h; j++) {
    for (var i = 0; i < w; i++) {
      var acc = 0.0;
      for (var b = 0; b < ss; b++) {
        for (var a = 0; a < ss; a++) {
          final x = x0 + (i + (a + 0.5) / ss) / px;
          final y = y0 + (j + (b + 0.5) / ss) / px;
          final under = g.sample(x, y);
          double sh, occ;
          if (under > 0.0015) {
            sh = 0;
            occ = 0.55;
          } else {
            // Distance from the axis to the ray's line, and whether the
            // sun side of the ray reaches the piece at all.
            final along = -(x * lx + y * ly);
            final perp = (x * ly - y * lx).abs();
            if (perp > foot || along < -foot) {
              sh = 1;
            } else {
              sh = g.shadow(x, y, 0, sun, bias: 0.0);
            }
            occ =
                (x * x + y * y) < (foot + 0.12) * (foot + 0.12)
                    ? g.occlusion(x, y, 0, reach: 0.7)
                    : 0.0;
          }
          final ao = 1 - 0.9 * occ;
          final f = (skyGround * ao + sunGround * sh) / full;
          acc += f;
        }
      }
      final f = acc / (ss * ss);
      final alpha = clamp01((1 - math.pow(f, 1 / 2.2)) * strength);
      if (alpha <= 0.002) continue;
      final o = (j * w + i) * 4;
      out[o] = (tr * alpha * 255).round();
      out[o + 1] = (tg * alpha * 255).round();
      out[o + 2] = (tb * alpha * 255).round();
      out[o + 3] = (alpha * 255).round();
    }
  }
  return Sprite(out, w, h, -x0 * px, -y0 * px);
}

// ----------------------------------------------------------- the board

/// Board albedos: honed limestone and green-black slate, inlaid.
const Rgb limestone = Rgb(0.355, 0.352, 0.318);
const Rgb slate = Rgb(0.052, 0.062, 0.054);

/// How much brighter the sun is at a point than at the board's centre
/// (window light falls off across the board, away from the light).
double sunFalloff(double u, double v, Sun sun) {
  final s =
      ((u - 0.5) * -sun.lx + (v - 0.5) * -sun.ly) /
      (sun.lx.abs() + sun.ly.abs());
  return 1.0 - 0.30 * s; // s in about [-0.5, 0.5]
}

/// Brightness of a piece standing at (u, v) relative to how it was baked.
double pieceFalloff(double u, double v, Sun sun) {
  final f = sunFalloff(u, v, sun);
  final sunGround = sun.intensity * sun.sinE;
  return (sun.skyIntensity + sunGround * f) / (sun.skyIntensity + sunGround);
}

/// The baked surface: the slab, every square, the light across it.
Uint8List renderBoard(int side, Sun sun, {double radius = 0}) {
  final out = Uint8List(side * side * 4);
  final sq = side / 8;
  final sunGround = sun.intensity * sun.sinE;
  final detail = sq >= 40;
  for (var py = 0; py < side; py++) {
    for (var pxi = 0; pxi < side; pxi++) {
      // Corner rounding (coverage).
      var cover = 1.0;
      if (radius > 0) {
        final cx = (pxi + 0.5).clamp(radius, side - radius);
        final cy = (py + 0.5).clamp(radius, side - radius);
        final dx = pxi + 0.5 - cx, dy = py + 0.5 - cy;
        final dist = math.sqrt(dx * dx + dy * dy);
        cover = clamp01(radius - dist + 0.5);
        if (cover <= 0) continue;
      }
      final u = (pxi + 0.5) / sq, v = (py + 0.5) / sq;
      final file = u.floor().clamp(0, 7), row = v.floor().clamp(0, 7);
      final dark = (file + row) % 2 == 1;
      final fu = u - file, fv = v - row;
      final tileTone = (_hash(file, row, 3) - 0.5) * 0.06;
      double k;
      Rgb alb;
      if (!dark) {
        alb = limestone;
        final mott = (fbm(u * 1.1 + 13, v * 1.1 + 7, 1) - 0.5) * 0.12;
        final grain = (vnoise(u * 46, v * 46, 2) - 0.5) * 0.05;
        final fleckN = vnoise(u * 70 + 3, v * 70 + 9, 4);
        final fleck = detail ? -0.10 * smoothstep(0.86, 0.95, fleckN) : 0.0;
        k = 1 + mott + grain + fleck + tileTone;
      } else {
        alb = slate;
        // Cleavage: stretched grain, turned per tile like cut stone.
        final turned = _hash(file, row, 9) > 0.5;
        final a = turned ? u : v, b = turned ? v : u;
        final cleave = (fbm(a * 1.5 + 4, b * 18 + 2, 5, 3) - 0.5) * 0.24;
        final grain = (vnoise(u * 52, v * 52, 6) - 0.5) * 0.08;
        final flN = vnoise(u * 64 + 11, v * 64 + 5, 8);
        final fleck = detail ? 0.35 * smoothstep(0.90, 0.97, flN) : 0.0;
        k = 1 + cleave + grain + fleck + tileTone * 1.5;
      }
      var light = sun.skyIntensity + sunGround * sunFalloff(u / 8, v / 8, sun);
      // Inlay joints: a hairline groove; its far wall catches the sun.
      if (detail) {
        final ex = math.min(fu, 1 - fu) * sq, ey = math.min(fv, 1 - fv) * sq;
        final e = math.min(ex, ey);
        if (e < 1.6) {
          // Which wall: the edge nearer the light is in the groove's shade.
          final towardLight =
              (ex < ey)
                  ? ((fu < 0.5 ? -1 : 1) * sun.lx > 0)
                  : ((fv < 0.5 ? -1 : 1) * sun.ly > 0);
          final t = 1 - e / 1.6;
          light *= towardLight ? 1 + 0.10 * t : 1 - 0.22 * t;
        }
      }
      // The slab's outer edge: a rounded lip lit on the window side.
      final edgePx = math.max(1.5, side * 0.006);
      final dl = pxi + 0.5, dt = py + 0.5;
      final dr = side - dl, db = side - dt;
      final eMin = math.min(math.min(dl, dt), math.min(dr, db));
      if (eMin < edgePx) {
        final t = 1 - eMin / edgePx;
        final lit = (eMin == dl || eMin == dt);
        light *= lit ? 1 + 0.18 * t : 1 - 0.30 * t;
      }
      final cr = tone(
        alb.r *
            k *
            (sun.color.r * (light - sun.skyIntensity) +
                sun.sky.r * sun.skyIntensity),
      );
      final cg = tone(
        alb.g *
            k *
            (sun.color.g * (light - sun.skyIntensity) +
                sun.sky.g * sun.skyIntensity),
      );
      final cb = tone(
        alb.b *
            k *
            (sun.color.b * (light - sun.skyIntensity) +
                sun.sky.b * sun.skyIntensity),
      );
      final o = (py * side + pxi) * 4;
      out[o] = (cr * cover * 255).round().clamp(0, 255);
      out[o + 1] = (cg * cover * 255).round().clamp(0, 255);
      out[o + 2] = (cb * cover * 255).round().clamp(0, 255);
      out[o + 3] = (cover * 255).round();
    }
  }
  return out;
}

// ---------------------------------------------------- the toppled king

/// Height field of [piece] tilted by [tilt] radians, falling toward the
/// screen direction [dir] (unit), pivoting on the rim of its foot.
double Function(double, double) tiltedSampler(
  PlanPiece piece,
  double tilt,
  double dirX,
  double dirY,
) {
  final c = math.cos(tilt), s = math.sin(tilt);
  final pivot = piece.footRadius;
  final top = piece.top + 0.05;
  return (double x, double y) {
    // World point (x, y, z) -> piece frame. Fall direction becomes +a.
    final a = x * dirX + y * dirY;
    final b = -x * dirY + y * dirX;
    // March down from above; first z inside the solid is the surface.
    final zMax = top * s + pivot * c + 0.1 + top * c;
    const steps = 360;
    for (var k = 0; k < steps; k++) {
      final z = zMax * (1 - k / steps);
      // Undo the rotation about the pivot axis (b-axis at a = pivot, z = 0).
      final ra = a - pivot, rz = z;
      final pa = ra * c - rz * s + pivot;
      final pz = ra * s + rz * c;
      if (pz < 0) continue;
      // Piece frame axes: pa along fall dir, b across.
      final lx = pa * dirX - b * dirY;
      final ly = pa * dirY + b * dirX;
      if (piece.inside(lx, ly, pz)) return z;
    }
    return 0;
  };
}
