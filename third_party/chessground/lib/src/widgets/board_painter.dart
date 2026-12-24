import 'dart:math' show pi;
import 'dart:ui' as ui;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, mapEquals, setEquals;
import 'package:flutter/widgets.dart';

import '../board_settings.dart';
import '../images.dart';
import '../models.dart';
import 'animation.dart';

/// Holds the board's interactive highlight state and notifies [HighlightsPainter]
/// to repaint without triggering a widget rebuild.
class BoardHighlightNotifier extends ChangeNotifier {
  /// The currently selected square, if any.
  Square? selected;

  /// The set of squares the selected piece can legally move to.
  Set<Square> moveDests = const {};

  /// The set of squares the selected piece can move to as a premove.
  Set<Square> premoveDests = const {};

  /// The set of squares currently occupied by a piece.
  ///
  /// Used to render move destinations differently on occupied squares.
  Set<Square> occupiedSquares = const {};

  /// The last move played, highlighted on the board.
  Move? lastMove;

  /// The premove set by the user, if any.
  Move? premove;

  /// The square of the king in check, if any.
  Square? checkSquare;

  /// Updates all highlight state in one batch and notifies listeners once when
  /// any highlight value actually changed.
  void update({
    required Square? selected,
    required Set<Square> moveDests,
    required Set<Square> premoveDests,
    required Set<Square> occupiedSquares,
    required Move? lastMove,
    required Move? premove,
    required Square? checkSquare,
  }) {
    if (this.selected == selected &&
        this.lastMove == lastMove &&
        this.premove == premove &&
        this.checkSquare == checkSquare &&
        setEquals(this.moveDests, moveDests) &&
        setEquals(this.premoveDests, premoveDests) &&
        setEquals(this.occupiedSquares, occupiedSquares)) {
      return;
    }
    this.selected = selected;
    this.moveDests = moveDests;
    this.premoveDests = premoveDests;
    this.occupiedSquares = occupiedSquares;
    this.lastMove = lastMove;
    this.premove = premove;
    this.checkSquare = checkSquare;
    notifyListeners();
  }
}

/// Paints square highlights: the last move, selection, valid move destinations,
/// premove squares, user-defined square highlights, and the check square.
///
/// Repaints are driven by [interactionNotifier] so highlight changes do not
/// trigger a widget rebuild.
class HighlightsPainter extends CustomPainter {
  /// Creates a painter for the board's square highlights.
  HighlightsPainter({
    required this.interactionNotifier,
    required this.squareSize,
    required this.orientation,
    required this.showLastMove,
    required this.premoveColor,
    required this.lastMoveDetails,
    required this.selectedDetails,
    required this.validMoveColor,
    required this.squareHighlights,
    required this.highlightImagesLoaded,
  }) : super(repaint: interactionNotifier);

  /// The mutable highlight state this painter listens to for repaints.
  final BoardHighlightNotifier interactionNotifier;

  /// The size of a single square in logical pixels.
  final double squareSize;

  /// The side the board is oriented towards.
  final Side orientation;

  /// Whether the last move should be highlighted.
  final bool showLastMove;

  /// The color used to highlight premove squares and destinations.
  final Color premoveColor;

  /// How the last move highlight is rendered, or null to use the default.
  final HighlightDetails? lastMoveDetails;

  /// How the selected square highlight is rendered, or null to use the default.
  final HighlightDetails? selectedDetails;

  /// The color used to render valid move destinations.
  final Color validMoveColor;

  /// User-defined highlights keyed by square, painted on top of move highlights.
  final Map<Square, HighlightDetails> squareHighlights;

  /// Whether all highlight images are available in the cache.
  ///
  /// Included in [shouldRepaint] so the painter redraws when images finish
  /// loading.
  final bool highlightImagesLoaded;

  @override
  void paint(Canvas canvas, Size size) {
    final selected = interactionNotifier.selected;
    final moveDests = interactionNotifier.moveDests;
    final premoveDests = interactionNotifier.premoveDests;
    final lastMove = interactionNotifier.lastMove;
    final premove = interactionNotifier.premove;
    final checkSquare = interactionNotifier.checkSquare;

    if (showLastMove && lastMove != null) {
      for (final square in lastMove.squares) {
        if (premove == null || !premove.hasSquare(square)) {
          _drawHighlight(canvas, square, lastMoveDetails);
        }
      }
    }

    if (premove != null) {
      final paint = Paint()..color = premoveColor;
      for (final square in premove.squares) {
        canvas.drawRect(_squareRect(square, squareSize, orientation), paint);
      }
    }

    if (selected != null) {
      _drawHighlight(canvas, selected, selectedDetails);
    }

    for (final MapEntry(key: square, value: details)
        in squareHighlights.entries) {
      _drawHighlight(canvas, square, details);
    }

    if (moveDests.isNotEmpty) {
      _drawDests(canvas, moveDests, validMoveColor);
    }
    if (premoveDests.isNotEmpty) {
      _drawDests(canvas, premoveDests, premoveColor);
    }

    if (checkSquare != null) {
      _drawCheck(canvas, checkSquare);
    }
  }

  void _drawHighlight(Canvas canvas, Square square, HighlightDetails? details) {
    if (details == null) return;
    final rect = _squareRect(square, squareSize, orientation);
    if (details.colorOn(square) case final color?) {
      canvas.drawRect(rect, Paint()..color = color);
    }
    if (details.image != null) {
      final image = ChessgroundImages.instance.get(details.image!);
      if (image != null) {
        final src = Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        );
        canvas.drawImageRect(
          image,
          src,
          rect,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    }
  }

  void _drawDests(Canvas canvas, Iterable<Square> dests, Color color) {
    final fillPaint = Paint()..color = color;
    final strokePaint =
        Paint()
          ..color = color
          ..strokeWidth = squareSize / 5
          ..style = PaintingStyle.stroke;
    for (final dest in dests) {
      final rect = _squareRect(dest, squareSize, orientation);
      final center = rect.center;
      if (interactionNotifier.occupiedSquares.contains(dest)) {
        canvas.save();
        canvas.clipRect(rect);
        canvas.drawCircle(center, squareSize - (squareSize / 3), strokePaint);
        canvas.restore();
      } else {
        canvas.drawCircle(center, squareSize / 6, fillPaint);
      }
    }
  }

  void _drawCheck(Canvas canvas, Square square) {
    final rect = _squareRect(square, squareSize, orientation);
    // Draw a soft radial gradient directly without saveLayer + ImageFilter.blur:
    // on Skwasm (WebGL, no raster cache), saveLayer + blur allocates an
    // offscreen FBO and runs a 2-pass blur shader on every frame.
    const gradient = RadialGradient(
      radius: 0.72,
      colors: [
        Color(0xFFFF0000),
        Color(0xE6E70000),
        Color(0x55A90000),
        Color(0x009E0000),
      ],
      stops: [0.0, 0.28, 0.68, 1.0],
    );
    final paint = Paint()..shader = gradient.createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(HighlightsPainter oldDelegate) {
    return highlightImagesLoaded != oldDelegate.highlightImagesLoaded ||
        squareSize != oldDelegate.squareSize ||
        orientation != oldDelegate.orientation ||
        showLastMove != oldDelegate.showLastMove ||
        premoveColor != oldDelegate.premoveColor ||
        lastMoveDetails != oldDelegate.lastMoveDetails ||
        selectedDetails != oldDelegate.selectedDetails ||
        validMoveColor != oldDelegate.validMoveColor ||
        // Callers rebuild this map on every build; compare by value so a
        // scrolled card grid does not repaint unchanged highlights.
        !mapEquals(squareHighlights, oldDelegate.squareHighlights);
  }
}

/// Paints the static pieces on the board.
///
/// Pieces that are being dragged, translating (animating), or promoting are
/// skipped here and painted by their dedicated painters. Repaints are driven by
/// the merged piece, drag, game, and promotion notifiers so piece changes do
/// not trigger a widget rebuild.
class PiecesPainter extends CustomPainter {
  /// Creates a painter for the board's static pieces.
  PiecesPainter({
    required this.piecesNotifier,
    required this.translatingPiecesNotifier,
    required this.pieceAssets,
    required this.squareSize,
    required this.orientation,
    required ValueNotifier<Square?>? draggedPieceSquareNotifier,
    required this.gameNotifier,
    required this.pendingPromotionNotifier,
    required this.blindfoldMode,
    required this.pieceOrientationBehavior,
    required this.imagesLoaded,
    this.pieceRotations = const {},
  }) : _draggedPieceSquareNotifier = draggedPieceSquareNotifier,
       super(
         repaint: Listenable.merge([
           piecesNotifier,
           // The static painter skips squares listed here (they are drawn by the
           // translating painter instead), so it must repaint when that set
           // changes — e.g. when an animation is committed and the destination
           // pieces become static again.
           translatingPiecesNotifier,
           draggedPieceSquareNotifier,
           gameNotifier,
           pendingPromotionNotifier,
           ChessgroundImages.instance,
         ]),
       );

  /// The current pieces on the board, keyed by square.
  final ValueNotifier<Pieces> piecesNotifier;

  /// The pieces currently animating between squares, skipped by this painter.
  final ValueNotifier<TranslatingPieces> translatingPiecesNotifier;

  /// The current pieces on the board, keyed by square.
  Pieces get pieces => piecesNotifier.value;

  /// The assets used to render each piece kind.
  final PieceAssets pieceAssets;

  /// The size of a single square in logical pixels.
  final double squareSize;

  /// The side the board is oriented towards.
  final Side orientation;

  final ValueNotifier<Square?>? _draggedPieceSquareNotifier;

  /// The current game data, used to determine the side to move.
  final ValueNotifier<GameData?> gameNotifier;

  /// The pending promotion move, whose origin square is skipped while pending.
  final ValueNotifier<NormalMove?> pendingPromotionNotifier;

  /// Whether pieces should be hidden (blindfold mode).
  final bool blindfoldMode;

  /// How pieces are oriented relative to the board.
  final PieceOrientationBehavior pieceOrientationBehavior;

  /// The origin square of the pending promotion, if any.
  Square? get promotionMoveFrom => pendingPromotionNotifier.value?.from;

  /// The side currently to move, if known.
  Side? get sideToMove => gameNotifier.value?.sideToMove;

  /// Whether all piece images are available in the cache.
  ///
  /// Included in [shouldRepaint] so the painter redraws when images finish loading.
  final bool imagesLoaded;

  /// Extra clockwise rotation in radians for the piece standing on a square.
  ///
  /// Empty by default, so ordinary boards paint exactly as before. Finished
  /// previews use it to lean the losing king over while it keeps being drawn
  /// from the same cached image as every other piece, rather than from a
  /// separate widget that can fail to paint on its own.
  final Map<Square, double> pieceRotations;

  @override
  void paint(Canvas canvas, Size size) {
    if (blindfoldMode) return;

    final game = gameNotifier.value;
    final pieces = piecesNotifier.value;
    final translatingPieces = translatingPiecesNotifier.value;
    final draggedPieceSquare = _draggedPieceSquareNotifier?.value;
    final promotionMoveFrom = pendingPromotionNotifier.value?.from;
    final sideToMove = game?.sideToMove;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    // At tiny preview sizes, retain drawImageRect's mipmapped sampling. The
    // atlas path uses a different edge kernel, visible on sub-16px pieces.
    final atlas =
        squareSize < 16
            ? null
            : ChessgroundImages.instance.atlasFor(pieceAssets);
    final transforms = <ui.RSTransform>[];
    final rects = <Rect>[];
    for (final entry in pieces.entries) {
      final square = entry.key;
      if (translatingPieces.containsKey(square) ||
          square == draggedPieceSquare ||
          square == promotionMoveFrom) {
        continue;
      }
      final asset = pieceAssets[entry.value.kind];
      if (asset == null) continue;
      final image = ChessgroundImages.instance.get(asset);
      if (image == null) continue;

      final dst = _squareRect(square, squareSize, orientation);
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final angle =
          (_isUpsideDown(
                entry.value.color,
                behavior: pieceOrientationBehavior,
                orientation: orientation,
                sideToMove: sideToMove,
              )
              ? pi
              : 0.0) +
          (pieceRotations[square] ?? 0.0);
      final atlasRect = atlas?.rects[entry.value.kind];
      if (atlasRect != null) {
        transforms.add(
          ui.RSTransform.fromComponents(
            rotation: angle,
            scale: squareSize / atlasRect.width,
            anchorX: atlasRect.width / 2,
            anchorY: atlasRect.height / 2,
            translateX: dst.center.dx,
            translateY: dst.center.dy,
          ),
        );
        rects.add(atlasRect);
        continue;
      }
      if (angle != 0.0) {
        canvas.save();
        canvas.translate(dst.center.dx, dst.center.dy);
        canvas.rotate(angle);
        canvas.translate(-dst.center.dx, -dst.center.dy);
        canvas.drawImageRect(image, src, dst, paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, src, dst, paint);
      }
    }
    if (atlas != null && transforms.isNotEmpty) {
      canvas.drawAtlas(atlas.image, transforms, rects, null, null, null, paint);
    }
  }

  @override
  bool shouldRepaint(PiecesPainter oldDelegate) {
    return imagesLoaded != oldDelegate.imagesLoaded ||
        squareSize != oldDelegate.squareSize ||
        orientation != oldDelegate.orientation ||
        blindfoldMode != oldDelegate.blindfoldMode ||
        pieceAssets != oldDelegate.pieceAssets ||
        pieceOrientationBehavior != oldDelegate.pieceOrientationBehavior ||
        !mapEquals(pieceRotations, oldDelegate.pieceRotations);
  }
}

/// Paints all fading-out pieces for the current animation frame.
///
/// Driven by [animation] as the repaint listenable — only [paint] runs per
/// frame, no widget rebuild.
class FadingPiecesPainter extends CustomPainter {
  /// Creates a painter for pieces fading out of view.
  FadingPiecesPainter({
    required this.fadingPiecesNotifier,
    required this.squareSize,
    required this.orientation,
    required this.pieceAssets,
    required this.blindfoldMode,
    required this.pieceOrientationBehavior,
    required this.gameNotifier,
    required Animation<double> animation,
  }) : _animation = animation,
       super(repaint: Listenable.merge([animation, fadingPiecesNotifier]));

  /// The pieces currently fading out, keyed by square.
  final ValueNotifier<FadingPieces> fadingPiecesNotifier;

  /// The pieces currently fading out, keyed by square.
  FadingPieces get fadingPieces => fadingPiecesNotifier.value;

  /// The size of a single square in logical pixels.
  final double squareSize;

  /// The side the board is oriented towards.
  final Side orientation;

  /// The assets used to render each piece kind.
  final PieceAssets pieceAssets;

  /// Whether pieces should be hidden (blindfold mode).
  final bool blindfoldMode;

  /// How pieces are oriented relative to the board.
  final PieceOrientationBehavior pieceOrientationBehavior;

  /// The current game data, used to determine the side to move.
  final ValueNotifier<GameData?> gameNotifier;

  final Animation<double> _animation;

  @override
  void paint(Canvas canvas, Size size) {
    final fadingPieces = fadingPiecesNotifier.value;
    if (blindfoldMode || fadingPieces.isEmpty) return;

    final sideToMove = gameNotifier.value?.sideToMove;
    final alpha = (255 * (1.0 - _animation.value)).round().clamp(0, 255);
    final paint =
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromARGB(alpha, 255, 255, 255);

    for (final entry in fadingPieces.entries) {
      final square = entry.key;
      final piece = entry.value;

      final asset = pieceAssets[piece.kind];
      if (asset == null) continue;
      final image = ChessgroundImages.instance.get(asset);
      if (image == null) continue;

      final dst = _squareRect(square, squareSize, orientation);
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );

      if (_isUpsideDown(
        piece.color,
        behavior: pieceOrientationBehavior,
        orientation: orientation,
        sideToMove: sideToMove,
      )) {
        canvas.save();
        canvas.translate(dst.center.dx, dst.center.dy);
        canvas.rotate(pi);
        canvas.translate(-dst.center.dx, -dst.center.dy);
        canvas.drawImageRect(image, src, dst, paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, src, dst, paint);
      }
    }
  }

  @override
  bool shouldRepaint(FadingPiecesPainter oldDelegate) {
    return squareSize != oldDelegate.squareSize ||
        orientation != oldDelegate.orientation ||
        blindfoldMode != oldDelegate.blindfoldMode ||
        pieceAssets != oldDelegate.pieceAssets ||
        pieceOrientationBehavior != oldDelegate.pieceOrientationBehavior;
  }
}

/// Paints all translating pieces for the current animation frame.
///
/// Driven by [animation] as the repaint listenable — only [paint] runs per
/// frame, no widget rebuild.
class TranslatingPiecesPainter extends CustomPainter {
  /// Creates a painter for pieces animating between squares.
  TranslatingPiecesPainter({
    required this.translatingPiecesNotifier,
    required this.squareSize,
    required this.orientation,
    required this.pieceAssets,
    required this.blindfoldMode,
    required this.pieceOrientationBehavior,
    required this.gameNotifier,
    required Animation<double> animation,
    this.translationOrigins,
    this.drawnOutside,
  }) : _animation = animation,
       super(
         repaint: Listenable.merge([
           animation,
           translatingPiecesNotifier,
           translationOrigins,
           drawnOutside,
         ]),
       );

  /// True while something else shows the slides; see `DragPieceLayer.slide`.
  final ValueListenable<bool>? drawnOutside;

  /// Actual starting positions, in file/rank units, when a move interrupts one
  /// already in flight. Absent entries start at their origin square as usual.
  final ValueListenable<Map<Square, Offset>>? translationOrigins;

  /// The pieces currently animating, keyed by destination square.
  final ValueNotifier<TranslatingPieces> translatingPiecesNotifier;

  /// The pieces currently animating, keyed by destination square.
  TranslatingPieces get translatingPieces => translatingPiecesNotifier.value;

  /// The size of a single square in logical pixels.
  final double squareSize;

  /// The side the board is oriented towards.
  final Side orientation;

  /// The assets used to render each piece kind.
  final PieceAssets pieceAssets;

  /// Whether pieces should be hidden (blindfold mode).
  final bool blindfoldMode;

  /// How pieces are oriented relative to the board.
  final PieceOrientationBehavior pieceOrientationBehavior;

  /// The current game data, used to determine the side to move.
  final ValueNotifier<GameData?> gameNotifier;

  final Animation<double> _animation;

  @override
  void paint(Canvas canvas, Size size) {
    final translatingPieces = translatingPiecesNotifier.value;
    if (blindfoldMode || translatingPieces.isEmpty) return;
    if (drawnOutside?.value ?? false) return;

    final sideToMove = gameNotifier.value?.sideToMove;
    final t = _animation.value;
    final paint = Paint()..filterQuality = FilterQuality.medium;

    for (final entry in translatingPieces.entries) {
      final toSquare = entry.key;
      final fromSquare = entry.value.from;
      final piece = entry.value.piece;

      final asset = pieceAssets[piece.kind];
      if (asset == null) continue;
      final image = ChessgroundImages.instance.get(asset);
      if (image == null) continue;

      final orientationFactor = orientation == Side.white ? 1 : -1;
      final origin =
          translationOrigins?.value[toSquare] ??
          Offset(fromSquare.file.toDouble(), fromSquare.rank.toDouble());
      final dx = (origin.dx - toSquare.file) * orientationFactor;
      final dy = (toSquare.rank - origin.dy) * orientationFactor;

      final toRect = _squareRect(toSquare, squareSize, orientation);
      final dst = Rect.fromLTWH(
        toRect.left + dx * squareSize * (1.0 - t),
        toRect.top + dy * squareSize * (1.0 - t),
        squareSize,
        squareSize,
      );
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );

      if (_isUpsideDown(
        piece.color,
        behavior: pieceOrientationBehavior,
        orientation: orientation,
        sideToMove: sideToMove,
      )) {
        canvas.save();
        canvas.translate(dst.center.dx, dst.center.dy);
        canvas.rotate(pi);
        canvas.translate(-dst.center.dx, -dst.center.dy);
        canvas.drawImageRect(image, src, dst, paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, src, dst, paint);
      }
    }
  }

  @override
  bool shouldRepaint(TranslatingPiecesPainter oldDelegate) {
    return squareSize != oldDelegate.squareSize ||
        orientation != oldDelegate.orientation ||
        blindfoldMode != oldDelegate.blindfoldMode ||
        pieceAssets != oldDelegate.pieceAssets ||
        pieceOrientationBehavior != oldDelegate.pieceOrientationBehavior;
  }
}

/// Paints the piece being dragged, following the pointer position.
///
/// When [useLocalOrigin] is true, the piece is painted once at (0, 0) inside a
/// piece-sized [RepaintBoundary] and translated by the overlay transform, so
/// pointer moves never re-rasterize the piece or a full-viewport layer.
class DragPiecePainter extends CustomPainter {
  /// Creates a painter for the piece currently being dragged.
  DragPiecePainter({
    required this.image,
    required this.feedbackSize,
    required this.feedbackOffset,
    required this.upsideDown,
    required this.positionNotifier,
    this.useLocalOrigin = false,
  }) : super(repaint: useLocalOrigin ? null : positionNotifier);

  /// The image of the dragged piece, or null if not yet loaded.
  final ui.Image? image;

  /// The size of the dragged piece in logical pixels.
  final double feedbackSize;

  /// The offset applied to the piece relative to the pointer position.
  final Offset feedbackOffset;

  /// Whether the piece should be rendered upside down.
  final bool upsideDown;

  /// The current pointer position the dragged piece follows.
  final ValueNotifier<Offset> positionNotifier;

  /// When true, paints at local (0, 0) for a transform-positioned layer.
  final bool useLocalOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img == null) return;
    final Rect dst;
    if (useLocalOrigin) {
      dst = Rect.fromLTWH(0, 0, feedbackSize, feedbackSize);
    } else {
      final pos = positionNotifier.value;
      dst = Rect.fromLTWH(
        pos.dx + feedbackOffset.dx,
        pos.dy + feedbackOffset.dy,
        feedbackSize,
        feedbackSize,
      );
    }
    final src = Rect.fromLTWH(
      0,
      0,
      img.width.toDouble(),
      img.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (upsideDown) {
      canvas.save();
      canvas.translate(dst.center.dx, dst.center.dy);
      canvas.rotate(pi);
      canvas.translate(-dst.center.dx, -dst.center.dy);
      canvas.drawImageRect(img, src, dst, paint);
      canvas.restore();
    } else {
      canvas.drawImageRect(img, src, dst, paint);
    }
  }

  @override
  bool shouldRepaint(DragPiecePainter oldDelegate) {
    return image != oldDelegate.image ||
        feedbackSize != oldDelegate.feedbackSize ||
        feedbackOffset != oldDelegate.feedbackOffset ||
        upsideDown != oldDelegate.upsideDown ||
        useLocalOrigin != oldDelegate.useLocalOrigin;
  }
}

/// Paints the highlight marking the square a dragged piece would land on.
///
/// When [useLocalOrigin] is true, the target is painted once at (0, 0) inside a
/// target-sized [RepaintBoundary] and translated by the overlay transform.
class DragSquareTargetPainter extends CustomPainter {
  /// Creates a painter for the drag target highlight.
  DragSquareTargetPainter({
    required this.squareSize,
    required this.targetKind,
    required this.positionNotifier,
    this.useLocalOrigin = false,
  }) : super(repaint: useLocalOrigin ? null : positionNotifier);

  /// The size of a single square in logical pixels.
  final double squareSize;

  /// The shape used to mark the target square.
  final DragTargetKind targetKind;

  /// The current target position, or null when there is no target.
  final ValueNotifier<Offset?> positionNotifier;

  /// When true, paints at local (0, 0) for a transform-positioned layer.
  final bool useLocalOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    if (targetKind == DragTargetKind.none) return;
    final Offset origin;
    if (useLocalOrigin) {
      origin = Offset.zero;
    } else {
      final pos = positionNotifier.value;
      if (pos == null) return;
      origin = pos;
    }
    final paint =
        Paint()
          ..color = const Color(0x33000000)
          ..style = PaintingStyle.fill;
    if (targetKind == DragTargetKind.circle) {
      // origin is already offset by -squareSize/2 so the circle is centered on the square
      canvas.drawCircle(
        Offset(origin.dx + squareSize, origin.dy + squareSize),
        squareSize,
        paint,
      );
    } else {
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy, squareSize, squareSize),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DragSquareTargetPainter oldDelegate) {
    return squareSize != oldDelegate.squareSize ||
        targetKind != oldDelegate.targetKind ||
        useLocalOrigin != oldDelegate.useLocalOrigin;
  }
}

Rect _squareRect(Square square, double squareSize, Side orientation) {
  final x = orientation == Side.black ? 7 - square.file : square.file;
  final y = orientation == Side.black ? square.rank : 7 - square.rank;
  return Rect.fromLTWH(x * squareSize, y * squareSize, squareSize, squareSize);
}

bool _isUpsideDown(
  Side pieceColor, {
  required PieceOrientationBehavior behavior,
  required Side orientation,
  Side? sideToMove,
}) => switch (behavior) {
  PieceOrientationBehavior.facingUser => false,
  PieceOrientationBehavior.opponentUpsideDown =>
    pieceColor == orientation.opposite,
  PieceOrientationBehavior.sideToPlay => sideToMove == orientation.opposite,
};
