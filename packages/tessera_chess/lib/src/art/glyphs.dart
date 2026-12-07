import 'dart:ui';

import 'svg_path.dart';

/// Vector geometry of one piece in a 100 x 100 box (y down, base at y = 90).
///
/// Everything is SVG path data so the same strings can be edited in a
/// vector tool and rendered by a browser (`new Path2D(d)`).
final class PieceGlyph {
  const PieceGlyph({
    required this.parts,
    this.cuts = const [],
    this.shade = defaultShade,
    this.seams = const [],
    this.details = const [],
  });

  /// Filled shapes; their union is the silhouette.
  final List<String> parts;

  /// Shapes punched out of the silhouette (eye, mitre slit).
  final List<String> cuts;

  /// Region of the silhouette in shadow. Light comes from the upper left.
  final String shade;

  /// Open strokes where two parts meet (collar edges). Drawn from medium
  /// sizes up, they give the flat silhouette its construction.
  final List<String> seams;

  /// Ornament strokes (mane, mouth) drawn only at large sizes.
  final List<String> details;

  static const String defaultShade = 'M53 0 H100 V100 H57 Z';
}

/// Geometry resolved into [Path]s once, then reused for every atlas size.
final class ResolvedGlyph {
  ResolvedGlyph(PieceGlyph glyph)
    : body = _silhouette(glyph),
      shade = parseSvgPath(glyph.shade),
      seams = _joined(glyph.seams),
      details = _joined(glyph.details) {
    lit = Path.combine(PathOperation.difference, body, shade);
    shaded = Path.combine(PathOperation.intersect, body, shade);
  }

  final Path body;
  final Path shade;
  final Path seams;
  final Path details;
  late final Path lit;
  late final Path shaded;

  static Path _silhouette(PieceGlyph g) {
    var body = parseSvgPath(g.parts.first);
    for (final d in g.parts.skip(1)) {
      body = Path.combine(PathOperation.union, body, parseSvgPath(d));
    }
    for (final d in g.cuts) {
      body = Path.combine(PathOperation.difference, body, parseSvgPath(d));
    }
    return body;
  }

  static Path _joined(List<String> ds) {
    final p = Path();
    for (final d in ds) {
      p.addPath(parseSvgPath(d), Offset.zero);
    }
    return p;
  }
}

String _circle(double cx, double cy, double r) =>
    'M${cx - r} $cy A$r $r 0 1 0 ${cx + r} $cy A$r $r 0 1 0 ${cx - r} $cy Z';

String _plinth(double left, double right) =>
    'M$left 90 V86 Q$left 82 ${left + 4} 82 H${right - 4} Q$right 82 $right 86 V90 Z';

const String _step = 'M26 83 V79 Q26 77 28 77 H72 Q74 77 74 79 V83 Z';

/// "Facet": Chessever's first set. Familiar silhouettes so players read them
/// instantly, cut chunky and low so they survive a 20 px game card.
abstract final class FacetGeometry {
  static final PieceGlyph pawn = PieceGlyph(
    parts: [
      _plinth(24, 76),
      'M35 83 C37 72 41 63 44 55 H56 C59 63 63 72 65 83 Z',
      'M37 56 V53 Q37 49 41 49 H59 Q63 49 63 53 V56 Z',
      _circle(50, 35.5, 14),
    ],
    seams: const ['M39 49.5 H61', 'M39 56 H61', 'M28 82.5 H72'],
  );

  static final PieceGlyph knight = PieceGlyph(
    parts: [
      _plinth(20, 80),
      _step,
      'M71 78 C75 64 76 50 72 38 C69 28 64 21 58 17 L56 7.5 L50 15 '
          'C41 16 33 22 28 30 L18 46 C15 50 16 56 22 57 L31 57 '
          'C36 57 40 55 43 52 C45 57 43 64 39 69 C36 73 33 76 31 78 Z',
    ],
    cuts: [_circle(38.5, 29.5, 3.3)],
    shade: 'M59 0 H100 V100 H64 Z',
    seams: const ['M28 77.5 H72', 'M24 82.5 H76'],
    details: const [
      'M66.5 27 L61.5 31.5',
      'M71.5 39.5 L65.5 43',
      'M73.5 52.5 L67.5 55',
      'M73.5 65 L68 66.5',
      'M19.5 53 L27 52.5',
    ],
  );

  static final PieceGlyph bishop = PieceGlyph(
    parts: [
      _plinth(22, 78),
      'M35 83 C37 73 40 66 43 60 H57 C60 66 63 73 65 83 Z',
      'M36 61 V58 Q36 55 39 55 H61 Q64 55 64 58 V61 Z',
      'M50 17 C59 23 67 32 67 42 C67 51 60 56 50 56 '
          'C40 56 33 51 33 42 C33 32 41 23 50 17 Z',
      _circle(50, 12, 5.5),
    ],
    cuts: const ['M56.5 25 L61.5 29.5 L48.5 43.5 L43.5 39 Z'],
    seams: const ['M37 55.5 H63', 'M38 61 H62', 'M26 82.5 H74'],
  );

  static final PieceGlyph rook = PieceGlyph(
    parts: [
      _plinth(20, 80),
      'M25 83 V79 Q25 77 27 77 H73 Q75 77 75 79 V83 Z',
      'M31 78 L34 38 H66 L69 78 Z',
      'M29 40 V35 Q29 33 31 33 H69 Q71 33 71 35 V40 Z',
      'M27 34 V18 Q27 16 29 16 H37 Q39 16 39 18 V23 H45 V18 Q45 16 47 16 '
          'H53 Q55 16 55 18 V23 H61 V18 Q61 16 63 16 H71 Q73 16 73 18 V34 Z',
    ],
    seams: const [
      'M29.5 33.5 H70.5',
      'M30 40 H70',
      'M27 77.5 H73',
      'M24 82.5 H76',
    ],
  );

  static final PieceGlyph queen = PieceGlyph(
    parts: [
      _plinth(18, 82),
      'M34 83 C36 73 39 66 41 60 H59 C61 66 64 73 66 83 Z',
      'M33 61 V57 Q33 54 36 54 H64 Q67 54 67 57 V61 Z',
      'M31 55 L21 26 L32 38 L35 18 L43 33 L50 12 L57 33 L65 18 L68 38 '
          'L79 26 L69 55 Z',
      _circle(21, 24, 4.6),
      _circle(35, 16, 4.6),
      _circle(50, 10, 5),
      _circle(65, 16, 4.6),
      _circle(79, 24, 4.6),
    ],
    seams: const ['M34 54.5 H66', 'M35 61 H65', 'M22 82.5 H78'],
  );

  static final PieceGlyph king = PieceGlyph(
    parts: [
      _plinth(18, 82),
      'M34 83 C36 73 39 66 41 60 H59 C61 66 64 73 66 83 Z',
      'M33 61 V57 Q33 54 36 54 H64 Q67 54 67 57 V61 Z',
      'M27 33 C34 23 66 23 73 33 L65 55 H35 Z',
      'M46 4 H54 V10 H60 V17 H54 V26 H46 V17 H40 V10 H46 Z',
    ],
    seams: const ['M34 54.5 H66', 'M35 61 H65', 'M22 82.5 H78'],
    details: const ['M31.5 40 C42 36.5 58 36.5 68.5 40'],
  );

  /// Pawn, knight, bishop, rook, queen, king.
  static final List<PieceGlyph> all = [pawn, knight, bishop, rook, queen, king];
}
