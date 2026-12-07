import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';
import 'package:tessera_chess/tessera_chess.dart';

import 'package:chessever/desktop/widgets/tessera_chessground_renderer.dart';

/// A drop-in for chessground's [cg.StaticChessboard]: the same arguments,
/// drawn by Tessera when [kTesseraBoards] is on.
///
/// A board Tessera can draw on its own (no border, filter, blindfold,
/// upside-down pieces, shapes, touch callback, highlight image or drop) is
/// one [TesseraBoard]: one render object, one baked surface, one atlas draw
/// for every piece, no widget state, animation controller or listener per
/// board. Every other board is chessground's [cg.StaticChessboard] drawn
/// through [TesseraChessgroundRenderer]: chessground keeps the border,
/// filters, shapes and touch handling, Tessera draws the squares,
/// highlights and pieces. With the flag off the board is chessground's,
/// unchanged, and the Tessera paths are tree-shaken out.
class AppStaticChessboard extends StatelessWidget {
  const AppStaticChessboard({
    required this.size,
    required this.orientation,
    required this.fen,
    this.lastMove,
    this.settings = const cg.StaticChessboardSettings(),
    this.shapes = const {},
    this.squareHighlights = const {},
    this.pieceRotations = const {},
    this.onTouchedSquare,
    super.key,
  });

  final double size;
  final Side orientation;
  final String fen;
  final Move? lastMove;
  final cg.StaticChessboardSettings settings;
  final Set<cg.Shape> shapes;
  final Map<Square, cg.SquareHighlight> squareHighlights;
  final Map<Square, double> pieceRotations;
  final void Function(Square)? onTouchedSquare;

  @override
  Widget build(BuildContext context) {
    if (kTesseraBoards &&
        TesseraChessgroundBridge.supports(
          settings: settings,
          shapes: shapes,
          squareHighlights: squareHighlights,
          lastMove: lastMove,
          onTouchedSquare: onTouchedSquare,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        )) {
      return TesseraChessgroundBridge.board(
        context: context,
        size: size,
        orientation: orientation,
        fen: fen,
        lastMove: lastMove,
        settings: settings,
        squareHighlights: squareHighlights,
        pieceRotations: pieceRotations,
      );
    }
    return cg.StaticChessboard(
      size: size,
      orientation: orientation,
      fen: fen,
      lastMove: lastMove,
      settings: settings,
      shapes: shapes,
      squareHighlights: squareHighlights,
      pieceRotations: pieceRotations,
      onTouchedSquare: onTouchedSquare,
      renderer: kTesseraBoards ? const TesseraChessgroundRenderer() : null,
    );
  }
}

/// Maps chessground's board settings onto Tessera, drawing what chessground
/// draws: its square colours or board texture, its piece images, its
/// coordinates, its highlight colours and its move animation.
abstract final class TesseraChessgroundBridge {
  /// Whether Tessera's own board draws a board with these arguments
  /// exactly as chessground would. The others go through
  /// [TesseraChessgroundRenderer], which draws them as chessground does.
  static bool supports({
    required cg.StaticChessboardSettings settings,
    required Set<cg.Shape> shapes,
    required Map<Square, cg.SquareHighlight> squareHighlights,
    required Move? lastMove,
    required void Function(Square)? onTouchedSquare,
    required double devicePixelRatio,
  }) {
    if (settings.border != null ||
        settings.blindfoldMode ||
        settings.brightness != 1.0 ||
        settings.hue != 0.0 ||
        settings.pieceOrientationBehavior !=
            cg.PieceOrientationBehavior.facingUser ||
        shapes.isNotEmpty ||
        onTouchedSquare != null ||
        lastMove is DropMove) {
      return false;
    }
    if (_uniformRadius(settings.borderRadius) == null) return false;
    if (settings.pieceAssets.length != PieceKind.values.length) return false;
    if (!spriteSheetFits(settings.pieceAssets, devicePixelRatio)) return false;
    final scheme = settings.colorScheme;
    if (scheme.lastMove.image != null) return false;
    for (final highlight in squareHighlights.values) {
      if (highlight.details.image != null) return false;
    }
    for (final background in [
      scheme.background,
      scheme.whiteCoordBackground,
      scheme.blackCoordBackground,
    ]) {
      if (background is! cg.SolidColorChessboardBackground &&
          background is! cg.ImageChessboardBackground) {
        return false;
      }
    }
    return true;
  }

  /// Whether chessground draws [assets] from its sprite sheet, as Tessera's
  /// own board always does. The sheet (four tiles a row, each piece with a
  /// quarter of its size as padding on every side) must fit 2048 px: the
  /// 2.0x images (256 px) fit, the 3.0x ones (384 px) do not, and
  /// chessground then draws each piece on its own, filtering its edges
  /// differently. Before chessground has decoded the images, the ratio
  /// says which variant it will pick: `AssetImage` takes 2.0x up to a ratio
  /// of 2.5 (the midpoint to 3.0x) and 3.0x above it.
  static bool spriteSheetFits(cg.PieceAssets assets, double devicePixelRatio) {
    var edge = 0;
    for (final asset in assets.values) {
      final image = cg.ChessgroundImages.instance.get(asset);
      if (image == null) return devicePixelRatio <= 2.5;
      if (image.width != image.height) return false;
      edge = math.max(edge, image.width);
    }
    final padding = math.max(2, (edge / 4).ceil());
    final tile = edge + padding * 2;
    final columns = math.min(4, assets.length);
    final rows = (assets.length / columns).ceil();
    return tile * columns <= 2048 && tile * rows <= 2048;
  }

  /// The Tessera board for arguments [supports] accepted.
  static Widget board({
    required BuildContext context,
    required double size,
    required Side orientation,
    required String fen,
    required Move? lastMove,
    required cg.StaticChessboardSettings settings,
    required Map<Square, cg.SquareHighlight> squareHighlights,
    required Map<Square, double> pieceRotations,
  }) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final radius = _uniformRadius(settings.borderRadius)!;
    final move = settings.showLastMove ? lastMove : null;
    Widget board = TesseraBoard(
      fen: fen,
      orientation:
          orientation == Side.white ? TesseraSide.white : TesseraSide.black,
      lastMove: move is NormalMove ? TesseraMove(move.from, move.to) : null,
      theme: TesseraTheme(
        board: boardTheme(settings, orientation),
        pieces: pieceSet(
          settings.pieceAssets,
          resolution: dpr,
          duration: settings.animationDuration,
        ),
      ),
      borderRadius: radius,
      coordinates: settings.enableCoordinates,
      animate: settings.animationDuration > Duration.zero,
      squareTints:
          squareHighlights.isEmpty
              ? const {}
              : {
                for (final MapEntry(key: square, value: highlight)
                    in squareHighlights.entries)
                  if (highlight.details.solidColor case final color?)
                    square: color,
              },
      pieceRotations: pieceRotations,
    );
    // chessground paints the shadow from a decoration behind the board and
    // clips the squares to the radius; Tessera bakes the radius into its
    // surface, so only the shadow needs a widget.
    if (settings.boxShadow.isNotEmpty) {
      board = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: settings.boxShadow,
        ),
        child: board,
      );
    }
    return SizedBox.square(dimension: size, child: board);
  }

  static final Map<_BoardKey, TesseraBoardTheme> _boards = {};

  /// The board theme for a colour scheme. chessground draws the
  /// coordinates from the orientation's coordinate background, so its
  /// colours (and texture) are the ones used when coordinates are shown.
  static TesseraBoardTheme boardTheme(
    cg.StaticChessboardSettings settings,
    Side orientation,
  ) {
    final scheme = settings.colorScheme;
    final background =
        settings.enableCoordinates
            ? orientation == Side.white
                ? scheme.whiteCoordBackground
                : scheme.blackCoordBackground
            : scheme.background;
    return _theme(
      background,
      scheme.lastMove.solidColor ?? const Color(0x00000000),
    );
  }

  /// The squares (or texture) and coordinates of [background] alone, for a
  /// board whose highlights are drawn by someone else
  /// ([TesseraChessgroundRenderer]).
  static TesseraBoardTheme surfaceTheme(cg.ChessboardBackground background) =>
      _theme(background, const Color(0x00000000));

  static TesseraBoardTheme _theme(
    cg.ChessboardBackground background,
    Color lastMove,
  ) {
    final image =
        background is cg.ImageChessboardBackground ? background.image : null;
    final key = (
      light: background.lightSquare.toARGB32(),
      dark: background.darkSquare.toARGB32(),
      image: image?.keyName,
      lastMove: lastMove.toARGB32(),
    );
    final hit = _boards[key];
    if (hit != null) return hit;
    if (_boards.length >= 32) _boards.remove(_boards.keys.first);
    final id =
        'chessground:${key.light.toRadixString(16)}:'
        '${key.dark.toRadixString(16)}:${key.image ?? '-'}:'
        '${key.lastMove.toRadixString(16)}';
    return _boards[key] = TesseraBoardTheme(
      id: id,
      light: background.lightSquare,
      dark: background.darkSquare,
      image: image,
      lastMove: lastMove,
      // chessground tints both squares of the last move alike.
      lastMoveOrigin: lastMove,
      coordinateStyle: TesseraCoordinateStyle.classic,
      // chessground paints 64 rectangles; their shared edges match only if
      // Tessera bakes them the same way.
      seams: true,
    );
  }

  static final Expando<Map<(double, Duration), TesseraPieceSet>> _sets =
      Expando('tessera piece sets');

  /// The piece set for chessground's [assets], decoded at [resolution] as
  /// chessground decodes them, moving as chessground moves them over
  /// [duration].
  static TesseraPieceSet pieceSet(
    cg.PieceAssets assets, {
    required double resolution,
    required Duration duration,
  }) {
    final bySize = _sets[assets] ??= {};
    final key = (resolution, duration);
    final hit = bySize[key];
    if (hit != null) return hit;
    final king = assets[PieceKind.whiteKing]!;
    return bySize[key] = TesseraPieceSet.images(
      id: 'chessground:${king.keyName}@$resolution',
      resolution: resolution,
      image:
          (kind, {required black}) =>
              assets[_kinds[kind - 1 + (black ? 6 : 0)]]!,
      motion: TesseraMotion(
        flight: TesseraFlight.straight,
        capture: TesseraCapture.fadeAway,
        promotion: TesseraPromotion.swap,
        duration: duration,
      ),
    );
  }

  /// Tessera's kinds (pawn = 1 .. king = 6) in chessground's order.
  static const List<PieceKind> _kinds = [
    PieceKind.whitePawn,
    PieceKind.whiteKnight,
    PieceKind.whiteBishop,
    PieceKind.whiteRook,
    PieceKind.whiteQueen,
    PieceKind.whiteKing,
    PieceKind.blackPawn,
    PieceKind.blackKnight,
    PieceKind.blackBishop,
    PieceKind.blackRook,
    PieceKind.blackQueen,
    PieceKind.blackKing,
  ];

  /// The radius of [radius] when all four corners share one circular
  /// radius, which is what Tessera bakes into its surface.
  static double? _uniformRadius(BorderRadiusGeometry radius) {
    if (radius is! BorderRadius) return null;
    final r = radius.topLeft;
    if (r.x != r.y ||
        radius.topRight != r ||
        radius.bottomLeft != r ||
        radius.bottomRight != r) {
      return null;
    }
    return r.x;
  }
}

typedef _BoardKey = ({int light, int dark, String? image, int lastMove});
