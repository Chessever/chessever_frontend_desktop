import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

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
  });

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

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: title,
    subtitle: subtitle,
    tabs: tabs,
    actions: actions,
    toolbar: toolbar,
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
    builder:
        (context, constraints) => DesktopSegmentedTabs<T>(
          tabs: tabs,
          selected: selected,
          onChanged: onChanged,
          // On a narrow row the tabs wrap instead of squeezing their
          // labels into equal shares.
          wrap:
              constraints.hasBoundedWidth &&
              constraints.maxWidth < _kShareRowBelow,
        ),
  );
}

/// Narrower title rows than this give the tabs their whole width.
const double _kShareRowBelow = 420;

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
final FThemeData sitePageControlsTheme = FThemes.zinc.dark.copyWith(
  textFieldStyle: _fieldStyle,
  selectStyle: (style) => style.copyWith(selectFieldStyle: _fieldStyle),
);

FTextFieldStyle _fieldStyle(FTextFieldStyle style) => style.copyWith(
  filled: true,
  fillColor: kBlack2Color,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
);
