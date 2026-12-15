import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Preview only the neighboring content. Route changes, the live feed and
/// browser history all belong to the selected page.
class PhoneEventTab {
  const PhoneEventTab({
    required this.label,
    required this.selected,
    required this.open,
    this.preview,
  });

  final String label;
  final bool selected;
  final VoidCallback open;
  final WidgetBuilder? preview;
}

/// One motion for the pinned strip and the content, even when selecting a
/// different section replaces the entire catalog or broadcast subtree.
class PhoneEventSwipe extends StatefulWidget {
  const PhoneEventSwipe({super.key, required this.tabs, required this.child});

  final List<PhoneEventTab> tabs;
  final Widget child;

  static PhoneEventMotion? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PhoneEventMotion>();

  @override
  State<PhoneEventSwipe> createState() => PhoneEventMotion();
}

class PhoneEventMotion extends State<PhoneEventSwipe>
    with SingleTickerProviderStateMixin {
  late final _page = AnimationController.unbounded(
    value: _current.toDouble(),
    vsync: this,
  );
  Animation<double> get page => _page.view;
  int get _current => widget.tabs.indexWhere((tab) => tab.selected);
  int? _target;
  Widget? _preview;
  final _pointers = <int>{};
  bool _cancelled = false;
  double _distance = 0;
  double get _direction =>
      Directionality.of(context) == TextDirection.ltr ? 1 : -1;

  @override
  void didUpdateWidget(PhoneEventSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.tabs;
    // A late catalog can add News or other links while a tap is settling.
    // Only cancel if the source or the destination actually changed.
    bool changed(int index) =>
        index >= 0 &&
        (index >= old.length ||
            index >= widget.tabs.length ||
            old[index].label != widget.tabs[index].label);
    if (old.indexWhere((t) => t.selected) != _current ||
        changed(_current) ||
        changed(_target ?? -1)) {
      _cancelled = true;
      _reset();
    }
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _reset() {
    _target = null;
    _preview = null;
    _page.stop();
    if (_page.value != _current) _page.value = _current.toDouble();
  }

  void _prepare(int index) {
    if (_target == index) return;
    _target = index;
    final builder = widget.tabs[index].preview;
    _preview =
        builder == null
            ? null
            : Builder(key: ValueKey(index), builder: builder);
  }

  /// Taps and swipes use the same settling animation. An interrupted
  /// animation never dispatches its pending navigation.
  void select(int index) {
    if (index < 0 || index >= widget.tabs.length) return;
    final current = _current;
    if (current < 0 || MediaQuery.disableAnimationsOf(context)) {
      _reset();
      if (index != current) widget.tabs[index].open();
      return;
    }
    if (index != current) _prepare(index);
    final remaining = (_page.value - index).abs().clamp(0.0, 1.0);
    if (remaining == 0 && index == current) {
      _reset();
      return;
    }
    _page
        .animateTo(
          index.toDouble(),
          duration: Duration(milliseconds: (130 + 145 * remaining).round()),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          if (!mounted || _current != current) return;
          if (index == current) {
            _reset();
            return;
          }
          widget.tabs[index].open();
          // The owner normally updates the selection on the very next frame.
          // If it rejected the request, restore the original page.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _current == current &&
                !_page.isAnimating &&
                _page.value == index &&
                _pointers.isEmpty) {
              _reset();
            }
          });
        });
  }

  void _drag(DragUpdateDetails event, double width) {
    if (_cancelled || _current < 0) return;
    _distance -= event.delta.dx * _direction;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final next = _current + _distance.sign.toInt();
    if (next < 0 || next >= widget.tabs.length || next == _current) {
      _page.value = _current.toDouble();
      return;
    }
    _prepare(next);
    _page.value = _current + (_distance / width).clamp(-1.0, 1.0);
  }

  void _end(DragEndDetails event, double width) {
    if (_cancelled || _current < 0) return;
    final speed = -(event.primaryVelocity ?? 0) * _direction;
    final fling = speed.abs() >= 450 && _distance.abs() >= 24;
    final commit =
        fling
            ? speed.sign == _distance.sign
            : _distance.abs() >= (width * .25).clamp(54, 132);
    final next = _current + (commit ? _distance.sign.toInt() : 0);
    select(next.clamp(0, widget.tabs.length - 1));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      return Listener(
        // A second finger can land on the non-interactive incoming page.
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _pointers.add(event.pointer);
          _cancelled = _pointers.length > 1;
          if (_cancelled) select(_current);
        },
        onPointerCancel: (event) {
          _pointers.remove(event.pointer);
          _cancelled = true;
          if (!_page.isAnimating) select(_current);
        },
        onPointerUp: (event) => _pointers.remove(event.pointer),
        child: RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            if (widget.tabs.length > 1 && _current >= 0 && width > 0)
              _EventDrag: GestureRecognizerFactoryWithHandlers<_EventDrag>(
                _EventDrag.new,
                (gesture) {
                  gesture
                    ..width = MediaQuery.sizeOf(context).width
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = (_) {
                      if (_cancelled) return;
                      _page.stop();
                      _distance =
                          (_page.value - _current).clamp(-1.0, 1.0) * width;
                    }
                    ..onCancel = () {
                      if (!_page.isAnimating && _page.value != _current) {
                        select(_current);
                      }
                    }
                    ..onUpdate = (event) {
                      _drag(event, width);
                    }
                    ..onEnd = (event) => _end(event, width);
                },
              ),
          },
          child: widget.child,
        ),
      );
    },
  );
}

/// Visited lists retain their place across tab changes. The phone swipe
/// supplies only the translation, so a drag never creates a second live feed.
class PhoneRetainedPage extends StatelessWidget {
  const PhoneRetainedPage({
    super.key,
    required this.index,
    required this.selected,
    required this.opened,
    required this.child,
  });
  final int index;
  final bool selected;
  final bool opened;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = PhoneEventSwipe.maybeOf(context);
    if (motion == null) return child;
    final sign = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return ClipRect(
      child: AnimatedBuilder(
        animation: motion.page,
        child: TickerMode(
          enabled: selected,
          child: RepaintBoundary(child: child),
        ),
        builder: (context, content) {
          final distance = index - motion.page.value;
          final hidden = distance.abs() >= 1;
          if (hidden && !opened) return const SizedBox.shrink();
          return Offstage(
            offstage: hidden,
            child: IgnorePointer(
              ignoring: !selected,
              child: FractionalTranslation(
                translation: Offset(distance * sign, 0),
                child: content,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Only the area below the header moves. The mounted list is the static
/// child of the animation, so a drag never rebuilds its boards or clocks.
class PhoneEventBody extends StatelessWidget {
  const PhoneEventBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = PhoneEventSwipe.maybeOf(context);
    if (motion == null) return child;
    return ClipRect(
      child: AnimatedBuilder(
        animation: motion.page,
        child: RepaintBoundary(child: child),
        builder: (context, content) {
          final target = motion._target ?? motion._current;
          final step = target - motion._current;
          final progress =
              step == 0
                  ? 0.0
                  : ((motion.page.value - motion._current) / step).clamp(
                    0.0,
                    1.0,
                  );
          final direction = step.sign * motion._direction;
          return Stack(
            fit: StackFit.expand,
            children: [
              FractionalTranslation(
                translation: Offset(-progress * direction, 0),
                child: content,
              ),
              if (progress > 0 && motion._preview != null)
                FractionalTranslation(
                  translation: Offset((1 - progress) * direction, 0),
                  child: ExcludeSemantics(
                    child: ExcludeFocus(
                      child: IgnorePointer(
                        child: RepaintBoundary(child: motion._preview),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// Do not even enter the gesture arena on the browser's Back/Forward edges.
// Child scrollers (the tab strip and horizontal tables) get first refusal.
class _EventDrag extends HorizontalDragGestureRecognizer {
  _EventDrag()
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
        },
      );
  late double width;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.position.dx >= 24 &&
      event.position.dx <= width - 24 &&
      FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>() ==
          null &&
      super.isPointerAllowed(event);
}
