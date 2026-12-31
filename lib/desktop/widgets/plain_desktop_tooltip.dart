import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:flutter/widgets.dart';

/// A tooltip that leaves its child's type as it found it.
///
/// [DesktopTooltip] puts its child under forui's theme, whose default text
/// style has another font and line height than the card's. Around one tile
/// of three, or one word of a row, that would show.
class PlainDesktopTooltip extends StatelessWidget {
  const PlainDesktopTooltip({
    super.key,
    required this.message,
    required this.child,
  });

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ambient = DefaultTextStyle.of(context);
    return DesktopTooltip(
      message: message,
      child: DefaultTextStyle(
        style: ambient.style,
        textAlign: ambient.textAlign,
        softWrap: ambient.softWrap,
        overflow: ambient.overflow,
        maxLines: ambient.maxLines,
        textWidthBasis: ambient.textWidthBasis,
        textHeightBehavior: ambient.textHeightBehavior,
        child: child,
      ),
    );
  }
}
