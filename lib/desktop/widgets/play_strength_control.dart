import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/services/play/play_strength.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_value_slider.dart';
import 'package:chessever/desktop/widgets/play_setup_layout.dart';
import 'package:chessever/theme/app_theme.dart';

class PlayStrengthControl extends StatelessWidget {
  const PlayStrengthControl({
    super.key,
    required this.engine,
    required this.value,
    required this.onChanged,
    this.compact = false,
    this.caption,
  });

  final BotEngineKind engine;
  final int value;
  final ValueChanged<int> onChanged;
  final bool compact;

  /// Replaces the compact caption, e.g. plain words on a phone.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final normalized = normalizePlayStrength(engine, value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (!compact)
              const PlaySetupCardTitle('Strength')
            else
              Text(
                playStrengthControlTitle(engine),
                style: TextStyle(
                  color: context.chessColors.hint,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
            const Spacer(),
            Text(
              playStrengthLabel(engine, normalized),
              style: TextStyle(
                color:
                    compact
                        ? context.chessColors.foreground
                        : context.chessColors.accent,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (compact) ...[
          const SizedBox(height: 4),
          Text(
            caption ?? playStrengthControlCaption(engine),
            style: TextStyle(
              color: context.chessColors.tertiary,
              fontSize: 11,
              height: 1.35,
              letterSpacing: 0,
            ),
          ),
        ],
        SizedBox(
          height:
              compact || !usesExactEloSlider(engine)
                  ? 10
                  : isCompactWebLayout(context)
                  ? 0
                  : 4,
        ),
        if (usesExactEloSlider(engine))
          _EloSlider(engine: engine, value: normalized, onChanged: onChanged)
        else
          _ModeGrid(
            engine: engine,
            selectedValue: normalized,
            onChanged: onChanged,
            compact: compact,
          ),
      ],
    );
  }
}

class _EloSlider extends StatelessWidget {
  const _EloSlider({
    required this.engine,
    required this.value,
    required this.onChanged,
  });

  final BotEngineKind engine;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final range = playStrengthRangeFor(engine);
    final slider = DesktopValueSlider(
      min: range.$1.toDouble(),
      max: range.$2.toDouble(),
      value: value.clamp(range.$1, range.$2).toDouble(),
      onChanged: (v) => onChanged(v.round()),
      tooltipFormatter: (v) => v.round().toString(),
      style:
          (style) => style.copyWith(
            activeColor: FWidgetStateMap.all(context.chessColors.accent),
            inactiveColor: FWidgetStateMap.all(context.chessColors.divider),
            borderRadius: BorderRadius.circular(999),
            childPadding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 10,
            ),
            crossAxisExtent: 5,
            thumbSize: 17,
            thumbStyle:
                (thumb) => thumb.copyWith(
                  borderWidth: 2,
                  borderColor: FWidgetStateMap.all(context.chessColors.accent),
                  color: FWidgetStateMap.all(context.chessColors.foreground),
                ),
          ),
    );
    final labelStyle = _axisStyle.copyWith(color: context.chessColors.hint);
    final min = Text('${range.$1}', style: labelStyle);
    final max = Text('${range.$2}', style: labelStyle);
    if (isCompactWebLayout(context)) {
      return Row(spacing: 8, children: [min, Expanded(child: slider), max]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        slider,
        Row(children: [min, const Spacer(), max]),
      ],
    );
  }
}

class _ModeGrid extends StatelessWidget {
  const _ModeGrid({
    required this.engine,
    required this.selectedValue,
    required this.onChanged,
    required this.compact,
  });

  final BotEngineKind engine;
  final int selectedValue;
  final ValueChanged<int> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final options = playStrengthOptionsFor(engine);
    Widget chip(PlayStrengthOption option) => DesktopTooltip(
      message: compact ? '' : option.description,
      child: _ModeChip(
        option: option,
        selected: option.value == selectedValue,
        onPress: () => onChanged(option.value),
        compact: compact,
      ),
    );
    const spacing = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) {
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [for (final option in options) chip(option)],
          );
        }
        // Equal columns, so every row lines up with the one above instead of
        // each chip taking its own content width.
        final minCell = compact ? 126.0 : 96.0;
        final fit =
            ((constraints.maxWidth + spacing) / (minCell + spacing)).floor();
        final columns = fit.clamp(1, options.length.clamp(1, 3)).toInt();
        final rows = (options.length / columns).ceil();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var row = 0; row < rows; row++) ...[
              if (row > 0) const SizedBox(height: spacing),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var col = 0; col < columns; col++) ...[
                      if (col > 0) const SizedBox(width: spacing),
                      Expanded(
                        child:
                            row * columns + col < options.length
                                ? chip(options[row * columns + col])
                                : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.option,
    required this.selected,
    required this.onPress,
    required this.compact,
  });

  final PlayStrengthOption option;
  final bool selected;
  final VoidCallback onPress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: FButton.raw(
        selected: selected,
        style: _modeButtonStyle(context, selected: selected),
        onPress: onPress,
        child:
            !compact
                ? SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      option.label,
                      style: TextStyle(
                        color:
                            selected
                                ? context.chessColors.accent
                                : context.chessColors.foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
                : ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 126,
                    maxWidth: 154,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          option.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:
                                selected
                                    ? context.chessColors.accent
                                    : context.chessColors.foreground,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          option.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.chessColors.hint,
                            fontSize: 11,
                            height: 1.25,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
      ),
    );
  }
}

const TextStyle _axisStyle = TextStyle(
  fontSize: 12,
  letterSpacing: 0,
  fontFeatures: [FontFeature.tabularFigures()],
);

FBaseButtonStyle Function(FButtonStyle style) _modeButtonStyle(
  BuildContext context, {
  required bool selected,
}) {
  return FButtonStyle.ghost(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.hovered | WidgetState.pressed: BoxDecoration(
          color:
              selected
                  ? context.chessColors.accent.withValues(alpha: 0.18)
                  : context.chessColors.hover,
          border: Border.all(
            color:
                selected
                    ? context.chessColors.accent
                    : context.chessColors.foreground.withValues(alpha: 0.16),
            width: selected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        WidgetState.any: BoxDecoration(
          color:
              selected
                  ? context.chessColors.accent.withValues(alpha: 0.12)
                  : context.chessColors.hover,
          border: Border.all(
            color:
                selected
                    ? context.chessColors.accent
                    : context.chessColors.divider,
            width: selected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
      }),
      contentStyle:
          (content) => content.copyWith(padding: EdgeInsets.zero, spacing: 0),
    ),
  );
}
