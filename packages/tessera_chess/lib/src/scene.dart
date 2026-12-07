import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'art/board_theme.dart';
import 'art/images.dart';
import 'core/position.dart';
import 'render/surface.dart';

/// Paints over a [TesseraSceneBoard]'s baked surface, like a
/// `CustomPainter`.
///
/// For apps that run their own selection, moves and animation (an adapter
/// for another board widget, say) and want Tessera's board underneath:
/// [paintUnder] draws highlights inside the board's rounded corners,
/// [paintOver] draws pieces and anything else above them. Both paint in the
/// board's own coordinates, `Offset.zero & size`.
abstract class TesseraScenePainter {
  /// [repaint] repaints the board whenever it notifies, without a rebuild.
  const TesseraScenePainter({this.repaint});

  /// Repaints the board whenever it notifies.
  final Listenable? repaint;

  /// Paints over the surface and coordinates, clipped to the board's
  /// corners: square highlights.
  void paintUnder(Canvas canvas, Size size) {}

  /// Paints over everything [paintUnder] drew, unclipped: pieces.
  void paintOver(Canvas canvas, Size size) {}

  /// Whether a new painter draws differently from [oldPainter].
  bool shouldRepaint(covariant TesseraScenePainter oldPainter);
}

/// One board drawn by one render object: Tessera's baked surface and
/// coordinates, then whatever [painter] draws over them.
///
/// The surface is baked once per theme and size and drawn as one image, and
/// the coordinates are one recorded picture, so a board that repaints every
/// frame of a drag or a move re-records a handful of draws, never 64 squares
/// and 16 labels. The board is its own repaint boundary.
class TesseraSceneBoard extends LeafRenderObjectWidget {
  /// A board of [board]'s squares with [painter]'s drawing over them.
  const TesseraSceneBoard({
    super.key,
    required this.board,
    required this.painter,
    this.orientation = TesseraSide.white,
    this.coordinates = false,
    this.borderRadius = BorderRadius.zero,
    this.surface = true,
  });

  /// The squares (or texture) and the coordinate style.
  final TesseraBoardTheme board;

  /// What is drawn over the squares.
  final TesseraScenePainter painter;

  /// Side at the bottom.
  final TesseraSide orientation;

  /// Whether rank and file labels are drawn on the squares.
  final bool coordinates;

  /// Corners of the surface and of [TesseraScenePainter.paintUnder]'s
  /// drawing, clipped hard-edged as a `Container` with `Clip.hardEdge` clips.
  final BorderRadius borderRadius;

  /// Whether the squares and coordinates are drawn. False draws only the
  /// painter, over a surface drawn by another board beneath (one with a
  /// color filter of its own, say).
  final bool surface;

  @override
  RenderTesseraScene createRenderObject(BuildContext context) =>
      RenderTesseraScene(
        board: board,
        painter: painter,
        orientation: orientation,
        coordinates: coordinates,
        borderRadius: borderRadius,
        surface: surface,
        devicePixelRatio:
            MediaQuery.maybeDevicePixelRatioOf(context) ??
            View.of(context).devicePixelRatio,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTesseraScene renderObject,
  ) {
    renderObject
      ..board = board
      ..painter = painter
      ..orientation = orientation
      ..coordinates = coordinates
      ..borderRadius = borderRadius
      ..surface = surface
      ..devicePixelRatio =
          MediaQuery.maybeDevicePixelRatioOf(context) ??
          View.of(context).devicePixelRatio;
  }
}

/// The render object of a [TesseraSceneBoard].
class RenderTesseraScene extends RenderBox {
  /// Creates the render object of a [TesseraSceneBoard].
  RenderTesseraScene({
    required TesseraBoardTheme board,
    required TesseraScenePainter painter,
    required TesseraSide orientation,
    required bool coordinates,
    required BorderRadius borderRadius,
    required bool surface,
    required double devicePixelRatio,
  }) : _board = board,
       _painter = painter,
       _orientation = orientation,
       _coordinates = coordinates,
       _borderRadius = borderRadius,
       _surface = surface,
       _dpr = devicePixelRatio;

  TesseraBoardTheme _board;
  set board(TesseraBoardTheme value) {
    if (identical(value, _board)) return;
    final images = _board.usesImages || value.usesImages;
    _board = value;
    if (attached && images) {
      TesseraImage.arrivals.removeListener(markNeedsPaint);
      if (_board.usesImages) TesseraImage.arrivals.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  TesseraScenePainter _painter;
  set painter(TesseraScenePainter value) {
    if (identical(value, _painter)) return;
    final old = _painter;
    _painter = value;
    if (attached && old.repaint != value.repaint) {
      old.repaint?.removeListener(markNeedsPaint);
      value.repaint?.addListener(markNeedsPaint);
    }
    if (value.runtimeType != old.runtimeType || value.shouldRepaint(old)) {
      markNeedsPaint();
    }
  }

  TesseraSide _orientation;
  set orientation(TesseraSide value) {
    if (value == _orientation) return;
    _orientation = value;
    markNeedsPaint();
  }

  bool _coordinates;
  set coordinates(bool value) {
    if (value == _coordinates) return;
    _coordinates = value;
    markNeedsPaint();
  }

  BorderRadius _borderRadius;
  set borderRadius(BorderRadius value) {
    if (value == _borderRadius) return;
    _borderRadius = value;
    markNeedsPaint();
  }

  bool _surface;
  set surface(bool value) {
    if (value == _surface) return;
    _surface = value;
    markNeedsPaint();
  }

  double _dpr;
  set devicePixelRatio(double value) {
    if (value == _dpr) return;
    _dpr = value;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
      return constraints.biggest;
    }
    final side = math.min(constraints.maxWidth, constraints.maxHeight);
    return constraints.constrain(side.isFinite ? Size.square(side) : Size.zero);
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _painter.repaint?.addListener(markNeedsPaint);
    if (_board.usesImages) TesseraImage.arrivals.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _painter.repaint?.removeListener(markNeedsPaint);
    TesseraImage.arrivals.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    final clip = _borderRadius != BorderRadius.zero;
    if (clip) {
      canvas.save();
      canvas.clipRRect(
        _borderRadius.toRRect(Offset.zero & size),
        doAntiAlias: false,
      );
    }
    if (_surface) _paintSurface(canvas, size.shortestSide);
    _painter.paintUnder(canvas, size);
    if (clip) canvas.restore();
    _painter.paintOver(canvas, size);
    canvas.restore();
  }

  void _paintSurface(Canvas canvas, double side) {
    final board = _board;
    final image = SurfaceCache.lookup(board, side * _dpr, 0);
    if (image != null) {
      final w = image.width.toDouble();
      final h = image.height.toDouble();
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, w, h),
        SurfaceCache.drawsAtOwnSize(board)
            ? Rect.fromLTWH(0, 0, w / _dpr, h / _dpr)
            : Rect.fromLTWH(0, 0, side, side),
        Paint()..filterQuality = FilterQuality.low,
      );
    } else if (board.image == null) {
      canvas
        ..drawRect(
          Rect.fromLTWH(0, 0, side, side),
          Paint()..color = board.light,
        )
        ..drawPath(
          FlatBoardCache.darkSquares(side, 0),
          Paint()..color = board.dark,
        );
    }
    if (!_coordinates) return;
    final (labels, recorded) = CoordinateCache.of(side, _orientation, board);
    canvas.save();
    if (recorded != side) canvas.scale(side / recorded);
    canvas.drawPicture(labels);
    canvas.restore();
  }
}
