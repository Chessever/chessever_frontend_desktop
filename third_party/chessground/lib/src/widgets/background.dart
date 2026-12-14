import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/widgets.dart';

/// Base widget for the background of the chessboard.
///
/// See [SolidColorChessboardBackground] and [ImageChessboardBackground] for concrete implementations.
abstract class ChessboardBackground extends StatelessWidget {
  const ChessboardBackground({
    super.key,
    this.coordinates = false,
    this.orientation = Side.white,
    required this.lightSquare,
    required this.darkSquare,
  });

  final bool coordinates;
  final Side orientation;
  final Color lightSquare;
  final Color darkSquare;
}

/// A chessboard background with solid color squares.
class SolidColorChessboardBackground extends ChessboardBackground {
  const SolidColorChessboardBackground({
    super.key,
    super.coordinates,
    super.orientation,
    required super.lightSquare,
    required super.darkSquare,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _SolidColorChessboardPainter(
        lightSquare: lightSquare,
        darkSquare: darkSquare,
        coordinates: coordinates,
        orientation: orientation,
      ),
    );
  }
}

class _SolidColorChessboardPainter extends CustomPainter {
  _SolidColorChessboardPainter({
    required this.lightSquare,
    required this.darkSquare,
    required this.coordinates,
    required this.orientation,
  });

  final Color lightSquare;
  final Color darkSquare;
  final bool coordinates;
  final Side orientation;

  @override
  void paint(Canvas canvas, Size size) {
    final boardSide = size.shortestSide;
    final squareSize = boardSide / 8;
    // Draw 1 light background rect + 1 Path of 32 dark squares (2 draw calls
    // instead of 64 separate drawRect + Paint allocations per board).
    final lightPaint = Paint()
      ..color = lightSquare
      ..isAntiAlias = false;
    final darkPaint = Paint()
      ..color = darkSquare
      ..isAntiAlias = false;
    canvas.drawRect(Rect.fromLTWH(0, 0, boardSide, boardSide), lightPaint);
    final darkPath = Path();
    for (var rank = 0; rank < 8; rank++) {
      final y = rank * squareSize;
      for (var file = 0; file < 8; file++) {
        if ((rank + file).isOdd) {
          darkPath.addRect(
            Rect.fromLTWH(file * squareSize, y, squareSize, squareSize),
          );
        }
      }
    }
    canvas.drawPath(darkPath, darkPaint);

    if (!coordinates) return;

    final onLightStyle = TextStyle(
      inherit: false,
      fontWeight: FontWeight.bold,
      fontSize: 10.0,
      color: darkSquare,
      fontFamily: 'Roboto',
      height: 1.0,
    );
    final onDarkStyle = TextStyle(
      inherit: false,
      fontWeight: FontWeight.bold,
      fontSize: 10.0,
      color: lightSquare,
      fontFamily: 'Roboto',
      height: 1.0,
    );
    const edgeOffset = 2.0;
    for (var rank = 0; rank < 8; rank++) {
      final coord = TextPainter(
        text: TextSpan(
          text: orientation == Side.white ? '${8 - rank}' : '${rank + 1}',
          style: (rank + 7).isEven ? onLightStyle : onDarkStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      coord.paint(
        canvas,
        Offset(
          7 * squareSize + (squareSize - coord.width) - edgeOffset,
          rank * squareSize + edgeOffset,
        ),
      );
      coord.dispose();
    }
    for (var file = 0; file < 8; file++) {
      final coord = TextPainter(
        text: TextSpan(
          text: orientation == Side.white
              ? String.fromCharCode(97 + file)
              : String.fromCharCode(97 + 7 - file),
          style: (7 + file).isEven ? onLightStyle : onDarkStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      coord.paint(
        canvas,
        Offset(
          file * squareSize + edgeOffset,
          7 * squareSize + (squareSize - coord.height) - edgeOffset,
        ),
      );
      coord.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _SolidColorChessboardPainter oldDelegate) {
    return lightSquare != oldDelegate.lightSquare ||
        darkSquare != oldDelegate.darkSquare ||
        coordinates != oldDelegate.coordinates ||
        orientation != oldDelegate.orientation;
  }
}

/// A chessboard background made of an image.
class ImageChessboardBackground extends ChessboardBackground {
  const ImageChessboardBackground({
    super.key,
    super.coordinates,
    super.orientation,
    required super.lightSquare,
    required super.darkSquare,
    required this.image,
  });

  final AssetImage image;

  @override
  Widget build(BuildContext context) {
    if (coordinates) {
      return Stack(
        fit: StackFit.expand,
        alignment: Alignment.topLeft,
        clipBehavior: Clip.none,
        children: [
          Image(image: image, fit: BoxFit.cover),
          CustomPaint(
            size: Size.infinite,
            painter: _ImageBackgroundCoordinatePainter(
              lightSquare: lightSquare,
              darkSquare: darkSquare,
              orientation: orientation,
            ),
          ),
        ],
      );
    } else {
      return Image(image: image, fit: BoxFit.cover);
    }
  }
}

class _ImageBackgroundCoordinatePainter extends CustomPainter {
  _ImageBackgroundCoordinatePainter({
    required this.lightSquare,
    required this.darkSquare,
    required this.orientation,
  });

  final Side orientation;
  final Color lightSquare;
  final Color darkSquare;

  @override
  void paint(Canvas canvas, Size size) {
    final squareSize = size.shortestSide / 8;
    final onLightStyle = TextStyle(
      inherit: false,
      fontWeight: FontWeight.bold,
      fontSize: 10.0,
      color: darkSquare,
      fontFamily: 'Roboto',
      height: 1.0,
    );
    final onDarkStyle = TextStyle(
      inherit: false,
      fontWeight: FontWeight.bold,
      fontSize: 10.0,
      color: lightSquare,
      fontFamily: 'Roboto',
      height: 1.0,
    );
    const edgeOffset = 2.0;
    for (var rank = 0; rank < 8; rank++) {
      final coord = TextPainter(
        text: TextSpan(
          text: orientation == Side.white ? '${8 - rank}' : '${rank + 1}',
          style: (rank + 7).isEven ? onLightStyle : onDarkStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      coord.paint(
        canvas,
        Offset(
          7 * squareSize + (squareSize - coord.width) - edgeOffset,
          rank * squareSize + edgeOffset,
        ),
      );
      coord.dispose();
    }
    for (var file = 0; file < 8; file++) {
      final coord = TextPainter(
        text: TextSpan(
          text: orientation == Side.white
              ? String.fromCharCode(97 + file)
              : String.fromCharCode(97 + 7 - file),
          style: (7 + file).isEven ? onLightStyle : onDarkStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      coord.paint(
        canvas,
        Offset(
          file * squareSize + edgeOffset,
          7 * squareSize + (squareSize - coord.height) - edgeOffset,
        ),
      );
      coord.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _ImageBackgroundCoordinatePainter oldDelegate) {
    return lightSquare != oldDelegate.lightSquare ||
        darkSquare != oldDelegate.darkSquare ||
        orientation != oldDelegate.orientation;
  }
}
