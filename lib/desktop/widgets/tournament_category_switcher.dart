import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'dart:async';

import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/combined/combined_section_labels.dart';
import 'package:chessever/desktop/combined/tour_category_ordering.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/keep_event_sections_current.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart'
    show extractCountryFromLocation;

typedef TournamentCategoryChoice =
    ({String label, bool selected, VoidCallback select});

/// Switch between the tours that share one group-broadcast — typically
/// the Open / Women / U-section splits of a single event.
///
/// Mobile lives in `category_dropdown.dart`; the desktop variant uses
/// forui chrome (`FPopover` + `FButton`) to match the rest of the
/// desktop chrome (tab bar dropdowns, event-info, engine settings). It
/// reads the existing `tourDetailScreenProvider` (mobile-shared) and
/// drives selection through `updateSelection(tourId)`.
///
/// Hides itself when the group has 0 or 1 tour — the switcher only
/// earns a slot when there is something to switch to.
class TournamentCategorySwitcher extends ConsumerStatefulWidget {
  const TournamentCategorySwitcher({super.key, this.headerBuilder});

  /// Compact broadcasts host the selector in the event title. Keep loading
  /// and correcting the selection even while its sheet is closed.
  final Widget Function(String? label, List<TournamentCategoryChoice> choices)?
  headerBuilder;

  @override
  ConsumerState<TournamentCategorySwitcher> createState() =>
      _TournamentCategorySwitcherState();
}

class _TournamentCategorySwitcherState
    extends ConsumerState<TournamentCategorySwitcher> {
  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(tourDetailScreenProvider);
    final tourData = detail.valueOrNull;
    if (tourData == null || tourData.tours.length <= 1) {
      return widget.headerBuilder?.call(null, const []) ??
          const SizedBox.shrink();
    }

    final tours = sortTourCategoriesForDisplay(
      visibleEventCategories(tourData.tours),
    );
    final eventId = ref.watch(selectedBroadcastModelProvider)?.id;
    if (eventId != null) {
      unawaited(
        ref
            .read(combinedTournamentSelectionProvider.notifier)
            .ensureLoaded(eventId),
      );
    }
    final canCombine =
        ref.watch(combinedTournamentCategoriesProvider).canCombine;
    final combined = ref.watch(combinedTournamentSelectedProvider);
    final activeId = ref.watch(
      desktopTabsProvider.select((state) => state.activeId),
    );
    final segment =
        activeId == null
            ? TournamentDetailSegment.games
            : ref.watch(tournamentDetailSegmentByTabIdProvider(activeId));
    final showingCombined =
        combined && segment == TournamentDetailSegment.games;
    final selectedId = tourData.aboutTourModel.id;
    // An old saved organizer-mirror selection must resolve to a real source.
    if (!tours.any((model) => model.tour.id == selectedId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(tourDetailScreenProvider.notifier)
              .updateSelection(tours.first.tour.id);
        }
      });
    }
    final selected = tours.firstWhere(
      (m) => m.tour.id == selectedId,
      orElse: () => tours.first,
    );
    final labels = tournamentCategoryLabels(
      tours,
      eventName: ref.watch(selectedBroadcastModelProvider)?.name,
    );
    final label =
        showingCombined
            ? kCombinedCategoryLabel
            : labels[selected.tour.id] ?? selected.tour.name;

    void select(String tourId) {
      if (eventId == null) return;
      final chooseCombined = tourId == combinedTournamentCategoryId;
      unawaited(
        ref
            .read(combinedTournamentSelectionProvider.notifier)
            .select(eventId, chooseCombined),
      );
      if (chooseCombined) {
        if (activeId != null) {
          ref
              .read(tournamentDetailSegmentByTabIdProvider(activeId).notifier)
              .state = TournamentDetailSegment.games;
        }
        return;
      }
      ref.read(tourDetailScreenProvider.notifier).updateSelection(tourId);
    }

    if (widget.headerBuilder case final buildHeader?) {
      return buildHeader(label, [
        if (canCombine)
          (
            label: kCombinedCategoryLabel,
            selected: showingCombined,
            select: () => select(combinedTournamentCategoryId),
          ),
        for (final model in tours)
          (
            label: labels[model.tour.id] ?? model.tour.name,
            selected: !showingCombined && model.tour.id == selectedId,
            select: () => select(model.tour.id),
          ),
      ]);
    }

    return EventSectionPicker(
      tours: tours,
      labels: labels,
      label: label,
      selectedId: showingCombined ? combinedTournamentCategoryId : selectedId,
      canCombine: canCombine,
      onOpen: () => lookForSectionsOnOpen(ref, selectedId),
      onPick: select,
    );
  }
}

/// The button that names an event's section on screen, and the list of the
/// sections it opens. The event page and the list beside a game share it.
class EventSectionPicker extends StatefulWidget {
  const EventSectionPicker({
    super.key,
    required this.tours,
    required this.labels,
    required this.label,
    required this.selectedId,
    required this.onPick,
    this.canCombine = false,
    this.onOpen,
    this.maxLabelWidth = 280,
  });

  final List<TourModel> tours;

  /// Each section's name, by tour id ([tournamentCategoryLabels]).
  final Map<String, String> labels;

  /// The name on the button.
  final String label;
  final String selectedId;

  /// Offers all sections as one, picked as [combinedTournamentCategoryId].
  final bool canCombine;
  final ValueChanged<String> onPick;
  final VoidCallback? onOpen;
  final double maxLabelWidth;

  @override
  State<EventSectionPicker> createState() => _EventSectionPickerState();
}

class _EventSectionPickerState extends State<EventSectionPicker>
    with SingleTickerProviderStateMixin {
  late final FPopoverController _controller = FPopoverController(vsync: this);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        popoverBuilder:
            (context, _) => _CategoryMenu(
              tours: widget.tours,
              labels: widget.labels,
              selectedId: widget.selectedId,
              canCombine: widget.canCombine,
              onPick: (tourId) {
                _controller.hide();
                widget.onPick(tourId);
              },
            ),
        child: _SwitcherTrigger(
          onTap: () {
            if (_controller.status.isDismissed) widget.onOpen?.call();
            _controller.toggle();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxLabelWidth),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: context.chessColors.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: context.chessColors.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '${widget.tours.length}',
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17,
                  color: context.chessColors.secondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitcherTrigger extends StatefulWidget {
  const _SwitcherTrigger({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_SwitcherTrigger> createState() => _SwitcherTriggerState();
}

class _SwitcherTriggerState extends State<_SwitcherTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color:
                  _hovered
                      ? context.chessColors.hover
                      : context.chessColors.panel,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color:
                    _hovered
                        ? context.chessColors.accent.withValues(alpha: 0.45)
                        : context.chessColors.divider,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _CategoryMenu extends StatefulWidget {
  const _CategoryMenu({
    required this.tours,
    required this.labels,
    required this.selectedId,
    required this.onPick,
    required this.canCombine,
  });

  final List<TourModel> tours;

  /// Each category's name, by tour id ([tournamentCategoryLabels]).
  final Map<String, String> labels;
  final String selectedId;
  final ValueChanged<String> onPick;
  final bool canCombine;

  @override
  State<_CategoryMenu> createState() => _CategoryMenuState();
}

class _CategoryMenuState extends State<_CategoryMenu> {
  static const double _maxMenuHeight = 560;

  final ScrollController _scrollController = DesktopScrollController();
  GlobalKey _selectedRowKey = GlobalKey();
  String? _revealedSelectedId;

  @override
  void didUpdateWidget(covariant _CategoryMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId == widget.selectedId) return;
    _selectedRowKey = GlobalKey();
    _revealedSelectedId = null;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _revealSelectionAfterLayout() {
    if (_revealedSelectedId == widget.selectedId) return;
    _revealedSelectedId = widget.selectedId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final selectedContext = _selectedRowKey.currentContext;
      if (selectedContext == null) return;
      Scrollable.ensureVisible(
        selectedContext,
        alignment: 0.5,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _revealSelectionAfterLayout();
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = (_maxMenuHeight).clamp(180.0, viewportHeight - 32);

    return Container(
      width: 320,
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Text(
              'CATEGORY',
              style: TextStyle(
                color: context.chessColors.muted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
          ),
          Flexible(
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              child: ListView.builder(
                controller: _scrollController,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: widget.tours.length + (widget.canCombine ? 1 : 0),
                itemBuilder: (context, index) {
                  if (widget.canCombine && index == 0) {
                    return Padding(
                      key:
                          widget.selectedId == combinedTournamentCategoryId
                              ? _selectedRowKey
                              : null,
                      padding: const EdgeInsets.only(bottom: 6),
                      child: DesktopHeaderActionButton(
                        label: 'Combined · all ${widget.tours.length}',
                        icon: Icons.call_merge_rounded,
                        accented:
                            widget.selectedId == combinedTournamentCategoryId,
                        fillWidth: true,
                        onPress:
                            () => widget.onPick(combinedTournamentCategoryId),
                      ),
                    );
                  }
                  final model =
                      widget.tours[index - (widget.canCombine ? 1 : 0)];
                  final selected = model.tour.id == widget.selectedId;
                  return _CategoryRow(
                    key: selected ? _selectedRowKey : null,
                    model: model,
                    label: widget.labels[model.tour.id] ?? model.tour.name,
                    selected: selected,
                    onTap: () => widget.onPick(model.tour.id),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatefulWidget {
  const _CategoryRow({
    super.key,
    required this.model,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final TourModel model;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryRow> createState() => _CategoryRowState();
}

class _CategoryRowState extends State<_CategoryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tour = widget.model.tour;
    final selected = widget.selected;
    // `tour.info.location` is free-form ("Wijk aan Zee, Netherlands",
    // "Saint Louis, USA"). `CountryFlag.fromCountryCode` expects an ISO-2
    // code — passing raw location text rendered as a blank white rectangle.
    // Resolve to a real 2-letter code (or null when no match) and hide the
    // flag slot entirely on failure so the row looks deliberate.
    final flagCode = extractCountryFromLocation(tour.info.location);

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color:
                  selected
                      ? context.chessColors.accent.withValues(alpha: 0.14)
                      // Same-hue transparent rest, so the hover fade does
                      // not dip through translucent black.
                      : (_hovered
                          ? context.chessColors.hover
                          : context.chessColors.hover.withValues(alpha: 0)),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color:
                    selected
                        ? context.chessColors.accent.withValues(alpha: 0.45)
                        : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (tour.info.tc != null &&
                              tour.info.tc!.trim().isNotEmpty)
                            Flexible(
                              child: Text(
                                tour.info.tc!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.chessColors.muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (flagCode != null && flagCode.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: RasterCountryFlag(
                      flagCode,
                      width: 18,
                      height: 12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Each category's name in the switcher, by tour id.
Map<String, String> tournamentCategoryLabels(
  List<TourModel> tours, {
  String? eventName,
}) {
  final labels = distinctCategoryLabels([
    for (final model in tours) model.tour.name,
  ], eventName: eventName);
  return {
    for (final (index, model) in tours.indexed) model.tour.id: labels[index],
  };
}

/// The last part of a name is enough while every category has its own.
/// World Rapid & Blitz has "Women" three times and "Boards 1-30" twice, so
/// when any two would read the same, every category takes its whole title
/// ("Rapid | Women", "Blitz | Stage 1 | Women"), as in the event directory.
List<String> distinctCategoryLabels(List<String> names, {String? eventName}) {
  final short = [for (final name in names) tournamentCategoryLabel(name)];
  final distinct = {for (final label in short) label.toLowerCase()};
  if (distinct.length == short.length) return short;
  return combinedSwitcherLabels(
    names,
    groupName: _sharedEventName(names) ?? eventName,
  );
}

/// The opening every category's name shares. The event's page may spell its
/// title another way ("and" for "&"), so this comes before that title.
String? _sharedEventName(List<String> names) {
  for (final separator in const [' | ', '|', ': ', ' - ', ', ']) {
    for (final name in names) {
      final head = name.split(separator).first.trim();
      // "Chess Open (Bengbu, Anhui) 2026" does not end inside its brackets.
      if (head.isNotEmpty &&
          head.lastIndexOf('(') <= head.lastIndexOf(')') &&
          names.any((name) => name.contains(separator)) &&
          names.every(
            (name) => name.toLowerCase().startsWith(head.toLowerCase()),
          )) {
        return head;
      }
    }
  }
  return null;
}

/// The names in the event header's Section box: whole, without the event's
/// own name that every one of them opens with. A section the organizer calls
/// "Combined" keeps its whole name, since the app's own choice has that one.
/// [eventName] serves sections named without a separator ("4NCL Division 1").
List<String> eventSectionLabels(List<String> names, {String? eventName}) {
  final title = eventName?.trim().toLowerCase() ?? '';
  final event =
      _sharedEventName(names) ??
      (title.isNotEmpty &&
              names.every((name) => name.toLowerCase().startsWith('$title '))
          ? title
          : null);
  if (names.length < 2 || event == null) return names;
  final labels = combinedSwitcherLabels(names, groupName: event);
  bool taken(String label) =>
      label.toLowerCase() == kCombinedCategoryLabel.toLowerCase() ||
      labels.where((other) => other == label).length > 1;
  return [
    for (final (index, label) in labels.indexed)
      taken(label) ? names[index] : label,
  ];
}

/// Strip the parent broadcast title so the chip reads "Open" / "Women" /
/// "U18", not the full `Tournament | Open`. Mobile parses with regex on
/// `|` and `:` separators (see `category_dropdown.dart`).
String tournamentCategoryLabel(String tourName) {
  final name = tourName.trim();
  if (name.isEmpty) return 'Category';
  for (final sep in const [' | ', '|', ' : ', ' - ', ' — ']) {
    final idx = name.lastIndexOf(sep);
    if (idx > 0 && idx + sep.length < name.length) {
      return name.substring(idx + sep.length).trim();
    }
  }
  // Fallback: keep last whitespace-delimited token if it looks like a
  // category marker (Open, Women, U18, U21, A, B, …).
  final tokens = name.split(RegExp(r'\s+'));
  if (tokens.length > 1) {
    final last = tokens.last;
    final looksLikeCategory = RegExp(
      r'^(U\d+|[A-Z]|Open|Women|Men|Junior|Senior)$',
    ).hasMatch(last);
    if (looksLikeCategory) return last;
  }
  return name;
}
