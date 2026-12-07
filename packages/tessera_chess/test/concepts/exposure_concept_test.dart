// Concept renders for the "Long exposure" world. Skipped unless
// TESSERA_CONCEPT_DIR is set:
//
//   TESSERA_CONCEPT_DIR=/tmp/exposure \
//     flutter test test/concepts/exposure_concept_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'exposure_world.dart';

final String? _out = Platform.environment['TESSERA_CONCEPT_DIR'];

const _middlegame =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R w KQ - 0 9';

/// A move as the exposure needs it: who moved, what it took, whom it checks.
final class _Move {
  const _Move(this.from, this.to, this.code, {this.captured = 0, this.check});
  final int from;
  final int to;
  final int code;
  final int captured;
  final int? check;
}

_Move _mv(TesseraPosition p, String uci, {String? check}) {
  final m = TesseraMove.tryUci(uci)!;
  return _Move(
    m.from,
    m.to,
    p[m.from],
    captured: p[m.to],
    check: check == null ? null : TesseraSquare.parse(check),
  );
}

/// Light left by a move [age] plies ago. Five plies and it is dark again.
double _ageLight(int age) => switch (age) {
  0 => 1.0,
  1 => 0.62,
  2 => 0.40,
  3 => 0.24,
  4 => 0.12,
  _ => 0.0,
};

double _ease(double t) {
  t = t.clamp(0.0, 1.0);
  return t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;
}

double _easeOut(double t) {
  t = t.clamp(0.0, 1.0);
  return 1 - math.pow(1 - t, 3).toDouble();
}

Offset _unit(Offset d) => d / d.distance;

Offset _travel(_Move m) => _unit(squareCenter(m.to) - squareCenter(m.from));

/// The captured piece is knocked along the line of impact; if that would
/// throw it off the board, it glances off toward the inside.
Offset _knock(_Move m) {
  final dir = _travel(m);
  final at = squareCenter(m.to);
  for (final turn in [
    0.0,
    math.pi / 4,
    -math.pi / 4,
    math.pi / 2,
    -math.pi / 2,
  ]) {
    final c = math.cos(turn), s = math.sin(turn);
    final d = Offset(dir.dx * c - dir.dy * s, dir.dx * s + dir.dy * c);
    final p = at + d * 0.81;
    if (p.dx > 0.45 && p.dx < 7.55 && p.dy > 0.45 && p.dy < 7.55) return d;
  }
  return dir;
}

bool _isKnight(int code) => TesseraPiece.kindOf(code) == TesseraPiece.knight;

Trail _trail(
  _Move m,
  double intensity, {
  double progress = 1,
  double flare = 0,
}) => Trail(
  from: m.from,
  to: m.to,
  knight: _isKnight(m.code),
  black: TesseraPiece.isBlack(m.code),
  intensity: intensity,
  progress: progress,
  flare: flare,
);

/// A board at rest: every recent move exposed at its age.
ExposureFrame _still(
  TesseraPosition position,
  List<_Move> history, {
  double fade = 1,
}) {
  final trails = <Trail>[];
  final ghosts = <Ghost>[];
  final sparks = <Sparks>[];
  for (var i = 0; i < history.length; i++) {
    final m = history[i];
    final light = _ageLight(history.length - 1 - i) * fade;
    if (light <= 0) continue;
    trails.add(_trail(m, light));
    if (m.captured != 0) {
      ghosts.add(
        Ghost(
          code: m.captured,
          square: m.to,
          direction: _knock(m),
          intensity: light * light,
        ),
      );
      sparks.add(
        Sparks(
          square: m.to,
          direction: _travel(m),
          seed: m.from * 64 + m.to,
          intensity: 0.45 * light,
        ),
      );
    }
  }
  final last = history.isEmpty ? null : history.last;
  return ExposureFrame(
    position: position,
    trails: trails,
    ghosts: ghosts,
    sparks: sparks,
    beam:
        last?.check == null
            ? null
            : Beam(from: last!.to, king: last.check!, intensity: fade),
  );
}

/// A board [t] (0..1) into the effect of playing [m].
ExposureFrame _playing(
  TesseraPosition before,
  List<_Move> history,
  _Move m,
  double t, {
  required double motionEnd,
}) {
  final step = _ease(t);
  final trails = <Trail>[];
  final ghosts = <Ghost>[];
  final sparks = <Sparks>[];
  for (var i = 0; i < history.length; i++) {
    final h = history[i];
    final age = history.length - 1 - i;
    final light = _ageLight(age) + (_ageLight(age + 1) - _ageLight(age)) * step;
    if (light <= 0) continue;
    trails.add(_trail(h, light));
    if (h.captured != 0) {
      ghosts.add(
        Ghost(
          code: h.captured,
          square: h.to,
          direction: _knock(h),
          intensity: light * light,
        ),
      );
      sparks.add(
        Sparks(
          square: h.to,
          direction: _travel(h),
          seed: h.from * 64 + h.to,
          intensity: 0.45 * light,
        ),
      );
    }
  }

  final flying = t < motionEnd;
  final progress = _ease(t / motionEnd);
  final tau = flying ? -1.0 : (t - motionEnd) / (1 - motionEnd);
  final capture = m.captured != 0;
  final trail = _trail(
    m,
    1,
    progress: progress,
    flare: capture && tau >= 0 ? 0.9 * math.exp(-tau * 5) : 0,
  );
  trails.add(trail);
  if (capture && tau >= 0) {
    ghosts.add(
      Ghost(
        code: m.captured,
        square: m.to,
        direction: _knock(m),
        travel: _easeOut(tau / 0.55),
        flash: math.exp(-tau * 3.5),
      ),
    );
    sparks.add(
      Sparks(
        square: m.to,
        direction: _travel(m),
        seed: m.from * 64 + m.to,
        grow: _easeOut(tau / 0.28),
        intensity: 0.45 + 1.25 * math.exp(-tau * 4.5),
      ),
    );
  }
  Beam? beam;
  if (m.check != null && tau >= 0) {
    final peak = (tau - 0.33) / 0.17;
    beam = Beam(
      from: m.to,
      king: m.check!,
      grow: _easeOut(tau / 0.2),
      flare: math.exp(-peak * peak),
    );
  }
  final after = before.play(m.from, m.to);
  return ExposureFrame(
    position: flying ? before : after,
    hidden: flying ? {m.from} : const {},
    moving: flying ? m.code : null,
    movingAt: flying ? trail.at(progress) : null,
    trails: trails,
    ghosts: ghosts,
    sparks: sparks,
    beam: beam,
  );
}

// ------------------------------------------------------------- output ----

final Map<String, ui.Image> _surfaces = {};

Future<ui.Image> _surface(double side, double dpr) async {
  final px = (side * dpr).round();
  return _surfaces['$px'] ??= await bakeSurface(px);
}

Future<void> _save(
  String name,
  Size size,
  double dpr,
  Future<void> Function(Canvas c) draw,
) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.scale(dpr);
  c.drawRect(Offset.zero & size, Paint()..color = XpPalette.page);
  await draw(c);
  final image = await rec.endRecording().toImage(
    (size.width * dpr).round(),
    (size.height * dpr).round(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> _board(
  Canvas c,
  Offset at,
  double side,
  ExposureFrame f,
  double dpr,
) async {
  final surface = await _surface(side, dpr);
  paintExposureBoard(c, at & Size.square(side), f, surface, dpr);
}

void main() {
  testWidgets('long exposure concept', skip: _out == null, (tester) async {
    Directory(_out!).createSync(recursive: true);
    await tester.runAsync(() async {
      const dpr = 2.0;

      // The game: the given middlegame (last move c1d2), then the Greek
      // gift: 9.Bd3 b6 10.Bxh7+ Kxh7 11.Ng5+.
      final p0 = TesseraPosition.fromFen(_middlegame);
      final c1d2 = _Move(
        TesseraSquare.parse('c1')!,
        TesseraSquare.parse('d2')!,
        p0[TesseraSquare.parse('d2')!],
      );
      final bd3 = _mv(p0, 'f1d3');
      final p1 = p0.play(bd3.from, bd3.to);
      final b6 = _mv(p1, 'b7b6');
      final p2 = p1.play(b6.from, b6.to);
      final bxh7 = _mv(p2, 'd3h7', check: 'g8');
      final p3 = p2.play(bxh7.from, bxh7.to);
      final kxh7 = _mv(p3, 'g8h7');
      final p4 = p3.play(kxh7.from, kxh7.to);
      final ng5 = _mv(p4, 'f3g5', check: 'h7');
      final cxd5 = _mv(p0, 'c4d5');

      // 1. The board, last move c1d2.
      await _save('board', const Size(568, 568), dpr, (c) async {
        await _board(c, const Offset(24, 24), 520, _still(p0, [c1d2]), dpr);
      });

      // 1b. The same board three plies later, mid-attack.
      await _save('board_live', const Size(568, 568), dpr, (c) async {
        await _board(
          c,
          const Offset(24, 24),
          520,
          _still(p3, [c1d2, bd3, b6, bxh7]),
          dpr,
        );
      });

      // 2. The twelve pieces on the real surface.
      await _save('pieces', const Size(6 * 104 + 48, 2 * 104 + 48), dpr, (
        c,
      ) async {
        const cell = 104.0;
        final surface = await _surface(cell * 8, dpr);
        final unit = surface.width / 8;
        c.drawImageRect(
          surface,
          Rect.fromLTWH(unit, unit * 3, unit * 6, unit * 2),
          const Rect.fromLTWH(24, 24, cell * 6, cell * 2),
          Paint()..filterQuality = FilterQuality.medium,
        );
        const kinds = [
          TesseraPiece.king,
          TesseraPiece.queen,
          TesseraPiece.rook,
          TesseraPiece.bishop,
          TesseraPiece.knight,
          TesseraPiece.pawn,
        ];
        for (var row = 0; row < 2; row++) {
          for (var i = 0; i < 6; i++) {
            final code = TesseraPiece.make(kinds[i], black: row == 1);
            final center = Offset(
              24 + cell * (i + 0.5),
              24 + cell * (row + 0.5),
            );
            paintCastShadow(c, code, center, cell);
            paintPiece(c, code, center, cell, dpr);
          }
        }
      });

      // 3. Feed cards: 176 px (22 px squares) and 120 px.
      Future<void> small(String name, double dpr) => _save(
        name,
        const Size(176 + 120 + 60, 216),
        dpr,
        (c) async {
          await _board(c, const Offset(20, 20), 176, _still(p0, [c1d2]), dpr);
          await _board(c, const Offset(216, 20), 120, _still(p0, [c1d2]), dpr);
        },
      );
      await small('small', dpr);
      await small('small_1x', 1);

      // 3b. A feed card through the sequence: rest, then three plies.
      await _save(
        'sequence',
        const Size(4 * 176 + 5 * 20, 176 + 120 + 60),
        dpr,
        (c) async {
          final states = [
            _still(p0, [c1d2]),
            _still(p1, [c1d2, bd3]),
            _still(p2, [c1d2, bd3, b6]),
            _still(p3, [c1d2, bd3, b6, bxh7]),
          ];
          for (var i = 0; i < states.length; i++) {
            await _board(c, Offset(20 + i * 196.0, 20), 176, states[i], dpr);
            await _board(c, Offset(20 + i * 196.0, 216), 120, states[i], dpr);
          }
        },
      );

      // 4. Effects: move, capture, check, and the quiet fade back to dark.
      const frames = [0.0, 0.35, 0.7, 1.0];
      const side = 248.0;
      const gap = 16.0;
      final rows = <List<ExposureFrame>>[
        [
          for (final t in frames) _playing(p0, [c1d2], bd3, t, motionEnd: 0.8),
        ],
        [
          for (final t in frames) _playing(p0, [c1d2], cxd5, t, motionEnd: 0.6),
        ],
        [
          for (final t in frames)
            _playing(p4, [c1d2, bd3, b6, bxh7, kxh7], ng5, t, motionEnd: 0.5),
        ],
        [
          for (final fade in [1.0, 0.55, 0.22, 0.0])
            _still(p2, [c1d2, bd3, b6], fade: fade),
        ],
      ];
      await _save(
        'effects',
        Size(
          4 * side + 3 * gap + 48,
          rows.length * side + (rows.length - 1) * gap + 48,
        ),
        dpr,
        (c) async {
          for (var r = 0; r < rows.length; r++) {
            for (var i = 0; i < rows[r].length; i++) {
              await _board(
                c,
                Offset(24 + i * (side + gap), 24 + r * (side + gap)),
                side,
                rows[r][i],
                dpr,
              );
            }
          }
        },
      );
    });
  });
}
