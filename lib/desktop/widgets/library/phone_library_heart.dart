import 'package:flutter/widgets.dart';

/// The same eleven-column heart and two reds as the phone's My Space tile.
class PhoneLibraryHeart extends StatelessWidget {
  const PhoneLibraryHeart({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _PixelHeart()),
    ),
  );
}

class _PixelHeart extends CustomPainter {
  const _PixelHeart();
  static const _rows = [
    '.XXX...XXX.',
    'XXXXX.XXXXX',
    'XXXXXXXXXXX',
    'XXXXXXXXXXX',
    'XXXXXXXXXXX',
    '.XXXXXXXXX.',
    '..XXXXXXX..',
    '...XXXXX...',
    '....XXX....',
    '.....X.....',
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.shortestSide / 11;
    final paint = Paint();
    final block = cell * .83;
    for (var y = 0; y < _rows.length; y++) {
      for (var x = 0; x < _rows[y].length; x++) {
        if (_rows[y][x] != 'X') continue;
        final light = ((x * 31 + y * 13 + x * y * 7) % 23) / 22;
        paint.color = (light > 0.8
                ? const Color(0xffff8a7f)
                : const Color(0xfff5453a))
            .withValues(alpha: .5 + .5 * light);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset((x + .5) * cell, (y + 1) * cell),
            width: block,
            height: block,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PixelHeart oldDelegate) => false;
}
