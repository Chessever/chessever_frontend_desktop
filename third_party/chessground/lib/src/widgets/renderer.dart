import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../board_color_scheme.dart';
import '../board_settings.dart';
import '../models.dart';
import 'animation.dart';
import 'board_painter.dart';

/// Draws a board's background, highlights and pieces in place of
/// chessground's own painters.
///
/// [Chessboard] and [StaticChessboard] keep everything else as it is:
/// gestures, the dragged piece, the promotion selector, shapes, annotations,
/// the border and the brightness filter. The widget [build] returns takes
/// the place of the background, highlights, fading, static and translating
/// piece layers (and the rounded clip and shadow around the first two).
///
/// [build] returns null to keep chessground's own painters for a board.
abstract class ChessboardRenderer {
  /// Const constructor for subclasses.
  const ChessboardRenderer();

  /// The widget that draws [layers], or null to let chessground draw them.
  Widget? build(BuildContext context, ChessboardLayers layers);

  /// Whether the widget [build] returned for [layers] also draws
  /// [ChessboardLayers.shapes], above the pieces. chessground then leaves
  /// out its own shape widgets. False by default.
  bool drawsShapes(ChessboardLayers layers) => false;
}

/// Everything chessground's painters read to draw a board, for a
/// [ChessboardRenderer].
///
/// The listenables are the ones chessground's painters repaint from; a
/// renderer listens to the same ones and reads them at paint time.
@immutable
class ChessboardLayers {
  /// Creates the layer description of one board.
  const ChessboardLayers({
    required this.size,
    required this.orientation,
    required this.colorScheme,
    required this.pieceAssets,
    required this.coordinates,
    required this.showLastMove,
    required this.blindfoldMode,
    required this.pieceOrientationBehavior,
    required this.hue,
    required this.borderRadius,
    required this.boxShadow,
    required this.squareHighlights,
    required this.pieceRotations,
    required this.highlights,
    required this.pieces,
    required this.translatingPieces,
    required this.translationOrigins,
    required this.translation,
    required this.fadingPieces,
    required this.fade,
    required this.game,
    required this.draggedPieceSquare,
    required this.pendingPromotion,
    this.shapes = const [],
    this.pieceSprites = true,
    this.dropTarget,
  });

  /// Size of the board in logical pixels, excluding any border.
  final double size;

  /// Size of one square in logical pixels.
  double get squareSize => size / 8;

  /// Side by which the board is oriented.
  final Side orientation;

  /// The colors and highlights of the board.
  final ChessboardColorScheme colorScheme;

  /// The piece images.
  final PieceAssets pieceAssets;

  /// Whether coordinates are drawn on the board itself, from the
  /// orientation's coordinate background. False when a border draws them.
  final bool coordinates;

  /// Whether the last move is highlighted.
  final bool showLastMove;

  /// Whether pieces are hidden.
  final bool blindfoldMode;

  /// How pieces are oriented relative to the board.
  final PieceOrientationBehavior pieceOrientationBehavior;

  /// Hue rotation of the background, in degrees.
  final double hue;

  /// Corner radius of the background and highlights.
  final BorderRadiusGeometry borderRadius;

  /// Shadow behind the board.
  final List<BoxShadow> boxShadow;

  /// Highlights painted over the move highlights, under the pieces.
  final Map<Square, HighlightDetails> squareHighlights;

  /// Extra rotation in radians for the piece on a square.
  final Map<Square, double> pieceRotations;

  /// Selection, destinations, last move, premove and check.
  final BoardHighlightNotifier highlights;

  /// The pieces on the board.
  final ValueListenable<Pieces> pieces;

  /// The pieces moving, keyed by destination square.
  final ValueListenable<TranslatingPieces> translatingPieces;

  /// Fractional start squares of moves that interrupted others.
  final ValueListenable<Map<Square, Offset>> translationOrigins;

  /// Progress of the moving pieces, already eased.
  final Animation<double> translation;

  /// The pieces fading out, keyed by square.
  final ValueListenable<FadingPieces> fadingPieces;

  /// Progress of the fading pieces, already eased.
  final Animation<double> fade;

  /// The game: its side to move decides upside-down pieces.
  final ValueListenable<GameData?> game;

  /// The square of the piece being dragged, hidden from the board; null on
  /// a board that cannot be dragged.
  final ValueListenable<Square?>? draggedPieceSquare;

  /// The promotion being chosen; its pawn is hidden from the board.
  final ValueListenable<NormalMove?> pendingPromotion;

  /// The shapes over the pieces, in drawing order: the board's, the ones
  /// the user drew, then the one being drawn.
  final List<Shape> shapes;

  /// Whether pieces are drawn as chessground's board painters draw them:
  /// from its sprite sheet once a square is 16 px or more. False for the
  /// `ChessboardEditor`, whose pieces are image widgets (`RawImage`), each
  /// painted with `paintImage` on its own.
  final bool pieceSprites;

  /// The editor's square a piece is dragged over, marked with a circle
  /// twice the square's size, under that square's piece and over the
  /// pieces of the squares before it (in [Square.values] order). Null on
  /// boards that have none.
  final ValueListenable<Square?>? dropTarget;
}
