import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_selector_segment.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// The Settings page's small vocabulary. Every section is built from these
/// and nothing else, so one switch, one choice control, one button ladder and
/// one row rhythm run through the whole page.
///
/// Color is meaning, never decoration: [kPrimaryColor] only on a value that
/// is on or chosen (switch tracks, selected choices, selection rings, the
/// one primary action) and on keyboard focus; [kPositiveColor] and
/// [kDangerColor] only on status and irreversible actions.

const double kSettingsRowHorizontalPadding = 16;
const double kSettingsGroupRadius = 10;

/// Rows narrower than this put their control under the text.
const double kSettingsStackBelowWidth = 520;

TextStyle kSettingsLabelStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 14,
  fontWeight: FontWeight.w500,
  height: 1.3,
);

TextStyle kSettingsDescriptionStyle(BuildContext context) =>
    TextStyle(color: context.chessColors.hint, fontSize: 12.5, height: 1.4);

/// A section's heading: a quiet glyph, the title, and an optional trailing
/// fact or link. It is also the anchor the section index scrolls to.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 12),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            Icon(icon, size: 16, color: context.chessColors.hint),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

/// A small caption above a group inside a section ("Stockfish", "Toby").
class SettingsCaption extends StatelessWidget {
  const SettingsCaption(this.text, {super.key, this.top = 20});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, top, 4, 8),
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.hint,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// An inset list of rows on [kBlack2Color], separated by hairlines that start
/// at the text edge.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children, this.padding});

  final List<Widget> children;

  /// Padding for a group holding one free-form block instead of rows.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(left: kSettingsRowHorizontalPadding),
            child: SizedBox(
              height: 1,
              width: double.infinity,
              child: ColoredBox(color: context.chessColors.divider),
            ),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(kSettingsGroupRadius),
        border: Border.all(color: context.chessColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}

/// One setting: label and description on the left, its control on the right.
/// Under [kSettingsStackBelowWidth] (or with [stacked]) a wide control moves
/// under the text instead of squeezing it.
///
/// A row with [onToggle] is a switch row: the whole row is one focus stop and
/// one click target, and Space or Enter flips it.
class SettingsRow extends StatefulWidget {
  const SettingsRow({
    super.key,
    required this.label,
    this.description,
    this.trailing,
    this.below,
    this.caption,
    this.onToggle,
    this.toggled,
    this.onTap,
    this.enabled = true,
    this.stacked,
    this.leading,
  });

  final String label;
  final String? description;

  /// A rich description (links inside it), drawn instead of [description].
  final Widget? caption;

  /// The control.
  final Widget? trailing;

  /// A full-width block under the row's text (a preview, a long list).
  final Widget? below;

  /// Makes the whole row a switch.
  final VoidCallback? onToggle;
  final bool? toggled;

  /// Makes the whole row a link.
  final VoidCallback? onTap;

  final bool enabled;

  /// Forces the control under the text (true) or beside it (false). Null
  /// decides from the width.
  final bool? stacked;

  final Widget? leading;

  @override
  State<SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<SettingsRow> {
  bool _hovered = false;

  VoidCallback? get _action =>
      widget.enabled ? (widget.onToggle ?? widget.onTap) : null;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            widget.stacked ??
            (widget.onToggle == null &&
                widget.onTap == null &&
                constraints.maxWidth < kSettingsStackBelowWidth);
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(
              opacity: widget.enabled ? 1 : 0.45,
              child: Text(widget.label, style: kSettingsLabelStyle(context)),
            ),
            if (widget.caption != null) ...[
              const SizedBox(height: 2),
              widget.caption!,
            ] else if (widget.description case final description?) ...[
              const SizedBox(height: 2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  description,
                  style: kSettingsDescriptionStyle(context),
                ),
              ),
            ],
          ],
        );
        final control =
            widget.trailing == null
                ? null
                : Opacity(
                  opacity: widget.enabled ? 1 : 0.45,
                  child: IgnorePointer(
                    ignoring: !widget.enabled,
                    child: ExcludeFocus(
                      excluding: !widget.enabled,
                      child: widget.trailing!,
                    ),
                  ),
                );
        Widget body;
        if (stacked) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: text),
                ],
              ),
              if (control != null) ...[const SizedBox(height: 10), control],
            ],
          );
        } else {
          body = Row(
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 12),
              ],
              Expanded(child: text),
              if (control != null) ...[
                const SizedBox(width: 24),
                // The control keeps its natural width at the right edge,
                // up to most of the row; the text takes what is left.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (constraints.maxWidth - 32) * 0.62,
                  ),
                  child: control,
                ),
              ],
            ],
          );
        }
        if (widget.below != null) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [body, const SizedBox(height: 14), widget.below!],
          );
        }
        final hasDescription =
            widget.description != null || widget.caption != null;
        Widget row = ConstrainedBox(
          constraints: BoxConstraints(minHeight: hasDescription ? 60 : 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kSettingsRowHorizontalPadding,
              vertical: 12,
            ),
            child: Align(alignment: Alignment.centerLeft, child: body),
          ),
        );
        final action = _action;
        if (action == null) return row;
        row = SingleMotionBuilder(
          value: _hovered ? 1.0 : 0.0,
          motion: DesktopMotion.hover,
          builder:
              (context, h, child) => ColoredBox(
                color:
                    Color.lerp(
                      context.chessColors.hover.withValues(alpha: 0),
                      context.chessColors.hover.withValues(alpha: 0.7),
                      h.clamp(0.0, 1.0),
                    )!,
                child: child,
              ),
          child: row,
        );
        final tappable = MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: action,
            child: row,
          ),
        );
        final label =
            widget.description == null
                ? widget.label
                : '${widget.label}. ${widget.description}';
        // One node for the row: its name, its on/off state and its focus,
        // so a screen reader announces "Move sounds, on" on Tab.
        return MergeSemantics(
          child: Semantics(
            toggled: widget.onToggle != null ? widget.toggled : null,
            link: widget.onTap != null,
            label: label,
            child: DesktopKeyboardAction(
              onPress: action,
              focusRingRadius: 0,
              child: ClickCursor(child: tappable),
            ),
          ),
        );
      },
    );
  }
}

/// The page's one switch: [FSwitch] with an off track that reads as off on
/// the dark page (the zinc default is a white track) and the brand color on.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChange,
    this.semanticsLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChange;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: ExcludeFocus(
        child: FSwitch(
          value: value,
          enabled: onChange != null,
          semanticsLabel: semanticsLabel,
          onChange: onChange,
          style:
              (style) => style.copyWith(
                focusColor: context.chessColors.accent,
                trackColor: FWidgetStateMap({
                  WidgetState.disabled & WidgetState.selected: context
                      .chessColors
                      .accent
                      .withValues(alpha: 0.35),
                  WidgetState.disabled: context.chessColors.hover,
                  WidgetState.selected: context.chessColors.accent,
                  WidgetState.any:
                      context.chessColors.isLight
                          ? context.chessColors.inactive
                          : const Color(0xFF3A3A3D),
                }),
                thumbColor: FWidgetStateMap({
                  WidgetState.selected: kWhiteColor,
                  WidgetState.any:
                      context.chessColors.isLight
                          ? kWhiteColor
                          : const Color(0xFFD9D9DC),
                }),
              ),
        ),
      ),
    );
  }
}

/// One choice of a [SettingsSegmented] run.
class SettingsChoice {
  const SettingsChoice(
    this.label, {
    this.icon,
    this.tooltip,
    this.enabled = true,
  });

  final String label;
  final IconData? icon;
  final String? tooltip;
  final bool enabled;
}

/// A run of mutually exclusive choices, built from the app's
/// [DesktopSelectorSegment]. With [expand] the choices share the width
/// evenly (narrow screens); otherwise they keep their natural width.
class SettingsSegmented extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.choices,
    required this.selectedIndex,
    required this.onSelect,
    this.expand = false,
  });

  final List<SettingsChoice> choices;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final segments = <Widget>[
      for (var i = 0; i < choices.length; i++)
        Opacity(
          opacity: choices[i].enabled ? 1 : 0.4,
          child: IgnorePointer(
            ignoring: !choices[i].enabled,
            child: ExcludeFocus(
              excluding: !choices[i].enabled,
              child: ExcludeSemantics(
                excluding: !choices[i].enabled,
                child: DesktopSelectorSegment(
                  label: choices[i].label,
                  selected: i == selectedIndex,
                  tooltip: choices[i].tooltip,
                  leading:
                      choices[i].icon == null
                          ? null
                          : Icon(choices[i].icon, size: 15),
                  onTap: () {
                    if (i != selectedIndex) onSelect(i);
                  },
                ),
              ),
            ),
          ),
        ),
    ];
    if (expand) {
      return Row(
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(child: segments[i]),
          ],
        ],
      );
    }
    return Wrap(spacing: 4, runSpacing: 4, children: segments);
  }
}

enum SettingsButtonTone { neutral, primary, danger }

/// The page's button ladder, in the sidebar button vocabulary: a rounded-8
/// pill with a hairline border. [SettingsButtonTone.primary] carries the brand
/// tint and appears at most once per section state;
/// [SettingsButtonTone.danger] is only for actions that cannot be undone.
class SettingsButton extends StatefulWidget {
  const SettingsButton({
    super.key,
    required this.label,
    required this.onPress,
    this.icon,
    this.trailingIcon,
    this.tone = SettingsButtonTone.neutral,
    this.tooltip,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPress;
  final IconData? icon;
  final IconData? trailingIcon;
  final SettingsButtonTone tone;
  final String? tooltip;
  final bool busy;

  @override
  State<SettingsButton> createState() => _SettingsButtonState();
}

class _SettingsButtonState extends State<SettingsButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null && !widget.busy;
    final muted = widget.onPress == null && !widget.busy;
    Widget pillFor(double h) {
      final t = h.clamp(0.0, 1.0);
      final Color fg;
      final Color bg;
      final Color border;
      switch (widget.tone) {
        case _ when muted:
          fg = context.chessColors.muted;
          bg = Colors.transparent;
          border = context.chessColors.divider;
        case SettingsButtonTone.primary:
          fg = context.chessColors.accent;
          bg = context.chessColors.accent.withValues(alpha: 0.10 + 0.06 * t);
          border = context.chessColors.accent.withValues(alpha: 0.35);
        case SettingsButtonTone.danger:
          fg = context.chessColors.danger;
          bg = context.chessColors.danger.withValues(alpha: 0.10 * t);
          border = context.chessColors.danger.withValues(alpha: 0.35);
        case SettingsButtonTone.neutral:
          fg =
              Color.lerp(
                context.chessColors.secondary,
                context.chessColors.foreground,
                t,
              )!;
          bg =
              Color.lerp(
                context.chessColors.hover.withValues(alpha: 0),
                context.chessColors.hover,
                t,
              )!;
          border =
              Color.lerp(
                context.chessColors.divider,
                context.chessColors.foreground.withValues(alpha: 0.12),
                t,
              )!;
      }
      final nudgeX = _pressed ? -1.0 : (_hovered ? 1.5 : 0.0);
      return Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: SingleMotionBuilder(
          value: nudgeX,
          motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
          builder:
              (context, x, child) =>
                  MotionTranslate(offset: Offset(x, 0), child: child),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 15, color: fg),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.trailingIcon != null) ...[
                const SizedBox(width: 6),
                Icon(widget.trailingIcon, size: 13, color: fg),
              ],
            ],
          ),
        ),
      );
    }

    Widget button = SingleMotionBuilder(
      value: _hovered && enabled ? 1.0 : 0.0,
      motion: DesktopMotion.hover,
      builder: (context, h, _) => pillFor(h),
    );
    button = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit:
          (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onPress : null,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: button,
      ),
    );
    button = DesktopKeyboardAction(
      onPress: enabled ? widget.onPress : null,
      label: widget.label,
      focusRingRadius: 8,
      child: CursorAware(
        mode: CursorMode.hover,
        enabled: enabled,
        child: button,
      ),
    );
    if (widget.tooltip case final tooltip?) {
      button = DesktopTooltip(message: tooltip, child: button);
    }
    return button;
  }
}

/// A text-only action (Change, Copy, Reset all…): no box, underlined on
/// hover.
class SettingsLinkButton extends StatefulWidget {
  const SettingsLinkButton({
    super.key,
    required this.label,
    required this.onPress,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onPress;
  final IconData? icon;
  final Color? color;

  @override
  State<SettingsLinkButton> createState() => _SettingsLinkButtonState();
}

class _SettingsLinkButtonState extends State<SettingsLinkButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPress != null;
    final color =
        !enabled
            ? context.chessColors.muted
            : (_hovered
                ? context.chessColors.foreground
                : widget.color ?? context.chessColors.secondary);
    return DesktopKeyboardAction(
      onPress: widget.onPress,
      label: widget.label,
      focusRingRadius: 4,
      child: CursorAware(
        mode: CursorMode.hover,
        enabled: enabled,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.label,
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      decoration:
                          _hovered && enabled
                              ? TextDecoration.underline
                              : TextDecoration.none,
                      decorationColor: color,
                    ),
                  ),
                  if (widget.icon != null) ...[
                    const SizedBox(width: 4),
                    Icon(widget.icon, size: 12, color: color),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum SettingsChipTone { positive, neutral, problem }

/// A one-word status ("Active", "Up to date", "Running").
class SettingsStatusChip extends StatelessWidget {
  const SettingsStatusChip({
    super.key,
    required this.label,
    this.tone = SettingsChipTone.neutral,
  });

  final String label;
  final SettingsChipTone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      SettingsChipTone.positive => (
        context.chessColors.positive,
        context.chessColors.positive.withValues(alpha: 0.12),
      ),
      SettingsChipTone.problem => (
        context.chessColors.danger,
        context.chessColors.danger.withValues(alpha: 0.12),
      ),
      SettingsChipTone.neutral => (
        context.chessColors.hint,
        context.chessColors.hover,
      ),
    };
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// A trailing value with a chevron, for rows that open another page.
class SettingsValueChevron extends StatelessWidget {
  const SettingsValueChevron({super.key, this.value});

  final String? value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value != null)
          Text(
            value!,
            style: TextStyle(color: context.chessColors.hint, fontSize: 13),
          ),
        const SizedBox(width: 4),
        Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: context.chessColors.tertiary,
        ),
      ],
    );
  }
}
