/// "It's yours.": the moment a bought collection is confirmed, on desktop
/// and app.chessever.com (design §7.3). A separate file from the phone's,
/// which pulls in mobile plugins.
///
/// The real cover settles into place on a spring while four photo-mount
/// corners close onto its corners, as if the book were being mounted into
/// the reader's library. Everything is on screen from the first frame: the
/// motion only moves what is already visible.
library;

import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/widgets/paywall/web_premium_paywall.dart';
import 'package:chessever/theme/app_theme.dart';

/// The cover's width; its height follows the kind (a book stands upright).
const double kCollectionCelebrationCoverWidth = 200;

/// Shows the celebration over a black barrier. It stays until the reader
/// acts: "Open the collection" runs [onOpen], Escape just closes.
Future<void> showCollectionCelebration(
  BuildContext context, {
  required String title,
  String? coverUrl,
  bool portrait = true,
  VoidCallback? onOpen,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: "It's yours.",
    barrierColor: Colors.black.withValues(alpha: 0.85),
    // No fade: the page is fully drawn on its first frame.
    transitionDuration: Duration.zero,
    pageBuilder:
        (dialogContext, _, _) => CollectionCelebration(
          title: title,
          coverUrl: coverUrl,
          portrait: portrait,
          onOpen: () {
            Navigator.of(dialogContext).pop();
            onOpen?.call();
          },
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
  );
}

/// The celebration's page. Public so a test can pump it on its own.
class CollectionCelebration extends StatefulWidget {
  const CollectionCelebration({
    super.key,
    required this.title,
    required this.onOpen,
    required this.onClose,
    this.coverUrl,
    this.portrait = true,
  });

  final String title;
  final String? coverUrl;
  final bool portrait;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  State<CollectionCelebration> createState() => _CollectionCelebrationState();
}

class _CollectionCelebrationState extends State<CollectionCelebration>
    with SingleTickerProviderStateMixin {
  /// 0 is where the motion starts (the cover 16 px low and turned 2°, the
  /// corners apart), 1 where it rests. A spring, so it may pass 1 a little.
  late final AnimationController _settle = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _settle.value = 1;
        return;
      }
      _settle.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 170, damping: 19),
          0,
          1,
          0,
        ),
      );
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coverHeight =
        widget.portrait
            ? kCollectionCelebrationCoverWidth * 1.42
            : kCollectionCelebrationCoverWidth;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _settle,
                    builder: (context, child) {
                      final t = _settle.value;
                      return _MountedCover(
                        progress: t,
                        width: kCollectionCelebrationCoverWidth,
                        height: coverHeight,
                        child: child!,
                      );
                    },
                    child: _CoverArt(
                      url: widget.coverUrl,
                      title: widget.title,
                      width: kCollectionCelebrationCoverWidth,
                      height: coverHeight,
                    ),
                  ),
                  const SizedBox(height: 36),
                  Text(
                    "It's yours.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 28,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'On your phone, desktop and the web.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: 260,
                    child: WebPremiumCheckoutButton(
                      label: 'Open the collection',
                      autofocus: true,
                      onPress: widget.onOpen,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cover on its spring, with the four mount corners closing onto it.
class _MountedCover extends StatelessWidget {
  const _MountedCover({
    required this.progress,
    required this.width,
    required this.height,
    required this.child,
  });

  final double progress;
  final double width;
  final double height;
  final Widget child;

  /// How far each corner starts out from where it lands, along its diagonal.
  static const double _cornerTravel = 22;
  static const double _cornerSize = 26;

  @override
  Widget build(BuildContext context) {
    final rest = 1 - progress;
    final lift = 16 * rest;
    final turn = -2 * math.pi / 180 * rest;
    final apart = _cornerTravel * rest.clamp(0.0, 1.0);
    // Room for the corners' travel, so nothing is clipped at the start.
    const pad = _cornerTravel;
    return SizedBox(
      width: width + pad * 2,
      height: height + pad * 2,
      child: Transform.translate(
        offset: Offset(0, lift),
        child: Transform.rotate(
          angle: turn,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: pad,
                top: pad,
                width: width,
                height: height,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    // One light source above: a tight shadow that falls
                    // straight down, never a halo.
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x73000000),
                        offset: Offset(0, 6),
                        blurRadius: 12,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: child,
                  ),
                ),
              ),
              for (final corner in _Corner.values)
                Positioned(
                  left:
                      corner.isLeft
                          ? pad - apart
                          : pad + width - _cornerSize + apart,
                  top:
                      corner.isTop
                          ? pad - apart
                          : pad + height - _cornerSize + apart,
                  width: _cornerSize,
                  height: _cornerSize,
                  child: CustomPaint(painter: _MountCornerPainter(corner)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Corner {
  topLeft(isTop: true, isLeft: true),
  topRight(isTop: true, isLeft: false),
  bottomLeft(isTop: false, isLeft: true),
  bottomRight(isTop: false, isLeft: false);

  const _Corner({required this.isTop, required this.isLeft});
  final bool isTop;
  final bool isLeft;
}

/// A photo-mount corner: a small paper triangle that holds the cover's
/// corner, its long edge slightly rounded where it would be folded.
class _MountCornerPainter extends CustomPainter {
  const _MountCornerPainter(this.corner);

  final _Corner corner;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final corner0 = Offset(corner.isLeft ? 0 : w, corner.isTop ? 0 : h);
    final alongX = Offset(corner.isLeft ? w : 0, corner0.dy);
    final alongY = Offset(corner0.dx, corner.isTop ? h : 0);
    final path =
        Path()
          ..moveTo(corner0.dx, corner0.dy)
          ..lineTo(alongX.dx, alongX.dy)
          ..lineTo(alongY.dx, alongY.dy)
          ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = kWhiteColor.withValues(alpha: 0.94)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    // The fold: a quiet tonal line along the long edge.
    canvas.drawLine(
      alongX,
      alongY,
      Paint()
        ..color = const Color(0x22000000)
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MountCornerPainter oldDelegate) =>
      oldDelegate.corner != corner;
}

/// The real cover, or the title set on a plain plate when there is none.
class _CoverArt extends StatelessWidget {
  const _CoverArt({
    required this.url,
    required this.title,
    required this.width,
    required this.height,
  });

  final String? url;
  final String title;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final plate = Container(
      width: width,
      height: height,
      color: context.chessColors.hover,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(18),
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 6,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: 17,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final cover = url?.trim() ?? '';
    if (cover.isEmpty) return plate;
    return CachedNetworkImage(
      imageUrl: cover,
      width: width,
      height: height,
      fit: BoxFit.cover,
      fadeInDuration: Duration.zero,
      placeholder: (_, _) => plate,
      errorWidget: (_, _, _) => plate,
      imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
    );
  }
}
