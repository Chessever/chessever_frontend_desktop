import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';

/// Shares the Home scroll behavior between a list and its floating actions.
/// Only the overlay depends on visibility. The list and dock stay mounted.
class PhoneScrollScope extends StatefulWidget {
  const PhoneScrollScope({
    super.key,
    required this.enabled,
    this.page,
    required this.child,
  });

  final bool enabled;
  final Object? page;

  static bool hiddenOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PhoneVisibility>()?.hidden ??
      false;
  final Widget child;

  @override
  State<PhoneScrollScope> createState() => _PhoneScrollScopeState();
}

class _PhoneScrollScopeState extends State<PhoneScrollScope> {
  bool _hidden = false;

  @override
  void didUpdateWidget(PhoneScrollScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.page != oldWidget.page) _hidden = false;
  }

  bool _scroll(ScrollNotification event) {
    final metrics = event.metrics;
    if (!widget.enabled || metrics.axis != Axis.vertical) return false;
    final source = event.context;
    if (source != null && !TickerMode.getValuesNotifier(source).value.enabled) {
      return false; // Retained tabs can still finish a fling.
    }
    if (event is ScrollUpdateNotification &&
        (metrics.extentBefore <= 0 || metrics.extentAfter <= 16)) {
      if (_hidden) setState(() => _hidden = false);
    } else if (event is UserScrollNotification &&
        event.direction != ScrollDirection.idle) {
      final hide =
          event.direction == ScrollDirection.reverse &&
          metrics.extentAfter > 16 &&
          metrics.maxScrollExtent > 100;
      if (_hidden != hide) setState(() => _hidden = hide);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: _PhoneVisibility(hidden: _hidden, child: widget.child),
      );
}

class _PhoneVisibility extends InheritedWidget {
  const _PhoneVisibility({required this.hidden, required super.child});

  final bool hidden;

  @override
  bool updateShouldNotify(_PhoneVisibility oldWidget) =>
      hidden != oldWidget.hidden;
}

class PhoneFloatingActions extends StatelessWidget {
  const PhoneFloatingActions({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hidden = PhoneScrollScope.hiddenOf(context);
    final duration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 170);
    return ExcludeSemantics(
      excluding: hidden,
      child: ExcludeFocus(
        excluding: hidden,
        child: IgnorePointer(
          ignoring: hidden,
          child: AnimatedSlide(
            duration: duration,
            offset: hidden ? const Offset(0, 1.5) : Offset.zero,
            curve: Curves.easeOut,
            // A slide alone can paint the button over the navigation dock.
            child: AnimatedOpacity(
              duration: duration,
              opacity: hidden ? 0 : 1,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
