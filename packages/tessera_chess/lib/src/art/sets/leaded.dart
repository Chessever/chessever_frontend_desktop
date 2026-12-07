// Leaded: stained glass set in lead came.
//
// A glazier builds a panel from cut panes of glass, each wrapped in lead
// came, and solders the cames where they meet. Every piece here is built
// that way, and its leads follow the form and the cutter's rules:
//
// - The whole piece is wrapped in a heavier perimeter came.
// - A came runs from edge to edge (or to another came); it never stops in
//   the middle of a pane.
// - Glass cannot be cut into a sharp inside corner without cracking, so a
//   came leaves every deep inside corner: the knight's throat and poll, the
//   valleys of the queen's crown, the arms of the king's cross.
// - Where cames meet, the joint is soldered: a flat puddle of tin that ran a
//   little way along each came before it set.
//
// The vocabulary is the church window's: the pawn's head is a crown-glass
// roundel with its pontil boss, the rook's loophole is a lancet, the king
// carries a cross pattée over a dome glazed in two halves, the bishop's
// cleft is the came that divides the mitre, and the came that parts the
// knight's head from its neck carries on across the mane to the edge. The
// knight's eye and nostril are painted on the glass in grisaille (pale
// glass) or abraded out of the flash (dark glass).
//
// Light comes THROUGH the glass: each pane is brightest in its core and
// darker and deeper toward the came, where the glass sits thick in the
// flange; it runs thin to thick across the sheet, carries soft reams drawn
// out with the sheet, and at large sizes a few seeds (small drawn-out
// bubbles). Nothing glows. The lead is matte patinated came; only its
// upper-left lip takes a broken sheen of room light.
//
// White pieces are milky opal, clear antique and pale straw (silver-stain)
// glass; black pieces are smoked, bottle-green and deep amber. Every piece
// lives in a 100 x 100 box, base at y = 88, light from the upper left. The
// board is a quarry window: pale antique and olive glass in a lead grid,
// soldered at every crossing.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/painting.dart' show HSLColor;

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

// ---------------------------------------------------------------- the set

/// Stained-glass pieces in lead came. Each is a suncatcher, carried hanging
/// from its top: it swings as it travels and sways to rest on its square; a
/// taken piece breaks; a promoted pawn is taken apart pane by pane and
/// re-glazed.
final TesseraPieceSet leadedPieces = TesseraPieceSet.custom(
  id: 'leaded',
  painter: paintLeadedPiece,
  motion: const TesseraMotion(
    // A leaded panel is a suncatcher: carried hanging from its top, it
    // swings back as it sets off and forward as it stops.
    flight: TesseraFlight.swing,
    // ...and keeps swinging a little on its square before it hangs still.
    landing: TesseraLanding.sway,
    // It is glass.
    capture: TesseraCapture.shatter,
    // Re-leading: the old panel comes apart a few panes at a time and the
    // new one is glazed in, cell by cell.
    promotion: TesseraPromotion.unstitch,
    // Lead is heavy and glass is handled with care.
    tempo: 1.1,
  ),
  sounds: const TesseraSoundSet.builtIn('leaded'),
);

/// A quarry window: pale antique and olive glass in a soldered lead grid.
///
/// The board's highlights are painted by the engine as square tints over
/// the baked window, came and all, so each is chosen for what it does to
/// the lead as much as to the glass: the last move is silver stain, a
/// warm gold fired strong enough that the pane turns clearly amber, well
/// past the few points one sheet differs from the next; selection is
/// plain brighter light (it lifts the lead without tinting it), a premove
/// is a darker wash (dark over dark leaves the lead as it is).
const TesseraBoardTheme leadedBoard = TesseraBoardTheme(
  id: 'leaded',
  light: _Window.pale,
  dark: _Window.olive,
  paintSurface: paintLeadedSurface,
  // Silver stain: the glass painter's yellow, fired thin into the pane so it
  // tints the glass rather than painting over it.
  lastMove: Color(0x6BD9B24A),
  // The pane held up to brighter light.
  selected: Color(0x4CFFFDF2),
  // Dots the colour of lead, like solder waiting for a joint.
  destination: Color(0x6E1A1B17),
  premove: Color(0x5C14150F),
  // Copper ruby, the oldest red in a window.
  check: Color(0xFF983226),
  veil: Color(0x55121410),
  arrows: [
    Color(0xD9D6B457), // silver stain
    Color(0xD9983226), // copper ruby
    Color(0xD9E3E7DA), // clear
    Color(0xD95E7A50), // pot-metal green
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Lead {
  /// Where the came meets the glass: the cement line.
  static const deep = Color(0xFF111210);

  /// Patinated lead: matte, dark, a little warm.
  static const base = Color(0xFF2F302C);

  /// The room's light caught on the came's upper-left lip.
  static const sheen = Color(0xFFA3A59C);
}

/// Tin solder: a flat swelling barely brighter than the patinated came,
/// and dull, so a joint reads as part of the lead and not as a stud.
abstract final class _Tin {
  static const shade = Color(0xFF121311);
  static const base = Color(0xFF3A3B36);
  static const lit = Color(0xFF85877F);
}

/// One glass: its colour where light comes straight through the pane's
/// core and where it sits thick in the came, and the reams the sheet was
/// drawn with: streaks that pass more light ([wisp]) and streaks of denser
/// metal ([vein]). In opal the wisps are the milk itself.
final class _Glass {
  const _Glass(this.core, this.edge, this.wisp, this.vein);
  final Color core;
  final Color edge;
  final Color wisp;
  final Color vein;
}

/// The glasses of one side.
final class _Side {
  const _Side({
    required this.body,
    required this.head,
    required this.band,
    required this.smallBand,
    required this.tinyBody,
    required this.tinyBand,
    required this.thin,
    required this.thick,
    required this.edging,
    required this.seedCore,
    required this.seedRim,
    required this.trace,
    required this.eyeFill,
    required this.smallEye,
    required this.mark,
    required this.catchlight,
    required this.reflection,
  });

  /// Most of the piece.
  final _Glass body;

  /// Heads, crowns, the upper mitre.
  final _Glass head;

  /// Base bands, collars, jewels.
  final _Glass band;

  /// The band glass under 60 device pixels: quieter, so a row of
  /// small pieces does not read as a row of coloured underlines.
  final _Glass smallBand;

  /// The one-glass rendering under 32 device pixels.
  final Color tinyBody;
  final Color tinyBand;

  /// Brightness where a sheet runs thinnest and thickest across a pane.
  final double thin;
  final double thick;

  /// How strongly the glass deepens where it sits thick in the came.
  final double edging;

  /// Seeds: a bubble's clear core and its refracting rim.
  final Color seedCore;
  final Color seedRim;

  /// Painted detail: grisaille on pale glass, abraded lines on dark.
  final Color trace;

  /// The knight's eye, and its nostril and mouth: on dark glass they are
  /// painted darker still, so they read as features and not as glints.
  final Color eyeFill;

  /// The eye under 72 device pixels, where no lid or catchlight is painted:
  /// on dark glass it is abraded pale, the one mark that still shows a face
  /// on a small black knight.
  final Color smallEye;
  final Color mark;

  /// The point of light left in a dark eye, if any.
  final Color? catchlight;

  /// The room's window reflected off the glass.
  final Color reflection;

  _Glass of(_G g, double px) => switch (g) {
    _G.body => body,
    _G.head => head,
    _G.band => px < 60 ? smallBand : band,
  };
}

enum _G { body, head, band }

const _white = _Side(
  // Milky opal: a clear sheet with the milk drawn through it in wisps.
  body: _Glass(
    Color(0xFFEDEEE8),
    Color(0xFFA6B0A4),
    Color(0xD9FFFFFF),
    Color(0x24828C80),
  ),
  // Clear antique: faintly green, as window glass is at its edge.
  head: _Glass(
    Color(0xFFDDE7E1),
    Color(0xFF8BA095),
    Color(0x73FFFFFF),
    Color(0x2B587066),
  ),
  // Straw: silver stain fired into clear glass.
  band: _Glass(
    Color(0xFFF0DD9C),
    Color(0xFFAB8D45),
    Color(0x66FFF7DC),
    Color(0x2E7E6224),
  ),
  smallBand: _Glass(
    Color(0xFFEADDAA),
    Color(0xFFB9A469),
    Color(0x00000000),
    Color(0x00000000),
  ),
  tinyBody: Color(0xFFF0EFE8),
  tinyBand: Color(0xFFE7E2CB),
  thin: 1.03,
  thick: 0.95,
  edging: 0.55,
  seedCore: Color(0xB3FFFFFF),
  seedRim: Color(0x4D53615A),
  trace: Color(0xD93A2F25),
  eyeFill: Color(0xD93A2F25),
  smallEye: Color(0xD93A2F25),
  mark: Color(0xD93A2F25),
  catchlight: null,
  reflection: Color(0x3DFFFFFF),
);

const _black = _Side(
  // Smoked: warm where the light comes through, the smoke in drifts.
  body: _Glass(
    Color(0xFF61574A),
    Color(0xFF181614),
    Color(0x33B39A7A),
    Color(0x38000000),
  ),
  // Bottle green.
  head: _Glass(
    Color(0xFF34523F),
    Color(0xFF0C1510),
    Color(0x2E8DB59A),
    Color(0x38000000),
  ),
  // Deep amber, dark enough to stay a glass and not an orange underline.
  band: _Glass(
    Color(0xFF5E4329),
    Color(0xFF22160C),
    Color(0x33D49A5A),
    Color(0x33000000),
  ),
  smallBand: _Glass(
    Color(0xFF453A30),
    Color(0xFF1B1713),
    Color(0x00000000),
    Color(0x00000000),
  ),
  tinyBody: Color(0xFF34302B),
  tinyBand: Color(0xFF3A332C),
  thin: 1.16,
  thick: 0.84,
  edging: 0.92,
  seedCore: Color(0x38F2E8D2),
  seedRim: Color(0x47000000),
  trace: Color(0x80B3A68B),
  eyeFill: Color(0xE6141210),
  smallEye: Color(0xCCC4B89E),
  mark: Color(0xCC0E100C),
  catchlight: Color(0x80B3A68B),
  reflection: Color(0x2CFFF2DC),
);

/// The shadow a piece casts on the window: a dark olive, tinted to the glass.
const _castShadow = Color(0xFF14150D);

abstract final class _Window {
  /// The two glasses' average colours: the fallback squares, and the
  /// colour pieces are judged against.
  static const pale = Color(0xFFC9CFB9);
  static const olive = Color(0xFF8C8F51);

  /// Pale antique: clear, faintly green, as old window glass is.
  static const paleCore = Color(0xFFCFD4C0);
  static const paleEdge = Color(0xFFB4BBA5);

  /// Olive antique: green-gold where the light comes through, a little
  /// deeper in the came, and a clear step below the pale so the two never
  /// blur, while the silver stain of a last move still turns it amber.
  static const oliveCore = Color(0xFF929555);
  static const oliveEdge = Color(0xFF65683A);
}

Color _scale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

/// [c] turned [dh] degrees of hue and moved [ds] in saturation and [dl] in
/// lightness.
Color _hsl(Color c, {double dh = 0, double ds = 0, double dl = 0}) {
  final h = HSLColor.fromColor(c);
  return h
      .withHue((h.hue + dh) % 360)
      .withSaturation((h.saturation + ds).clamp(0.0, 1.0))
      .withLightness((h.lightness + dl).clamp(0.0, 1.0))
      .toColor();
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Paint _stroke(Color color, double width) =>
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

/// A rotation by [angle] (radians) about the origin, then a move to [at].
Float64List _turn(double angle, Offset at) {
  final c = math.cos(angle), s = math.sin(angle);
  return Float64List.fromList([
    c, s, 0, 0, //
    -s, c, 0, 0,
    0, 0, 1, 0,
    at.dx, at.dy, 0, 1,
  ]);
}

// ---------------------------------------------------------------- glass

/// A ream: a soft ribbon of denser (or thinner) glass drawn out with the
/// sheet. It follows a wandering curve along [angle] and swells and thins
/// as it goes. Reams of one pane share [k] and [phase], so they run
/// alongside each other and never meet.
Path _ream(
  Offset mid,
  double angle,
  double length,
  double width,
  double bend,
  double k,
  double phase,
  math.Random rng,
) {
  final along = Offset(math.cos(angle), math.sin(angle));
  final across = Offset(-along.dy, along.dx);
  final p2 = rng.nextDouble() * math.pi * 2;
  final p3 = rng.nextDouble() * math.pi * 2;
  const n = 16;
  final upper = <Offset>[];
  final lower = <Offset>[];
  for (var i = 0; i <= n; i++) {
    final t = i / n;
    final x = (t - 0.5) * length;
    final y =
        bend *
        (math.sin(t * math.pi * 2 * k + phase) +
            0.25 * math.sin(t * math.pi * 5.2 + p2));
    final h =
        width *
        0.5 *
        (0.2 + 0.8 * math.sin(t * math.pi)) *
        (0.7 + 0.3 * math.sin(t * math.pi * 3.3 + p3));
    final c = mid + along * x + across * y;
    upper.add(c + across * h);
    lower.add(c - across * h);
  }
  final path = Path()..moveTo(upper.first.dx, upper.first.dy);
  for (final p in upper.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  for (final p in lower.reversed) {
    path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

/// A soldered joint: a flat, slightly lumpy puddle of tin that ran a little
/// way along each came it joins before it set. [arms] are the directions
/// (radians) of those cames away from the joint, [w] the width of the came
/// it sits on, [light] how much of the tin's own tone shows (0 is lead).
/// Matte: its upper-left shoulder takes a dull, broad light, never a bead
/// of shine. Shared by the pieces and the window, so both speak one lead.
void _tin(
  Canvas c,
  Offset p,
  double w,
  List<double> arms,
  int seed, {
  double light = 1,
  bool shade = true,
}) {
  final rng = math.Random(seed);
  final lead = arms.isEmpty ? rng.nextDouble() * math.pi : arms.first;
  final rx = w * (0.55 + rng.nextDouble() * 0.07);
  final ry = w * (0.46 + rng.nextDouble() * 0.06);
  final centre =
      p + Offset(rng.nextDouble() - 0.5, rng.nextDouble() - 0.5) * (w * 0.14);
  final blob =
      Path()..addPath(
        Path()..addOval(
          Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        ),
        Offset.zero,
        matrix4: _turn(lead + (rng.nextDouble() - 0.5) * 0.6, centre),
      );
  for (final a in arms) {
    final run = w * (0.6 + rng.nextDouble() * 0.3);
    final g = w * (0.47 + rng.nextDouble() * 0.05);
    blob.addPath(
      Path()..addRRect(RRect.fromLTRBR(0, -g, run, g, Radius.circular(g))),
      Offset.zero,
      matrix4: _turn(a + (rng.nextDouble() - 0.5) * 0.12, p),
    );
  }
  if (shade) {
    c.drawPath(
      blob.shift(Offset(w * 0.07, w * 0.1)),
      Paint()..color = _Tin.shade.withValues(alpha: 0.75 * light + 0.1),
    );
  }
  c.drawPath(blob, Paint()..color = Color.lerp(_Lead.base, _Tin.base, light)!);
  if (light > 0.3) {
    c.drawOval(
      Rect.fromCenter(
        center: centre + Offset(-rx * 0.28, -ry * 0.36),
        width: rx * 1.0,
        height: ry * 0.62,
      ),
      Paint()..color = _Tin.lit.withValues(alpha: 0.2 * _smooth(0.3, 1, light)),
    );
  }
}

// ---------------------------------------------------------------- geometry

Path _rect(double l, double t, double r, double b) =>
    Path()..addRect(Rect.fromLTRB(l, t, r, b));

Path _circle(double cx, double cy, double r) =>
    Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

Path _poly(List<double> xy) {
  final p = Path()..moveTo(xy[0], xy[1]);
  for (var i = 2; i < xy.length; i += 2) {
    p.lineTo(xy[i], xy[i + 1]);
  }
  return p..close();
}

/// An open came: a polyline.
Path _line(List<double> xy) {
  final p = Path()..moveTo(xy[0], xy[1]);
  for (var i = 2; i < xy.length; i += 2) {
    p.lineTo(xy[i], xy[i + 1]);
  }
  return p;
}

Path _union(Iterable<Path> paths) {
  Path? out;
  for (final p in paths) {
    out = out == null ? p : Path.combine(PathOperation.union, out, p);
  }
  return out ?? Path();
}

Offset _cubicAt(Offset a, Offset b, Offset c, Offset d, double t) {
  final s = 1 - t;
  return a * (s * s * s) +
      b * (3 * s * s * t) +
      c * (3 * s * t * t) +
      d * (t * t * t);
}

/// One pane: the [region] it fills inside the silhouette (later panes are
/// laid over earlier ones), its glass, and the direction (degrees, y down)
/// in which the sheet it was cut from gets thicker. Below [minPx] device
/// pixels the pane is not cut: the glass under it carries on.
final class _Pane {
  const _Pane(
    this.region,
    this.glass,
    this.angle, {
    this.bullseye = false,
    this.minPx = 0,
    this.tone = 0,
    this.seedless = false,
    this.blackGlass,
    this.blackTone = 0,
  });
  final Path region;
  final _G glass;
  final double angle;

  /// The glass this pane is cut from on the black side, when it differs
  /// from the white side's, and that sheet's [tone].
  final _G? blackGlass;
  final double blackTone;

  /// A crown-glass roundel, with its rings and pontil boss.
  final bool bullseye;
  final double minPx;

  /// A pane cut from a denser (negative) or thinner part of the sheet.
  final double tone;

  /// No seed in this pane: a bubble beside the knight's eye reads as a
  /// blemish on the face, not as glass.
  final bool seedless;
}

/// An interior came, leaded only from [minPx] device pixels up.
final class _Cut {
  const _Cut(this.path, {this.minPx = 0});
  final Path path;
  final double minPx;
}

/// A soldered joint, from [minPx] device pixels up.
final class _Joint {
  const _Joint(this.at, {this.minPx = 0});
  final Offset at;
  final double minPx;
}

/// Samples along a came: where it runs, its direction, which way its lit
/// lip faces, and how far along the piece's leads it is.
final class _Track {
  _Track(this.points, this.tangents, this.normals, this.along);
  final List<Offset> points;
  final List<Offset> tangents;
  final List<Offset> normals;
  final List<double> along;
}

/// Samples [path] every ~0.6 units. Closed outlines get their outward
/// normal; open cames get the normal that faces the upper-left light.
List<_Track> _tracks(Path path, {required bool closed, double start = 0}) {
  final out = <_Track>[];
  var total = start;
  for (final metric in path.computeMetrics()) {
    final n = math.max(2, (metric.length / 0.6).ceil());
    final pts = <Offset>[];
    final tans = <Offset>[];
    final along = <double>[];
    for (var i = 0; i <= n; i++) {
      final d = metric.length * i / n;
      final t = metric.getTangentForOffset(d);
      if (t == null) continue;
      pts.add(t.position);
      final len = t.vector.distance;
      tans.add(len == 0 ? const Offset(1, 0) : t.vector / len);
      along.add(total + d);
    }
    total += metric.length + 9;
    final normals = <Offset>[];
    if (closed) {
      var area = 0.0;
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i];
        final b = pts[(i + 1) % pts.length];
        area += a.dx * b.dy - b.dx * a.dy;
      }
      // y runs down: a positive area is clockwise on screen, and its
      // outward normal is (ty, -tx).
      final sign = area >= 0 ? 1.0 : -1.0;
      for (final t in tans) {
        normals.add(Offset(t.dy, -t.dx) * sign);
      }
    } else {
      for (final t in tans) {
        final n = Offset(-t.dy, t.dx);
        normals.add(n.dx + n.dy > 0 ? -n : n);
      }
    }
    out.add(_Track(pts, tans, normals, along));
  }
  return out;
}

/// How much a lip with normal [n] faces the upper-left light.
double _facing(Offset n) => -(n.dx + n.dy) / math.sqrt2;

/// Where along a came its sheen survives: in irregular broken runs, as on
/// a real, slightly worked lead.
bool _unbroken(double s, int seed) =>
    math.sin(s * 0.42 + seed) +
        0.7 * math.sin(s * 1.13 + seed * 2.1) +
        0.45 * math.sin(s * 2.9 + seed * 0.7) >
    -0.05;

/// The sheen on the lit lip of [tracks]: runs of a thin line, [offset]
/// from the came's centre toward the light, where it faces the light.
Path _lip(List<_Track> tracks, double offset, int seed) {
  final path = Path();
  for (final tr in tracks) {
    var open = false;
    for (var i = 0; i < tr.points.length; i++) {
      final n = tr.normals[i];
      final on = _facing(n) > 0.28 && _unbroken(tr.along[i], seed);
      if (!on) {
        open = false;
        continue;
      }
      final q = tr.points[i] + n * offset;
      if (open) {
        path.lineTo(q.dx, q.dy);
      } else {
        path.moveTo(q.dx, q.dy);
        open = true;
      }
    }
  }
  return path;
}

typedef _Ribbon = (Path path, bool light);
typedef _Seed = (Offset at, double length, double angle);

final class _Model {
  _Model({
    required this.silhouette,
    required this.panes,
    required this.cuts,
    required this.joints,
    required this.seed,
    Path? trace,
    Path? traceFill,
    Path? eye,
    Path? lid,
    this.glint,
  }) : trace = trace ?? Path(),
       traceFill = traceFill ?? Path(),
       eye = eye ?? Path(),
       lid = lid ?? Path() {
    final rng = math.Random(seed);
    for (final pane in panes) {
      final shape = Path.combine(
        PathOperation.intersect,
        pane.region,
        silhouette,
      );
      final b = shape.getBounds();
      shapes.add(shape);
      bounds.add(b);
      tones.add(1 + pane.tone + (rng.nextDouble() - 0.5) * 0.04);

      // Reams run along the sheet's draw, at any angle in a pane, side by
      // side: they share one wave, so they never converge.
      final s = rng.nextDouble() * math.pi;
      final across = Offset(-math.sin(s), math.cos(s));
      final fit = (b.shortestSide / 18).clamp(0.3, 1.0);
      final n = b.shortestSide > 12 ? 2 + rng.nextInt(2) : 1;
      final k = 0.35 + rng.nextDouble() * 0.4;
      final phase = rng.nextDouble() * math.pi * 2;
      final width = (2.4 + rng.nextDouble() * 1.8) * fit;
      final spacing = width * 1.35 + 2.2 * fit;
      final list = <_Ribbon>[];
      for (var i = 0; i < n; i++) {
        final o =
            (i - (n - 1) / 2) * spacing +
            (rng.nextDouble() - 0.5) * b.shortestSide * 0.2;
        list.add((
          _ream(
            b.center + across * o,
            s,
            b.longestSide * 1.5 + 6,
            width * (0.7 + rng.nextDouble() * 0.6),
            (1.2 + rng.nextDouble() * 1.4) * fit,
            k,
            phase,
            rng,
          ),
          rng.nextDouble() < 0.62,
        ));
      }
      ribbons.add(list);

      // Seeds: now and then one small bubble drawn out with the sheet, in
      // a large pane, well inside the glass.
      final area = b.width * b.height;
      final want =
          !pane.seedless &&
                  pane.glass == _G.body &&
                  area > 380 &&
                  rng.nextDouble() < 0.5
              ? 1
              : 0;
      final pts = <_Seed>[];
      for (var tries = 0; pts.length < want && tries < 40; tries++) {
        final p = Offset(
          b.left + rng.nextDouble() * b.width,
          b.top + rng.nextDouble() * b.height,
        );
        const r = 4.5;
        if (!shape.contains(p) ||
            !shape.contains(p + const Offset(r, 0)) ||
            !shape.contains(p - const Offset(r, 0)) ||
            !shape.contains(p + const Offset(0, r)) ||
            !shape.contains(p - const Offset(0, r))) {
          continue;
        }
        pts.add((p, 1.6 + rng.nextDouble() * 0.6, s));
      }
      seeds.add(pts);
    }

    outline = _tracks(silhouette, closed: true);
    final all = Path();
    for (final cut in cuts) {
      all.addPath(cut.path, Offset.zero);
    }
    inner = _tracks(all, closed: false, start: 500);

    // Which way the tin ran at each joint: both ways along the outline,
    // and into the piece along each came that meets it there.
    for (final j in joints) {
      final arms = <double>[];
      final edge = _nearest(outline, j.at);
      if (edge != null && edge.$2 < 2.0) {
        final t = edge.$1;
        arms
          ..add(math.atan2(t.dy, t.dx))
          ..add(math.atan2(-t.dy, -t.dx));
      }
      for (final cut in cuts) {
        if (cut.minPx > j.minPx) continue;
        final hit = _nearest(_tracks(cut.path, closed: false), j.at);
        if (hit == null || hit.$2 > 2.0) continue;
        for (final d in [hit.$1, -hit.$1]) {
          if (silhouette.contains(j.at + d * 2.6)) {
            arms.add(math.atan2(d.dy, d.dx));
          }
        }
      }
      // The came that meets the joint leads; the outline's arms follow.
      if (arms.length > 2) {
        final into = arms.sublist(2);
        arms
          ..removeRange(2, arms.length)
          ..insertAll(0, into);
      }
      jointArms.add(arms);
    }
  }

  final int seed;
  final Path silhouette;
  final List<_Pane> panes;
  final List<_Cut> cuts;
  final List<_Joint> joints;

  /// Painted lines and painted fills: the nostril and the mouth.
  final Path trace;
  final Path traceFill;

  /// Painted from the middle sizes up, where the rest of the trace is not.
  final Path eye;

  /// The eyelid, painted pale on dark glass where the marks are dark.
  final Path lid;

  /// Where a dark eye catches the light.
  final Offset? glint;

  final List<Path> shapes = [];
  final List<Rect> bounds = [];
  final List<double> tones = [];
  final List<List<_Ribbon>> ribbons = [];
  final List<List<_Seed>> seeds = [];
  late final List<_Track> outline;
  late final List<_Track> inner;
  final List<List<double>> jointArms = [];

  final Map<double, Path> _cutsAt = {};

  /// Runs of the perimeter came that were pressed a little wider.
  late final Path swells = _swells(silhouette, seed);

  /// The interior cames leaded at [px] device pixels.
  Path cutsFor(double px) => _cutsAt.putIfAbsent(px, () {
    final p = Path();
    for (final cut in cuts) {
      if (cut.minPx <= px) p.addPath(cut.path, Offset.zero);
    }
    return p;
  });

  /// The sampled interior cames leaded at [px] device pixels.
  List<_Track> innerFor(double px) =>
      cuts.every((c) => c.minPx <= px)
          ? inner
          : _tracks(cutsFor(px), closed: false, start: 500);
}

/// Irregular runs along [path], some way apart.
Path _swells(Path path, int seed) {
  final rng = math.Random(seed * 7 + 3);
  final out = Path();
  for (final metric in path.computeMetrics()) {
    var d = rng.nextDouble() * 8;
    while (d < metric.length) {
      final run = 3 + rng.nextDouble() * 7;
      out.addPath(
        metric.extractPath(d, math.min(metric.length, d + run)),
        Offset.zero,
      );
      d += run + 6 + rng.nextDouble() * 12;
    }
  }
  return out;
}

/// The sample of [tracks] nearest [p]: its tangent and its distance.
(Offset, double)? _nearest(List<_Track> tracks, Offset p) {
  (Offset, double)? best;
  for (final tr in tracks) {
    for (var i = 0; i < tr.points.length; i++) {
      final d = (tr.points[i] - p).distance;
      if (best == null || d < best.$2) best = (tr.tangents[i], d);
    }
  }
  return best;
}

/// Pawn, knight, bishop, rook, queen, king.
final List<_Model> _models = [
  _pawn(),
  _knight(),
  _bishop(),
  _rook(),
  _queen(),
  _king(),
];

/// Under this many device pixels the queen's beads and the king's narrow
/// pattée are too fine to keep their glass inside a came: the queen is
/// glazed with bare crown points and the king with a broad cross.
const double _smallPx = 40;

final List<_Model> _smallModels = [
  _models[0],
  _models[1],
  _models[2],
  _models[3],
  _queen(small: true),
  _king(small: true),
];

/// The base band every piece stands on, [half] wide at the floor.
Path _base(double half, {double top = 78.5, double inset = 2.5}) => _poly([
  50 - half,
  87,
  50 + half,
  87,
  50 + half - inset,
  top,
  50 - half + inset,
  top, //
]);

Path _across(double y) => _line([0, y, 100, y]);

_Model _pawn() {
  final body =
      Path()
        ..moveTo(33.5, 79)
        ..cubicTo(37, 72, 41, 64, 42, 56.5)
        ..lineTo(58, 56.5)
        ..cubicTo(59, 64, 63, 72, 66.5, 79)
        ..close();
  final collar =
      Path()..addRRect(
        RRect.fromLTRBR(36.5, 51.5, 63.5, 57, const Radius.circular(2.75)),
      );
  final silhouette = _union([
    _base(21.5),
    body,
    collar,
    _circle(50, 39.5, 13.5),
  ]);
  return _Model(
    seed: 11,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 0, 100, 51.5), _G.head, 50, bullseye: true),
      _Pane(_rect(0, 51.5, 100, 57), _G.band, 20),
      _Pane(_rect(0, 57, 100, 78.5), _G.body, 60),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
    ],
    cuts: [_Cut(_across(78.5)), _Cut(_across(57)), _Cut(_across(51.5))],
    joints: const [
      _Joint(Offset(33.7, 78.5)),
      _Joint(Offset(66.3, 78.5)),
      _Joint(Offset(41.95, 57)),
      _Joint(Offset(58.05, 57)),
    ],
  );
}

const _neckEnd = Offset(67.75, 48.6);

_Model _knight() {
  // The outline, facing left: chest, throat, jaw, chin, muzzle, the nose
  // bridge up to the brow, the ear standing clear of the head with a real
  // dip at the poll behind it, then the crest and the back.
  const chest = Offset(33, 79);
  const throat = Offset(46, 58.5);
  const chin = Offset(28.5, 57);
  const lip = Offset(19.5, 51);
  const nose = Offset(22, 42);
  const brow = Offset(42.5, 22.8);
  const tip = Offset(50.6, 9.4);
  const poll = Offset(55.2, 23.2);
  const bridge1 = Offset(27.5, 35.5), bridge2 = Offset(35.5, 27.8);
  const jaw1 = Offset(41, 57.6), jaw2 = Offset(34, 57.8);
  final head =
      Path()
        ..moveTo(chest.dx, chest.dy)
        ..cubicTo(32.5, 71, 37, 63.5, throat.dx, throat.dy)
        ..cubicTo(jaw1.dx, jaw1.dy, jaw2.dx, jaw2.dy, chin.dx, chin.dy)
        ..cubicTo(24, 56.4, 20.5, 54.5, lip.dx, lip.dy)
        ..cubicTo(18.5, 47.5, 19.5, 44.5, nose.dx, nose.dy)
        ..cubicTo(
          bridge1.dx,
          bridge1.dy,
          bridge2.dx,
          bridge2.dy,
          brow.dx,
          brow.dy,
        )
        ..quadraticBezierTo(44.6, 15.2, tip.dx, tip.dy)
        ..quadraticBezierTo(54.6, 14.2, poll.dx, poll.dy)
        ..cubicTo(61, 13, 71.5, 30, 73.6, 50)
        ..cubicTo(74.3, 61, 73.5, 72, 72, 79)
        ..close();
  final silhouette = _union([_base(24, inset: 2.2), head]);

  // The mane: a strip along the crest, from the poll down to the base.
  Path maneLine() =>
      Path()
        ..moveTo(poll.dx, poll.dy)
        ..cubicTo(63, 31, 67.8, 42, 67.6, 54)
        ..cubicTo(67.3, 64, 66.6, 72, 65.8, 78.5);
  final mane =
      maneLine()
        ..lineTo(100, 78.5)
        ..lineTo(100, 0)
        ..lineTo(57, 0)
        ..close();
  // The came that parts the head from the neck does not stop at the crest:
  // it carries on across the mane, falling back to the edge, so the mane
  // is glazed in two lengths and the lower one is cut from a denser part
  // of the sheet.
  const lockPx = 72.0;
  final crest = maneLine().computeMetrics().first;
  var neckAt = 0.0;
  for (var d = 0.0, best = double.infinity; d <= crest.length; d += 0.25) {
    final gap = (crest.getTangentForOffset(d)!.position - _neckEnd).distance;
    if (gap < best) {
      best = gap;
      neckAt = d;
    }
  }
  final root = crest.getTangentForOffset(neckAt)!;
  final along = root.vector / root.vector.distance;
  final out = Offset(along.dy, -along.dx) + along * 0.45;
  final fall = out / out.distance;
  var lockEnd = root.position;
  while (silhouette.contains(lockEnd + fall * 0.5)) {
    lockEnd += fall * 0.5;
  }
  final lowerMane = Path.combine(
    PathOperation.intersect,
    _poly([
      root.position.dx, root.position.dy, //
      (root.position + fall * 20).dx, (root.position + fall * 20).dy,
      100, 100, 50, 100,
    ]),
    mane,
  );

  // Head from neck: a came leaves the inside corner of the throat.
  const neckEnd = _neckEnd;
  final headRegion =
      Path()
        ..moveTo(0, 0)
        ..lineTo(100, 0)
        ..lineTo(100, 44)
        ..lineTo(neckEnd.dx, neckEnd.dy)
        ..quadraticBezierTo(56, 52, throat.dx, throat.dy)
        ..lineTo(0, throat.dy)
        ..close();
  // Muzzle from cheek: a came from the nose bridge down the cheekbone to
  // the jaw.
  final cheekTop = _cubicAt(nose, bridge1, bridge2, brow, 0.3);
  final cheekFoot = _cubicAt(throat, jaw1, jaw2, chin, 0.75);
  final c1 = cheekTop + const Offset(2.6, 6.5);
  final c2 = cheekFoot + const Offset(-0.6, -9);
  final cheek =
      Path()
        ..moveTo(cheekTop.dx, cheekTop.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, cheekFoot.dx, cheekFoot.dy);
  final muzzle =
      Path()
        ..moveTo(0, 30)
        ..lineTo(cheekTop.dx - 6, cheekTop.dy - 6)
        ..lineTo(cheekTop.dx, cheekTop.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, cheekFoot.dx, cheekFoot.dy)
        ..lineTo(cheekFoot.dx, 70)
        ..lineTo(0, 70)
        ..close();
  // The ear, cut off at its root: two inside corners, the brow and the poll.
  final ear = _poly([brow.dx, brow.dy, poll.dx, poll.dy, 60, 0, 38, 0]);

  // Grisaille: one almond eye with its lid, a comma nostril high on the
  // muzzle, a short straight mouth along its lower edge. On dark glass the
  // eye and the marks are painted dark and only the lid is abraded pale,
  // with a point of light left in the eye.
  final eye =
      Path()
        ..moveTo(35.4, 33.6)
        ..quadraticBezierTo(39.2, 29.7, 42.6, 31.3)
        ..quadraticBezierTo(39.4, 35.2, 35.4, 33.6)
        ..close();
  final lid =
      Path()
        ..moveTo(34.6, 32.2)
        ..quadraticBezierTo(38.9, 27.6, 43.4, 30.0);
  final traceFill = _circle(23.9, 45.3, 1.05);
  final trace =
      Path()
        ..moveTo(23.9, 45.3)
        ..quadraticBezierTo(25.3, 46.0, 25.6, 47.6) // the nostril's tail
        ..moveTo(20.9, 52.5)
        ..lineTo(26.6, 53.4); // the mouth
  return _Model(
    seed: 23,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 0, 100, 78.5), _G.body, 70),
      _Pane(headRegion, _G.body, 35, seedless: true),
      // The clearest glass in the horse on both sides: clear antique on
      // white; on black the smoke where its sheet runs thinnest, so the
      // snout stands off the head as a lighter muzzle and not as the
      // bottle green of the crowns, which on a muzzle reads as a nosebag.
      _Pane(muzzle, _G.head, 60, blackGlass: _G.body, blackTone: 0.4),
      _Pane(ear, _G.band, 40),
      _Pane(mane, _G.band, 80),
      _Pane(lowerMane, _G.band, 125, tone: -0.07, minPx: lockPx),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
    ],
    cuts: [
      _Cut(maneLine()),
      _Cut(
        _line([
          (root.position - fall * 0.6).dx,
          (root.position - fall * 0.6).dy,
          (lockEnd + fall * 1.5).dx,
          (lockEnd + fall * 1.5).dy,
        ]),
        minPx: lockPx,
      ),
      _Cut(_across(78.5)),
      _Cut(
        Path()
          ..moveTo(throat.dx, throat.dy)
          ..quadraticBezierTo(56, 52, neckEnd.dx, neckEnd.dy),
      ),
      _Cut(cheek),
      _Cut(_line([brow.dx, brow.dy, poll.dx, poll.dy])),
    ],
    joints: [
      const _Joint(Offset(33.05, 78.5)),
      const _Joint(Offset(65.8, 78.5)),
      const _Joint(throat),
      const _Joint(neckEnd),
      _Joint(cheekTop),
      _Joint(cheekFoot),
      const _Joint(brow),
      const _Joint(poll),
      _Joint(lockEnd, minPx: lockPx),
    ],
    eye: eye,
    lid: lid,
    // In the upper front of the eye, toward the light.
    glint: const Offset(38.6, 32.1),
    trace: trace,
    traceFill: traceFill,
  );
}

_Model _bishop() {
  final mitre =
      Path()
        ..moveTo(40, 66.5)
        ..cubicTo(33, 57, 34, 42, 50, 19)
        ..cubicTo(66, 42, 67, 57, 60, 66.5)
        ..close();
  final stem = _poly([37, 79, 42.2, 71, 57.8, 71, 63, 79]);
  final collar =
      Path()..addRRect(
        RRect.fromLTRBR(34.5, 65.5, 65.5, 71.5, const Radius.circular(3)),
      );
  final silhouette = _union([
    _base(20.5),
    stem,
    collar,
    mitre,
    _circle(50, 16, 4.9),
  ]);
  // The cleft: a came across the mitre, dividing it into two panes.
  const sx0 = 61.2, sy0 = 37.0, sx1 = 35.6, sy1 = 55.0;
  const slope = (sy1 - sy0) / (sx1 - sx0);
  final upper = _poly([
    0, 0, 100, 0, 100, sy0 + (100 - sx0) * slope, 0, sy0 - sx0 * slope, //
  ]);
  return _Model(
    seed: 37,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 0, 100, 65.5), _G.body, 55),
      _Pane(upper, _G.head, 40),
      _Pane(_rect(0, 65.5, 100, 71.5), _G.band, 20),
      _Pane(_rect(0, 71.5, 100, 78.5), _G.body, 70),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
      _Pane(_circle(50, 16, 4.9), _G.band, 45),
    ],
    cuts: [
      _Cut(_line([sx0 + 3, sy0 + 3 * slope, sx1 - 3, sy1 - 3 * slope])),
      _Cut(_across(65.5)),
      _Cut(_across(71.5)),
      _Cut(_across(78.5)),
      _Cut(_circle(50, 16, 4.9)),
    ],
    joints: const [
      _Joint(Offset(sx0, sy0)),
      _Joint(Offset(sx1, sy1)),
      _Joint(Offset(40.4, 65.5)),
      _Joint(Offset(59.6, 65.5)),
      _Joint(Offset(37.3, 78.5)),
      _Joint(Offset(62.7, 78.5)),
      _Joint(Offset(50, 20.9)),
    ],
  );
}

_Model _rook() {
  final tower = _poly([32, 79, 34, 44, 66, 44, 68, 79]);
  final silhouette = _union([
    _base(23.5),
    tower,
    _rect(29, 36.5, 71, 44),
    _rect(29, 21, 39.5, 36.5),
    _rect(44.75, 21, 55.25, 36.5),
    _rect(60.5, 21, 71, 36.5),
  ]);
  // The loophole is a lancet: a pointed arch of darker glass.
  final lancet =
      Path()
        ..moveTo(46.4, 69)
        ..lineTo(46.4, 58)
        ..quadraticBezierTo(46.4, 53.2, 50, 50.6)
        ..quadraticBezierTo(53.6, 53.2, 53.6, 58)
        ..lineTo(53.6, 69)
        ..close();
  return _Model(
    seed: 41,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 44, 50, 78.5), _G.body, 50),
      _Pane(_rect(50, 44, 100, 78.5), _G.body, 75),
      _Pane(lancet, _G.head, 90),
      _Pane(_rect(0, 36.5, 100, 44), _G.band, 15),
      _Pane(_rect(0, 0, 42, 36.5), _G.head, 55),
      _Pane(_rect(42, 0, 58, 36.5), _G.head, 30),
      _Pane(_rect(58, 0, 100, 36.5), _G.head, 70),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
    ],
    cuts: [
      _Cut(_across(78.5)),
      _Cut(_across(44)),
      _Cut(_across(36.5)),
      // The tower is two panes: a came down the middle, through the lancet.
      _Cut(_line([50, 44, 50, 50.6])),
      _Cut(_line([50, 69, 50, 78.5])),
      _Cut(lancet),
    ],
    joints: const [
      _Joint(Offset(32.03, 78.5)),
      _Joint(Offset(67.97, 78.5)),
      _Joint(Offset(50, 78.5)),
      _Joint(Offset(34, 44)),
      _Joint(Offset(66, 44)),
      _Joint(Offset(50, 44)),
      _Joint(Offset(50, 50.6)),
      _Joint(Offset(50, 69)),
    ],
  );
}

/// The crown's own cames and jewels are leaded from this size up; under
/// it the crown is one pane, so a small queen does not dissolve into grit.
const double _crownPx = 64;

_Model _queen({bool small = false}) {
  final body =
      Path()
        ..moveTo(33.5, 79)
        ..cubicTo(39, 73, 43.5, 66, 43.5, 60)
        ..cubicTo(43.5, 54, 38.5, 50, 35, 46.5)
        ..lineTo(65, 46.5)
        ..cubicTo(61.5, 50, 56.5, 54, 56.5, 60)
        ..cubicTo(56.5, 66, 61, 73, 66.5, 79)
        ..close();
  // Five points rising from the band; the valleys between them are inside
  // corners, so a came drops from each to the band.
  const tips = <(double, double)>[
    (27.5, 25),
    (38.5, 19.8),
    (50, 16.5),
    (61.5, 19.8),
    (72.5, 25),
  ];
  const valleys = [33.0, 44.5, 55.5, 67.0];
  const valleyY = 34.0;
  final crown = _poly([
    32, 40.5, //
    tips[0].$1, tips[0].$2, valleys[0], valleyY,
    tips[1].$1, tips[1].$2, valleys[1], valleyY,
    tips[2].$1, tips[2].$2, valleys[2], valleyY,
    tips[3].$1, tips[3].$2, valleys[3], valleyY,
    tips[4].$1, tips[4].$2, 68, 40.5,
  ]);
  final beads = [
    for (final (x, y) in tips) _circle(x, y - 2.2, x == 50 ? 4.1 : 3.6),
  ];
  final silhouette = _union([
    _base(22.5),
    body,
    _rect(32, 40.5, 68, 46.5),
    crown,
    if (!small) ...beads,
  ]);
  return _Model(
    seed: 53,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 46.5, 100, 78.5), _G.body, 60),
      _Pane(_rect(0, 40.5, 100, 46.5), _G.band, 20),
      _Pane(_rect(0, 0, 100, 40.5), _G.head, 45),
      _Pane(_rect(0, 0, valleys[0], 40.5), _G.head, 30, minPx: _crownPx),
      _Pane(
        _rect(valleys[0], 0, valleys[1], 40.5),
        _G.head,
        65,
        minPx: _crownPx,
      ),
      _Pane(
        _rect(valleys[1], 0, valleys[2], 40.5),
        _G.head,
        40,
        minPx: _crownPx,
      ),
      _Pane(
        _rect(valleys[2], 0, valleys[3], 40.5),
        _G.head,
        80,
        minPx: _crownPx,
      ),
      _Pane(_rect(valleys[3], 0, 100, 40.5), _G.head, 50, minPx: _crownPx),
      for (final b in beads) _Pane(b, _G.band, 45, minPx: _crownPx),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
    ],
    cuts: [
      _Cut(_across(78.5)),
      _Cut(_across(46.5)),
      _Cut(_across(40.5)),
      for (final x in valleys)
        _Cut(_line([x, valleyY, x, 40.5]), minPx: _crownPx),
      for (final b in beads) _Cut(b, minPx: _crownPx),
    ],
    joints: [
      const _Joint(Offset(33.7, 78.5)),
      const _Joint(Offset(66.3, 78.5)),
      const _Joint(Offset(35, 46.5)),
      const _Joint(Offset(65, 46.5)),
      for (final x in valleys) _Joint(Offset(x, 40.5), minPx: _crownPx),
    ],
  );
}

_Model _king({bool small = false}) {
  final body =
      Path()
        ..moveTo(34, 79)
        ..cubicTo(39, 72, 42.5, 64, 42.5, 57)
        ..cubicTo(42.5, 51, 39, 47, 37, 44)
        ..lineTo(63, 44)
        ..cubicTo(61, 47, 57.5, 51, 57.5, 57)
        ..cubicTo(57.5, 64, 61, 72, 66, 79)
        ..close();
  final dome =
      Path()
        ..moveTo(36, 38.5)
        ..cubicTo(36, 29, 42, 25.5, 50, 25.5)
        ..cubicTo(58, 25.5, 64, 29, 64, 38.5)
        ..close();
  // A cross pattée: four arms flaring from the crossing. The upright is one
  // pane; each arm is leaded against it, so no pane is cut into the deep
  // corners where the arms meet.
  const cy = 17.4;
  final top = _poly([46.4, 9.8, 53.6, 9.8, 51.7, cy, 48.3, cy]);
  final foot = _poly([48.3, cy, 51.7, cy, 52.9, 27, 47.1, 27]);
  final left = _poly([41.6, 13.6, 48.4, cy - 1.7, 48.4, cy + 1.7, 41.6, 21.2]);
  final right = _poly([58.4, 13.6, 51.6, cy - 1.7, 51.6, cy + 1.7, 58.4, 21.2]);
  final cross =
      small
          // Small: every arm 6 units across, flaring a little at its end.
          ? _union([
            _poly([46.2, 9.8, 53.8, 9.8, 53, cy, 47, cy]),
            _rect(47, cy - 3, 53, 27),
            _poly([41.6, cy - 3.6, 47, cy - 3, 47, cy + 3, 41.6, cy + 3.6]),
            _poly([58.4, cy - 3.6, 53, cy - 3, 53, cy + 3, 58.4, cy + 3.6]),
          ])
          : _union([
            top,
            foot,
            left,
            right,
            _rect(48.2, cy - 1.8, 51.8, cy + 1.8),
          ]);
  final silhouette = _union([
    _base(22.5),
    body,
    _rect(33.5, 38, 66.5, 44),
    dome,
    cross,
  ]);
  return _Model(
    seed: 67,
    silhouette: silhouette,
    panes: [
      _Pane(_rect(0, 44, 50, 78.5), _G.body, 55),
      _Pane(_rect(50, 44, 100, 78.5), _G.body, 80),
      _Pane(_rect(0, 38, 100, 44), _G.band, 20),
      _Pane(_rect(0, 26.2, 100, 38), _G.head, 50),
      // At a size, the dome is glazed in two halves, cut from different
      // ends of the sheet.
      _Pane(_rect(0, 26.2, 50, 38), _G.head, 35, minPx: 72),
      _Pane(_rect(50, 26.2, 100, 38), _G.head, 120, tone: -0.03, minPx: 72),
      _Pane(_rect(0, 0, 100, 26.2), _G.band, 70),
      _Pane(_rect(0, 0, 48.4, 26.2), _G.band, 40, minPx: 100),
      _Pane(_rect(51.6, 0, 100, 26.2), _G.band, 25, minPx: 100),
      _Pane(_rect(0, 78.5, 100, 100), _G.band, 15),
    ],
    cuts: [
      _Cut(_across(78.5)),
      _Cut(_line([50, 44, 50, 78.5])),
      _Cut(_across(44)),
      _Cut(_across(38)),
      _Cut(_across(26.2)),
      _Cut(_line([50, 26.2, 50, 38]), minPx: 72),
      _Cut(_line([48.4, cy - 2.2, 48.4, cy + 2.2]), minPx: 100),
      _Cut(_line([51.6, cy - 2.2, 51.6, cy + 2.2]), minPx: 100),
    ],
    joints: const [
      _Joint(Offset(34.2, 78.5)),
      _Joint(Offset(65.8, 78.5)),
      _Joint(Offset(50, 78.5)),
      _Joint(Offset(50, 44)),
      _Joint(Offset(37, 44)),
      _Joint(Offset(63, 44)),
      _Joint(Offset(36, 38)),
      _Joint(Offset(64, 38)),
      _Joint(Offset(50, 26.2), minPx: 72),
      _Joint(Offset(50, 38), minPx: 72),
    ],
  );
}

// ---------------------------------------------------------------- pieces

/// Level of detail from the device-pixel size of a square: one glass and
/// the perimeter came below 32 px; every pane, came and joint from 32; the
/// glass's own reams and painted detail from 72; seeds from 300.
int _lod(double px) => px >= 72 ? 2 : (px >= 32 ? 1 : 0);

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels.
void paintLeadedPiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final m = (pixelSize < _smallPx ? _smallModels : _models)[kindIndex];
  final g = black ? _black : _white;
  final lod = _lod(pixelSize);
  final u = 100 / pixelSize; // glyph units per device pixel

  // Came widths never go under about a device pixel, or they shimmer away.
  final wp = math.max(3.0, 1.15 * u); // the perimeter came
  final wi = math.max(1.9, 0.85 * u); // cames between panes
  final cement = math.max(0.45, 0.42 * u); // its dark edge either side
  // At feed sizes the perimeter came lies outside the glass instead of
  // centred on its edge, so a king's cross or a queen's crown keeps all of
  // its glass: this is the came's full width, half of it under the glass.
  final tinyCame = wp * 1.7;

  c.save();
  c.translate(0, 1); // the floor at y = 88

  // 1. The piece's shadow on the window: tight, down and to the right, one
  // layer so the came and the glass do not double it.
  final shift = Offset(math.max(1.4, 0.6 * u), math.max(1.9, 0.8 * u));
  c.saveLayer(
    const Rect.fromLTRB(0, -1, 100, 99),
    Paint()..color = Color.fromRGBO(0, 0, 0, black ? 0.42 : 0.34),
  );
  final shadowFill = Paint()..color = _castShadow;
  if (lod > 0) {
    shadowFill.maskFilter = MaskFilter.blur(
      BlurStyle.normal,
      lod == 2 ? 0.9 : 0.6,
    );
  }
  final cast = m.silhouette.shift(shift);
  c.drawPath(cast, shadowFill);
  c.drawPath(
    cast,
    _stroke(_castShadow, lod == 0 ? tinyCame : wp)
      ..maskFilter = shadowFill.maskFilter,
  );
  c.restore();

  if (lod == 0) {
    _paintTiny(c, m, g, black: black, came: tinyCame);
    c.restore();
    return;
  }

  // 2. The glass.
  c.save();
  c.clipPath(m.silhouette);
  final fill = Paint()..isAntiAlias = true;
  for (var i = 0; i < m.panes.length; i++) {
    if (m.panes[i].minPx > pixelSize) continue;
    _paintPane(c, m, i, g, lod, pixelSize, black: black);
  }
  if (lod == 2) {
    // The room's window glinting off the glass. The cames are leaded over
    // it next, so it breaks at every lead.
    c.drawPath(_reflection, Paint()..shader = _glintShader(g.reflection));
  }
  // Painted detail.
  c.drawPath(m.eye, fill..color = lod == 2 ? g.eyeFill : g.smallEye);
  if (lod == 2) {
    final line = math.max(0.75, 0.6 * u);
    c.drawPath(m.lid, _stroke(g.trace, line));
    c.drawPath(m.traceFill, fill..color = g.mark);
    c.drawPath(m.trace, _stroke(g.mark, line));
    final glint = m.glint;
    final glintColor = g.catchlight;
    if (glint != null && glintColor != null) {
      c.drawCircle(glint, 0.6, fill..color = glintColor);
    }
  }
  // 3. The cames between panes: the cement line either side, the lead.
  final cuts = m.cutsFor(pixelSize);
  c.drawPath(cuts, _stroke(_Lead.deep, wi + cement));
  c.drawPath(cuts, _stroke(_Lead.base, wi - cement));
  if (lod == 2) {
    final sw = math.max(0.5 * u, 0.12 * wi);
    c.drawPath(
      _lip(m.innerFor(pixelSize), wi / 2 - cement - sw / 2, m.seed + 5),
      _stroke(_Lead.sheen.withValues(alpha: 0.3), sw),
    );
  }
  c.restore();

  // 4. The perimeter came, heavier, centred on the silhouette.
  c.drawPath(m.silhouette, _stroke(_Lead.deep, wp));
  if (lod == 2) {
    // Came is pressed round the glass by hand: here and there it sits a
    // hair wider.
    c.drawPath(m.swells, _stroke(_Lead.deep, wp * 1.07));
  }
  c.drawPath(m.silhouette, _stroke(_Lead.base, wp - 2 * cement));
  // 5. The lead's upper-left lip takes the room's light, in broken runs.
  final sw = math.max(0.55 * u, 0.12 * wp);
  c.drawPath(
    _lip(m.outline, wp / 2 - cement - sw / 2, m.seed),
    _stroke(_Lead.sheen.withValues(alpha: lod == 2 ? 0.42 : 0.34), sw),
  );

  // 6. Solder at every meeting of cames: flat tin close to the lead's own
  // tone, quieter still at the middle sizes so the outline stays clean.
  final w = (wp + wi) / 2;
  for (var i = 0; i < m.joints.length; i++) {
    final j = m.joints[i];
    if (j.minPx > pixelSize) continue;
    _tin(
      c,
      j.at,
      w,
      m.jointArms[i],
      m.seed * 31 + i,
      light: lod == 2 ? 1 : 0.3,
      shade: lod == 2,
    );
  }
  c.restore();
}

/// A piece under 32 device pixels: one glass and its foot, so a feed card
/// still sees which side a piece is on. Its perimeter came, [came] wide, is
/// laid first and the glass over it, so the lead shows only outside the
/// glass and a king's cross or a queen's crown keeps all of its glass.
void _paintTiny(
  Canvas c,
  _Model m,
  _Side g, {
  required bool black,
  required double came,
}) {
  c.drawPath(m.silhouette, _stroke(_Lead.deep, came));
  if (black) {
    // A sliver of the came's lit lip on the black pieces only: what lifts
    // them off a dark pane. The glass covers it wherever it strays inside,
    // so it survives only on the lead's upper-left.
    final d = 0.18 * came;
    c.drawPath(
      m.silhouette.shift(Offset(-d, -d)),
      _stroke(_Lead.sheen.withValues(alpha: 0.5), 0.2 * came),
    );
  }
  final fill =
      Paint()
        ..isAntiAlias = true
        ..color = g.tinyBody;
  c.drawPath(m.silhouette, fill);
  for (var i = 0; i < m.panes.length; i++) {
    if (m.panes[i].glass != _G.band || m.bounds[i].top < 70) continue;
    c.drawPath(m.shapes[i], fill..color = g.tinyBand);
  }
}

/// The room's window glinting off a piece at large sizes: one broad, soft
/// sheen crossing the upper left at -58 degrees, sharpest on the side that
/// faces the light and falling away behind it, so it reads as light on
/// glass and never as a scratch.
const _glintMid = Offset(38, 40);
const _glintHalf = 5.5;
const _glintAngle = -58 * math.pi / 180;

/// Toward the lower right, across the sheen.
final Offset _glintAcross = Offset(
  -math.sin(_glintAngle),
  math.cos(_glintAngle),
);

final Path _reflection = () {
  final along = Offset(math.cos(_glintAngle), math.sin(_glintAngle)) * 80;
  final half = _glintAcross * _glintHalf;
  return Path()..addPolygon([
    _glintMid - along - half,
    _glintMid + along - half,
    _glintMid + along + half,
    _glintMid - along + half,
  ], true);
}();

/// The sheen's light: no edge anywhere, a quick rise toward the light and
/// a long fall away from it.
Shader _glintShader(Color c) {
  final clear = c.withValues(alpha: 0);
  return Gradient.linear(
    _glintMid - _glintAcross * _glintHalf,
    _glintMid + _glintAcross * _glintHalf,
    [
      clear,
      c.withValues(alpha: c.a * 0.55),
      c,
      c.withValues(alpha: c.a * 0.3),
      clear,
    ],
    const [0, 0.18, 0.36, 0.68, 1],
  );
}

void _paintPane(
  Canvas c,
  _Model m,
  int i,
  _Side g,
  int lod,
  double px, {
  required bool black,
}) {
  final pane = m.panes[i];
  final shape = m.shapes[i];
  final b = m.bounds[i];
  final override = black ? pane.blackGlass : null;
  final glass = g.of(override ?? pane.glass, px);
  final tone =
      override == null ? m.tones[i] : m.tones[i] - pane.tone + pane.blackTone;
  final core = _scale(glass.core, tone);
  // The sheet's thickness: thin (light) on one side, thick on the other.
  final a = pane.angle * math.pi / 180;
  final dir = Offset(math.cos(a), math.sin(a));
  final half = (b.width * dir.dx.abs() + b.height * dir.dy.abs()) / 2;
  c.drawPath(
    shape,
    Paint()
      ..shader = Gradient.linear(b.center - dir * half, b.center + dir * half, [
        _scale(core, g.thin),
        _scale(core, g.thick),
      ]),
  );

  c.save();
  c.clipPath(shape);
  final fit = (b.shortestSide / 16).clamp(0.35, 1.0);
  if (lod == 2) {
    // Reams: the sheet's own streaks, drawn out with it. In opal they are
    // the milk; in smoke, drifts of warmer and denser smoke.
    for (final (path, light) in m.ribbons[i]) {
      c.drawPath(
        path,
        Paint()
          ..color = light ? glass.wisp : glass.vein
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.1 * fit + 0.3),
      );
    }
  }
  // Toward the came the glass sits thick in the flange: darker and deeper,
  // in a narrow margin, so the pane stays flat glass and not a cushion. A
  // pane cut from a thinner part of the sheet deepens less.
  final thinner =
      override == null ? 0.0 : (pane.blackTone * 2).clamp(0.0, 0.85).toDouble();
  c.drawPath(
    shape,
    _stroke(
        glass.edge.withValues(alpha: g.edging * (1 - thinner)),
        (lod == 2 ? 3.5 : 5.0) * fit,
      )
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        (lod == 2 ? 1.2 : 1.8) * fit,
      ),
  );
  if (pane.bullseye) _paintBullseye(c, b, core, glass.edge, lod);
  if (lod == 2 && px >= 300) {
    // Seeds: a small bubble drawn out with the sheet, a clear core in a
    // thin refracting rim. Only where it is big enough to read as a
    // bubble; smaller, it reads as a scratch.
    for (final (p, len, s) in m.seeds[i]) {
      c.save();
      c.translate(p.dx, p.dy);
      c.rotate(s);
      final bubble = Rect.fromCenter(
        center: Offset.zero,
        width: len * 2.1,
        height: len * 1.05,
      );
      c.drawOval(bubble.deflate(0.25), Paint()..color = g.seedCore);
      c.drawOval(bubble, _stroke(g.seedRim, 0.32));
      c.restore();
    }
  }
  c.restore();
}

/// Crown glass: spun from a gather, thickest at the centre, where the pontil
/// left its boss, rippled in rings around it.
void _paintBullseye(Canvas c, Rect b, Color core, Color edge, int lod) {
  // The roundel is the circle the bounds were cut from.
  final r = b.width / 2;
  final o = Offset(b.center.dx, b.top + r);
  if (lod == 2) {
    final ring =
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge.withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5);
    c.drawCircle(o, r * 0.78, ring..strokeWidth = 1.1);
    c.drawCircle(o, r * 0.56, ring..strokeWidth = 1.3);
  }
  // The boss: a knot of thick glass, darkest where the pontil held it,
  // with no hard edge.
  c.drawCircle(
    o,
    r * 0.42,
    Paint()
      ..shader = Gradient.radial(
        o,
        r * 0.42,
        [
          Color.lerp(core, edge, 0.55)!,
          Color.lerp(core, edge, 0.3)!,
          core.withValues(alpha: 0),
        ],
        const [0, 0.45, 1],
      ),
  );
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: a quarry window. Every
/// square is a pane cut from its own sheet of hand-made glass (pale antique
/// or olive), lit from behind: brightest in its core, deeper toward the
/// came, thin to thick across, with soft reams and a few seeds. Sheets of
/// one glass differ only a little from each other; the hand-made variation
/// lives inside each pane. The panes are held in a lead grid with a heavier
/// came round the window, and every crossing is soldered. Baked once per
/// size.
void paintLeadedSurface(Canvas c, double side) {
  final sq = side / 8;
  final w = math.max(1.0, sq * 0.036); // the came between two quarries
  // The window's border came, a little heavier than the half of a came
  // each square owns on its other sides: a highlight on an edge square
  // then takes about as much lead as on any other square, instead of
  // laying a strip along the border.
  final rim = math.max(1.0, w * 0.62);
  final detail = _smooth(28, 90, sq); // reams
  final seedy = _smooth(140, 190, sq); // seeds, only where a bubble is a bubble
  final sheen = _smooth(16, 48, sq); // the came's lip, the solder
  final bend = math.min(w * 0.4, 1.6);
  // The corner panes are rounded to sit concentric inside the board's own
  // rounding (a board is usually rounded by about 1.6% of its side), so the
  // border came keeps its width round the corner instead of swelling.
  final corner = (side * 0.016 - rim).clamp(bend, sq * 0.25).toDouble();

  c.drawRect(Rect.fromLTWH(0, 0, side, side), Paint()..color = _Lead.base);

  final edges = Path();
  for (var row = 0; row < 8; row++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + row).isEven; // row 0 is the eighth rank
      final l = file == 0 ? rim : file * sq + w / 2;
      final t = row == 0 ? rim : row * sq + w / 2;
      final r = file == 7 ? side - rim : (file + 1) * sq - w / 2;
      final b = row == 7 ? side - rim : (row + 1) * sq - w / 2;
      Radius k(bool isCorner) => Radius.circular(isCorner ? corner : bend);
      final pane = RRect.fromLTRBAndCorners(
        l,
        t,
        r,
        b,
        topLeft: k(file == 0 && row == 0),
        topRight: k(file == 7 && row == 0),
        bottomRight: k(file == 7 && row == 7),
        bottomLeft: k(file == 0 && row == 7),
      );
      _paintQuarry(c, pane, light, row * 8 + file, sq, detail, seedy);
      edges.addRRect(pane);
    }
  }
  // The cement line where every pane goes into its came.
  c.drawPath(
    edges,
    _stroke(
      _Lead.deep.withValues(alpha: 0.45 + 0.5 * sheen),
      math.max(0.6, w * 0.24),
    ),
  );

  if (sheen <= 0) return;
  // The came's flat face: a touch lighter toward the light, a touch darker
  // away from it; and on its lit lip, the room's light in broken runs.
  final faceLit = Paint()..color = _Lead.sheen.withValues(alpha: 0.07 * sheen);
  final faceDark = Paint()..color = _Lead.deep.withValues(alpha: 0.3 * sheen);
  final lip = Path();
  final rng = math.Random(733);
  void came(double at, double width, bool horizontal, double from, double to) {
    final lo = at - width / 2;
    Rect band(double a, double b) =>
        horizontal
            ? Rect.fromLTRB(from, lo + width * a, to, lo + width * b)
            : Rect.fromLTRB(lo + width * a, from, lo + width * b, to);
    c.drawRect(band(0.12, 0.5), faceLit);
    c.drawRect(band(0.68, 0.94), faceDark);
    final y = lo + width * 0.3;
    var x = from + rng.nextDouble() * sq * 0.4;
    while (x < to) {
      final end = math.min(to, x + sq * (0.2 + rng.nextDouble() * 0.8));
      if (horizontal) {
        lip
          ..moveTo(x, y)
          ..lineTo(end, y);
      } else {
        lip
          ..moveTo(y, x)
          ..lineTo(y, end);
      }
      x = end + sq * (0.15 + rng.nextDouble() * 0.7);
    }
  }

  for (var i = 1; i < 8; i++) {
    came(i * sq, w, true, rim, side - rim);
    came(i * sq, w, false, rim, side - rim);
  }
  came(rim / 2, rim, true, 0, side);
  came(side - rim / 2, rim, true, 0, side);
  came(rim / 2, rim, false, 0, side);
  came(side - rim / 2, rim, false, 0, side);
  c.drawPath(
    lip,
    _stroke(
      _Lead.sheen.withValues(alpha: 0.3 * sheen),
      math.max(0.5, w * 0.13),
    ),
  );

  // Solder at every crossing, and at each T where a came meets the
  // border: the tin runs along the border came and in, never out past it.
  const left = math.pi, up = -math.pi / 2, right = 0.0, down = math.pi / 2;
  final joints = <(Offset, List<double>)>[
    for (var i = 1; i < 8; i++)
      for (var j = 1; j < 8; j++)
        (Offset(i * sq, j * sq), const [right, down, left, up]),
    for (var i = 1; i < 8; i++) ...[
      (Offset(i * sq, rim - w * 0.3), const [down, left, right]),
      (Offset(i * sq, side - rim + w * 0.3), const [up, left, right]),
      (Offset(rim - w * 0.3, i * sq), const [right, up, down]),
      (Offset(side - rim + w * 0.3, i * sq), const [left, up, down]),
    ],
  ];
  for (var n = 0; n < joints.length; n++) {
    final (p, arms) = joints[n];
    _tin(c, p, w, arms, 7001 + n * 17, light: sheen);
  }
}

void _paintQuarry(
  Canvas c,
  RRect r,
  bool light,
  int index,
  double sq,
  double detail,
  double seedy,
) {
  // Each pane draws its own numbers, so a pane looks the same at every size.
  final rng = math.Random(4099 + index * 31);
  // Its sheet: a few degrees of hue and a couple of percent of value off
  // its neighbours, no more. The hand-made variation lives inside the pane.
  final hue = (rng.nextDouble() - 0.5) * 6;
  final value = (rng.nextDouble() - 0.5) * 0.04;
  final core = _hsl(
    light ? _Window.paleCore : _Window.oliveCore,
    dh: hue,
    dl: value,
  );
  // At feed sizes the deeper glass in the came would only thicken the
  // lead into a dark grid, so it fades into the pane's own colour.
  final flat = (1 - _smooth(28, 90, sq)) * (1 - _smooth(44, 60, sq));
  final edge =
      Color.lerp(
        _hsl(light ? _Window.paleEdge : _Window.oliveEdge, dh: hue, dl: value),
        core,
        flat,
      )!;
  final a = rng.nextDouble() * math.pi * 2; // where the sheet runs thick
  final s = rng.nextDouble() * math.pi; // the sheet's draw direction
  final reamSeed = rng.nextInt(1 << 30);
  final seedSeed = rng.nextInt(1 << 30);

  c.save();
  c.clipRRect(r);
  // 1. The glass where it sits thick in the came.
  c.drawRRect(r, Paint()..color = edge);
  // 2. Its body, lit through, flat glass: it deepens only in a narrow
  // margin at the came, and that margin sits off centre toward the
  // sheet's thick side, so the pane is never a cushion darkening evenly
  // all round. Across it the glass runs a little thin (paler) to thick
  // (deeper, richer).
  final inset = math.max(0.6, sq * 0.028);
  final toThick = Offset(math.cos(a), math.sin(a));
  final d = toThick * (r.width * 0.5);
  final thin =
      light
          ? _hsl(core, dl: 0.025, ds: -0.02)
          : _hsl(core, dl: 0.03, ds: -0.02);
  final thick =
      light
          ? _hsl(core, dl: -0.03, ds: 0.03)
          : _hsl(core, dl: -0.035, ds: 0.025);
  c.drawRRect(
    r.deflate(inset).shift(-toThick * (inset * 0.6)),
    Paint()
      ..shader = Gradient.linear(r.center - d, r.center + d, [thin, thick])
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, inset),
  );
  if (detail > 0) {
    // 3. Reams: soft curved ribbons drawn out with the sheet, side by side
    // on one shared wave, so they never converge.
    final rr = math.Random(reamSeed);
    final n = 2 + rr.nextInt(2);
    final k = 0.3 + rr.nextDouble() * 0.35;
    final phase = rr.nextDouble() * math.pi * 2;
    final spacing = sq * (0.2 + rr.nextDouble() * 0.08);
    final across = Offset(-math.sin(s), math.cos(s));
    for (var i = 0; i < n; i++) {
      final o =
          (i - (n - 1) / 2) * spacing + (rr.nextDouble() - 0.5) * sq * 0.06;
      final bright = rr.nextDouble() < 0.55;
      final ream = _ream(
        r.center + across * o,
        s,
        sq * 1.6,
        sq * (0.07 + rr.nextDouble() * 0.08),
        sq * (0.05 + rr.nextDouble() * 0.05),
        k,
        phase,
        rr,
      );
      final alpha =
          (bright ? (light ? 0.11 : 0.065) : (light ? 0.032 : 0.065)) * detail;
      final tint =
          bright
              ? const Color(0xFFFFFFF4)
              : (light ? const Color(0xFF55624E) : const Color(0xFF1F2206));
      c.drawPath(
        ream,
        Paint()
          ..color = tint.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sq * 0.035),
      );
    }
  }
  if (seedy > 0) {
    // 4. Seeds: now and then a bubble drawn out with the sheet, a clear
    // core in a thin refracting rim.
    final sr = math.Random(seedSeed);
    final roll = sr.nextDouble();
    final count = roll < 0.45 ? 0 : (roll < 0.88 ? 1 : 2);
    final inner = r.deflate(sq * 0.2);
    for (var i = 0; i < count; i++) {
      final p = Offset(
        inner.left + sr.nextDouble() * inner.width,
        inner.top + sr.nextDouble() * inner.height,
      );
      final len = sq * (0.04 + sr.nextDouble() * 0.03);
      final h = len * (0.44 + sr.nextDouble() * 0.12);
      c.save();
      c.translate(p.dx, p.dy);
      c.rotate(s + (sr.nextDouble() - 0.5) * 0.2);
      final bubble = Rect.fromCenter(
        center: Offset.zero,
        width: len,
        height: h,
      );
      c.drawOval(
        bubble,
        Paint()
          ..color = const Color(
            0xFFFFFFF8,
          ).withValues(alpha: (light ? 0.5 : 0.3) * seedy),
      );
      c.drawOval(
        bubble,
        _stroke(
          _hsl(edge, dl: -0.04).withValues(alpha: 0.42 * seedy),
          math.max(0.6, h * 0.13),
        ),
      );
      c.restore();
    }
  }
  c.restore();
}
