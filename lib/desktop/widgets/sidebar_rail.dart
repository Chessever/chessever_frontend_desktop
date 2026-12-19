import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Geometry every sidebar row shares, so a row's icon sits at the same x and
/// y on the collapsed (72 px) and the expanded (240 px) rail. Only the rail's
/// width animates: each row lays out at its expanded width and the narrower
/// rail clips it, so nothing re-centres or reflows between the two states.
abstract final class SidebarRailMetrics {
  /// Space between the rail edge and a row's pill.
  static const double inset = 12;

  /// Left edge of a row's icon inside its pill. On the collapsed rail the
  /// pill is 48 px wide, so an 18 px icon here is centred on x = 36, the
  /// rail's centre line.
  static const double iconInset = 15;

  static const double iconSize = 18;

  /// Space between the icon and the label.
  static const double labelGap = 12;

  /// Width of a row's pill on the expanded rail (240 px less both insets).
  static const double expandedPillWidth = 216;

  /// How long a label takes to fade when the rail opens or closes.
  static const Duration labelFade = Duration(milliseconds: 140);
}

/// Lays [child] out at least [minWidth] wide from the left edge and clips
/// whatever does not fit, so a row's content keeps its expanded layout while
/// the rail is narrower. Relayout only: no rebuild per animation frame.
class SidebarRailClip extends StatelessWidget {
  const SidebarRailClip({
    super.key,
    required this.child,
    this.minWidth = SidebarRailMetrics.expandedPillWidth,
  });

  final Widget child;
  final double minWidth;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: CustomSingleChildLayout(
      delegate: _MinWidthLayout(minWidth),
      child: child,
    ),
  );
}

class _MinWidthLayout extends SingleChildLayoutDelegate {
  const _MinWidthLayout(this.minWidth);

  final double minWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.max(constraints.maxWidth, minWidth);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  bool shouldRelayout(_MinWidthLayout oldDelegate) =>
      oldDelegate.minWidth != minWidth;
}

/// A row label that fades out as the rail closes and back in as it opens.
/// It stays in the layout either way, so it never pushes the icon.
class SidebarRailLabel extends StatelessWidget {
  const SidebarRailLabel({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration:
        sidebarReduceMotion(context)
            ? Duration.zero
            : SidebarRailMetrics.labelFade,
    curve: Curves.easeOut,
    child: child,
  );
}

/// Whether the reader asked the system for reduced motion.
bool sidebarReduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;
