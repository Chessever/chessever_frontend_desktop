import 'package:flutter/widgets.dart';

import 'package:chessever/theme/app_theme.dart';

/// The one Live indicator of the desktop and web shell.
///
/// Every surface that says "this event, round, game or stream is live now"
/// draws this widget, so Live reads the same everywhere: the same round dot,
/// the same word ("Live") and the same colour, [liveIndicatorColor], which is
/// the theme's primary colour ([ChessColors.accent]: `kPrimaryColor` on dark,
/// its darker AA-contrast step on light). Only the size changes with the
/// context:
///
/// * [LiveIndicator.dot]: the dot alone, for dense rows and game cards.
/// * [LiveIndicator.label]: dot + "Live", for status lines and table cells.
/// * [LiveIndicator.chip]: dot + "Live" on a tinted pill, for event cards and
///   headers.
/// * [LiveIndicator.solid]: the pill filled with the primary colour, for
///   places it sits on a picture or a light plate where a tint would vanish.
///
/// It does not pulse, so there is nothing to switch off for reduced motion
/// and a grid of live boards stays calm.
///
/// Filters, tabs and toggles named "Live" (the Live-first mark, the Live
/// games collection) are controls, not statuses, and keep their own look.
class LiveIndicator extends StatelessWidget {
  /// The dot alone. [semanticLabel] is announced unless null.
  const LiveIndicator.dot({
    super.key,
    this.size = 6,
    this.semanticLabel = 'Live',
  }) : variant = LiveIndicatorVariant.dot,
       fontSize = 12,
       detail = null,
       ellipsize = false;

  /// Dot and "Live" (plus an optional " · [detail]") in the primary colour.
  const LiveIndicator.label({
    super.key,
    this.fontSize = 12,
    this.detail,
    this.semanticLabel,
    this.ellipsize = false,
  }) : variant = LiveIndicatorVariant.label,
       size = null;

  /// Dot and "Live" on a pill tinted with the primary colour.
  const LiveIndicator.chip({
    super.key,
    this.fontSize = 11,
    this.detail,
    this.semanticLabel,
  }) : variant = LiveIndicatorVariant.chip,
       size = null,
       ellipsize = false;

  /// Dot and "Live" on a pill filled with the primary colour.
  const LiveIndicator.solid({
    super.key,
    this.fontSize = 11,
    this.detail,
    this.semanticLabel,
  }) : variant = LiveIndicatorVariant.solid,
       size = null,
       ellipsize = false;

  final LiveIndicatorVariant variant;

  /// The dot's diameter. Null for the text variants, whose dot follows
  /// [fontSize].
  final double? size;
  final double fontSize;

  /// Text after "Live", such as the round ("Live · Round 5").
  final String? detail;

  /// Overrides what a screen reader hears. The text variants read their text.
  final String? semanticLabel;

  /// Ellipsize a long [detail] instead of overflowing. Only for a label laid
  /// out with a bounded width (a column, an Expanded).
  final bool ellipsize;

  static const String text = 'Live';

  @override
  Widget build(BuildContext context) {
    final color = liveIndicatorColor(context);
    if (variant == LiveIndicatorVariant.dot) {
      final dot = _LiveDot(color: color, size: size ?? 6);
      final label = semanticLabel;
      return label == null
          ? ExcludeSemantics(child: dot)
          : Semantics(label: label, child: dot);
    }
    final solid = variant == LiveIndicatorVariant.solid;
    final ink = solid ? liveIndicatorOnColor(context) : color;
    final words = switch (detail?.trim()) {
      final String extra when extra.isNotEmpty => '$text · $extra',
      _ => text,
    };
    final dotSize = (fontSize * .5).clamp(5.0, 8.0);
    final wordsText = Text(
      words,
      maxLines: 1,
      softWrap: false,
      overflow: ellipsize ? TextOverflow.ellipsis : null,
      style: TextStyle(
        color: ink,
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    );
    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _LiveDot(color: ink, size: dotSize),
        SizedBox(width: (fontSize * .42).clamp(4.0, 6.0)),
        // Flexible only on request: most callers place it in unbounded rows.
        if (ellipsize) Flexible(child: wordsText) else wordsText,
      ],
    );
    if (variant != LiveIndicatorVariant.label) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: .12),
          borderRadius: const BorderRadius.all(Radius.circular(999)),
          border: Border.all(
            color: solid ? color : color.withValues(alpha: .32),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: (fontSize * .64).clamp(6.0, 9.0),
            vertical: 3,
          ),
          child: content,
        ),
      );
    }
    final label = semanticLabel;
    return label == null
        ? content
        : Semantics(label: label, child: ExcludeSemantics(child: content));
  }
}

enum LiveIndicatorVariant { dot, label, chip, solid }

/// The Live colour: the theme's primary colour.
Color liveIndicatorColor(BuildContext context) => context.chessColors.accent;

/// Text and dot on a [LiveIndicator.solid] pill.
Color liveIndicatorOnColor(BuildContext context) =>
    context.chessColors.isLight
        ? context.chessColors.panel
        : context.chessColors.background;

class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    key: const ValueKey<String>('live-indicator-dot'),
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}
