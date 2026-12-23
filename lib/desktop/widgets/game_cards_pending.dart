import 'package:flutter/material.dart';

import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/utils/tournament_event_grid_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/theme/app_theme.dart';

/// The games on their way: empty cards in the places the real ones take, so
/// nothing jumps when they arrive and the wait is never a black screen.
class GameCardsPending extends StatelessWidget {
  const GameCardsPending({
    super.key,
    required this.layout,
    this.padding = const EdgeInsets.symmetric(horizontal: PageGrid.gutter),
    this.headingHeight = 48,
  });

  final DesktopCardLayout layout;
  final EdgeInsets padding;

  /// The round's heading above its boards.
  final double headingHeight;

  @override
  Widget build(BuildContext context) => _Pending(
    semanticsLabel: 'Loading games',
    padding: padding,
    painter: _PendingGamesPainter(
      layout: layout,
      headingHeight: headingHeight,
      colors: context.chessColors,
    ),
  );
}

/// Home's For You feed on its way: each event's field with the picture, the
/// name and the row of boards it will hold.
class EventFeedPending extends StatelessWidget {
  const EventFeedPending({
    super.key,
    required this.eventWidth,
    required this.gap,
    required this.inset,
    required this.rowGap,
    required this.gameWidth,
    required this.gameGap,
    required this.gameHeight,
  });

  final double eventWidth;

  /// Between the event and its boards.
  final double gap;

  /// The field's own padding.
  final double inset;
  final double rowGap;
  final double gameWidth;
  final double gameGap;
  final double gameHeight;

  @override
  Widget build(BuildContext context) => _Pending(
    semanticsLabel: 'Loading events',
    padding: const EdgeInsets.fromLTRB(
      kTournamentEventGridPadding,
      18,
      kTournamentEventGridPadding,
      0,
    ),
    painter: _PendingFeedPainter(this, context.chessColors),
  );
}

/// Home's grid of events on its way.
class EventCardsPending extends StatelessWidget {
  const EventCardsPending({
    super.key,
    required this.columns,
    required this.coverAspect,
    required this.bodyHeight,
  });

  final int columns;
  final double coverAspect;
  final double bodyHeight;

  @override
  Widget build(BuildContext context) => _Pending(
    semanticsLabel: 'Loading events',
    padding: const EdgeInsets.fromLTRB(
      kTournamentEventGridPadding,
      18,
      kTournamentEventGridPadding,
      0,
    ),
    painter: _PendingEventsPainter(this, context.chessColors),
  );
}

class _Pending extends StatefulWidget {
  const _Pending({
    required this.semanticsLabel,
    required this.padding,
    required this.painter,
  });

  final String semanticsLabel;
  final EdgeInsets padding;
  final CustomPainter painter;

  @override
  State<_Pending> createState() => _PendingState();
}

class _PendingState extends State<_Pending>
    with SingleTickerProviderStateMixin {
  // Only the layer's opacity moves; the shapes are painted once.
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
          child: CustomPaint(size: Size.infinite, painter: widget.painter),
        ),
      ),
    ),
  );
}

abstract class _PendingPainter extends CustomPainter {
  _PendingPainter(this.colors);

  final ChessColors colors;
  late final Paint _panel = Paint()..color = colors.panel;
  late final Paint _bone = Paint()..color = colors.hover;
  late final Paint _edge =
      Paint()
        ..color = colors.edge
        ..style = PaintingStyle.stroke;

  void line(
    Canvas canvas,
    double left,
    double centre,
    double width, [
    double height = 10,
  ]) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(left, centre - height / 2, width, height),
      Radius.circular(height / 2),
    ),
    _bone,
  );

  /// One empty game card.
  void game(Canvas canvas, Rect cell, DesktopCardLayout layout) {
    final shape = RRect.fromRectAndRadius(
      cell,
      Radius.circular(layout == DesktopCardLayout.list ? 0 : 10),
    );
    canvas.drawRRect(shape, _panel);
    switch (layout) {
      case DesktopCardLayout.grid:
        final board = Rect.fromLTRB(
          cell.left + desktopBoardCardRailWidth,
          cell.top + desktopBoardCardLineHeight,
          cell.right,
          cell.bottom - desktopBoardCardLineHeight,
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
              _bone,
            );
          }
        }
        const half = desktopBoardCardLineHeight / 2;
        line(canvas, cell.left + 12, cell.top + half, cell.width * .42);
        line(canvas, cell.left + 12, cell.bottom - half, cell.width * .36);
      case DesktopCardLayout.compact:
        final height = cell.height;
        line(canvas, cell.left + 14, cell.top + height * .3, cell.width * .5);
        line(canvas, cell.left + 14, cell.top + height * .7, cell.width * .42);
      case DesktopCardLayout.list:
        final centre = cell.center.dy;
        line(canvas, cell.left + 14, centre, cell.width * .22);
        line(canvas, cell.left + cell.width * .4, centre, cell.width * .22);
    }
    canvas.drawRRect(shape, _edge);
  }

  /// Rows are drawn down to the foot of the pane.
  Iterable<double> rows(Size size, double extent, {double from = 0}) sync* {
    for (var top = from; top < size.height; top += extent) {
      yield top;
    }
  }

  @override
  bool shouldRepaint(covariant _PendingPainter oldDelegate) => true;
}

class _PendingGamesPainter extends _PendingPainter {
  _PendingGamesPainter({
    required this.layout,
    required this.headingHeight,
    required ChessColors colors,
  }) : super(colors);

  final DesktopCardLayout layout;
  final double headingHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    if (headingHeight > 0) {
      line(canvas, 0, headingHeight / 2, 92, 14);
      line(canvas, 106, headingHeight / 2, 74);
    }
    final spacing = DesktopGameCardsFlow.metricsFor(layout).spacing;
    final columns = DesktopGameCardsFlow.columnCountForWidth(
      layout,
      size.width,
    );
    final width = (size.width - spacing * (columns - 1)) / columns;
    final height = DesktopGameCardsFlow.cellHeightFor(
      layout,
      size.width,
      columns,
    );
    for (final top in rows(size, height + spacing, from: headingHeight)) {
      for (var column = 0; column < columns; column++) {
        game(
          canvas,
          Rect.fromLTWH(column * (width + spacing), top, width, height),
          layout,
        );
      }
    }
  }
}

class _PendingFeedPainter extends _PendingPainter {
  _PendingFeedPainter(this.feed, super.colors);

  final EventFeedPending feed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    final inset = feed.inset;
    final height = feed.gameHeight + 2 * inset;
    for (final top in rows(size, height + feed.rowGap)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width, height),
          const Radius.circular(18),
        ),
        _panel,
      );
      final picture = Rect.fromLTWH(
        inset,
        top + inset,
        feed.eventWidth,
        feed.eventWidth / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(picture, const Radius.circular(10)),
        _bone,
      );
      line(canvas, inset, picture.bottom + 25, feed.eventWidth * .82, 14);
      line(canvas, inset, top + height - inset - 32, feed.eventWidth * .5);
      line(canvas, inset, top + height - inset - 9, feed.eventWidth * .4);
      final cell = Size(feed.gameWidth, feed.gameHeight);
      for (
        var left = inset + feed.eventWidth + feed.gap;
        left + cell.width <= size.width - inset + 1;
        left += cell.width + feed.gameGap
      ) {
        game(canvas, Offset(left, top + inset) & cell, DesktopCardLayout.grid);
      }
    }
  }
}

class _PendingEventsPainter extends _PendingPainter {
  _PendingEventsPainter(this.grid, super.colors);

  final EventCardsPending grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    const spacing = kTournamentEventGridSpacing;
    final width = (size.width - spacing * (grid.columns - 1)) / grid.columns;
    final cover = width / grid.coverAspect;
    final height = cover + grid.bodyHeight;
    for (final top in rows(size, height + spacing)) {
      for (var column = 0; column < grid.columns; column++) {
        final left = column * (width + spacing);
        final card = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, width, height),
          const Radius.circular(12),
        );
        canvas
          ..drawRRect(card, _panel)
          ..save()
          ..clipRRect(card)
          ..drawRect(Rect.fromLTWH(left, top, width, cover), _bone)
          ..restore();
        line(canvas, left + 14, top + cover + 21, width * .72, 13);
        line(canvas, left + 14, top + cover + 45, width * .5);
        line(canvas, left + 14, top + cover + 63, width * .38);
      }
    }
  }
}
