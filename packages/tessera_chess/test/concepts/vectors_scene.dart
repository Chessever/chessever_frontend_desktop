// Scene drawing for the "Vectors" concept: a board, its pencil memory, its
// pieces and its line effects. Test-only prototype.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:tessera_chess/tessera_chess.dart';

import 'vectors_art.dart';

/// A board's square area in logical pixels.
final class VBoard {
  VBoard(this.rect, this.dpr, {this.tooth});

  final ui.Rect rect;
  final double dpr;

  /// Paper-tooth texture for pencil lines; null draws them flat (small sizes).
  final ui.Image? tooth;

  double get sq => rect.width / 8;

  ui.Offset center(int s) => ui.Offset(
    rect.left + ((s & 7) + 0.5) * sq,
    rect.top + (7 - (s >> 3) + 0.5) * sq,
  );

  /// Top-left of a crop whose lower-left square is (file, rank).
  ui.Offset cropOrigin(int file, int rank, int ranks) =>
      ui.Offset(rect.left + file * sq, rect.top + (8 - rank - ranks) * sq);
}

int sq(String name) => TesseraSquare.parse(name)!;

/// A past move left on the sheet. [age] 0 is the last move.
final class Trail {
  const Trail(this.from, this.to, this.age);
  final int from;
  final int to;
  final double age;

  Trail older(double by) => Trail(from, to, age + by);
}

/// Pencil weight by age: the last move is drawn firmly, then each move
/// back is a lighter, more erased line, gone after six.
double trailAlpha(double age) {
  double at(int a) => a == 0 ? 0.86 : 0.46 * math.pow(0.7, a - 1);
  final a0 = age.floor();
  final f = age - a0;
  return at(a0) + (at(a0 + 1) - at(a0)) * f;
}

/// The trajectory a move draws: straight for every piece but the knight,
/// whose path is its L, long leg first, the corner rounded.
ui.Path trajectory(VBoard b, int from, int to) {
  final a = b.center(from);
  final z = b.center(to);
  final df = (to & 7) - (from & 7);
  final dr = (to >> 3) - (from >> 3);
  final p = ui.Path()..moveTo(a.dx, a.dy);
  final knight =
      (df.abs() == 1 && dr.abs() == 2) || (df.abs() == 2 && dr.abs() == 1);
  if (!knight) return p..lineTo(z.dx, z.dy);
  final corner = dr.abs() == 2 ? ui.Offset(a.dx, z.dy) : ui.Offset(z.dx, a.dy);
  final d1 = (corner - a) / (corner - a).distance;
  final d2 = (z - corner) / (z - corner).distance;
  final r = b.sq * 0.32;
  final c1 = corner - d1 * r;
  final c2 = corner + d2 * r;
  return p
    ..lineTo(c1.dx, c1.dy)
    ..quadraticBezierTo(corner.dx, corner.dy, c2.dx, c2.dy)
    ..lineTo(z.dx, z.dy);
}

double _lineWidth(VBoard b, double age) {
  final base = (b.sq / 40).clamp(0.85, 1.5);
  return age < 1 ? base * (1.15 - 0.25 * age) : base * 0.85;
}

/// Draws one trajectory in pencil: a station ring where the piece stood,
/// the line leaving it, stopping short of where the piece arrived.
/// [progress] < 1 draws the line only that far (a move being made), with the
/// line running right up to the moving piece.
void drawTrail(
  ui.Canvas canvas,
  VBoard b,
  Trail t, {
  double progress = 1,
  double fade = 1,
  ui.Color color = VPal.pencil,
}) {
  final alpha = trailAlpha(t.age) * fade;
  if (alpha < 0.01) return;
  final small = b.sq < 30;
  final width = _lineWidth(b, t.age);
  final ringR = b.sq * (small ? 0.12 : 0.085);
  final path = trajectory(b, t.from, t.to);
  final len = pathLength(path);
  final start = ringR + b.sq * 0.03;
  final endGap = b.sq * (small ? 0.2 : 0.26);
  final end = progress >= 1 ? len - endGap : len * progress;
  final paint = pencilPaint(
    color.withValues(alpha: alpha),
    width,
    tooth: small ? null : b.tooth,
    dpr: b.dpr,
  );
  canvas.drawCircle(b.center(t.from), ringR, paint);
  if (end > start) canvas.drawPath(subPath(path, start, end), paint);
}

/// The pieces of [pos], skipping [skip]; [alpha] overrides opacity.
void drawPosition(
  ui.Canvas canvas,
  VBoard b,
  TesseraPosition pos, {
  Set<int> skip = const {},
  Map<int, double> alpha = const {},
}) {
  for (var s = 0; s < 64; s++) {
    final code = pos[s];
    if (code == 0 || skip.contains(s)) continue;
    drawPiece(
      canvas,
      TesseraPiece.kindOf(code) - 1,
      TesseraPiece.isBlack(code),
      b.center(s),
      b.sq,
      b.dpr,
      alpha: alpha[s] ?? 1,
    );
  }
}

/// A red-pencil pressure stroke from [a] to [z], drawn [progress] of the way.
void drawRedStroke(
  ui.Canvas canvas,
  VBoard b,
  ui.Offset a,
  ui.Offset z, {
  required double width,
  double progress = 1,
  double alpha = 1,
}) {
  if (progress <= 0 || alpha <= 0.01) return;
  final d = z - a;
  final angle = math.atan2(d.dy, d.dx);
  final shape = pressureStroke(a, z, width);
  canvas.save();
  // Reveal along the stroke: clip in the stroke's own frame.
  canvas.translate(a.dx, a.dy);
  canvas.rotate(angle);
  canvas.clipRect(
    ui.Rect.fromLTRB(-width, -width * 2, d.distance * progress, width * 2),
  );
  canvas.rotate(-angle);
  canvas.translate(-a.dx, -a.dy);
  canvas.drawPath(
    shape,
    pencilPaint(
      VPal.redPencil.withValues(alpha: alpha),
      0,
      tooth: b.tooth,
      dpr: b.dpr,
      fill: true,
    ),
  );
  canvas.restore();
}

// ------------------------------------------------------------------ effects

/// MOVE. The piece is the pen: it travels its own trajectory and the line
/// appears behind it. A knight runs its L. Older lines age by one step.
void paintMoveFrame(
  ui.Canvas canvas,
  VBoard b,
  TesseraPosition before,
  List<Trail> history,
  int from,
  int to,
  double t,
) {
  final e = easeInOut(t);
  for (final tr in history) {
    drawTrail(canvas, b, tr.older(e));
  }
  final path = trajectory(b, from, to);
  final len = pathLength(path);
  drawTrail(canvas, b, Trail(from, to, 0), progress: e);
  drawPosition(canvas, b, before, skip: {from});
  final code = before[from];
  final at = pointAt(path, len * e) ?? b.center(to);
  drawPiece(
    canvas,
    TesseraPiece.kindOf(code) - 1,
    TesseraPiece.isBlack(code),
    at,
    b.sq,
    b.dpr,
  );
}

/// CAPTURE. The attacker's vector is carried on in red pencil straight
/// through the captured mark's origin (struck out on centre), the struck mark
/// is lifted off the sheet, then the attacker arrives along its line.
void paintCaptureFrame(
  ui.Canvas canvas,
  VBoard b,
  TesseraPosition before,
  List<Trail> history,
  int from,
  int to,
  double t,
) {
  final strike = easeOut(seg(t, 0.0, 0.3));
  final erase = seg(t, 0.3, 0.6);
  final strikeFade = seg(t, 0.58, 0.9);
  final move = easeInOut(seg(t, 0.12, 0.95));

  for (final tr in history) {
    drawTrail(canvas, b, tr.older(move));
  }
  drawTrail(canvas, b, Trail(from, to, 0), progress: move);
  drawPosition(
    canvas,
    b,
    before,
    skip: {from},
    alpha: {to: 1 - easeInOut(erase)},
  );

  final c = b.center(to);
  final u = (c - b.center(from)) / (c - b.center(from)).distance;
  final reach = b.sq * 0.47;
  drawRedStroke(
    canvas,
    b,
    c - u * reach,
    c + u * reach,
    width: (b.sq * 0.075).clamp(2.2, 5.0),
    progress: strike,
    alpha: 0.95 * (1 - strikeFade),
  );

  final path = trajectory(b, from, to);
  final code = before[from];
  drawPiece(
    canvas,
    TesseraPiece.kindOf(code) - 1,
    TesseraPiece.isBlack(code),
    pointAt(path, pathLength(path) * move) ?? c,
    b.sq,
    b.dpr,
  );
}

/// CHECK. The attacker's own ray is extended in red pencil as a drafting
/// leader to the king, and a revision cloud is drawn round the king. The
/// leader is lifted again; the cloud stays, lighter, while the check stands.
void paintCheckFrame(
  ui.Canvas canvas,
  VBoard b,
  TesseraPosition pos,
  List<Trail> history,
  int attacker,
  int king,
  double t,
) {
  for (final tr in history) {
    drawTrail(canvas, b, tr);
  }
  drawPosition(canvas, b, pos);

  final a = b.center(attacker);
  final k = b.center(king);
  final u = (k - a) / (k - a).distance;
  final diagonal = u.dx.abs() > 0.2 && u.dy.abs() > 0.2;
  final tip = a + u * (b.sq * (diagonal ? 0.47 : 0.42));
  final end = k - u * (b.sq * 0.4);
  final draw = easeOut(seg(t, 0.0, 0.4));
  final lift = seg(t, 0.74, 1.0);
  final leaderAlpha = 0.95 * (1 - lift);
  final w = (b.sq * 0.03).clamp(1.2, 2.0);
  if (draw > 0 && leaderAlpha > 0.01) {
    final head = tip + (end - tip) * draw;
    canvas.drawLine(
      tip,
      head,
      pencilPaint(
        VPal.redPencil.withValues(alpha: leaderAlpha),
        w,
        tooth: b.tooth,
        dpr: b.dpr,
      ),
    );
    // A drafting arrowhead, 3:1, set once the leader lands.
    final arrive = seg(t, 0.36, 0.44);
    if (arrive > 0) {
      final n = ui.Offset(-u.dy, u.dx);
      final hl = b.sq * 0.13;
      final arrow =
          ui.Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(
              (end - u * hl + n * hl / 3.4).dx,
              (end - u * hl + n * hl / 3.4).dy,
            )
            ..lineTo((end - u * hl * 0.82).dx, (end - u * hl * 0.82).dy)
            ..lineTo(
              (end - u * hl - n * hl / 3.4).dx,
              (end - u * hl - n * hl / 3.4).dy,
            )
            ..close();
      canvas.drawPath(
        arrow,
        pencilPaint(
          VPal.redPencil.withValues(alpha: leaderAlpha * arrive),
          0,
          tooth: b.tooth,
          dpr: b.dpr,
          fill: true,
        ),
      );
    }
  }

  final cloudDraw = easeInOut(seg(t, 0.3, 0.72));
  if (cloudDraw > 0) {
    final cloud = revisionCloud(k, b.sq * 0.385);
    final cloudAlpha = 0.95 - 0.35 * lift;
    canvas.drawPath(
      subPath(cloud, 0, pathLength(cloud) * cloudDraw),
      pencilPaint(
        VPal.redPencil.withValues(alpha: cloudAlpha),
        w,
        tooth: b.tooth,
        dpr: b.dpr,
      ),
    );
  }
}

/// PROMOTION. The pawn steps onto the last rank, and its one forward ray
/// becomes eight: the queen's vectors grow out of the pawn's origin, the
/// forward one first, the rest following round both sides.
void paintPromotionFrame(
  ui.Canvas canvas,
  VBoard b,
  TesseraPosition before,
  List<Trail> history,
  int from,
  int to,
  double t,
) {
  final move = easeInOut(seg(t, 0.0, 0.32));
  final m = seg(t, 0.3, 1.0);
  for (final tr in history) {
    drawTrail(canvas, b, tr.older(move));
  }
  drawTrail(canvas, b, Trail(from, to, 0), progress: move);
  drawPosition(canvas, b, before, skip: {from});
  final path = trajectory(b, from, to);
  final at = pointAt(path, pathLength(path) * move) ?? b.center(to);
  final black = TesseraPiece.isBlack(before[from]);
  final pawnAlpha = 1 - smoothstep(0.05, 0.4, m);
  drawPiece(canvas, kPawn, black, at, b.sq, b.dpr, alpha: pawnAlpha);
  if (m > 0) {
    const stagger = [0.0, 0.1, 0.2, 0.3, 0.4, 0.3, 0.2, 0.1];
    final grow = [for (final s in stagger) easeOut(seg(m, s, s + 0.55))];
    final g = buildGlyph(kQueen, px: b.sq * b.dpr, black: black, grow: grow);
    drawPiece(canvas, kQueen, black, at, b.sq, b.dpr, glyph: g);
  }
}
