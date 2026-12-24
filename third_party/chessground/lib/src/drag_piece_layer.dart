import 'package:flutter/animation.dart' show Cubic;
import 'package:flutter/widgets.dart' show AssetImage, Offset;

import 'models.dart';

/// Draws the piece under the pointer, and pieces sliding to their square,
/// outside Flutter's own picture.
///
/// On the web a finished Flutter picture waits for the next browser frame
/// before it is shown, so a dragged piece trails the pointer by a frame or two
/// more than an element the browser moves itself. An app can set [instance] to
/// draw the piece that way. The board still decides which piece is dragged,
/// where it may land and which move is made.
abstract interface class DragPieceLayer {
  /// The layer boards use, or null to draw the dragged piece in Flutter.
  static DragPieceLayer? instance;

  /// Gets the pictures of [assets] ready, so the first drag can use them.
  void prepare(PieceAssets assets, double devicePixelRatio);

  /// Shows [asset] centred on the global position [pointer], [size] logical
  /// pixels wide, and keeps it on the mouse pointer from there on.
  ///
  /// Returns null when it cannot; the board then draws the piece itself.
  DraggedPiece? pickUp({
    required AssetImage asset,
    required int viewId,
    required Offset pointer,
    required double size,
    required bool upsideDown,
  });

  /// Slides [asset] from one global position to another, both its top left
  /// corner. A slow Flutter frame does not hold the slide up.
  ///
  /// Returns null when it cannot; the board then draws the slide itself.
  SlidingPiece? slide({
    required AssetImage asset,
    required int viewId,
    required Offset from,
    required Offset to,
    required double size,
    required Duration duration,
    required Cubic curve,
    required bool upsideDown,
  });
}

/// A piece shown by a [DragPieceLayer].
abstract interface class DraggedPiece {
  /// The drag is over. The piece goes to [topLeft], its square, or stays where
  /// it is when that is null, until the board's picture without the drag is on
  /// screen. So it never blinks.
  void letGo({Offset? topLeft});
}

/// A piece on its way to its square, shown by a [DragPieceLayer].
abstract interface class SlidingPiece {
  /// Where its top left corner is now.
  Offset get position;

  /// Whether it has reached its square.
  bool get hasArrived;

  /// The board shows the piece on its square from its next picture on. The
  /// slide stays until that picture is on screen.
  void letGo();

  /// Takes the piece away at once.
  void remove();
}
