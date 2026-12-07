// Cloisonne: vitreous enamel fired into cells walled by thin brass wire.
//
// A piece is made the way the workshops make a vessel. A body is raised and
// turned in metal; flat brass wire (the cloisons) is bent and set on edge to
// wall off cells; powdered glass is packed into each cell and fired, then
// ground flush and polished. The foot ring and the finials are left as bare
// gilt metal. So every piece here is a turned brass vessel: a gilt foot, an
// enamelled body, and wires that wrap round the form. Bands sag a little,
// because the piece is round and seen from just above. The lotus petals round
// the foot crowd together as they turn away, and the rook's stones are the
// cells themselves.
//
// An enameller has no gradients, only colours. Where the form turns from the
// upper-left light the maker walls off a second cell and packs it with a
// deeper glass, and that is how these pieces are modelled. Only the bare
// metal, which is polished, shows a gradient. The glass is polished, so each
// piece carries one crisp sheen, a thin crescent inside a single cell. It is
// fired, so at large sizes it shows the odd faint pinhole.
//
// Every piece lives in a 100 x 100 box, base near y = 89, light from the
// upper left. Squares under 36 pixels get their own bolder drawings, cut to
// read at 20.
// The board is enamel panels in two tones, each square its own cell, walled by
// a polished brass grid that stands a hair proud of the glass.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

/// Brass-walled enamel pieces, small and precious like pins: carried on a
/// curve in the fingers, set down dead, a taken piece pulled off the board,
/// and a promoted pawn turned over to show its new face.
final TesseraPieceSet cloisonnePieces = TesseraPieceSet.custom(
  id: 'cloisonne',
  painter: paintCloisonnePiece,
  motion: const TesseraMotion(
    // A jewel is carried in the fingers, on a shallow curve, banking a
    // little as it goes.
    flight: TesseraFlight.sweep,
    // Fired glass on metal has no give: no squash, no rebound.
    landing: TesseraLanding.click,
    // A taken pin is pulled off the board, up toward the hand.
    capture: TesseraCapture.pluck,
    // A pin is turned over in the hand: the new piece is on its back.
    promotion: TesseraPromotion.flip,
    // Small and precious: handled briskly, never hurried.
    tempo: 0.95,
  ),
  sounds: const TesseraSoundSet.builtIn('cloisonne'),
);

/// Celadon and deep teal enamel squares walled by a polished brass grid.
const TesseraBoardTheme cloisonneBoard = TesseraBoardTheme(
  id: 'cloisonne',
  light: _Board.celadon,
  dark: _Board.teal,
  paintSurface: paintCloisonneSurface,
  // The last move is refired in turquoise, the oldest cloisonne ground. It
  // is a neighbour of both enamels, so it mixes clean into each: celadon
  // turns a clear turquoise at its own value, teal lifts to a bright
  // turquoise that stays well below celadon. A warm foil would land on olive
  // over teal, and a pale wash is lost on celadon. The selected cell is a
  // paler, greyer batch of the glass.
  lastMove: Color(0x7060E8E0),
  selected: Color(0x8CDDF4EA),
  destination: Color(0x8C0B1A19),
  premove: Color(0x5C0B1A19),
  // Laid at 62% over the glass, this lands as a coral cell on celadon and a
  // brick-red cell on teal.
  check: Color(0xFFEE4F35),
  veil: Color(0x4D0B1A19),
  // Enamels from the same workshop, each clear of both squares: coral, lapis,
  // ivory, and a deep gilt darker than the grid's wire so an arrow never
  // reads as part of the metalwork.
  arrows: [
    Color(0xD9BE5A44),
    Color(0xD94C6CA8),
    Color(0xD9EDE6D6),
    Color(0xD99A7434),
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Brass {
  /// Polished but tonal: a warm mid gold, never yellow.
  static const base = Color(0xFFA3864F);
  static const lit = Color(0xFFCDB37C);

  /// The specular line along a wire's lit face.
  static const shine = Color(0xFFDCC490);

  /// A board wire's face toward the light, under its specular line.
  static const face = Color(0xFFB59A62);

  /// The specular line itself. A one-pixel line loses a little to
  /// antialiasing, so it is struck a step brighter than [shine] to land on it.
  static const specular = Color(0xFFE6D29E);
  static const shade = Color(0xFF5E4729);

  /// Where glass meets metal: the thin dark line of the meniscus.
  static const seam = Color(0xFF33281A);

  /// A black piece's rim at feed sizes: a low, dark bronze, so the jet keeps
  /// the piece.
  static const bronze = Color(0xFF6E5532);
}

/// The enamels of one side.
final class _Enamels {
  const _Enamels({
    required this.lit,
    required this.mid,
    required this.shade,
    required this.deep,
    required this.accent,
    required this.accentShade,
    required this.gloss,
    required this.pit,
    required this.small,
    required this.smallShade,
  });

  final Color lit;
  final Color mid;
  final Color shade;
  final Color deep;
  final Color accent;
  final Color accentShade;

  /// The one crisp highlight on the glass.
  final Color gloss;

  /// A fired pinhole.
  final Color pit;

  /// Feed sizes: the body and its turned side, pushed apart in value.
  final Color small;
  final Color smallShade;
}

const _white = _Enamels(
  lit: Color(0xFFF1EBDD), // ivory
  mid: Color(0xFFE3D9C5),
  shade: Color(0xFFD3C8B1), // bone
  deep: Color(0xFFC2B497),
  accent: Color(0xFFB25640), // cinnabar
  // The deeper cell of the same glass: redder and richer rather than just
  // darker, since a dark orange reads as rust.
  accentShade: Color(0xFF9A3E2E),
  gloss: Color(0xB3FFFFFF),
  pit: Color(0x2E4A3D2E),
  small: Color(0xFFF4EFE4),
  smallShade: Color(0xFFDBD1BD),
);

const _black = _Enamels(
  lit: Color(0xFF2C2D31), // jet
  mid: Color(0xFF222327),
  shade: Color(0xFF151618),
  deep: Color(0xFF0E0F10),
  accent: Color(0xFF6B2823), // oxblood
  accentShade: Color(0xFF4F1D19),
  gloss: Color(0x8CF2EDE4),
  pit: Color(0x4DD6CEC2),
  small: Color(0xFF1E1F22),
  smallShade: Color(0xFF131416),
);

/// The shadow a piece casts on the board: a teal-black, tinted to the board
/// so it sits on either enamel.
const _castShadow = Color(0x5E0A1716);

abstract final class _Board {
  static const celadon = Color(0xFFA6B9A3);
  static const teal = Color(0xFF2C5450);

  /// Neighbouring batches of the same enamel, for cell-to-cell drift.
  static const celadonWarm = Color(0xFFAEB99B);
  static const celadonCool = Color(0xFF9DB7A6);
  static const tealWarm = Color(0xFF34564A);
  static const tealCool = Color(0xFF285257);
}

// ---------------------------------------------------------------- geometry

const double _quarter = math.pi / 2;

/// Where a turned form turns from the light: the longitude of the wire that
/// walls off its shaded side (0 faces the viewer, a quarter turn is the right
/// edge). At 25 degrees the shaded cell is about 30% of the width.
const double _turn = 25 * math.pi / 180;

/// How far a ring of radius r sags: the piece is seen from a little above.
const double _tilt = 0.13;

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

Path _poly(List<Offset> pts) {
  final p = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final q in pts.skip(1)) {
    p.lineTo(q.dx, q.dy);
  }
  return p..close();
}

/// A crisp specular crescent: the sliver of an ellipse (centre [cx], [cy],
/// radii [rx], [ry], turned [deg] degrees) left bare when a larger disc is
/// slid over it from the side away from the light. [at] is where the sliver
/// is thickest, in degrees round the ellipse before it is turned (225 is the
/// upper left), [half] how far it runs each side of that, and [width] its
/// thickness there as a fraction of the radius. Its ends taper to points.
Path _crescent(
  double cx,
  double cy,
  double rx,
  double ry,
  double deg, {
  double at = 225,
  double half = 50,
  double width = 0.22,
}) {
  // A unit disc less a disc of radius b centred s away, opposite [at]. Its
  // rims cross [half] degrees either side of [at]; solve for s so the sliver
  // is [width] thick in the middle.
  final cosHalf = math.cos(half * math.pi / 180);
  double b(double s) => math.sqrt(1 + s * s + 2 * s * cosHalf);
  var lo = 0.0;
  var hi = 60.0;
  for (var i = 0; i < 40; i++) {
    final s = (lo + hi) / 2;
    if (1 + s - b(s) < width) {
      lo = s;
    } else {
      hi = s;
    }
  }
  final s = (lo + hi) / 2;
  final a = at * math.pi / 180;
  final sliver = _minus(
    _circle(0, 0, 1),
    _circle(-s * math.cos(a), -s * math.sin(a), b(s)),
  );
  final t = deg * math.pi / 180;
  final cos = math.cos(t);
  final sin = math.sin(t);
  return sliver.transform(
    Float64List.fromList([
      rx * cos, rx * sin, 0, 0, //
      -ry * sin, ry * cos, 0, 0,
      0, 0, 1, 0,
      cx, cy, 0, 1,
    ]),
  );
}

Offset _catmull(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  return (p1 * 2 +
          (p2 - p0) * t +
          (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
          (p1 * 3 - p0 - p2 * 3 + p3) * t3) *
      0.5;
}

/// A smooth curve through [pts] (Catmull-Rom). Points in [sharp] are corners.
Path _spline(
  List<Offset> pts, {
  bool closed = true,
  Set<int> sharp = const {},
}) {
  final n = pts.length;
  Offset at(int i) => closed ? pts[(i + n) % n] : pts[i.clamp(0, n - 1)];
  final p = Path()..moveTo(pts[0].dx, pts[0].dy);
  final segments = closed ? n : n - 1;
  for (var i = 0; i < segments; i++) {
    final p0 = at(i - 1);
    final p1 = at(i);
    final p2 = at(i + 1);
    final p3 = at(i + 2);
    final c1 = sharp.contains(i % n) ? p1 : p1 + (p2 - p0) / 6;
    final c2 = sharp.contains((i + 1) % n) ? p2 : p2 - (p3 - p1) / 6;
    p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  if (closed) p.close();
  return p;
}

/// A straight strip from [a] to [b], rounded at [b].
Path _strip(Offset a, Offset b, double width) {
  final d = (b - a) / (b - a).distance;
  final n = Offset(-d.dy, d.dx) * (width / 2);
  return _union([
    _poly([a + n, b + n, b - n, a - n]),
    _circle(b.dx, b.dy, width / 2),
  ]);
}

/// A turned part: half-widths along its height, top to bottom, spun about a
/// vertical axis and seen from a little above. Rings on it sag; the far side
/// of its top shows as an arc above the profile, the near side of its foot as
/// an arc below.
final class _Lathe {
  _Lathe(List<(double, double)> knots, {this.cx = 50, this.flatTop = false}) {
    final k = [for (final (y, r) in knots) Offset(r, y)];
    final n = k.length;
    Offset at(int i) => k[i.clamp(0, n - 1)];
    _pts.add(k.first);
    for (var i = 0; i < n - 1; i++) {
      for (var s = 1; s <= 6; s++) {
        _pts.add(_catmull(at(i - 1), at(i), at(i + 1), at(i + 2), s / 6));
      }
    }
  }

  final double cx;

  /// A top cut straight across (the rook's wall, under its battlements).
  final bool flatTop;

  /// Dense (radius, height) samples, height increasing.
  final List<Offset> _pts = [];

  double get top => _pts.first.dy;
  double get bottom => _pts.last.dy;

  double radiusAt(double y) {
    if (y <= _pts.first.dy) return _pts.first.dx;
    for (var i = 1; i < _pts.length; i++) {
      final b = _pts[i];
      if (y <= b.dy) {
        final a = _pts[i - 1];
        final t = b.dy == a.dy ? 1.0 : (y - a.dy) / (b.dy - a.dy);
        return a.dx + (b.dx - a.dx) * t;
      }
    }
    return _pts.last.dx;
  }

  /// A point on the surface: [theta] round from the viewer, at height [y].
  Offset at(double theta, double y, {bool flat = false}) {
    final th = theta.clamp(-_quarter, _quarter);
    final r = radiusAt(y);
    return Offset(
      cx + r * math.sin(th),
      flat ? y : y + _tilt * r * math.cos(th),
    );
  }

  Path outline() {
    final p = Path();
    final rt = _pts.first.dx;
    final yt = _pts.first.dy;
    p.moveTo(cx - rt, yt);
    if (!flatTop && rt > 0.01) {
      for (var i = 1; i <= 16; i++) {
        final th = -_quarter + math.pi * i / 16;
        p.lineTo(cx + rt * math.sin(th), yt - _tilt * rt * math.cos(th));
      }
    } else {
      p.lineTo(cx + rt, yt);
    }
    for (final q in _pts.skip(1)) {
      p.lineTo(cx + q.dx, q.dy);
    }
    final rb = _pts.last.dx;
    final yb = _pts.last.dy;
    for (var i = 1; i <= 16; i++) {
      final th = _quarter - math.pi * i / 16;
      p.lineTo(cx + rb * math.sin(th), yb + _tilt * rb * math.cos(th));
    }
    for (final q in _pts.reversed.skip(1)) {
      p.lineTo(cx - q.dx, q.dy);
    }
    return p..close();
  }

  /// The face on top, seen as a flat ellipse.
  Path topFace() =>
      Path()..addOval(
        Rect.fromCenter(
          center: Offset(cx, top),
          width: 2 * _pts.first.dx,
          height: 2 * _tilt * _pts.first.dx,
        ),
      );

  /// The visible side between heights [y0] and [y1], from longitude [th0]
  /// to [th1].
  Path zone(
    double y0,
    double y1,
    double th0,
    double th1, {
    bool flatTop = false,
  }) {
    final pts = <Offset>[];
    const steps = 10;
    for (var i = 0; i <= steps; i++) {
      pts.add(at(th0 + (th1 - th0) * i / steps, y0, flat: flatTop));
    }
    for (var i = 1; i < steps; i++) {
      pts.add(at(th1, y0 + (y1 - y0) * i / steps));
    }
    for (var i = steps; i >= 0; i--) {
      pts.add(at(th0 + (th1 - th0) * i / steps, y1));
    }
    for (var i = steps - 1; i > 0; i--) {
      pts.add(at(th0, y0 + (y1 - y0) * i / steps));
    }
    return _poly(pts);
  }

  /// A lotus petal standing on the ring at [yb], centred on longitude [thc],
  /// [half] wide each side, [h] tall: round shoulders, a pointed tip.
  Path petal(double thc, double half, double yb, double h) {
    final pts = <Offset>[];
    const n = 10;
    double w(double s) => math.pow(math.cos(s * _quarter), 0.42).toDouble();
    for (var i = 0; i <= n; i++) {
      final s = i / n;
      pts.add(at(thc - half * w(s), yb - h * s));
    }
    for (var i = n - 1; i >= 0; i--) {
      final s = i / n;
      pts.add(at(thc + half * w(s), yb - h * s));
    }
    for (var i = 1; i < 8; i++) {
      pts.add(at(thc + half - 2 * half * i / 8, yb));
    }
    return _poly(pts);
  }
}

// ---------------------------------------------------------------- models

enum _Role {
  lit,
  mid,
  shade,
  deep,
  accent,
  accentShade,

  /// Bare gilt metal: the foot ring's side, and its top face.
  metal,
  metalTop,

  /// A gilt bead: a finial, a crown point's ball, the knight's eye.
  bead,
}

bool _isMetal(_Role r) =>
    r == _Role.metal || r == _Role.metalTop || r == _Role.bead;

/// One enamel cell, or a piece of bare metal. Detail tiers: 1 from 36 px,
/// 2 from 56 px, 3 from 100 px.
final class _Cell {
  const _Cell(this.path, this.role, this.from, this.to, this.wired, this.group);
  final Path path;
  final _Role role;
  final int from;
  final int to;

  /// The tier from which this cell's own wall is drawn. Below it the cell is
  /// colour only, so a narrow cell never doubles the rim.
  final int wired;

  /// Cells of one group tile the surface without overlapping.
  final int? group;
}

final class _Wire {
  const _Wire(this.path, this.from);
  final Path path;
  final int from;
}

/// What one tier paints: cells clipped to what stays visible, the wires, and
/// the one cell the highlight lies in.
final class _Tier {
  _Tier(this.fills, this.wires, this.glossCell);
  final List<(Path, _Role, Rect)> fills;
  final Path wires;
  final Path? glossCell;
}

final class _Builder {
  final List<Path> parts = [];
  final List<_Cell> cells = [];
  final List<_Wire> wires = [];

  void cell(
    Path p,
    _Role role, {
    int from = 1,
    int to = 3,
    int wired = 1,
    int? group,
  }) => cells.add(_Cell(p, role, from, to, wired, group));

  void wire(Path p, {int from = 2}) => wires.add(_Wire(p, from));

  /// A turned part: its silhouette, its top face if it shows, its side, and
  /// the deeper cell where the side turns from the light.
  void lathe(
    _Lathe l, {
    _Role side = _Role.lit,
    _Role? shade = _Role.shade,
    _Role? top,
    int to = 3,
    int shadeWired = 2,
  }) {
    parts.add(l.outline());
    if (top != null) cell(l.topFace(), top, to: to);
    cell(
      l.zone(l.top, l.bottom, -_quarter, _quarter, flatTop: l.flatTop),
      side,
      to: to,
    );
    if (shade != null) {
      cell(
        l.zone(l.top, l.bottom, _turn, _quarter, flatTop: l.flatTop),
        shade,
        to: to,
        wired: shadeWired,
      );
    }
  }

  /// The gilt foot ring every piece stands on.
  void foot(double r, {double cx = 50}) => lathe(
    _Lathe([
      (82.4, r),
      (83.1, r + 0.9),
      (85.4, r + 1.4),
      (86.3, r + 1.1),
    ], cx: cx),
    side: _Role.metal,
    shade: null,
    top: _Role.metalTop,
  );

  /// A band of lotus petals rising from the ring at [yb]: the classic
  /// cloisonne foot. Petals crowd together as the form turns away, and the
  /// ones past the turn are packed with the deeper glass.
  void lotus(_Lathe l, double yb, double h, {int count = 5}) {
    final half = math.pi / count / 2;
    for (var k = 0; k < count; k++) {
      final thc = -_quarter + half + k * 2 * half;
      cell(
        l.petal(thc, half * 0.9, yb, h),
        thc > _turn ? _Role.deep : _Role.mid,
        from: 3,
        group: 1,
      );
    }
  }

  /// A sphere: lit, with a crescent of deeper glass on its turned side.
  void sphere(double cx, double cy, double r, {_Role? role}) {
    final ball = _circle(cx, cy, r);
    parts.add(ball);
    if (role != null) {
      cell(ball, role);
      return;
    }
    cell(ball, _Role.lit);
    final s = math.sin(_turn);
    final crescent = Path()..moveTo(cx, cy - r);
    for (var i = 1; i <= 16; i++) {
      final phi = _quarter - math.pi * i / 16;
      crescent.lineTo(cx + r * s * math.cos(phi), cy - r * math.sin(phi));
    }
    crescent
      ..lineTo(cx + r + 2, cy + r)
      ..lineTo(cx + r + 2, cy - r)
      ..close();
    cell(
      Path.combine(PathOperation.intersect, crescent, ball),
      _Role.shade,
      wired: 2,
    );
  }

  /// [gloss] is the highlight, and [glossIn] a point inside the cell it
  /// lies on: it is cut to that cell, so it never crosses a wire.
  _Model build({
    required Path gloss,
    required Offset glossIn,
    required int seed,
  }) => _Model(
    _union(parts),
    List.of(cells),
    List.of(wires),
    gloss,
    glossIn,
    seed,
  );
}

/// One piece: its brass-rimmed silhouette, the cells inside it and the wires
/// that wall them, at every tier of detail.
final class _Model {
  _Model(this.body, this.cells, this.form, this.gloss, this.glossIn, int seed) {
    final b = body.getBounds();
    final rng = math.Random(seed);
    var guard = 0;
    while (pits.length < 2 && guard++ < 400) {
      final p = Offset(
        b.left + 7 + rng.nextDouble() * (b.width - 14),
        b.top + 7 + rng.nextDouble() * (b.height - 14),
      );
      if (p.dy < 80 && body.contains(p)) pits.add(p);
    }
  }

  /// The silhouette, brass rim included.
  final Path body;
  final List<_Cell> cells;
  final List<_Wire> form;

  /// The single crisp highlight on the glass, and a point in its cell.
  final Path gloss;
  final Offset glossIn;

  /// Where the firing left pinholes.
  final List<Offset> pits = [];

  final Map<int, _Tier> _tiers = {};

  _Tier tier(int t) => _tiers.putIfAbsent(t, () {
    final active = [
      for (final c in cells)
        if (c.from <= t && t <= c.to) c,
    ];
    final bounds = [for (final c in active) c.path.getBounds()];
    final fills = <(Path, _Role, Rect)>[];
    final wires = Path();
    Path? glossCell;
    // A later cell is packed over an earlier one, so each cell keeps only
    // what nothing later covers; its outline is then exactly its wall. The
    // painter clips to the body, so nothing needs cutting to the silhouette.
    for (var i = 0; i < active.length; i++) {
      final c = active[i];
      var p = c.path;
      for (var j = i + 1; j < active.length; j++) {
        final o = active[j];
        if (c.group != null && c.group == o.group) continue;
        if (!bounds[i].overlaps(bounds[j])) continue;
        p = _minus(p, o.path);
      }
      fills.add((p, c.role, bounds[i]));
      if (t >= c.wired) wires.addPath(p, Offset.zero);
      if (!_isMetal(c.role) && p.contains(glossIn)) glossCell = p;
    }
    for (final w in form) {
      if (w.from <= t) wires.addPath(w.path, Offset.zero);
    }
    return _Tier(fills, wires, glossCell);
  });

  /// Everything outside the body moved by [d]. Painted inside the body's
  /// clip it is the strip of rim on the far side of [d]: no path operation.
  Path outside(Offset d) =>
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(const Rect.fromLTWH(-10, -10, 120, 120))
        ..addPath(body, d);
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

_Model _pawn() {
  final b = _Builder()..foot(18.4);
  final body = _Lathe([
    (53.6, 7.4),
    (58, 8.0),
    (63.5, 9.8),
    (69, 12.3),
    (75, 15.0),
    (79.6, 16.6),
    (82.6, 17.2),
  ]);
  b
    ..lathe(body)
    ..lotus(body, 82.6, 9.5)
    // The collar: one full band of the accent glass, its top face showing.
    ..lathe(
      _Lathe([(46.4, 11.2), (47.2, 12.3), (53.4, 12.5), (54.4, 11.4)]),
      side: _Role.accent,
      shade: _Role.accentShade,
      top: _Role.accent,
    )
    ..sphere(50, 33.8, 12.6);
  // The sheen rides the head's upper-left rim.
  return b.build(
    gloss: _crescent(50, 33.8, 9.8, 9.8, 0, half: 50, width: 0.25),
    glossIn: const Offset(46, 30),
    seed: 1,
  );
}

_Model _knight() {
  const outline = [
    Offset(29.5, 82.8), // 0 base, chest side
    Offset(30.5, 74),
    Offset(33.5, 66.5),
    Offset(37.5, 60.5), // 3 throat
    Offset(34.5, 56.4),
    Offset(28.5, 55.6),
    Offset(22.5, 56.8), // 6 chin
    Offset(17, 56.2),
    Offset(13, 53),
    Offset(12.2, 48), // 9 nose
    Offset(14.5, 42.5),
    Offset(20.5, 35),
    Offset(28, 26.5),
    Offset(35.2, 19.8),
    Offset(40.8, 7.0), // 14 front ear
    Offset(45.0, 15.4), // 15 between the ears
    Offset(49.0, 10.4), // 16 back ear
    Offset(52.4, 17.4),
    Offset(59.5, 22),
    Offset(67, 31),
    Offset(72, 43),
    Offset(74.5, 57),
    Offset(74.5, 70),
    Offset(73, 82.8), // 23 base, back side
  ];
  final b = _Builder()..foot(21.0, cx: 51.2);
  final horse = _spline(outline, sharp: {0, 3, 14, 15, 16, 23});
  b.parts.add(horse);
  b
    ..cell(horse, _Role.lit)
    // The muzzle: its own plane, facing forward.
    ..cell(
      _spline(const [
          Offset(26.6, 31.0),
          Offset(23.4, 38.4),
          Offset(22.6, 46.4),
          Offset(24.2, 53.0),
          Offset(26.4, 57.4),
        ], closed: false)
        ..lineTo(4, 60)
        ..lineTo(4, 28)
        ..close(),
      _Role.mid,
      wired: 2,
    )
    // The round of the jaw: a plate of its own, sprung from the throat.
    ..cell(
      _spline(
        const [
          Offset(37.5, 60.5),
          Offset(42.6, 55.2),
          Offset(43.6, 48.6),
          Offset(40.4, 43.8),
          Offset(35.4, 43.6),
          Offset(32.2, 48.0),
          Offset(32.8, 54.0),
          Offset(35.0, 58.2),
        ],
        sharp: {0},
      ),
      _Role.mid,
      from: 2,
    )
    // The neck behind the cheek, and the back ear, turn from the light.
    ..cell(
      _spline(const [
          Offset(50, 14.5),
          Offset(49.5, 26),
          Offset(49.4, 38),
          Offset(48.2, 50),
          Offset(46.6, 60),
          Offset(46.8, 72),
          Offset(48.6, 84),
        ], closed: false)
        ..lineTo(95, 84)
        ..lineTo(95, 6)
        ..lineTo(50, 6)
        ..close(),
      _Role.shade,
      wired: 2,
    );

  // The mane. At middle sizes, one strip of the accent glass down the crest.
  b.cell(
    _spline(const [
        Offset(51.5, 19),
        Offset(56.5, 26),
        Offset(62, 35),
        Offset(65.6, 46.5),
        Offset(67.6, 58.5),
        Offset(68.2, 70),
        Offset(70, 79),
      ], closed: false)
      ..lineTo(95, 79)
      ..lineTo(95, 8)
      ..lineTo(51.5, 8)
      ..close(),
    _Role.accent,
    to: 1,
  );
  // From 56 px, locks of the mane: swept, tapering flame cells of uneven
  // length, hung from the crest and curling down the neck. Upper locks lie
  // over lower ones.
  final crest =
      _spline(const [
        Offset(51.5, 16.5),
        Offset(59.5, 22),
        Offset(67, 31),
        Offset(72, 43),
        Offset(74.5, 57),
        Offset(74.5, 70),
        Offset(74, 79),
      ], closed: false).computeMetrics().first;
  // (start along the crest, root width, length)
  const locks = [
    (1.0, 11.0, 9.0),
    (10.0, 14.5, 15.5),
    (23.0, 10.5, 10.0),
    (32.0, 15.0, 18.0),
    (46.0, 12.5, 12.0),
    (56.5, 11.0, 8.0),
  ];
  for (var k = locks.length - 1; k >= 0; k--) {
    final (s, w, len) = locks[k];
    final t = crest.getTangentForOffset(math.min(s + w / 2, crest.length))!;
    final a = crest.getTangentForOffset(s)!.position;
    final bb =
        crest.getTangentForOffset(math.min(s + w, crest.length))!.position;
    final d = t.vector; // down the crest
    final n = Offset(-d.dy, d.dx); // into the neck
    Offset at(double along, double inward) => a + d * along + n * inward;
    // The tip curls back down the neck, the way the hair falls.
    final tip = at(w * 0.55 + len * 0.78, len * 0.86);
    final lock =
        Path()
          ..moveTo(a.dx - n.dx * 3, a.dy - n.dy * 3)
          ..lineTo(a.dx, a.dy);
    final c1 = at(-w * 0.2, len * 0.62);
    final c2 = at(w * 0.1 + len * 0.42, len * 1.12);
    lock.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, tip.dx, tip.dy);
    final c3 = at(w * 0.6 + len * 0.5, len * 0.5);
    final c4 = at(w * 1.05, len * 0.2);
    lock
      ..cubicTo(c3.dx, c3.dy, c4.dx, c4.dy, bb.dx, bb.dy)
      ..lineTo(bb.dx - n.dx * 3, bb.dy - n.dy * 3)
      ..close();
    b.cell(lock, k.isEven ? _Role.accent : _Role.accentShade, from: 2);
  }
  b
    ..sphere(32.4, 29.0, 2.6, role: _Role.bead) // the eye, a gilt bead
    ..wire(
      Path()
        ..moveTo(28.2, 27.8)
        ..quadraticBezierTo(32.4, 24.0, 36.8, 26.4),
      from: 3,
    )
    ..wire(
      Path()..addArc(
        Rect.fromCircle(center: const Offset(16.6, 47), radius: 1.8),
        -0.3 * math.pi,
        -1.3 * math.pi,
      ),
      from: 3,
    )
    ..wire(
      Path()
        ..moveTo(13.4, 52.6)
        ..quadraticBezierTo(16.5, 53.6, 20, 53.4),
      from: 3,
    );
  // The sheen runs down the face, just inside the wire that walls off the
  // muzzle.
  return b.build(
    gloss: _crescent(32.0, 42.0, 7.4, 10.5, 8, at: 195, half: 50, width: 0.3),
    glossIn: const Offset(30, 40),
    seed: 2,
  );
}

_Model _bishop() {
  final b = _Builder()..foot(19.0);
  final stem = _Lathe([
    (64.6, 6.4),
    (68.5, 7.0),
    (73, 8.8),
    (77.5, 11.8),
    (81, 15.0),
    (82.6, 16.4),
  ]);
  b
    ..lathe(stem)
    ..lotus(stem, 82.6, 8.0)
    ..lathe(
      _Lathe([(59.4, 10.4), (60.2, 11.5), (64.4, 11.7), (65.3, 10.6)]),
      top: _Role.lit,
    )
    ..lathe(
      _Lathe([
        (18.6, 0.0),
        (22, 3.8),
        (27, 7.9),
        (33, 11.2),
        (40, 13.3),
        (46, 13.6),
        (52, 12.2),
        (56.5, 10.0),
        (60.4, 7.8),
      ]),
    )
    // The mitre's slit, walled in wire and packed with the accent glass.
    ..cell(
      _strip(const Offset(67, 26.4), const Offset(48.8, 45.4), 4.4),
      _Role.accent,
    )
    ..sphere(50, 15.0, 4.3, role: _Role.bead);
  // The sheen follows the mitre's left shoulder.
  return b.build(
    gloss: _crescent(50, 44, 10.8, 20, 0, at: 200, half: 45, width: 0.23),
    glossIn: const Offset(42, 40),
    seed: 3,
  );
}

_Model _rook() {
  final b = _Builder()..foot(20.2);
  final body = _Lathe([
    (44.6, 16.9),
    (54, 16.5),
    (64, 16.5),
    (73, 17.1),
    (79, 17.9),
    (82.6, 18.6),
  ]);
  b.lathe(body, to: 2);
  // From 100 px the tower is laid in courses of stone, each stone its own
  // cell, staggered, crowding together as the wall turns away. Each was
  // packed from its own batch, so neighbours differ by a shade.
  const courses = [44.6, 54.1, 63.6, 73.1, 82.6];
  final rng = math.Random(7);
  const step = math.pi / 4;
  for (var k = 0; k < courses.length - 1; k++) {
    final joints = <double>[-_quarter];
    for (
      var th = -_quarter + (k.isEven ? step : step / 2);
      th < _quarter - 0.01;
      th += step
    ) {
      if (th.abs() < 1.1) joints.add(th);
    }
    joints.add(_quarter);
    for (var j = 0; j < joints.length - 1; j++) {
      final mid = (joints[j] + joints[j + 1]) / 2;
      final batch = rng.nextDouble() < 0.45;
      b.cell(
        body.zone(courses[k], courses[k + 1], joints[j], joints[j + 1]),
        mid > _turn
            ? (batch ? _Role.deep : _Role.shade)
            : (batch ? _Role.mid : _Role.lit),
        from: 3,
        group: 2,
      );
    }
  }
  b
    // The string course under the battlements, in the accent glass.
    ..lathe(
      _Lathe([(39.6, 19.8), (40.3, 20.8), (44.4, 20.8), (45.2, 19.8)]),
      side: _Role.accent,
      shade: _Role.accentShade,
    )
    ..lathe(_Lathe([(27, 22.0), (39.8, 22.0)], flatTop: true));
  // Battlements: each merlon its own cell.
  const merlons = [(28.0, 38.6), (44.7, 55.3), (61.4, 72.0)];
  for (final (l, r) in merlons) {
    final m = _rrect(l, 18.2, r, 28.6, 1.4);
    b.parts.add(m);
    b.cell(
      m,
      (l + r) / 2 > 50 + 22 * math.sin(_turn) ? _Role.shade : _Role.lit,
    );
  }
  // The sheen stands on the wall under the battlements, the one cell that
  // is never cut into stones: a cylinder's straight highlight.
  return b.build(
    gloss: _crescent(58.5, 34.8, 27, 14, 0, at: 180, half: 26, width: 0.085),
    glossIn: const Offset(34, 35),
    seed: 4,
  );
}

/// The queen's and king's shared stand: a gilt foot, a flared stem with its
/// lotus band, and the knop.
_Builder _royalStand() {
  final b = _Builder()..foot(19.6);
  final stem = _Lathe([
    (61.6, 7.2),
    (66, 7.7),
    (71, 9.4),
    (76, 12.3),
    (80, 15.3),
    (82.6, 17.0),
  ]);
  return b
    ..lathe(stem)
    ..lotus(stem, 82.6, 8.0)
    ..lathe(
      _Lathe([(56.2, 10.8), (57, 12.0), (61, 12.2), (61.9, 11.0)]),
      top: _Role.lit,
    );
}

/// Points of [band]'s near rim at its top, right to left: where a crown's
/// points or arches rise from.
List<Offset> _rimOf(_Lathe band) => [
  for (var i = 0; i <= 16; i++) band.at(_quarter - math.pi * i / 16, band.top),
];

/// Points along [path], [count] to a contour, ends excluded.
List<Offset> _sample(Path path, int count) => [
  for (final m in path.computeMetrics())
    for (var i = 1; i < count; i++)
      m.getTangentForOffset(m.length * i / count)!.position,
];

_Model _queen() {
  final b =
      _royalStand()..lathe(
        _Lathe([(40.2, 15.4), (44, 13.6), (48, 11.4), (52, 9.6), (56.6, 8.6)]),
      );
  final band = _Lathe([(33.4, 16.8), (34.2, 17.6), (40.2, 16.8), (41, 15.8)]);
  b.lathe(band, side: _Role.accent, shade: _Role.accentShade);
  // The coronet's points rise from the band's near rim. Each is its own cell.
  const tips = [
    Offset(27.4, 21.2),
    Offset(38.4, 16.4),
    Offset(50, 14.2),
    Offset(61.6, 16.4),
    Offset(72.6, 21.2),
  ];
  const valleys = [
    Offset(36.2, 30.2),
    Offset(45.0, 28.4),
    Offset(55.0, 28.4),
    Offset(63.8, 30.2),
  ];
  final rim = _rimOf(band);
  final crown = _poly([
    ...rim.reversed,
    for (var k = 4; k >= 0; k--) ...[tips[k], if (k > 0) valleys[k - 1]],
  ]);
  b.parts.add(crown);
  final edges = [0.0, ...valleys.map((v) => v.dx), 100.0];
  for (var k = 0; k < 5; k++) {
    final point = Path.combine(
      PathOperation.intersect,
      crown,
      _poly([
        Offset(edges[k], 10),
        Offset(edges[k + 1], 10),
        Offset(edges[k + 1], 40),
        Offset(edges[k], 40),
      ]),
    );
    b.cell(point, tips[k].dx > 58 ? _Role.shade : _Role.lit);
  }
  for (final t in tips) {
    b.sphere(t.dx, t.dy, 3.3, role: _Role.bead);
  }
  // The sheen follows the bowl's left side down toward the knop.
  return b.build(
    gloss: _crescent(48, 48.2, 6, 7, -21.7, at: 185, half: 58, width: 0.42),
    glossIn: const Offset(44, 49),
    seed: 5,
  );
}

_Model _king() {
  final band = _Lathe([(35.4, 17.6), (36.2, 18.4), (42.2, 17.4), (43, 16.4)]);
  final b =
      _royalStand()
        ..lathe(
          _Lathe([
            (42.4, 15.8),
            (45.4, 13.9),
            (49.2, 11.5),
            (53, 9.7),
            (56.6, 8.6),
          ]),
        )
        ..lathe(
          band,
          side: _Role.accent,
          shade: _Role.accentShade,
          top: _Role.accent,
        );
  // The arched crown: two arches rise from the band and dip to meet under
  // the orb, the way a royal crown does. Each half is its own cell.
  final rim = _rimOf(band);
  final arches = _poly([
    ...rim.reversed,
    ..._sample(
      Path()
        ..moveTo(rim.first.dx, rim.first.dy)
        ..cubicTo(69.4, 29.2, 66.8, 23.4, 60.2, 23.2)
        ..cubicTo(55.6, 23.0, 52.4, 24.8, 50, 27.4)
        ..cubicTo(47.6, 24.8, 44.4, 23.0, 39.8, 23.2)
        ..cubicTo(33.2, 23.4, 30.6, 29.2, rim.last.dx, rim.last.dy),
      64,
    ),
  ]);
  b.parts.add(arches);
  final left = _poly(const [
    Offset(0, 0),
    Offset(50, 0),
    Offset(50, 50),
    Offset(0, 50),
  ]);
  b
    ..cell(Path.combine(PathOperation.intersect, arches, left), _Role.lit)
    ..cell(_minus(arches, left), _Role.shade)
    // The front arch, a band of the accent glass from the circlet up to the
    // orb: it turns the cap into a crown.
    ..cell(
      Path.combine(
        PathOperation.intersect,
        arches,
        _poly(const [
          Offset(48.1, 24),
          Offset(51.9, 24),
          Offset(52.7, 40),
          Offset(47.3, 40),
        ]),
      ),
      _Role.accent,
    )
    ..sphere(50, 25.2, 3.2, role: _Role.bead); // the orb under the cross
  // The cross, its arms flared at the ends.
  final cross = _union([
    _poly(const [
      Offset(46.0, 6.0),
      Offset(54.0, 6.0),
      Offset(53.0, 10.8),
      Offset(53.0, 23.6),
      Offset(47.0, 23.6),
      Offset(47.0, 10.8),
    ]),
    _poly(const [
      Offset(39.6, 10.0),
      Offset(44.8, 11.0),
      Offset(55.2, 11.0),
      Offset(60.4, 10.0),
      Offset(60.4, 18.6),
      Offset(55.2, 17.6),
      Offset(44.8, 17.6),
      Offset(39.6, 18.6),
    ]),
  ]);
  b.parts.add(cross);
  b.cell(cross, _Role.lit);
  // The sheen follows the left arch of the crown.
  return b.build(
    gloss: _crescent(41.5, 32.8, 6.8, 6, 0, half: 55, width: 0.33),
    glossIn: const Offset(40, 30),
    seed: 6,
  );
}

// ---------------------------------------------------------------- feed size

/// A piece cut for squares under 36 pixels: bolder, wider, one value, with
/// the one feature that names it drawn as a mark. The king is the tallest,
/// its cross clear of a cap wider than the bishop's mitre.
final class _Small {
  _Small(this.body, {this.shade, this.mark});
  final Path body;

  /// The turned side, colour only.
  final Path? shade;

  /// A stroke that names the piece: the bishop's slit.
  final Path? mark;
}

final List<_Small> _smallModels = [
  _smallPawn(),
  _smallKnight(),
  _smallBishop(),
  _smallRook(),
  _smallQueen(),
  _smallKing(),
];

Path _smallStand(double top, double neck, double half) =>
    Path()
      ..moveTo(50 - neck, top)
      ..lineTo(50 + neck, top)
      ..cubicTo(50 + neck + 1, top + 12, 50 + half - 3, 80, 50 + half, 83)
      ..lineTo(50 + half + 1, 88.5)
      ..quadraticBezierTo(50 + half + 1, 90.5, 50 + half - 1, 90.5)
      ..lineTo(50 - half + 1, 90.5)
      ..quadraticBezierTo(50 - half - 1, 90.5, 50 - half - 1, 88.5)
      ..lineTo(50 - half, 83)
      ..cubicTo(50 - half + 3, 80, 50 - neck - 1, top + 12, 50 - neck, top)
      ..close();

Path _smallShade(double top) => Path()..addRect(Rect.fromLTRB(60, top, 96, 96));

_Small _smallPawn() => _Small(
  _union([
    _circle(50, 40, 13.6),
    _rrect(35, 51.5, 65, 57.5, 2.5),
    _smallStand(56.5, 9.5, 22),
  ]),
  shade: _smallShade(20),
);

_Small _smallKnight() => _Small(
  _union([
    _spline(
      const [
        Offset(30, 81),
        Offset(31, 71),
        Offset(36.5, 62),
        Offset(32.5, 57.4),
        Offset(23.5, 58.2),
        Offset(14.6, 55.2),
        Offset(11.4, 48.6),
        Offset(14.6, 41.6),
        Offset(25.5, 30),
        Offset(36, 20.5),
        Offset(41.5, 7.5),
        Offset(48.5, 15),
        Offset(54, 15.4),
        Offset(65, 22.5),
        Offset(73.5, 36),
        Offset(77.5, 55),
        Offset(77, 81),
      ],
      sharp: {0, 2, 10, 11, 16},
    ),
    _rrect(25, 79.5, 77, 90.5, 3),
  ]),
  shade:
      Path()
        ..moveTo(53, 14)
        ..cubicTo(52, 34, 46, 54, 49, 92)
        ..lineTo(96, 92)
        ..lineTo(96, 10)
        ..close(),
);

_Small _smallBishop() => _Small(
  _union([
    _circle(50, 15.5, 4.8),
    Path()
      ..moveTo(50, 18.5)
      ..cubicTo(43, 25, 34, 35, 34, 45)
      ..cubicTo(34, 53, 38, 58.5, 41, 62)
      ..lineTo(59, 62)
      ..cubicTo(62, 58.5, 66, 53, 66, 45)
      ..cubicTo(66, 35, 57, 25, 50, 18.5)
      ..close(),
    _rrect(34, 60.5, 66, 66.5, 2.5),
    _smallStand(65.5, 8.5, 22),
  ]),
  shade: _smallShade(18),
  mark:
      Path()
        ..moveTo(70, 27.5)
        ..lineTo(49, 46),
);

_Small _smallRook() {
  final merlons = [
    for (final (l, r) in const [(26.0, 38.0), (44.0, 56.0), (62.0, 74.0)])
      _rrect(l, 21, r, 32, 1.2),
  ];
  return _Small(
    _union([
      ...merlons,
      _rrect(26, 30, 74, 41.5, 1.5),
      _poly(const [
        Offset(31, 40),
        Offset(69, 40),
        Offset(71, 80),
        Offset(29, 80),
      ]),
      _rrect(25, 79, 75, 90.5, 3),
    ]),
    shade: _smallShade(18),
  );
}

/// The queen's and king's shared body under the crown.
Path _smallRoyal(double bandTop) => _union([
  _rrect(30.5, bandTop, 69.5, bandTop + 7, 2),
  Path()
    ..moveTo(32.5, bandTop + 6)
    ..lineTo(67.5, bandTop + 6)
    ..cubicTo(64.5, bandTop + 14, 59.5, 55, 58.5, 61)
    ..lineTo(41.5, 61)
    ..cubicTo(40.5, 55, 35.5, bandTop + 14, 32.5, bandTop + 6)
    ..close(),
  _rrect(36, 60, 64, 66, 2.5),
  _smallStand(65, 8.5, 23),
]);

_Small _smallQueen() {
  const tips = [
    Offset(22.5, 26),
    Offset(36, 19.5),
    Offset(50, 15),
    Offset(64, 19.5),
    Offset(77.5, 26),
  ];
  const valleys = [
    Offset(34, 33.5),
    Offset(44.5, 31),
    Offset(55.5, 31),
    Offset(66, 33.5),
  ];
  return _Small(
    _union([
      _poly([
        const Offset(31, 40),
        for (var k = 0; k < 5; k++) ...[tips[k], if (k < 4) valleys[k]],
        const Offset(69, 40),
      ]),
      for (final t in tips) _circle(t.dx, t.dy, 4.2),
      _smallRoyal(36),
    ]),
    shade: _smallShade(18),
  );
}

_Small _smallKing() => _Small(
  _union([
    // A bold cross that clears the cap, then a low, wide dome: taller than
    // every other piece, and wider on top than the bishop.
    _rrect(45, 6, 55, 26, 1.2),
    _rrect(40, 10, 60, 18, 1.2),
    Path()
      ..moveTo(30.5, 36.5)
      ..cubicTo(30.5, 29, 40, 25, 50, 25)
      ..cubicTo(60, 25, 69.5, 29, 69.5, 36.5)
      ..close(),
    _smallRoyal(35),
  ]),
  shade: _smallShade(28),
);

// ---------------------------------------------------------------- painting

/// Detail tier from the device-pixel size of a square: bolder feed-size
/// drawings below 36 px, cells and walls from 36, wire polish, the gloss and
/// the mane's locks from 56, lotus petals, stones and pinholes from 100.
int _tierFor(double px) => px >= 100 ? 3 : (px >= 56 ? 2 : (px >= 36 ? 1 : 0));

Paint _stroke(Color color, double width) =>
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

/// Polished gilt. A turned band is bright on the side toward the light and
/// dark where it turns; its top face is lit; a bead is a small sphere.
Shader _gilt(Rect b, _Role role) => switch (role) {
  _Role.bead => Gradient.radial(
    b.center - Offset(b.width * 0.22, b.height * 0.24),
    b.width * 0.72,
    const [_Brass.shine, _Brass.lit, _Brass.base, _Brass.shade],
    const [0, 0.28, 0.62, 1],
  ),
  _Role.metalTop => Gradient.linear(
    b.topLeft,
    b.bottomRight,
    const [_Brass.lit, _Brass.shine, _Brass.lit, _Brass.base],
    const [0, 0.3, 0.6, 1],
  ),
  _ => Gradient.linear(
    b.centerLeft,
    b.centerRight,
    const [_Brass.base, _Brass.shine, _Brass.lit, _Brass.base, _Brass.shade],
    const [0, 0.2, 0.36, 0.66, 1],
  ),
};

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels.
void paintCloisonnePiece(
  Canvas c,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final e = black ? _black : _white;
  final u = 100 / pixelSize; // glyph units per device pixel
  final t = _tierFor(pixelSize);
  if (t == 0) {
    _paintSmall(c, _smallModels[kindIndex], e, black, u);
    return;
  }
  final m = _models[kindIndex];
  final tier = m.tier(t);

  // The piece's shadow on the glaze: tight, down and to the right.
  c.drawPath(
    m.body.shift(Offset(math.max(1.4, 0.9 * u), math.max(2.0, 1.1 * u))),
    Paint()
      ..color = _castShadow
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.9),
  );

  c.save();
  c.clipPath(m.body);
  final fill = Paint();
  c.drawPath(m.body, fill..color = e.lit);
  for (final (cell, role, _) in tier.fills) {
    if (_isMetal(role)) continue;
    fill.color = switch (role) {
      _Role.lit => e.lit,
      _Role.mid => e.mid,
      _Role.shade => e.shade,
      _Role.deep => e.deep,
      _Role.accent => e.accent,
      _Role.accentShade => e.accentShade,
      _Role.metal || _Role.metalTop || _Role.bead => _Brass.base,
    };
    c.drawPath(cell, fill);
  }

  final polished = t >= 2;
  final w = math.max(0.85, 0.8 * u);
  final seam = math.max(0.45, 0.7 * u);

  // The glass is polished: one crisp sheen along the lit edge of its
  // largest lit cell, cut to that cell, so the wire walls it like the rest
  // of the glass.
  final glossCell = tier.glossCell;
  if (polished && glossCell != null) {
    c.save();
    c.clipPath(glossCell);
    c.drawPath(
      m.gloss,
      Paint()
        ..color = e.gloss
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, t == 3 ? 0.35 : 0.3),
    );
    c.restore();
  }
  if (t == 3 && !black) {
    // Pinholes in the glass, under the wire: a faint pit whose far wall
    // catches a fleck of light. On jet they would only read as dust, so
    // black glass is fired clean.
    final r = math.max(0.4, 0.5 * u);
    for (final p in m.pits) {
      c.drawCircle(p, r, fill..color = e.pit);
      c.drawCircle(
        p + Offset(r * 0.42, r * 0.42),
        r * 0.38,
        fill..color = const Color(0x59FFFFFF),
      );
    }
  }

  // The cloisons, the same metal as the board's grid. From 56 px they stand
  // proud of the glass: a tight shadow cast into the enamel below and right
  // of each wire, a dark meniscus either side, and a specular line on the
  // face toward the light.
  if (polished) {
    c.drawPath(
      tier.wires.shift(Offset(w * 0.35, w * 0.35)),
      _stroke(Color.fromRGBO(6, 16, 15, black ? 0.3 : 0.18), w)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.45),
    );
    c.drawPath(tier.wires, _stroke(_Brass.seam, w + seam));
  }
  c.drawPath(tier.wires, _stroke(_Brass.base, w));
  if (polished) {
    c.drawPath(
      tier.wires.shift(Offset(-w * 0.25, -w * 0.25)),
      _stroke(_Brass.specular, w * 0.4),
    );
  }

  // The brass rim: the body's own metal edge, inside the silhouette, lit on
  // its upper left and turning dark on its lower right. On black pieces at
  // middle sizes it is a lower bronze, so the jet stays in charge.
  final rim = math.max(1.9, 1.05 * u);
  final low = black && t == 1;
  if (polished) c.drawPath(m.body, _stroke(_Brass.seam, (rim + seam) * 2));
  c.drawPath(
    m.body,
    _stroke(
      low ? Color.lerp(_Brass.base, _Brass.bronze, 0.5)! : _Brass.base,
      rim * 2,
    ),
  );
  final d = rim * 0.5;
  c.drawPath(m.outside(Offset(-d, -d)), fill..color = _Brass.shade);
  c.drawPath(
    m.outside(Offset(d, d)),
    fill..color = low ? _Brass.base : _Brass.lit,
  );

  // Bare gilt last: the foot ring and the beads are solid metal, so the rim
  // does not run round them; they carry their own polish, and a seam where
  // they meet the glass.
  for (final (cell, role, bounds) in tier.fills) {
    if (!_isMetal(role)) continue;
    c.drawPath(cell, Paint()..shader = _gilt(bounds, role));
  }
  if (polished) {
    for (final (cell, role, _) in tier.fills) {
      if (role == _Role.metal) {
        c.drawPath(cell, _stroke(_Brass.seam, seam * 1.6));
      }
    }
  }
  c.restore();
}

void _paintSmall(Canvas c, _Small m, _Enamels e, bool black, double u) {
  // A hard, one-pixel shadow: at this size a blur is only mud.
  c.drawPath(
    m.body.shift(Offset(0.8 * u, 0.9 * u)),
    Paint()..color = _castShadow,
  );
  c.save();
  c.clipPath(m.body);
  final fill = Paint();
  c.drawPath(m.body, fill..color = e.small);
  final shade = m.shade;
  if (shade != null) c.drawPath(shade, fill..color = e.smallShade);
  final mark = m.mark;
  if (mark != null) {
    // The bishop's slit: a light notch on black, a brass cut on ivory.
    c.drawPath(
      mark,
      _stroke(black ? const Color(0xFFD9C79C) : _Brass.base, 1.15 * u)
        ..strokeCap = StrokeCap.butt,
    );
  }
  // The rim, never thicker than a pixel. On black it is a dark bronze, so a
  // black piece reads black first.
  c.drawPath(m.body, _stroke(black ? _Brass.bronze : _Brass.base, 2 * u));
  c.restore();
}

// ---------------------------------------------------------------- board

double _smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Color _scale(Color c, double f) => Color.from(
  alpha: c.a,
  red: (c.r * f).clamp(0.0, 1.0),
  green: (c.g * f).clamp(0.0, 1.0),
  blue: (c.b * f).clamp(0.0, 1.0),
);

/// The board surface, [side] device pixels square, built the way a
/// cloisonne panel is: a brass ground, a wire set on edge around every
/// square, and each square a pool of enamel fired inside its wall. The wire is
/// bent, not mitred, so each cell's corners are slightly round. Each cell was
/// packed and fired by hand, so its colour drifts a little from its
/// neighbours. The panel is ground flat and polished: the wire shows a bright
/// line along its lit face, and each pool of glass catches the light on its
/// upper left. Baked once per size.
void paintCloisonneSurface(Canvas c, double side) {
  final sq = side / 8;
  final rng = math.Random(53);
  final w = math.max(1.0, sq * 0.034); // the wire between two cells
  final edge = math.max(1.25, w * 1.4); // the panel's own rim, heavier
  final detail = sq >= 40;
  final bend = detail ? w * 1.1 : 0.0;
  // The panel's corner wire is bent wider than any rounding a board asks
  // for, so the rim stays whole inside the board's rounded clip.
  final outerBend = math.max(bend, side * 0.022);
  final seam = detail ? math.max(0.45, w * 0.1) : 0.0;
  // Fine grain would read as dirt on feed-card squares, and a pinhole reads
  // as a crater only on a large square: below that it is a speck of dust.
  final grain = _smoothstep(30, 96, sq);
  final texture =
      grain <= 0
          ? null
          : (sq >= 120 ? _EnamelTexture.pitted : _EnamelTexture.plain);

  final cells = <(RRect, bool)>[];
  for (var row = 0; row < 8; row++) {
    for (var file = 0; file < 8; file++) {
      final l = file == 0 ? edge : file * sq + w / 2;
      final t = row == 0 ? edge : row * sq + w / 2;
      final r = file == 7 ? side - edge : (file + 1) * sq - w / 2;
      final b = row == 7 ? side - edge : (row + 1) * sq - w / 2;
      Radius corner(bool outer) => Radius.circular(outer ? outerBend : bend);
      cells.add((
        RRect.fromLTRBAndCorners(
          l,
          t,
          r,
          b,
          topLeft: corner(file == 0 && row == 0),
          topRight: corner(file == 7 && row == 0),
          bottomRight: corner(file == 7 && row == 7),
          bottomLeft: corner(file == 0 && row == 7),
        ),
        (file + row).isEven, // row 0 is the eighth rank: a8 is light
      ));
    }
  }

  // The brass ground: the panel and every wall are one piece of metal.
  final paint = Paint()..color = _Brass.base;
  c.drawRect(Rect.fromLTWH(0, 0, side, side), paint);

  if (detail) {
    // Polish: the face of every wire toward the upper left catches the
    // light, the face away from it turns dark. A cell shifted toward the
    // wall beside it marks exactly that strip of the wall.
    final d = w * 0.36;
    final ds = w * 0.3;
    final e = edge * 0.34;
    paint.color = _Brass.face;
    for (final (cell, _) in cells) {
      c.drawRRect(cell.shift(Offset(d, d)), paint);
    }
    c.drawRect(Rect.fromLTWH(0, 0, side, e), paint);
    c.drawRect(Rect.fromLTWH(0, 0, e, side), paint);
    paint.color = _Brass.shade;
    for (final (cell, _) in cells) {
      c.drawRRect(cell.shift(Offset(-ds, -ds)), paint);
    }
    c.drawRect(Rect.fromLTWH(0, side - e, side, e), paint);
    c.drawRect(Rect.fromLTWH(side - e, 0, e, side), paint);
    // The specular core: one bright line down the middle of each lit face.
    if (w >= 2.6) {
      final shine =
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (w * 0.22).clamp(0.9, 1.4)
            ..color = _Brass.specular;
      for (final (cell, _) in cells) {
        c.drawRRect(cell.shift(Offset(d * 0.5, d * 0.5)), shine);
      }
      c.drawLine(Offset(0, e * 0.5), Offset(side, e * 0.5), shine);
      c.drawLine(Offset(e * 0.5, 0), Offset(e * 0.5, side), shine);
    }
    // The meniscus: a dark line where the glass meets each wall.
    final stroke =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = seam * 2
          ..color = _Brass.seam;
    for (final (cell, _) in cells) {
      c.drawRRect(cell, stroke);
    }
  }

  for (final (cell, light) in cells) {
    final sibling =
        light
            ? (rng.nextBool() ? _Board.celadonWarm : _Board.celadonCool)
            : (rng.nextBool() ? _Board.tealWarm : _Board.tealCool);
    final base = _scale(
      Color.lerp(
        light ? _Board.celadon : _Board.teal,
        sibling,
        rng.nextDouble() * 0.45,
      )!,
      1 + (rng.nextDouble() - 0.5) * 0.035,
    );
    c.drawRRect(cell, Paint()..color = base);
    final box = cell.outerRect;
    if (detail) {
      // The glaze: a polished pool catches the light on its upper left and
      // lets it go toward the lower right. Grain laid over it dithers the
      // falloff, so it never bands.
      final a = light ? 0.11 : 0.085;
      c.drawRRect(
        cell,
        Paint()
          ..shader = Gradient.linear(
            box.topLeft,
            box.bottomRight,
            [
              Color.fromRGBO(255, 255, 248, a * 0.75),
              Color.fromRGBO(255, 255, 248, a),
              Color.fromRGBO(255, 255, 248, a * 0.32),
              const Color.fromRGBO(255, 255, 248, 0),
              Color.fromRGBO(4, 14, 12, light ? 0.05 : 0.07),
            ],
            const [0, 0.14, 0.36, 0.6, 1],
          ),
      );
    }
    if (texture != null) {
      final shift = Float64List.fromList([
        1, 0, 0, 0, //
        0, 1, 0, 0,
        0, 0, 1, 0,
        rng.nextDouble() * _EnamelTexture.size,
        rng.nextDouble() * _EnamelTexture.size,
        0,
        1,
      ]);
      c.drawRRect(
        cell,
        Paint()
          ..shader = ImageShader(
            texture,
            TileMode.repeated,
            TileMode.repeated,
            shift,
          )
          ..color = Color.fromRGBO(0, 0, 0, grain),
      );
    }
    if (detail) {
      // The wire stands a hair proud of the glass: a tight shadow into the
      // pool below and right of its lit walls, and a thin bright meniscus
      // where the glass climbs the far walls.
      c.save();
      c.clipRRect(cell);
      final cast = w * 0.7;
      c.drawDRRect(
        cell.inflate(cast * 4),
        cell.shift(Offset(cast, cast)),
        Paint()
          ..color = Color.fromRGBO(6, 16, 15, light ? 0.2 : 0.34)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, cast * 0.45),
      );
      final lip = w * 0.4;
      c.drawDRRect(
        cell.inflate(lip * 4),
        cell.shift(Offset(-lip, -lip)),
        Paint()
          ..color = Color.fromRGBO(255, 251, 238, light ? 0.22 : 0.12)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, lip * 0.4),
      );
      c.restore();
    }
  }
}

/// A square of fired-enamel texture, repeated across the board's cells: a
/// whisper of unevenness where the powder was packed, a fine dither and, on
/// large squares only, a rare pinhole with its lit lip. Feature sizes are
/// physical (device pixels), so a small board has the same glass as a large
/// one.
abstract final class _EnamelTexture {
  static const double size = 256;
  static Image? _plain;
  static Image? _pitted;
  static Image get plain => _plain ??= _build(pits: false);
  static Image get pitted => _pitted ??= _build(pits: true);

  static Image _build({required bool pits}) {
    const n = size;
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rng = math.Random(31);
    // Wrapped copies, so the texture tiles without seams.
    void wrapped(Offset p, double reach, void Function(Offset) draw) {
      for (final dx in const [-n, 0.0, n]) {
        for (final dy in const [-n, 0.0, n]) {
          final q = p + Offset(dx, dy);
          if (q.dx + reach < 0 || q.dx - reach > n) continue;
          if (q.dy + reach < 0 || q.dy - reach > n) continue;
          draw(q);
        }
      }
    }

    final paint = Paint();
    for (var i = 0; i < 28; i++) {
      final p = Offset(rng.nextDouble() * n, rng.nextDouble() * n);
      final r = 16 + rng.nextDouble() * 30;
      paint
        ..color =
            rng.nextBool()
                ? Color.fromRGBO(255, 255, 255, 0.008 + rng.nextDouble() * 0.01)
                : Color.fromRGBO(0, 0, 0, 0.01 + rng.nextDouble() * 0.012)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.6);
      wrapped(p, r * 2.9, (q) => c.drawCircle(q, r, paint));
    }
    paint.maskFilter = null;
    // The dither: single pixels a hair lighter or darker, too faint to read
    // as specks.
    for (final (color, count) in const [
      (Color(0x0A000000), 2600),
      (Color(0x08FFFFFF), 2200),
    ]) {
      final pts = Float32List(count * 2);
      for (var i = 0; i < pts.length; i++) {
        pts[i] = rng.nextDouble() * n;
      }
      c.drawRawPoints(
        PointMode.points,
        pts,
        Paint()
          ..color = color
          ..strokeWidth = 1
          ..strokeCap = StrokeCap.square,
      );
    }
    if (pits) {
      final p = Offset(
        24 + rng.nextDouble() * (n - 48),
        24 + rng.nextDouble() * (n - 48),
      );
      final r = 0.75 + rng.nextDouble() * 0.35;
      // A pinhole: its lip catches the light on the upper left, the pit is a
      // deeper well of the same glass (never black, or it reads as dust),
      // and its far wall shows a fleck of light.
      c.drawCircle(
        p + Offset(-r * 0.35, -r * 0.35),
        r * 1.25,
        paint..color = const Color(0x2EFFFFF4),
      );
      c.drawCircle(p, r, paint..color = const Color(0x40102A27));
      c.drawCircle(
        p + Offset(r * 0.42, r * 0.42),
        r * 0.36,
        paint..color = const Color(0x38FFFFF4),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(n.toInt(), n.toInt());
    picture.dispose();
    return image;
  }
}
