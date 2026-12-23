import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/theme/app_theme.dart';

/// The games on their way: empty cards in the places the real ones take, so
/// nothing jumps when they arrive and the wait is never a black screen.
class GameCardsPending extends StatefulWidget {
  const GameCardsPending({
    super.key,
    required this.layout,
    this.semanticsLabel = 'Loading games',
    this.padding = const EdgeInsets.fromLTRB(24, 0, 24, 0),
    this.headingHeight = 48,
  });

  final DesktopCardLayout layout;
  final String semanticsLabel;
  final EdgeInsets padding;

  /// The round's heading above its boards.
  final double headingHeight;

  @override
  State<GameCardsPending> createState() => _GameCardsPendingState();
}

class _GameCardsPendingState extends State<GameCardsPending>
    with SingleTickerProviderStateMixin {
  // Only the layer's opacity moves; the boards are painted once.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 1,
    end: .55,
  ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticsLabel,
    liveRegion: true,
    child: Padding(
      padding: widget.padding,
      child: FadeTransition(
        opacity: _opacity,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _PendingCardsPainter(
              layout: widget.layout,
              headingHeight: widget.headingHeight,
              colors: context.chessColors,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PendingCardsPainter extends CustomPainter {
  const _PendingCardsPainter({
    required this.layout,
    required this.headingHeight,
    required this.colors,
  });

  final DesktopCardLayout layout;
  final double headingHeight;
  final ChessColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    final card = Paint()..color = colors.panel;
    final edge =
        Paint()
          ..color = colors.edge
          ..style = PaintingStyle.stroke;
    final bone = Paint()..color = colors.hover;
    void line(double left, double centre, double width, [double height = 10]) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, centre - height / 2, width, height),
            Radius.circular(height / 2),
          ),
          bone,
        );

    if (headingHeight > 0) {
      line(0, headingHeight / 2, 92, 14);
      line(106, headingHeight / 2, 74);
    }
    final metrics = DesktopGameCardsFlow.metricsFor(layout);
    final columns = DesktopGameCardsFlow.columnCountForWidth(
      layout,
      size.width,
    );
    final width = (size.width - metrics.spacing * (columns - 1)) / columns;
    final height = DesktopGameCardsFlow.cellHeightFor(
      layout,
      size.width,
      columns,
    );
    for (
      var top = headingHeight;
      top < size.height;
      top += height + metrics.spacing
    ) {
      for (var column = 0; column < columns; column++) {
        final left = column * (width + metrics.spacing);
        final cell = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, width, height),
          Radius.circular(layout == DesktopCardLayout.list ? 0 : 10),
        );
        canvas.drawRRect(cell, card);
        switch (layout) {
          case DesktopCardLayout.grid:
            final board = Rect.fromLTRB(
              left + desktopBoardCardRailWidth,
              top + desktopBoardCardLineHeight,
              left + width,
              top + height - desktopBoardCardLineHeight,
            );
            final square = board.width / 8;
            for (var rank = 0; rank < 8; rank++) {
              for (var file = rank.isEven ? 0 : 1; file < 8; file += 2) {
                canvas.drawRect(
                  Rect.fromLTWH(
                    board.left + file * square,
                    board.top + rank * square,
                    square,
                    square,
                  ),
                  bone,
                );
              }
            }
            line(left + 12, top + desktopBoardCardLineHeight / 2, 118);
            line(left + 12, top + height - desktopBoardCardLineHeight / 2, 104);
          case DesktopCardLayout.compact:
            line(left + 14, top + height * .3, width * .5);
            line(left + 14, top + height * .7, width * .42);
          case DesktopCardLayout.list:
            line(left + 14, top + height / 2, width * .22);
            line(left + width * .4, top + height / 2, width * .22);
        }
        canvas.drawRRect(cell, edge);
      }
    }
  }

  @override
  bool shouldRepaint(_PendingCardsPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.headingHeight != headingHeight ||
      oldDelegate.colors != colors;
}
