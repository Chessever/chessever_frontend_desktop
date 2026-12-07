import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show desktopScrollMovedWithin;

/// How recently a scroll must have moved for a mount to count as revealed by
/// it. Covers the frame a jump lands in plus the wheel ease.
const Duration kScrollRevealWindow = Duration(milliseconds: 250);

/// Plays [entrance] around [child] unless this widget was mounted because a
/// scroll revealed it.
///
/// Lazy card lists mount cards as they scroll into view. An on-mount fade
/// would then replay on every card a fling or a Home/End jump reveals, so
/// content would flash in mid-scroll and cost animation frames exactly when
/// the list is busiest. Those cards render immediately. Cards mounted while
/// the list stands still (the opening screen, a group expanded, new data
/// arriving) keep their entrance, wherever the list is scrolled to.
///
/// The choice is made once per mount, so the subtree never changes shape
/// (and never remounts [child]) while it lives.
class ScrollSettledEntrance extends StatefulWidget {
  const ScrollSettledEntrance({
    super.key,
    required this.entrance,
    required this.child,
  });

  /// Wraps the child in the entrance animation.
  final Widget Function(Widget child) entrance;
  final Widget child;

  @override
  State<ScrollSettledEntrance> createState() => _ScrollSettledEntranceState();
}

class _ScrollSettledEntranceState extends State<ScrollSettledEntrance> {
  bool? _animate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate ??= !_revealedByScroll();
  }

  bool _revealedByScroll() {
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null && position.isScrollingNotifier.value) return true;
    return desktopScrollMovedWithin(kScrollRevealWindow);
  }

  @override
  Widget build(BuildContext context) {
    return _animate == true ? widget.entrance(widget.child) : widget.child;
  }
}
