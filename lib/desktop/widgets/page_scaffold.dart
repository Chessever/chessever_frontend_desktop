import 'dart:math' as math;

import 'package:chessever/desktop/shell/compact_web_layout.dart';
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
    this.toolbar,
    this.collapsedTrailing = const [],
    this.collapsedTrailingMinWidth = 0,
    this.searchFocus,
    this.searchTooltip = 'Search',
    this.revealLabel = 'Show full header',
    this.background = kBackgroundColor,
    this.showTitleWhenCompact = false,
    this.controller,
    this.stackTabsBelow = PageGrid.stackTabsBelow,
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

  /// A second header row under the title row (filters, a search field).
  /// It folds away with the title row.
  final WidgetBuilder? toolbar;

  /// Controls the folded bar keeps besides the tabs (a toggle, a count),
  /// shown once the bar is at least [collapsedTrailingMinWidth] wide.
  final List<Widget> collapsedTrailing;
  final double collapsedTrailingMinWidth;

  /// A search field in the header: the folded bar gets a search button that
  /// brings the header back with it focused.
  final FocusNode? searchFocus;
  final String searchTooltip;
  final String revealLabel;

  /// The page background. Every page uses the app's; callers no longer
  /// wrap their own.
  final Color background;

  /// On phone widths the shell's top bar already names the page, so the
  /// title row drops its title (keeping the subtitle and tabs) unless this
  /// is set.
  final bool showTitleWhenCompact;

  final CollapsingHeaderController? controller;

  /// Below this content width the tabs and actions go under the title.
  /// Pages with wide end controls raise it so they never squeeze the title.
  final double stackTabsBelow;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = PageGrid.inset(
          constraints.maxWidth,
          max: maxContentWidth,
        );
        final compact = isCompactWebLayout(context);
        final titled = !compact || showTitleWhenCompact;
        final header = Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            compact ? PageGrid.space4 : PageGrid.headerTop,
            inset,
            compact ? PageGrid.space4 : PageGrid.headerBottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              PageTitleRow(
                title: titled ? title : null,
                subtitle: subtitle,
                leading: titled ? leading : null,
                tabs: tabs?.call(context),
                actions: actions,
                stackBelow: stackTabsBelow,
              ),
              if (toolbar case final toolbar?) ...[
                const SizedBox(height: PageGrid.space3),
                toolbar(context),
              ],
            ],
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
        final Widget page;
        if (!collapsible) {
          page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [header, Expanded(child: content)],
          );
        } else {
          page = CollapsingHeaderLayout(
            controller: controller,
            enabled: foldEnabled,
            resetKey: resetKey,
            backgroundColor: background,
            header: header,
            collapsedBar: CollapsedHeaderBar(
              title: title,
              leading: leading,
              horizontalPadding: inset,
              navigation: tabs?.call(context),
              trailing: collapsedTrailing,
              trailingMinWidth: collapsedTrailingMinWidth,
              searchFocus: searchFocus,
              searchTooltip: searchTooltip,
              revealLabel: revealLabel,
            ),
            body: content,
          );
        }
        return ColoredBox(color: background, child: page);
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
    this.title,
    this.subtitle,
    this.leading,
    this.tabs,
    this.actions = const [],
    this.stackBelow = PageGrid.stackTabsBelow,
  });

  final double stackBelow;

  /// Null on phone pages whose shell bar already names the page.
  final String? title;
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

  /// Headings inside a page's body (a month, a group, a section). One
  /// size everywhere, under the page title.
  static const TextStyle sectionStyle = TextStyle(
    color: kWhiteColor,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    height: 1.25,
  );

  static const TextStyle subtitleStyle = TextStyle(
    color: kWhiteColor70,
    fontSize: 14,
    height: 1.4,
  );

  @override
  Widget build(BuildContext context) {
    // Beside the tabs the subtitle keeps one line, so the row keeps one
    // height whatever it says and the tabs never move between pages. With
    // the tabs under it (narrow pages) it may run to three lines.
    Widget identityFor(int subtitleLines) => Row(
      children: [
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: PageGrid.space3),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title case final title?)
                // Announced as the page's heading.
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                ),
              if (subtitle case final subtitle?) ...[
                if (title != null) const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: subtitleLines,
                  overflow: TextOverflow.ellipsis,
                  style: subtitleStyle,
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final end = <Widget>[
      if (tabs case final tabs?) tabs,
      for (final action in actions) ...[
        const SizedBox(width: PageGrid.space2),
        action,
      ],
    ];
    if (end.isEmpty) return identityFor(3);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < stackBelow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identityFor(3),
              const SizedBox(height: PageGrid.space4),
              // Wraps rather than squeezing: each control keeps its size.
              Wrap(
                spacing: PageGrid.space2,
                runSpacing: PageGrid.space2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final w in end)
                    if (w is! SizedBox || w.child != null) w,
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: identityFor(1)),
            const SizedBox(width: PageGrid.space6),
            ...end,
          ],
        );
      },
    );
  }
}
