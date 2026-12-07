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
