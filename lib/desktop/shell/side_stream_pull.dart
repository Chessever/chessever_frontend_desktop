import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/theme/app_theme.dart';

/// What the viewer chose for the stream beside several boards: its size, as
/// [SideStream.shareOf], and the corner it stands in. Null is left to the app.
typedef SideStreamChoice = ({double? share, Alignment? place});

/// Kept on this device.
class SideStreamChoices extends Notifier<SideStreamChoice> {
  static const _share = 'ce-side-stream-share.v1';
  static const _right = 'ce-side-stream-right.v1';
  static const _low = 'ce-side-stream-low.v1';

  bool _changed = false;

  @override
  SideStreamChoice build() {
    SharedPreferences.getInstance().then((preferences) {
      if (_changed) return;
      final right = preferences.getBool(_right);
      final low = preferences.getBool(_low);
      state = (
        share: preferences.getDouble(_share),
        place:
            right == null || low == null
                ? null
                : Alignment(right ? 1 : -1, low ? 1 : -1),
      );
    }, onError: (Object _) {});
    return (share: null, place: null);
  }

  Future<void> set(SideStreamChoice choice) async {
    _changed = true;
    state = choice;
    try {
      final preferences = await SharedPreferences.getInstance();
      final (:share, :place) = choice;
      await Future.wait([
        share == null
            ? preferences.remove(_share)
            : preferences.setDouble(_share, share),
        place == null
            ? preferences.remove(_right)
            : preferences.setBool(_right, place.x > 0),
        place == null
            ? preferences.remove(_low)
            : preferences.setBool(_low, place.y > 0),
      ]);
    } catch (_) {
      // Kept for this visit only.
    }
  }
}

final sideStreamChoiceProvider =
    NotifierProvider<SideStreamChoices, SideStreamChoice>(
      SideStreamChoices.new,
    );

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

/// Follows a pull on [SideStreamGrip], and a drag of the stream by its bar
/// into another corner, and lays its area out for them. Only rectangles are
/// new on each move: the player and the boards stay the same widgets.
class SideStreamPull extends ConsumerStatefulWidget {
  const SideStreamPull({
    super.key,
    required this.margin,
    required this.kept,
    required this.builder,
  });

  final SideStreamChoice kept;

  /// The empty edge around the area. The grip reaches into it, so that a
  /// stream as wide as the area can still be taken by its corner.
  final double margin;

  /// Lays out the area without its margin for [choice]. [lifted] is where the
  /// stream is while it is dragged; `rect` is its place in the arrangement.
  final ({Widget child, SideStream? stream, Rect? rect}) Function(
    BuildContext context,
    Size size,
    SideStreamChoice choice,
    Offset? lifted,
  )
  builder;

  @override
  ConsumerState<SideStreamPull> createState() => _SideStreamPullState();
}

class _SideStreamPullState extends ConsumerState<SideStreamPull> {
  /// What the pointer is choosing now; null while nobody pulls or drags.
  SideStreamChoice? _choosing;
  Offset _grabbed = Offset.zero;
  Offset? _lifted;
  bool _covering = false;

  /// The stream as it was when the pull or the drag began.
  SideStream? _taken;

  /// The last layout, for the drag that starts on it.
  SideStream? _stream;
  Rect? _rect;
  Size _size = Size.zero;

  bool _onBar(Offset global) {
    final rect = _rect;
    return rect != null &&
        _stream != null &&
        (rect.topLeft & Size(rect.width, sideVideoBarHeight)).contains(
          _local(global),
        );
  }

  /// A slow tap on a button of the bar is still a tap.
  bool _onFreeBar(Offset global) {
    if (!_onBar(global)) return false;
    final box = context.findRenderObject()! as RenderBox;
    final hit = BoxHitTestResult();
    box.hitTest(hit, position: box.globalToLocal(global));
    return !hit.path.any(
      (entry) =>
          entry.target is RenderMetaData &&
          (entry.target as RenderMetaData).metaData ==
              BroadcastVideoSourceBar.button,
    );
  }

  void _lift(Offset global) {
    final rect = _rect;
    if (rect == null || _stream == null) return;
    _cover(true);
    _taken = _stream;
    _grabbed = rect.topLeft - _local(global);
    setState(() {
      _choosing = widget.kept;
      _lifted = rect.topLeft;
    });
  }

  void _carry(Offset global) {
    final rect = _rect, stream = _taken;
    if (_lifted == null || rect == null || stream == null) return;
    final pointer = _local(global);
    final to = pointer + _grabbed;
    final outside =
        !(Offset.zero & _size).inflate(widget.margin * 3).contains(pointer);
    final lifted = Offset(
      to.dx.clamp(0, math.max(0, _size.width - rect.width)),
      to.dy.clamp(0, math.max(0, _size.height - rect.height)),
    );
    setState(() {
      _lifted = lifted;
      // Let go outside, it goes back.
      _choosing =
          outside
              ? widget.kept
              : (
                share: widget.kept.share,
                place: stream.placeNear(lifted, rect.width),
              );
    });
  }

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global) -
      Offset(widget.margin, widget.margin);

  /// In the browser the player would take the pointer once it is over it.
  void _cover(bool covering) {
    if (_covering == covering) return;
    _covering = covering;
    openMenusOverVideo.value += covering ? 1 : -1;
    covering ? _escape.start() : _escape.stop();
  }

  /// Escape puts everything back.
  late final _escape = DragEscape(_giveUp);

  void _giveUp() {
    _cover(false);
    if (_choosing != null) setState(() => _choosing = _lifted = null);
  }

  void _begin(SideStream stream, Rect rect, Offset global) {
    _cover(true);
    final taken = _taken = stream.heldAt(rect.width);
    _grabbed = taken.cornerAt(rect.width).withinRect(rect) - _local(global);
    setState(
      () =>
          _choosing = (
            share: stream.shareOf(rect.width),
            place: widget.kept.place,
          ),
    );
  }

  void _move(Offset global) {
    final stream = _taken;
    if (_choosing == null || stream == null) return;
    final width = stream.widthAt(_local(global) + _grabbed);
    setState(
      () =>
          _choosing = (
            share: stream.shareOf(width),
            place: stream.placeAt(width),
          ),
    );
  }

  void _end() {
    _cover(false);
    final choice = _choosing;
    if (choice == null || !mounted) return;
    ref.read(sideStreamChoiceProvider.notifier).set(choice);
    setState(() => _choosing = _lifted = null);
  }

  void _reset() {
    _cover(false);
    ref.read(sideStreamChoiceProvider.notifier).set((
      share: null,
      place: widget.kept.place,
    ));
    setState(() => _choosing = null);
  }

  @override
  void dispose() {
    // Players listen to this while the tree is taken down: they may only touch
    // their frame then, never call setState.
    _cover(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final edge = EdgeInsets.all(widget.margin);
      final (:child, :stream, :rect) = widget.builder(
        context,
        _size = edge.deflateSize(constraints.biggest),
        _choosing ?? widget.kept,
        _lifted,
      );
      _stream = stream;
      _rect = rect;
      if (_choosing != null && (stream == null || rect == null)) {
        // The stream went away under the pointer, and the grip with it: nobody
        // will report the end of this pull or drag.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _giveUp();
        });
      }
      return Listener(
        // Taken away by the system, not let go: this comes before the end the
        // recognizers report, which then has nothing to keep.
        onPointerCancel: (_) => _giveUp(),
        child: Stack(
          children: [
            Positioned.fill(
              child: RawGestureDetector(
                gestures: {
                  _BarDragRecognizer:
                      GestureRecognizerFactoryWithHandlers<_BarDragRecognizer>(
                        () => _BarDragRecognizer(_onBar),
                        (drag) =>
                            drag
                              ..dragStartBehavior = DragStartBehavior.down
                              ..onStart = ((d) => _lift(d.globalPosition))
                              ..onUpdate = ((d) => _carry(d.globalPosition))
                              ..onEnd = ((_) => _end()),
                      ),
                  _BarHoldRecognizer:
                      GestureRecognizerFactoryWithHandlers<_BarHoldRecognizer>(
                        () => _BarHoldRecognizer(_onFreeBar),
                        (hold) =>
                            hold
                              ..onLongPressStart =
                                  ((d) => _lift(d.globalPosition))
                              ..onLongPressMoveUpdate =
                                  ((d) => _carry(d.globalPosition))
                              ..onLongPressEnd = ((_) => _end()),
                      ),
                },
                child: Padding(padding: edge, child: child),
              ),
            ),
            if (stream != null &&
                rect != null &&
                stream.canGrow &&
                _lifted == null)
              Positioned.fromRect(
                key: const ValueKey('side-stream-grip'),
                rect: rect
                    .shift(Offset(widget.margin, widget.margin))
                    .inflate(SideStreamGrip.reach),
                child: SideStreamGrip(stream: stream, rect: rect),
              ),
          ],
        ),
      );
    },
  );
}

/// No [PointerDeviceKind.trackpad]: that is two fingers scrolling, a press on
/// a trackpad comes as a mouse.
const _pressing = {
  PointerDeviceKind.mouse,
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// Drags that start on the stream's bar. Its buttons keep their clicks, also
/// a click with a little travel. A finger has to rest on the bar
/// first, beside the buttons ([_BarHoldRecognizer]).
class _BarDragRecognizer extends PanGestureRecognizer {
  _BarDragRecognizer(this._onBar)
    : super(supportedDevices: {..._pressing}..remove(PointerDeviceKind.touch));

  final bool Function(Offset global) _onBar;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      _onBar(event.position) && super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > kTouchSlop;
}

class _BarHoldRecognizer extends LongPressGestureRecognizer {
  _BarHoldRecognizer(this._onBar)
    : super(
        duration: const Duration(milliseconds: 300),
        supportedDevices: const {PointerDeviceKind.touch},
      );

  final bool Function(Offset global) _onBar;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      _onBar(event.position) && super.isPointerAllowed(event);
}

/// The corner of the stream the viewer pulls, and the two edges that meet
/// there. It lies in the gap beside the player, which in the browser keeps
/// every pointer that is over it.
class SideStreamGrip extends StatefulWidget {
  const SideStreamGrip({super.key, required this.stream, required this.rect});

  /// How far the grip reaches past [rect] on every side.
  static const double reach = 22;

  final SideStream stream;

  /// Where the stream stands now.
  final Rect rect;

  @override
  State<SideStreamGrip> createState() => _SideStreamGripState();
}

class _SideStreamGripState extends State<SideStreamGrip>
    with DeferredPointerStateMixin<SideStreamGrip> {
  bool _hovered = false;
  bool _pulling = false;
  Timer? _still;

  /// The browser does not say when the pointer goes on into the player, so
  /// the grip fades once nothing has moved over it for a second.
  void _hover(bool over) {
    _still?.cancel();
    _still =
        over ? Timer(const Duration(seconds: 1), () => _hover(false)) : null;
    if (over != _hovered) {
      setStateAfterPointerEvent(() => _hovered = over);
    }
  }

  @override
  void dispose() {
    _still?.cancel();
    super.dispose();
  }

  _SideStreamPullState? get _pull =>
      context.findAncestorStateOfType<_SideStreamPullState>();

  void _end() {
    if (!_pulling || !mounted) return;
    setState(() => _pulling = false);
    _pull?._end();
  }

  Widget _zone(Rect place, MouseCursor cursor) => Positioned.fromRect(
    rect: place,
    child: MouseRegion(
      cursor: cursor,
      onEnter: (_) => _hover(true),
      onHover: (_) => _hover(true),
      onExit: (_) => _hover(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        supportedDevices: _pressing,
        onPanStart: (details) {
          setState(() => _pulling = true);
          _pull?._begin(widget.stream, widget.rect, details.globalPosition);
        },
        onPanUpdate: (details) => _pull?._move(details.globalPosition),
        onPanEnd: (_) => _end(),
        onPanCancel: _end,
        onDoubleTap: () => _pull?._reset(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const reach = SideStreamGrip.reach;
    // The gap to the boards, and a sliver of the stream's own bar: its
    // buttons begin 4 pixels in.
    const outside = 8.0, inside = 3.0;
    final Size(:width, :height) = widget.rect.size;
    final corner = widget.stream.cornerAt(width);
    final right = corner.x > 0, bottom = corner.y > 0;
    final x = right ? reach + width : reach;
    final y = bottom ? reach + height : reach;
    final colors = context.chessColors;
    final active = _hovered || _pulling;
    // A tablet has no hover to show it on.
    final touch = !RendererBinding.instance.mouseTracker.mouseIsConnected;
    final around = touch ? reach : 14.0;
    return Stack(
      children: [
        _zone(
          Rect.fromLTRB(
            reach,
            bottom ? y - inside : y - outside,
            reach + width,
            bottom ? y + outside : y + inside,
          ),
          SystemMouseCursors.resizeRow,
        ),
        _zone(
          Rect.fromLTRB(
            right ? x - inside : x - outside,
            reach,
            right ? x + outside : x + inside,
            reach + height,
          ),
          SystemMouseCursors.resizeColumn,
        ),
        _zone(
          Rect.fromLTRB(
            right ? x - inside : x - around,
            bottom ? y - inside : y - around,
            right ? x + around : x + inside,
            bottom ? y + around : y + inside,
          ),
          right == bottom
              ? SystemMouseCursors.resizeUpLeftDownRight
              : SystemMouseCursors.resizeUpRightDownLeft,
        ),
        Positioned.fromRect(
          rect: Rect.fromCircle(center: Offset(x, y), radius: 14),
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              opacity:
                  active
                      ? 1
                      : touch
                      ? .6
                      : 0,
              child: CustomPaint(
                painter: _CornerPainter(
                  corner: corner,
                  color: active ? colors.accent : colors.muted,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A short line around the stream's rounded corner, in the gap outside it.
class _CornerPainter extends CustomPainter {
  const _CornerPainter({required this.corner, required this.color});

  final Alignment corner;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const away = 4.0, radius = 12.0 + away;
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(corner.x, corner.y);
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(-12, -12), radius: radius),
      0,
      math.pi / 2,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_CornerPainter old) =>
      old.color != color || old.corner != corner;
}
