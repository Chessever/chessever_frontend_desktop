import 'package:flutter/material.dart';

import 'package:chessever/theme/app_theme.dart';

/// One size for every button and control that sits beside another: page
/// headers, toolbar rows, dialogs. Primary, secondary, ghost, danger, menu
/// (with a chevron) and icon-only buttons share it and differ only in colour
/// and fill, so a row of them has one height, one radius and one baseline.
abstract final class DesktopButtonMetrics {
  /// Height of every button, search field, select and segmented control.
  static const double height = 38;

  /// Start and end padding of a labelled button.
  static const double horizontalPadding = 14;

  /// Icon (or drawn mark) size in a button.
  static const double iconSize = 16;

  /// Gap between a button's icon, label and chevron.
  static const double gap = 8;

  static const double radius = 8;

  /// A search field's width on desktop: bounded, never stretched across a
  /// wide pane ([DesktopSearchField]'s default, PageToolbar's search).
  static const double searchFieldWidth = 320;

  static const double labelSize = 13;
  static const FontWeight labelWeight = FontWeight.w600;

  /// A button label; one line height, so every label sits on the same
  /// baseline whatever button it is in.
  static TextStyle label(Color color) => TextStyle(
    color: color,
    fontSize: labelSize,
    fontWeight: labelWeight,
    height: 1,
    letterSpacing: 0,
  );
}

/// Shared geometry for controls that occupy a desktop pane toolbar row.
const double desktopToolbarControlHeight = DesktopButtonMetrics.height;

/// Search fields, action buttons, and read-only counters share this radius.
const double desktopToolbarControlRadius = DesktopButtonMetrics.radius;

/// Read-only status surface aligned with interactive toolbar controls.
class DesktopToolbarCountPill extends StatelessWidget {
  const DesktopToolbarCountPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: desktopToolbarControlHeight,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(desktopToolbarControlRadius),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: context.chessColors.secondary,
          fontSize: 11,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
