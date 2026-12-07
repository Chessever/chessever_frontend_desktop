import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/tessera_chessground_renderer.dart';

/// A drop-in for chessground's [cg.Chessboard]: the same arguments, drawn by
/// Tessera when [kTesseraBoards] is on.
///
/// The board stays chessground's: its controller, gestures, selection,
/// premove, drag feedback, promotion selector, shapes and annotations are
/// untouched, so it behaves exactly as before. Only its drawing of the
/// squares, highlights and pieces goes through [TesseraChessgroundRenderer]:
/// one render object over a surface baked once, in place of a stack of
/// painters and layers. With the flag off this is [cg.Chessboard], unchanged.
class AppChessboard extends StatelessWidget {
  const AppChessboard({
    super.key,
    required this.size,
    required this.controller,
    this.settings = const cg.ChessboardSettings(),
    required this.orientation,
    this.onMove,
    this.onTouchedSquare,
    this.shapes = const {},
    this.annotations = const {},
    this.backgroundSquareColors = const {},
  });

  /// Size of the board, border included.
  final double size;
  final cg.ChessboardController controller;
  final cg.ChessboardSettings settings;
  final Side orientation;
  final void Function(Move, {bool? viaDragAndDrop})? onMove;
  final void Function(Square)? onTouchedSquare;
  final Set<cg.Shape> shapes;
  final Map<Square, cg.Annotation> annotations;
  final Map<Square, Color> backgroundSquareColors;

  @override
  Widget build(BuildContext context) => cg.Chessboard(
    size: size,
    controller: controller,
    settings: settings,
    orientation: orientation,
    onMove: onMove,
    onTouchedSquare: onTouchedSquare,
    shapes: shapes,
    annotations: annotations,
    backgroundSquareColors: backgroundSquareColors,
    renderer: kTesseraBoards ? const TesseraChessgroundRenderer() : null,
  );
}

/// A drop-in for chessground's [cg.ChessboardEditor]: the same arguments,
/// drawn by Tessera when [kTesseraBoards] is on.
///
/// The editor keeps its drag targets, draggable pieces and edit gestures;
/// Tessera draws the squares, highlights, pieces and the drop circle in one
/// layer instead of 64 square widgets, each with its own image. With the
/// flag off this is [cg.ChessboardEditor], unchanged.
class AppChessboardEditor extends StatelessWidget {
  const AppChessboardEditor({
    super.key,
    required this.size,
    required this.orientation,
    required this.pieces,
    this.pointerMode = cg.EditorPointerMode.drag,
    this.settings = const cg.ChessboardSettings(),
    this.squareHighlights = const {},
    this.onEditedSquare,
    this.onDroppedPiece,
    this.onDiscardedPiece,
  });

  /// Size of the board, border included.
  final double size;
  final Side orientation;
  final cg.Pieces pieces;
  final cg.EditorPointerMode pointerMode;
  final cg.ChessboardSettings settings;
  final Map<Square, cg.SquareHighlight> squareHighlights;
  final void Function(Square square)? onEditedSquare;
  final void Function(Square? origin, Square destination, Piece piece)?
  onDroppedPiece;
  final void Function(Square square)? onDiscardedPiece;

  @override
  Widget build(BuildContext context) => cg.ChessboardEditor(
    size: size,
    orientation: orientation,
    pieces: pieces,
    pointerMode: pointerMode,
    settings: settings,
    squareHighlights: squareHighlights,
    onEditedSquare: onEditedSquare,
    onDroppedPiece: onDroppedPiece,
    onDiscardedPiece: onDiscardedPiece,
    renderer: kTesseraBoards ? const TesseraChessgroundRenderer() : null,
  );
}
