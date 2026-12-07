// Art primitives for the "Vectors" concept: pieces whose shape is their
// movement, inked onto a pencil-shaded drafting sheet. Test-only prototype;
// nothing here is used by the package.
//
// Three drafting media carry three kinds of information:
//   ink          the position now (the pieces),
//   pencil       the game's memory (trajectories of past moves, fading),
//   red pencil   events (a capture struck out, the line of a check).
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

abstract final class VPal {
  /// Drafting film: a cool, faintly green white. Not cream, not UI grey.
  static const ui.Color paper = ui.Color(0xFFE6E8E1);

  /// Graphite at full deposit; dark squares are this rubbed into the tooth.
  static const ui.Color graphite = ui.Color(0xFF5E625D);

  /// Technical-pen ink.
  static const ui.Color ink = ui.Color(0xFF191A18);

  /// Opaque white gouache: the body of a white piece.
  static const ui.Color gouache = ui.Color(0xFFFBFBF7);

  /// Pencil for trajectories.
  static const ui.Color pencil = ui.Color(0xFF353834);

  /// Red pencil for revision marks. Brick, pulled toward the graphite.
  static const ui.Color redPencil = ui.Color(0xFF9E4A3C);

  static const ui.Color lettering = ui.Color(0xFF474A45);

  /// The table the sheet lies on, for presentation only.
  static const ui.Color desk = ui.Color(0xFF161614);
}

// Piece kinds, in the package's atlas order.
const int kPawn = 0;
const int kKnight = 1;
const int kBishop = 2;
const int kRook = 3;
const int kQueen = 4;
const int kKing = 5;

// ------------------------------------------------------------------ glyphs

/// One piece mark in a 100 x 100 box.
final class VGlyph {
  VGlyph(this.body, this.skeleton, this.hub, this.hubR, this.tips, this.w);

  /// Union silhouette.
  final ui.Path body;

  /// The movement vectors, as open strokes along each ray's centreline.
  final ui.Path skeleton;

  /// The origin: where the piece stands, where every vector starts.
  final ui.Offset hub;
  final double hubR;

  /// Slider tips (point, outward direction): their vectors continue.
  final List<(ui.Offset, ui.Offset)> tips;

  /// Bar width used, in glyph units.
  final double w;
}

/// Construction parameters of the mark family. Variants exist only while
/// the concept is being drawn; the chosen set is [VStyle.house].
final class VStyle {
  const VStyle({
    this.w = 13,
    this.tip = 0.62,
    this.taper = 0.86,
    this.rookReach = 40,
    this.bishopReach = 45,
    this.queenW = 0.86,
    this.hub = 0.95,
    this.pawn = 'trident',
    this.king = 'stub',
    this.knight = 'square',
    this.slider = 'point',
  });

  final double w;
  final double tip;
  final double taper;
  final double rookReach;
  final double bishopReach;
  final double queenW;
  final double hub;
  final String pawn;
  final String king;
  final String knight;
  final String slider;

  static const VStyle house = VStyle();
}

/// Bar width in glyph units for a square of [px] device pixels: the house
/// width from ~32 px up, thickening below so a white bar keeps paper inside
/// its outline down to 20 px squares.
double barWidth(double px, [VStyle s = VStyle.house]) =>
    math.max(s.w, 420 / px);

ui.Offset _dir(double deg) {
  final a = deg * math.pi / 180;
  return ui.Offset(math.cos(a), -math.sin(a));
}

ui.Path _poly(List<ui.Offset> pts) {
  final p = ui.Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final q in pts.skip(1)) {
    p.lineTo(q.dx, q.dy);
  }
  return p..close();
}

ui.Path _disc(ui.Offset c, double r) =>
    ui.Path()..addOval(ui.Rect.fromCircle(center: c, radius: r));

ui.Path _union(Iterable<ui.Path> paths) =>
    paths.reduce((a, b) => ui.Path.combine(ui.PathOperation.union, a, b));

/// Builds piece [kind] for a square of [px] device pixels.
///
/// [grow] (queen only) scales each of the eight rays from the hub, for the
/// promotion morph: N, NE, E, SE, S, SW, W, NW.
VGlyph buildGlyph(
  int kind, {
  required double px,
  bool black = false,
  List<double>? grow,
  VStyle style = VStyle.house,
}) {
  final s = style;
  final w = barWidth(px, s);
  const c = ui.Offset(50, 50);
  final parts = <ui.Path>[];
  final skel = ui.Path();
  final tips = <(ui.Offset, ui.Offset)>[];
  var hub = c;
  var hubR = w * s.hub;
  var drawHub = true;

  void line(ui.Offset a, ui.Offset b) =>
      skel
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);

  /// A sliding ray: "keeps going". Ends in a cut point, or square.
  void slider(ui.Offset o, double deg, double len, double bw) {
    final u = _dir(deg);
    final n = ui.Offset(-u.dy, u.dx);
    final tipLen = s.slider == 'point' ? math.min(bw * s.tip, len * 0.4) : 0.0;
    final w1 = bw * s.taper;
    final base = o + u * (len - tipLen);
    final tip = o + u * len;
    parts.add(
      _poly([
        o + n * (bw / 2),
        base + n * (w1 / 2),
        if (tipLen > 0) tip,
        base - n * (w1 / 2),
        o - n * (bw / 2),
      ]),
    );
    tips.add((tip, u));
    final start = o + u * (hubR * 0.4);
    final end = o + u * (len - tipLen - bw * 0.35);
    if ((end - o).distance > (start - o).distance) line(start, end);
  }

  /// A stepping ray: "stops here". A bar ending in a slab across it.
  void stepper(
    ui.Offset o,
    double deg,
    double len,
    double bw, {
    double slab = 1.6,
    double thick = 0.5,
  }) {
    final u = _dir(deg);
    final n = ui.Offset(-u.dy, u.dx);
    final half = bw * slab / 2;
    final t = bw * thick;
    final inner = o + u * (len - t);
    final outer = o + u * len;
    parts
      ..add(
        _poly([
          o + n * (bw / 2),
          inner + n * (bw / 2),
          inner - n * (bw / 2),
          o - n * (bw / 2),
        ]),
      )
      ..add(
        _poly([
          inner + n * half,
          outer + n * half,
          outer - n * half,
          inner - n * half,
        ]),
      );
    final mid = o + u * (len - t / 2);
    line(o + u * (hubR * 0.4), mid);
    if (half - t * 0.6 > bw * 0.2) {
      line(mid + n * (half - t * 0.6), mid - n * (half - t * 0.6));
    }
  }

  /// A short ray with a round end.
  void stub(ui.Offset o, double deg, double len, double bw) {
    final u = _dir(deg);
    final n = ui.Offset(-u.dy, u.dx);
    final end = o + u * (len - bw / 2);
    parts
      ..add(
        _poly([
          o + n * (bw / 2),
          end + n * (bw / 2),
          end - n * (bw / 2),
          o - n * (bw / 2),
        ]),
      )
      ..add(_disc(end, bw / 2));
    line(o + u * (hubR * 0.4), end);
  }

  ui.Path rect(double l, double t, double r, double b) =>
      ui.Path()..addRect(ui.Rect.fromLTRB(l, t, r, b));

  switch (kind) {
    case kRook:
      for (final deg in [0.0, 90.0, 180.0, 270.0]) {
        slider(c, deg, s.rookReach, w);
      }
    case kBishop:
      for (final deg in [45.0, 135.0, 225.0, 315.0]) {
        slider(c, deg, s.bishopReach, w);
      }
    case kQueen:
      final qw = w * s.queenW;
      hubR = w * 1.02;
      const dirs = [90.0, 45.0, 0.0, 315.0, 270.0, 225.0, 180.0, 135.0];
      for (var i = 0; i < 8; i++) {
        final full = dirs[i] % 90 == 0 ? s.rookReach : s.bishopReach;
        final g = grow == null ? 1.0 : grow[i].clamp(0.0, 1.0);
        if (g <= 0.02) continue;
        slider(c, dirs[i], hubR * 0.7 + (full - hubR * 0.7) * g, qw);
      }
    case kKing:
      switch (s.king) {
        case 'stub':
          // Eight short, heavy rays with round ends: one step each way.
          final kw = w * 1.3;
          hubR = w * 1.25;
          for (var i = 0; i < 8; i++) {
            stub(c, i * 45.0, i.isEven ? 27 : 28.5, kw);
          }
        case 'slab':
          final kw = w * 1.22;
          hubR = w * 1.2;
          for (var i = 0; i < 8; i++) {
            stepper(c, i * 45.0, i.isEven ? 28 : 29.5, kw, slab: 1.3);
          }
        case 'asterisk':
        case 'asterisk2':
        case 'compass':
          // The queen's eight directions at one step's reach: short, heavy,
          // cut square, with daylight between them.
          final thin = s.king != 'asterisk';
          final kw = w * (thin ? 0.9 : 1.08);
          hubR = w * 0.9;
          drawHub = false;
          for (var i = 0; i < 8; i++) {
            final u = _dir(i * 45.0);
            final n = ui.Offset(-u.dy, u.dx);
            final reach = switch (s.king) {
              'compass' => i.isEven ? 33.0 : 25.0,
              'asterisk2' => 31.5,
              _ => 30.0,
            };
            final end = c + u * reach;
            parts.add(
              _poly([
                c + n * (kw / 2),
                end + n * (kw / 2),
                end - n * (kw / 2),
                c - n * (kw / 2),
              ]),
            );
            line(c + u * (w * 0.5), c + u * (30.0 - kw * 0.42));
          }
          parts.add(_disc(c, kw * 0.75));
        case 'block':
          // The queen's eight directions, short and heavy, cut square: the
          // same mark at one step's reach.
          final kw = w * 1.42;
          hubR = w * 1.2;
          for (var i = 0; i < 8; i++) {
            final u = _dir(i * 45.0);
            final n = ui.Offset(-u.dy, u.dx);
            final len = i.isEven ? 27.5 : 29.0;
            final end = c + u * len;
            parts.add(
              _poly([
                c + n * (kw / 2),
                end + n * (kw / 2),
                end - n * (kw / 2),
                c - n * (kw / 2),
              ]),
            );
            line(c + u * (hubR * 0.4), c + u * (len - kw * 0.3));
          }
        default: // 'ring': a big hub the short rays leave from, capped
          final kw = w * 1.1;
          hubR = w * 1.55;
          for (var i = 0; i < 8; i++) {
            stepper(c, i * 45.0, 30, kw, slab: 1.25, thick: 0.55);
          }
      }
    case kPawn:
      final up = black ? 270.0 : 90.0;
      final sy = black ? -1.0 : 1.0;
      switch (s.pawn) {
        case 'trident':
          // The pawn's whole movement: one step forward and the two capture
          // diagonals, all stopped after one.
          hub = ui.Offset(50, 50 + 13 * sy);
          hubR = w * 1.0;
          stepper(hub, up, 30, w, slab: 1.35);
          stepper(hub, up + 45, 24, w * 0.92, slab: 1.35);
          stepper(hub, up - 45, 24, w * 0.92, slab: 1.35);
        case 'chevron':
          hub = ui.Offset(50, 50 + 12 * sy);
          hubR = w * 0.9;
          drawHub = false;
          final apex = ui.Offset(50, 50 - 14 * sy);
          final u1 = _dir(up + 135);
          final u2 = _dir(up - 135);
          final la = apex + u1 * 27;
          final ra = apex + u2 * 27;
          final n1 = ui.Offset(-u1.dy, u1.dx) * (w / 2);
          final n2 = ui.Offset(-u2.dy, u2.dx) * (w / 2);
          parts
            ..add(_poly([apex + n1, la + n1, la - n1, apex - n1]))
            ..add(_poly([apex + n2, ra + n2, ra - n2, apex - n2]))
            ..add(_disc(apex, w * 0.5));
          line(apex, la);
          line(apex, ra);
        case 'foot':
          // The crow's foot: the pawn's whole movement, one step forward and
          // the two capture diagonals, fanning from where it stands. It is
          // also the surveyor's benchmark mark.
          drawHub = false;
          final pw = w * 1.02;
          hub = ui.Offset(50, 50 + 14 * sy);
          hubR = pw * 0.62;
          for (final deg in [up - 45, up, up + 45]) {
            final u = _dir(deg);
            final n = ui.Offset(-u.dy, u.dx);
            final len = deg == up ? 30.0 : 31.0;
            final end = hub + u * len;
            parts.add(
              _poly([
                hub + n * (pw / 2),
                end + n * (pw / 2),
                end - n * (pw / 2),
                hub - n * (pw / 2),
              ]),
            );
            line(hub + u * (pw * 0.45), hub + u * (len - pw * 0.42));
          }
          parts.add(_disc(hub, hubR));
        case 'flat':
          // A heavy chevron with its point cut flat: it points forward and
          // stops after one step. Its arms are the two capture diagonals.
          drawHub = false;
          final pw = w * 1.18;
          final apexY = 50 - 12 * sy;
          final armY = 50 + 11 * sy;
          final rise = (armY - apexY).abs();
          final flat = pw * 0.5; // half-width of the cut top
          final outer = flat + rise; // 45-degree outer edges
          final inner = outer - pw * math.sqrt2;
          hub = ui.Offset(50, armY - pw * 0.4 * sy);
          parts.add(
            _poly([
              ui.Offset(50 - flat, apexY),
              ui.Offset(50 + flat, apexY),
              ui.Offset(50 + outer, armY),
              ui.Offset(50 + inner, armY),
              ui.Offset(50, armY - inner * sy),
              ui.Offset(50 - inner, armY),
              ui.Offset(50 - outer, armY),
            ]),
          );
          final mid = ui.Offset(50, apexY + pw * 0.45 * sy);
          line(mid, ui.Offset(50 - outer + pw * 0.75, armY - pw * 0.25 * sy));
          line(mid, ui.Offset(50 + outer - pw * 0.75, armY - pw * 0.25 * sy));
        case 'wedge':
          // A truncated wedge: wide where it stands, narrow and flat where
          // it is going.
          drawHub = false;
          final back = 50 + 17 * sy;
          final front = 50 - 18 * sy;
          hub = ui.Offset(50, back - 6 * sy);
          parts.add(
            _poly([
              ui.Offset(50 - w * 1.45, back),
              ui.Offset(50 + w * 1.45, back),
              ui.Offset(50 + w * 0.5, front),
              ui.Offset(50 - w * 0.5, front),
            ]),
          );
          line(ui.Offset(50, back - 3 * sy), ui.Offset(50, front + 4 * sy));
        default: // 'beam'
          drawHub = false;
          final base = ui.Offset(50, 50 + 20 * sy);
          hub = base;
          parts.add(
            _poly([
              base + ui.Offset(-w * 1.5, 0),
              base + ui.Offset(w * 1.5, 0),
              base + ui.Offset(w * 1.5, -w * 0.62 * sy),
              base + ui.Offset(-w * 1.5, -w * 0.62 * sy),
            ]),
          );
          stepper(base, up, 40, w, slab: 1.6);
      }
    case kKnight:
      // Two squares one way, one across: the jump drawn as its own L.
      const x0 = 36.0;
      const yTop = 24.0;
      const yHub = 77.0;
      const xLand = 67.0;
      hub = const ui.Offset(x0, yHub);
      hubR = w * 0.95;
      switch (s.knight) {
        case 'gamma':
        case 'gammaSerif':
          // The jump as a bold L: two up, one across, square cut. The only
          // mark that turns a corner, which is all a knight needs to be.
          drawHub = false;
          final gx = 40.0;
          final gTop = 25.0;
          final gFoot = 79.0;
          final gEnd = 70.0;
          hub = ui.Offset(gx, gFoot - w * 0.75);
          hubR = w * 0.7;
          parts
            ..add(rect(gx - w / 2, gTop - w / 2, gx + w / 2, gFoot))
            ..add(rect(gx - w / 2, gTop - w / 2, gEnd, gTop + w / 2));
          if (s.knight == 'gammaSerif') {
            parts.add(
              rect(gEnd - w * 0.55, gTop - w * 0.82, gEnd, gTop + w * 0.82),
            );
          }
          line(ui.Offset(gx, gFoot - w * 0.75), ui.Offset(gx, gTop));
          line(ui.Offset(gx, gTop), ui.Offset(gEnd - w * 0.4, gTop));
        case 'horse':
          // Still exactly the jump, two up and one across, but cut so it
          // reads as the horse: the stem is the neck, the arm the head, a
          // slanted muzzle where it lands and one ear on the corner.
          final hx = 56.0;
          final hTop = 31.0;
          final hFront = 31.0;
          hub = ui.Offset(hx, yHub);
          hubR = w * 0.95;
          parts
            ..add(rect(hx - w / 2, hTop - w / 2, hx + w / 2, yHub))
            ..add(
              _poly([
                ui.Offset(hFront, hTop - w / 2),
                ui.Offset(hx + w / 2, hTop - w / 2),
                ui.Offset(hx + w / 2, hTop + w / 2),
                ui.Offset(hFront + w * 0.62, hTop + w / 2),
              ]),
            )
            ..add(
              _poly([
                ui.Offset(hx - w * 0.1, hTop - w / 2 + 0.5),
                ui.Offset(hx + w / 2, hTop - w / 2 + 0.5),
                ui.Offset(hx + w * 0.42, hTop - w / 2 - w * 0.95),
              ]),
            );
          line(ui.Offset(hx, yHub - hubR * 0.4), ui.Offset(hx, hTop));
          line(ui.Offset(hx, hTop), ui.Offset(hFront + w * 0.55, hTop));
        case 'square':
          // A set-square L: mitred corner, standing on its origin, a slab
          // where it lands.
          parts
            ..add(rect(x0 - w / 2, yTop - w / 2, x0 + w / 2, yHub))
            ..add(rect(x0 - w / 2, yTop - w / 2, xLand, yTop + w / 2))
            ..add(rect(xLand - w * 0.5, yTop - w * 0.8, xLand, yTop + w * 0.8));
          line(ui.Offset(x0, yHub - hubR * 0.4), const ui.Offset(x0, yTop));
          line(const ui.Offset(x0, yTop), ui.Offset(xLand - w * 0.25, yTop));
        case 'gap':
          // The L broken at its corner: it jumps, it never passes through.
          final g = w * 0.42;
          parts
            ..add(rect(x0 - w / 2, yTop + w / 2 + g, x0 + w / 2, yHub))
            ..add(rect(x0 - w / 2, yTop - w / 2, xLand, yTop + w / 2))
            ..add(rect(xLand - w * 0.5, yTop - w * 0.8, xLand, yTop + w * 0.8));
          line(ui.Offset(x0, yHub - hubR * 0.4), ui.Offset(x0, yTop + w));
          line(const ui.Offset(x0, yTop), ui.Offset(xLand - w * 0.25, yTop));
        default: // 'round': the first draft
          parts
            ..add(rect(x0 - w / 2, yTop - w / 2, x0 + w / 2, yHub))
            ..add(rect(x0 - w / 2, yTop - w / 2, xLand, yTop + w / 2))
            ..add(_disc(const ui.Offset(xLand, yTop), w * 0.8));
          line(const ui.Offset(x0, yHub), const ui.Offset(x0, yTop));
          line(const ui.Offset(x0, yTop), const ui.Offset(xLand, yTop));
      }
  }
  if (drawHub) parts.add(_disc(hub, hubR));
  return VGlyph(_union(parts), skel, hub, hubR, tips, w);
}

final Map<(int, bool, int, VStyle), VGlyph> _glyphCache = {};

VGlyph glyphFor(
  int kind,
  bool black,
  double px, [
  VStyle style = VStyle.house,
]) => _glyphCache.putIfAbsent((
  kind,
  black,
  px.round(),
  style,
), () => buildGlyph(kind, px: px, black: black, style: style));

/// Paints a glyph already transformed into its 100-unit box.
///
/// White: gouache body inside an ink contour, an ink point at the origin.
/// Black: solid ink with the movement vectors engraved through it in paper,
/// a paper point at the origin. Contour versus engraving: the two sides are
/// the same mark drawn inside-out.
void paintGlyph(
  ui.Canvas canvas,
  VGlyph g, {
  required bool black,
  required double px,
}) {
  final upp = 100 / px;
  final detail = px >= 40;
  final inline = px >= 46;
  if (black) {
    canvas.drawPath(
      g.body,
      ui.Paint()
        ..color = VPal.ink
        ..isAntiAlias = true,
    );
    // Same-colour stroke rounds the outer corners the way a pen does.
    canvas.drawPath(
      g.body,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 0.6 * upp)
        ..strokeJoin = ui.StrokeJoin.round
        ..color = VPal.ink,
    );
    if (inline) {
      canvas.save();
      canvas.clipPath(g.body);
      canvas.drawPath(
        g.skeleton,
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = math.max(1.15, 0.85 * upp)
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..color = VPal.paper.withValues(alpha: 0.92),
      );
      canvas.restore();
    }
    if (detail) {
      canvas.drawCircle(g.hub, g.w * 0.27, ui.Paint()..color = VPal.paper);
    }
  } else {
    canvas.drawPath(g.body, ui.Paint()..color = VPal.gouache);
    canvas.drawPath(
      g.body,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = math.max(3.0, 1.12 * upp)
        ..strokeJoin = ui.StrokeJoin.round
        ..color = VPal.ink,
    );
    if (detail) {
      canvas.drawCircle(g.hub, g.w * 0.25, ui.Paint()..color = VPal.ink);
    }
  }
}

/// Draws piece [kind] centred on [center], for a square of [sq] logical px.
void drawPiece(
  ui.Canvas canvas,
  int kind,
  bool black,
  ui.Offset center,
  double sq,
  double dpr, {
  double alpha = 1,
  VGlyph? glyph,
  VStyle style = VStyle.house,
}) {
  if (alpha <= 0.002) return;
  final px = sq * dpr;
  final g = glyph ?? glyphFor(kind, black, px, style);
  canvas.save();
  canvas.translate(center.dx - sq / 2, center.dy - sq / 2);
  canvas.scale(sq / 100);
  if (alpha < 1) {
    canvas.saveLayer(
      const ui.Rect.fromLTWH(-10, -10, 120, 120),
      ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, alpha),
    );
  }
  paintGlyph(canvas, g, black: black, px: px);
  if (alpha < 1) canvas.restore();
  canvas.restore();
}

// ------------------------------------------------------------------- noise

int _mix(int h) {
  h &= 0xFFFFFFFF;
  h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF;
  h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF;
  return h ^ (h >> 16);
}

double hash2(int x, int y, int seed) =>
    (_mix(x * 73856093 ^ y * 19349663 ^ seed * 83492791) & 0xFFFFFF) / 0xFFFFFF;

double _smooth(double t) => t * t * (3 - 2 * t);

/// Value noise in 0..1. With [period], tiles every [period] cells.
double vnoise(double x, double y, int seed, [int period = 0]) {
  final xi = x.floor();
  final yi = y.floor();
  final u = _smooth(x - xi);
  final v = _smooth(y - yi);
  int wx(int i) => period > 0 ? i % period : i;
  final a = hash2(wx(xi), wx(yi), seed);
  final b = hash2(wx(xi + 1), wx(yi), seed);
  final c = hash2(wx(xi), wx(yi + 1), seed);
  final d = hash2(wx(xi + 1), wx(yi + 1), seed);
  return (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v;
}

double smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Future<ui.Image> imageFromPixels(Uint8List rgba, int w, int h) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// A tileable alpha texture of paper tooth: where pencil catches. Pencil and
/// red-pencil strokes are drawn through it, so lines break up on the grain.
Future<ui.Image> bakeTooth({int size = 128}) {
  final px = Uint8List(size * size * 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final t =
          0.62 * vnoise(x / 1.7, y / 1.7, 11, (size / 1.7).round()) +
          0.38 * vnoise(x / 0.9, y / 0.9, 12, (size / 0.9).round());
      final a = 0.5 + 0.5 * smoothstep(0.22, 0.68, t);
      final i = (y * size + x) * 4;
      px[i] = 255;
      px[i + 1] = 255;
      px[i + 2] = 255;
      px[i + 3] = (a * 255).round();
    }
  }
  return imageFromPixels(px, size, size);
}

// --------------------------------------------------------------- the sheet

/// Bakes the drafting sheet: paper with tooth, dark squares rubbed in
/// graphite with a hand-laid stroke direction, crisp edges as if masked with
/// drafting tape. In the package this is one fragment shader baked once per
/// size into the shared surface texture, like the existing themes.
///
/// [dark] takes (column from left, row from top).
Future<ui.Image> bakeSheet({
  required double width,
  required double height,
  required double dpr,
  required ui.Rect board,
  int cols = 8,
  int rows = 8,
  required bool Function(int col, int row) dark,
  double cornerRadius = 0,
  int seed = 7,
}) {
  final w = (width * dpr).round();
  final h = (height * dpr).round();
  final out = Uint8List(w * h * 4);
  final sqW = board.width / cols;
  final sqH = board.height / rows;
  // Small boards get a quieter grain: at 15 px squares strokes are noise.
  final scale = (sqW / 56).clamp(0.35, 1.0);
  const paper = VPal.paper;
  const gr = VPal.graphite;
  final pr = paper.r * 255, pg = paper.g * 255, pb = paper.b * 255;
  final gR = gr.r * 255, gG = gr.g * 255, gB = gr.b * 255;

  // Per-square hand: density and stroke angle wander a little.
  final density = List.generate(cols * rows, (i) {
    return 0.80 + 0.07 * (hash2(i, 3, seed) - 0.5) * 2;
  });
  final angle = List.generate(cols * rows, (i) {
    final deg = 61 + 5 * (hash2(i, 9, seed) - 0.5) * 2;
    return deg * math.pi / 180;
  });

  for (var y = 0; y < h; y++) {
    final ly = (y + 0.5) / dpr;
    final y0 = y / dpr, y1 = (y + 1) / dpr;
    for (var x = 0; x < w; x++) {
      final lx = (x + 0.5) / dpr;
      final x0 = x / dpr, x1 = (x + 1) / dpr;

      // Paper: fine tooth and a slow mottle.
      final tooth =
          0.6 * vnoise(lx / 0.85, ly / 0.85, seed + 1) +
          0.4 * vnoise(lx / 0.45, ly / 0.45, seed + 2);
      final mottle = vnoise(lx / 64, ly / 64, seed + 3);
      final pk = 1 + (tooth - 0.5) * 0.035 * scale + (mottle - 0.5) * 0.022;
      var r = pr * pk, g = pg * pk, b = pb * pk;

      // Graphite coverage of this pixel (box-filtered at square edges).
      var cover = 0.0;
      var sqIndex = -1;
      if (x1 > board.left &&
          x0 < board.right &&
          y1 > board.top &&
          y0 < board.bottom) {
        final c0 = ((x0 - board.left) / sqW).floor();
        final c1 = ((x1 - 1e-9 - board.left) / sqW).floor();
        final r0 = ((y0 - board.top) / sqH).floor();
        final r1 = ((y1 - 1e-9 - board.top) / sqH).floor();
        final area = (x1 - x0) * (y1 - y0);
        for (var cc = c0; cc <= c1; cc++) {
          if (cc < 0 || cc >= cols) continue;
          final ox =
              math.min(x1, board.left + (cc + 1) * sqW) -
              math.max(x0, board.left + cc * sqW);
          for (var rr = r0; rr <= r1; rr++) {
            if (rr < 0 || rr >= rows) continue;
            if (!dark(cc, rr)) continue;
            final oy =
                math.min(y1, board.top + (rr + 1) * sqH) -
                math.max(y0, board.top + rr * sqH);
            if (ox > 0 && oy > 0) {
              cover += ox * oy / area;
              sqIndex = rr * cols + cc;
            }
          }
        }
      }
      if (cover > 0) {
        final th = angle[sqIndex];
        final ux = math.cos(th), uy = -math.sin(th);
        final along = lx * ux + ly * uy;
        final across = -lx * uy + ly * ux;
        // Strokes: streaks long along the stroke, tight across it.
        final streak = vnoise(across / 0.75, along / 11, seed + 4);
        final streak2 = vnoise(across / 2.2, along / 30, seed + 5);
        final pressure = vnoise(across / 9, along / 50, seed + 6);
        var dep =
            density[sqIndex] *
            (1 -
                scale *
                    (0.22 * (1 - streak) +
                        0.12 * (1 - streak2) +
                        0.08 * (1 - pressure)));
        // Graphite rides the tooth's peaks; valleys stay paper.
        dep *= 1 - scale * 0.30 * (1 - smoothstep(0.25, 0.7, tooth));
        dep = dep.clamp(0.0, 1.0) * 0.62;
        final k = dep * cover;
        r = r + (gR - r) * k;
        g = g + (gG - g) * k;
        b = b + (gB - b) * k;
      }

      var a = 1.0;
      if (cornerRadius > 0) {
        // Rounded sheet corners, anti-aliased.
        final cx = (x + 0.5), cy = (y + 0.5);
        final rad = cornerRadius * dpr;
        final qx = (cx - w / 2).abs() - (w / 2 - rad);
        final qy = (cy - h / 2).abs() - (h / 2 - rad);
        final outside =
            math.sqrt(
              math.pow(math.max(qx, 0), 2) + math.pow(math.max(qy, 0), 2),
            ) +
            math.min(math.max(qx, qy), 0) -
            rad;
        a = (0.5 - outside).clamp(0.0, 1.0);
      }
      final i = (y * w + x) * 4;
      out[i] = r.round().clamp(0, 255);
      out[i + 1] = g.round().clamp(0, 255);
      out[i + 2] = b.round().clamp(0, 255);
      out[i + 3] = (a * 255).round();
    }
  }
  return imageFromPixels(out, w, h);
}

// ---------------------------------------------------------------- lettering

/// Single-stroke technical lettering (the drafting-template kind) for the
/// sheet's coordinates. Glyph box: x 0..5.8, ascender y 0, x-height y 3,
/// baseline y 10.
ui.Path letterPath(String ch) {
  final p = ui.Path();
  void line(List<double> xy) {
    p.moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
  }

  void arc(ui.Rect r, double startDeg, double sweepDeg) =>
      p.addArc(r, startDeg * math.pi / 180, sweepDeg * math.pi / 180);

  const bowl = ui.Rect.fromLTRB(0, 3, 5.6, 10);
  switch (ch) {
    case 'a':
      p.addOval(bowl);
      line([5.6, 3, 5.6, 10]);
    case 'b':
      line([0, 0, 0, 10]);
      p.addOval(bowl);
    case 'c':
      arc(bowl, -48, -264);
    case 'd':
      line([5.6, 0, 5.6, 10]);
      p.addOval(bowl);
    case 'e':
      line([0.1, 6.5, 5.6, 6.5]);
      arc(bowl, 0, -312);
    case 'f':
      line([2, 10, 2, 2.4]);
      arc(const ui.Rect.fromLTRB(2, 0.2, 6.2, 4.6), 180, 125);
      line([0, 4.2, 4.6, 4.2]);
    case 'g':
      p.addOval(bowl);
      line([5.6, 3, 5.6, 11.2]);
      arc(const ui.Rect.fromLTRB(0.2, 8.6, 5.6, 13.6), 0, 150);
    case 'h':
      line([0, 0, 0, 10]);
      arc(const ui.Rect.fromLTRB(0, 3, 5.6, 8.6), 180, 180);
      line([5.6, 5.8, 5.6, 10]);
    case '1':
      line([0.9, 2.0, 3.3, 0, 3.3, 10]);
    case '2':
      arc(const ui.Rect.fromLTRB(0, 0, 5.6, 5.6), 200, 190);
      line([5.22, 4.2, 0, 10, 5.8, 10]);
    case '3':
      arc(const ui.Rect.fromLTRB(0.3, 0, 5.3, 5.0), 205, 245);
      arc(const ui.Rect.fromLTRB(0.1, 4.8, 5.5, 10), 270, 245);
    case '4':
      line([4.3, 10, 4.3, 0, 0, 7, 5.8, 7]);
    case '5':
      line([5.4, 0, 1.0, 0, 0.6, 4.6]);
      arc(const ui.Rect.fromLTRB(-0.2, 3.8, 6.0, 10), 222, 266);
    case '6':
      p.addOval(const ui.Rect.fromLTRB(0, 4.2, 5.8, 10));
      p
        ..moveTo(5.0, 0.4)
        ..quadraticBezierTo(0.2, 0.8, 0, 7.1);
    case '7':
      line([0, 0, 5.8, 0, 1.9, 10]);
    case '8':
      p.addOval(const ui.Rect.fromLTRB(0.4, 0, 5.4, 4.9));
      p.addOval(const ui.Rect.fromLTRB(0, 4.9, 5.8, 10));
  }
  return p;
}

void drawLetter(
  ui.Canvas canvas,
  String ch,
  ui.Offset center, {
  double size = 7,
  ui.Color color = VPal.lettering,
  double stroke = 0.85,
}) {
  final s = size / 10;
  canvas.save();
  canvas.translate(center.dx - 2.9 * s, center.dy - 6.5 * s);
  canvas.scale(s);
  canvas.drawPath(
    letterPath(ch),
    ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = stroke / s
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..color = color,
  );
  canvas.restore();
}

// ------------------------------------------------------------ pencil marks

ui.Paint pencilPaint(
  ui.Color color,
  double width, {
  ui.Image? tooth,
  double dpr = 2,
  bool fill = false,
}) {
  final p =
      ui.Paint()
        ..style = fill ? ui.PaintingStyle.fill : ui.PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round
        ..isAntiAlias = true;
  if (tooth != null) {
    p
      ..shader = ui.ImageShader(
        tooth,
        ui.TileMode.repeated,
        ui.TileMode.repeated,
        Float64List.fromList([
          1 / dpr, 0, 0, 0, //
          0, 1 / dpr, 0, 0,
          0, 0, 1, 0,
          0, 0, 0, 1,
        ]),
      )
      ..colorFilter = ui.ColorFilter.mode(color, ui.BlendMode.srcIn);
  } else {
    p.color = color;
  }
  return p;
}

/// The part of [path] between [from] and [to] (absolute lengths).
ui.Path subPath(ui.Path path, double from, double to) {
  final out = ui.Path();
  var offset = 0.0;
  for (final m in path.computeMetrics()) {
    final a = (from - offset).clamp(0.0, m.length);
    final b = (to - offset).clamp(0.0, m.length);
    if (b > a) out.addPath(m.extractPath(a, b), ui.Offset.zero);
    offset += m.length;
  }
  return out;
}

double pathLength(ui.Path p) =>
    p.computeMetrics().fold(0.0, (s, m) => s + m.length);

ui.Offset? pointAt(ui.Path p, double d) {
  var offset = 0.0;
  for (final m in p.computeMetrics()) {
    if (d <= offset + m.length) {
      return m.getTangentForOffset((d - offset).clamp(0.0, m.length))?.position;
    }
    offset += m.length;
  }
  return null;
}

/// A pressure stroke from [a] to [b]: swells in from nothing and lifts off,
/// the way a hand pulls a red pencil through a mark. Filled outline.
ui.Path pressureStroke(ui.Offset a, ui.Offset b, double width) {
  final d = b - a;
  final u = d / d.distance;
  final n = ui.Offset(-u.dy, u.dx);
  const steps = 24;
  final left = <ui.Offset>[];
  final right = <ui.Offset>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final swell = smoothstep(0.0, 0.22, t) * (1 - smoothstep(0.7, 1.0, t));
    final hw = width / 2 * (0.18 + 0.82 * swell);
    final p = a + d * t;
    left.add(p + n * hw);
    right.add(p - n * hw);
  }
  return _poly([...left, ...right.reversed]);
}

/// A revision cloud: the drafting mark for "changed here", scalloped around
/// [c]. Clockwise from the top.
ui.Path revisionCloud(ui.Offset c, double r, {int lobes = 11}) {
  final p = ui.Path();
  ui.Offset at(int i) {
    final a = -math.pi / 2 + i * 2 * math.pi / lobes;
    return c + ui.Offset(math.cos(a), math.sin(a)) * r;
  }

  final start = at(0);
  p.moveTo(start.dx, start.dy);
  for (var i = 1; i <= lobes; i++) {
    final q = at(i);
    final chord = (q - at(i - 1)).distance;
    p.arcToPoint(q, radius: ui.Radius.circular(chord * 0.6));
  }
  return p;
}

double easeInOut(double t) =>
    t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;

double easeOut(double t) => 1 - math.pow(1 - t, 3).toDouble();

/// Progress of [t] through the window [a, b], clamped to 0..1.
double seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
