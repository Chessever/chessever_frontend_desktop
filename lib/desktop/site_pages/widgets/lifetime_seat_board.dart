import 'package:chessever/desktop/site_pages/widgets/site_premium_prices.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

/// Purchase number that darkens each square, in row-major order. This is
/// the website's LifetimeSeatBoard.tsx shuffle, precomputed so every target
/// matches JavaScript's 32-bit Math.imul, including Dart compiled to JS.
// dart format off
const _claimRank = [
   80,  38,  86,   7,  41,  37,  17,  50,  88,  24,
   46,   6,  36,  95,  62,  12,  13,  15,  32,  84,
   91,  42,  18,  76,  52,  21,  45,  39,  68,  26,
    1,  89,  10,  51,   8,  72,  77,  65,  99,  34,
   69,  27,  56,  40,  67,  48,  87,  83,  98,  22,
   55,   9,  14,  59,  94,  19,   4, 100,  74,  58,
   35,  57,   5,  70,  61,  20,  54,   2,  53,  29,
   60,  85,  66,  16,  31,  44,  79,  92,  97,  33,
   30,  96,  82,  93,  47,  63,  73,  23,  64,  90,
   43,  11,  71,  81,  25,  78,  28,   3,  49,  75,
];
// dart format on

class LifetimeSeatBoard extends StatelessWidget {
  const LifetimeSeatBoard({super.key, required this.remaining});

  final int remaining;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$remaining of $lifetimeSeatTotal founding seats left',
    excludeSemantics: true,
    child: Wrap(
      spacing: 24,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        CustomPaint(
          size: const Size.square(152),
          painter: _SeatsPainter(remaining),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$remaining',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 36,
                      height: 1.1,
                      color: context.chessColors.foreground,
                    ),
                  ),
                  const TextSpan(text: '  of $lifetimeSeatTotal left'),
                ],
              ),
              style: TextStyle(
                color:
                    context.chessColors.isLight
                        ? context.chessColors.secondary
                        : const Color(0xffb2b7bc),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Founding seats',
              style: TextStyle(
                fontSize: 12,
                color:
                    context.chessColors.isLight
                        ? context.chessColors.secondary
                        : const Color(0xffb2b7bc),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SeatsPainter extends CustomPainter {
  const _SeatsPainter(this.remaining);
  final int remaining;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 2.0;
    final step = (size.shortestSide + gap) / 10;
    final paint = Paint();
    for (var i = 0; i < lifetimeSeatTotal; i++) {
      final row = i ~/ 10;
      final col = i % 10;
      paint.color =
          _claimRank[i] <= lifetimeSeatTotal - remaining
              ? const Color(0xff171717)
              : (row + col).isEven
              ? const Color(0xff22d3ee)
              : const Color(0xff0b5566);
      canvas.drawRect(
        Rect.fromLTWH(col * step, row * step, step - gap, step - gap),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SeatsPainter oldDelegate) =>
      remaining != oldDelegate.remaining;
}
