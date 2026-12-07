// "Overhead": a concept world for tessera_chess. The board is seen the way
// a camera fixed above a real set sees it: pieces are plan-view stone
// objects lit by one sun, each casting its own shadow, and every effect is
// made of light (lift, eclipse, the sun turning) instead of distortion.
//
// Renders review PNGs; skipped unless TESSERA_CONCEPT_DIR is set:
//
//   TESSERA_CONCEPT_DIR=/tmp/overhead flutter test test/concepts/overhead_concept_test.dart
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'overhead_models.dart';
import 'overhead_render.dart';

final String? _out = Platform.environment['TESSERA_CONCEPT_DIR'];

const double _dpr = 2;
const ui.Color _page = ui.Color(0xFF151513);

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';

Future<ui.Image> _decode(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

Future<void> _save(ui.Image image, String name) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

final class SpriteImage {
  SpriteImage(this.image, this.ox, this.oy, this.px);
  final ui.Image image;
  final double ox, oy;
  final int px;
}

/// What the package would hold per size bucket: twelve pieces (fourteen
/// with the knights facing both ways) and six cast shadows, in one texture.
final class OverheadAtlas {
  final Map<String, SpriteImage> _cache = {};
  final Map<String, HeightGrid> _grids = {};

  /// Level of detail: below ~60 px the rook keeps four crenels, the queen
  /// six beads and the king's cross grows, so each still reads.
  static PlanPiece model(int kind, int px) {
    final small = px < 60;
    return switch (kind) {
      TesseraPiece.pawn => PawnPlan(),
      TesseraPiece.knight => KnightPlan(),
      TesseraPiece.bishop => BishopPlan(),
      TesseraPiece.rook => RookPlan(crenels: small ? 4 : 6),
      TesseraPiece.queen => QueenPlan(beads: small ? 6 : 8),
      _ => KingPlan(crossScale: small ? 1.22 : 1.0),
    };
  }

  HeightGrid _grid(int kind, int px, bool flip, int ss) {
    final key = '$kind/$px/$flip/$ss';
    return _grids[key] ??= HeightGrid(model(kind, px), n: px * ss, flip: flip);
  }

  Future<SpriteImage> piece(int code, int px, Sun sun) async {
    final kind = TesseraPiece.kindOf(code);
    final black = TesseraPiece.isBlack(code);
    final flip = black && kind == TesseraPiece.knight;
    final key = 'p$code/$px/${sun.key}';
    final hit = _cache[key];
    if (hit != null) return hit;
    final ss = px < 80 ? 4 : 3;
    final s = renderPiece(
      model(kind, px),
      black ? blackStone : whiteMarble,
      sun,
      px: px,
      flip: flip,
      ss: ss,
      grid: _grid(kind, px, flip, ss),
    );
    final img = SpriteImage(await _decode(s.rgba, s.w, s.h), s.ox, s.oy, px);
    return _cache[key] = img;
  }

  Future<SpriteImage> shadow(int code, int px, Sun sun) async {
    final kind = TesseraPiece.kindOf(code);
    final flip = TesseraPiece.isBlack(code) && kind == TesseraPiece.knight;
    final key = 's$kind/$flip/$px/${sun.key}';
    final hit = _cache[key];
    if (hit != null) return hit;
    final s = renderShadow(
      model(kind, px),
      sun,
      px: px,
      flip: flip,
      grid: _grid(kind, px, flip, 2),
    );
    final img = SpriteImage(await _decode(s.rgba, s.w, s.h), s.ox, s.oy, px);
    return _cache[key] = img;
  }

  /// The mated king lying on the board (only ever seen at game end).
  Future<(SpriteImage, SpriteImage)> fallenKing(
    bool black,
    int px,
    Sun bake,
    Sun cast,
    double tilt,
    double dx,
    double dy,
  ) async {
    final key =
        'fallen$black/$px/${tilt.toStringAsFixed(3)}/${bake.key}/${cast.key}';
    final king = KingPlan();
    const half = 1.15;
    final grid = HeightGrid.fromSampler(
      tiltedSampler(king, tilt, dx, dy),
      n: (px * 2 * half).round() * 2,
      half: half,
    );
    final s = renderPiece(
      king,
      black ? blackStone : whiteMarble,
      bake,
      px: px,
      ss: 2,
      grid: grid,
    );
    final sh = renderShadow(king, cast, px: px, grid: grid, footOverride: 1.0);
    final a = SpriteImage(await _decode(s.rgba, s.w, s.h), s.ox, s.oy, px);
    final b = SpriteImage(await _decode(sh.rgba, sh.w, sh.h), sh.ox, sh.oy, px);
    _cache['$key/p'] = a;
    _cache['$key/s'] = b;
    return (a, b);
  }
}

/// A piece in a scene, in square units from the board's top-left corner.
final class Placed {
  Placed(
    this.code,
    this.x,
    this.y, {
    this.z = 0,
    this.alpha = 1,
    this.shade = 0,
    this.shadowAlpha = 1,
  });
  final int code;
  double x, y;

  /// Height above the board in squares (lifted pieces).
  double z;

  /// Height used for the shadow when it should not follow the piece (a
  /// captured piece's shadow stays on the stone after the piece is gone).
  double? shadowZ;
  double alpha;

  /// 0..1: how much of the sun this piece has lost (eclipsed).
  double shade;
  double shadowAlpha;

  /// A pre-rendered sprite to use instead of the atlas (the fallen king).
  SpriteImage? sprite;
  SpriteImage? shadowSprite;
}

/// Places of the pieces of [fen], white at the bottom.
List<Placed> placesOf(String fen) {
  final pos = TesseraPosition.fromFen(fen);
  return [
    for (var sq = 0; sq < 64; sq++)
      if (pos[sq] != TesseraPiece.none)
        Placed(
          pos[sq],
          TesseraSquare.file(sq) + 0.5,
          7 - TesseraSquare.rank(sq) + 0.5,
        ),
  ];
}

ui.Offset sqCenter(String name) {
  final s = TesseraSquare.parse(name)!;
  return ui.Offset(
    TesseraSquare.file(s) + 0.5,
    7 - TesseraSquare.rank(s) + 0.5,
  );
}

/// Distance from the camera, in squares: lifted pieces grow toward it.
const double _camera = 5.0;

ui.ColorFilter _modulate(
  double k,
  double alpha, {
  Rgb grade = const Rgb(1, 1, 1),
}) => ui.ColorFilter.matrix(<double>[
  k * grade.r, 0, 0, 0, 0, //
  0, k * grade.g, 0, 0, 0,
  0, 0, k * grade.b, 0, 0,
  0, 0, 0, alpha, 0,
]);

final class Marks {
  const Marks({
    this.from,
    this.to,
    this.printRadius = 0.3,
    this.printAlpha = 1,
    this.check,
    this.checkFrom,
    this.checkAlpha = 1,
    this.dusk = 0,
  });
  final ui.Offset? from, to;
  final double printRadius;
  final double printAlpha;
  final ui.Offset? check;

  /// Where the check comes from: the shade enters the king's square from
  /// that side.
  final ui.Offset? checkFrom;
  final double checkAlpha;

  /// 0..1: how far the evening shade has crept across the board.
  final double dusk;
}

/// Paints a scene: surface, marks, shadows, pieces, lifted things on top.
Future<void> paintScene(
  ui.Canvas canvas,
  OverheadAtlas atlas, {
  required ui.Rect rect,
  required ui.Image surface,
  required List<Placed> pieces,
  required Sun bake,
  Sun? cast,
  Marks marks = const Marks(),
  Rgb grade = const Rgb(1, 1, 1),
}) async {
  cast ??= bake;
  final sq = rect.width / 8;
  final px = (sq * _dpr).round();
  final gradeFilter = _modulate(1, 1, grade: grade);
  canvas.drawImageRect(
    surface,
    ui.Rect.fromLTWH(0, 0, surface.width.toDouble(), surface.height.toDouble()),
    rect,
    ui.Paint()
      ..filterQuality = ui.FilterQuality.medium
      ..colorFilter = gradeFilter,
  );

  ui.Rect squareRect(ui.Offset c) =>
      ui.Rect.fromCenter(center: rect.topLeft + c * sq, width: sq, height: sq);

  // Last move: both squares catch a step more light; the square the piece
  // left keeps a clean print of its foot, like stone a piece stood on.
  if (marks.from != null && marks.to != null) {
    final wash = ui.Paint()..color = const ui.Color(0x17FFF8EA);
    canvas.drawRect(squareRect(marks.from!), wash);
    canvas.drawRect(squareRect(marks.to!), wash);
    final c = rect.topLeft + marks.from! * sq;
    final r = marks.printRadius * sq;
    canvas.drawCircle(
      c,
      r,
      ui.Paint()
        ..color = ui.Color.fromRGBO(255, 246, 228, 0.13 * marks.printAlpha),
    );
    canvas.drawCircle(
      c,
      r - sq * 0.012,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = math.max(0.75, sq * 0.022)
        ..color = ui.Color.fromRGBO(255, 248, 232, 0.30 * marks.printAlpha)
        ..maskFilter = ui.MaskFilter.blur(
          ui.BlurStyle.normal,
          math.max(0.3, sq * 0.006),
        ),
    );
  }
  // Check: the king's square falls into shade (the attacker's shadow
  // stays on it), cool and directional, not a red stain.
  if (marks.check != null) {
    final r = squareRect(marks.check!);
    var dir = const ui.Offset(-0.7071, -0.7071);
    if (marks.checkFrom != null) {
      final d = marks.checkFrom! - marks.check!;
      dir = d / d.distance;
    }
    final c = r.center;
    final shade =
        ui.Paint()
          ..shader = ui
              .Gradient.linear(c + dir * (sq * 0.5), c - dir * (sq * 0.5), [
            ui.Color.fromRGBO(8, 12, 13, 0.62 * marks.checkAlpha),
            ui.Color.fromRGBO(8, 12, 13, 0.40 * marks.checkAlpha),
          ]);
    canvas.drawRect(r, shade);
  }

  final grounded = pieces.where((p) => p.z <= 0.0001).toList();
  final lifted =
      pieces.where((p) => p.z > 0.0001).toList()
        ..sort((a, b) => a.z.compareTo(b.z));

  Future<void> drawShadow(Placed p) async {
    final s = p.shadowSprite ?? await atlas.shadow(p.code, px, cast!);
    final z = p.shadowZ ?? p.z;
    final off = z * cast!.cotE;
    final cx = p.x - cast.lx * off, cy = p.y - cast.ly * off;
    final dst = ui.Rect.fromLTWH(
      rect.left + cx * sq - s.ox / _dpr,
      rect.top + cy * sq - s.oy / _dpr,
      s.image.width / _dpr,
      s.image.height / _dpr,
    );
    final lift = clamp01(z / 0.5);
    final paint =
        ui.Paint()
          ..filterQuality = ui.FilterQuality.medium
          ..colorFilter = _modulate(1, p.shadowAlpha * (1 - 0.45 * lift));
    if (z > 0.0001) {
      final sigma = sq * (0.012 + 0.07 * lift);
      paint.imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    }
    canvas.drawImageRect(
      s.image,
      ui.Rect.fromLTWH(
        0,
        0,
        s.image.width.toDouble(),
        s.image.height.toDouble(),
      ),
      dst,
      paint,
    );
  }

  Future<void> drawPiece(Placed p) async {
    final s = p.sprite ?? await atlas.piece(p.code, px, bake);
    final scale = 1 / (1 - p.z / _camera);
    final w = s.image.width / _dpr * scale, h = s.image.height / _dpr * scale;
    final c = rect.topLeft + ui.Offset(p.x, p.y) * sq;
    final dst = ui.Rect.fromLTWH(
      c.dx - s.ox / _dpr * scale,
      c.dy - s.oy / _dpr * scale,
      w,
      h,
    );
    final fall = pieceFalloff(p.x / 8, p.y / 8, bake);
    // In shade a piece keeps only the sky's share of its light.
    final shadeK = 1 - 0.58 * p.shade;
    canvas.drawImageRect(
      s.image,
      ui.Rect.fromLTWH(
        0,
        0,
        s.image.width.toDouble(),
        s.image.height.toDouble(),
      ),
      dst,
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..colorFilter = _modulate(fall * shadeK, p.alpha, grade: grade),
    );
  }

  for (final p in grounded) {
    if (p.shadowAlpha > 0) await drawShadow(p);
  }
  for (final p in grounded) {
    if (p.alpha > 0) await drawPiece(p);
  }
  for (final p in lifted) {
    if (p.shadowAlpha > 0) await drawShadow(p);
    if (p.alpha > 0) await drawPiece(p);
  }

  // Evening: the shadow of the window frame creeps over the board from the
  // side away from the sun. A soft edge, cast on everything.
  if (marks.dusk > 0) {
    final dir = ui.Offset(-bake.lx, -bake.ly); // toward the shade side
    final c = rect.center;
    final reach = rect.width * 0.75;
    final edge = c + dir * (reach * (1 - 2 * marks.dusk));
    final soft = sq * 0.9;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          edge - dir * soft,
          edge + dir * soft,
          const [ui.Color(0x00090C0D), ui.Color(0x80090C0D)],
        ),
    );
    canvas.restore();
  }
}

Future<ui.Image> _surface(
  Map<String, ui.Image> cache,
  int side,
  Sun sun,
  double radius,
) async {
  final key = '$side/$radius/${sun.key}';
  final hit = cache[key];
  if (hit != null) return hit;
  return cache[key] = await _decode(
    renderBoard(side, sun, radius: radius),
    side,
    side,
  );
}

Future<ui.Image> _record(
  double w,
  double h,
  Future<void> Function(ui.Canvas c) draw,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(_dpr);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = _page);
  await draw(canvas);
  final pic = recorder.endRecording();
  return pic.toImage((w * _dpr).round(), (h * _dpr).round());
}

double _ease(double t) =>
    t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;

double _angleLerp(double a, double b, double t) {
  var d = (b - a) % (2 * math.pi);
  if (d > math.pi) d -= 2 * math.pi;
  if (d < -math.pi) d += 2 * math.pi;
  return a + d * t;
}

void main() {
  test('overhead concept renders', skip: _out == null, () async {
    Directory(_out!).createSync(recursive: true);
    final atlas = OverheadAtlas();
    final surfaces = <String, ui.Image>{};
    const sun = Sun();

    // 1. The board.
    {
      const side = 520.0, margin = 28.0;
      final surface = await _surface(
        surfaces,
        (side * _dpr).round(),
        sun,
        7 * _dpr,
      );
      final img = await _record(side + margin * 2, side + margin * 2, (
        c,
      ) async {
        await paintScene(
          c,
          atlas,
          rect: const ui.Rect.fromLTWH(margin, margin, side, side),
          surface: surface,
          pieces: placesOf(_middlegame),
          bake: sun,
          marks: Marks(
            from: sqCenter('c1'),
            to: sqCenter('d2'),
            printRadius: 0.296,
          ),
        );
      });
      await _save(img, 'board');
    }

    // 2. All twelve pieces on a strip of the slab.
    {
      const cell = 104.0, margin = 28.0;
      final surface = await _surface(
        surfaces,
        (cell * 8 * _dpr).round(),
        sun,
        0,
      );
      final img = await _record(cell * 6 + margin * 2, cell * 2 + margin * 2, (
        c,
      ) async {
        c.save();
        c.clipRRect(
          ui.RRect.fromRectAndRadius(
            const ui.Rect.fromLTWH(margin, margin, cell * 6, cell * 2),
            const ui.Radius.circular(7),
          ),
        );
        // Rows 3-4 of a full slab, so squares alternate like a board.
        final board = const ui.Rect.fromLTWH(
          margin - cell,
          margin - cell * 3,
          cell * 8,
          cell * 8,
        );
        final kinds = [
          TesseraPiece.king,
          TesseraPiece.queen,
          TesseraPiece.rook,
          TesseraPiece.bishop,
          TesseraPiece.knight,
          TesseraPiece.pawn,
        ];
        await paintScene(
          c,
          atlas,
          rect: board,
          surface: surface,
          pieces: [
            for (var i = 0; i < 6; i++) ...[
              Placed(TesseraPiece.make(kinds[i], black: false), i + 1.5, 4.5),
              Placed(TesseraPiece.make(kinds[i], black: true), i + 1.5, 3.5),
            ],
          ],
          bake: sun,
        );
        c.restore();
      });
      await _save(img, 'pieces');
    }

    // 3. Feed cards: 176 and 120 px boards.
    {
      const margin = 24.0, gap = 28.0;
      final img = await _record(
        margin * 2 + 176 + gap + 120,
        margin * 2 + 176,
        (c) async {
          var x = margin;
          for (final side in const [176.0, 120.0]) {
            final surface = await _surface(
              surfaces,
              (side * _dpr).round(),
              sun,
              4 * _dpr,
            );
            await paintScene(
              c,
              atlas,
              rect: ui.Rect.fromLTWH(x, margin, side, side),
              surface: surface,
              pieces: placesOf(_middlegame),
              bake: sun,
              marks: Marks(
                from: sqCenter('c1'),
                to: sqCenter('d2'),
                printRadius: 0.296,
              ),
            );
            x += side + gap;
          }
        },
      );
      await _save(img, 'small');
    }

    // 4. Effects, four frames each (t = 0, 0.35, 0.7, 1.0).
    {
      const sqL = 60.0; // logical px per square in the frames
      const win = 4; // squares per frame side
      const frame = sqL * win;
      const margin = 24.0, gap = 14.0, rowGap = 22.0;
      const ts = [0.0, 0.35, 0.7, 1.0];
      final surface = await _surface(
        surfaces,
        (sqL * 8 * _dpr).round(),
        sun,
        0,
      );

      // Each row: a window origin (file, row of the top-left square) and a
      // frame builder.
      final rows =
          <(int, int, Future<void> Function(ui.Canvas, ui.Rect, double))>[];

      // Move: the knight lifts off c3, its shadow detaches and trails, it
      // lands on b5 and the shadow closes back under its foot.
      {
        const fen =
            'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
        final a = sqCenter('c3'), b = sqCenter('b5');
        rows.add((
          0,
          2,
          (c, board, t) async {
            final pieces = placesOf(fen);
            final n = pieces.firstWhere((p) => p.x == a.dx && p.y == a.dy);
            final e = _ease(t);
            n.x = a.dx + (b.dx - a.dx) * e;
            n.y = a.dy + (b.dy - a.dy) * e;
            n.z = 0.5 * math.sin(math.pi * t);
            await paintScene(
              c,
              atlas,
              rect: board,
              surface: surface,
              pieces: pieces,
              bake: sun,
              marks:
                  t == 0
                      ? Marks(
                        from: sqCenter('c1'),
                        to: sqCenter('d2'),
                        printRadius: 0.296,
                      )
                      : Marks(
                        from: a,
                        to: b,
                        printRadius: 0.298,
                        printAlpha: clamp01(t / 0.2),
                      ),
            );
          },
        ));
      }

      // Capture: the knight's shadow sweeps across the pawn on d5 (an
      // eclipse), the pawn is lifted away beneath it, and the pawn's shadow
      // stays on the stone a moment, a shadow with nothing standing in it,
      // before it thins out. The knight settles into the space.
      {
        const fen =
            'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
        final a = sqCenter('c3'), b = sqCenter('d5');
        rows.add((
          1,
          2,
          (c, board, t) async {
            final pieces = placesOf(fen);
            final n = pieces.firstWhere((p) => p.x == a.dx && p.y == a.dy);
            final v = pieces.firstWhere((p) => p.x == b.dx && p.y == b.dy);
            final travel = _ease(clamp01(t / 0.6));
            n.x = a.dx + (b.dx - a.dx) * travel;
            n.y = a.dy + (b.dy - a.dy) * travel;
            n.z = 0.6 * smoothstep(0, 0.3, t) * (1 - smoothstep(0.74, 1.0, t));
            // Eclipse: how much of the attacker's shadow covers the victim.
            final off = n.z * sun.cotE;
            final sx = n.x - sun.lx * off, sy = n.y - sun.ly * off;
            final dist = math.sqrt(
              (sx - b.dx) * (sx - b.dx) + (sy - b.dy) * (sy - b.dy),
            );
            v.shade = clamp01(1 - (dist - 0.1) / 0.5);
            // Lifted out from under the knight, below it the whole time.
            final lv = clamp01((t - 0.40) / 0.2);
            v.z = 0.42 * lv;
            v.alpha = 1 - lv;
            v.shadowZ = 0;
            v.shadowAlpha = 1 - smoothstep(0.62, 0.96, t);
            await paintScene(
              c,
              atlas,
              rect: board,
              surface: surface,
              pieces: [
                for (final p in pieces)
                  if (!(identical(p, v) &&
                      v.alpha <= 0.001 &&
                      v.shadowAlpha <= 0.001))
                    p,
              ],
              bake: sun,
              marks:
                  t == 0
                      ? Marks(
                        from: sqCenter('c1'),
                        to: sqCenter('d2'),
                        printRadius: 0.296,
                      )
                      : Marks(
                        from: a,
                        to: b,
                        printRadius: 0.298,
                        printAlpha: clamp01(t / 0.2),
                      ),
            );
          },
        ));
      }

      // Check: the sun swings round behind the bishop and drops until its
      // shadow runs the length of the diagonal and covers the king. Then
      // it returns, and the king's square stays in shade.
      {
        const fen =
            'rnbqkbnr/ppp2ppp/3p4/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 1 3';
        final att = sqCenter('b5'), king = sqCenter('e8');
        final toward = math.atan2(att.dy - king.dy, att.dx - king.dx);
        final dist = (att - king).distance - 0.25;
        final lowE = math.atan(BishopPlan().top / dist);
        rows.add((
          1,
          0,
          (c, board, t) async {
            final pieces = placesOf(fen);
            final swing = t <= 0.7 ? smoothstep(0, 0.7, t) : 0.0;
            final castSun = sun.copyWith(
              azimuth: _angleLerp(sun.azimuth, toward, swing),
              elevation: mix(sun.elevation, lowE, swing),
              color: Rgb(
                1.0,
                mix(sun.color.g, 0.86, swing),
                mix(sun.color.b, 0.68, swing),
              ),
            );
            final k = pieces.firstWhere(
              (p) => p.x == king.dx && p.y == king.dy,
            );
            k.shade = t >= 0.7 && t < 1 ? 0.9 : (t >= 1 ? 0.35 : 0.0);
            await paintScene(
              c,
              atlas,
              rect: board,
              surface: surface,
              pieces: pieces,
              bake: sun,
              cast: castSun,
              marks: Marks(
                from: sqCenter('f1'),
                to: att,
                printRadius: 0.298,
                check: t >= 1 ? king : null,
                checkFrom: att,
              ),
            );
          },
        ));
      }

      // Mate: evening. The sun sinks, every shadow stretches, the shade of
      // the window frame creeps over the board, and the mated king topples:
      // the one time a piece is ever seen side-on.
      {
        const fen =
            'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';
        final king = sqCenter('e1');
        const dx = 0.70710678, dy = -0.70710678; // falls toward f2
        rows.add((
          4,
          4,
          (c, board, t) async {
            final pieces = placesOf(fen);
            final set = smoothstep(0, 1, t);
            final dusk = sun.copyWith(
              elevation: mix(sun.elevation, 0.42, set),
              color: Rgb(
                1.0,
                mix(sun.color.g, 0.80, set),
                mix(sun.color.b, 0.60, set),
              ),
            );
            final k = pieces.firstWhere(
              (p) => p.x == king.dx && p.y == king.dy,
            );
            final tilt = math.pi / 2 * smoothstep(0.1, 0.62, t);
            if (tilt > 0.001) {
              final (sprite, shadow) = await atlas.fallenKing(
                false,
                (sqL * _dpr).round(),
                sun,
                dusk,
                math.min(tilt, math.pi / 2 - 0.035),
                dx,
                dy,
              );
              k.sprite = sprite;
              k.shadowSprite = shadow;
            }
            await paintScene(
              c,
              atlas,
              rect: board,
              surface: surface,
              pieces: pieces,
              bake: sun,
              cast: dusk,
              marks: Marks(
                from: sqCenter('d8'),
                to: sqCenter('h4'),
                printRadius: 0.35,
                check: t < 0.2 ? king : null,
                checkFrom: sqCenter('h4'),
                dusk: 0.62 * set,
              ),
            );
          },
        ));
      }

      final h = margin * 2 + rows.length * frame + (rows.length - 1) * rowGap;
      final w = margin * 2 + ts.length * frame + (ts.length - 1) * gap;
      final img = await _record(w, h, (c) async {
        for (var r = 0; r < rows.length; r++) {
          final (fx, fy, build) = rows[r];
          for (var i = 0; i < ts.length; i++) {
            final cell = ui.Rect.fromLTWH(
              margin + i * (frame + gap),
              margin + r * (frame + rowGap),
              frame,
              frame,
            );
            c.save();
            c.clipRRect(
              ui.RRect.fromRectAndRadius(cell, const ui.Radius.circular(6)),
            );
            final board = ui.Rect.fromLTWH(
              cell.left - fx * sqL,
              cell.top - fy * sqL,
              sqL * 8,
              sqL * 8,
            );
            await build(c, board, ts[i]);
            c.restore();
          }
        }
      });
      await _save(img, 'effects');
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
