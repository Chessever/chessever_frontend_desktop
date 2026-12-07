// Concept renders for the "Vectors" world: pieces whose shape is their
// movement, inked on a pencil-shaded drafting sheet that remembers the game.
// Skipped unless TESSERA_CONCEPT_DIR is set:
//
//   TESSERA_CONCEPT_DIR=/tmp/vectors flutter test test/concepts/vectors_concept_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'vectors_art.dart';
import 'vectors_scene.dart';

final String? _out = Platform.environment['TESSERA_CONCEPT_DIR'];
const double _dpr = 2;

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';
const _foolsMate =
    'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';
const _promotion = '3r2k1/1P3ppp/8/8/8/8/5PPP/6K1 w - - 0 1';

/// The plies before the middlegame, newest first: Bd2, ...O-O, e3, ...Nc6,
/// Nf3, ...Be7.
final List<Trail> _history = [
  Trail(sq('c1'), sq('d2'), 0),
  Trail(sq('e8'), sq('g8'), 1),
  Trail(sq('h8'), sq('f8'), 1),
  Trail(sq('e2'), sq('e3'), 2),
  Trail(sq('b8'), sq('c6'), 3),
  Trail(sq('g1'), sq('f3'), 4),
  Trail(sq('f8'), sq('e7'), 5),
];

bool _boardDark(int col, int row) => (col + row).isOdd;

Future<void> _write(
  double w,
  double h,
  String name,
  void Function(ui.Canvas c) draw,
) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec)..scale(_dpr);
  c.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = VPal.desk);
  draw(c);
  final picture = rec.endRecording();
  final image = await picture.toImage((w * _dpr).round(), (h * _dpr).round());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

final ui.Paint _blit = ui.Paint()..filterQuality = ui.FilterQuality.none;

void _drawImage(ui.Canvas c, ui.Image image, ui.Rect dst) => c.drawImageRect(
  image,
  ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
  dst,
  _blit,
);

/// The sheet's collar: an inked neatline whose strokes overshoot the corners
/// the way ruled drafting lines cross, a tick at every file and rank, and
/// coordinates in single-stroke template lettering.
void _drawCollar(ui.Canvas c, VBoard b) {
  final r = b.rect.inflate(3.5);
  final ink =
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..strokeCap = ui.StrokeCap.round
        ..color = VPal.ink.withValues(alpha: 0.82);
  const over = 7.0;
  c
    ..drawLine(
      ui.Offset(r.left - over, r.top),
      ui.Offset(r.right + over, r.top),
      ink,
    )
    ..drawLine(
      ui.Offset(r.left - over, r.bottom),
      ui.Offset(r.right + over, r.bottom),
      ink,
    )
    ..drawLine(
      ui.Offset(r.left, r.top - over),
      ui.Offset(r.left, r.bottom + over),
      ink,
    )
    ..drawLine(
      ui.Offset(r.right, r.top - over),
      ui.Offset(r.right, r.bottom + over),
      ink,
    );
  final tick = ink..strokeWidth = 0.8;
  for (var i = 1; i < 8; i++) {
    final x = b.rect.left + i * b.sq;
    final y = b.rect.top + i * b.sq;
    c
      ..drawLine(ui.Offset(x, r.top), ui.Offset(x, r.top - 3.5), tick)
      ..drawLine(ui.Offset(x, r.bottom), ui.Offset(x, r.bottom + 3.5), tick)
      ..drawLine(ui.Offset(r.left, y), ui.Offset(r.left - 3.5, y), tick)
      ..drawLine(ui.Offset(r.right, y), ui.Offset(r.right + 3.5, y), tick);
  }
  for (var f = 0; f < 8; f++) {
    drawLetter(
      c,
      'abcdefgh'[f],
      ui.Offset(b.rect.left + (f + 0.5) * b.sq, r.bottom + 11),
    );
  }
  for (var row = 0; row < 8; row++) {
    drawLetter(
      c,
      '${8 - row}',
      ui.Offset(r.left - 11, b.rect.top + (row + 0.5) * b.sq),
    );
  }
}

void main() {
  testWidgets('vectors concept renders', skip: _out == null, (tester) async {
    await tester.runAsync(() async {
      Directory(_out!).createSync(recursive: true);
      final tooth = await bakeTooth();
      final middle = TesseraPosition.fromFen(_middlegame);

      if (Platform.environment['VECTORS_VARIANTS'] != null) {
        const styles = [
          VStyle(
            w: 15,
            tip: 0.55,
            pawn: 'foot',
            king: 'asterisk',
            knight: 'gamma',
          ),
          VStyle(
            w: 15,
            tip: 0.55,
            pawn: 'foot',
            king: 'asterisk',
            knight: 'gammaSerif',
          ),
          VStyle(
            w: 13,
            tip: 0.7,
            pawn: 'foot',
            king: 'asterisk',
            knight: 'gamma',
          ),
          VStyle(
            w: 16.5,
            tip: 0.5,
            pawn: 'wedge',
            king: 'asterisk',
            knight: 'gamma',
          ),
        ];
        const big = 72.0;
        const tiny = 22.0;
        const pad = 16.0;
        const order = [kKing, kQueen, kRook, kBishop, kKnight, kPawn];
        final bigStrip = await bakeSheet(
          width: big * 12,
          height: big,
          dpr: _dpr,
          board: const ui.Rect.fromLTWH(0, 0, big * 12, big),
          cols: 12,
          rows: 1,
          dark: (col, row) => col.isOdd,
        );
        final tinyStrip = await bakeSheet(
          width: tiny * 12,
          height: tiny,
          dpr: _dpr,
          board: const ui.Rect.fromLTWH(0, 0, tiny * 12, tiny),
          cols: 12,
          rows: 1,
          dark: (col, row) => col.isOdd,
        );
        const w = pad * 3 + big * 12 + tiny * 12;
        final h = pad + styles.length * (big + pad);
        await _write(w, h, 'variants', (c) {
          for (final (r, style) in styles.indexed) {
            final y = pad + r * (big + pad);
            _drawImage(c, bigStrip, ui.Rect.fromLTWH(pad, y, big * 12, big));
            const tx = pad * 2 + big * 12;
            _drawImage(c, tinyStrip, ui.Rect.fromLTWH(tx, y, tiny * 12, tiny));
            for (var i = 0; i < 12; i++) {
              final kind = order[i % 6];
              final black = i >= 6;
              drawPiece(
                c,
                kind,
                black,
                ui.Offset(pad + (i + 0.5) * big, y + big / 2),
                big,
                _dpr,
                style: style,
              );
              drawPiece(
                c,
                kind,
                black,
                ui.Offset(tx + (i + 0.5) * tiny, y + tiny / 2),
                tiny,
                _dpr,
                style: style,
              );
            }
          }
        });
      }

      // ------------------------------------------------------- board.png
      {
        const pad = 20.0;
        const sheet = 520.0;
        const collar = 24.0;
        const board = ui.Rect.fromLTWH(
          collar,
          collar,
          sheet - 2 * collar,
          sheet - 2 * collar,
        );
        final surface = await bakeSheet(
          width: sheet,
          height: sheet,
          dpr: _dpr,
          board: board,
          dark: _boardDark,
          cornerRadius: 3,
        );
        await _write(sheet + 2 * pad, sheet + 2 * pad, 'board', (c) {
          _drawImage(
            c,
            surface,
            const ui.Rect.fromLTWH(pad, pad, sheet, sheet),
          );
          c.translate(pad, pad);
          final b = VBoard(board, _dpr, tooth: tooth);
          _drawCollar(c, b);
          for (final t in _history.reversed) {
            drawTrail(c, b, t);
          }
          drawPosition(c, b, middle);
        });
      }

      // ------------------------------------------------------ pieces.png
      {
        const cell = 96.0;
        const pad = 24.0;
        const rect = ui.Rect.fromLTWH(0, 0, cell * 6, cell * 2);
        final surface = await bakeSheet(
          width: rect.width,
          height: rect.height,
          dpr: _dpr,
          board: rect,
          cols: 6,
          rows: 2,
          dark: (col, row) => (col + row).isOdd,
          cornerRadius: 5,
        );
        const order = [kKing, kQueen, kRook, kBishop, kKnight, kPawn];
        await _write(rect.width + 2 * pad, rect.height + 2 * pad, 'pieces', (
          c,
        ) {
          _drawImage(c, surface, rect.shift(const ui.Offset(pad, pad)));
          for (var row = 0; row < 2; row++) {
            for (var i = 0; i < 6; i++) {
              drawPiece(
                c,
                order[i],
                row == 1,
                ui.Offset(pad + (i + 0.5) * cell, pad + (row + 0.5) * cell),
                cell,
                _dpr,
              );
            }
          }
        });
      }

      // ------------------------------------------------------- small.png
      {
        // Top row: what a 2x screen shows. Bottom row: the same boards
        // rendered for a 1x screen, pixel-doubled so each device pixel is
        // visible.
        const sizes = [176.0, 120.0];
        const pad = 20.0;
        const gap = 20.0;
        final at2 = <ui.Image>[];
        final at1 = <ui.Image>[];
        for (final dpr in [_dpr, 1.0]) {
          for (final size in sizes) {
            final rect = ui.Rect.fromLTWH(0, 0, size, size);
            final surface = await bakeSheet(
              width: size,
              height: size,
              dpr: dpr,
              board: rect,
              dark: _boardDark,
              cornerRadius: 4,
            );
            final rec = ui.PictureRecorder();
            final c = ui.Canvas(rec)..scale(dpr);
            _drawImage(c, surface, rect);
            final b = VBoard(rect, dpr);
            drawTrail(c, b, _history.first);
            drawPosition(c, b, middle);
            final picture = rec.endRecording();
            final image = await picture.toImage(
              (size * dpr).round(),
              (size * dpr).round(),
            );
            (dpr == 1 ? at1 : at2).add(image);
          }
        }
        final w = pad * 2 + sizes[0] + gap + sizes[1];
        final h = pad * 2 + sizes[0] * 2 + gap;
        await _write(w, h, 'small', (c) {
          for (final (row, images) in [at2, at1].indexed) {
            var x = pad;
            for (final (i, image) in images.indexed) {
              final y = pad + row * (sizes[0] + gap);
              _drawImage(c, image, ui.Rect.fromLTWH(x, y, sizes[i], sizes[i]));
              x += sizes[i] + gap;
            }
          }
        });
      }

      // ----------------------------------------------------- effects.png
      {
        const square = 60.0;
        const frame = square * 4;
        const gap = 14.0;
        const rowGap = 22.0;
        const pad = 24.0;
        const boardRect = ui.Rect.fromLTWH(0, 0, square * 8, square * 8);
        final surface = await bakeSheet(
          width: boardRect.width,
          height: boardRect.height,
          dpr: _dpr,
          board: boardRect,
          dark: _boardDark,
        );
        final b = VBoard(boardRect, _dpr, tooth: tooth);
        const times = [0.0, 0.35, 0.7, 1.0];
        final fools = TesseraPosition.fromFen(_foolsMate);
        final promo = TesseraPosition.fromFen(_promotion);

        // (crop file, crop rank, painter)
        final rows = <(int, int, void Function(ui.Canvas, double))>[
          (
            3,
            1,
            (c, t) =>
                paintMoveFrame(c, b, middle, _history, sq('f3'), sq('e5'), t),
          ),
          (
            1,
            2,
            (c, t) => paintCaptureFrame(
              c,
              b,
              middle,
              _history,
              sq('c4'),
              sq('d5'),
              t,
            ),
          ),
          (
            4,
            0,
            (c, t) => paintCheckFrame(
              c,
              b,
              fools,
              [
                Trail(sq('d8'), sq('h4'), 0),
                Trail(sq('g2'), sq('g4'), 1),
                Trail(sq('e7'), sq('e5'), 2),
                Trail(sq('f2'), sq('f3'), 3),
              ],
              sq('h4'),
              sq('e1'),
              t,
            ),
          ),
          (
            0,
            4,
            (c, t) => paintPromotionFrame(
              c,
              b,
              promo,
              [
                Trail(sq('b6'), sq('b7'), 0),
                Trail(sq('a8'), sq('d8'), 1),
                Trail(sq('b5'), sq('b6'), 2),
              ],
              sq('b7'),
              sq('b8'),
              t,
            ),
          ),
        ];
        const w = pad * 2 + frame * 4 + gap * 3;
        final h = pad * 2 + frame * rows.length + rowGap * (rows.length - 1);
        await _write(w, h, 'effects', (c) {
          for (final (r, (file, rank, painter)) in rows.indexed) {
            for (final (i, t) in times.indexed) {
              final dst = ui.Rect.fromLTWH(
                pad + i * (frame + gap),
                pad + r * (frame + rowGap),
                frame,
                frame,
              );
              c.save();
              c.clipRRect(
                ui.RRect.fromRectAndRadius(dst, const ui.Radius.circular(4)),
              );
              final o = b.cropOrigin(file, rank, 4);
              c.translate(dst.left - o.dx, dst.top - o.dy);
              _drawImage(c, surface, boardRect);
              painter(c, t);
              c.restore();
            }
          }
        });
      }
    });
  });
}
