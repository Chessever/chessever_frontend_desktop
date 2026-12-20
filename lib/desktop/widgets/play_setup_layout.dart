import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/theme/app_theme.dart';

/// Side gutter of every Play face: the page grid's ([PageGrid]), so the
/// Play title row and every face share both edges.
const double kPlayPaneGutter = PageGrid.gutter;

/// Gap between the Play title row and the first line of a face. The page
/// scaffold's title row already ends with [PageGrid.headerBottom].
const double kPlayPaneTopInset = 0;

/// Widest a Play face's content grows; wider panes centre it.
const double kPlayPaneMaxContentWidth = PageGrid.maxContentWidth;

/// Horizontal inset that keeps a Play face on the page grid. Scroll views
/// take this as padding so they span the whole pane and wheel anywhere in
/// it.
double playPaneHorizontalInset(double paneWidth) => PageGrid.inset(paneWidth);

/// The setup page every Play mode starts from, under the Play title row:
/// two columns of [PlaySetupCard]s on the page grid and a
/// [PlaySetupStartBar] across both columns right under them, pinned to the
/// foot once the cards outgrow the pane, so the start action never leaves
/// the screen and lines up with the cards' outer edges.
/// The columns end on one line: the last card of the shorter column grows
/// to meet the other. They scroll together, an arrow marking any edge with
/// more. Narrow panes stack the cards in one scroll with the bar below.
/// Single games and tournaments share it, so both are set up the same way
/// and switching between them moves nothing.
class PlaySetupPage extends StatelessWidget {
  const PlaySetupPage({
    super.key,
    required this.left,
    required this.right,
    required this.startBar,
    this.stackBelow = stackedBreakpoint,
  });

  final List<Widget> left;
  final List<Widget> right;
  final Widget startBar;
  final double stackBelow;

  static const double _cardGap = 18;
  static const double _columnGap = 24;

  /// Below this content width the two columns stack.
  static const double stackedBreakpoint = 980;

  static Widget _cards(List<Widget> cards, double gap) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < cards.length; i++) ...[
        if (i > 0) SizedBox(height: gap),
        cards[i],
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = playPaneHorizontalInset(constraints.maxWidth);
        final contentWidth = constraints.maxWidth - 2 * inset;
        final stacked = contentWidth < stackBelow;
        final phone = isCompactWebLayout(context);
        final gap = phone ? 10.0 : _cardGap;
        final startInScroll = constraints.maxHeight < 260;
        final cards =
            stacked
                ? _cards([...left, ...right], gap)
                : PlaySetupColumns(
                  left: left,
                  right: right,
                  columnGap: _columnGap,
                  cardGap: _cardGap,
                );
        // The bar follows the cards; once they outgrow the pane the cards
        // scroll above it and it stays on screen.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ScrollEdgeArrows(
                shrinkWrap: true,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    kPlayPaneTopInset,
                    inset,
                    gap,
                  ),
                  child: startInScroll ? _cards([cards, startBar], gap) : cards,
                ),
              ),
            ),
            if (!startInScroll)
              Padding(
                padding: EdgeInsets.fromLTRB(inset, 0, inset, phone ? 8 : 24),
                child: startBar,
              ),
          ],
        );
      },
    );
  }
}

/// Two equal-width columns of cards whose bottoms meet: the last card of
/// the shorter column is laid out taller to end on the other column's line.
@visibleForTesting
class PlaySetupColumns extends MultiChildRenderObjectWidget {
  PlaySetupColumns({
    super.key,
    required List<Widget> left,
    required List<Widget> right,
    this.columnGap = 24,
    this.cardGap = 18,
  }) : leftCount = left.length,
       super(children: [...left, ...right]);

  final int leftCount;
  final double columnGap;
  final double cardGap;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPlayColumns(
    leftCount: leftCount,
    columnGap: columnGap,
    cardGap: cardGap,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPlayColumns)
      ..leftCount = leftCount
      ..columnGap = columnGap
      ..cardGap = cardGap;
  }
}

class _PlayColumnsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderPlayColumns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PlayColumnsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PlayColumnsParentData> {
  _RenderPlayColumns({
    required int leftCount,
    required double columnGap,
    required double cardGap,
  }) : _leftCount = leftCount,
       _columnGap = columnGap,
       _cardGap = cardGap;

  int _leftCount;
  set leftCount(int value) {
    if (value == _leftCount) return;
    _leftCount = value;
    markNeedsLayout();
  }

  double _columnGap;
  set columnGap(double value) {
    if (value == _columnGap) return;
    _columnGap = value;
    markNeedsLayout();
  }

  double _cardGap;
  set cardGap(double value) {
    if (value == _cardGap) return;
    _cardGap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PlayColumnsParentData) {
      child.parentData = _PlayColumnsParentData();
    }
  }

  List<RenderBox> get _children {
    final list = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  double _stack(List<RenderBox> cards, double width) {
    var height = 0.0;
    for (var i = 0; i < cards.length; i++) {
      cards[i].layout(
        BoxConstraints.tightFor(width: width),
        parentUsesSize: true,
      );
      height += cards[i].size.height + (i > 0 ? _cardGap : 0);
    }
    return height;
  }

  void _place(List<RenderBox> cards, double dx) {
    var dy = 0.0;
    for (final card in cards) {
      (card.parentData! as _PlayColumnsParentData).offset = Offset(dx, dy);
      dy += card.size.height + _cardGap;
    }
  }

  @override
  void performLayout() {
    final all = _children;
    final split = _leftCount.clamp(0, all.length);
    final left = all.sublist(0, split);
    final right = all.sublist(split);
    final width = constraints.maxWidth;
    final columnWidth = math.max(0.0, (width - _columnGap) / 2);
    final leftHeight = _stack(left, columnWidth);
    final rightHeight = _stack(right, columnWidth);
    final height = math.max(leftHeight, rightHeight);
    for (final (cards, natural) in [(left, leftHeight), (right, rightHeight)]) {
      if (cards.isEmpty || natural >= height) continue;
      final last = cards.last;
      // A tight height would make this card a relayout boundary. When
      // switching from a slider to several rows of levels, the columns
      // must measure again before those extra rows can be hit-tested.
      last.layout(
        BoxConstraints(
          minWidth: columnWidth,
          maxWidth: columnWidth,
          minHeight: last.size.height + height - natural,
        ),
        parentUsesSize: true,
      );
    }
    _place(left, 0);
    _place(right, columnWidth + _columnGap);
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// One setup column that scrolls without a scrollbar of its own. When it
/// holds more than it shows, the edge with more fades under an arrow button
/// ([ScrollEdgeArrows]), so the cut reads as more to scroll, never as a
/// sliced card. Under loose constraints it stays as short as its cards, so
/// a short right column keeps the start bar right under its last card.
/// Focus traversal still scrolls a focused control into view.
class PlaySetupColumnScroll extends StatelessWidget {
  const PlaySetupColumnScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Sized in the same layout pass as the cards: a growing card never
    // leaves the column a frame behind its content.
    return ScrollEdgeArrows(
      shrinkWrap: true,
      child: SingleChildScrollView(child: child),
    );
  }
}

/// One titled group of setup controls.
class PlaySetupCard extends StatelessWidget {
  const PlaySetupCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;

  /// Sits at the end of the title row, such as a selection count.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    return Container(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      padding:
          phone
              ? const EdgeInsets.all(12)
              : const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: PlaySetupCardTitle(title)),
              if (trailing != null) trailing!,
            ],
          ),
          SizedBox(height: phone ? 8 : 14),
          child,
        ],
      ),
    );
  }
}

/// The title type of a [PlaySetupCard], shared by cards that build their
/// own title row.
class PlaySetupCardTitle extends StatelessWidget {
  const PlaySetupCardTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
      ),
    );
  }
}

/// One line of the start bar's summary: the chosen value, and what it is.
class PlaySetupFact {
  const PlaySetupFact({required this.value, required this.label, this.icon});

  final IconData? icon;

  final String value;
  final String label;
}

/// What will start, and the button that starts it below both columns.
class PlaySetupStartBar extends StatelessWidget {
  const PlaySetupStartBar({
    super.key,
    required this.facts,
    required this.primaryAction,
    this.heading,
    this.detail,
    this.secondaryAction,
    this.detailIsError = false,
    this.compactSummary,
  });

  /// The choices that matter most, read at a glance.
  final List<PlaySetupFact> facts;

  /// Optional line above the facts, such as the event's title.
  final String? heading;

  /// Optional note under the facts, shown only when it says something:
  /// what blocks the start, or a start from a chosen position.
  final String? detail;

  /// The start button, at the end of the facts.
  final Widget primaryAction;

  /// A way back, at the end of the heading row.
  final Widget? secondaryAction;

  /// Shows [detail] as a problem to fix, such as a failed start.
  final bool detailIsError;

  /// One-line alternative to the facts when space above the action is tight.
  final String? compactSummary;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    // The floating chat launcher is 56px across, 24px from the pane edge.
    // Keep the action another 16px away while the bar stays on the page grid.
    final phone = isCompactWebLayout(context);
    final trailing = phone ? 20.0 : math.max(20.0, 96 - PageInset.of(context));
    final inline = phone && compactSummary != null;
    return FTheme(
      data: context.chessColors.forui,
      child: Container(
        padding:
            inline
                ? EdgeInsets.zero
                : EdgeInsets.fromLTRB(20, 14, trailing, 14),
        decoration:
            inline
                ? null
                : BoxDecoration(
                  color: context.chessColors.panel,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: context.chessColors.accent.withValues(alpha: 0.28),
                  ),
                ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (heading != null || secondaryAction != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      heading ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (secondaryAction != null) ...[
                    const SizedBox(width: 12),
                    secondaryAction!,
                  ],
                ],
              ),
              const SizedBox(height: 12),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 500;
                if ((stacked || phone) && compactSummary != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Text(
                        compactSummary!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      primaryAction,
                    ],
                  );
                }
                final factsAndAction = Row(
                  spacing: stacked ? 8 : 14,
                  children: [
                    for (final fact in facts)
                      Expanded(
                        child: _FactView(
                          fact: fact,
                          small: stacked,
                          showIcon: constraints.maxWidth >= 660,
                        ),
                      ),
                    if (!stacked)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 168),
                        child: primaryAction,
                      ),
                  ],
                );
                if (!stacked) return factsAndAction;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [factsAndAction, primaryAction],
                );
              },
            ),
            if (detail != null) ...[
              const SizedBox(height: 10),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:
                      detailIsError
                          ? context.chessColors.error
                          : context.chessColors.hint,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FactView extends StatelessWidget {
  const _FactView({
    required this.fact,
    required this.small,
    required this.showIcon,
  });

  final bool small;
  final bool showIcon;

  final PlaySetupFact fact;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          fact.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: small ? 13 : 16,
            fontWeight: FontWeight.w700,
            height: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          fact.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.hint,
            fontSize: 12,
            height: 1.3,
          ),
        ),
      ],
    );
    if (!showIcon || fact.icon == null) return text;
    return Row(
      spacing: 12,
      children: [
        Icon(fact.icon, color: context.chessColors.secondary, size: 21),
        Expanded(child: text),
      ],
    );
  }
}
