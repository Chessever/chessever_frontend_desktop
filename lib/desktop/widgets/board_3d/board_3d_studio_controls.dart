import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import '../desktop_value_slider.dart';

/// Only the controls follow the app theme. The board renderer keeps the
/// player's chosen lighting, pieces and materials.
extension StudioColors on ChessColors {
  Color get studioSurface => isLight ? panel : const Color(0xff202226);
  Color get studioText => isLight ? secondary : const Color(0xffc3c3c7);
  Color get studioHeading => isLight ? foreground : const Color(0xffeee7dc);
  Color get studioMuted => isLight ? hint : const Color(0xff999da5);
  Color get studioAccent => isLight ? accent : const Color(0xffe6d4b5);
  Color get studioRangeAccent => isLight ? accent : const Color(0xffc7b591);
  Color get studioBorder => isLight ? edge : const Color(0x15ffffff);
  Color get studioOutline => isLight ? muted : const Color(0xff656159);
  Color get studioPreset => isLight ? background : const Color(0xff17191c);
  Color get studioTrack => isLight ? inactive : const Color(0xff53565c);
  Color get studioDisabled => isLight ? divider : const Color(0xff6c6558);
}

FBaseButtonStyle studioButtonStyle(
  FButtonStyle style,
  ChessColors colors, {
  bool selected = false,
  bool preset = false,
  bool outlined = false,
  bool emphasized = false,
}) => FButtonStyle.ghost(
  (style) => style.copyWith(
    decoration: FWidgetStateMap({
      WidgetState.hovered | WidgetState.pressed: BoxDecoration(
        color:
            emphasized
                ? (colors.isLight ? colors.accentHover : colors.studioHeading)
                : selected
                ? (colors.isLight
                    ? colors.accent.withValues(alpha: .16)
                    : const Color(0xff403a30))
                : (colors.isLight ? colors.hover : const Color(0x0bffffff)),
        border: outlined ? Border.all(color: colors.studioRangeAccent) : null,
      ),
      WidgetState.any: BoxDecoration(
        color:
            emphasized
                ? colors.studioAccent
                : selected
                ? (colors.isLight
                    ? colors.accent.withValues(alpha: .10)
                    : const Color(0xff35312a))
                : preset
                ? colors.studioPreset
                : const Color(0x00000000),
        border: outlined ? Border.all(color: colors.studioOutline) : null,
      ),
    }),
    contentStyle:
        (content) => content.copyWith(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: FWidgetStateMap({
            WidgetState.disabled: TextStyle(
              color: colors.studioMuted,
              fontSize: 12,
            ),
            WidgetState.any: TextStyle(
              color:
                  emphasized
                      ? colors.studioSurface
                      : selected
                      ? colors.studioAccent
                      : colors.studioText,
              fontSize: 12,
            ),
          }),
        ),
  ),
)(style);

class Board3DStudioRange extends StatelessWidget {
  const Board3DStudioRange({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.unit,
    required this.onChanged,
    this.editable = false,
    this.precision,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String unit;
  final ValueChanged<double>? onChanged;
  final bool editable;
  final int? precision;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final formatted =
        precision == null ? _number(value) : value.toStringAsFixed(precision!);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              if (editable)
                _RangeInput(
                  label: label,
                  value: value,
                  min: min,
                  max: max,
                  onChanged: onChanged!,
                )
              else
                Text(formatted, style: TextStyle(color: colors.studioAccent)),
              Text(unit, style: TextStyle(color: colors.studioAccent)),
            ],
          ),
          Semantics(
            label: label,
            child: DesktopValueSlider(
              min: min,
              max: max,
              value: value,
              divisions: divisions,
              onChanged: onChanged,
              tooltipFormatter: (value) => '${_number(value)}$unit',
              trackHitRegionCrossExtent: 24,
              style:
                  (style) => style.copyWith(
                    activeColor: FWidgetStateMap({
                      WidgetState.disabled: colors.studioDisabled,
                      WidgetState.any: colors.studioRangeAccent,
                    }),
                    inactiveColor: FWidgetStateMap({
                      WidgetState.any:
                          colors.isLight ? colors.divider : colors.studioTrack,
                    }),
                    crossAxisExtent: 4,
                    thumbSize: 13,
                    borderRadius: BorderRadius.circular(4),
                    childPadding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    thumbStyle:
                        (thumb) => thumb.copyWith(
                          borderWidth: 1,
                          borderColor: FWidgetStateMap({
                            WidgetState.any: colors.studioRangeAccent,
                          }),
                          color: FWidgetStateMap({
                            WidgetState.disabled: colors.studioDisabled,
                            WidgetState.any: colors.studioRangeAccent,
                          }),
                        ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

String _number(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

class _RangeInput extends StatefulWidget {
  const _RangeInput({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  State<_RangeInput> createState() => _RangeInputState();
}

class _RangeInputState extends State<_RangeInput> {
  late final _text = TextEditingController(text: _number(widget.value));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_commitOnBlur);
  }

  void _commitOnBlur() {
    if (!_focus.hasFocus) _commit();
  }

  @override
  void didUpdateWidget(covariant _RangeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.value != widget.value) {
      _text.text = _number(widget.value);
    }
  }

  void _commit() {
    final parsed = double.tryParse(_text.text.trim());
    final value =
        parsed != null && parsed.isFinite
            ? parsed.clamp(widget.min, widget.max).toDouble()
            : widget.value;
    _text.text = _number(value);
    if (value != widget.value) widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 62,
    child: Semantics(
      label: '${widget.label} value',
      child: FTextField(
        controller: _text,
        focusNode: _focus,
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        textAlign: TextAlign.end,
      ),
    ),
  );

  @override
  void dispose() {
    _focus.removeListener(_commitOnBlur);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }
}
