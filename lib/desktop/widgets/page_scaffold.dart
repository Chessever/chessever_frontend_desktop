import 'dart:math' as math;

import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// The page grid every pane lines up on: one side gutter, one maximum
/// content width, one spacing scale. The title row, its tabs and the
/// content below all start and end on the same two edges at every width.
abstract final class PageGrid {
  /// Side gutter on desktop and tablet widths.
  static const double gutter = 24;

  /// Side gutter on phone widths.
  static const double compactGutter = 16;

  /// Below this pane width the compact gutter applies.
  static const double compactBelow = 600;

  /// Widest the content grows; wider panes centre it.
  static const double maxContentWidth = 1320;

  /// Spacing scale. Use these, not ad hoc numbers, between page blocks.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space8 = 32;

  /// Gap above the title row.
  static const double headerTop = space6;

  /// Gap between the title row (or its tabs) and the content.
  static const double headerBottom = space5;

  /// Below this content width the title and its tabs stack.
  static const double stackTabsBelow = 760;

  static double gutterFor(double paneWidth) =>
      paneWidth < compactBelow ? compactGutter : gutter;

  /// The horizontal inset that keeps content inside [maxContentWidth] and
  /// centres it on wide panes. Scroll views take it as padding, so they
  /// span the whole pane (the wheel works anywhere) while their content
  /// stays on the grid.
  static double inset(double paneWidth, {double max = maxContentWidth}) {
    final gutter = gutterFor(paneWidth);
    final spare = paneWidth - 2 * gutter - max;
    return gutter + math.max(0, spare / 2);
  }
}

/// The inset of the nearest [PageScaffold], for content that pads itself
/// (a scroll view spanning the pane).
class PageInset extends InheritedWidget {
  const PageInset({super.key, required this.value, required super.child});

  final double value;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageInset>()?.value ??
      PageGrid.gutter;

  @override
  bool updateShouldNotify(PageInset oldWidget) => value != oldWidget.value;
}

/// One page: a title (at most one subtitle), the page's tabs or segmented
/// control on the title row, and the content below, all on [PageGrid].
///
/// [body] gets the page's horizontal inset through [PageInset.of]. With
/// [padBody] (the default) it is padded by it; pass false when the body is
/// a scroll view that applies the inset as its own padding.
///
/// With [collapsible], the title row folds into a [CollapsedHeaderBar]
/// while the body's list scrolls ([CollapsingHeaderLayout]).
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.leading,
    this.tabs,
    this.actions = const [],
    this.padBody = true,
    this.collapsible = false,
    this.foldEnabled = true,
    this.resetKey,
    this.maxContentWidth = PageGrid.maxContentWidth,
  });

  final String title;
  final String? subtitle;

  /// A small icon or artwork before the title.
  final Widget? leading;

  /// The page's tabs or segmented control, built for the title row. Built
  /// again for the folded bar when [collapsible].
  final WidgetBuilder? tabs;

  /// Controls at the end of the title row, after [tabs].
  final List<Widget> actions;

  final Widget body;
  final bool padBody;
  final bool collapsible;

  /// With [collapsible], whether the body's list folds the title row now.
  /// Switching it keeps the same tree (a face with a fold of its own turns
  /// this one off).
  final bool foldEnabled;
  final Object? resetKey;
  final double maxContentWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = PageGrid.inset(
          constraints.maxWidth,
          max: maxContentWidth,
        );
        final header = Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            PageGrid.headerTop,
            inset,
            PageGrid.headerBottom,
          ),
          child: PageTitleRow(
            title: title,
            subtitle: subtitle,
            leading: leading,
            tabs: tabs?.call(context),
            actions: actions,
          ),
        );
        final content = PageInset(
          value: inset,
          child:
              padBody
                  ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: body,
                  )
                  : body,
        );
        if (!collapsible) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [header, Expanded(child: content)],
          );
        }
        return CollapsingHeaderLayout(
          enabled: foldEnabled,
          resetKey: resetKey,
          header: header,
          collapsedBar: CollapsedHeaderBar(
            title: title,
            leading: leading,
            horizontalPadding: inset,
            navigation: tabs?.call(context),
          ),
          body: content,
        );
      },
    );
  }
}

/// The title row of a [PageScaffold]: title and subtitle on the start edge,
/// tabs and actions on the end edge, centred on one line. Narrow pages put
/// the tabs on their own row under the title.
class PageTitleRow extends StatelessWidget {
  const PageTitleRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.tabs,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? tabs;
  final List<Widget> actions;

  static const TextStyle titleStyle = TextStyle(
    color: kWhiteColor,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.15,
  );

  static const TextStyle subtitleStyle = TextStyle(
    color: kWhiteColor70,
    fontSize: 14,
    height: 1.4,
  );

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
        if (subtitle case final subtitle?) ...[
          const SizedBox(height: 6),
          // One line, so the title row keeps one height whatever the
          // subtitle: tabs beside or under it never move between pages.
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: subtitleStyle,
          ),
        ],
      ],
    );
    final identity = Row(
      children: [
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: PageGrid.space3),
        ],
        Flexible(child: text),
      ],
    );
    final end = <Widget>[
      if (tabs case final tabs?) tabs,
      for (final action in actions) ...[
        const SizedBox(width: PageGrid.space2),
        action,
      ],
    ];
    if (end.isEmpty) return identity;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < PageGrid.stackTabsBelow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity,
              const SizedBox(height: PageGrid.space4),
              Row(children: [for (final w in end) Flexible(child: w)]),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: identity),
            const SizedBox(width: PageGrid.space6),
            ...end,
          ],
        );
      },
    );
  }
}
