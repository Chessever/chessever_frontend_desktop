import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// One section of a page: its name, over an accent line while it is open.
///
/// Home's lists, an event's sections and the board's own rail read the same
/// way, so moving from one to the next never changes what a tab looks like.
/// The label keeps one weight in every state, so its neighbours never move.
class DesktopUnderlineTab extends StatelessWidget {
  const DesktopUnderlineTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPress,
    this.height = 48,
    this.fontSize = 14,
    this.child,
  });

  /// Space on each side of the label. The line is as wide as the label.
  static const double padding = 12;

  final String label;
  final bool selected;

  /// Null draws the tab at rest, for a page still being read.
  final VoidCallback? onPress;
  final double height;
  final double fontSize;

  /// Stands in for the label, such as a name that is not known yet.
  final Widget? child;

  static TextStyle labelStyle({double fontSize = 14}) =>
      TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.2);

  /// Room a row of tabs named [labels] takes, for a page that lays something
  /// out beside them.
  static double widthOf(
    BuildContext context,
    Iterable<String> labels, {
    double fontSize = 14,
  }) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(labelStyle(fontSize: fontSize));
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var width = 0.0;
    for (final label in labels) {
      painter
        ..text = TextSpan(text: label, style: style)
        ..layout();
      width += painter.width + 2 * padding;
    }
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final motion =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DesktopMotion.feedbackDuration;
    return FTappable(
      style: (style) => style.copyWith(motion: (_) => FTappableMotion.none),
      semanticsLabel: label.isEmpty ? null : label,
      excludeSemantics: label.isNotEmpty,
      selected: selected,
      onPress: onPress,
      builder: (context, states, _) {
        final lit =
            selected || onPress != null && states.contains(WidgetState.hovered);
        final focused = states.contains(WidgetState.focused);
        return SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: padding),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The focus ring sits inside the row, clear of the line.
                if (focused)
                  Positioned(
                    left: -6,
                    right: -6,
                    top: (height - 30) / 2,
                    height: 30,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: colors.accent.withValues(alpha: .7),
                        ),
                      ),
                    ),
                  ),
                child ??
                    AnimatedDefaultTextStyle(
                      duration: motion,
                      curve: DesktopMotion.smoothOut,
                      style: DefaultTextStyle.of(context).style
                          .merge(labelStyle(fontSize: fontSize))
                          .copyWith(
                            color: lit ? colors.foreground : colors.metadata,
                          ),
                      child: Text(label, maxLines: 1, softWrap: false),
                    ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: motion,
                    curve: DesktopMotion.smoothOut,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
