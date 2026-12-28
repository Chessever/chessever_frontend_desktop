import 'package:flutter/widgets.dart';

/// Tells the stream players below it that Flutter content is painted over
/// them.
///
/// In the browser a stream player is a real `<iframe>`, and the browser
/// hands every pointer over it to the frame, even where Flutter paints
/// something on top. On a phone the title's games panel drops down over the
/// stream, so a swipe or tap on its boards reached the video instead. While
/// [covered] is true, [BroadcastVideoPanel] makes its frame ignore pointers,
/// as it already does for its own toolbar menus. Native players are not DOM
/// elements, so nothing changes there.
class BroadcastVideoFrameCover extends InheritedWidget {
  const BroadcastVideoFrameCover({
    super.key,
    required this.covered,
    required super.child,
  });

  final bool covered;

  /// Whether the nearest cover above [context] is covering its players.
  static bool coveredOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BroadcastVideoFrameCover>()
          ?.covered ??
      false;

  @override
  bool updateShouldNotify(BroadcastVideoFrameCover oldWidget) =>
      covered != oldWidget.covered;
}

/// How many context menus are open, or pulls on a stream's size under way.
/// One may lie over a player anywhere on the page, and in the browser the
/// player would take its pointer, so every player lets them through meanwhile.
final ValueNotifier<int> openMenusOverVideo = ValueNotifier<int>(0);
