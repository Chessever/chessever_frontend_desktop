// Cross-stitch: pieces counted onto Aida cloth, the board worked like a
// sampler.
//
// A square is twenty stitches across and the pieces are charted on the same
// count, so a piece lies stitch for stitch on the board's weave. Each piece
// is a chart: a Staunton profile reduced to whole cross stitches, with
// three-quarter stitches where a curve steps by one block, the way a counted
// chart smooths a staircase. The stitching is shaded like any stitched figure
// (lit thread on the left, shaded on the right and under every ledge) and
// outlined in backstitch: one strand of a contrasting thread laid hole to
// hole, along the grid where the edge is straight and diagonally across a
// block where it curves.
//
// The stitch grid is always snapped to whole device pixels, so every X of a
// piece is drawn identically and nothing shimmers. Under three pixels a
// stitch the chart is pixel art: one stitch, one block of pixels, the
// backstitch a one-pixel ring. From three to five pixels each stitch is the
// floss model averaged into its own pixels, quietly, so the piece stays a
// clean sprite with the grain of thread in it and, from four, the count of
// its holes showing as faintly as the weave of the bare squares. From six
// pixels up each leg is a strand of floss: tapered into its holes, lit
// along its upper side, twisted (the ply catches the light in short slanted
// glints), the "\" leg laid over the "/" leg and throwing a thread's shadow
// across it.
//
// The board is one piece of flax Aida. The light squares are bare cloth, its
// woven blocks and holes showing; the dark squares are worked in indigo
// half-stitch, one "/" leg per block, the cloth between the legs deep in their
// shadow. On large boards a running stitch of darker flax thread follows the
// lines where squares meet.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../board_theme.dart';
import '../motion.dart';
import '../piece_set.dart';

// ---------------------------------------------------------------- the set

/// Cross-stitched pieces. A needle goes hole to hole, so a piece travels
/// square by square and stops dead on its square, the thread pulled taut. A
/// captured piece is unpicked a few stitches at a time; a promoted pawn is
/// unpicked and the new piece stitched in its place.
final TesseraPieceSet crossstitchPieces = TesseraPieceSet.custom(
  id: 'crossstitch',
  painter: paintCrossStitchPiece,
  motion: const TesseraMotion(
    flight: TesseraFlight.step,
    landing: TesseraLanding.click,
    capture: TesseraCapture.unstitch,
    promotion: TesseraPromotion.unstitch,
    tempo: 0.9,
  ),
  sounds: const TesseraSoundSet.builtIn('crossstitch'),
);

/// Flax Aida with its dark squares worked in indigo half-stitch. The marks
/// are dye washes a sampler maker keeps beside the indigo: the last move is
/// a weld green (weld over indigo), the selection is weld straw, a premove a
/// second dip of indigo, check is madder.
const TesseraBoardTheme crossstitchBoard = TesseraBoardTheme(
  id: 'crossstitch',
  light: _Cloth.linenFar,
  dark: _Cloth.indigoFar,
  paintSurface: paintCrossStitchBoard,
  lastMove: Color(0xA69CB865),
  selected: Color(0x99D6BC62),
  destination: Color(0xB8667066),
  premove: Color(0x6B1B2B4F),
  check: Color(0xFFA8432F),
  veil: Color(0x4D121620),
  arrows: [
    Color(0xD9B0533A),
    Color(0xD98A3A30),
    Color(0xD9C9A24C),
    Color(0xD9708A58),
  ],
);

// ---------------------------------------------------------------- palette

abstract final class _Cloth {
  /// The face of an Aida block: unbleached flax, grey-green, not cream.
  static const linen = Color(0xFFBDBFAB);

  /// The side of a block that faces the light.
  static const linenLit = Color(0xFFD0D2C0);

  /// The channels between blocks, where warp and weft dip under each other.
  static const channel = Color(0xFF9FA28E);

  /// A hole in the weave.
  static const hole = Color(0xFF535647);

  /// The cloth under the half-stitch, deep in the legs' shadow.
  static const ground = Color(0xFF1D2431);

  /// Indigo floss, three dips, and its lit and shaded sides. Vat indigo on
  /// cotton: deep and a little grey, the way the dye sits after washing,
  /// never the bright blue of a synthetic.
  static const indigo = Color(0xFF3A4B6B);
  static const indigoLit = Color(0xFF5E6E8B);
  static const indigoRim = Color(0xFF232F46);
  static const indigoGlint = Color(0x668695AC);

  /// The two squares as they read from across a room: the fallback colours
  /// and the flat squares of feed-card boards.
  static const linenFar = Color(0xFFB9BBA7);
  static const indigoFar = Color(0xFF2D3A54);

  /// The running stitch where squares meet: flax thread a few shades darker
  /// than the cloth, so it reads on bare and on worked squares alike.
  static const runner = Color(0xFF8F8D78);
  static const runnerLit = Color(0xFFB1AF99);
  static const runnerRim = Color(0xFF6B6956);
}

/// One colourway of floss: the piece thread in four tones (lit, middle,
/// shaded, the shaded edge), the backstitch and how the strands catch light.
final class _Floss {
  const _Floss({
    required this.top,
    required this.under,
    required this.lit,
    required this.rim,
    required this.glint,
    required this.furrow,
    required this.gap,
    required this.hole,
    required this.cast,
    required this.back,
    required this.backLit,
    required this.band,
    required this.bandLit,
    required this.bandWeight,
  });

  /// The top leg of each X, by tone.
  final List<Color> top;

  /// The under leg, a step down: it lies lower and in the top leg's shade.
  final List<Color> under;

  /// The lit side of a strand, and its shaded edge.
  final List<Color> lit;
  final List<Color> rim;

  /// The twist of the ply: a glint on each turn and the furrow between.
  final Color glint;
  final Color furrow;

  /// The cloth between the legs, and the holes the legs go into.
  final Color gap;
  final Color hole;

  /// The top leg's shadow on the under leg.
  final Color cast;

  /// Outline backstitch.
  final Color back;
  final Color backLit;

  /// Backstitch across the piece (collars, plinths) and its weight against
  /// the outline's.
  final Color band;
  final Color bandLit;
  final double bandWeight;

  /// Ecru-white floss, outlined in charcoal. Matte: no pure white and a
  /// soft cloth between the legs, so the stitches read as cotton.
  static const white = _Floss(
    top: [
      Color(0xFFF6F3EA),
      Color(0xFFF2EDE1),
      Color(0xFFE0D9CA),
      Color(0xFFCAC1AE),
    ],
    under: [
      Color(0xFFEEEBE2),
      Color(0xFFE8E3D7),
      Color(0xFFD6CFC0),
      Color(0xFFC0B7A4),
    ],
    lit: [
      Color(0xFFFAF7EE),
      Color(0xFFF8F5EC),
      Color(0xFFF5F1E8),
      Color(0xFFE2DCCD),
    ],
    rim: [
      Color(0xFFDED8C9),
      Color(0xFFD0C9B8),
      Color(0xFFBFB7A4),
      Color(0xFFABA390),
    ],
    glint: Color(0x80FFFFFF),
    furrow: Color(0x4D8A7F6B),
    gap: Color(0xFFCCC5B2),
    hole: Color(0xFF9A917E),
    cast: Color(0x405A4C3A),
    back: Color(0xFF2A2623),
    backLit: Color(0xFF615A53),
    band: Color(0xFF2A2623),
    bandLit: Color(0xFF615A53),
    bandWeight: 0.72,
  );

  /// Charcoal floss, outlined in light grey. A soft sheen, not a gloss: its
  /// lit side and its cloth stay close, so the legs read as thread. It sits a
  /// clear step darker than the worked indigo, so on a dark square the piece
  /// reads as a stitched mass and not only by its outline. Its collars and
  /// plinths are backstitched in a darker grey than the outline, a mid tone
  /// between the floss and the cloth, so they read as lines worked into the
  /// piece and never as bare cloth showing between its parts.
  static const black = _Floss(
    top: [
      Color(0xFF3C3833),
      Color(0xFF312E28),
      Color(0xFF282622),
      Color(0xFF221F1C),
    ],
    under: [
      Color(0xFF38342F),
      Color(0xFF2E2A26),
      Color(0xFF252220),
      Color(0xFF1E1C1A),
    ],
    lit: [
      Color(0xFF5C564E),
      Color(0xFF4E4942),
      Color(0xFF423E38),
      Color(0xFF37342F),
    ],
    rim: [
      Color(0xFF282522),
      Color(0xFF23211E),
      Color(0xFF1E1C1A),
      Color(0xFF191716),
    ],
    glint: Color(0x5CB9B0A4),
    furrow: Color(0x47000000),
    gap: Color(0xFF1C1B18),
    hole: Color(0xFF141210),
    cast: Color(0x73000000),
    back: Color(0xFFCDC8BF),
    backLit: Color(0xFFF3F0EA),
    band: Color(0xFF857F75),
    bandLit: Color(0xFFADA79C),
    bandWeight: 0.72,
  );
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// ---------------------------------------------------------------- charts

/// Stitches across a square (and across a piece's 100-unit box).
const int _n = 20;

/// Glyph units per stitch.
const double _u = 100 / _n;

// What a block of the chart holds: nothing, a cross stitch, or a
// three-quarter stitch filling one half of the block (named for the corner
// its right angle sits in).
const int _bare = -1;
const int _full = 0;
const int _lowerRight = 1; // J
const int _lowerLeft = 2; // L
const int _upperLeft = 3; // F
const int _upperRight = 4; // 7

// Block sides as bits.
const int _top = 1;
const int _right = 2;
const int _bottom = 4;
const int _left = 8;

/// Which sides of its block each kind of stitch covers.
const List<int> _coverage = [
  _top | _right | _bottom | _left,
  _right | _bottom,
  _left | _bottom,
  _top | _left,
  _top | _right,
];

/// A backstitch, hole to hole, in lattice coordinates.
typedef _Seg = (double, double, double, double);

/// A piece's chart.
///
/// Legend: `.` bare cloth, `#` a cross stitch, `x` a cross stitch that is
/// drawn in the outline thread when the piece is pixel art (the bishop's
/// slit, the knight's eye), `o` blocks worked as one French knot in the
/// piece's thread (the bishop's finial), and `J` `L` `F` `7`
/// three-quarter stitches, the letter's shape showing which half of the
/// block is filled (`J` the lower right, `L` the lower left, `F` the upper
/// left, `7` the upper right). Each row is twenty blocks, centred on the
/// line between columns 9 and 10; row 17 is the foot.
///
/// Tones are not charted: a block is lit, middle or shaded by where it sits
/// across its row, and the blocks along the right and lower edges of the
/// silhouette take the darkest tone.
final class _Chart {
  _Chart(
    List<String> rows, {
    List<int> bands = const [],
    List<_Seg> slits = const [],
    (double, double)? eye,
  }) : kind = Int8List(_n * _n),
       tone = Int8List(_n * _n),
       mark = Uint8List(_n * _n),
       beads = Uint8List(_n * _n),
       eye = eye == null ? null : Offset(eye.$1 * _u, eye.$2 * _u) {
    assert(rows.length == _n);
    for (var r = 0; r < _n; r++) {
      assert(rows[r].length == _n, 'row $r');
      for (var c = 0; c < _n; c++) {
        final ch = rows[r][c];
        kind[r * _n + c] = switch (ch) {
          '#' || 'x' => _full,
          'J' => _lowerRight,
          'L' => _lowerLeft,
          'F' => _upperLeft,
          '7' => _upperRight,
          _ => _bare,
        };
        if (ch == 'x') mark[r * _n + c] = 1;
        if (ch == 'o') beads[r * _n + c] = 1;
      }
    }

    // Tones: across each row, the left third is lit and the right third
    // shaded, as on any turned piece lit from the left.
    for (var r = 0; r < _n; r++) {
      var c = 0;
      while (c < _n) {
        if (kindAt(c, r) == _bare) {
          c++;
          continue;
        }
        final a = c;
        while (c < _n && kindAt(c, r) != _bare) {
          c++;
        }
        final len = c - a;
        for (var x = a; x < c; x++) {
          final t = (x - a + 0.5) / len;
          var v = t < 0.34 ? 0 : (t > 0.66 ? 2 : 1);
          final k = kindAt(x, r);
          if (k == _lowerRight) v = 0;
          if (k == _upperRight) v = 2;
          if (k == _upperLeft) v = 3;
          if (k == _full) {
            if (exposed(x, r, _right)) {
              v = 3;
            } else if (exposed(x, r, _bottom) && v > 0) {
              v = math.min(3, v + 1);
            }
          }
          tone[r * _n + x] = v;
        }
      }
    }

    // The outline: every side of a stitch that meets bare cloth, and the
    // diagonal of every three-quarter stitch.
    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        final k = kindAt(c, r);
        if (k == _bare) continue;
        final x = c.toDouble();
        final y = r.toDouble();
        if (exposed(c, r, _top)) outline.add((x, y, x + 1, y));
        if (exposed(c, r, _right)) outline.add((x + 1, y, x + 1, y + 1));
        if (exposed(c, r, _bottom)) outline.add((x + 1, y + 1, x, y + 1));
        if (exposed(c, r, _left)) outline.add((x, y + 1, x, y));
        switch (k) {
          case _lowerRight || _upperLeft:
            outline.add((x + 1, y, x, y + 1));
          case _lowerLeft || _upperRight:
            outline.add((x, y, x + 1, y + 1));
        }
      }
    }
    // Bands: backstitch along a row line wherever stitching meets across it,
    // three-quarter stitches included, so a band runs out to the hole where
    // the outline's diagonal starts and never hangs short of the edge.
    for (final y in bands) {
      for (var c = 0; c < _n; c++) {
        if (covers(c, y - 1, _bottom) && covers(c, y, _top)) {
          detail.add((c.toDouble(), y.toDouble(), c + 1.0, y.toDouble()));
        }
      }
    }
    // Slits: hole to hole along the grid diagonal, one block per stitch.
    for (final (x0, y0, x1, y1) in slits) {
      final steps = (x1 - x0).abs().round();
      final sx = (x1 - x0) / steps;
      final sy = (y1 - y0) / steps;
      for (var k = 0; k < steps; k++) {
        cuts.add((
          x0 + sx * k,
          y0 + sy * k,
          x0 + sx * (k + 1),
          y0 + sy * (k + 1),
        ));
      }
    }
  }

  /// [_bare], [_full] or a three-quarter stitch, per block.
  final Int8List kind;

  /// 0 lit, 1 middle, 2 shaded, 3 the shaded edge.
  final Int8List tone;

  /// Blocks drawn in the outline thread at pixel-art sizes.
  final Uint8List mark;

  /// The French knot of an eye, in glyph units.
  final Offset? eye;

  /// Blocks worked as one French knot in the piece's own thread (the
  /// bishop's finial): a modelled bead at floss sizes, a round of whole
  /// pixels below.
  final Uint8List beads;

  /// The bead's centre and radius in glyph units, if there is one.
  late final (Offset, double)? bead = () {
    var n = 0;
    var x = 0.0, y = 0.0;
    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        if (beads[r * _n + c] == 0) continue;
        n++;
        x += c + 0.5;
        y += r + 0.5;
      }
    }
    if (n == 0) return null;
    return (Offset(x / n * _u, (y / n + 0.15) * _u), 0.82 * _u);
  }();

  /// Backstitch in the outline thread, in lattice coordinates.
  final List<_Seg> outline = [];

  /// Backstitch across the piece.
  final List<_Seg> detail = [];

  /// Slits, worked in the outline thread.
  final List<_Seg> cuts = [];

  /// Holes where a band carries straight on from a level run of outline (a
  /// plinth top running out past the stitching above it, the underside of a
  /// collar's overhang): the band leaves them at the outline's weight and
  /// eases to its own, so the line thins and never steps.
  late final Set<(double, double)> handOvers = () {
    final level = <(double, double)>{};
    for (final (x0, y0, x1, y1) in outline) {
      if (y0 != y1) continue;
      level
        ..add((x0, y0))
        ..add((x1, y1));
    }
    return {
      for (final (x0, y0, x1, y1) in detail) ...[
        if (level.contains((x0, y0))) (x0, y0),
        if (level.contains((x1, y1))) (x1, y1),
      ],
    };
  }();

  /// Band lines that carry on from the top edge of the stitching below them
  /// (a plinth or collar wider than what sits on it) rather than from the
  /// underside of an overhang. In pixels that outline lies on the row above
  /// the line, so the band is laid there too and the two stay one line.
  late final Set<int> bandsOnTop = {
    for (final (x, y) in handOvers)
      if (exposed(x.round() - 1, y.round(), _top) ||
          exposed(x.round(), y.round(), _top))
        y.round(),
  };

  int kindAt(int c, int r) =>
      c < 0 || r < 0 || c >= _n || r >= _n ? _bare : kind[r * _n + c];

  int toneAt(int c, int r) => tone[r * _n + c];

  bool covers(int c, int r, int side) {
    final k = kindAt(c, r);
    return k != _bare && (_coverage[k] & side) != 0;
  }

  /// Whether the [side] of block (c, r) is stitched and meets cloth.
  bool exposed(int c, int r, int side) {
    if (!covers(c, r, side)) return false;
    return switch (side) {
      _top => !covers(c, r - 1, _bottom),
      _right => !covers(c + 1, r, _left),
      _bottom => !covers(c, r + 1, _top),
      _ => !covers(c - 1, r, _right),
    };
  }

  /// Every stitch, whole and three-quarter, as one shape in glyph units.
  late final Path region = () {
    final p = Path();
    for (var r = 0; r < _n; r++) {
      var c = 0;
      while (c < _n) {
        if (kindAt(c, r) != _full) {
          c++;
          continue;
        }
        final start = c;
        while (c < _n && kindAt(c, r) == _full) {
          c++;
        }
        p.addRect(Rect.fromLTRB(start * _u, r * _u, c * _u, (r + 1) * _u));
      }
      for (var c = 0; c < _n; c++) {
        final k = kindAt(c, r);
        if (k > _full) p.addPath(_half(c, r, k), Offset.zero);
      }
    }
    return p;
  }();

  /// The cross stitches of one tone, merged layer by layer into single
  /// paths so a piece is a few dozen draws however many stitches it has. A
  /// three-quarter stitch is the same X cut to its half of the block, once,
  /// here, so drawing needs no clip; its ply is left out.
  final Map<int, Path> _layers = {};

  Path layer(int t, int layer) => _layers.putIfAbsent(t * 32 + layer, () {
    final p = Path();
    final strokes =
        layer == _Stitch.underGlint ||
        layer == _Stitch.underFurrow ||
        layer == _Stitch.topGlint ||
        layer == _Stitch.topFurrow;
    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        final k = kindAt(c, r);
        if (k == _bare || toneAt(c, r) != t) continue;
        final v = _pieceStitches[(c * 7 + r * 13 + (c * r) % 5) % 4];
        final o = Offset(c * _u, r * _u);
        if (k == _full) {
          p.addPath(v.layers[layer], o);
        } else if (!strokes) {
          p.addPath(
            Path.combine(
              PathOperation.intersect,
              v.layers[layer].shift(o),
              _half(c, r, k),
            ),
            Offset.zero,
          );
        }
      }
    }
    return p;
  });

  /// The filled half of three-quarter stitch [k] at block (c, r).
  static Path _half(int c, int r, int k) {
    final x0 = c * _u, y0 = r * _u, x1 = x0 + _u, y1 = y0 + _u;
    final pts = switch (k) {
      _lowerRight => [x1, y0, x1, y1, x0, y1],
      _lowerLeft => [x0, y0, x1, y1, x0, y1],
      _upperLeft => [x0, y0, x1, y0, x0, y1],
      _ => [x0, y0, x1, y0, x1, y1],
    };
    return Path()
      ..moveTo(pts[0], pts[1])
      ..lineTo(pts[2], pts[3])
      ..lineTo(pts[4], pts[5])
      ..close();
  }

  /// Lattice points where stitches meet, in glyph units: the holes.
  late final Float32List holes = () {
    final out = <double>[];
    for (var y = 1; y < _n; y++) {
      for (var x = 1; x < _n; x++) {
        if (kindAt(x - 1, y - 1) == _full &&
            kindAt(x, y - 1) == _full &&
            kindAt(x - 1, y) == _full &&
            kindAt(x, y) == _full) {
          out
            ..add(x * _u)
            ..add(y * _u);
        }
      }
    }
    return Float32List.fromList(out);
  }();
}

/// Pawn, knight, bishop, rook, queen, king.
final List<_Chart> _charts = [
  // A ball on a collar, a flared stem, a stepped foot.
  _Chart(
    const [
      '....................',
      '....................',
      '....................',
      '....................',
      '....................',
      '....................',
      '........J##L........',
      '.......J####L.......',
      '.......######.......',
      '.......######.......',
      '.......7####F.......',
      '.......######.......',
      '........####........',
      '.......J####L.......',
      '......J######L......',
      '.....J########L.....',
      '.....##########.....',
      '.....##########.....',
      '....................',
      '....................',
    ],
    bands: const [11, 16],
  ),
  // Facing left: a pricked ear with a notch before the forehead, the eye a
  // French knot, a blunt muzzle, the cut under the jaw, the mane in three
  // locks down the back of the neck.
  _Chart(
    const [
      '....................',
      '....................',
      '....................',
      '....................',
      '..........L.........',
      '..........#L........',
      '........J###L.......',
      '.......J#####.......',
      '......J#x####L......',
      '.....J########L.....',
      '....J#########......',
      '....##########L.....',
      '....7###F..####L....',
      '.........J#####.....',
      '........J######L....',
      '.......J#######L....',
      '....############....',
      '....############....',
      '....................',
      '....................',
    ],
    bands: const [16],
    eye: (8.5, 8.5),
  ),
  // A bead of thread on the point of a tall mitre, the slit cut down from
  // its shoulder, a collar, a flared stem, the foot.
  _Chart(
    const [
      '....................',
      '....................',
      '....................',
      '....................',
      '.........oo.........',
      '.........JL.........',
      '........J##L........',
      '........####........',
      '.......J###xL.......',
      '.......###x##.......',
      '.......##x###.......',
      '.......7####F.......',
      '.......######.......',
      '........####........',
      '......J######L......',
      '.....J########L.....',
      '.....##########.....',
      '.....##########.....',
      '....................',
      '....................',
    ],
    bands: const [12, 16],
    slits: const [(12, 8, 9, 11)],
  ),
  // Three merlons on a corbelled band, a straight tower, a broad foot.
  _Chart(
    const [
      '....................',
      '....................',
      '....................',
      '....................',
      '....................',
      '.....##..##..##.....',
      '.....##..##..##.....',
      '.....##########.....',
      '......7######F......',
      '.......######.......',
      '.......######.......',
      '.......######.......',
      '.......######.......',
      '.......######.......',
      '......J######L......',
      '.....J########L.....',
      '....############....',
      '....############....',
      '....................',
      '....................',
    ],
    bands: const [8, 16],
  ),
  // A coronet of five points on a bowl that narrows to the collar, the
  // middle point tallest; the bell of the body and the foot.
  _Chart(
    const [
      '....................',
      '....................',
      '....................',
      '.........JL.........',
      '......JL.##.JL......',
      '...JL.##.##.##.JL...',
      '...##.##.##.##.##...',
      '...7############F...',
      '....7##########F....',
      '.....7########F.....',
      '.......######.......',
      '........####........',
      '.......J####L.......',
      '.......######.......',
      '......J######L......',
      '.....J########L.....',
      '....############....',
      '....############....',
      '....................',
      '....................',
    ],
    bands: const [10, 16],
  ),
  // A cross on a domed crown, a collar, the bell and the foot.
  _Chart(
    const [
      '....................',
      '....................',
      '.........##.........',
      '.......######.......',
      '.........##.........',
      '......J######L......',
      '.....##########.....',
      '.....7########F.....',
      '.......7####F.......',
      '.......######.......',
      '........####........',
      '.......J####L.......',
      '.......######.......',
      '......J######L......',
      '......########......',
      '.....J########L.....',
      '....############....',
      '....############....',
      '....................',
      '....................',
    ],
    bands: const [9, 16],
  ),
];

/// The rows and columns every chart keeps inside, with its outline.
const int _topRow = 2;
const int _leftCol = 3;
const int _rightCol = 16;

// ---------------------------------------------------------------- floss

/// A strand between curves offset along [n] from the segment a-b: the first
/// boundary [e1] off the line at the ends and [m1] at the middle, the second
/// [e2] and [m2]. Every band is built the same way round, so bands merged
/// into one path never cancel where they overlap. [e1b] and [e2b], when
/// given, set the boundaries at b apart from those at a, for a strand that
/// starts at one weight and settles to another.
Path _band(
  Offset a,
  Offset b,
  Offset n,
  double e1,
  double m1,
  double e2,
  double m2, [
  double? e1b,
  double? e2b,
]) {
  final mid = (a + b) / 2;
  final f1 = e1b ?? e1;
  final f2 = e2b ?? e2;
  final k1 = 2 * m1 - (e1 + f1) / 2;
  final k2 = 2 * m2 - (e2 + f2) / 2;
  return Path()
    ..moveTo(a.dx + n.dx * e1, a.dy + n.dy * e1)
    ..quadraticBezierTo(
      mid.dx + n.dx * k1,
      mid.dy + n.dy * k1,
      b.dx + n.dx * f1,
      b.dy + n.dy * f1,
    )
    ..lineTo(b.dx + n.dx * f2, b.dy + n.dy * f2)
    ..quadraticBezierTo(
      mid.dx + n.dx * k2,
      mid.dy + n.dy * k2,
      a.dx + n.dx * e2,
      a.dy + n.dy * e2,
    )
    ..close();
}

/// Half-width at [t] along a strand [end] wide at its holes, [mid] at its
/// middle.
double _halfAt(double t, double end, double mid) =>
    (1 - t) * (1 - t) * end + 2 * t * (1 - t) * (2 * mid - end) + t * t * end;

/// The left-hand normal of a direction.
Offset _normal(Offset d) => Offset(-d.dy, d.dx);

/// The ply of a strand from [a] to [b]: at each of [at], a short glint
/// slanted across the lit half of the strand the way an S twist slants, and
/// the furrow between that turn of the ply and the next.
(Path, Path) _ply(
  Offset a,
  Offset b,
  double end,
  double mid,
  List<double> at,
  double s,
) {
  final d = (b - a) / (b - a).distance;
  // The lit side is the negative side of the normal on every strand here.
  final n = -_normal(d);
  final glints = Path();
  final furrows = Path();
  for (final t in at) {
    final h = _halfAt(t, end, mid);
    final p = Offset.lerp(a, b, t)!;
    final g0 = p + n * (0.05 * h) - d * (0.4 * h);
    final g1 = p + n * (0.72 * h) + d * (0.4 * h);
    glints
      ..moveTo(g0.dx, g0.dy)
      ..lineTo(g1.dx, g1.dy);
    final q = p + d * (0.11 * s);
    final f0 = q - n * (0.7 * h) - d * (0.45 * h);
    final f1 = q + n * (0.7 * h) + d * (0.45 * h);
    furrows
      ..moveTo(f0.dx, f0.dy)
      ..lineTo(f1.dx, f1.dy);
  }
  return (glints, furrows);
}

/// One cross stitch in a block of side [s] at the origin: every shape it is
/// drawn with. The "/" leg goes down first and the "\" leg over it, as every
/// stitcher works them; both are the same floss, taper into the corner holes
/// and are lit along their upper sides, and the top leg throws a thread's
/// shadow across the under leg where they cross.
final class _Stitch {
  _Stitch(double s, math.Random rng) {
    final inset = s * (0.04 + rng.nextDouble() * 0.012);
    final mid = s * 0.22 * (0.95 + rng.nextDouble() * 0.1);
    final end = s * 0.04;
    final tl = Offset(inset, inset);
    final br = Offset(s - inset, s - inset);
    final bl = Offset(inset, s - inset);
    final tr = Offset(s - inset, inset);

    // The under leg rises from the lower left: its upper-left side, the
    // negative side of its normal, faces the light.
    final nu = _normal(_dir(bl, tr));
    final under = _band(bl, tr, nu, end, mid, -end, -mid);
    final underLit = _band(
      bl,
      tr,
      nu,
      -end * 0.1,
      -mid * 0.1,
      -end * 0.7,
      -mid * 0.7,
    );
    final underRim = _band(bl, tr, nu, end, mid, end * 0.6, mid * 0.6);
    final (underGlint, underFurrow) = _ply(bl, tr, end, mid, const [
      0.2,
      0.78,
    ], s);

    // The top leg runs from the upper left: its upper-right side, the
    // negative side of its normal, faces the light.
    final n = _normal(_dir(tl, br));
    final top = _band(tl, br, n, end, mid, -end, -mid);
    final topLit = _band(
      tl,
      br,
      n,
      -end * 0.1,
      -mid * 0.1,
      -end * 0.7,
      -mid * 0.7,
    );
    final topRim = _band(tl, br, n, end, mid, end * 0.6, mid * 0.6);
    final (topGlint, topFurrow) = _ply(tl, br, end, mid, const [
      0.26,
      0.48,
      0.7,
    ], s);
    // Its shadow on the under leg: light from high on the upper left.
    final cast = top.shift(Offset(s * 0.015, s * 0.085));

    layers = [
      under,
      underLit,
      underRim,
      underGlint,
      underFurrow,
      cast,
      top,
      topLit,
      topRim,
      topGlint,
      topFurrow,
    ];
  }

  static Offset _dir(Offset a, Offset b) => (b - a) / (b - a).distance;

  late final List<Path> layers;

  static const int under = 0;
  static const int underLit = 1;
  static const int underRim = 2;
  static const int underGlint = 3;
  static const int underFurrow = 4;
  static const int cast = 5;
  static const int top = 6;
  static const int topLit = 7;
  static const int topRim = 8;
  static const int topGlint = 9;
  static const int topFurrow = 10;
}

/// Four slightly different stitches, as a hand makes them, in glyph units.
final List<_Stitch> _pieceStitches = () {
  final rng = math.Random(7);
  return [for (var i = 0; i < 4; i++) _Stitch(_u, rng)];
}();

// ---------------------------------------------------------------- pieces

/// Paints piece [kindIndex] (0 pawn .. 5 king) into the 0..100 box (the
/// caller scales). [pixelSize] is that box in device pixels: under three
/// pixels a stitch the chart is pixel art, from three to five each stitch is
/// the floss averaged into its own whole pixels, from six each leg is a
/// strand of floss.
void paintCrossStitchPiece(
  Canvas canvas,
  int kindIndex, {
  required bool black,
  required double pixelSize,
}) {
  final chart = _charts[kindIndex];
  final floss = black ? _Floss.black : _Floss.white;
  final grid = _Grid.of(pixelSize);
  if (grid == null || grid.k < 6) {
    _paintPixels(canvas, chart, floss, pixelSize, grid);
    return;
  }
  // Lattice to device pixels: one stitch is exactly k pixels, the foot of
  // every chart on the same pixel row, the centre line on a pixel edge.
  canvas.save();
  final f = 100 / pixelSize;
  canvas.translate((grid.cx - 10 * grid.k) * f, (grid.base - 18 * grid.k) * f);
  canvas.scale(grid.k * f / _u);
  _paintFloss(canvas, chart, floss, grid.k);
  canvas.restore();
}

/// Where the stitch grid falls in a box of a given size: whole pixels per
/// stitch, the centre column and the foot row in device pixels.
final class _Grid {
  const _Grid(this.k, this.cx, this.base);

  final int k;
  final int cx;
  final int base;

  /// Null under three pixels a stitch, where the chart is drawn as pixel
  /// art with blocks of mixed sizes instead.
  static _Grid? of(double px) {
    final per = px / _n;
    if (per < 3) return null;
    // Every pixel, outline and shadow included, inside 4..96: a crisp
    // piece reaches one pixel past its stitches (two below, its shadow), a
    // floss piece half a backstitch and its soft shadow.
    final lo = (px * 0.04).ceil();
    final hi = (px * 0.96).floor();
    final cx = (px / 2).floor();
    var k = per.round();
    int up(int k) => k < 6 ? 1 : math.max(2, (0.22 * k).ceil());
    int down(int k) => k < 6 ? 2 : math.max(3, (0.5 * k).ceil());
    while (k > 3) {
      final tall = lo + (18 - _topRow) * k + up(k) <= hi - down(k);
      final wide =
          cx - (10 - _leftCol) * k - up(k) >= lo &&
          cx + (_rightCol + 1 - 10) * k + down(k) <= hi;
      if (tall && wide) break;
      k--;
    }
    final base = (px * 0.9).round().clamp(
      lo + (18 - _topRow) * k + up(k),
      hi - down(k),
    );
    return _Grid(k, cx, base);
  }
}

/// Large sizes: every leg a strand of floss. Draws in lattice-scaled glyph
/// units where one stitch is [_u] and one device pixel is `_u / k`.
void _paintFloss(Canvas canvas, _Chart chart, _Floss floss, int k) {
  final px = _u / k; // glyph units per device pixel
  final fine = k >= 9;

  // The stitching stands a thread's thickness off the cloth: one tight
  // shadow down and to the right, cast by stitches and outline together.
  final backHalf = math.max(0.15 * _u, 0.62 * px);
  canvas.saveLayer(
    const Rect.fromLTWH(-20, -20, 140, 140),
    Paint()..color = const Color(0x4D000000),
  );
  final shift = Offset(math.max(0.12 * _u, px), math.max(0.2 * _u, 1.5 * px));
  final caster =
      Paint()
        ..color = const Color(0xFF1A140E)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          math.max(0.08, 0.6 * px),
        );
  canvas.drawPath(chart.region.shift(shift), caster);
  final bead = chart.bead;
  if (bead != null) {
    canvas.drawCircle(bead.$1 + shift, bead.$2 + backHalf, caster);
  }
  canvas.drawPath(
    _strokes(chart.outline).shift(shift),
    caster
      ..style = PaintingStyle.stroke
      ..strokeWidth = backHalf * 2
      ..strokeCap = StrokeCap.round,
  );
  canvas.restore();

  // The cloth between the legs, and the holes they go into.
  canvas.drawPath(chart.region, Paint()..color = floss.gap);
  if (chart.holes.isNotEmpty) {
    canvas.drawRawPoints(
      PointMode.points,
      chart.holes,
      Paint()
        ..color = floss.hole
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.12 * _u, px),
    );
  }

  final fill = Paint();
  final pen =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
  // Every under leg first, then every top leg, as the stitcher works them.
  for (var t = 0; t < 4; t++) {
    canvas.drawPath(
      chart.layer(t, _Stitch.under),
      fill..color = floss.under[t],
    );
    canvas.drawPath(
      chart.layer(t, _Stitch.underRim),
      fill..color = Color.lerp(floss.rim[t], floss.under[t], 0.25)!,
    );
    canvas.drawPath(
      chart.layer(t, _Stitch.underLit),
      fill..color = Color.lerp(floss.lit[t], floss.under[t], 0.35)!,
    );
    if (!fine) continue;
    canvas.drawPath(
      chart.layer(t, _Stitch.underFurrow),
      pen
        ..strokeWidth = 0.06 * _u
        ..color = floss.furrow,
    );
    canvas.drawPath(
      chart.layer(t, _Stitch.underGlint),
      pen
        ..strokeWidth = 0.065 * _u
        ..color = floss.glint,
    );
  }
  for (var t = 0; t < 4; t++) {
    canvas.drawPath(chart.layer(t, _Stitch.cast), fill..color = floss.cast);
  }
  for (var t = 0; t < 4; t++) {
    canvas.drawPath(chart.layer(t, _Stitch.top), fill..color = floss.top[t]);
    canvas.drawPath(chart.layer(t, _Stitch.topRim), fill..color = floss.rim[t]);
    canvas.drawPath(chart.layer(t, _Stitch.topLit), fill..color = floss.lit[t]);
    if (!fine) continue;
    canvas.drawPath(
      chart.layer(t, _Stitch.topFurrow),
      pen
        ..strokeWidth = 0.06 * _u
        ..color = floss.furrow,
    );
    canvas.drawPath(
      chart.layer(t, _Stitch.topGlint),
      pen
        ..strokeWidth = 0.065 * _u
        ..color = floss.glint,
    );
  }

  _paintBackstitch(
    canvas,
    chart.detail,
    floss.band,
    floss.bandLit,
    backHalf * floss.bandWeight,
    px,
    fine,
    heavy: chart.handOvers,
    heavyHalf: backHalf,
  );
  _paintBackstitch(
    canvas,
    [...chart.outline, ...chart.cuts],
    floss.back,
    floss.backLit,
    backHalf,
    px,
    fine,
  );
  final eye = chart.eye;
  if (eye != null) _paintKnot(canvas, eye, floss, px, fine);
  if (bead != null) _paintBead(canvas, bead.$1, bead.$2, floss, backHalf, fine);
}

/// Segments in lattice coordinates as one path of lines in glyph units.
Path _strokes(List<_Seg> segs) {
  final p = Path();
  for (final (x0, y0, x1, y1) in segs) {
    p
      ..moveTo(x0 * _u, y0 * _u)
      ..lineTo(x1 * _u, y1 * _u);
  }
  return p;
}

/// How far a backstitch strand is drawn in where it goes into a hole.
const double _waist = 0.78;

/// Backstitch: one strand laid hole to hole along each segment, drawn in to
/// a slight waist where it goes down into a hole and never broken there.
/// Leaving one of the [heavy] holes a strand starts [heavyHalf] across, the
/// weight of the strand it carries on from there, and eases to its own
/// [half] over its first two stitches, so the line thins and never steps.
void _paintBackstitch(
  Canvas c,
  List<_Seg> segs,
  Color color,
  Color lit,
  double half,
  double px,
  bool fine, {
  Set<(double, double)> heavy = const {},
  double heavyHalf = 0,
}) {
  if (segs.isEmpty) return;
  final end = half * _waist;
  // The strand's half-width at lattice point (x, y).
  double weightAt(double x, double y) {
    var near = 2.0;
    for (final (hx, hy) in heavy) {
      final dx = x - hx, dy = y - hy;
      near = math.min(near, math.sqrt(dx * dx + dy * dy));
    }
    return half + (heavyHalf - half) * (1 - _smooth(0, 2, near));
  }

  final body = Path();
  final shine = Path();
  final holes = <double>[];
  for (final (x0, y0, x1, y1) in segs) {
    final a = Offset(x0 * _u, y0 * _u);
    final b = Offset(x1 * _u, y1 * _u);
    final d = (b - a) / (b - a).distance;
    final n = _normal(d);
    final ea = weightAt(x0, y0) * _waist;
    final eb = weightAt(x1, y1) * _waist;
    final m = weightAt((x0 + x1) / 2, (y0 + y1) / 2);
    body.addPath(_band(a, b, n, ea, m, -ea, -m, eb, -eb), Offset.zero);
    // The lit side: whichever side of the strand faces the upper left.
    final s = (n.dx * -0.45 + n.dy * -0.9) > 0 ? 1.0 : -1.0;
    shine.addPath(
      s > 0
          ? _band(
            a,
            b,
            n,
            ea * 0.55,
            m * 0.75,
            ea * 0.05,
            m * 0.12,
            eb * 0.55,
            eb * 0.05,
          )
          : _band(
            a,
            b,
            n,
            -ea * 0.05,
            -m * 0.12,
            -ea * 0.55,
            -m * 0.75,
            -eb * 0.05,
            -eb * 0.55,
          ),
      Offset.zero,
    );
    holes
      ..add(a.dx)
      ..add(a.dy)
      ..add(b.dx)
      ..add(b.dy);
  }
  final joins = Float32List.fromList(holes);
  final cast = Offset(math.max(0.06 * _u, 0.6 * px), math.max(0.1 * _u, px));
  final shadow = Paint()..color = const Color(0x47120D08);
  c.drawPath(body.shift(cast), shadow);
  c.drawRawPoints(
    PointMode.points,
    Float32List.fromList([
      for (var i = 0; i < joins.length; i += 2) ...[
        joins[i] + cast.dx,
        joins[i + 1] + cast.dy,
      ],
    ]),
    shadow
      ..strokeCap = StrokeCap.round
      ..strokeWidth = end * 2,
  );
  final paint = Paint()..color = color;
  c.drawPath(body, paint);
  c.drawRawPoints(
    PointMode.points,
    joins,
    paint
      ..strokeCap = StrokeCap.round
      ..strokeWidth = end * 2,
  );
  c.drawPath(shine, Paint()..color = Color.lerp(color, lit, fine ? 0.8 : 0.6)!);
}

/// A French knot: thread wrapped round the needle and pulled down into one
/// hole, a small bead of floss.
void _paintKnot(Canvas c, Offset p, _Floss floss, double px, bool fine) {
  final r = math.max(0.36 * _u, 1.4 * px);
  c.drawCircle(
    p + Offset(math.max(0.08 * _u, 0.6 * px), math.max(0.12 * _u, px)),
    r,
    Paint()..color = const Color(0x52120D08),
  );
  c.drawCircle(p, r, Paint()..color = floss.back);
  c.drawCircle(
    p + Offset(-r * 0.28, -r * 0.3),
    r * 0.42,
    Paint()..color = floss.backLit,
  );
  if (!fine) return;
  c.drawArc(
    Rect.fromCircle(center: p, radius: r * 0.64),
    0.3,
    2.1,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.16
      ..color = Color.lerp(floss.back, const Color(0xFF000000), 0.3)!,
  );
}

/// A French knot in the piece's own thread, outlined like the rest of the
/// piece: a round bead of floss, the two turns of thread round the needle
/// slanting across it, lit on its upper left and shaded on its lower right.
void _paintBead(
  Canvas c,
  Offset p,
  double r,
  _Floss floss,
  double backHalf,
  bool fine,
) {
  // Its shadow is cast with the piece's, before anything is stitched.
  c.drawCircle(p, r + backHalf, Paint()..color = floss.back);
  final body = r - backHalf * 0.2;
  c.drawCircle(p, body, Paint()..color = floss.rim[1]);
  c.drawCircle(
    p - Offset(body * 0.09, body * 0.09),
    body * 0.86,
    Paint()..color = floss.top[1],
  );
  // The two wraps, slanting like the ply of the legs.
  final wrap =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = body * 0.14
        ..color = Color.lerp(floss.rim[1], floss.top[1], 0.2)!;
  for (final o in const [-0.26, 0.26]) {
    final a = p + Offset(-body * 0.5 + o * body, body * 0.42 + o * body);
    final b = p + Offset(body * 0.42 + o * body, -body * 0.5 + o * body);
    c.drawLine(a, b, wrap);
  }
  c.drawCircle(
    p + Offset(-body * 0.34, -body * 0.36),
    body * 0.26,
    Paint()..color = floss.lit[0],
  );
  if (fine) {
    c.drawCircle(
      p + Offset(-body * 0.38, -body * 0.42),
      body * 0.1,
      Paint()..color = floss.glint,
    );
  }
}

/// What one cross stitch looks like on a whole number of pixels, worked out
/// once per size and thread: each pixel of a [k]-pixel stitch takes the
/// average colour of the floss model over it (the same tapered legs, lit
/// upper sides, shaded lower rims, the top leg's shadow on the under
/// leg). Every stitch is then the same pixels, crisp,
/// nothing blurred into its neighbour. The smaller the stitch, the more its
/// texture is quietened toward the plain thread colour, so it reads as cloth
/// and never as a pattern of dots. From four pixels a stitch its corners
/// stay a step down toward the cloth and its centre is the plain thread, so
/// the count of holes reads on the piece as faintly as the weave does on the
/// bare squares and the piece stays stitched, not a smooth sprite.
final Map<(int, bool), List<Color>> _templates = {};

List<Color> _stitchTemplate(
  int k,
  _Floss floss,
) => _templates.putIfAbsent((k, identical(floss, _Floss.black)), () {
  const ss = 8;
  const inset = 0.04;
  const mid = 0.22;
  const end = 0.04;
  const span = 1 - 2 * inset;
  const r2 = 0.70710678;
  final keep = k <= 3 ? 0.3 : (k == 4 ? 0.38 : 0.46);
  // Which part of the stitch a point is on: 0 top leg, 1 its lit side,
  // 2 its rim, 3 under leg, 4 its lit side, 5 its rim, 6 cloth; +8
  // where the top leg's shadow falls on the under leg. The holes
  // themselves are left out: modelled at these sizes a row of them
  // reads as a dotted grid. The corner pixels below stand in for them.
  int part(double x, double y) {
    final tt = ((x - inset) + (y - inset)) / (2 * span);
    final at = (y - x) * r2;
    final ht = _halfAt(tt.clamp(0.0, 1.0), end, mid);
    if (tt >= 0 && tt <= 1 && at.abs() <= ht) {
      if (at >= -0.7 * ht && at <= -0.1 * ht) return 1;
      if (at > 0.6 * ht) return 2;
      return 0;
    }
    final tu = ((x - inset) - (y - 1 + inset)) / (2 * span);
    final au = (x + y - 1) * r2;
    final hu = _halfAt(tu.clamp(0.0, 1.0), end, mid);
    if (tu >= 0 && tu <= 1 && au.abs() <= hu) {
      final cx = x - 0.015, cy = y - 0.085;
      final ct = ((cx - inset) + (cy - inset)) / (2 * span);
      final ca = (cy - cx) * r2;
      final shade =
          ct >= 0 &&
          ct <= 1 &&
          ca.abs() <= _halfAt(ct.clamp(0.0, 1.0), end, mid);
      final base =
          au >= -0.7 * hu && au <= -0.1 * hu ? 4 : (au > 0.6 * hu ? 5 : 3);
      return shade ? base + 8 : base;
    }
    return 6;
  }

  final out = <Color>[];
  for (var j = 0; j < k; j++) {
    for (var i = 0; i < k; i++) {
      final corner = k >= 4 && (i == 0 || i == k - 1) && (j == 0 || j == k - 1);
      final centre =
          k >= 4 && (2 * i - k + 1).abs() <= 1 && (2 * j - k + 1).abs() <= 1;
      final counts = List<int>.filled(16, 0);
      for (var sy = 0; sy < ss; sy++) {
        for (var sx = 0; sx < ss; sx++) {
          final x = (i + (sx + 0.5) / ss) / k;
          final y = (j + (sy + 0.5) / ss) / k;
          counts[part(x, y)]++;
        }
      }
      for (var t = 0; t < 4; t++) {
        Color of(int p) {
          final c = switch (p & 7) {
            0 => floss.top[t],
            1 => floss.lit[t],
            2 => floss.rim[t],
            3 => floss.under[t],
            4 => Color.lerp(floss.under[t], floss.lit[t], 0.65)!,
            5 => Color.lerp(floss.rim[t], floss.under[t], 0.25)!,
            _ => floss.gap,
          };
          return p >= 8 ? Color.lerp(c, floss.rim[t], 0.6)! : c;
        }

        final model = _mix([
          for (var p = 0; p < 16; p++)
            if (counts[p] > 0) (of(p), counts[p].toDouble()),
        ]);
        out.add(
          corner
              ? Color.lerp(floss.top[t], floss.gap, 0.45)!
              : (centre
                  ? floss.top[t]
                  : Color.lerp(floss.top[t], model, keep)!),
        );
      }
    }
  }
  return out;
});

/// Small and middle sizes: the chart on whole pixels, nothing anti-aliased.
///
/// Under three pixels a stitch ([grid] null) each stitch is a solid block of
/// its tone, blocks of mixed sizes when a stitch is not a whole number of
/// pixels (rounded outward from the centre so the piece stays symmetric).
/// From three pixels each stitch is a pixel-exact X. Either way the
/// backstitch is the one-pixel ring round the stitching, and three-quarter
/// stitches are pixel triangles once a stitch is two pixels across.
void _paintPixels(
  Canvas canvas,
  _Chart chart,
  _Floss floss,
  double px,
  _Grid? grid,
) {
  final xs = Int32List(_n + 1);
  final ys = Int32List(_n + 1);
  if (grid != null) {
    for (var i = 0; i <= _n; i++) {
      xs[i] = grid.cx + (i - 10) * grid.k;
      ys[i] = grid.base - (18 - i) * grid.k;
    }
  } else {
    final per = px / _n;
    final whole = per.floor();
    // Near a whole number of pixels every stitch gets exactly that many.
    final uniform = whole >= 1 && per - whole < 0.16;
    final cx = (px / 2).floor();
    // Every pixel, the outline ring included, inside 4..96: rounding may
    // thin an outermost row or column of stitches, never push it out.
    final lo = (px * 0.04).ceil() + 1;
    final hi = (px * 0.96).floor() - 1;
    final base = math.min((px * 0.9).round(), hi);
    for (var i = 0; i <= _n; i++) {
      final di = i - 10;
      xs[i] = (cx + (uniform ? di * whole : di.sign * (di.abs() * per).round()))
          .clamp(lo, hi);
      final up = 18 - i;
      ys[i] = (base - (uniform ? up * whole : (up * per).round())).clamp(
        lo,
        hi,
      );
    }
  }
  final size = px.ceil() + 2;
  // 1 where a pixel is stitched, 2 where it is backstitch.
  final cover = Uint8List(size * size);
  final byColour = <Color, List<double>>{};
  void put(int x, int y, Color color) {
    (byColour[color] ??= <double>[])
      ..add(x + 0.5)
      ..add(y + 0.5);
  }

  final k = grid?.k ?? 0;
  final shares = k >= 3 ? _stitchTemplate(k, floss) : null;
  final extra = <double>[];
  for (var r = 0; r < _n; r++) {
    for (var c = 0; c < _n; c++) {
      // The bead is knotted on below, not stitched.
      if (chart.beads[r * _n + c] == 1) continue;
      final kind = chart.kindAt(c, r);
      if (kind == _bare) continue;
      final w = xs[c + 1] - xs[c];
      final h = ys[r + 1] - ys[r];
      if (w <= 0 || h <= 0) continue;
      if (kind != _full && (w < 2 || h < 2)) continue;
      final t = chart.toneAt(c, r);
      final marked = chart.mark[r * _n + c] == 1 && shares == null;
      for (var j = 0; j < h; j++) {
        for (var i = 0; i < w; i++) {
          final fx = (i + 0.5) / w, fy = (j + 0.5) / h;
          final inside = switch (kind) {
            _lowerRight => fx + fy >= 1 - 1e-9,
            _lowerLeft => fy >= fx - 1e-9,
            _upperLeft => fx + fy <= 1 + 1e-9,
            _upperRight => fx >= fy - 1e-9,
            _ => true,
          };
          if (!inside) continue;
          final x = xs[c] + i, y = ys[r] + j;
          if (x < 1 || y < 1 || x >= size - 1 || y >= size - 1) continue;
          cover[y * size + x] = 1;
          if (marked) {
            extra
              ..add(x + 0.5)
              ..add(y + 0.5);
          } else if (shares != null) {
            put(x, y, shares[(j * k + i) * 4 + t]);
          } else if (kind == _full &&
              w >= 2 &&
              h >= 2 &&
              ((i == w - 1 && j == 0) || (i == 0 && j == h - 1))) {
            // The "/" leg under the "\": its two ends a shade down, so even
            // a two-pixel stitch keeps the slant of the cloth.
            put(x, y, floss.under[t]);
          } else {
            put(x, y, floss.top[t]);
          }
        }
      }
    }
  }
  // The bishop's bead. Charted as two stitches it reads as a bar at these
  // sizes, so it is knotted as one round of pixels instead: centred on the
  // piece's middle line (a pixel edge, so its width is even) and sitting
  // just above the point of the mitre with the outline between them. Under
  // three pixels a stitch it is a two-pixel dot.
  final knot = <double>[];
  final knotShade = <double>[];
  final knotLit = <double>[];
  if (chart.bead != null) {
    var c0 = _n, c1 = -1, row = 0;
    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        if (chart.beads[r * _n + c] == 0) continue;
        c0 = math.min(c0, c);
        c1 = math.max(c1, c);
        row = r;
      }
    }
    final mx = (xs[c0] + xs[c1 + 1]) ~/ 2;
    // The point of the mitre: the first stitched pixel under the bead in
    // the two middle columns.
    var point = ys[row];
    while (point < size - 1 &&
        cover[point * size + mx] == 0 &&
        cover[point * size + mx - 1] == 0) {
      point++;
    }
    final wide = grid == null ? 2 : 2 * k - 2;
    final tall = grid == null ? (px / _n >= 2 ? 2 : 1) : wide;
    // A shade over k - 1: the pixels inside make a round disc (rows of 2,
    // 4, 4, 2 at three pixels a stitch), never a square or a lopsided one.
    final radius = grid == null ? double.infinity : k - 0.9;
    final bottom = point - 2;
    final top = bottom - tall + 1;
    final cy = top + tall / 2;
    for (var y = top; y <= bottom; y++) {
      for (var x = mx - wide ~/ 2; x < mx + wide ~/ 2; x++) {
        if (x < 1 || y < 1 || x >= size - 1 || y >= size - 1) continue;
        final dx = x + 0.5 - mx, dy = y + 0.5 - cy;
        if (dx * dx + dy * dy > radius * radius) continue;
        cover[y * size + x] = 1;
        final lit =
            grid == null
                ? tall == 2 && x == mx - 1 && y == top
                : x == mx - k ~/ 2 && y == cy.round() - k ~/ 2;
        final shaded = grid != null && dx + dy > 0.75 * radius;
        (lit ? knotLit : (shaded ? knotShade : knot))
          ..add(x + 0.5)
          ..add(y + 0.5);
      }
    }
  }
  // The backstitch: every bare pixel beside the stitching.
  final ring = <double>[];
  for (var y = 1; y < size - 1; y++) {
    for (var x = 1; x < size - 1; x++) {
      if (cover[y * size + x] != 0) continue;
      if (cover[y * size + x - 1] == 1 ||
          cover[y * size + x + 1] == 1 ||
          cover[(y - 1) * size + x] == 1 ||
          cover[(y + 1) * size + x] == 1) {
        cover[y * size + x] = 2;
        ring
          ..add(x + 0.5)
          ..add(y + 0.5);
      }
    }
  }
  final shadow = <double>[];
  final bands = <double>[];
  if (grid != null) {
    // A one-pixel shadow down and to the right, outline included.
    for (var y = 1; y < size; y++) {
      for (var x = 1; x < size; x++) {
        if (cover[y * size + x] == 0 && cover[(y - 1) * size + x - 1] != 0) {
          shadow
            ..add(x + 0.5)
            ..add(y + 0.5);
        }
      }
    }
    // Collars and plinths: a row of pixels along the line, on the same row
    // as the outline it carries on from. Laid above the line, it runs over
    // the one-pixel tip of a three-quarter stitch to meet that outline.
    for (final (x0, y0, x1, _) in chart.detail) {
      final line = y0.round();
      final raised = chart.bandsOnTop.contains(line);
      final y = ys[line] - (raised ? 1 : 0);
      var from = xs[x0.round()];
      var to = xs[x1.round()];
      if (raised && from >= 2 && to + 1 < size) {
        final row = y * size;
        if (cover[row + from - 1] == 1 && cover[row + from - 2] == 2) from--;
        if (cover[row + to] == 1 && cover[row + to + 1] == 2) to++;
      }
      for (var x = from; x < to; x++) {
        bands
          ..add(x + 0.5)
          ..add(y + 0.5);
      }
    }
    // Slits: a pixel diagonal, hole to hole.
    for (final (x0, y0, x1, y1) in chart.cuts) {
      final sx = (x1 - x0).sign.toInt(), sy = (y1 - y0).sign.toInt();
      final ax = xs[x0.round()] + (sx < 0 ? -1 : 0);
      final ay = ys[y0.round()] + (sy < 0 ? -1 : 0);
      for (var s = 0; s < k; s++) {
        extra
          ..add(ax + sx * s + 0.5)
          ..add(ay + sy * s + 0.5);
      }
    }
    // The eye: a knot of pixels centred in its stitch, one pixel in three,
    // two in four, three in five.
    final eye = chart.eye;
    if (eye != null) {
      final e = (k / 2).round();
      final ex = xs[(eye.dx / _u - 0.5).round()] + (k - e) ~/ 2;
      final ey = ys[(eye.dy / _u - 0.5).round()] + (k - e) ~/ 2;
      for (var y = ey; y < ey + e; y++) {
        for (var x = ex; x < ex + e; x++) {
          extra
            ..add(x + 0.5)
            ..add(y + 0.5);
        }
      }
    }
  }

  final f = 100 / px;
  final paint =
      Paint()
        ..isAntiAlias = false
        ..strokeCap = StrokeCap.square
        ..strokeWidth = f;
  void draw(List<double> pts, Color color) {
    if (pts.isEmpty) return;
    canvas.drawRawPoints(
      PointMode.points,
      Float32List.fromList([for (final v in pts) v * f]),
      paint..color = color,
    );
  }

  draw(shadow, const Color(0x3D120D08));
  byColour.forEach((color, pts) => draw(pts, color));
  draw(knot, floss.top[1]);
  draw(knotShade, floss.rim[1]);
  draw(knotLit, floss.lit[0]);
  draw(bands, floss.band);
  draw(ring, floss.back);
  draw(extra, floss.back);
}

/// A blend of colours by weight.
Color _mix(List<(Color, double)> parts) {
  var r = 0.0, g = 0.0, b = 0.0, w = 0.0;
  for (final (c, s) in parts) {
    r += c.r * s;
    g += c.g * s;
    b += c.b * s;
    w += s;
  }
  return Color.from(alpha: 1, red: r / w, green: g / w, blue: b / w);
}

// ---------------------------------------------------------------- board

/// The board surface, [side] device pixels square: one piece of flax Aida,
/// twenty blocks to a square, the dark squares worked in indigo half-stitch
/// and, on large boards, a running stitch where squares meet. Baked once per
/// size; each square is one of four pre-woven tiles, so the board is
/// sixty-four image draws and a few paths however fine its weave.
void paintCrossStitchBoard(Canvas canvas, double side) {
  final sq = side / 8;
  final cell = sq / _n;
  if (cell < 3) {
    _paintFeedBoard(canvas, side, sq);
    return;
  }
  final tiles = _Tiles.of(sq);
  final rng = math.Random(41);
  final paint = Paint()..filterQuality = FilterQuality.none;
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      final light = (file + rank).isOdd;
      final set = light ? tiles.bare : tiles.worked;
      canvas.drawImage(
        set[rng.nextInt(set.length)],
        Offset(file * sq, (7 - rank) * sq),
        paint,
      );
    }
  }
  if (cell >= 5.5) _paintRunningStitch(canvas, sq, cell);
}

/// Feed-card boards: under three pixels a block the weave is finer than the
/// screen. The squares keep the colour the cloth reads at from across a room
/// and the indigo keeps the slant of its half-stitch, one faint "/" every
/// two pixels.
void _paintFeedBoard(Canvas canvas, double side, double sq) {
  canvas.drawRect(
    Rect.fromLTWH(0, 0, side, side),
    Paint()..color = _Cloth.linenFar,
  );
  final dark = Path();
  final slant = <double>[];
  for (var rank = 0; rank < 8; rank++) {
    for (var file = 0; file < 8; file++) {
      if ((file + rank).isOdd) continue;
      final x0 = file * sq;
      final y0 = (7 - rank) * sq;
      dark.addRect(Rect.fromLTWH(x0, y0, sq, sq));
      // "/" lines across the square, two pixels apart.
      for (var d = 2.0; d < 2 * sq; d += 2) {
        final ax = x0 + math.max(0.0, d - sq);
        final ay = y0 + math.min(d, sq);
        final bx = x0 + math.min(d, sq);
        final by = y0 + math.max(0.0, d - sq);
        slant.addAll([ax, ay, bx, by]);
      }
    }
  }
  canvas.drawPath(dark, Paint()..color = _Cloth.indigoFar);
  canvas.save();
  canvas.clipPath(dark);
  canvas.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(slant),
    Paint()
      ..strokeWidth = 0.8
      ..color = const Color(0x1C929FB5),
  );
  canvas.restore();
}

/// Flax thread over two blocks and under two along every line where squares
/// meet, as thick as a piece's floss and lying a thread's height off the
/// cloth; the corners where four squares meet are left clear.
void _paintRunningStitch(Canvas c, double sq, double cell) {
  final mid = cell * 0.165;
  final end = cell * 0.05;
  final inset = cell * 0.06;
  final body = Path();
  final lit = Path();
  final rim = Path();
  final glints = Path();
  final fine = cell >= 8;
  void stitch(Offset a, Offset b) {
    final d = (b - a) / (b - a).distance;
    final p = a + d * inset;
    final q = b - d * inset;
    final n = _normal(d);
    // The lit side faces up on a level stitch and left on an upright one:
    // the negative side of the normal in both.
    body.addPath(_band(p, q, n, end, mid, -end, -mid), Offset.zero);
    lit.addPath(
      _band(p, q, n, -end * 0.1, -mid * 0.12, -end * 0.7, -mid * 0.66),
      Offset.zero,
    );
    rim.addPath(_band(p, q, n, end, mid, end * 0.5, mid * 0.55), Offset.zero);
    if (fine) {
      final (g, _) = _ply(p, q, end, mid, const [0.22, 0.5, 0.78], cell);
      glints.addPath(g, Offset.zero);
    }
  }

  for (var i = 1; i < 8; i++) {
    final line = i * sq;
    for (var s = 0; s < 8; s++) {
      for (var k = 1; k < _n - 1; k += 4) {
        final t0 = s * sq + k * cell;
        final t1 = t0 + 2 * cell;
        stitch(Offset(line, t1), Offset(line, t0));
        stitch(Offset(t0, line), Offset(t1, line));
      }
    }
  }
  c.drawPath(
    body.shift(Offset(cell * 0.06, cell * 0.12)),
    Paint()..color = const Color(0x52080A10),
  );
  c.drawPath(body, Paint()..color = _Cloth.runner);
  c.drawPath(rim, Paint()..color = _Cloth.runnerRim);
  c.drawPath(lit, Paint()..color = _Cloth.runnerLit);
  if (fine) {
    c.drawPath(
      glints,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cell * 0.05
        ..color = const Color(0x8CFFFFFF),
    );
  }
}

/// Pre-woven squares for one board size: bare cloth and worked cloth, two of
/// each so neighbouring squares are not identical.
final class _Tiles {
  _Tiles._(this.bare, this.worked);

  final List<Image> bare;
  final List<Image> worked;

  static final LinkedHashMap<double, _Tiles> _cache = LinkedHashMap();

  static _Tiles of(double sq) {
    final hit = _cache.remove(sq);
    if (hit != null) {
      _cache[sq] = hit;
      return hit;
    }
    final tiles = _Tiles._(
      [for (var i = 0; i < 2; i++) _weave(sq, 100 + i, false)],
      [for (var i = 0; i < 2; i++) _weave(sq, 200 + i, true)],
    );
    _cache[sq] = tiles;
    // Not disposed: a baked board picture may still be drawing them.
    if (_cache.length > 3) _cache.remove(_cache.keys.first);
    return tiles;
  }
}

/// One square of Aida, [sq] pixels across, worked in half-stitch when
/// [worked]. The blocks, their relief, the weave inside them and the holes
/// are a few batched point and line draws; the half-stitches are merged
/// paths.
Image _weave(double sq, int seed, bool worked) {
  final size = sq.ceil();
  final cell = sq / _n;
  final rng = math.Random(seed);
  final recorder = PictureRecorder();
  final c = Canvas(recorder);
  final all = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  if (worked) {
    c.drawRect(all, Paint()..color = _Cloth.ground);
    _halfStitch(c, cell, rng);
  } else {
    _linen(c, all, cell, rng);
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(size, size);
  picture.dispose();
  return image;
}

/// Bare Aida. Each block is a little pillow of thread between four holes:
/// its top and left rise to the light, its bottom and right dip into the
/// channel where the bundles pass under each other. Inside it the top
/// bundle shows its threads, warp and weft alternating block to block (the
/// basket weave). Below seven pixels a block the holes and channels fade
/// back, so the cloth reads as cloth and never as ruled paper.
void _linen(Canvas c, Rect all, double cell, math.Random rng) {
  c.drawRect(all, Paint()..color = _Cloth.linen);
  final relief = 0.55 + 0.45 * _smooth(4, 7, cell);
  final grain = _smooth(5, 9, cell);
  final depth = 0.32 + 0.68 * _smooth(4.5, 7.5, cell);
  final lighter = <double>[];
  final darker = <double>[];
  final lit = <double>[];
  final shaded = <double>[];
  final threads = <double>[];
  for (var r = 0; r < _n; r++) {
    for (var col = 0; col < _n; col++) {
      final x = col * cell;
      final y = r * cell;
      final roll = rng.nextDouble();
      if (roll < 0.2) {
        lighter.addAll([x + cell / 2, y + cell / 2]);
      } else if (roll > 0.8) {
        darker.addAll([x + cell / 2, y + cell / 2]);
      }
      final a = cell * 0.22;
      final b = cell * 0.78;
      final high = cell * 0.18;
      final low = cell * 0.84;
      lit.addAll([
        x + a,
        y + high,
        x + b,
        y + high,
        x + high,
        y + a,
        x + high,
        y + b,
      ]);
      shaded.addAll([
        x + a,
        y + low,
        x + b,
        y + low,
        x + low,
        y + a,
        x + low,
        y + b,
      ]);
      if ((r + col).isEven) {
        for (final f in const [0.4, 0.62]) {
          threads.addAll([x + a, y + cell * f, x + b, y + cell * f]);
        }
      } else {
        for (final f in const [0.4, 0.62]) {
          threads.addAll([x + cell * f, y + a, x + cell * f, y + b]);
        }
      }
    }
  }
  final block =
      Paint()
        ..strokeCap = StrokeCap.square
        ..strokeWidth = cell * 0.78;
  c.drawRawPoints(
    PointMode.points,
    Float32List.fromList(lighter),
    block..color = const Color(0x2EEDEFE2),
  );
  c.drawRawPoints(
    PointMode.points,
    Float32List.fromList(darker),
    block..color = const Color(0x247A7D69),
  );
  final edge =
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.7, cell * 0.16);
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(lit),
    edge..color = _Cloth.linenLit.withValues(alpha: 0.62 * relief),
  );
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(shaded),
    edge..color = _Cloth.channel.withValues(alpha: 0.75 * relief * depth),
  );
  if (grain > 0) {
    c.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(threads),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.5, cell * 0.07)
        ..color = _Cloth.channel.withValues(alpha: 0.5 * grain),
    );
  }
  // Slubs: here and there a thicker stretch of flax runs across a few
  // blocks.
  final slubs = <double>[];
  for (var k = 0; k < 4; k++) {
    final along = rng.nextBool();
    final lane = (rng.nextInt(_n) + 0.5) * cell;
    final from = rng.nextInt(_n - 6) * cell;
    final to = from + (3 + rng.nextInt(4)) * cell;
    slubs.addAll(along ? [from, lane, to, lane] : [lane, from, lane, to]);
  }
  c.drawRawPoints(
    PointMode.lines,
    Float32List.fromList(slubs),
    Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cell * 0.34
      ..color = const Color(0x1A5F624F),
  );
  // The holes, at every block corner. Tiles share their edge holes: each
  // draws its half.
  final holes = Float32List((_n + 1) * (_n + 1) * 2);
  var i = 0;
  for (var r = 0; r <= _n; r++) {
    for (var col = 0; col <= _n; col++) {
      holes[i++] = col * cell;
      holes[i++] = r * cell;
    }
  }
  c.drawRawPoints(
    PointMode.points,
    holes,
    Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = cell * 0.25
      ..color = _Cloth.hole.withValues(alpha: 0.78 * depth),
  );
}

/// Indigo half-stitch over every block: the under leg of a cross, alone,
/// laid in two strands so it nearly fills the block, the cloth between the
/// legs in their shadow.
void _halfStitch(Canvas c, double cell, math.Random rng) {
  final variants = [for (var i = 0; i < 3; i++) _halfLeg(cell, rng)];
  final shades = [Path(), Path(), Path()];
  final lit = Path();
  final rim = Path();
  final glints = Path();
  final fine = cell >= 7;
  for (var r = 0; r < _n; r++) {
    for (var col = 0; col < _n; col++) {
      final v = variants[rng.nextInt(3)];
      final o = Offset(col * cell, r * cell);
      shades[rng.nextInt(3)].addPath(v[0], o);
      lit.addPath(v[1], o);
      rim.addPath(v[2], o);
      if (fine) glints.addPath(v[3], o);
    }
  }
  final fill = Paint();
  const dips = [1.0, 1.07, 0.93];
  for (var k = 0; k < 3; k++) {
    final t = dips[k];
    fill.color = Color.from(
      alpha: 1,
      red: (_Cloth.indigo.r * t).clamp(0.0, 1.0),
      green: (_Cloth.indigo.g * t).clamp(0.0, 1.0),
      blue: (_Cloth.indigo.b * t).clamp(0.0, 1.0),
    );
    c.drawPath(shades[k], fill);
  }
  c.drawPath(rim, fill..color = _Cloth.indigoRim);
  c.drawPath(lit, fill..color = _Cloth.indigoLit);
  if (fine) {
    c.drawPath(
      glints,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cell * 0.05
        ..color = _Cloth.indigoGlint,
    );
  }
}

/// One half-stitch leg in a block of side [s]: body, lit side, shaded rim,
/// ply glints.
List<Path> _halfLeg(double s, math.Random rng) {
  final inset = s * (0.03 + rng.nextDouble() * 0.02);
  final mid = s * 0.29 * (0.95 + rng.nextDouble() * 0.1);
  final end = s * 0.05;
  final a = Offset(inset, s - inset);
  final b = Offset(s - inset, inset);
  final n = _normal((b - a) / (b - a).distance);
  final (glints, _) = _ply(a, b, end, mid, const [0.25, 0.5, 0.75], s);
  return [
    _band(a, b, n, end, mid, -end, -mid),
    _band(a, b, n, -end * 0.15, -mid * 0.18, -end * 0.75, -mid * 0.7),
    _band(a, b, n, end, mid, end * 0.55, mid * 0.6),
    glints,
  ];
}
