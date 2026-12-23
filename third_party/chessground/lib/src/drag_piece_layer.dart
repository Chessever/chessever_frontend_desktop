import 'dart:ui' show Offset;

import 'package:flutter/widgets.dart' show AssetImage;

import 'models.dart';

/// Draws the piece under the pointer outside Flutter's own picture.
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
}

/// A piece shown by a [DragPieceLayer].
abstract interface class DraggedPiece {
  /// The drag is over. The piece stays where it is until the board's picture
  /// without the drag is on screen, so it never blinks.
  void letGo();
}
