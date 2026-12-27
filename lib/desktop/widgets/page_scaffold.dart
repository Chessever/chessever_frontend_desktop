import 'dart:math' as math;

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/utils/tournament_event_grid_layout.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The page grid every pane lines up on: one side gutter and one spacing
/// scale. The title row, its tabs and the content below all start and end on
/// the same two edges at every width, on every page: Home's. Pages fill the
/// pane however wide it is; what must stay short (a text column, a form)
/// limits its own block and still starts on the grid's start edge.
abstract final class PageGrid {
  /// Side gutter on desktop and tablet widths: Home's own.
  static const double gutter = kTournamentEventGridPadding;

  /// Side gutter on phone widths.
  static const double compactGutter = 16;

  /// Below this pane width the compact gutter applies.
  static const double compactBelow = 600;

  /// The measure of a marketing page (Premium, Download, Gift), which stays
  /// centred on a wide pane ([marketingInset]). App pages never use it.
  static const double marketingWidth = 1320;

  /// From this content width on, card grids add columns and tables hand
  /// their spare room to the number columns ([columnGrowth]) instead of
  /// stretching what is there.
  static const double wideContent = 1180;

  /// Spacing scale. Use these, not ad hoc numbers, between page blocks.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space8 = 32;

  /// Gap above a page's first line of plain text.
  static const double headerTop = space6;

  /// Gap above a [PageTitleRow]. The row is [controlHeight] tall whether or
  /// not it holds controls, so every page's title sits at one height.
  static const double titleRowTop = space5;

  /// Gap between the title row (or its tabs) and the content.
  static const double headerBottom = space5;

  /// Below this content width the title and its tabs stack.
  static const double stackTabsBelow = 760;

  /// Height of every control on a page's toolbar row: segmented tabs,
  /// toggles, links, selects and the search field.
  static const double controlHeight = DesktopButtonMetrics.height;

  /// The narrowest a toolbar's search field gets before it takes a line of
  /// its own.
  static const double searchMinWidth = 220;

  /// The width of a search field on a desktop page: never wider, however
  /// wide the pane. Controls keep their natural or bounded width and the
  /// row's spare space stays empty; only a phone gives search its whole
  /// line.
  static const double searchFieldWidth = DesktopButtonMetrics.searchFieldWidth;

  static double gutterFor(double paneWidth) =>
      paneWidth < compactBelow ? compactGutter : gutter;

  /// The horizontal inset of a page's content. Scroll views take it as
  /// padding, so they span the whole pane (the wheel works anywhere) while
  /// their content stays on the grid.
  static double inset(double paneWidth) => gutterFor(paneWidth);

  /// Padding on the grid for a pane that lays out its own rows. [phone] is
  /// the side padding such a pane has always had on phones.
  static EdgeInsets sides(
    BuildContext context, {
    double top = 0,
    double bottom = 0,
    double phone = 24,
  }) {
    final side = isCompactWebLayout(context) ? phone : gutter;
    return EdgeInsets.fromLTRB(side, top, side, bottom);
  }

  /// The inset of a marketing page: its content is at most [marketingWidth]
  /// wide and centred.
  static double marketingInset(double paneWidth) {
    final gutter = gutterFor(paneWidth);
    return gutter + math.max(0, (paneWidth - 2 * gutter - marketingWidth) / 2);
  }

  /// How much wider the number columns of a table get in a [tableWidth] wide
  /// one. They keep their width up to [wideContent]; a wider table narrows
  /// its name column to about a third (560 at most) and spreads the numbers
  /// over the rest, so no gap opens between a name and its numbers.
  ///
  /// [columnsWidth] is what the number columns add up to at 1, [fixedWidth]
  /// everything else in the row besides the name (rank, gaps, padding).
  static double columnGrowth(
    double tableWidth,
    double columnsWidth, {
    double fixedWidth = 0,
  }) {
    final t = ((tableWidth - wideContent) / 240).clamp(0.0, 1.0);
    final spread = tableWidth - fixedWidth - math.min(tableWidth * .36, 560.0);
    return 1 + t * math.max(0, spread / columnsWidth - 1);
  }

  /// Columns of a card grid that has [columns] at [wideContent]: more of them
  /// on a wider page, each about as wide as there, never fewer.
  static int columnsFor(double contentWidth, int columns) =>
      math.max(columns, (contentWidth * columns / (wideContent + 200)).round());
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
    this.toolbar,
    this.collapsedTrailing = const [],
    this.collapsedTrailingMinWidth = 0,
    this.searchFocus,
    this.searchTooltip = 'Search',
    this.revealLabel = 'Show full header',
    this.background,
    this.showTitleWhenCompact = false,
    this.controller,
    this.stackTabsBelow = PageGrid.stackTabsBelow,
    this.controls = const [],
    this.search,
    this.collapsedNavigation,
  }) : assert(
         (controls.length == 0 && search == null) ||
             (tabs == null && actions.length == 0),
         'A page with a toolbar row puts every control on it: pass its tabs '
         'and actions in controls, and collapsedNavigation for the folded bar.',
       );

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

  /// A second header row under the title row. It folds away with the
  /// title row. With [controls], it holds no controls (a breadcrumb trail)
  /// and sits between the title and the toolbar row.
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
  final Color? background;

  /// On phone widths the shell's top bar already names the page, so the
  /// title row drops its title (keeping the subtitle and tabs) unless this
  /// is set.
  final bool showTitleWhenCompact;

  final CollapsingHeaderController? controller;

  /// Below this content width the tabs and actions go under the title.
  /// Pages with wide end controls raise it so they never squeeze the title.
  final double stackTabsBelow;

  /// The page's filter controls, in order, on ONE toolbar row under the
  /// title ([PageToolbar]): every control [PageGrid.controlHeight] tall,
  /// one gap apart, starting on the grid's start edge. A page with filters
  /// uses this instead of [tabs], [actions] and [toolbar], so its controls
  /// never split into a title-row group and a second-row group.
  final List<Widget> controls;

  /// The search field ending the [controls] row, [PageGrid.searchFieldWidth]
  /// wide on its end edge (a phone's takes its whole line).
  final Widget? search;

  /// What the folded bar shows between its title and its buttons. Defaults
  /// to [tabs]; a page with [controls] names its tab strip here.
  final WidgetBuilder? collapsedNavigation;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = PageGrid.inset(constraints.maxWidth);
        final compact = isCompactWebLayout(context);
        final titled = !compact || showTitleWhenCompact;
        final header = PageHeader(
          inset: inset,
          title: titled ? title : null,
          subtitle: subtitle,
          leading: titled ? leading : null,
          tabs: tabs?.call(context),
          actions: actions,
          toolbar: toolbar?.call(context),
          controls: controls,
          search: search,
          stackTabsBelow: stackTabsBelow,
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
            backgroundColor: background ?? context.chessColors.background,
            header: header,
            collapsedBar: CollapsedHeaderBar(
              title: title,
              leading: leading,
              horizontalPadding: inset,
              navigation: (collapsedNavigation ?? tabs)?.call(context),
              trailing: collapsedTrailing,
              trailingMinWidth: collapsedTrailingMinWidth,
              searchFocus: searchFocus,
              searchTooltip: searchTooltip,
              revealLabel: revealLabel,
            ),
            body: content,
          );
        }
        return ColoredBox(
          color: background ?? context.chessColors.background,
          child: page,
        );
      },
    );
  }
}

/// The header of a page: its title row, then its toolbar row, each at the same
/// height on every page. [PageScaffold] builds it; a page that lays out its
/// own body uses it directly, so its header matches the others.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.inset,
    this.title,
    this.titleTrailing,
    this.subtitle,
    this.leading,
    this.tabs,
    this.actions = const [],
    this.toolbar,
    this.controls = const [],
    this.search,
    this.stackTabsBelow = PageGrid.stackTabsBelow,
  });

  /// The page's side inset ([PageGrid.inset]).
  final double inset;
  final String? title;

  /// A small count or mark right after the title.
  final Widget? titleTrailing;
  final String? subtitle;
  final Widget? leading;
  final Widget? tabs;
  final List<Widget> actions;

  /// A row without controls (breadcrumbs) between the title and [controls].
  final Widget? toolbar;
  final List<Widget> controls;
  final Widget? search;
  final double stackTabsBelow;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = isCompactWebLayout(context);
      final side = EdgeInsets.symmetric(horizontal: inset);
      final toolbar = this.toolbar;
      // The title row's box ends below its text, so the next row starts
      // closer to it than to a subtitle stacked under the title.
      final boxed =
          !compact &&
          title != null &&
          (subtitle == null ||
              PageTitleRow.subtitleInline(constraints.maxWidth - 2 * inset));
      return Padding(
        padding: EdgeInsets.only(
          top: compact ? PageGrid.space4 : PageGrid.titleRowTop,
          bottom: compact ? PageGrid.space4 : PageGrid.headerBottom,
        ),
        // The toolbar spans the pane and insets itself, so a phone's
        // scrolling line runs (and takes taps) from screen edge to edge.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: side,
              child: PageTitleRow(
                title: title,
                titleTrailing: titleTrailing,
                subtitle: subtitle,
                leading: leading,
                tabs: tabs,
                actions: actions,
                stackBelow: stackTabsBelow,
              ),
            ),
            if (toolbar != null) ...[
              SizedBox(height: boxed ? PageGrid.space1 : PageGrid.space3),
              Padding(padding: side, child: toolbar),
            ],
            if (controls.isNotEmpty || search != null) ...[
              if (title != null || subtitle != null)
                SizedBox(
                  height:
                      boxed && toolbar == null
                          ? PageGrid.space3
                          : PageGrid.space4,
                ),
              PageToolbar(
                controls: controls,
                search: search,
                scroll: compact,
                inset: inset,
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// The title row of a [PageScaffold]: title and subtitle on the start edge,
/// tabs and actions on the end edge, centred on one line. Narrow pages put
/// the tabs on their own row under the title.
///
/// The title's line is [PageGrid.controlHeight] tall with or without controls
/// on it, and a wide row sets the subtitle beside the title, so whatever a
/// page puts here its title and its next row stay where every page has them.
class PageTitleRow extends StatelessWidget {
  const PageTitleRow({
    super.key,
    this.title,
    this.titleTrailing,
    this.subtitle,
    this.leading,
    this.tabs,
    this.actions = const [],
    this.stackBelow = PageGrid.stackTabsBelow,
  });

  final double stackBelow;

  /// A small count or mark right after the title.
  final Widget? titleTrailing;

  /// Whether a row this wide has room for the subtitle beside the title.
  static bool subtitleInline(double width) => width >= PageGrid.stackTabsBelow;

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
    final compact = isCompactWebLayout(context);
    // Beside the tabs the subtitle keeps one line, so the row keeps one
    // height whatever it says and the tabs never move between pages. With
    // the tabs under it (narrow pages) it may run to three lines.
    Widget identityFor(int subtitleLines, {double? inlineWidth}) {
      final inline = inlineWidth != null;
      final heading = switch (title) {
        null => null,
        // Announced as the page's heading.
        final title => Semantics(
          header: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle.copyWith(color: context.chessColors.foreground),
          ),
        ),
      };
      final caption = switch (subtitle) {
        null => null,
        final subtitle => Text(
          subtitle,
          maxLines: inline ? 1 : subtitleLines,
          overflow: TextOverflow.ellipsis,
          style: subtitleStyle.copyWith(color: context.chessColors.secondary),
        ),
      };
      Widget? line = heading;
      if (heading != null && (titleTrailing != null || inline)) {
        line = Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            // Beside a subtitle the title takes its width first, up to a
            // half of the row.
            if (inlineWidth != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: inlineWidth / 2),
                child: heading,
              )
            else
              Flexible(child: heading),
            if (titleTrailing case final trailing?) ...[
              const SizedBox(width: 10),
              trailing,
            ],
            if (inline && caption != null) ...[
              const SizedBox(width: PageGrid.space4),
              Expanded(child: caption),
            ],
          ],
        );
      }
      if (line != null && !compact) {
        line = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: PageGrid.controlHeight),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: line,
          ),
        );
      }
      return Row(
        children: [
          if (leading case final leading?) ...[
            // Artwork never makes the title's line taller than other pages'.
            if (compact)
              leading
            else
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: PageGrid.controlHeight,
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: leading),
              ),
            const SizedBox(width: PageGrid.space3),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (line != null) line,
                if (caption != null && !inline) ...[
                  if (line != null) SizedBox(height: compact ? 6 : 2),
                  caption,
                ],
              ],
            ),
          ),
        ],
      );
    }

    final end = <Widget>[
      if (tabs case final tabs?) tabs,
      for (final action in actions) ...[
        const SizedBox(width: PageGrid.space2),
        // Every header action is a button of the one height.
        SizedBox(height: PageGrid.controlHeight, child: action),
      ],
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineWidth =
            !compact &&
                    title != null &&
                    subtitle != null &&
                    subtitleInline(constraints.maxWidth)
                ? constraints.maxWidth
                : null;
        if (end.isEmpty) return identityFor(3, inlineWidth: inlineWidth);
        if (constraints.maxWidth < stackBelow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identityFor(3, inlineWidth: inlineWidth),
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
            Expanded(child: identityFor(1, inlineWidth: inlineWidth)),
            const SizedBox(width: PageGrid.space6),
            ...end,
          ],
        );
      },
    );
  }
}

/// A page's toolbar: its filter controls in order from the start edge, and
/// [search] at [searchWidth] on the end edge, all on one line [height] tall,
/// [gap] apart and centred on it. Nothing stretches to fill the row: the
/// space between the controls and search stays empty.
///
/// When the row is too narrow for every control and [searchMinWidth] of
/// search, it wraps as a whole, in order, with the same gap between lines:
/// controls flow onto the next line and search shrinks to what its line has
/// left (a line of its own, on the end edge, when that is less than
/// [searchMinWidth]). Controls are never regrouped.
///
/// With [scroll] (phone pages) the controls stay on one line that scrolls
/// sideways, with search on the line under it, so the header keeps two
/// lines however many filters the page has.
///
/// Every control is laid out exactly [height] tall, so a control's own
/// height never makes the row uneven. A control that adapts to the row
/// reads its width with [PageToolbar.widthOf].
class PageToolbar extends StatelessWidget {
  const PageToolbar({
    super.key,
    required this.controls,
    this.search,
    this.scroll = false,
    this.inset = 0,
    this.height = PageGrid.controlHeight,
    this.gap = PageGrid.space2,
    this.searchMinWidth = PageGrid.searchMinWidth,
    this.searchWidth = PageGrid.searchFieldWidth,
  });

  /// Search's width on a wide row; it never grows past it.
  final double searchWidth;

  final List<Widget> controls;
  final Widget? search;
  final bool scroll;

  /// The page's side inset, which the toolbar applies itself: it spans the
  /// pane, and its controls rest on the grid.
  final double inset;
  final double height;
  final double gap;
  final double searchMinWidth;

  /// The width of the toolbar row [context] sits on (the page's content
  /// width), or infinity outside one.
  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PageToolbarScope>()?.width ??
      double.infinity;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = EdgeInsets.symmetric(horizontal: inset);
      final Widget row;
      if (scroll) {
        row = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: gap,
          children: [
            if (controls.isNotEmpty)
              // One line scrolling from screen edge to screen edge, resting
              // on the grid.
              SizedBox(
                height: height,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: side,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: controls,
                  ),
                ),
              ),
            if (search case final search?)
              Padding(
                padding: side,
                child: SizedBox(height: height, child: search),
              ),
          ],
        );
      } else {
        row = Padding(
          padding: side,
          child: _PageToolbarFlow(
            controls: controls,
            search: search,
            height: height,
            gap: gap,
            searchMinWidth: searchMinWidth,
            searchWidth: searchWidth,
          ),
        );
      }
      return _PageToolbarScope(
        width: math.max(0, constraints.maxWidth - 2 * inset),
        child: row,
      );
    },
  );
}

class _PageToolbarScope extends InheritedWidget {
  const _PageToolbarScope({required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(_PageToolbarScope oldWidget) =>
      width != oldWidget.width;
}

class _PageToolbarFlow extends MultiChildRenderObjectWidget {
  _PageToolbarFlow({
    required List<Widget> controls,
    required Widget? search,
    required this.height,
    required this.gap,
    required this.searchMinWidth,
    required this.searchWidth,
  }) : hasSearch = search != null,
       super(children: [...controls, if (search != null) search]);

  final bool hasSearch;
  final double height;
  final double gap;
  final double searchMinWidth;
  final double searchWidth;

  @override
  RenderPageToolbar createRenderObject(BuildContext context) =>
      RenderPageToolbar(
        hasSearch: hasSearch,
        height: height,
        gap: gap,
        searchMinWidth: searchMinWidth,
        searchWidth: searchWidth,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPageToolbar renderObject,
  ) {
    renderObject
      ..hasSearch = hasSearch
      ..height = height
      ..gap = gap
      ..searchMinWidth = searchMinWidth
      ..searchWidth = searchWidth;
  }
}

class _PageToolbarParentData extends ContainerBoxParentData<RenderBox> {}

/// The wrapping layout of [PageToolbar].
class RenderPageToolbar extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PageToolbarParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PageToolbarParentData> {
  RenderPageToolbar({
    required bool hasSearch,
    required double height,
    required double gap,
    required double searchMinWidth,
    double searchWidth = PageGrid.searchFieldWidth,
  }) : _hasSearch = hasSearch,
       _height = height,
       _gap = gap,
       _searchMinWidth = searchMinWidth,
       _searchWidth = searchWidth;

  double _searchWidth;
  set searchWidth(double value) {
    if (value == _searchWidth) return;
    _searchWidth = value;
    markNeedsLayout();
  }

  bool _hasSearch;
  set hasSearch(bool value) {
    if (value == _hasSearch) return;
    _hasSearch = value;
    markNeedsLayout();
  }

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  double _searchMinWidth;
  set searchMinWidth(double value) {
    if (value == _searchMinWidth) return;
    _searchMinWidth = value;
    markNeedsLayout();
  }

  /// How many lines the last layout used (1 when everything fit).
  int get lineCount => _lineCount;
  int _lineCount = 0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PageToolbarParentData) {
      child.parentData = _PageToolbarParentData();
    }
  }

  @override
  void performLayout() {
    final width =
        constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;
    final search = _hasSearch ? lastChild : null;
    var line = 0;
    var x = 0.0;
    double top(int line) => line * (_height + _gap);
    var child = firstChild;
    while (child != null && child != search) {
      child.layout(
        BoxConstraints(
          maxWidth: width.isFinite ? width : double.infinity,
          minHeight: _height,
          maxHeight: _height,
        ),
        parentUsesSize: true,
      );
      final w = child.size.width;
      if (w == 0) {
        // A control with nothing to show at this width takes no gap.
        (child.parentData! as _PageToolbarParentData).offset = Offset(
          x,
          top(line),
        );
        child = childAfter(child);
        continue;
      }
      if (x > 0 && x + _gap + w > width) {
        line++;
        x = 0;
      }
      final start = x == 0 ? 0.0 : x + _gap;
      (child.parentData! as _PageToolbarParentData).offset = Offset(
        start,
        top(line),
      );
      x = start + w;
      child = childAfter(child);
    }
    if (search != null) {
      // Search ends the row at its own width, on the row's end edge; with
      // less room than that it shrinks to [searchMinWidth], then takes the
      // next line (still on the end edge).
      final start = x == 0 ? 0.0 : x + _gap;
      final room = width.isFinite ? width - start : _searchWidth;
      double searchWidth;
      if (x > 0 && room < _searchMinWidth) {
        line++;
        searchWidth = math.min(_searchWidth, width);
      } else {
        searchWidth = math.min(_searchWidth, room);
      }
      final searchX = width.isFinite ? width - searchWidth : start;
      search.layout(
        BoxConstraints.tightFor(
          width: math.max(0, searchWidth),
          height: _height,
        ),
        parentUsesSize: true,
      );
      (search.parentData! as _PageToolbarParentData).offset = Offset(
        searchX,
        top(line),
      );
      x = searchX + searchWidth;
    }
    _lineCount = firstChild == null ? 0 : line + 1;
    final usedWidth = width.isFinite ? width : x;
    size = constraints.constrain(
      Size(usedWidth, _lineCount == 0 ? 0 : top(line) + _height),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
