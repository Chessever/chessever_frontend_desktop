import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';

/// The phone's welcome picture: the pawn that became a queen. Dark in both
/// themes, so words and controls on it use [PremiumTone.scene]. The paywall has
/// pictures of its own (paywall_scene.dart).
abstract final class WelcomeArt {
  /// The scene's darkest tone: the page under it and what it fades into.
  static const tint = Color(0xFF0A1426);
  static const asset = 'assets/premium/premium_welcome.webp';
  static const width = 780.0;
  static const height = 1688.0;
}

/// Draws the picture across the box from its top, [lift] of its width cut off the
/// sky, and fades it into its own tint between [fadeFrom] and [fadeTo]
/// (pixels), where the words begin.
class WelcomeBackdrop extends StatelessWidget {
  const WelcomeBackdrop({
    super.key,
    required this.fadeFrom,
    required this.fadeTo,
    this.lift = 0,
    this.veil = .93,
  });

  final double fadeFrom;
  final double fadeTo;
  final double lift;

  /// How much of the board the lower part hides.
  final double veil;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        double at(double y) => (y / size.height).clamp(0.0, 1.0);
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: WelcomeArt.tint),
              Positioned(
                left: 0,
                top: -size.width * lift,
                width: size.width,
                height: size.width * WelcomeArt.height / WelcomeArt.width,
                child: Image.asset(
                  WelcomeArt.asset,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, at(fadeFrom), at(fadeTo), 1],
                    colors: [
                      WelcomeArt.tint.withValues(alpha: 0),
                      WelcomeArt.tint.withValues(alpha: 0),
                      WelcomeArt.tint.withValues(alpha: veil),
                      WelcomeArt.tint,
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The scene beside the words on a wide screen: as tall as the window, never
/// drawn wider than it stays sharp, and dissolved into the page on both sides.
class WelcomePanel extends StatelessWidget {
  const WelcomePanel({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback:
          (bounds) => const LinearGradient(
            // Eased, so no edge of the picture shows as a band in the sky.
            stops: [0, .1, .24, .42, .58, .8, .93, 1],
            colors: [
              Color(0x00000000),
              Color(0x14000000),
              Color(0x73000000),
              Color(0xEB000000),
              Color(0xFF000000),
              Color(0xD9000000),
              Color(0x40000000),
              Color(0x00000000),
            ],
          ).createShader(bounds),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Settle(
            child: Image.asset(
              WelcomeArt.asset,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -.72),
              filterQuality: FilterQuality.medium,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .62, 1],
                colors: [
                  WelcomeArt.tint.withValues(alpha: 0),
                  WelcomeArt.tint.withValues(alpha: 0),
                  WelcomeArt.tint,
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The picture is complete from its first frame and only comes to rest.
class _Settle extends StatelessWidget {
  const _Settle({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? child
          : TweenAnimationBuilder<double>(
            tween: Tween(begin: 1.06, end: 1),
            duration: const Duration(milliseconds: 1600),
            curve: DesktopMotion.smoothOut,
            builder:
                (_, scale, child) => Transform.scale(
                  scale: scale,
                  alignment: const Alignment(0, -.2),
                  child: child,
                ),
            child: child,
          );
}
