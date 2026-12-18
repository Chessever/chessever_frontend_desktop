import 'package:flutter/material.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';

/// The app's scroll behavior: Material's, minus the automatic scrollbar in
/// the browser's touch layout.
///
/// [MaterialScrollBehavior] wraps every scrollable in a [Scrollbar] when the
/// platform is macOS, Windows or Linux. A phone-width browser window gets the
/// touch shell (floating dock, edge-to-edge cards), where that thumb is drawn
/// over the cards and the dock and gives a finger nothing to hold. Phones and
/// tablets already skip it (Flutter reads iOS/Android from the browser);
/// this also covers a narrow desktop window and any browser whose platform
/// reads as desktop. Wide windows keep their scrollbars, and scrollables that
/// draw their own [Scrollbar] are unchanged.
class DesktopScrollBehavior extends MaterialScrollBehavior {
  const DesktopScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (isCompactWebLayout(context)) return child;
    return super.buildScrollbar(context, child, details);
  }
}
