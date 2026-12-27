import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/spring_tokens.dart';

/// Reveals a small status, label or icon after a meaningful state change.
/// Keep one child mounted so rapid changes never leave stale labels, actions
/// or focus nodes in the tree. Clock and data refreshes can rebuild freely.
class DesktopFeedbackTransition extends StatefulWidget {
  const DesktopFeedbackTransition({
    super.key,
    required this.child,
    this.change,
    this.onMount = false,
  });

  final Widget child;
  final Object? change;
  final bool onMount;

  @override
  State<DesktopFeedbackTransition> createState() =>
      _DesktopFeedbackTransitionState();
}

class _DesktopFeedbackTransitionState extends State<DesktopFeedbackTransition>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: DesktopMotion.feedbackDuration,
    value: 1,
  );
  bool _firstBuild = true;
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) {
      _progress.value = 1;
    } else if (_firstBuild && widget.onMount) {
      _progress.forward(from: 0);
    }
    _firstBuild = false;
  }

  @override
  void didUpdateWidget(DesktopFeedbackTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_reduce && widget.change != oldWidget.change) {
      _progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    child: widget.child,
    builder: (context, child) {
      final t = DesktopMotion.smoothOut.transform(_progress.value);
      return Opacity(
        opacity: .5 + .5 * t,
        child: Transform.translate(
          offset: Offset(0, 4 * (1 - t)),
          transformHitTests: false,
          filterQuality: t == 1 ? null : FilterQuality.medium,
          child: child,
        ),
      );
    },
  );
}
