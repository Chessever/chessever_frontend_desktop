import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';

/// The plans determine the height. Changing the season only replaces the
/// backdrop, keeping the plan selector and checkout controls mounted.
class SitePremiumScene extends StatelessWidget {
  const SitePremiumScene({
    super.key,
    required this.child,
    required this.winter,
  });

  final Widget child;
  final bool winter;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: IgnorePointer(
          child:
              winter
                  ? const _WinterSquare()
                  : DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -.55),
                        radius: .72,
                        colors: [
                          Color.alphaBlend(
                            context.chessColors.accent.withValues(alpha: .12),
                            context.chessColors.background,
                          ),
                          context.chessColors.background,
                        ],
                      ),
                    ),
                  ),
        ),
      ),
      // Keep the winter scene visible behind the dark light-mode heading.
      if (winter && context.chessColors.isLight)
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: context.chessColors.background.withValues(alpha: .86),
            ),
          ),
        ),
      child,
    ],
  );
}

class _WinterSquare extends StatelessWidget {
  const _WinterSquare();

  static const _sky = Color(0xFF0E171D);

  // Foreground gradients let the snow fade into the matching sky and the
  // whole scene into the page without offscreen masks during scrolling.
  static final _snowFade = _fade(
    _sky,
    [0.70, 0.76, 0.82, 0.88, 0.94, 1],
    [0, 0.14, 0.34, 0.56, 0.78, 1],
  );
  static final _pageFade = _fade(
    kBackgroundColor,
    [0.72, 0.77, 0.81, 0.85, 0.89, 0.93, 0.97, 1],
    [0, 0.10, 0.26, 0.45, 0.64, 0.80, 0.92, 1],
  );

  static BoxDecoration _fade(
    Color color,
    List<double> stops,
    List<double> opacity,
  ) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: stops,
      colors: [for (final alpha in opacity) color.withValues(alpha: alpha)],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The original Premium art is 480×216. Keep its pixels square and
      // crop the sides, with more space for wrapped headings on phones.
      final width = constraints.maxWidth;
      final scale = (width / 480).ceil().clamp(1, 5);
      final top = switch (scale) {
        1 => 372.0,
        2 => 300.0,
        3 => 192.0,
        _ => 158.0,
      };
      final sceneWidth = 480.0 * scale;
      return Container(
        decoration: BoxDecoration(
          color: _sky,
          image: DecorationImage(
            image: const AssetImage('assets/site_pages/premium-sky-stars.png'),
            alignment: Alignment.topCenter,
            scale: 1 / scale,
            fit: BoxFit.none,
            repeat: ImageRepeat.repeat,
            filterQuality: FilterQuality.none,
          ),
        ),
        foregroundDecoration: _pageFade,
        child: Stack(
          children: [
            Positioned(
              top: top,
              left: ((width - sceneWidth) / 2).roundToDouble(),
              width: sceneWidth,
              height: 216.0 * scale,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: _snowFade,
                child: Image.asset(
                  'assets/site_pages/premium-winter-poster.png',
                  excludeFromSemantics: true,
                  filterQuality: FilterQuality.none,
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
