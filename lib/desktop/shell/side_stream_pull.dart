import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/theme/app_theme.dart';

/// How large the viewer made the stream beside several boards on this device,
/// as [SideStream.shareOf]; null while it sizes itself.
class SideStreamShare extends Notifier<double?> {
  static const _key = 'ce-side-stream-share.v1';

  @override
  double? build() {
    SharedPreferences.getInstance().then((preferences) {
      final kept = preferences.getDouble(_key);
      if (kept != null && !_changed) state = kept;
    }, onError: (Object _) {});
    return null;
  }

  bool _changed = false;

  Future<void> set(double? share) async {
    _changed = true;
    state = share;
    try {
      final preferences = await SharedPreferences.getInstance();
      share == null
          ? await preferences.remove(_key)
          : await preferences.setDouble(_key, share);
    } catch (_) {
      // Kept for this visit only.
    }
  }
}

final sideStreamShareProvider = NotifierProvider<SideStreamShare, double?>(
  SideStreamShare.new,
);

/// Follows a pull on [SideStreamGrip] and lays its area out for it. Only the
/// size is new on each move: the player and the boards stay the same widgets.
class SideStreamPull extends ConsumerStatefulWidget {
  const SideStreamPull({
    super.key,
    required this.margin,
    required this.builder,
  });

  /// The empty edge around the area. The grip reaches into it, so that a
  /// stream as wide as the area can still be taken by its corner.
  final double margin;

  /// Lays out the area without its margin. [pulled] is the share under the
  /// pointer, null while nobody pulls; the grip goes around `rect`.
  final ({Widget child, SideStream? stream, Rect? rect}) Function(
    BuildContext context,
    Size size,
    double? pulled,
  )
  builder;

  @override
  ConsumerState<SideStreamPull> createState() => _SideStreamPullState();
}

class _SideStreamPullState extends ConsumerState<SideStreamPull> {
  double? _pulled;
  Offset _grabbed = Offset.zero;
  bool _covering = false;

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global) -
      Offset(widget.margin, widget.margin);

  /// In the browser the player would take the pointer once it is over it.
  void _cover(bool covering) {
    if (_covering == covering) return;
    _covering = covering;
    openMenusOverVideo.value += covering ? 1 : -1;
  }

  void _begin(SideStream stream, Rect rect, Offset global) {
    _cover(true);
    _grabbed = stream.corner.withinRect(rect) - _local(global);
    setState(() => _pulled = stream.shareOf(rect.width));
  }

  void _move(SideStream stream, Offset global) {
    if (_pulled == null) return;
    final width = stream.widthAt(_local(global) + _grabbed);
    setState(() => _pulled = stream.shareOf(width));
  }

  void _end() {
    _cover(false);
    final pulled = _pulled;
    if (pulled == null) return;
    ref.read(sideStreamShareProvider.notifier).set(pulled);
    setState(() => _pulled = null);
  }

  void _reset() {
    _cover(false);
    ref.read(sideStreamShareProvider.notifier).set(null);
    setState(() => _pulled = null);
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
        edge.deflateSize(constraints.biggest),
        _pulled,
      );
      if (_pulled != null && (stream == null || rect == null)) {
        // The stream went away under the pointer, and the grip with it: nobody
        // will report the end of this pull.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _cover(false);
          if (mounted) setState(() => _pulled = null);
        });
      }
      return Stack(
        children: [
          Positioned.fill(child: Padding(padding: edge, child: child)),
          if (stream != null && rect != null)
            Positioned.fromRect(
              key: const ValueKey('side-stream-grip'),
              rect: rect
                  .shift(Offset(widget.margin, widget.margin))
                  .inflate(SideStreamGrip.reach),
              child: SideStreamGrip(stream: stream, rect: rect),
            ),
        ],
      );
    },
  );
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
        onPanStart: (details) {
          setState(() => _pulling = true);
          _pull?._begin(widget.stream, widget.rect, details.globalPosition);
        },
        onPanUpdate:
            (details) => _pull?._move(widget.stream, details.globalPosition),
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
    final corner = widget.stream.corner;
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
