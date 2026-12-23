import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class DesktopForYouStripLayout {
  const DesktopForYouStripLayout({
    required this.visibleCount,
    required this.cardWidth,
    this.columns = 0,
    this.rows = 0,
  });

  static const double gap = 14;
  static const double minCardWidth = 220;
  static const double maxCardWidth = 280;

  final int visibleCount;
  final double cardWidth;
  final int columns;
  final int rows;

  /// Rows of game previews beside each event (Home v3): two rows of cards
  /// in Card view, five list rows in List view.
  static int rowsFor(DesktopCardLayout layout) =>
      layout == DesktopCardLayout.list ? 5 : 2;

  /// Keep every preview inside the adjacent event card's height. List rows
  /// sit in one panel, so its padding and edge count too. A row of boards is
  /// as tall as a board card is at the width the strip ([available]) gives it.
  static double heightFor(DesktopCardLayout layout, {double available = 0}) {
    if (layout == DesktopCardLayout.grid) {
      return desktopBoardCardHeight(
        compute(available: available, gameCount: 1).cardWidth,
      );
    }
    final metrics = DesktopGameCardsFlow.metricsFor(layout);
    final rows = rowsFor(layout);
    // The panel's edge is painted, not laid out, so only its padding counts.
    final panel =
        layout == DesktopCardLayout.list ? kGameListPanelPadding * 2 : 0;
    return rows * metrics.tileHeight + (rows - 1) * metrics.spacing + panel;
  }

  /// Use the same columns as the shared desktop card flow. Grid mode keeps
  /// one row of boards; Compact and List fill the adjacent event's height.
  static DesktopForYouStripLayout compute({
    required double available,
    required int gameCount,
    DesktopCardLayout layout = DesktopCardLayout.grid,
  }) {
    if (!available.isFinite || available <= 0 || gameCount <= 0) {
      return const DesktopForYouStripLayout(visibleCount: 0, cardWidth: 0);
    }

    if (layout != DesktopCardLayout.grid) {
      final metrics = DesktopGameCardsFlow.metricsFor(layout);
      final columns = DesktopGameCardsFlow.columnCountForWidth(
        layout,
        available,
      );
      final rows = rowsFor(layout);
      return DesktopForYouStripLayout(
        visibleCount: (columns * rows).clamp(0, gameCount),
        cardWidth: (available - (columns - 1) * metrics.spacing) / columns,
        columns: columns,
        rows: rows,
      );
    }

    // The board size comes from the row width alone, so an event with one
    // or two games shows boards the same size as a full row; it just fills
    // fewer slots.
    final slots =
        ((available + gap) / (minCardWidth + gap)).floor().clamp(1, 64).toInt();
    final raw =
        slots == 1 ? available : (available - (slots - 1) * gap) / slots;
    final width = raw.clamp(0.0, maxCardWidth).toDouble();
    final visible = slots.clamp(1, gameCount).toInt();

    return DesktopForYouStripLayout(
      visibleCount: visible,
      cardWidth: width,
      columns: visible,
      rows: 1,
    );
  }
}

/// Bounded game previews used for both loaded cards and loading placeholders.
/// The caller keeps event ordering and controls how many games are fetched;
/// this widget only chooses how many of those games fit on screen.
///
/// A strip that mounts while [deferBuildWhile] reads true (its list is
/// scrolling) builds its cards a few per frame, showing [placeholderBuilder]
/// in the slots still waiting, so a row entering the cache area never builds
/// a dozen boards in one frame. A strip that mounts at rest builds them all
/// at once, as before.
class DesktopForYouGamesPreview extends StatefulWidget {
  const DesktopForYouGamesPreview({
    super.key,
    required this.layout,
    required this.itemCount,
    required this.itemBuilder,
    this.onLayoutResolved,
    this.phoneMode,
    this.pinnedIds = const [],
    this.deferBuildWhile,
    this.placeholderBuilder,
    this.priorityIndex,
  });

  final DesktopCardLayout layout;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final GamesListViewMode? phoneMode;
  final List<String> pinnedIds;

  /// Called during layout. State changes must be deferred until after frame.
  /// Not called again for a rebuild that changes neither the widget nor the
  /// number of visible cards.
  final ValueChanged<DesktopForYouStripLayout>? onLayoutResolved;

  /// Read once, when the strip mounts: true spreads the card builds across
  /// frames. Needs [placeholderBuilder].
  final ValueListenable<bool>? deferBuildWhile;

  /// Stands in for a card not built yet. It fills the card's own slot, so the
  /// strip's layout does not move when the card replaces it.
  final IndexedWidgetBuilder? placeholderBuilder;

  /// A card built in the first frame whatever its index (the selected one).
  final int? priorityIndex;

  /// Cards built per frame while a strip fills in.
  static const int cardsPerFrame = 3;

  @override
  State<DesktopForYouGamesPreview> createState() =>
      _DesktopForYouGamesPreviewState();
}

class _DesktopForYouGamesPreviewState extends State<DesktopForYouGamesPreview> {
  /// Cards built so far; null once every card is built.
  int? _builtCount;

  DesktopForYouGamesPreview? _reportedWidget;
  int _reportedVisibleCount = -1;

  @override
  void initState() {
    super.initState();
    if (widget.placeholderBuilder != null &&
        widget.itemCount > DesktopForYouGamesPreview.cardsPerFrame &&
        (widget.deferBuildWhile?.value ?? false)) {
      _builtCount = DesktopForYouGamesPreview.cardsPerFrame;
      _scheduleNextBatch();
    }
  }

  void _scheduleNextBatch() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final built = _builtCount;
      if (!mounted || built == null) return;
      final next = built + DesktopForYouGamesPreview.cardsPerFrame;
      final nextBuiltCount = next >= widget.itemCount ? null : next;
      if (_reportedVisibleCount >= 0 && built >= _reportedVisibleCount) {
        // All visible slots already have cards. Advance for a possible resize
        // without rebuilding the same strip on the next scroll frame.
        _builtCount = nextBuiltCount;
        // A post-frame callback alone won't request the next batch's frame.
        if (nextBuiltCount != null) {
          SchedulerBinding.instance.ensureVisualUpdate();
        }
      } else {
        setState(() => _builtCount = nextBuiltCount);
      }
      if (_builtCount != null) _scheduleNextBatch();
    });
  }

  /// Cards past [_builtCount] built early as the selected one. They stay
  /// built when the selection moves on, so a card never unmounts mid-fill.
  final Set<int> _builtEarly = <int>{};

  Widget _buildItem(BuildContext context, int index) {
    final built = _builtCount;
    final placeholder = widget.placeholderBuilder;
    if (built == null || index < built || placeholder == null) {
      return widget.itemBuilder(context, index);
    }
    if (index == widget.priorityIndex) _builtEarly.add(index);
    if (_builtEarly.contains(index)) return widget.itemBuilder(context, index);
    return placeholder(context, index);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final mode = widget.phoneMode;
      final columns =
          mode == null
              ? 1
              : PhoneCardMetrics.columnsFor(mode, constraints.maxWidth);
      final metrics =
          mode == null
              ? null
              : PhoneCardMetrics.fit(
                available: constraints.maxWidth,
                screenHeight: MediaQuery.sizeOf(context).height,
                layout: widget.layout,
                columns: columns,
              );
      // Only draw the first four phone previews. The in-game picker still
      // receives the whole snapshot.
      final visible = widget.itemCount.clamp(0, 4);
      final strip =
          metrics == null
              ? DesktopForYouStripLayout.compute(
                available: constraints.maxWidth,
                gameCount: widget.itemCount,
                layout: widget.layout,
              )
              : DesktopForYouStripLayout(
                visibleCount: visible,
                columns: columns,
                rows: (visible / columns).ceil(),
                cardWidth: metrics.width,
              );
      // A fill-in frame rebuilds with the same widget and the same cards in
      // view; the caller already knows that layout.
      if (!identical(_reportedWidget, widget) ||
          _reportedVisibleCount != strip.visibleCount) {
        _reportedWidget = widget;
        _reportedVisibleCount = strip.visibleCount;
        widget.onLayoutResolved?.call(strip);
      }
      if (metrics != null) {
        final cards = Center(
          child: SizedBox(
            width:
                columns * metrics.width + PhoneCardMetrics.gap * (columns - 1),
            child: Wrap(
              spacing: PhoneCardMetrics.gap,
              runSpacing: PhoneCardMetrics.gap,
              children: [
                for (var i = 0; i < strip.visibleCount; i++)
                  SizedBox(
                    width: metrics.width,
                    height: metrics.height,
                    child: _buildItem(context, i),
                  ),
              ],
            ),
          ),
        );
        return PhoneTournamentCards(
          pinnedIds: widget.pinnedIds,
          child: columns > 1 ? PhonePreviewGrid(child: cards) : cards,
        );
      }
      if (widget.layout != DesktopCardLayout.grid) {
        return DesktopGameCardsFlow(
          layout: widget.layout,
          itemCount: strip.visibleCount,
          embedded: true,
          itemBuilder: _buildItem,
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < strip.visibleCount; i++) ...[
            if (i > 0) const SizedBox(width: DesktopForYouStripLayout.gap),
            SizedBox(width: strip.cardWidth, child: _buildItem(context, i)),
          ],
          const Spacer(),
        ],
      );
    },
  );
}
