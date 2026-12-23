import 'package:flutter/material.dart';

import 'package:chessever/desktop/auth/desktop_access_decision.dart';
import 'package:chessever/desktop/widgets/paywall/premium_showcase.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';

/// The phone's chess scenes. They are dark in both themes, so words and
/// controls on them always use [PremiumTone.scene].
enum PremiumScene {
  lineup(Color(0xFF081224), 'assets/premium/premium_lineup.webp'),
  fallenKing(Color(0xFF140C16), 'assets/premium/premium_fallen.webp'),
  board(Color(0xFF031018), 'assets/premium/premium_board.webp'),
  promoted(Color(0xFF0A1426), 'assets/premium/premium_welcome.webp');

  const PremiumScene(this.tint, this.asset);

  /// The scene's darkest tone: the page under it and what it fades into.
  final Color tint;
  final String asset;

  static const width = 780.0;
  static const height = 1688.0;

  /// The scene that fits what the reader tapped, as on the phone.
  static PremiumScene forReason(DesktopAccessReason? reason) =>
      switch (reason) {
        DesktopAccessReason.quotaFavoritePlayers => lineup,
        DesktopAccessReason.premiumEventDiscovery ||
        DesktopAccessReason.premiumCommunityLikesNotToday ||
        DesktopAccessReason.premiumMiniatureNotToday => fallenKing,
        _ => board,
      };
}

/// Draws [scene] across the box from its top, [lift] of its width cut off the
/// sky, and fades it into its own tint between [fadeFrom] and [fadeTo]
/// (pixels), where the words begin.
class PremiumSceneBackdrop extends StatelessWidget {
  const PremiumSceneBackdrop(
    this.scene, {
    super.key,
    required this.fadeFrom,
    required this.fadeTo,
    this.lift = 0,
    this.veil = .93,
  });

  final PremiumScene scene;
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
              ColoredBox(color: scene.tint),
              Positioned(
                left: 0,
                top: -size.width * lift,
                width: size.width,
                height: size.width * PremiumScene.height / PremiumScene.width,
                child: Image.asset(
                  scene.asset,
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
                      scene.tint.withValues(alpha: 0),
                      scene.tint.withValues(alpha: 0),
                      scene.tint.withValues(alpha: veil),
                      scene.tint,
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
class PremiumScenePanel extends StatelessWidget {
  const PremiumScenePanel(this.scene, {super.key});

  final PremiumScene scene;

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
              scene.asset,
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
                  scene.tint.withValues(alpha: 0),
                  scene.tint.withValues(alpha: 0),
                  scene.tint,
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
