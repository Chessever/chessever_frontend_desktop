import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'images.dart';
import 'piece_set.dart';
import 'sets/crossstitch.dart';
import 'sets/bauhaus.dart';
import 'sets/marble.dart';
import 'sets/felt.dart';
import 'sets/leaded.dart';
import 'sets/machined.dart';
import 'sets/cloisonne.dart';
import 'sets/delft.dart';
import 'sets/woodcut.dart';

/// The material of the board's squares.
enum TesseraSurface {
  /// Two flat colors. Needs no shader, and is baked into a shared texture
  /// like the other materials.
  flat,

  /// Flat squares with fine grain and a tile-to-tile tone shift.
  grain,

  /// Poured stone with colored chips.
  terrazzo,

  /// Ink wash on paper, with hand-pulled square edges.
  ink,

  /// Paper tiles pasted on a card, each folded once corner to corner. Paper
  /// boards also mark the game the way paper would: the last move turns a
  /// corner down, a check cuts the king's tile open, a captured piece folds
  /// shut, a promoted pawn turns over. Pair with [TesseraPieceSet.kirigami].
  paper,
}

/// Colors and material of a board, independent of the pieces.
@immutable
final class TesseraBoardTheme {
  const TesseraBoardTheme({
    required this.id,
    required this.light,
    required this.dark,
    this.surface = TesseraSurface.flat,
    this.chips = const [
      Color(0xFF2F8FA6),
      Color(0xFFC4704E),
      Color(0xFF2A2826),
    ],
    this.grain = 0.03,
    this.seed = 0,
    this.lastMove = const Color(0x7AA8E4F0),
    this.selected = const Color(0x6690D8EA),
    this.check = const Color(0xFFF5453A),
    this.destination = const Color(0x4D0B0A09),
    this.veil = const Color(0x480B0A09),
    this.premove = const Color(0x470B0A09),
    this.backing = const Color(0xFF5A4639),
    this.paintSurface,
    this.image,
    this.colorFilter,
    this.lastMoveOrigin,
    this.lastMoveImage,
    this.selectedImage,
    this.coordinateStyle = TesseraCoordinateStyle.tessera,
    this.seams = false,
    this.arrows = const [
      Color(0xD90FB4E5),
      Color(0xD9F5453A),
      Color(0xD9E9A93B),
      Color(0xD945C86E),
    ],
  });

  /// A flat board, for matching an existing color setting.
  const TesseraBoardTheme.flat({
    required String id,
    required Color light,
    required Color dark,
    Color lastMove = const Color(0x7AA8E4F0),
  }) : this(id: id, light: light, dark: dark, lastMove: lastMove);

  /// A board whose surface is an image (a wood or marble texture, say),
  /// scaled to cover the board. [light] and [dark] are the colors the image
  /// reads as: the coordinates and the board shown while the image loads
  /// use them.
  const TesseraBoardTheme.image({
    required String id,
    required ImageProvider image,
    required Color light,
    required Color dark,
    Color lastMove = const Color(0x7AA8E4F0),
  }) : this(
         id: id,
         light: light,
         dark: dark,
         lastMove: lastMove,
         image: image,
       );

  /// Stable key used by the surface cache. Two themes with the same id must
  /// paint the same surface.
  final String id;
  final Color light;
  final Color dark;
  final TesseraSurface surface;

  /// Three chip colors for [TesseraSurface.terrazzo].
  final List<Color> chips;

  /// Grain amplitude (0 disables it).
  final double grain;

  /// Changes the noise pattern without changing the material.
  final double seed;

  /// Tint over both squares of the last move (the origin gets 60% of it).
  final Color lastMove;
  final Color selected;
  final Color check;

  /// Dots on legal destination squares.
  final Color destination;

  /// Dims the board behind the promotion picker, light enough that black
  /// pieces on dark squares stay readable while the choice is made.
  final Color veil;

  /// Paints a custom board surface into a `side` x `side` canvas in device
  /// pixels: eight squares a row, a dark square at the bottom left as on
  /// every board, whichever side is at the bottom. Baked once per size and
  /// shared by every board with this theme, so it may be detailed; it never
  /// runs per frame. Takes precedence over [surface].
  final void Function(Canvas canvas, double side)? paintSurface;

  /// An image painted as the board's surface, scaled to cover it. Baked
  /// once per size and shared like every surface. Takes precedence over
  /// [surface] (not over [paintSurface]). While it loads, the board shows
  /// flat [light] and [dark] squares.
  final ImageProvider? image;

  /// Applied to the surface when it is baked (a hue or brightness shift, a
  /// desaturation). It costs nothing per frame: no layer, no filter pass.
  final ColorFilter? colorFilter;

  /// Tint of the last move's origin square. Null: 60% of [lastMove].
  final Color? lastMoveOrigin;

  /// Drawn over both squares of the last move, over [lastMove]'s tint.
  final ImageProvider? lastMoveImage;

  /// Drawn over the selected square, over [selected]'s tint.
  final ImageProvider? selectedImage;

  /// How rank and file labels look and where they sit.
  final TesseraCoordinateStyle coordinateStyle;

  /// Draws a [TesseraSurface.flat] board one square at a time, each square
  /// antialiased on its own, as boards built from 64 rectangles do. Where
  /// a square's edge falls between device pixels, the two squares sharing
  /// it then each cover part of that pixel and a trace of what is under
  /// the board shows through. Only for matching such a board pixel for
  /// pixel; the default fills the board and lays the dark squares on it,
  /// with no seams. Costs nothing per frame either way: the surface is
  /// baked once per size.
  final bool seams;

  /// Whether this theme paints from images that may still be loading.
  bool get usesImages =>
      image != null || lastMoveImage != null || selectedImage != null;

  /// Loads every image this theme paints from (see
  /// [TesseraPieceSet.precache]).
  Future<void> precache() async {
    await Future.wait([
      for (final provider in [image, lastMoveImage, selectedImage])
        if (provider != null) TesseraImage.of(provider).load(),
    ]);
  }

  /// The card under a [TesseraSurface.paper] board's tiles, seen where a
  /// corner turns down or a tile is cut. Unused by other surfaces.
  final Color backing;

  /// Both squares of a queued premove: a darker wash than the last move, so
  /// a pending move reads as pressed into the board rather than played.
  final Color premove;

  /// Arrow and ring colors: plain, Shift, Alt, Ctrl/Cmd.
  final List<Color> arrows;

  /// Brand teal on pale mineral, fine grain.
  static const TesseraBoardTheme tide = TesseraBoardTheme(
    id: 'tide',
    light: Color(0xFFDCE4E2),
    dark: Color(0xFF4F7F8B),
    surface: TesseraSurface.grain,
    grain: 0.035,
    seed: 1,
    veil: Color(0x4A0C2328),
    premove: Color(0x520C2328),
  );

  /// Warm poured stone with teal, terracotta and charcoal chips.
  static const TesseraBoardTheme terrazzo = TesseraBoardTheme(
    id: 'terrazzo',
    light: Color(0xFFE7E3DC),
    dark: Color(0xFF5E5B55),
    surface: TesseraSurface.terrazzo,
    grain: 0.025,
    seed: 2,
    veil: Color(0x4A2B2621),
    premove: Color(0x4D2B2621),
    lastMove: Color(0x66D9A441),
    selected: Color(0x59D9A441),
  );

  /// Diluted ink on paper; the last move is stamped in seal red.
  static const TesseraBoardTheme ink = TesseraBoardTheme(
    id: 'ink',
    light: Color(0xFFECEAE3),
    dark: Color(0xFF6F675E),
    surface: TesseraSurface.ink,
    grain: 0.03,
    seed: 3,
    veil: Color(0x4A2E2620),
    premove: Color(0x4D2E2620),
    lastMove: Color(0x52C2452D),
    selected: Color(0x47C2452D),
    check: Color(0xFFD8341C),
  );

  /// The tide palette without a shader, for the cheapest possible board.
  static const TesseraBoardTheme tideFlat = TesseraBoardTheme.flat(
    id: 'tide-flat',
    light: Color(0xFFDCE4E2),
    dark: Color(0xFF4F7F8B),
  );

  /// Fired-clay and madder papers on a brown card.
  static const TesseraBoardTheme kraft = TesseraBoardTheme(
    id: 'kraft',
    light: Color(0xFFC88B6A),
    dark: Color(0xFF8A4535),
    backing: Color(0xFF573226),
    surface: TesseraSurface.paper,
    selected: Color(0x52FFE9C9),
    destination: Color(0x521E120C),
    premove: Color(0x591E120C),
    veil: Color(0x4A1E120C),
    check: Color(0xFFE0533A),
  );

  /// Celadon and sage papers: the familiar green board, cut from paper.
  static const TesseraBoardTheme sage = TesseraBoardTheme(
    id: 'sage',
    light: Color(0xFF98A483),
    dark: Color(0xFF5A7052),
    backing: Color(0xFF343F2E),
    surface: TesseraSurface.paper,
    selected: Color(0x52FFFBE0),
    destination: Color(0x52141C12),
    premove: Color(0x59141C12),
    veil: Color(0x4A141C12),
  );

  /// Mist and slate papers: the familiar blue-grey board, cut from paper.
  static const TesseraBoardTheme slate = TesseraBoardTheme(
    id: 'slate',
    light: Color(0xFF96A7AE),
    dark: Color(0xFF536A76),
    backing: Color(0xFF313B43),
    surface: TesseraSurface.paper,
    selected: Color(0x52F4FBFF),
    destination: Color(0x52101820),
    premove: Color(0x59101820),
    veil: Color(0x4A101820),
  );

  /// The Woodcut board: see `lib/src/art/sets/woodcut.dart`.
  static const TesseraBoardTheme woodcut = woodcutBoard;

  /// The Delft board: see `lib/src/art/sets/delft.dart`.
  static const TesseraBoardTheme delft = delftBoard;

  /// The Cloisonné board: see `lib/src/art/sets/cloisonne.dart`.
  static const TesseraBoardTheme cloisonne = cloisonneBoard;

  /// The Machined board: see `lib/src/art/sets/machined.dart`.
  static const TesseraBoardTheme machined = machinedBoard;

  /// The Leaded board: see `lib/src/art/sets/leaded.dart`.
  static const TesseraBoardTheme leaded = leadedBoard;

  /// The Felt board: see `lib/src/art/sets/felt.dart`.
  static const TesseraBoardTheme felt = feltBoard;

  /// The Marble board: see `lib/src/art/sets/marble.dart`.
  static const TesseraBoardTheme marble = marbleBoard;

  /// The Bauhaus board: see `lib/src/art/sets/bauhaus.dart`.
  static const TesseraBoardTheme bauhaus = bauhausBoard;

  /// The Cross-stitch board: see `lib/src/art/sets/crossstitch.dart`.
  static const TesseraBoardTheme crossstitch = crossstitchBoard;

  static const List<TesseraBoardTheme> all = [
    kraft,
    woodcut,
    delft,
    cloisonne,
    machined,
    leaded,
    felt,
    marble,
    bauhaus,
    crossstitch,
  ];

  @override
  bool operator ==(Object other) =>
      other is TesseraBoardTheme && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Where rank and file labels sit.
enum TesseraCoordinateLayout {
  /// Ranks down the left edge, files along the bottom edge.
  edges,

  /// The classic placement: each rank in the top-right corner of the
  /// right-hand file's square, each file in the bottom-left corner of the
  /// bottom rank's square.
  corners,
}

/// How a board's rank and file labels look.
@immutable
final class TesseraCoordinateStyle {
  const TesseraCoordinateStyle({
    this.layout = TesseraCoordinateLayout.edges,
    this.fontSize,
    this.fontWeight = FontWeight.w600,
    this.fontFamily,
    this.opacity = 0.82,
    this.inset,
  });

  /// Tessera's own labels: sized with the board.
  static const TesseraCoordinateStyle tessera = TesseraCoordinateStyle();

  /// The classic lichess labels: 10 px bold, each in the other square's
  /// color, 2 px in from the corner of its square.
  static const TesseraCoordinateStyle classic = TesseraCoordinateStyle(
    layout: TesseraCoordinateLayout.corners,
    fontSize: 10,
    fontWeight: FontWeight.bold,
    fontFamily: 'Roboto',
    opacity: 1,
    inset: 2,
  );

  final TesseraCoordinateLayout layout;

  /// Logical pixels; null scales the labels with the board.
  final double? fontSize;
  final FontWeight fontWeight;
  final String? fontFamily;

  /// Opacity of the label color (the other square's color).
  final double opacity;

  /// Logical pixels from the square's edge; null scales with the board.
  final double? inset;

  @override
  bool operator ==(Object other) =>
      other is TesseraCoordinateStyle &&
      other.layout == layout &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.fontFamily == fontFamily &&
      other.opacity == opacity &&
      other.inset == inset;

  @override
  int get hashCode =>
      Object.hash(layout, fontSize, fontWeight, fontFamily, opacity, inset);
}

/// A board theme and a piece set.
@immutable
final class TesseraTheme {
  const TesseraTheme({required this.board, required this.pieces});

  final TesseraBoardTheme board;
  final TesseraPieceSet pieces;

  static final TesseraTheme tide = TesseraTheme(
    board: TesseraBoardTheme.tide,
    pieces: TesseraPieceSet.facet,
  );

  static final TesseraTheme terrazzo = TesseraTheme(
    board: TesseraBoardTheme.terrazzo,
    pieces: TesseraPieceSet.facet,
  );

  static final TesseraTheme ink = TesseraTheme(
    board: TesseraBoardTheme.ink,
    pieces: TesseraPieceSet.ink,
  );

  /// Cut-paper pieces on the kraft paper board.
  static final TesseraTheme kirigami = TesseraTheme(
    board: TesseraBoardTheme.kraft,
    pieces: TesseraPieceSet.kirigami,
  );

  /// Woodcut pieces on their own board.
  static final TesseraTheme woodcut = TesseraTheme(
    board: TesseraBoardTheme.woodcut,
    pieces: TesseraPieceSet.woodcut,
  );

  /// Delft pieces on their own board.
  static final TesseraTheme delft = TesseraTheme(
    board: TesseraBoardTheme.delft,
    pieces: TesseraPieceSet.delft,
  );

  /// Cloisonné pieces on their own board.
  static final TesseraTheme cloisonne = TesseraTheme(
    board: TesseraBoardTheme.cloisonne,
    pieces: TesseraPieceSet.cloisonne,
  );

  /// Machined pieces on their own board.
  static final TesseraTheme machined = TesseraTheme(
    board: TesseraBoardTheme.machined,
    pieces: TesseraPieceSet.machined,
  );

  /// Leaded pieces on their own board.
  static final TesseraTheme leaded = TesseraTheme(
    board: TesseraBoardTheme.leaded,
    pieces: TesseraPieceSet.leaded,
  );

  /// Felt pieces on their own board.
  static final TesseraTheme felt = TesseraTheme(
    board: TesseraBoardTheme.felt,
    pieces: TesseraPieceSet.felt,
  );

  /// Marble pieces on their own board.
  static final TesseraTheme marble = TesseraTheme(
    board: TesseraBoardTheme.marble,
    pieces: TesseraPieceSet.marble,
  );

  /// Bauhaus pieces on their own board.
  static final TesseraTheme bauhaus = TesseraTheme(
    board: TesseraBoardTheme.bauhaus,
    pieces: TesseraPieceSet.bauhaus,
  );

  /// Cross-stitch pieces on their own board.
  static final TesseraTheme crossstitch = TesseraTheme(
    board: TesseraBoardTheme.crossstitch,
    pieces: TesseraPieceSet.crossstitch,
  );

  /// Every built-in world: a piece set on the board made for it. Each set
  /// also moves and sounds like its material.
  static final List<TesseraTheme> all = [
    kirigami,
    woodcut,
    delft,
    cloisonne,
    machined,
    leaded,
    felt,
    marble,
    bauhaus,
    crossstitch,
  ];

  /// Whether this theme paints from images that may still be loading.
  bool get usesImages => pieces.usesImages || board.usesImages;

  /// Loads every image the board and pieces paint from.
  Future<void> precache() =>
      Future.wait([board.precache(), pieces.precache()]);

  TesseraTheme copyWith({TesseraBoardTheme? board, TesseraPieceSet? pieces}) =>
      TesseraTheme(board: board ?? this.board, pieces: pieces ?? this.pieces);

  @override
  bool operator ==(Object other) =>
      other is TesseraTheme &&
      other.board == board &&
      identical(other.pieces, pieces);

  @override
  int get hashCode => Object.hash(board, pieces.id);
}
