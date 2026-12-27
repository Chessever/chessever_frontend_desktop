import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/theme/app_theme.dart';

/// A website page with controls (Watch, Creators, the Chess.com archive) as
/// an app page: [PageScaffold]'s title row, tabs and toolbar on the page
/// grid, the content scrolling under it, and the header folding into the
/// shared bar while it scrolls.
///
/// [scroll] is the site page's own controller, so its keyboard scrolling
/// (Page Up/Down, Home, End) and its return to the top on a new address
/// drive this page's list.
class SitePageFrame extends StatelessWidget {
  const SitePageFrame({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.tabs,
    this.actions = const [],
    this.toolbar,
    this.scroll,
    this.resetKey,
    this.searchFocus,
    this.searchTooltip = 'Search',
    this.revealLabel = 'Show full header',
    this.stackTabsBelow = PageGrid.stackTabsBelow,
    this.controls = const [],
    this.search,
    this.toolbarRow = false,
  });

  /// Keeps [tabs] on the toolbar row even while there are no [controls]
  /// (a view with nothing to filter), so they never jump between rows.
  final bool toolbarRow;

  /// The page's filter controls on ONE toolbar row under the title
  /// ([PageScaffold.controls]), after its [tabs]; [search] ends the row and
  /// takes the rest of it. A page with filters uses these, not [actions]
  /// and [toolbar].
  final List<Widget> controls;
  final Widget? search;

  final String title;
  final String? subtitle;
  final WidgetBuilder? tabs;
  final List<Widget> actions;
  final WidgetBuilder? toolbar;
  final ScrollController? scroll;
  final Object? resetKey;
  final FocusNode? searchFocus;
  final String searchTooltip;
  final String revealLabel;
  final double stackTabsBelow;

  /// The page's content, laid out between the grid's two edges.
  final Widget body;

  bool get _hasToolbarRow =>
      toolbarRow || controls.isNotEmpty || search != null;

  @override
  Widget build(BuildContext context) {
    // A phone gives the tabs a full-width row of their own above the
    // filters, the same on every tab of a page, instead of the start of a
    // sideways-scrolling filter strip.
    final tabsOwnRow =
        _hasToolbarRow && tabs != null && isCompactWebLayout(context);
    final pageToolbar = toolbar;
    return PageScaffold(
      title: title,
      subtitle: subtitle,
      tabs: _hasToolbarRow ? null : tabs,
      actions: actions,
      toolbar:
          tabsOwnRow
              ? (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PageGrid.space3,
                children: [
                  tabs!(context),
                  if (pageToolbar != null) pageToolbar(context),
                ],
              )
              : toolbar,
      controls: [
        // The tabs lead the row as one strip, scrolling sideways on a row
        // narrower than they are.
        if (_hasToolbarRow && tabs != null && !tabsOwnRow)
          Builder(
            builder:
                (context) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: tabs!(context),
                ),
          ),
        ...controls,
      ],
      search: search,
      collapsedNavigation: _hasToolbarRow ? tabs : null,
      collapsible: true,
      resetKey: resetKey,
      searchFocus: searchFocus,
      searchTooltip: searchTooltip,
      revealLabel: revealLabel,
      stackTabsBelow: stackTabsBelow,
      padBody: false,
      body: Builder(
        builder: (context) {
          final inset = PageInset.of(context);
          return SelectionArea(
            child: CustomScrollView(
              controller: scroll,
              physics: const DesktopScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 64),
                  sliver: SliverToBoxAdapter(child: body),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A page's tabs on its title row: the app's segmented tabs, sharing a
/// narrow row's width (phones) instead of running past it.
class SitePageTabs<T> extends StatelessWidget {
  const SitePageTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
  });

  final List<DesktopSegmentedTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (isCompactWebLayout(context)) {
        // Phones: one segmented control across the row at touch height,
        // the same on every tab of the page. Tabs too many for an equal
        // share each wrap, still at touch height.
        final fits =
            constraints.hasBoundedWidth &&
            constraints.maxWidth / tabs.length >= _kPhoneSegmentMinWidth;
        return DesktopSegmentedTabs<T>(
          tabs: tabs,
          selected: selected,
          onChanged: onChanged,
          expand: fits,
          wrap: !fits,
          height: kSitePagePhoneTabHeight,
        );
      }
      return DesktopSegmentedTabs<T>(
        tabs: tabs,
        selected: selected,
        onChanged: onChanged,
        // On a narrow row the tabs wrap instead of squeezing their
        // labels into equal shares.
        wrap:
            constraints.hasBoundedWidth &&
            constraints.maxWidth < _kShareRowBelow,
      );
    },
  );
}

/// Narrower title rows than this give the tabs their whole width.
const double _kShareRowBelow = 420;

/// A phone tab's height: the minimum touch target.
const double kSitePagePhoneTabHeight = 44;

/// The narrowest equal share a phone tab label still reads in.
const double _kPhoneSegmentMinWidth = 84;

/// The app's toolbar pill for website pages, reachable and pressable from
/// the keyboard (Enter and Space) and announced as a button with a tap
/// action.
Widget sitePagePill({
  required String label,
  required IconData icon,
  required VoidCallback? onPress,
  String? semanticsLabel,
  DesktopToolbarPillTone tone = DesktopToolbarPillTone.neutral,
  double height = kSitePageControlHeight,
}) => Semantics(
  container: true,
  button: true,
  enabled: onPress != null,
  label: semanticsLabel ?? label,
  onTap: onPress,
  excludeSemantics: true,
  child: DesktopKeyboardAction(
    focusRingRadius: 8,
    onPress: onPress,
    child: DesktopToolbarPillButton(
      label: label,
      icon: icon,
      tone: tone,
      height: height,
      onPress: onPress,
    ),
  ),
);

/// Header controls share the app's segmented-tab height.
const double kSitePageControlHeight = 38;

/// forui chrome for the toolbar selects: the app's dark zinc theme with the
/// fields filled like the search field and as tall as the row's tabs.
FThemeData sitePageControlsTheme(BuildContext context) =>
    context.chessColors.forui.copyWith(
      textFieldStyle: (s) => _fieldStyle(context, s),
      selectStyle:
          (style) =>
              style.copyWith(selectFieldStyle: (s) => _fieldStyle(context, s)),
    );

FTextFieldStyle _fieldStyle(BuildContext context, FTextFieldStyle style) =>
    style.copyWith(
      filled: true,
      fillColor: context.chessColors.panel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    );
