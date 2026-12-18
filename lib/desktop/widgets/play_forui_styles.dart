import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/theme/app_theme.dart';

FBaseButtonStyle Function(FButtonStyle style) playPrimaryActionButtonStyle(
  BuildContext context, {
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 11,
  ),
  double radius = 7,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _actionDecoration(
        context,
        fill: context.chessColors.accent.withValues(alpha: 0.13),
        hoverFill: context.chessColors.accent.withValues(alpha: 0.22),
        border: context.chessColors.accent.withValues(alpha: 0.45),
        hoverBorder: context.chessColors.accent.withValues(alpha: 0.85),
        radius: radius,
      ),
      contentStyle:
          (content) => content.copyWith(
            padding: padding,
            spacing: 8,
            textStyle: _actionTextStyle(
              context,
              idle: context.chessColors.accent,
              hover: context.chessColors.foreground,
            ),
            iconStyle: _actionIconStyle(
              context,
              idle: context.chessColors.accent,
              hover: context.chessColors.foreground,
            ),
          ),
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle style) playSecondaryActionButtonStyle(
  BuildContext context, {
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 11,
  ),
  double radius = 7,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _actionDecoration(
        context,
        fill: context.chessColors.panel,
        hoverFill: context.chessColors.accent.withValues(alpha: 0.13),
        border: context.chessColors.divider,
        hoverBorder: context.chessColors.accent.withValues(alpha: 0.42),
        radius: radius,
      ),
      contentStyle:
          (content) => content.copyWith(
            padding: padding,
            spacing: 8,
            textStyle: _actionTextStyle(
              context,
              idle: context.chessColors.foreground,
              hover: context.chessColors.foreground,
            ),
            iconStyle: _actionIconStyle(
              context,
              idle: context.chessColors.muted,
              hover: context.chessColors.accent,
            ),
          ),
    ),
  );
}

FBaseButtonStyle Function(FButtonStyle style) playDangerActionButtonStyle(
  BuildContext context, {
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 11,
  ),
  double radius = 7,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: _actionDecoration(
        context,
        fill: context.chessColors.error.withValues(alpha: 0.10),
        hoverFill: context.chessColors.error.withValues(alpha: 0.18),
        border: context.chessColors.error.withValues(alpha: 0.42),
        hoverBorder: context.chessColors.error.withValues(alpha: 0.78),
        radius: radius,
      ),
      contentStyle:
          (content) => content.copyWith(
            padding: padding,
            spacing: 8,
            textStyle: _actionTextStyle(
              context,
              idle: context.chessColors.error,
              hover: context.chessColors.foreground,
            ),
            iconStyle: _actionIconStyle(
              context,
              idle: context.chessColors.error,
              hover: context.chessColors.foreground,
            ),
          ),
    ),
  );
}

FWidgetStateMap<BoxDecoration> _actionDecoration(
  BuildContext context, {
  required Color fill,
  required Color hoverFill,
  required Color border,
  required Color hoverBorder,
  required double radius,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: BoxDecoration(
      color: context.chessColors.panel.withValues(alpha: 0.42),
      border: Border.all(
        color: context.chessColors.divider.withValues(alpha: 0.45),
      ),
      borderRadius: BorderRadius.circular(radius),
    ),
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color: hoverFill,
      border: Border.all(color: hoverBorder),
      borderRadius: BorderRadius.circular(radius),
    ),
    WidgetState.any: BoxDecoration(
      color: fill,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(radius),
    ),
  });
}

FWidgetStateMap<TextStyle> _actionTextStyle(
  BuildContext context, {
  required Color idle,
  required Color hover,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: TextStyle(
      color: context.chessColors.foreground.withValues(alpha: 0.32),
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.15,
    ),
    WidgetState.hovered | WidgetState.pressed: TextStyle(
      color: hover,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      height: 1.15,
    ),
    WidgetState.any: TextStyle(
      color: idle,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.15,
    ),
  });
}

FWidgetStateMap<IconThemeData> _actionIconStyle(
  BuildContext context, {
  required Color idle,
  required Color hover,
}) {
  return FWidgetStateMap({
    WidgetState.disabled: IconThemeData(
      color: context.chessColors.foreground.withValues(alpha: 0.32),
      size: 15,
    ),
    WidgetState.hovered | WidgetState.pressed: IconThemeData(
      color: hover,
      size: 15,
    ),
    WidgetState.any: IconThemeData(color: idle, size: 15),
  });
}
