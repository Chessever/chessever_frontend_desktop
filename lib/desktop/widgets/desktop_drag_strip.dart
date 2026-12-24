import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';

/// A sideways row of cards or chips that also moves by holding and dragging it
/// with a mouse, which Flutter leaves out by default. A click still reaches
/// the card under it.
class DesktopDragStrip extends StatefulWidget {
  const DesktopDragStrip({
    super.key,
    required this.height,
    required this.gap,
    required this.itemCount,
    required this.itemBuilder,
    this.reveal,
  });

  final double height;
  final double gap;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Where the picked card starts and ends along the row. The row moves to
  /// show it when it was picked elsewhere.
  final (double, double)? reveal;

  @override
  State<DesktopDragStrip> createState() => _DesktopDragStripState();
}

class _DesktopDragStripState extends State<DesktopDragStrip> {
  final _scroll = DesktopScrollController();
  Drag? _drag;

  @override
  void initState() {
    super.initState();
    _revealPicked();
  }

  @override
  void didUpdateWidget(DesktopDragStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reveal != oldWidget.reveal) _revealPicked();
  }

  @override
  void dispose() {
    _drag?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _revealPicked() {
    final reveal = widget.reveal;
    if (reveal == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final (start, end) = reveal;
      // Room for a piece of the next card on either side.
      const margin = 56.0;
      final double target;
      if (start < position.pixels) {
        target = start - margin;
      } else if (end > position.pixels + position.viewportDimension) {
        target = end + margin - position.viewportDimension;
      } else {
        return;
      }
      position.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        _MouseDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_MouseDragRecognizer>(
              _MouseDragRecognizer.new,
              (recognizer) {
                recognizer
                  ..onStart = (details) {
                    _drag?.cancel();
                    _drag =
                        _scroll.hasClients
                            ? _scroll.position.drag(details, () => _drag = null)
                            : null;
                  }
                  ..onUpdate = (details) {
                    _drag?.update(details);
                  }
                  ..onEnd = (details) {
                    _drag?.end(details);
                  }
                  ..onCancel = () {
                    _drag?.cancel();
                  };
              },
            ),
      },
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        physics: const DesktopScrollPhysics(),
        padding: PageGrid.sides(context),
        itemCount: widget.itemCount,
        separatorBuilder: (_, _) => SizedBox(width: widget.gap),
        itemBuilder: widget.itemBuilder,
      ),
    ),
  );
}

/// Flutter starts a mouse drag after one pixel, which would swallow the click
/// of a hand that moves a little.
class _MouseDragRecognizer extends HorizontalDragGestureRecognizer {
  _MouseDragRecognizer()
    : super(supportedDevices: const {PointerDeviceKind.mouse});

  static const double _slop = 6;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > _slop;
}

/// The width for [count] equal cards after [lead] pixels of other content, so
/// that a row too long for [room] always ends in a cut-off card. That piece is
/// what says the row goes on. [width] is the card's own width, kept when the
/// whole row fits.
double stripCardWidth({
  required double room,
  required double lead,
  required int count,
  required double width,
  required double gap,
  required double inset,
}) {
  final space = room - inset - lead;
  if (count * (width + gap) - gap <= space - inset) return width;
  // A bit under half of the last card shows.
  const piece = 0.42;
  final least = width * 0.9;
  final whole = ((space - piece * least) / (least + gap)).floor();
  if (whole < 1) return width;
  return (space - whole * gap) / (whole + piece);
}

/// The same for cards of different [widths]: the gap, grown just enough that
/// the row ends about halfway through one of them.
double stripGap({
  required double room,
  required List<double> widths,
  required double gap,
  required double inset,
}) {
  final whole = widths.fold(0.0, (sum, width) => sum + width + gap) - gap;
  if (whole + 2 * inset <= room) return gap;
  // A phone's row holds few cards and is swiped anyway: it stays tight.
  final most = gap + (room < 700 ? 4 : 10);
  var best = gap;
  var bestMiss = double.infinity;
  for (var grown = gap; grown <= most; grown += 0.5) {
    var start = inset;
    for (final width in widths) {
      final shown = room - start;
      if (shown < width + grown) {
        // How far the cut is from the middle of the card.
        final miss = (shown / width - 0.5).abs();
        if (miss <= 0.15) return grown;
        if (miss < bestMiss) {
          bestMiss = miss;
          best = grown;
        }
        break;
      }
      start += width + grown;
    }
  }
  return best;
}
