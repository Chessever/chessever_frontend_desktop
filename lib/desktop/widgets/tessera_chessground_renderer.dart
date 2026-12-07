import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'package:chessever/desktop/widgets/app_static_chessboard.dart'
    show TesseraChessgroundBridge;

/// Whether boards draw with Tessera instead of chessground's painters.
///
/// Off unless the build passes `--dart-define=CHESSEVER_TESSERA_BOARDS=true`.
/// When off, every board is chessground's, unchanged.
const bool kTesseraBoards = bool.fromEnvironment('CHESSEVER_TESSERA_BOARDS');

/// Draws chessground boards with one Tessera render object.
///
/// chessground keeps its gestures, selection, premove, drag feedback,
/// promotion selector, shapes, annotations, border and brightness filter:
/// the board behaves exactly as before. What this renderer replaces is its
/// stack of painters (squares and coordinates, highlights, fading, resting
/// and moving pieces, each a layer of its own, and a rounded clip): Tessera
/// draws them as one layer over a surface baked once per theme and size,
/// with chessground's own highlight geometry and its own piece images, so
/// every pixel is the one chessground would draw.
class TesseraChessgroundRenderer extends cg.ChessboardRenderer {
  const TesseraChessgroundRenderer();

  /// Arrows and circles are drawn in the board's own layer, with
  /// chessground's geometry. A piece shape is an `Image` widget in
  /// chessground, sized by its asset variant: a board holding one keeps
  /// chessground's shape widgets for all its shapes, so their order holds.
  @override
  bool drawsShapes(cg.ChessboardLayers layers) =>
      layers.shapes.every((shape) => shape is cg.Arrow || shape is cg.Circle);

  @override
  Widget? build(BuildContext context, cg.ChessboardLayers layers) {
    final scheme = layers.colorScheme;
    final background =
        layers.coordinates
            ? layers.orientation == Side.white
                ? scheme.whiteCoordBackground
                : scheme.blackCoordBackground
            : scheme.background;
    if (background is! cg.SolidColorChessboardBackground &&
        background is! cg.ImageChessboardBackground) {
      return null;
    }
    final board = TesseraChessgroundBridge.surfaceTheme(background);
    final orientation =
        layers.orientation == Side.white
            ? TesseraSide.white
            : TesseraSide.black;
    final radius = layers.borderRadius.resolve(Directionality.maybeOf(context));
    final painter = _ChessgroundScenePainter(
      layers,
      shapes: drawsShapes(layers) ? layers.shapes : const [],
    );
    Widget result;
    if (layers.hue == 0) {
      result = TesseraSceneBoard(
        board: board,
        painter: painter,
        orientation: orientation,
        coordinates: layers.coordinates,
        borderRadius: radius,
      );
    } else {
      // chessground turns the hue of its background (squares and
      // coordinates) only: that surface goes under the filter on its own,
      // the highlights and pieces over it.
      result = Stack(
        children: [
          cg.BrightnessHueFilter(
            hue: layers.hue,
            child: TesseraSceneBoard(
              board: board,
              painter: const _NothingPainter(),
              orientation: orientation,
              coordinates: layers.coordinates,
              borderRadius: radius,
            ),
          ),
          TesseraSceneBoard(
            board: board,
            painter: painter,
            orientation: orientation,
            borderRadius: radius,
            surface: false,
          ),
        ],
      );
    }
    if (layers.boxShadow.isNotEmpty) {
      result = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: layers.borderRadius,
          boxShadow: layers.boxShadow,
        ),
        child: result,
      );
    }
    return SizedBox.square(dimension: layers.size, child: result);
  }
}

class _NothingPainter extends TesseraScenePainter {
  const _NothingPainter();

  @override
  bool shouldRepaint(_NothingPainter oldPainter) => false;
}

/// chessground's highlight, fading, piece and moving-piece painters, drawn
/// in that order into one canvas. Each `paint` below is chessground's own
/// (`board_painter.dart`), reading the same notifiers.
class _ChessgroundScenePainter extends TesseraScenePainter {
  _ChessgroundScenePainter(this.layers, {required this.shapes})
    : super(
        repaint: Listenable.merge([
          layers.highlights,
          layers.pieces,
          layers.translatingPieces,
          layers.translationOrigins,
          layers.translation,
          layers.fadingPieces,
          layers.fade,
          layers.game,
          layers.draggedPieceSquare,
          layers.pendingPromotion,
          layers.dropTarget,
          cg.ChessgroundImages.instance,
        ]),
      );

  final cg.ChessboardLayers layers;

  /// The shapes this board draws: none when chessground draws them.
  final List<cg.Shape> shapes;

  double get _sq => layers.squareSize;
  Side get _orientation => layers.orientation;

  @override
  bool shouldRepaint(_ChessgroundScenePainter oldPainter) {
    final a = layers;
    final b = oldPainter.layers;
    return a.size != b.size ||
        a.orientation != b.orientation ||
        a.colorScheme != b.colorScheme ||
        a.pieceAssets != b.pieceAssets ||
        a.showLastMove != b.showLastMove ||
        a.blindfoldMode != b.blindfoldMode ||
        a.pieceOrientationBehavior != b.pieceOrientationBehavior ||
        !_mapEquals(a.squareHighlights, b.squareHighlights) ||
        !_mapEquals(a.pieceRotations, b.pieceRotations) ||
        a.highlights != b.highlights ||
        a.pieces != b.pieces ||
        a.translation != b.translation ||
        a.fade != b.fade ||
        !_listEquals(shapes, oldPainter.shapes);
  }

  // HighlightsPainter.paint
  @override
  void paintUnder(Canvas canvas, Size size) {
    final n = layers.highlights;
    final scheme = layers.colorScheme;
    final selected = n.selected;
    final lastMove = n.lastMove;
    final premove = n.premove;
    if (layers.showLastMove && lastMove != null) {
      for (final square in lastMove.squares) {
        if (premove == null || !premove.hasSquare(square)) {
          _drawHighlight(canvas, _rect(square), scheme.lastMove);
        }
      }
    }
    if (premove != null) {
      final paint = Paint()..color = scheme.validPremoves;
      for (final square in premove.squares) {
        canvas.drawRect(_rect(square), paint);
      }
    }
    if (selected != null) {
      _drawHighlight(canvas, _rect(selected), scheme.selected);
    }
    for (final MapEntry(key: square, value: details)
        in layers.squareHighlights.entries) {
      _drawHighlight(canvas, _rect(square), details);
    }
    if (n.moveDests.isNotEmpty) {
      _drawDests(canvas, n.moveDests, scheme.validMoves);
    }
    if (n.premoveDests.isNotEmpty) {
      _drawDests(canvas, n.premoveDests, scheme.validPremoves);
    }
    final check = n.checkSquare;
    if (check != null) _drawCheck(canvas, check);
  }

  void _drawHighlight(Canvas canvas, Rect rect, cg.HighlightDetails? details) {
    if (details == null) return;
    final color = details.solidColor;
    if (color != null) canvas.drawRect(rect, Paint()..color = color);
    final asset = details.image;
    if (asset == null) return;
    final image = cg.ChessgroundImages.instance.get(asset);
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  void _drawDests(Canvas canvas, Iterable<Square> dests, Color color) {
    final sq = _sq;
    final fillPaint = Paint()..color = color;
    final strokePaint =
        Paint()
          ..color = color
          ..strokeWidth = sq / 5
          ..style = PaintingStyle.stroke;
    final occupied = layers.highlights.occupiedSquares;
    for (final dest in dests) {
      final rect = _rect(dest);
      final center = rect.center;
      if (occupied.contains(dest)) {
        canvas.save();
        canvas.clipRect(rect);
        canvas.drawCircle(center, sq - (sq / 3), strokePaint);
        canvas.restore();
      } else {
        canvas.drawCircle(center, sq / 6, fillPaint);
      }
    }
  }

  void _drawCheck(Canvas canvas, Square square) {
    final rect = _rect(square);
    canvas.saveLayer(
      rect,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
    );
    const gradient = RadialGradient(
      radius: 0.6,
      colors: [
        Color(0xFFFF0000),
        Color(0xFFE70000),
        Color(0x00A90000),
        Color(0x009E0000),
      ],
      stops: [0.0, 0.25, 0.90, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    canvas.restore();
  }

  @override
  void paintOver(Canvas canvas, Size size) {
    if (!layers.blindfoldMode) {
      final sideToMove = layers.game.value?.sideToMove;
      _paintFading(canvas, sideToMove);
      _paintPieces(canvas, sideToMove);
      _paintTranslating(canvas, sideToMove);
    }
    for (final shape in shapes) {
      switch (shape) {
        case cg.Arrow(:final color, :final orig, :final dest, :final scale):
          _paintArrow(canvas, color, orig, dest, scale);
        case cg.Circle(:final color, :final orig, :final scale):
          _paintCircle(canvas, color, orig, scale);
        default:
          // drawsShapes leaves boards holding other shapes to chessground.
          break;
      }
    }
  }

  // shape.dart, _ArrowPainter.paint
  void _paintArrow(
    Canvas canvas,
    Color color,
    Square orig,
    Square dest,
    double scale,
  ) {
    final squareSize = _sq;
    final fromOffset = _rect(orig).topLeft;
    final toOffset = _rect(dest).topLeft;
    final lineWidth = scale * squareSize / 4;
    final paint =
        Paint()
          ..strokeWidth = lineWidth
          ..color = color
          ..style = PaintingStyle.stroke;
    final shift = Offset(squareSize / 2, squareSize / 2);
    final margin = squareSize / 3;
    final angle = math.atan2(
      toOffset.dy - fromOffset.dy,
      toOffset.dx - fromOffset.dx,
    );
    final fromMarginOffset = Offset(
      margin * math.cos(angle),
      margin * math.sin(angle),
    );
    final arrowSize = scale * squareSize * 0.48;
    const arrowAngle = math.pi / 5;
    final from = fromOffset + shift + fromMarginOffset;
    final to = toOffset + shift;
    final path =
        Path()
          ..moveTo(
            to.dx - arrowSize * math.cos(angle - arrowAngle),
            to.dy - arrowSize * math.sin(angle - arrowAngle),
          )
          ..lineTo(to.dx, to.dy)
          ..lineTo(
            to.dx - arrowSize * math.cos(angle + arrowAngle),
            to.dy - arrowSize * math.sin(angle + arrowAngle),
          )
          ..close();
    final arrowHeight = arrowSize * math.sin((math.pi - (arrowAngle * 2)) / 2);
    final arrowOffset = Offset(
      arrowHeight * math.cos(angle),
      arrowHeight * math.sin(angle),
    );
    canvas.drawLine(from, to - arrowOffset, paint);
    paint
      ..strokeWidth = 0
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
  }

  // shape.dart, _CirclePainter.paint
  void _paintCircle(Canvas canvas, Color color, Square orig, double scale) {
    final squareSize = _sq;
    final lineWidth = scale * squareSize / 16;
    final paint =
        Paint()
          ..strokeWidth = lineWidth
          ..color = color
          ..style = PaintingStyle.stroke;
    final circle =
        Path()..addOval(
          Rect.fromCircle(
            center:
                _rect(orig).topLeft + Offset(squareSize / 2, squareSize / 2),
            radius: squareSize / 2 - lineWidth / 2,
          ),
        );
    canvas.drawPath(circle, paint);
  }

  // FadingPiecesPainter.paint
  void _paintFading(Canvas canvas, Side? sideToMove) {
    final fading = layers.fadingPieces.value;
    if (fading.isEmpty) return;
    final alpha = (255 * (1.0 - layers.fade.value)).round().clamp(0, 255);
    final paint =
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromARGB(alpha, 255, 255, 255);
    for (final MapEntry(key: square, value: piece) in fading.entries) {
      final image = _image(piece);
      if (image == null) continue;
      _drawImage(
        canvas,
        image,
        _rect(square),
        _isUpsideDown(piece.color, sideToMove) ? math.pi : 0,
        paint,
      );
    }
  }

  // PiecesPainter.paint
  void _paintPieces(Canvas canvas, Side? sideToMove) {
    if (!layers.pieceSprites) {
      _paintEditorPieces(canvas);
      return;
    }
    final pieces = layers.pieces.value;
    final translating = layers.translatingPieces.value;
    final dragged = layers.draggedPieceSquare?.value;
    final promotionFrom = layers.pendingPromotion.value?.from;
    final sq = _sq;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    // At tiny preview sizes, retain drawImageRect's mipmapped sampling.
    final atlas =
        sq < 16
            ? null
            : cg.ChessgroundImages.instance.atlasFor(layers.pieceAssets);
    final transforms = <ui.RSTransform>[];
    final rects = <Rect>[];
    for (final MapEntry(key: square, value: piece) in pieces.entries) {
      if (translating.containsKey(square) ||
          square == dragged ||
          square == promotionFrom) {
        continue;
      }
      final image = _image(piece);
      if (image == null) continue;
      final dst = _rect(square);
      final angle =
          (_isUpsideDown(piece.color, sideToMove) ? math.pi : 0.0) +
          (layers.pieceRotations[square] ?? 0.0);
      final atlasRect = atlas?.rects[piece.kind];
      if (atlasRect != null) {
        transforms.add(
          ui.RSTransform.fromComponents(
            rotation: angle,
            scale: sq / atlasRect.width,
            anchorX: atlasRect.width / 2,
            anchorY: atlasRect.height / 2,
            translateX: dst.center.dx,
            translateY: dst.center.dy,
          ),
        );
        rects.add(atlasRect);
        continue;
      }
      _drawImage(canvas, image, dst, angle, paint);
    }
    if (atlas != null && transforms.isNotEmpty) {
      canvas.drawAtlas(atlas.image, transforms, rects, null, null, null, paint);
    }
  }

  // ChessboardEditor: each piece a RawImage in its square (paintImage, no
  // fit given: scaled down to the square, centred), the square a piece is
  // dragged over marked under its own piece.
  void _paintEditorPieces(Canvas canvas) {
    final pieces = layers.pieces.value;
    final dragged = layers.draggedPieceSquare?.value;
    final target = layers.dropTarget?.value;
    final sq = _sq;
    for (final square in Square.values) {
      if (square == target) {
        // Transform.scale(2) of a square Container with a circle
        // decoration, as the editor's DragTarget draws it.
        final center = _rect(square).center;
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.scale(2);
        canvas.drawCircle(
          Offset.zero,
          sq / 2,
          Paint()..color = const Color(0x33000000),
        );
        canvas.restore();
      }
      final piece = pieces[square];
      if (piece == null || square == dragged) continue;
      final image = _image(piece);
      if (image == null) continue;
      paintImage(
        canvas: canvas,
        rect: _rect(square),
        image: image,
        filterQuality: FilterQuality.medium,
      );
    }
  }

  // TranslatingPiecesPainter.paint
  void _paintTranslating(Canvas canvas, Side? sideToMove) {
    final translating = layers.translatingPieces.value;
    if (translating.isEmpty) return;
    final t = layers.translation.value;
    final sq = _sq;
    final origins = layers.translationOrigins.value;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final orientationFactor = _orientation == Side.white ? 1 : -1;
    for (final MapEntry(key: toSquare, value: entry) in translating.entries) {
      final image = _image(entry.piece);
      if (image == null) continue;
      final origin =
          origins[toSquare] ??
          Offset(entry.from.file.toDouble(), entry.from.rank.toDouble());
      final dx = (origin.dx - toSquare.file) * orientationFactor;
      final dy = (toSquare.rank - origin.dy) * orientationFactor;
      final toRect = _rect(toSquare);
      final dst = Rect.fromLTWH(
        toRect.left + dx * sq * (1.0 - t),
        toRect.top + dy * sq * (1.0 - t),
        sq,
        sq,
      );
      _drawImage(
        canvas,
        image,
        dst,
        _isUpsideDown(entry.piece.color, sideToMove) ? math.pi : 0,
        paint,
      );
    }
  }

  ui.Image? _image(Piece piece) {
    final asset = layers.pieceAssets[piece.kind];
    return asset == null ? null : cg.ChessgroundImages.instance.get(asset);
  }

  static void _drawImage(
    Canvas canvas,
    ui.Image image,
    Rect dst,
    double angle,
    Paint paint,
  ) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    if (angle == 0) {
      canvas.drawImageRect(image, src, dst, paint);
      return;
    }
    canvas.save();
    canvas.translate(dst.center.dx, dst.center.dy);
    canvas.rotate(angle);
    canvas.translate(-dst.center.dx, -dst.center.dy);
    canvas.drawImageRect(image, src, dst, paint);
    canvas.restore();
  }

  Rect _rect(Square square) {
    final sq = _sq;
    final black = _orientation == Side.black;
    final x = black ? 7 - square.file : square.file;
    final y = black ? square.rank : 7 - square.rank;
    return Rect.fromLTWH(x * sq, y * sq, sq, sq);
  }

  bool _isUpsideDown(Side color, Side? sideToMove) => switch (layers
      .pieceOrientationBehavior) {
    cg.PieceOrientationBehavior.facingUser => false,
    cg.PieceOrientationBehavior.opponentUpsideDown =>
      color == _orientation.opposite,
    cg.PieceOrientationBehavior.sideToPlay =>
      sideToMove == _orientation.opposite,
  };

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (!b.containsKey(key) || b[key] != value) return false;
    }
    return true;
  }
}
