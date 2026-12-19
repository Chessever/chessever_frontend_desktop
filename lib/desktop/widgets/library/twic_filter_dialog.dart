import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/screens/library/widgets/library_gamebase_filter_dialog.dart'
    show GamebaseFilter;
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/eco_filter_dropdown.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// Builds the TWIC filter the desktop dialog applies.
///
/// Kept as a top-level helper so tests can prove ECO / Online survive apply.
@visibleForTesting
GamebaseFilter buildTwicFilterDraft(
  GamebaseFilter initial, {
  GameResultFilter? result,
  GameColorFilter? color,
  GameTimeControlFilter? timeControl,
  GameOnlineFilter? isOnline,
  GameEcoFilter? eco,
  int? minYear,
  int? maxYear,
  int? minRating,
  int? maxRating,
}) {
  return initial.copyWith(
    result: result,
    color: color,
    timeControl: timeControl,
    isOnline: isOnline,
    eco: eco,
    minYear: minYear,
    maxYear: maxYear,
    minRating: minRating,
    maxRating: maxRating,
  );
}

/// Reset is enabled whenever the draft has any non-default filter — including
/// an ECO/opening that was already applied before the dialog reopened.
@visibleForTesting
bool twicFilterCanReset(GamebaseFilter draft) => draft.hasActiveFilters;

/// Forui-styled filter dialog for the desktop TWIC database.
///
/// Returns the modified [GamebaseFilter] when the user confirms, or `null`
/// when they cancel. Mirrors the inputs available on mobile but uses forui
/// chrome (FButton, FDivider, FTextField) and a desktop-sized layout.
Future<GamebaseFilter?> showTwicFilterDialog({
  required BuildContext context,
  required GamebaseFilter currentFilter,
  String title = 'Filter ChessEver games',
}) {
  return showGeneralDialog<GamebaseFilter>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder:
        (_, _, _) => _TwicFilterDialog(initial: currentFilter, title: title),
    transitionBuilder:
        (_, anim, _, child) => _dialogEntrance(anim, child, rise: 0.02),
  );
}

class _TwicFilterDialog extends StatefulWidget {
  const _TwicFilterDialog({required this.initial, required this.title});
  final GamebaseFilter initial;
  final String title;

  @override
  State<_TwicFilterDialog> createState() => _TwicFilterDialogState();
}

class _TwicFilterDialogState extends State<_TwicFilterDialog> {
  late GameResultFilter _result;
  late GameColorFilter _color;
  late GameTimeControlFilter _timeControl;
  late GameOnlineFilter _isOnline;
  late GameEcoFilter _eco;
  late RangeValues _yearRange;
  late RangeValues _ratingRange;

  static final int _maxYear = DateTime.now().year;

  @override
  void initState() {
    super.initState();
    _result = widget.initial.result;
    _color = widget.initial.color;
    _timeControl = widget.initial.timeControl;
    _isOnline = widget.initial.isOnline;
    _eco = widget.initial.eco;
    _yearRange = RangeValues(
      widget.initial.minYear.toDouble(),
      widget.initial.maxYear.toDouble(),
    );
    _ratingRange = RangeValues(
      widget.initial.minRating.toDouble().clamp(
        GameFilter.defaultMinRating.toDouble(),
        GameFilter.absoluteMaxRating.toDouble(),
      ),
      widget.initial.maxRating.toDouble().clamp(
        GameFilter.defaultMinRating.toDouble(),
        GameFilter.absoluteMaxRating.toDouble(),
      ),
    );
  }

  bool get _canReset => twicFilterCanReset(_build());

  GamebaseFilter _build() {
    return buildTwicFilterDraft(
      widget.initial,
      result: _result,
      color: _color,
      timeControl: _timeControl,
      isOnline: _isOnline,
      eco: _eco,
      minYear: _yearRange.start.round(),
      maxYear: _yearRange.end.round(),
      minRating: _ratingRange.start.round(),
      maxRating: _ratingRange.end.round(),
    );
  }

  void _reset() {
    setState(() {
      _result = GameResultFilter.all;
      _color = GameColorFilter.all;
      _timeControl = GameTimeControlFilter.all;
      _isOnline = GameOnlineFilter.all;
      _eco = GameEcoFilter.all;
      _yearRange = RangeValues(
        GameFilter.defaultMinYear.toDouble(),
        _maxYear.toDouble(),
      );
      _ratingRange = RangeValues(
        GameFilter.defaultMinRating.toDouble(),
        GameFilter.absoluteMaxRating.toDouble(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape):
              () => Navigator.of(context).maybePop(),
          const SingleActivator(LogicalKeyboardKey.enter):
              () => Navigator.of(context).pop(_build()),
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                width: 460,
                constraints: const BoxConstraints(maxHeight: 720),
                decoration: BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.chessColors.divider),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 32,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(),
                    const FDivider(),
                    Flexible(
                      child: DesktopScrollHost(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SegmentSection<GameResultFilter>(
                                label: 'Result',
                                options: GameResultFilter.values,
                                selected: _result,
                                labelOf: (v) => v.displayText,
                                onChanged: (v) => setState(() => _result = v),
                              ),
                              const SizedBox(height: 18),
                              _SegmentSection<GameColorFilter>(
                                label: 'Player color',
                                options: GameColorFilter.values,
                                selected: _color,
                                labelOf: (v) => v.displayText,
                                onChanged: (v) => setState(() => _color = v),
                              ),
                              const SizedBox(height: 18),
                              _SegmentSection<GameTimeControlFilter>(
                                label: 'Time control',
                                options: GameTimeControlFilter.values,
                                selected: _timeControl,
                                labelOf: (v) => v.displayText,
                                onChanged:
                                    (v) => setState(() => _timeControl = v),
                              ),
                              const SizedBox(height: 18),
                              _SegmentSection<GameOnlineFilter>(
                                label: 'Format',
                                options: GameOnlineFilter.values,
                                selected: _isOnline,
                                labelOf: (v) => v.displayText,
                                onChanged: (v) => setState(() => _isOnline = v),
                              ),
                              const SizedBox(height: 18),
                              const _SectionLabel('Opening'),
                              const SizedBox(height: 8),
                              EcoFilterDropdown(
                                value: _eco,
                                onChanged: (v) => setState(() => _eco = v),
                              ),
                              const SizedBox(height: 18),
                              _RangeSection(
                                label: 'Year',
                                min: GameFilter.absoluteMinYear.toDouble(),
                                max: _maxYear.toDouble(),
                                divisions:
                                    _maxYear - GameFilter.absoluteMinYear,
                                values: _yearRange,
                                formatter: (v) => v.round().toString(),
                                onChanged:
                                    (v) => setState(() => _yearRange = v),
                              ),
                              const SizedBox(height: 18),
                              _RangeSection(
                                label: 'Rating',
                                min: GameFilter.defaultMinRating.toDouble(),
                                max: GameFilter.absoluteMaxRating.toDouble(),
                                divisions:
                                    (GameFilter.absoluteMaxRating -
                                        GameFilter.defaultMinRating) ~/
                                    50,
                                values: _ratingRange,
                                formatter: (v) => v.round().toString(),
                                onChanged:
                                    (v) => setState(() => _ratingRange = v),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const FDivider(),
                    _footer(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
      child: Row(
        children: [
          Icon(Icons.tune_rounded, size: 18, color: context.chessColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
              ),
            ),
          ),
          DesktopDialogIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            onPress: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Row(
        children: [
          DesktopDialogButton(
            label: 'Reset',
            tone: DesktopDialogButtonTone.ghost,
            onPress: _canReset ? _reset : null,
          ),
          const Spacer(),
          DesktopDialogButton(
            label: 'Cancel',
            onPress: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 10),
          DesktopDialogButton(
            label: 'Apply',
            tone: DesktopDialogButtonTone.primary,
            onPress: () => Navigator.of(context).pop(_build()),
          ),
        ],
      ),
    );
  }
}

class _SegmentSection<T> extends StatelessWidget {
  const _SegmentSection({
    required this.label,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final List<T> options;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              _SegmentChip(
                label: labelOf(option),
                selected: option == selected,
                onTap: () => onChanged(option),
              ),
          ],
        ),
      ],
    );
  }
}

class _SegmentChip extends StatefulWidget {
  const _SegmentChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentChip> createState() => _SegmentChipState();
}

class _SegmentChipState extends State<_SegmentChip>
    with DeferredPointerStateMixin<_SegmentChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.selected
            ? context.chessColors.accent
            : (_hovered
                ? context.chessColors.foreground
                : context.chessColors.secondary);
    final bg =
        widget.selected
            ? context.chessColors.accent.withValues(alpha: 0.12)
            : (_hovered ? context.chessColors.hover : Colors.transparent);
    final border =
        widget.selected
            ? context.chessColors.accent.withValues(alpha: 0.55)
            : context.chessColors.divider;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setStateAfterPointerEvent(() => _hovered = true),
      onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          // The label fades on the same clock as the fill and edge instead
          // of snapping while they ease.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: fg),
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            builder:
                (context, color, _) => Text(
                  widget.label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

class _RangeSection extends StatelessWidget {
  const _RangeSection({
    required this.label,
    required this.min,
    required this.max,
    required this.divisions,
    required this.values,
    required this.formatter,
    required this.onChanged,
  });
  final String label;
  final double min;
  final double max;
  final int divisions;
  final RangeValues values;
  final String Function(double) formatter;
  final ValueChanged<RangeValues> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _SectionLabel(label),
            const Spacer(),
            Text(
              '${formatter(values.start)} – ${formatter(values.end)}',
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: context.chessColors.accent,
            inactiveTrackColor: context.chessColors.hover,
            thumbColor: context.chessColors.accent,
            overlayColor: context.chessColors.accent.withValues(alpha: 0.12),
            rangeThumbShape: const RoundRangeSliderThumbShape(
              enabledThumbRadius: 8,
            ),
            rangeTrackShape: const RoundedRectRangeSliderTrackShape(),
            rangeValueIndicatorShape:
                const PaddleRangeSliderValueIndicatorShape(),
            valueIndicatorColor: context.chessColors.accent,
            valueIndicatorTextStyle: TextStyle(
              color: context.chessColors.background,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
          child: RangeSlider(
            min: min,
            max: max,
            divisions: divisions > 0 ? divisions : null,
            values: RangeValues(
              values.start.clamp(min, max),
              values.end.clamp(min, max),
            ),
            labels: RangeLabels(formatter(values.start), formatter(values.end)),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: context.chessColors.muted,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
      ),
    );
  }
}

/// Dialog entrance: a fade plus a short rise of [rise] x the route height
/// (the same distance the old `SlideTransition` covered). The rise goes
/// through [MotionTranslate], so the slow sub-pixel tail of the ease glides
/// instead of stepping the dialog's text a pixel at a time; once settled the
/// dialog paints as crisp vectors with no filter layer.
Widget _dialogEntrance(
  Animation<double> anim,
  Widget child, {
  required double rise,
}) {
  final eased = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: eased,
    child: LayoutBuilder(
      builder:
          (context, constraints) => AnimatedBuilder(
            animation: eased,
            child: child,
            builder:
                (context, child) => MotionTranslate(
                  offset: Offset(
                    0,
                    constraints.maxHeight * rise * (1 - eased.value),
                  ),
                  child: child,
                ),
          ),
    ),
  );
}
