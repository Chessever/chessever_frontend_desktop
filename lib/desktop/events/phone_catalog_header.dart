import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart'
    show eventBroadcastProvider;
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/widgets/keep_event_sections_current.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';

/// The directory's sections and the broadcast's coverage share one strip.
/// Keep the catalog destination when two sources supply the same tab.
List<PhoneEventTab> phoneCatalogTabs({
  required EventDetails details,
  required EventLocation location,
  required ValueChanged<EventLocation> navigate,
  bool? started,
  bool checkingPlayed = false,
  Widget Function(EventLocation location)? preview,
}) {
  final section = details.sectionFor(location);
  final games = details.sections.contains(EventSection.games);
  final active = details.activeTab(location, section, started: started);
  final labels = <String, String>{
    'about': 'About',
    'games': 'Games',
    'standings':
        (started ?? details.started)
            ? 'Standings'
            : checkingPlayed
            ? ''
            : 'Players',
    'players': 'Players',
    'bracket': 'Bracket',
    'results': 'Results',
    'schedule': 'Schedule',
    'board-prizes': 'Board Prizes',
    'news': 'News',
  };
  final destinations = {
    for (final item in details.sections)
      item.name: selectEventSection(location, item),
  };
  if (games) {
    for (final tab in details.navigationCoverage) {
      destinations.putIfAbsent(
        tab,
        () => eventCoverageLocation(
          location,
          tab,
          started: started ?? details.started,
        ),
      );
    }
  }
  return [
    for (final entry in labels.entries)
      if (details.showTab(entry.key))
        if (destinations[entry.key] case final destination?)
          PhoneEventTab(
            label: entry.value,
            selected: active == entry.key,
            open: () => navigate(destination),
            preview: preview == null ? null : (_) => preview(destination),
          ),
  ];
}

class PhoneCatalogHeader extends ConsumerWidget {
  const PhoneCatalogHeader({
    super.key,
    required this.tabId,
    required this.location,
    required this.details,
    required this.navigate,
    required this.tabs,
    required this.loading,
    required this.loadsEvent,
    required this.hero,
    this.controls,
    this.roundActions,
  });

  final String tabId;
  final EventLocation location;
  final EventDetails details;
  final ValueChanged<EventLocation> navigate;
  final List<PhoneEventTab> tabs;
  final bool loading;

  /// The Games pane is on screen, and names the tab's event by itself.
  final bool loadsEvent;
  final Widget hero;
  final Widget? controls;
  final Widget? roundActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = location.section ?? details.initialSection;
    final hasTours = const {
      EventSection.games,
      EventSection.players,
      EventSection.schedule,
      EventSection.results,
    }.contains(section);
    final canCombine = section == EventSection.games && details.canCombine;
    final selectedIndex = details.tours.indexWhere(
      (item) => item['id'] == details.tour,
    );
    // About tells one section of the event, so it is chosen here as well.
    final showTours =
        canCombine ||
        (hasTours || section == EventSection.about) && details.tours.length > 1;
    final tourName =
        selectedIndex < 0
            ? null
            : distinctCategoryLabels([
              for (final item in details.tours) item['title'] as String? ?? '',
            ], eventName: details.card.title)[selectedIndex];
    final link =
        Uri.https(
          'chessever.com',
        ).resolveUri(eventLocationUri(location)).toString();
    Future<void> copy() =>
        copyDesktopShareUrl(context, link, copiedLabel: 'Event link copied.');
    Future<void> share() async {
      final box = context.findRenderObject() as RenderBox?;
      try {
        await SharePlus.instance.share(
          ShareParams(
            text: link,
            sharePositionOrigin:
                box == null ? null : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      } catch (_) {
        if (context.mounted) await copy();
      }
    }

    // The tab still holds the event it showed last until the next one's games
    // load, and on About or Schedule it is never replaced. Star only the
    // event that owns the section on screen.
    final shownTour = details.tour;
    final held = ref.watch(tournamentForTabProvider(tabId));
    final home = ref.watch(
      homeEventSourceByTabProvider.select((sources) => sources[tabId]),
    );
    final heldTour = ref.watch(
      tournamentTourByTabIdProvider.select((tours) => tours[tabId]),
    );
    final heldIsShown =
        held != null &&
        shownTour != null &&
        (heldTour == (event: held.id, tour: shownTour) ||
            home != null &&
                home.tourId == shownTour &&
                home.groupId == held.id);
    // The Games pane loads the event itself. Elsewhere it is looked up,
    // unless the tab already holds it.
    final owner =
        heldIsShown || shownTour == null || loadsEvent
            ? null
            : ref.watch(eventBroadcastProvider(shownTour)).valueOrNull;
    final event =
        heldIsShown || owner != null && held?.id == owner.id
            ? held
            : owner == null
            ? null
            : GroupEventCardModel.fromGroupBroadcast(owner, const []);

    void selectTour(String id) {
      final combined = id.isEmpty;
      if (!combined) ref.read(sectionPicksProvider).save(id);
      navigate((
        slug: location.slug,
        section: section,
        edition: combined ? location.edition : details.edition,
        tour: combined ? location.tour : id,
        round: null,
        coverage: combined ? null : location.coverage,
        combined: combined,
      ));
    }

    return PhoneEventHeader(
      title: details.card.title,
      isLive: details.card.isLiveAmong(ref.watch(liveEventIdsProvider)),
      subtitle:
          location.combined
              ? 'Combined'
              : details.tours.length > 1 && tourName != null
              ? tourName
              : null,
      event: event,
      menuHeading: hero,
      tabs: tabs,
      controls: controls,
      loading: loading,
      actions: [
        if (roundActions != null) roundActions!,
        PhoneEventAction(
          label: 'Share event',
          icon: FIcons.share2,
          onPress: () => unawaited(share()),
        ),
        PhoneEventAction(
          label: 'Copy event link',
          icon: FIcons.link,
          onPress: () => unawaited(copy()),
        ),
      ],
      onChoicesOpen: () => lookForSectionsOnOpen(ref, details.tour),
      choices: [
        if (showTours)
          ..._choices(
            context,
            'Section',
            [
              if (canCombine) {'id': '', 'title': 'Combined'},
              ...details.tours,
            ],
            location.combined ? '' : details.tour,
            selectTour,
          ),
        if (hasTours && details.editions.isNotEmpty)
          ..._choices(
            context,
            'Edition',
            details.editions,
            details.edition,
            (id) => navigate((
              slug: location.slug,
              section: section,
              edition: id,
              tour: null,
              round: null,
              coverage: null,
              combined: false,
            )),
          ),
      ],
    );
  }

  List<Widget> _choices(
    BuildContext context,
    String name,
    List<Map<String, dynamic>> items,
    String? selected,
    ValueChanged<String> select,
  ) {
    final counts = <String, int>{};
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
        child: Text(
          name,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      for (final item in items)
        if (item case {'id': String id, 'title': String title})
          PhoneEventAction(
            label: switch (counts.update(
              title,
              (value) => value + 1,
              ifAbsent: () => 1,
            )) {
              1 => title,
              final count => '$title ($count)',
            },
            selected: id == selected,
            onPress: () => select(id),
          ),
    ];
  }
}
