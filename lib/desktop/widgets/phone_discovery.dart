import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/events/phone_games.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';

/// The pane owns selection and data. A drag can paint the neighboring body
/// without navigating or creating another entry in the browser's history.
///
/// The title row, the section strip and [controls] fold away while the
/// section's list scrolls (the shared [CollapsingHeaderLayout]), as every
/// other page's header does. The folded bar keeps Back and the section
/// strip, so the sections stay one tap (or a swipe) away; a page without
/// sections keeps its title row and folds only [controls]. Both bars end in
/// a control that brings the full header back. An open search never folds.
class PhoneDiscoveryPage extends ConsumerStatefulWidget {
  const PhoneDiscoveryPage({
    super.key,
    required this.title,
    this.icon,
    this.onBack,
    this.trailing,
    this.tabs = const [],
    this.selected = 0,
    this.onSelected,
    required this.pageBuilder,
    this.controls,
    this.searchController,
    this.onSearch,
    this.searchHint = 'Search',
    this.searchTrailing,
    this.canSearch = true,
    this.resetKey,
  }) : assert(searchController == null || onSearch != null);

  /// A new value (another period, filter or list) opens the header again,
  /// as a new section does.
  final Object? resetKey;

  final String title;
  final IconData? icon;
  final VoidCallback? onBack;
  final Widget? trailing;
  final List<String> tabs;
  final int selected;
  final ValueChanged<int>? onSelected;
  final IndexedWidgetBuilder pageBuilder;
  final Widget? controls;
  final TextEditingController? searchController;
  final ValueChanged<String>? onSearch;
  final String searchHint;
  final Widget? searchTrailing;
  final bool canSearch;

  @override
  ConsumerState<PhoneDiscoveryPage> createState() => _PhoneDiscoveryPageState();
}

class _PhoneDiscoveryPageState extends ConsumerState<PhoneDiscoveryPage> {
  late bool _searching = widget.searchController?.text.isNotEmpty == true;
  bool get _searchable => widget.canSearch && widget.searchController != null;

  @override
  void didUpdateWidget(PhoneDiscoveryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchController != oldWidget.searchController || !_searchable) {
      _searching = _searchable && widget.searchController!.text.isNotEmpty;
    } else if (widget.searchController?.text.isNotEmpty == true) {
      _searching = true;
    }
  }

  void _closeSearch() {
    widget.searchController!.clear();
    widget.onSearch!('');
    setState(() => _searching = false);
  }

  Widget _back() {
    final back = widget.onBack ?? PhoneWebActions.maybeOf(context)?.onBack;
    return PhoneEventButton(
      label: 'Back',
      icon: const Icon(FIcons.chevronLeft, size: 26),
      onPress: back ?? () => ref.read(desktopTabsProvider.notifier).showHome(),
    );
  }

  /// The title row. Folded, it is the bar's height and ends with the
  /// control that brings the full header (and its [controls]) back.
  Widget _title(BuildContext context, {bool folded = false}) {
    final trailing = widget.trailing;
    return SizedBox(
      height: folded ? CollapsedHeaderBar.defaultHeight : 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PageGrid.space2),
        child: NavigationToolbar(
          middleSpacing: 4,
          leading: _back(),
          middle: Semantics(
            header: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon case final icon?) ...[
                  Icon(icon, color: context.chessColors.foreground, size: 22),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          trailing:
              folded
                  ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trailing != null) trailing,
                      const _RevealButton(),
                    ],
                  )
                  : trailing,
        ),
      ),
    );
  }

  /// The section strip on the page's phone gutter.
  static const EdgeInsets _stripPadding = EdgeInsets.fromLTRB(
    PageGrid.compactGutter,
    PageGrid.space1,
    PageGrid.compactGutter,
    PageGrid.space2,
  );

  @override
  Widget build(BuildContext context) {
    assert(
      widget.tabs.isEmpty ||
          (widget.selected >= 0 &&
              widget.selected < widget.tabs.length &&
              widget.onSelected != null),
    );
    final search = _searchable && _searching;
    final sections = [
      if (!search)
        for (int i = 0; i < widget.tabs.length; i++)
          PhoneEventTab(
            label: widget.tabs[i],
            selected: widget.selected == i,
            open: () => widget.onSelected!(i),
            preview:
                (context) => TickerMode(
                  enabled: false,
                  child: widget.pageBuilder(context, i),
                ),
          ),
    ];
    final body = PhoneEventBody(
      child: KeyedSubtree(
        key: ValueKey(widget.selected),
        child: widget.pageBuilder(context, widget.selected),
      ),
    );
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (search)
          PhoneEventSearchBar(
            closeLabel: 'Close search',
            onClose: _closeSearch,
            field: Row(
              children: [
                Expanded(
                  child: DesktopSearchField(
                    controller: widget.searchController!,
                    hintText: widget.searchHint,
                    autofocus: true,
                    onChanged: widget.onSearch!,
                    onDismissEmpty: _closeSearch,
                  ),
                ),
                if (widget.searchTrailing case final filters?) filters,
              ],
            ),
          )
        else
          _title(context),
        if (sections.isNotEmpty)
          Padding(
            padding: _stripPadding,
            child: PhoneEventStrip(tabs: sections),
          ),
        if (widget.controls case final controls?) controls,
      ],
    );
    final Widget? bar;
    if (search) {
      bar = null;
    } else if (sections.isNotEmpty) {
      bar = _PhoneDiscoveryBar(
        back: _back(),
        strip: PhoneEventStrip(tabs: sections),
        heading: widget.title,
      );
    } else {
      bar = _PhoneDiscoveryBar(title: _title(context, folded: true));
    }
    return ColoredBox(
      color: context.chessColors.background,
      child: PhoneEventSwipe(
        tabs: sections,
        child: CollapsingHeaderLayout(
          // Nothing to fold without sections or controls, and an open
          // search keeps its field in view.
          enabled: !search && (sections.isNotEmpty || widget.controls != null),
          // A new section starts with its header open.
          resetKey: (widget.selected, widget.resetKey),
          header: header,
          collapsedBar: bar,
          body: KeyedSubtree(
            key: const ValueKey('discovery-content'),
            child:
                _searchable
                    ? PhoneEventListFrame(
                      searchLabel: 'Search ${widget.title.toLowerCase()}',
                      searching: search,
                      onSearch: () => setState(() => _searching = true),
                      child: body,
                    )
                    : body,
          ),
        ),
      ),
    );
  }
}

/// Brings a folded [PhoneDiscoveryPage] header back over the list.
class _RevealButton extends StatelessWidget {
  const _RevealButton();

  @override
  Widget build(BuildContext context) => PhoneEventButton(
    key: const ValueKey('discovery-reveal'),
    label: 'Show full header',
    icon: const Icon(FIcons.chevronsUpDown, size: 20),
    onPress: () => CollapsingHeaderController.maybeOf(context)?.reveal(),
  );
}

/// What a [PhoneDiscoveryPage] keeps while its header is folded: Back, the
/// section strip and a control that brings the full header back, or, on a
/// page without sections, its title row ending in that control. The same
/// chrome as [CollapsedHeaderBar] (app background, divider under it).
class _PhoneDiscoveryBar extends StatelessWidget {
  const _PhoneDiscoveryBar({this.back, this.strip, this.title, this.heading})
    : assert((back != null && strip != null) != (title != null));

  final Widget? back;
  final Widget? strip;
  final Widget? title;

  /// The page's name, announced as its heading while the bar replaces the
  /// title row (the bar itself shows only the section strip).
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final content =
        title ??
        SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: PageGrid.space2),
            child: Row(
              children: [
                back!,
                if (heading case final heading?)
                  Semantics(
                    header: true,
                    label: heading,
                    child: const SizedBox(),
                  ),
                const SizedBox(width: PageGrid.space1),
                Expanded(child: strip!),
                const SizedBox(width: PageGrid.space1),
                const _RevealButton(),
              ],
            ),
          ),
        );
    return DecoratedBox(
      key: const ValueKey('discovery-folded-bar'),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: content,
    );
  }
}

/// Use the same pairing height, board aspect and player rows as Events.
class PhoneGameSliver extends ConsumerWidget {
  const PhoneGameSliver({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.onColumnsResolved,
    this.extraHeight = 0,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int>? onColumnsResolved;
  final double extraHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(gamesListViewModeProvider);
    final height = MediaQuery.sizeOf(context).height;
    final children = SliverChildBuilderDelegate(
      itemBuilder,
      childCount: itemCount,
      addAutomaticKeepAlives: false,
    );
    return PhoneTournamentCards(
      child: SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.crossAxisExtent;
            final columns = PhoneCardMetrics.columnsFor(mode, available);
            onColumnsResolved?.call(columns);
            final tile = PhoneCardMetrics.fit(
              available: available,
              screenHeight: height,
              layout: mode.phoneLayout,
              columns: columns,
            );
            final width =
                columns * tile.width + (columns - 1) * PhoneCardMetrics.gap;
            final grid = SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: PhoneCardMetrics.gap,
                crossAxisSpacing: PhoneCardMetrics.gap,
                mainAxisExtent: tile.height + extraHeight,
              ),
              delegate: children,
            );
            return SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: ((available - width) / 2).clamp(0.0, available),
              ),
              sliver: columns > 1 ? PhonePreviewGrid(child: grid) : grid,
            );
          },
        ),
      ),
    );
  }
}
