import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/utils/text_line_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

const double _kCompactExpandedSegmentWidth = 112;
const double _kSegmentedTabsHeight = DesktopButtonMetrics.height;

class DesktopSegmentedTab<T> {
  const DesktopSegmentedTab({
    required this.value,
    required this.label,
    this.icon,
    this.mark,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// A drawn glyph used instead of [icon], such as `LiveFirstMark`. It reads
  /// the segment's colour and size from the ambient icon theme.
  final Widget? mark;
}

/// forui-backed segmented control for desktop pane chrome.
///
/// Keep tab switching out of Material's TabBar/Tooltip stack; the desktop
/// shell standardizes on forui chrome and this helper centralizes the
/// dark zinc defaults for Favorites, Countrymen, and future panes.
class DesktopSegmentedTabs<T> extends StatelessWidget {
  const DesktopSegmentedTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    this.expand = false,
    this.wrap = false,
    this.height = _kSegmentedTabsHeight,
    this.noneSelected = false,
  });

  final List<DesktopSegmentedTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onChanged;

  /// When true no segment is highlighted (e.g. a multi-select filter is on).
  final bool noneSelected;
  final bool expand;
  final double height;

  /// When true, render pills inside a [Wrap] sized to their content so they
  /// flow onto multiple lines in narrow rails instead of overflowing.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (wrap) return _wrappedTabs(context);

          final tabCount = tabs.isEmpty ? 1 : tabs.length;
          final compact =
              expand &&
              constraints.hasBoundedWidth &&
              constraints.maxWidth.isFinite &&
              constraints.maxWidth / tabCount < _kCompactExpandedSegmentWidth;

          return _segmentedRow(context, compact: compact);
        },
      ),
    );
  }

  Widget _wrappedTabs(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final tab in tabs)
          if (height > _kSegmentedTabsHeight)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: _segmentButton(context, tab: tab),
            )
          else
            _segmentButton(context, tab: tab),
      ],
    );
  }

  Widget _segmentedRow(BuildContext context, {required bool compact}) {
    return DesktopSegmentFrame(
      height: height,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment:
            height > _kSegmentedTabsHeight ||
                    _segmentVerticalPadding(context) < _kSegmentVerticalPadding
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            if (expand)
              Expanded(
                child: _segmentButton(context, tab: tabs[i], compact: compact),
              )
            else
              _segmentButton(context, tab: tabs[i]),
          ],
        ],
      ),
    );
  }

  Widget _segmentButton(
    BuildContext context, {
    required DesktopSegmentedTab<T> tab,
    bool compact = false,
  }) {
    final isSelected = !noneSelected && tab.value == selected;
    final icon = tab.mark ?? (tab.icon == null ? null : Icon(tab.icon));
    if (compact && icon != null) {
      return DesktopTooltip(
        message: tab.label,
        child: Semantics(
          button: true,
          label: tab.label,
          child: FButton(
            style: desktopSegmentButtonStyle(
              context,
              selected: isSelected,
              wrap: wrap,
              compact: true,
            ),
            mainAxisSize: MainAxisSize.max,
            selected: isSelected,
            onPress: () => onChanged(tab.value),
            child: icon,
          ),
        ),
      );
    }

    final label = _StableWeightLabel(tab.label);
    final stretched = expand && !wrap;
    return FButton(
      style: desktopSegmentButtonStyle(
        context,
        selected: isSelected,
        wrap: wrap,
        compact: compact,
      ),
      mainAxisSize: stretched ? MainAxisSize.max : MainAxisSize.min,
      selected: isSelected,
      onPress: () => onChanged(tab.value),
      prefix: icon,
      // A wrapped pill keeps its own width, up to the whole line.
      child: stretched || wrap ? Flexible(child: label) : label,
    );
  }
}

/// Names a row of choices for screen readers; on screen the choices say what
/// they are. A row wider than the pane scrolls sideways instead of clipping.
class DesktopFilterGroup extends StatelessWidget {
  const DesktopFilterGroup({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: label,
    child: FocusTraversalGroup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: child,
      ),
    ),
  );
}

/// The well every segmented control sits in: the strip of
/// [DesktopSegmentedTabs] and a single [DesktopSegmentButton] share it, so
/// a toolbar's toggles, links and tab strips read as one kind of control.
class DesktopSegmentFrame extends StatelessWidget {
  const DesktopSegmentFrame({
    super.key,
    required this.child,
    this.height = _kSegmentedTabsHeight,
  });

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: context.chessColors.divider),
    ),
    child: child,
  );
}

/// One segment on its own: a toggle (Live first) or a link (Chess.com) that
/// sits on a toolbar row beside [DesktopSegmentedTabs] and looks like one of
/// its segments, pressed when [selected].
///
/// forui's [FButton] gives it a Tab stop that Enter and Space press. With
/// [toggle], assistive tech reads [selected] as the toggled state.
class DesktopSegmentButton extends StatelessWidget {
  const DesktopSegmentButton({
    super.key,
    required this.label,
    required this.onPress,
    this.selected = false,
    this.toggle = false,
    this.icon,
    this.mark,
    this.tooltip,
    this.semanticsLabel,
    this.height = _kSegmentedTabsHeight,
  });

  final String label;

  /// `null` disables the segment.
  final VoidCallback? onPress;
  final bool selected;
  final bool toggle;
  final IconData? icon;

  /// A drawn glyph used instead of [icon]; it reads the segment's colour
  /// from the icon theme.
  final Widget? mark;
  final String? tooltip;

  /// What assistive tech reads instead of [label].
  final String? semanticsLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final glyph = mark ?? (icon == null ? null : Icon(icon));
    Widget button = FButton(
      style: desktopSegmentButtonStyle(context, selected: selected),
      mainAxisSize: MainAxisSize.min,
      selected: selected,
      onPress: onPress,
      prefix: glyph,
      child: _StableWeightLabel(label, semanticsLabel: semanticsLabel),
    );
    if (toggle) {
      button = MergeSemantics(
        child: Semantics(toggled: selected, child: button),
      );
    }
    if (tooltip case final message?) {
      button = DesktopTooltip(message: message, child: button);
    }
    return FTheme(
      data: context.chessColors.forui,
      child: DesktopSegmentFrame(height: height, child: button),
    );
  }
}

/// An icon segment: a refresh, a step or one of a view switcher's modes.
/// With [framed] (the default) it stands alone in its own
/// [DesktopSegmentFrame]; without, several share one frame. [label] is its
/// tooltip and what assistive tech reads.
class DesktopSegmentIconButton extends StatelessWidget {
  const DesktopSegmentIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPress,
    this.selected = false,
    this.toggle = false,
    this.framed = true,
    this.height = _kSegmentedTabsHeight,
  });

  /// Assistive tech reads [selected] as its state (a view mode, a panel it
  /// opens); a plain action (refresh, a step) has none.
  final bool toggle;

  final IconData icon;
  final String label;

  /// `null` disables the segment.
  final VoidCallback? onPress;
  final bool selected;
  final bool framed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final button = DesktopTooltip(
      message: label,
      child: MergeSemantics(
        child: Semantics(
          selected: toggle ? selected : null,
          child: FButton.icon(
            style: desktopSegmentButtonStyle(context, selected: selected),
            selected: selected,
            onPress: onPress,
            child: Icon(icon, semanticLabel: label),
          ),
        ),
      ),
    );
    return FTheme(
      data: context.chessColors.forui,
      child:
          framed ? DesktopSegmentFrame(height: height, child: button) : button,
    );
  }
}

/// A segment's label, as wide as its bold (selected) weight in either
/// state. Selecting a segment then only restyles it: no segment, and no
/// control beside the strip, moves by a pixel when the selection changes.
class _StableWeightLabel extends StatelessWidget {
  const _StableWeightLabel(this.label, {this.semanticsLabel});

  final String label;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: style.copyWith(fontWeight: FontWeight.w700),
      ),
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: width),
      child: Text(
        label,
        semanticsLabel: semanticsLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// A segment's padding above and below its label at the default text size.
const double _kSegmentVerticalPadding = 7;

/// The label's line height at the default text size: 12 px at the inherited
/// 1.5 line height.
const double _kSegmentLineHeight = 18;

/// The vertical padding of a segment. The frame keeps its height so it stays
/// level with the controls beside it, so when the browser enlarges text the
/// label takes its room from this padding instead of being cut off.
double _segmentVerticalPadding(BuildContext context) {
  final line = webTextLineHeight(context, 12, 1.5);
  if (line <= _kSegmentLineHeight) return _kSegmentVerticalPadding;
  // Inside the frame: its 3 px padding and 1 px border on both sides.
  const room = _kSegmentedTabsHeight - 8;
  return ((room - line) / 2).clamp(0.0, _kSegmentVerticalPadding);
}

FBaseButtonStyle Function(FButtonStyle style) desktopSegmentButtonStyle(
  BuildContext context, {
  required bool selected,
  bool wrap = false,
  bool compact = false,
}) {
  final vertical = _segmentVerticalPadding(context);
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration:
          wrap
              ? _segmentWrapDecoration(context, selected: selected)
              : _segmentDecoration(context, selected: selected),
      contentStyle:
          (content) => content.copyWith(
            padding:
                wrap
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                    : EdgeInsets.symmetric(
                      horizontal: compact ? 8 : 12,
                      vertical: vertical,
                    ),
            spacing: compact ? 0 : (wrap ? 6 : 7),
            textStyle: _segmentTextStyle(context, selected: selected),
            iconStyle: _segmentIconStyle(context, selected: selected),
          ),
      iconContentStyle:
          (content) => content.copyWith(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: vertical),
            iconStyle: _segmentIconStyle(context, selected: selected),
          ),
    ),
  );
}

FWidgetStateMap<TextStyle> _segmentTextStyle(
  BuildContext context, {
  required bool selected,
}) {
  return FWidgetStateMap({
    WidgetState.hovered | WidgetState.pressed: TextStyle(
      color: context.chessColors.foreground,
      fontSize: 12,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: 0,
    ),
    WidgetState.any: TextStyle(
      color:
          selected
              ? context.chessColors.foreground
              : context.chessColors.secondary,
      fontSize: 12,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: 0,
    ),
  });
}

FWidgetStateMap<IconThemeData> _segmentIconStyle(
  BuildContext context, {
  required bool selected,
}) {
  return FWidgetStateMap({
    WidgetState.hovered | WidgetState.pressed: IconThemeData(
      color: context.chessColors.foreground,
      size: 14,
    ),
    WidgetState.any: IconThemeData(
      color:
          selected ? context.chessColors.secondary : context.chessColors.muted,
      size: 14,
    ),
  });
}

FWidgetStateMap<BoxDecoration> _segmentWrapDecoration(
  BuildContext context, {
  required bool selected,
}) {
  return FWidgetStateMap({
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: 0.09)
              : context.chessColors.hover,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: 0.22)
                : context.chessColors.foreground.withValues(alpha: 0.18),
      ),
    ),
    WidgetState.any: BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: 0.06)
              : context.chessColors.panel,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: 0.18)
                : context.chessColors.divider,
      ),
    ),
  });
}

FWidgetStateMap<BoxDecoration> _segmentDecoration(
  BuildContext context, {
  required bool selected,
}) {
  return FWidgetStateMap({
    WidgetState.hovered | WidgetState.pressed: BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: 0.09)
              : context.chessColors.hover,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: 0.22)
                : context.chessColors.foreground.withValues(alpha: 0.14),
      ),
    ),
    WidgetState.any: BoxDecoration(
      color:
          selected
              ? context.chessColors.accent.withValues(alpha: 0.06)
              : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: 0.18)
                : Colors.transparent,
      ),
    ),
  });
}
