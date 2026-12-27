import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/theme/app_theme.dart';

enum DesktopPaywallButtonTone { primary, secondary, ghost }

class DesktopPaywallButton extends StatelessWidget {
  const DesktopPaywallButton({
    super.key,
    required this.label,
    required this.onPress,
    this.tone = DesktopPaywallButtonTone.secondary,
    this.prefix,
    this.suffix,
    this.fillWidth = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPress;
  final DesktopPaywallButtonTone tone;
  final Widget? prefix;
  final Widget? suffix;
  final bool fillWidth;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final button = FButton(
      style: desktopPaywallButtonStyle(context, tone),
      onPress: loading ? null : onPress,
      mainAxisSize: fillWidth ? MainAxisSize.max : MainAxisSize.min,
      prefix:
          loading
              ? FCircularProgress(
                style:
                    (style) => style.copyWith(
                      iconStyle: _paywallProgressIconStyle(context, tone),
                    ),
              )
              : prefix,
      suffix: suffix,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );

    return FTheme(
      data: context.chessColors.forui,
      child:
          fillWidth ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) desktopPaywallButtonStyle(
  BuildContext context,
  DesktopPaywallButtonTone tone,
) {
  final ghost = tone == DesktopPaywallButtonTone.ghost;
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _paywallButtonDecoration(context, tone),
      contentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.symmetric(
              horizontal: ghost ? 14 : 16,
              vertical: ghost ? 10 : 12,
            ),
            spacing: 8,
            textStyle: _paywallButtonTextStyle(context, tone),
            iconStyle: _paywallButtonIconStyle(context, tone),
          ),
    ),
  );
}

FWidgetStateMap<BoxDecoration> _paywallButtonDecoration(
  BuildContext context,
  DesktopPaywallButtonTone tone,
) {
  final primary = tone == DesktopPaywallButtonTone.primary;
  final ghost = tone == DesktopPaywallButtonTone.ghost;
  final radius = BorderRadius.circular(7);

  return FWidgetStateMap({
    WidgetState.disabled: BoxDecoration(
      color:
          primary
              ? context.chessColors.accent.withValues(alpha: 0.22)
              : (ghost
                  ? Colors.transparent
                  : context.chessColors.panel.withValues(alpha: 0.5)),
      borderRadius: radius,
      border: Border.all(
        color:
            primary
                ? context.chessColors.accent.withValues(alpha: 0.18)
                : (ghost
                    ? context.chessColors.foreground.withValues(alpha: 0.04)
                    : context.chessColors.divider.withValues(alpha: 0.45)),
      ),
    ),
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color:
          primary
              ? context.chessColors.accentHover
              : (ghost
                  ? context.chessColors.accent.withValues(alpha: 0.10)
                  : context.chessColors.accent.withValues(alpha: 0.13)),
      borderRadius: radius,
      border: Border.all(
        color:
            primary
                ? context.chessColors.accent.withValues(alpha: 0.85)
                : context.chessColors.accent.withValues(alpha: 0.42),
      ),
    ),
    WidgetState.any: BoxDecoration(
      color:
          primary
              ? context.chessColors.accent
              : (ghost ? Colors.transparent : context.chessColors.panel),
      borderRadius: radius,
      border: Border.all(
        color:
            primary
                ? context.chessColors.accent.withValues(alpha: 0.7)
                : (ghost
                    ? context.chessColors.foreground.withValues(alpha: 0.06)
                    : context.chessColors.divider),
      ),
    ),
  });
}

FWidgetStateMap<TextStyle> _paywallButtonTextStyle(
  BuildContext context,
  DesktopPaywallButtonTone tone,
) {
  final primary = tone == DesktopPaywallButtonTone.primary;
  final ghost = tone == DesktopPaywallButtonTone.ghost;

  return FWidgetStateMap({
    WidgetState.disabled: TextStyle(
      color:
          primary
              ? context.chessColors.background.withValues(alpha: 0.55)
              : context.chessColors.foreground.withValues(alpha: 0.32),
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.15,
    ),
    WidgetState.hovered | WidgetState.pressed: TextStyle(
      color:
          primary
              ? context.chessColors.background
              : context.chessColors.foreground,
      fontSize: 13,
      fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: 0,
      height: 1.15,
    ),
    WidgetState.any: TextStyle(
      color:
          primary
              ? context.chessColors.background
              : (ghost
                  ? context.chessColors.secondary
                  : context.chessColors.foreground),
      fontSize: 13,
      fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: 0,
      height: 1.15,
    ),
  });
}

FWidgetStateMap<IconThemeData> _paywallButtonIconStyle(
  BuildContext context,
  DesktopPaywallButtonTone tone,
) {
  final primary = tone == DesktopPaywallButtonTone.primary;
  final ghost = tone == DesktopPaywallButtonTone.ghost;
  return FWidgetStateMap({
    WidgetState.disabled: IconThemeData(
      color:
          primary
              ? context.chessColors.background.withValues(alpha: 0.55)
              : context.chessColors.foreground.withValues(alpha: 0.32),
      size: 15,
    ),
    WidgetState.hovered | WidgetState.pressed: IconThemeData(
      color:
          primary ? context.chessColors.background : context.chessColors.accent,
      size: 15,
    ),
    WidgetState.any: IconThemeData(
      color:
          primary
              ? context.chessColors.background
              : (ghost
                  ? context.chessColors.muted
                  : context.chessColors.accent),
      size: 15,
    ),
  });
}

IconThemeData _paywallProgressIconStyle(
  BuildContext context,
  DesktopPaywallButtonTone tone,
) {
  final primary = tone == DesktopPaywallButtonTone.primary;
  return IconThemeData(
    color:
        primary ? context.chessColors.background : context.chessColors.accent,
    size: 15,
  );
}
