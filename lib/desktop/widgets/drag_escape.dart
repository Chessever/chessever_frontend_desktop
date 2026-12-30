import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Escape while something is dragged gives up the drag and nothing else. The
/// focus tree must not see the key: in the desktop apps Escape closes the tab,
/// and a [HardwareKeyboard] handler cannot keep it from getting there.
class DragEscape {
  DragEscape(this._giveUp);

  final VoidCallback _giveUp;
  bool _dragging = false;
  bool _held = false;

  void start() {
    if (!_dragging && !_held) {
      FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    }
    _dragging = true;
  }

  /// A key still held keeps repeating: it is let through again once released.
  void stop() {
    _dragging = false;
    if (!_held) FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      _held = _dragging;
      if (!_dragging) {
        stop();
        return KeyEventResult.ignored;
      }
      _giveUp();
    } else if (event is KeyUpEvent) {
      _held = false;
      if (!_dragging) stop();
    }
    return KeyEventResult.handled;
  }
}

/// A [Draggable] that Escape puts back, without closing the tab under it.
class EscapableDraggable<T extends Object> extends Draggable<T> {
  const EscapableDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.axis,
    super.affinity,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => super.createRecognizer(escapable(onStart));
}

/// The same for a drag that starts after a short rest, as on the game cards.
class EscapableLongPressDraggable<T extends Object>
    extends LongPressDraggable<T> {
  const EscapableLongPressDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.hapticFeedbackOnStart,
    super.delay,
  });

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => super.createRecognizer(escapable(onStart));
}

/// For a recognizer of our own: Escape cancels the drag that [start] begins,
/// so its feedback is gone at once, and letting go afterwards does nothing.
GestureMultiDragStartCallback escapable(GestureMultiDragStartCallback start) =>
    (position) {
      final drag = start(position);
      return drag == null ? null : _EscapableDrag(drag);
    };

class _EscapableDrag extends Drag {
  _EscapableDrag(this._drag) {
    _escape.start();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  final Drag _drag;
  bool _over = false;
  bool _watching = true;
  late final _escape = DragEscape(() {
    if (!_over) {
      _over = true;
      _drag.cancel();
    }
    _release();
  });

  /// Gives the key back. Not every owner reports the end of a drag: a tab
  /// strip drops its recognizer with a cancelled one. The button always comes
  /// up, and Escape must never stay taken.
  void _release() {
    _escape.stop();
    if (!_watching) return;
    _watching = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) _release();
  }

  @override
  void update(DragUpdateDetails details) {
    if (!_over) _drag.update(details);
  }

  @override
  void end(DragEndDetails details) {
    _release();
    if (_over) return;
    _over = true;
    _drag.end(details);
  }

  @override
  void cancel() {
    _release();
    if (_over) return;
    _over = true;
    _drag.cancel();
  }
}
