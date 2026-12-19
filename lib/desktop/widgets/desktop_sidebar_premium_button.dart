import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/sidebar_rail.dart';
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

  /// Height of the button on the collapsed rail. The sidebar passes the
  /// same height for both rail widths so the button never changes height.
  final double collapsedSize;

  /// Height of the labelled button on the expanded rail.
  final double expandedHeight;

  /// Space above and below the button.
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return WebBlackFridayOffer(
        builder: (offer) => _buildButton(context, offer),
      );
    }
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
    final foreground =
        press == null
            ? context.chessColors.background.withValues(alpha: 0.5)
            : context.chessColors.background;
    // One layout on both rail widths: the button fills the rail, the glyph
    // keeps the nav icon column and the narrower rail clips the faded label,
    // so collapsing the rail moves nothing.
    final button = SizedBox(
      height: expanded ? expandedHeight : collapsedSize,
      child: FButton.raw(
        style:
            (style) => style.copyWith(
              decoration: _premiumDecoration(context, radius: 8),
            ),
        onPress: press,
        child: SidebarRailClip(
          child: Row(
            children: [
              const SizedBox(width: SidebarRailMetrics.iconInset),
              Icon(
                Icons.workspace_premium_rounded,
                size: SidebarRailMetrics.iconSize,
                color: foreground,
              ),
              const SizedBox(width: SidebarRailMetrics.labelGap),
              Expanded(
                child: SidebarRailLabel(
                  visible: expanded,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return FTheme(
      data: context.chessColors.forui,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: SidebarRailMetrics.inset,
          vertical: verticalPadding,
        ),
        child: DesktopTooltip(
          message:
              showOffer
                  ? '40% off your first monthly or annual payment with code BFC'
                  : (expanded ? '' : 'Get Premium'),
          // The faded label leaves the semantics tree on the collapsed rail.
          child: expanded ? button : Semantics(label: label, child: button),
        ),
      ),
    );
  }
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
