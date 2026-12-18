import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/web/web_black_friday_offer.dart';

class DesktopSidebarPremiumButton extends StatelessWidget {
  const DesktopSidebarPremiumButton({
    super.key,
    required this.expanded,
    required this.onPress,
    this.collapsedSize = 44,
    this.expandedHeight = 36,
    this.verticalPadding = 8,
  });

  final bool expanded;
  final VoidCallback? onPress;

  /// Edge of the square icon button on the collapsed rail.
  final double collapsedSize;

  /// Height of the labelled button on the expanded rail.
  final double expandedHeight;

  /// Space above and below the button.
  final double verticalPadding;

  static const double _expandedIconSize = 16;
  static const double _collapsedIconSize = 18;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb)
      return WebBlackFridayOffer(
        builder: (offer) => _buildButton(context, offer),
      );
    return _buildButton(context, false);
  }

  Widget _buildButton(BuildContext context, bool showOffer) {
    final label = showOffer ? 'Black Friday · 40% off' : 'Get Premium';
    final press =
        onPress == null
            ? null
            : () {
              WebEvent.premiumClick.track(WebPlacement.sidebar);
              onPress?.call();
            };
    // Padding is derived from the box so the glyph stays centred at every
    // sidebar density.
    final button =
        expanded
            ? SizedBox(
              height: expandedHeight,
              child: FButton(
                style: _premiumButtonStyle(
                  context,
                  verticalPadding: math.max(
                    0,
                    (expandedHeight - _expandedIconSize) / 2,
                  ),
                ),
                onPress: press,
                mainAxisSize: MainAxisSize.max,
                prefix: const Icon(Icons.workspace_premium_rounded),
                child: Text(label),
              ),
            )
            : SizedBox(
              width: collapsedSize,
              height: collapsedSize,
              child: FButton.icon(
                style: _premiumIconButtonStyle(
                  context,
                  padding: math.max(
                    0,
                    (collapsedSize - _collapsedIconSize) / 2,
                  ),
                ),
                onPress: press,
                child: const Icon(Icons.workspace_premium_rounded),
              ),
            );

    return FTheme(
      data: context.chessColors.forui,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: verticalPadding,
        ),
        child: DesktopTooltip(
          message:
              showOffer
                  ? '40% off your first monthly or annual payment with code BFC'
                  : (expanded ? '' : 'Get Premium'),
          child:
              showOffer && !expanded
                  ? Semantics(label: label, child: button)
                  : button,
        ),
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _premiumButtonStyle(
  BuildContext context, {
  required double verticalPadding,
}) {
  return FButtonStyle.primary(
    (style) => style.copyWith(
      decoration: _premiumDecoration(context, radius: 8),
      contentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: verticalPadding,
            ),
            spacing: 8,
            textStyle: _premiumTextStyle(context),
            iconStyle: _premiumIconStyle(
              context,
              size: DesktopSidebarPremiumButton._expandedIconSize,
            ),
          ),
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle style) _premiumIconButtonStyle(
  BuildContext context, {
  required double padding,
}) {
  return FButtonStyle.primary(
    (style) => style.copyWith(
      decoration: _premiumDecoration(context, radius: 8),
      iconContentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.all(padding),
            iconStyle: _premiumIconStyle(
              context,
              size: DesktopSidebarPremiumButton._collapsedIconSize,
            ),
          ),
    ),
  );
}

FWidgetStateMap<BoxDecoration> _premiumDecoration(
  BuildContext context, {
  required double radius,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: BoxDecoration(
      color: context.chessColors.accent.withValues(alpha: 0.38),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: context.chessColors.accent.withValues(alpha: 0.24),
      ),
    ),
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color: context.chessColors.accent,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: context.chessColors.highlight.withValues(alpha: 0.72),
      ),
    ),
    WidgetState.any: BoxDecoration(
      color: context.chessColors.accent.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: context.chessColors.accent.withValues(alpha: 0.46),
      ),
    ),
  });
}

FWidgetStateMap<TextStyle> _premiumTextStyle(BuildContext context) {
  return FWidgetStateMap({
    WidgetState.disabled: TextStyle(
      color: context.chessColors.background.withValues(alpha: 0.5),
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1,
    ),
    WidgetState.any: TextStyle(
      color: context.chessColors.background,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      height: 1,
    ),
  });
}

FWidgetStateMap<IconThemeData> _premiumIconStyle(
  BuildContext context, {
  required double size,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: IconThemeData(
      color: context.chessColors.background.withValues(alpha: 0.5),
      size: size,
    ),
    WidgetState.any: IconThemeData(
      color: context.chessColors.background,
      size: size,
    ),
  });
}
