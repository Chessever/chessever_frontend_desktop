// Renders the Kirigami concept (pieces, board, effects) to PNG files for
// review. Skipped unless TESSERA_CONCEPT_DIR is set:
//
//   TESSERA_CONCEPT_DIR=/tmp/kirigami flutter test test/concepts/kirigami_concept_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'kirigami_art.dart';

final String? _out = Platform.environment['TESSERA_CONCEPT_DIR'];

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
const _greekGift =
    'r1bq1rk1/pp2bppB/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QK2R b KQ - 0 10';
const _promotion = '6k1/4P3/8/8/8/8/5PPP/6K1 w - - 0 1';

const _page = ui.Color(0xFF17110E);

int _sq(String name) => TesseraSquare.parse(name)!;

ui.Rect _rect(int s, double sq) => ui.Rect.fromLTWH(
  TesseraSquare.file(s) * sq,
  (7 - TesseraSquare.rank(s)) * sq,
  sq,
  sq,
);

bool _light(int s) => (TesseraSquare.file(s) + TesseraSquare.rank(s)).isOdd;

/// How one piece is drawn this frame.
class _Pose {
  const _Pose({
    this.scale = 1,
    this.lift = 0,
    this.crownLift = 0,
    this.crownRot = 0,
    this.fold,
    this.flatten = 0,
    this.opacity = 1,
    this.spin = 0,
  });
  final double scale;
  final double lift;
  final double crownLift;
  final double crownRot;
  final double? fold;
  final double flatten;
  final double opacity;
  final double spin;
}

void _piece(
  ui.Canvas c,
  int code,
  ui.Offset center,
  double sq,
  double dpr, [
  _Pose pose = const _Pose(),
]) {
  final piece = kPieces[TesseraPiece.kindOf(code) - 1];
  final black = TesseraPiece.isBlack(code);
  final px = sq * dpr; // the atlas bucket: effects never re-rasterize
  final layer = pose.opacity < 1;
  if (layer) {
    c.saveLayer(
      null,
      ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, pose.opacity),
    );
  }
  c.save();
  c.translate(center.dx, center.dy);
  c.rotate(pose.spin);
  c.scale(pose.scale);
  c.translate(-sq / 2, -sq / 2);
  c.scale(sq / 100);
  if (pose.flatten > 0) {
    // Tipping over backwards onto the paper: squash toward the base line.
    c.translate(0, 89);
    c.scale(1, 1 - 0.7 * pose.flatten);
    c.translate(0, -89);
  }
  if (pose.fold != null) {
    kPaintPieceFolded(c, piece, black, px, pose.fold!);
  } else {
    kPaintPiece(
      c,
      piece,
      black,
      px,
      lift: pose.lift,
      crownLift: pose.crownLift,
      crownRot: pose.crownRot,
    );
  }
  c.restore();
  if (layer) c.restore();
}

/// A full board at square size [sq], origin at the canvas origin.
void _board(
  ui.Canvas c,
  TesseraPosition pos,
  double sq,
  double dpr, {
  Map<int, double> dogEars = const {},
  Map<int, double> scars = const {},
  Map<int, _Pose> poses = const {},
  Set<int> hide = const {},
  int? pressed,
  double pressDepth = 0,
  void Function(ui.Canvas c)? over,
  double radius = 3,
}) {
  final bounds = ui.Rect.fromLTWH(0, 0, sq * 8, sq * 8);
  c.save();
  c.clipRRect(ui.RRect.fromRectAndRadius(bounds, ui.Radius.circular(radius)));
  kPaintBoardSurface(c, sq, dpr);
  if (pressed != null) {
    kPaintCutTile(c, _rect(pressed, sq), _light(pressed), pressDepth, dpr);
  }
  for (final MapEntry(:key, :value) in scars.entries) {
    kPaintCreaseScar(c, _rect(key, sq), value, dpr);
  }
  for (final MapEntry(:key, :value) in dogEars.entries) {
    kPaintDogEar(c, _rect(key, sq), _light(key), value, dpr);
  }
  // Top rank first so a lower piece stands in front of the shadow above it.
  for (var rank = 7; rank >= 0; rank--) {
    for (var file = 0; file < 8; file++) {
      final s = TesseraSquare.at(file, rank);
      final code = pos[s];
      if (code == 0 || hide.contains(s)) continue;
      _piece(c, code, _rect(s, sq).center, sq, dpr, poses[s] ?? const _Pose());
    }
  }
  over?.call(c);
  c.restore();
}

Future<ui.Image> _render(
  double w,
  double h,
  double dpr,
  void Function(ui.Canvas c) draw,
) async {
  final recorder = ui.PictureRecorder();
  final c = ui.Canvas(recorder)..scale(dpr);
  c.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = _page);
  draw(c);
  final picture = recorder.endRecording();
  final image = await picture.toImage((w * dpr).round(), (h * dpr).round());
  picture.dispose();
  return image;
}

Future<void> _save(ui.Image image, String name) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

// ------------------------------------------------------------- effects

/// One effect: the position it starts from, the 4 x 3 window it is framed
/// in (files f0.., top rank), and what each frame looks like.
class _Effect {
  const _Effect(this.fen, this.file0, this.rankTop, this.frame);
  final String fen;
  final int file0;
  final int rankTop;
  final void Function(
    ui.Canvas c,
    TesseraPosition pos,
    double sq,
    double dpr,
    double t,
  )
  frame;
}

ui.Offset _center(String name, double sq) => _rect(_sq(name), sq).center;

double _airborne(double t, double up, double down) =>
    kSmooth(0, up, t) * (1 - kSmooth(down, 1, t));

final _effects = <_Effect>[
  // Move: the bishop lifts (its stack parts, its shadow stretches), glides,
  // and sets down. The squares it leaves and reaches get their corners
  // turned; the previous move's corners fold back flat and leave a crease.
  _Effect(_middlegame, 2, 2, (c, pos, sq, dpr, t) {
    final h = _airborne(t, .2, .8);
    final p = kSmooth(.05, .9, t);
    final at = ui.Offset.lerp(_center('f1', sq), _center('d3', sq), p)!;
    final settle = 1 - kSmooth(0, .3, t);
    _board(
      c,
      pos,
      sq,
      dpr,
      dogEars: {
        _sq('c1'): settle,
        _sq('d2'): settle,
        _sq('f1'): kSmooth(.06, .32, t),
        _sq('d3'): kSmooth(.8, 1, t),
      },
      scars: {_sq('c1'): kSmooth(.12, .3, t), _sq('d2'): kSmooth(.12, .3, t)},
      hide: {_sq('f1')},
      over:
          (c) => _piece(
            c,
            TesseraPiece.bishop,
            at,
            sq,
            dpr,
            _Pose(scale: 1 + .07 * h, lift: h),
          ),
    );
  }),
  // Capture: the knight hops in; the pawn folds shut on its crease (its
  // plain reverse turns up), tips flat and slides off the square.
  _Effect(_middlegame, 1, 4, (c, pos, sq, dpr, t) {
    final h = _airborne(t, .16, .84);
    final p = kSmooth(.08, .9, t);
    final from = _center('c3', sq);
    final to = _center('d5', sq);
    final at =
        ui.Offset.lerp(from, to, p)! +
        ui.Offset(0, -math.sin(p * math.pi) * sq * .22);
    final fold = kSmooth(.03, .38, t);
    final fall = kSmooth(.38, .8, t);
    final slide = const ui.Offset(1.05, -.12) * sq * (fall * fall);
    _board(
      c,
      pos,
      sq,
      dpr,
      dogEars: {_sq('c3'): kSmooth(.05, .3, t), _sq('d5'): kSmooth(.84, 1, t)},
      hide: {_sq('c3'), _sq('d5')},
      over: (c) {
        if (t < .86) {
          _piece(
            c,
            TesseraPiece.pawn | TesseraPiece.blackBit,
            to + slide,
            sq,
            dpr,
            _Pose(
              fold: fold,
              flatten: fall * .45,
              spin: fall * .5,
              opacity: 1 - kSmooth(.62, .86, t),
            ),
          );
        }
        _piece(
          c,
          TesseraPiece.knight,
          at,
          sq,
          dpr,
          _Pose(scale: 1 + .08 * h, lift: h),
        );
      },
    );
  }),
  // Check: the king's tile is pressed into the card and its crown layer
  // lifts off the body, flutters, and stays raised while the check lasts.
  _Effect(_greekGift, 4, 7, (c, pos, sq, dpr, t) {
    final lift = kSmooth(0, .12, t) - .55 * kSmooth(.12, 1, t);
    final rot = -.30 * math.sin(6.72 * t) * (1 - t);
    _board(
      c,
      pos,
      sq,
      dpr,
      dogEars: {_sq('h7'): 1},
      pressed: _sq('g8'),
      // The flaps spring up past their rest angle and settle.
      pressDepth:
          .6 * kSmooth(0, .22, t) +
          .32 * math.sin(math.pi * kSmooth(0, .55, t)),
      poses: {_sq('g8'): _Pose(crownLift: lift, crownRot: rot)},
    );
  }),
  // Promotion: the pawn steps up, folds shut, and opens again as a queen.
  _Effect(_promotion, 3, 7, (c, pos, sq, dpr, t) {
    final h = _airborne(t, .06, .22);
    final p = kEaseInOut(t / .24);
    final at = ui.Offset.lerp(_center('e7', sq), _center('e8', sq), p)!;
    final shut = kSmooth(.22, .45, t);
    final open = 1 - kSmooth(.47, .88, t);
    _board(
      c,
      pos,
      sq,
      dpr,
      dogEars: {_sq('e7'): kSmooth(.02, .2, t), _sq('e8'): kSmooth(.86, 1, t)},
      hide: {_sq('e7')},
      over:
          (c) =>
              t < .46
                  ? _piece(
                    c,
                    TesseraPiece.pawn,
                    at,
                    sq,
                    dpr,
                    shut > 0
                        ? _Pose(fold: shut)
                        : _Pose(scale: 1 + .07 * h, lift: h),
                  )
                  : _piece(
                    c,
                    TesseraPiece.queen,
                    at,
                    sq,
                    dpr,
                    open > 0 ? _Pose(fold: open) : const _Pose(),
                  ),
    );
  }),
];

void main() {
  testWidgets('render kirigami concept', skip: _out == null, (tester) async {
    await tester.runAsync(() async {
      Directory(_out!).createSync(recursive: true);
      const dpr = 2.0;

      // 1. The full board, last move c1-d2; the move before it (Nb8-c6)
      // has folded back flat and left its creases.
      const side = 520.0;
      const margin = 28.0;
      await _save(
        await _render(side + margin * 2, side + margin * 2, dpr, (c) {
          c.translate(margin, margin);
          _board(
            c,
            TesseraPosition.fromFen(_middlegame),
            side / 8,
            dpr,
            dogEars: {_sq('c1'): 1, _sq('d2'): 1},
            scars: {_sq('b8'): .9, _sq('c6'): .9},
            radius: 4,
          );
        }),
        'board',
      );

      // 2. All twelve pieces, each standing on a tile, light and dark.
      const cell = 120.0;
      const gap = 24.0;
      await _save(
        await _render(cell * 6 + gap * 2, cell * 2 + gap * 2, dpr, (c) {
          c.translate(gap, gap);
          for (var row = 0; row < 2; row++) {
            for (var kind = 0; kind < 6; kind++) {
              final r = ui.Rect.fromLTWH(kind * cell, row * cell, cell, cell);
              final light = (kind + row).isEven;
              c.save();
              c.clipRect(r);
              c.translate(r.left, r.top);
              // One tile from the board paper, scaled up to the cell.
              final tile = TesseraSquare.at(light ? 1 : 0, 0);
              c.translate(-_rect(tile, cell).left, -_rect(tile, cell).top);
              kPaintBoardSurface(c, cell, dpr, seed: 3 + kind + row * 6);
              c.restore();
              _piece(
                c,
                TesseraPiece.make(kind + 1, black: row == 1),
                r.center,
                cell,
                dpr,
              );
            }
          }
        }),
        'pieces',
      );

      // 3. Feed cards: 176 and 120 px boards at 2x, then the same boards
      // rasterized at 1x and pixel-doubled (the smallest level of detail).
      final pos = TesseraPosition.fromFen(_middlegame);
      Future<ui.Image> card(double side, double d) =>
          _render(side, side, d, (c) {
            _board(
              c,
              pos,
              side / 8,
              d,
              dogEars: {_sq('c1'): 1, _sq('d2'): 1},
              radius: 3,
            );
          });
      final low176 = await card(176, 1);
      final low120 = await card(120, 1);
      const g = 24.0;
      await _save(
        await _render(g * 5 + 176 * 2 + 120 * 2, 176 + g * 2, dpr, (c) {
          var x = g;
          for (final side in [176.0, 120.0]) {
            c.save();
            c.translate(x, g);
            _board(
              c,
              pos,
              side / 8,
              dpr,
              dogEars: {_sq('c1'): 1, _sq('d2'): 1},
              radius: 3,
            );
            c.restore();
            x += side + g;
          }
          for (final img in [low176, low120]) {
            final w = img.width.toDouble();
            c.drawImageRect(
              img,
              ui.Rect.fromLTWH(0, 0, w, w),
              ui.Rect.fromLTWH(x, g, w, w),
              ui.Paint()..filterQuality = ui.FilterQuality.none,
            );
            x += w + g;
          }
        }),
        'small',
      );

      // 4. Effects: one row per effect, frames at t = 0, .35, .7, 1.
      const fsq = 60.0;
      const fw = fsq * 4;
      const fh = fsq * 3;
      const fgap = 16.0;
      const times = [0.0, 0.35, 0.7, 1.0];
      await _save(
        await _render(
          gap * 2 + fw * 4 + fgap * 3,
          gap * 2 + fh * _effects.length + fgap * (_effects.length - 1),
          dpr,
          (c) {
            for (final (row, fx) in _effects.indexed) {
              final pos = TesseraPosition.fromFen(fx.fen);
              for (final (col, t) in times.indexed) {
                final frame = ui.Rect.fromLTWH(
                  gap + col * (fw + fgap),
                  gap + row * (fh + fgap),
                  fw,
                  fh,
                );
                c.save();
                c.clipRRect(
                  ui.RRect.fromRectAndRadius(
                    frame,
                    const ui.Radius.circular(3),
                  ),
                );
                c.translate(frame.left, frame.top);
                c.translate(-fx.file0 * fsq, -(7 - fx.rankTop) * fsq);
                fx.frame(c, pos, fsq, dpr, t);
                c.restore();
              }
            }
          },
        ),
        'effects',
      );
    });
  });
}
