import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/events/phone_event_layout.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_past_winners.dart';
import 'package:chessever/desktop/events/past_winners_source.dart';
import 'package:chessever/desktop/events/about/event_about_data.dart'
    show eventAboutProvider;
import 'package:chessever/desktop/events/about/event_about_page.dart';
import 'package:chessever/desktop/events/event_before_start.dart';
import 'package:chessever/desktop/events/event_board_timing.dart';
import 'package:chessever/desktop/events/event_detail_request.dart';
import 'package:chessever/desktop/events/event_month_filter.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/desktop/events/event_tint.dart';
import 'package:chessever/desktop/events/event_video_aside.dart';
import 'package:chessever/desktop/state/event_aside_state.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/desktop/events/event_news.dart';
import 'package:chessever/desktop/events/event_player_navigation.dart';
import 'package:chessever/desktop/events/event_reading.dart';
import 'package:chessever/desktop/events/event_directory_card.dart';
import 'package:chessever/desktop/events/event_globe.dart';
import 'package:chessever/desktop/shell/phone_scroll_actions.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/events/phone_catalog_header.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/panes/players_pane.dart'
    show ChesscomLeaderboard;
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart'
    show desktopWebPushNextLocationProvider;
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_feedback_transition.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/keep_event_sections_current.dart';
import 'package:chessever/desktop/widgets/game_cards_pending.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/desktop_underline_tab.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/scroll_edge_arrows.dart';
import 'package:chessever/desktop/events/event_copy_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/providers/event_favorite_players_provider.dart';
import 'package:chessever/providers/favorite_events_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:clock/clock.dart';

part 'event_directory.dart';

FBaseButtonStyle Function(FButtonStyle) _eventButtonStyle(
  BuildContext context, {
  bool selected = false,
  Color fill = Colors.transparent,
  Color border = Colors.transparent,
  double radius = 4,
}) => FButtonStyle.ghost(
  (style) => style.copyWith(
    tappableStyle:
        (tappable) => tappable.copyWith(
          motion:
              (_) =>
                  MediaQuery.disableAnimationsOf(context)
                      ? FTappableMotion.none
                      : const FTappableMotion(
                        bounceDownDuration: DesktopMotion.pressDuration,
                        bounceUpDuration: DesktopMotion.feedbackDuration,
                        bounceUpCurve: DesktopMotion.smoothOut,
                      ),
        ),
    decoration: FWidgetStateMap({
      WidgetState.hovered | WidgetState.focused: BoxDecoration(
        color:
            selected
                ? context.chessColors.accent.withValues(alpha: .13)
                : context.chessColors.panel,
        border: Border.all(
          color: context.chessColors.accent.withValues(alpha: .5),
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      WidgetState.any: BoxDecoration(
        color:
            selected ? context.chessColors.accent.withValues(alpha: .13) : fill,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(radius),
      ),
    }),
  ),
);

class DesktopEventTab extends StatelessWidget {
  const DesktopEventTab({
    super.key,
    required this.label,
    required this.onPress,
    this.selected = false,
  });
  final String label;
  final VoidCallback? onPress;
  final bool selected;
  @override
  Widget build(BuildContext context) => FButton.raw(
    selected: selected,
    style: _eventButtonStyle(context, selected: selected),
    onPress: onPress,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          // Font metrics stay fixed across selection so neighbours never
          // shift under the pointer. Only the label opacity changes.
          child: AnimatedOpacity(
            opacity: selected ? 1 : .75,
            duration:
                MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : DesktopMotion.feedbackDuration,
            curve: DesktopMotion.smoothOut,
            child:
                label.isEmpty
                    // As wide as "Standings", the name it most often gets.
                    ? const SizedBox(
                      width: 64,
                      child: Center(child: EventTabNamePending()),
                    )
                    : Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color:
                            selected
                                ? context.chessColors.active
                                : context.chessColors.foreground,
                      ),
                    ),
          ),
        ),
      ),
    ),
  );
}

DateTime? _eventUtcDate(String? value) {
  if (value == null) return null;
  final timestamp = value.contains('T') ? value : '${value}T00:00:00Z';
  return DateTime.tryParse(timestamp)?.toUtc();
}

String _eventDate(String? value) {
  final date = _eventUtcDate(value);
  return date == null ? value ?? '' : DateFormat.yMMMd('en_US').format(date);
}

TextStyle _eventMetaStyle(BuildContext context) =>
    TextStyle(fontSize: 12, height: 1.3, color: context.chessColors.secondary);

// A verified broadcast has its own overview, round list and standings.
// The website can enrich these with editorial content, sections and news.
class _BroadcastPreview {
  const _BroadcastPreview(
    this.tour,
    this.rounds,
    this.homeImage, {
    this.groupTours = const [],
    this.roundsKnown = true,
  });

  final Tour tour;
  final List<Round> rounds;

  /// False while the rounds are still being read. Their picker and the
  /// Standings tab hold their places until then.
  final bool roundsKnown;
  final String? homeImage;

  /// Every section of the tour's group, as the website lists them.
  final List<Tour> groupTours;
  String? get image => homeImage ?? tour.image;

  List<Map<String, dynamic>> entries(EventSection? section) {
    if (section == EventSection.about) {
      final facts = {
        'Tournament': tour.name,
        'Location': tour.info.location,
        'Format': tour.info.format,
        'Time control': tour.info.tc,
        if (rounds.isNotEmpty) 'Rounds': rounds.length.toString(),
      };
      return [
        for (final fact in facts.entries)
          if (fact.value?.trim().isNotEmpty == true)
            {'title': fact.key, 'description': fact.value},
      ];
    }
    return section == EventSection.schedule ? schedule(rounds) : const [];
  }

  /// The Schedule rows of [rounds], as the website's catalog lists them.
  static List<Map<String, dynamic>> schedule(List<Round> rounds) => [
    for (final round in rounds)
      {
        'group': 'schedule',
        'round': round.id,
        'cells': [
          if (round.startsAt?.toUtc().toIso8601String() case final stamp?) ...[
            stamp.substring(0, 10),
            '${stamp.substring(11, 16)} UTC',
          ] else ...[
            '',
            '',
          ],
          round.name,
        ],
      },
  ];

  /// [catalog], when given, is this event's own last catalog: its section
  /// list (hub and series entries included) is kept instead of the group's.
  EventDetails details(
    EventCardData card,
    EventLocation location, {
    bool withSections = true,
    EventDetails? catalog,
  }) => EventDetails.broadcastPreview(
    card: card,
    edition: location.edition,
    tour: tour.id,
    rounds: [
      for (final round in rounds)
        {'id': round.id, 'slug': round.slug, 'title': round.name},
    ],
    entries: entries(location.section),
    tours: !withSections ? const [] : catalog?.tours ?? sections,
    // The website offers Combined for every group of several sections.
    sectionCount: catalog?.sectionCount ?? groupTours.length,
    canCombine: withSections && (catalog?.canCombine ?? groupTours.length > 1),
    keepsStandings: !roundsKnown,
  );

  // The website lists the group's sections and puts the tour first when it
  // is missing from them. Draw the same picker before its catalog arrives.
  List<Map<String, dynamic>> get sections {
    // The website's order: sections before mirrors, then by rating.
    final members = [
      for (final item in groupTours)
        if (item.id.isNotEmpty && item.slug.isNotEmpty) item,
    ]..sort(
      (a, b) =>
          a.isMirror != b.isMirror
              ? (a.isMirror ? 1 : -1)
              : (b.avgElo ?? 0) != (a.avgElo ?? 0)
              ? (b.avgElo ?? 0).compareTo(a.avgElo ?? 0)
              : a.id.compareTo(b.id),
    );
    return [
          if (members.length > 1 && !members.any((item) => item.id == tour.id))
            tour,
          if (members.length > 1) ...members,
        ]
        .map((item) => {'id': item.id, 'slug': item.slug, 'title': item.name})
        .toList();
  }
}

// The server chooses the live section for this exact URL. A larger sibling
// rating or a different order in local storage must not change that choice.
bool _matchesDirectoryOpening(
  EventCardData card,
  String tourId,
  String groupId,
  List<Tour> members,
) {
  if (members.length != card.openingGroupSize) return false;
  final ids = <String>{};
  final slugs = <String>{};
  for (final member in members) {
    if (member.groupBroadcastId != groupId ||
        member.isMirror ||
        member.id.isEmpty ||
        member.slug.isEmpty ||
        !ids.add(member.id) ||
        !slugs.add(member.slug) ||
        (member.id == tourId) != (member.slug == card.slug)) {
      return false;
    }
  }
  return ids.contains(tourId);
}

class DesktopEventDetailPane extends HookConsumerWidget {
  const DesktopEventDetailPane({super.key, required this.tabId});
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retained =
        useRef<({EventDetailsRequest request, EventDetails details})?>(null);
    // The directory opens a bare URL. Its response already contains Games
    // when that is the default section. Keep the *same* provider subscribed
    // only across this tab's exact URL replacement, never across navigation.
    final gamesHandoff =
        useRef<({EventLocation target, EventDetailsRequest request})?>(null);
    final preview = ref.watch(
      eventPreviewByTabProvider.select((values) => values[tabId]),
    );
    final location = ref.watch(
      eventLocationByTabProvider.select((values) => values[tabId]),
    );
    final home = ref.watch(
      homeEventSourceByTabProvider.select((sources) => sources[tabId]),
    );
    final active = ref.watch(
      desktopTabsProvider.select((tabs) => tabs.activeId == tabId),
    );
    final opening = preview?.opening;
    final broadcast = useRef<_BroadcastPreview?>(null);
    // Only the initial, bare directory selection can use a timeline hint.
    // Keep the decision stable across rebuilds while its catalog is in flight.
    final directoryTour = useMemoized(() {
      if (!active ||
          preview == null ||
          preview.primaryTour != null ||
          opening != null ||
          location == null ||
          location.tour != null ||
          location.coverage != null ||
          location.combined) {
        return null;
      }
      final hint = preview.card.openingTourAt(DateTime.now());
      if (location.section == null && location.round == null) return hint;
      // An explicit round gets its own catalog request. Keep the board only
      // when the visitor just selected a known round on this loaded tour.
      final current = broadcast.value;
      if (hint != null &&
          current != null &&
          current.tour.id == hint &&
          location.section == EventSection.games &&
          location.round != null &&
          current.rounds.any((round) => round.id == location.round) &&
          ref.read(userSelectedRoundProvider) ==
              (id: location.round, userSelected: true)) {
        return hint;
      }
      return null;
    }, [preview, location, active]);
    if (opening != null || gamesHandoff.value?.target != location) {
      gamesHandoff.value = null;
    }

    // Share the requests already needed for the first board. Subscribe from
    // the first primary frame so an auto-disposed round list isn't read twice.
    _BroadcastPreview? readBroadcast(
      String groupId,
      String primary, {
      GroupBroadcast? loaded,
    }) {
      final group =
          loaded ?? ref.watch(eventBroadcastProvider(groupId)).valueOrNull;
      final tours = ref.watch(initialGroupToursProvider(groupId)).valueOrNull;
      final rounds = ref.watch(initialTourRoundsProvider(primary)).valueOrNull;
      final tour = tours?.where((item) => item.id == primary).firstOrNull;
      if (group?.id != groupId || tour == null) return null;
      return broadcast.value = _BroadcastPreview(
        tour,
        rounds ?? const [],
        preview?.card.image,
        roundsKnown: rounds != null,
        groupTours: [
          for (final item in tours!)
            if (item.groupBroadcastId == groupId) item,
        ],
      );
    }

    if (opening != null) {
      // Load the known group's independent records alongside both the primary
      // tour check and the website's lookup of the shareable address.
      if (active) {
        // Let the games loader prefer live boards even on a cold Home visit.
        // Do not wait for the stream before loading the schedule.
        ref.watch(liveRoundsIdProvider.future);
        final primary = preview!.primaryTour;
        if (primary == null) {
          ref.watch(eventBroadcastProvider(opening.groupId));
          final onlyTour =
              ref
                  .watch(initialGroupToursProvider(opening.groupId))
                  .valueOrNull
                  ?.singleOrNull;
          final hint =
              opening.tourHint ??
              (onlyTour?.groupBroadcastId == opening.groupId
                  ? onlyTour?.id
                  : null);
          if (hint != null && hint.isNotEmpty) {
            ref.watch(initialTourRoundsProvider(hint).future);
          }
        } else {
          ref.watch(gamesTourProvider(primary).notifier);
          final source = readBroadcast(opening.groupId, primary);
          if (source != null) {
            final EventLocation target = (
              slug: '',
              section: opening.section,
              edition: null,
              tour: primary,
              round: opening.round,
              coverage: null,
              combined: false,
            );
            return _EventPage(
              tabId: tabId,
              location: target,
              // The address is still being resolved; a section chosen now
              // could not be kept, so the Section picker waits for it.
              details: source.details(
                preview.card,
                target,
                withSections: false,
              ),
              broadcast: source,
              provisional: true,
              opening: opening,
            );
          }
        }
      }
      return _EventPreviewPane(
        card: preview!.card,
        loadingTabs: true,
        showGamesTab: true,
        content: const _EventsLoading(games: true),
      );
    }
    final visibleTour = location?.tour;
    if (active &&
        preview == null &&
        visibleTour != null &&
        location?.section == EventSection.games &&
        location?.coverage != 'board-prizes') {
      final group = ref.watch(eventBroadcastProvider(visibleTour)).valueOrNull;
      if (group != null) ref.watch(initialGroupToursProvider(group.id));
    }
    final phone = isCompactWebLayout(context);
    Widget notFound() {
      const message = _EventsMessage('Event not found.');
      return phone
          ? const _EventPreviewPane(card: null, content: message)
          : message;
    }

    if (location == null) return notFound();
    final request = gamesHandoff.value?.request ?? detailsForEvent(location);
    final detail = ref.watch(eventDetailsProvider(request));
    final catalog = detail.valueOrNull;
    final section = catalog?.sectionFor(location) ?? location.section;
    final tour = catalog == null ? location.tour : catalog.tour;
    // A group alone never identifies the default section. Load its current
    // membership alongside the catalog, even on older directory responses.
    final directory = preview != null && preview.primaryTour == null;
    final singleGroup =
        directory &&
                preview.card.slug == location.slug &&
                preview.card.edition == location.edition &&
                preview.card.state == 'live' &&
                (section == null || section == EventSection.games) &&
                location.coverage == null &&
                !location.combined
            ? preview.card.groupIds.singleOrNull
            : null;
    final members =
        active && singleGroup != null && singleGroup.isNotEmpty
            ? ref.watch(initialGroupToursProvider(singleGroup)).valueOrNull
            : null;
    // Unverified cards can prepare group metadata, never guess a section.
    if (members != null &&
        catalog == null &&
        detail.isLoading &&
        singleGroup != null &&
        members.any((item) => item.groupBroadcastId == singleGroup)) {
      ref.watch(eventBroadcastProvider(singleGroup));
      ref.watch(liveRoundsIdProvider.future);
      final onlyTour = members.singleOrNull;
      if (onlyTour != null && onlyTour.id.isNotEmpty) {
        ref.watch(initialTourRoundsProvider(onlyTour.id));
      }
    }
    String? verifiedGroup(String? selected) =>
        selected != null &&
                members != null &&
                members.any(
                  (item) =>
                      item.id == selected &&
                      item.groupBroadcastId == singleGroup,
                )
            ? singleGroup
            : null;

    // Start from the link while the catalog and group resolve. The Games pane
    // renders only the selected tour from the catalog and reuses this loader.
    if (active &&
        preview == null &&
        section == EventSection.games &&
        location.coverage == null &&
        !location.combined &&
        tour != null) {
      ref.watch(liveRoundsIdProvider.future);
      ref
          .watch(gamesTourProvider(tour).notifier)
          .prioritizeInitialRound(location.round);
    }
    final sameHome =
        home != null &&
        home.slug == location.slug &&
        home.edition == location.edition &&
        (location.tour == null || location.tour == home.tourId) &&
        preview?.card.slug == location.slug;
    final source =
        sameHome && broadcast.value?.tour.id == home.tourId
            ? broadcast.value
            : null;
    void retry() => ref.invalidate(eventDetailsProvider(request));

    // The broadcast is independent of the website catalog. A failed catalog
    // lookup must not tear down a game that is already on the screen.
    Widget pending(Widget content, {bool loading = false}) {
      // The Events list's own first page is held at the edge and usually
      // answers in about 0.1 s, long before this event's catalog. Its card
      // for this exact address is the website's own title, artwork and
      // dates, so the header is drawn once, as it will stay.
      // Kept on a failed catalog too, so the page drawn from it stays.
      final listed =
          active &&
                  (preview != null || location.tour != null) &&
                  location.edition == preview?.card.edition
              ? eventCardFromDirectory(ref, location)
              : null;
      final card = listed ?? preview?.card;
      final previous = retained.value;
      if (previous != null &&
          previous.details.card.slug == location.slug &&
          previous.request.edition == request.edition &&
          previous.request.tour == request.tour) {
        final last = previous.details;
        final local = source?.tour.id == last.tour ? source : null;
        final lastTour = last.tour;
        return _EventPage(
          tabId: tabId,
          location: location,
          details: last,
          directoryGroupId: verifiedGroup(last.tour),
          broadcast: local,
          provisional: true,
          pendingContent: content,
          pendingSchedule:
              active &&
                      location.section == EventSection.schedule &&
                      lastTour != null
                  ? _BroadcastPreview.schedule(
                    ref
                            .watch(initialTourRoundsProvider(lastTour))
                            .valueOrNull ??
                        const [],
                  )
                  : const [],
          retryRefresh: loading ? null : retry,
        );
      }
      // Another section of the event on screen. The page being left already
      // has the header, tabs and section list, so nothing is looked up first.
      final nextTour = location.tour;
      if (previous != null &&
          nextTour != null &&
          !location.combined &&
          previous.details.card.slug == location.slug &&
          previous.request.edition == request.edition &&
          previous.details.tours.any((item) => item['id'] == nextTour)) {
        final rounds =
            active
                ? ref.watch(initialTourRoundsProvider(nextTour)).valueOrNull
                : null;
        return _EventPage(
          tabId: tabId,
          location: location,
          details: EventDetails.onSection(
            previous.details,
            tour: nextTour,
            rounds: [
              for (final round in rounds ?? const <Round>[])
                {'id': round.id, 'slug': round.slug, 'title': round.name},
            ],
            keepsStandings: rounds == null && previous.details.hasStandings,
          ),
          provisional: true,
          pendingContent: content,
          pendingSchedule:
              location.section == EventSection.schedule
                  ? _BroadcastPreview.schedule(rounds ?? const [])
                  : const [],
          retryRefresh: loading ? null : retry,
        );
      }
      // A fresh server selection and the independent membership lookup must
      // agree. Render the normal Games pane, keeping the bare URL and its
      // original request until the catalog confirms (or corrects) the choice.
      if (directoryTour != null &&
          card != null &&
          singleGroup != null &&
          members != null &&
          _matchesDirectoryOpening(card, directoryTour, singleGroup, members)) {
        ref.watch(gamesTourProvider(directoryTour).notifier);
        final target = selectEventSection(location, EventSection.games);
        final current = readBroadcast(singleGroup, directoryTour);
        if (current != null) {
          return _EventPage(
            tabId: tabId,
            location: target,
            details: current.details(card, target),
            directoryGroupId: singleGroup,
            broadcast: current,
            provisional: true,
            retryRefresh: loading ? null : retry,
          );
        }
      }
      if (sameHome &&
          active &&
          (location.coverage == null || location.coverage == 'standings') &&
          !location.combined &&
          const {
            EventSection.games,
            EventSection.players,
            EventSection.about,
            EventSection.schedule,
          }.contains(location.section)) {
        final current = readBroadcast(home.groupId, home.tourId);
        if (current != null || location.section == EventSection.games) {
          return _EventPage(
            tabId: tabId,
            location: location,
            details:
                current?.details(card!, location) ??
                EventDetails.broadcastPreview(
                  card: card!,
                  edition: location.edition,
                  tour: home.tourId,
                  rounds: const [],
                  entries: const [],
                  keepsStandings: true,
                ),
            broadcast: current,
            provisional: true,
            retryRefresh: loading ? null : retry,
          );
        }
      }
      // A shared link names its tour. The broadcast records the Games pane
      // reads anyway also name the group's sections and rounds, so the full
      // header (Section and Round pickers included) need not wait for the
      // website's catalog either.
      final linkedTour = location.tour;
      // Switching sections keeps this event's own card (from the page just
      // shown) instead of blanking the header until the new catalog lands.
      final shown = previous?.details.card;
      final sameEvent =
          shown != null &&
          shown.slug == location.slug &&
          previous!.request.edition == location.edition;
      final early =
          sameEvent
              ? shown
              : listed ??
                  (preview?.card.slug == location.slug ? preview?.card : null);
      if (early != null &&
          active &&
          linkedTour != null &&
          location.coverage == null &&
          !location.combined &&
          // A series keeps its Edition picker only in the catalog.
          location.edition == null &&
          // A roster or standings link waits for the catalog to choose.
          const {
            EventSection.games,
            EventSection.about,
            EventSection.schedule,
          }.contains(location.section)) {
        final group = ref.watch(eventBroadcastProvider(linkedTour)).valueOrNull;
        final current =
            group == null
                ? null
                : readBroadcast(group.id, linkedTour, loaded: group);
        if (current != null) {
          return _EventPage(
            tabId: tabId,
            location: location,
            details: current.details(
              early,
              location,
              catalog: sameEvent ? previous.details : null,
            ),
            broadcast: current,
            provisional: true,
            retryRefresh: loading ? null : retry,
          );
        }
      }
      final currentCard = early;
      if (currentCard == null && !loading && !phone) return content;
      return _EventPreviewPane(
        card: currentCard,
        loadingTabs: loading,
        showGamesTab: location.section == EventSection.games,
        content: content,
      );
    }

    return detail.when(
      // Keep an already loaded broadcast in place during a refresh. On a
      // cold retry, replace the error immediately so it cannot be retried twice.
      skipLoadingOnRefresh: detail.hasValue,
      skipError: true,
      loading:
          () => pending(
            _EventDetailLoading(key: ValueKey(request), onRetry: retry),
            loading: true,
          ),
      error: (error, _) {
        if (directory) {
          ref
              .read(eventBoardTimingProvider)
              .detailFailed(tabId, timedOut: error is TimeoutException);
        }
        final gamesTour = location.tour ?? preview?.primaryTour;
        return pending(
          EventLoadFailure(
            onRetry: retry,
            onOpenGames:
                gamesTour == null || location.section == EventSection.games
                    ? null
                    : () => ref
                        .read(eventLocationByTabProvider.notifier)
                        .update(
                          (values) => {
                            ...values,
                            tabId: selectEventSection((
                              slug: location.slug,
                              section: location.section,
                              edition: location.edition,
                              tour: gamesTour,
                              round: location.round,
                              coverage: null,
                              combined: false,
                            ), EventSection.games),
                          },
                        ),
          ),
        );
      },
      data: (answer) {
        final details = answer?.withAddedSections(
          ref.watch(addedSectionsProvider(answer.tour)),
        );
        if (directory) {
          final timing = ref.read(eventBoardTimingProvider);
          if (details == null) {
            timing.detailFailed(tabId, timedOut: false);
          } else if (details.tour == null ||
              details.sectionFor(location) != EventSection.games) {
            timing.cancel(tabId);
          } else {
            timing.detailsReady(tabId);
          }
        }
        if (details == null) {
          gamesHandoff.value = null;
          retained.value = null;
          return notFound();
        }
        if (location.section == null &&
            location.coverage == null &&
            location.tour == null &&
            location.round == null &&
            !location.combined &&
            details.card.slug == location.slug &&
            details.initialSection == EventSection.games &&
            details.sections.contains(EventSection.games)) {
          gamesHandoff.value = (
            target: selectEventSection(location, EventSection.games),
            request: request,
          );
        }
        retained.value = (request: request, details: details);
        return _EventPage(
          tabId: tabId,
          location: location,
          details: details,
          detailRequest: request,
          directoryGroupId: verifiedGroup(details.tour),
          broadcast: source?.tour.id == details.tour ? source : null,
          retryRefresh: detail.hasError && !detail.isLoading ? retry : null,
        );
      },
    );
  }
}

class _EventPreviewPane extends ConsumerWidget {
  const _EventPreviewPane({
    required this.card,
    required this.content,
    this.loadingTabs = false,
    this.showGamesTab = false,
  });

  final EventCardData? card;
  final Widget content;
  final bool loadingTabs;
  final bool showGamesTab;

  /// An address alone says nothing, and most events have games.
  bool get _hasGames =>
      showGamesTab ||
      card == null ||
      card!.openingGroupSize != null ||
      card!.groupIds.isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ColoredBox(
    color: context.chessColors.background,
    child: FTheme(
      data: context.chessColors.forui,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCompactWebLayout(context))
            PhoneEventHeader(
              title: card?.title ?? 'Events',
              isLive:
                  card?.isLiveAmong(ref.watch(liveEventIdsProvider)) ?? false,
              loading: loadingTabs,
              tabs: [
                if (showGamesTab && loadingTabs)
                  PhoneEventTab(label: 'Games', selected: true, open: () {}),
              ],
            )
          else
            _EventHeaderFrame(
              image: card?.image,
              navigation:
                  loadingTabs
                      ? _EventTabsPending(
                        showGames: showGamesTab,
                        hasGames: _hasGames,
                      )
                      : null,
              holdsControls: loadingTabs && showGamesTab,
              banner: switch (card) {
                final event? => _EventBannerFor(card: event),
                null => const _EventBannerPending(),
              },
            ),
          Expanded(child: content),
        ],
      ),
    ),
  );
}

/// The top of an event page: the event in the light of its own picture, its
/// sections, then what the open section can be narrowed by. The page being
/// opened is drawn in the same frame, so nothing in it moves when the event
/// arrives.
class _EventHeaderFrame extends StatelessWidget {
  const _EventHeaderFrame({
    required this.banner,
    required this.navigation,
    this.navigationWidth = 0,
    this.image,
    this.streams,
    this.controls,
    this.holdsControls = false,
    this.aside,
  });

  /// A playing stream beside the page, which the controls leave room for.
  final CollapsingHeaderAside? aside;

  /// Space either side of the page. The rounds below use the same.
  static const double gutter = PageGrid.gutter;

  /// The tabs share their line with the event's stream list, so the line is as
  /// tall as that list.
  static const double tabsHeight = EventVideoRow.height;

  final Widget banner;
  final Widget? navigation;

  /// Room the tabs take, kept free of streams.
  final double navigationWidth;

  /// The picture the header takes its colour from.
  final String? image;

  /// The event's streams, given the room to leave at their left. They stand at
  /// the end of the tabs' line, where a list that arrives after the games
  /// moves nothing; an opened player takes the space under the line.
  final Widget Function(double leadingInset)? streams;
  final Widget? controls;

  /// Keeps the controls' line while they are still on their way.
  final bool holdsControls;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final line = Border(bottom: BorderSide(color: colors.divider));
    final aside = this.aside;
    final Widget? tail = switch (controls) {
      final controls? => LayoutBuilder(
        builder:
            (context, bounds) => Padding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                12,
                gutter + (aside?.roomFor(bounds.maxWidth) ?? 0),
                4,
              ),
              child: controls,
            ),
      ),
      null =>
        holdsControls
            ? const SizedBox(height: 12 + desktopToolbarControlHeight + 4)
            : null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _EventLight(
          image: image,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(gutter, 18, gutter, 10),
                child: banner,
              ),
              Stack(
                children: [
                  if (navigation != null)
                    Container(
                      height: tabsHeight,
                      decoration: BoxDecoration(border: line),
                    ),
                  if (streams case final streams?)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: gutter),
                      child: streams(navigationWidth),
                    ),
                  if (navigation case final navigation?)
                    Positioned(
                      left: gutter - DesktopUnderlineTab.padding,
                      top: 0,
                      height: tabsHeight,
                      right: streams == null ? gutter : null,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: 1,
                        child: ScrollEdgeArrows(
                          axis: Axis.horizontal,
                          shrinkWrap: true,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: navigation,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (aside != null)
          CollapsingHeaderTail(extent: aside.tail, child: tail)
        else if (tail != null)
          tail,
      ],
    );
  }
}

/// Lights [child] with the colour of the event's picture, from the corner the
/// picture stands in out into the page. A page whose picture has no colour, or
/// is still loading, keeps the plain background.
class _EventLight extends StatelessWidget {
  const _EventLight({required this.image, required this.child});

  final String? image;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: EventTintBuilder(
              url: image,
              width: _EventBanner.artworkWidth,
              builder: (context, tint) {
                final surface = tint?.surface(colors) ?? colors.background;
                final glow = tint?.glow(colors) ?? colors.background;
                return AnimatedOpacity(
                  opacity: tint == null ? 0 : 1,
                  duration:
                      MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : DesktopMotion.revealDuration,
                  curve: Curves.easeOut,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          surface,
                          Color.lerp(surface, colors.background, .55)!,
                        ],
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-.82, -.35),
                          radius: 2.6,
                          colors: [glow, glow.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// The event itself: its picture, its name and the facts a visitor checks
/// first.
class _EventBanner extends StatelessWidget {
  const _EventBanner({
    required this.title,
    required this.artwork,
    required this.facts,
    this.back,
    this.action,
  });

  /// The picture's width on a full page. It gives way on a narrow one.
  static const double artworkWidth = 256;

  final String title;
  final Widget Function(double width) artwork;
  final List<Widget> facts;

  /// The way back, over the name.
  final Widget? back;
  final Widget? action;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final picture =
          width >= 940
              ? artworkWidth
              : width >= 640
              ? 200.0
              : 136.0;
      final radius = BorderRadius.circular(10);
      return Row(
        children: [
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              // Holds the edge of a picture as dark, or as white, as the page.
              border: Border.all(
                color: context.chessColors.foreground.withValues(alpha: .1),
              ),
            ),
            child: ClipRRect(borderRadius: radius, child: artwork(picture)),
          ),
          SizedBox(width: width >= 640 ? 26 : 16),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (back != null || action != null)
                  Row(
                    children: [
                      if (back case final back?)
                        // The label, not its hover box, stands over the title.
                        Transform.translate(
                          offset: const Offset(-12, 0),
                          child: back,
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: action,
                        ),
                      ),
                    ],
                  ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: width >= 640 ? 32 : 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5,
                    height: 1.14,
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: facts,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One fact beside the event's name.
class _EventFact extends StatelessWidget {
  const _EventFact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = context.chessColors.secondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, height: 1.3, color: color),
          ),
        ),
      ],
    );
  }
}

/// "Dec 18–23, 2026": the event page names the year.
String _eventDateRange(String? start, String? end) {
  final from = _eventUtcDate(start);
  final to = _eventUtcDate(end);
  if (from == null && to == null) return start ?? end ?? '';
  return eventDatesLabel(from, to);
}

/// [_EventBanner] for an event the page knows.
class _EventBannerFor extends ConsumerWidget {
  const _EventBannerFor({
    required this.card,
    this.tourImage,
    this.isSeries = false,
    this.ticketUrl,
    this.link,
  });

  final EventCardData card;
  final String? tourImage;
  final bool isSeries;
  final String? ticketUrl;

  /// The page's address, once it has one.
  final Uri? link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = card.isLiveAmong(ref.watch(liveEventIdsProvider));
    final dates = isSeries ? '' : _eventDateRange(card.start, card.end);
    return _EventBanner(
      title: card.title,
      back: const _EventsBackLink(),
      action: switch (link) {
        final link? => EventCopyAction(link: link),
        null => null,
      },
      artwork:
          (width) => EventHeroArtwork(
            location: card.location,
            image: card.image,
            tourImage: tourImage,
            width: width,
            aspect: 2,
          ),
      facts: [
        if (live) const LiveIndicator.chip(fontSize: 12),
        if (dates.isNotEmpty)
          _EventFact(icon: Icons.calendar_today_outlined, text: dates),
        if (card.location case final venue? when venue.isNotEmpty)
          _EventFact(icon: Icons.place_outlined, text: venue),
        if (ticketUrl case final href?)
          DesktopEventTab(
            label: 'Official tickets',
            onPress: () => launchContentUrl(Uri.parse(href)),
          ),
      ],
    );
  }
}

class _EventsBackLink extends ConsumerWidget {
  const _EventsBackLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) => DesktopEventTab(
    label: '← Events',
    onPress: () => ref.read(desktopTabsProvider.notifier).open(TabKind.events),
  );
}

/// An event known only by its address, in the shape its header will take.
class _EventBannerPending extends StatelessWidget {
  const _EventBannerPending();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Skeletonizer(
      effect: ShimmerEffect(
        baseColor: context.chessColors.hover,
        highlightColor: context.chessColors.raised,
      ),
      child: _EventBanner(
        title: 'Name of the event',
        back: const Skeleton.keep(child: _EventsBackLink()),
        artwork: (width) => Bone(width: width, height: width / 2),
        facts: const [
          _EventFact(
            icon: Icons.calendar_today_outlined,
            text: 'Dec 18 – 23, 2026',
          ),
          _EventFact(icon: Icons.place_outlined, text: 'City, Country'),
        ],
      ),
    ),
  );
}

class _EventTabsPending extends StatelessWidget {
  const _EventTabsPending({this.showGames = true, this.hasGames = true});

  final bool showGames;
  final bool hasGames;

  @override
  Widget build(BuildContext context) =>
      hasGames
          // The tabs an event with games opens with, under their own names.
          ? Semantics(
            key: const ValueKey('event-tabs-shimmer'),
            label: 'Loading event tabs',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _EventSectionTab(label: 'About'),
                _EventSectionTab(label: 'Games', selected: showGames),
                const _EventSectionTab(label: ''),
                const _EventSectionTab(label: 'Schedule'),
              ],
            ),
          )
          : _bones(context);

  Widget _bones(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (showGames) const _EventSectionTab(label: 'Games', selected: true),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DesktopUnderlineTab.padding,
        ),
        child: Semantics(
          label: 'Loading event tabs',
          child: Skeletonizer(
            key: const ValueKey('event-tabs-shimmer'),
            effect: ShimmerEffect(
              baseColor: context.chessColors.hover,
              highlightColor: context.chessColors.raised,
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 24,
              children: [
                Bone(width: 42, height: 14, uniRadius: 4),
                Bone(width: 48, height: 14, uniRadius: 4),
                Bone(width: 70, height: 14, uniRadius: 4),
                Bone(width: 64, height: 14, uniRadius: 4),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// One of the event's sections. Without a name yet, it holds the room of
/// "Standings", the name it most often gets.
class _EventSectionTab extends StatelessWidget {
  const _EventSectionTab({
    required this.label,
    this.selected = false,
    this.onPress,
  });

  static const height = _EventHeaderFrame.tabsHeight;

  final String label;
  final bool selected;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => DesktopUnderlineTab(
    label: label,
    selected: selected,
    onPress: onPress,
    height: height,
    child:
        label.isEmpty
            ? const SizedBox(
              width: 70,
              child: Center(child: EventTabNamePending()),
            )
            : null,
  );
}

TournamentDetailSegment _coverageSegment(EventLocation location) =>
    switch (location.coverage) {
      'standings' ||
      'players' ||
      'board-prizes' => TournamentDetailSegment.standings,
      'bracket' => TournamentDetailSegment.bracket,
      'about' => TournamentDetailSegment.about,
      _ => TournamentDetailSegment.games,
    };

class _EventPage extends HookConsumerWidget {
  const _EventPage({
    required this.tabId,
    required this.location,
    required this.details,
    this.detailRequest,
    this.pendingContent,
    this.pendingSchedule = const [],
    this.opening,
    this.provisional = false,
    this.broadcast,
    this.directoryGroupId,
    this.retryRefresh,
  });

  final String tabId;
  final EventLocation location;
  final EventDetails details;
  final EventDetailsRequest? detailRequest;
  final Widget? pendingContent;

  /// Schedule rows from the rounds already loaded, shown while (or when) the
  /// website's own answer is missing.
  final List<Map<String, dynamic>> pendingSchedule;
  final HomeEventOpening? opening;
  final bool provisional;
  final _BroadcastPreview? broadcast;
  final String? directoryGroupId;
  final VoidCallback? retryRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edition = details.edition;
    final tour = details.tour;
    // A live event vouches for its Standings tab, but not in a section that
    // has no rounds. Ask before the tabs are named.
    if (tour != null &&
        details.card.state == 'live' &&
        details.rounds.isEmpty &&
        !details.keepsStandings &&
        !details.standingsKnown) {
      final rounds = ref.watch(initialTourRoundsProvider(tour)).valueOrNull;
      if (rounds != null) details.noteRounds(any: rounds.isNotEmpty);
    }
    final section = details.sectionFor(location);
    final card = details.card;
    final isGames = section == EventSection.games;
    // Ask from the first frame whether this tour has been played. The Home
    // card, the Events list and the catalog can disagree about an event
    // between rounds, so until that answer is in, a tour that looked started
    // stays started, and one that did not has no name for its tab yet.
    final checkingPlayed =
        details.hasStandings &&
        tour != null &&
        ref.watch(eventTourPlayedProvider(tour)).isLoading;
    final startedTours = useRef(<String>{});
    final started =
        ref.watch(eventStandingsReadyProvider(details)) ||
        (provisional || checkingPlayed) &&
            details.hasStandings &&
            (startedTours.value.contains(tour) ||
                // Until this section's rounds are known, the tab keeps the
                // name it had on the section just left.
                details.keepsStandings && startedTours.value.isNotEmpty);
    // While that is being asked, an event some days in already offers its
    // roster, which would push the page's text down if it came later.
    final offersRoster =
        started ||
        checkingPlayed && eventBegunBefore(details.card, DateTime.now());
    if (started && tour != null && !details.keepsStandings) {
      startedTours.value.add(tour);
    }
    final waitingForTour =
        !details.hasStandings &&
        !provisional &&
        pendingContent == null &&
        card.state != 'past' &&
        details.sections.contains(EventSection.players) &&
        ref.watch(desktopTabsProvider.select((tabs) => tabs.activeId == tabId));
    useEffect(() {
      // A roster may be published before a tour is linked. Only refresh the
      // active event while waiting for its first broadcast.
      if (!waitingForTour) return null;
      final request = detailRequest ?? detailsForEvent(location);
      final timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!ref.read(eventDetailsProvider(request)).isLoading) {
          ref.invalidate(eventDetailsProvider(request));
        }
      });
      return timer.cancel;
    }, [waitingForTour, location, detailRequest]);
    final participantPage =
        section == EventSection.players &&
        details.hasStandings &&
        !location.isPlayerList;
    final awaitingStandings =
        location.coverage == 'standings' && !started && !details.started;
    final showStandings =
        !awaitingStandings &&
        participantPage &&
        (started || !details.sections.contains(EventSection.players));
    final canSelectCombined = isGames && details.canCombine;
    final coverageTabs = details.navigationCoverage;
    final visibleSections = [
      for (final item in details.sections)
        if (details.showTab(item.name)) item,
    ];
    final selectedTab = details.activeTab(location, section, started: started);
    const combinedOption = '';
    final normalized =
        provisional || pendingContent != null
            ? location
            : (
              slug: card.slug,
              section: isGames || location.section != null ? section : null,
              edition: location.edition == null ? null : edition,
              tour: location.tour == null ? null : tour,
              round:
                  (isGames || participantPage) && location.round != null
                      ? (details.rounds
                              .where(
                                (round) =>
                                    round['id'] == location.round ||
                                    round['slug'] == location.round,
                              )
                              .firstOrNull?['id']
                          as String?)
                      : null,
              coverage:
                  location.isPlayerList
                      ? location.coverage
                      : awaitingStandings || participantPage && started
                      ? 'standings'
                      : isGames &&
                          details.navigationCoverage.contains(location.coverage)
                      ? location.coverage
                      : null,
              combined: isGames && location.combined && details.canCombine,
            );

    void navigate(EventLocation next) {
      if (next.section != location.section ||
          next.coverage != location.coverage) {
        WebEvent.sectionSelect.track(WebPlacement.event);
      }
      if (next.round != null && next.round != location.round) {
        WebEvent.roundSelect.track(WebPlacement.event);
      }
      if (opening case final pending?) {
        // Keep the origin in browser history until we have a real URL.
        final section = next.section ?? EventSection.games;
        if (next.round == pending.round && section == pending.section) return;
        final preview = ref.read(eventPreviewByTabProvider)[tabId];
        if (preview == null || preview.opening != pending) return;
        ref
            .read(eventPreviewByTabProvider.notifier)
            .update(
              (values) => {
                ...values,
                tabId: (
                  card: preview.card,
                  primaryTour: preview.primaryTour,
                  opening: (
                    from: pending.from,
                    groupId: pending.groupId,
                    tourHint: pending.tourHint,
                    section: section,
                    round: next.round,
                  ),
                ),
              },
            );
        return;
      }
      if (opensAnotherEdition(location, next, shown: edition)) {
        ref.read(desktopWebPushNextLocationProvider.notifier).state = true;
      }
      ref
          .read(eventLocationByTabProvider.notifier)
          .update((values) => {...values, tabId: next});
    }

    useEffect(() {
      if (provisional || pendingContent != null) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted ||
            ref.read(eventLocationByTabProvider)[tabId] != location) {
          return;
        }
        ref.read(desktopTabsProvider.notifier).rename(tabId, title: card.title);
        if (normalized != location) {
          ref.read(eventCanonicalizationProvider.notifier).state = (
            tabId: tabId,
            from: eventLocationUri(location).toString(),
            to: eventLocationUri(normalized).toString(),
          );
          navigate(normalized);
        }
      });
      return null;
    }, [location, normalized, card.title, pendingContent != null, provisional]);

    final phone = isCompactWebLayout(context);
    Widget? pastWinners(EventDetails data, EventLocation target) {
      if ((target.section ?? data.initialSection) != EventSection.about) {
        return null;
      }
      final event = data.card;
      final query = pastWinnersQuery(event);
      final asked = ref.watch(pastWinnersProvider(query));
      if (asked.isLoading && !asked.hasValue) {
        return const EventPastWinnersPending();
      }
      final winners = watchPastWinners(
        ref,
        query: query,
        sections: data.tours.map((tour) => tour['title']).whereType<String>(),
        section:
            data.tours
                    .where((item) => item['id'] == data.tour)
                    .firstOrNull?['title']
                as String?,
        start: DateTime.tryParse(event.start ?? event.startsAt ?? ''),
        end: DateTime.tryParse(event.end ?? ''),
        finished: event.state == 'past',
      );
      if (winners == null) return null;
      return EventPastWinners(
        key: ValueKey(('past-winners', event.slug, data.edition)),
        history: winners.history,
        section: winners.section,
      );
    }

    // Asked beside About's own content, and only when About is open.
    if (section == EventSection.about && !provisional) {
      ref.listen(pastWinnersProvider(pastWinnersQuery(card)), (_, _) {});
    }
    // The choice between the sections of the event. Two groups can share one
    // page address, so it goes by the tour.
    Widget sectionOption({
      bool combine = false,
      double width = _EventOption.defaultWidth,
    }) => _EventOption(
      label: 'Section',
      width: width,
      items: [
        if (combine) {'id': combinedOption, 'title': 'Combined'},
        // Whole names all open with the event's own, and
        // the field shows only its first letters.
        for (final (index, label)
            in eventSectionLabels([
              for (final item in details.tours) item['title'] as String? ?? '',
            ], eventName: card.title).indexed)
          {'id': details.tours[index]['id'], 'title': label},
      ],
      selection: combine && normalized.combined ? combinedOption : tour,
      onOpen: () => lookForSectionsOnOpen(ref, tour),
      onChange: (id) {
        final combined = id == combinedOption;
        if (!combined) ref.read(sectionPicksProvider).save(id);
        navigate((
          slug: card.slug,
          section: section,
          edition: combined ? normalized.edition : edition,
          tour: combined ? normalized.tour : id,
          round: null,
          coverage: combined ? null : normalized.coverage,
          combined: combined,
        ));
      },
    );
    // Over the words of About: the event itself, drawn from its broadcast.
    Widget Function(Widget? otherwise)? picture(
      EventDetails data,
      EventLocation target,
    ) {
      final shown = data.tour;
      if (shown == null ||
          target.coverage != null ||
          (target.section ?? data.initialSection) != EventSection.about ||
          // Nothing is drawn of teams: the page stands as before, at once.
          data.entries.any(
            (entry) =>
                entry['title'] == 'Format' &&
                RegExp(
                  r'\bteams?\b',
                  caseSensitive: false,
                ).hasMatch('${entry['description'] ?? ''}'),
          )) {
        return null;
      }
      return (otherwise) => _EventPicture(
        tabId: tabId,
        groupId: opening?.groupId ?? directoryGroupId,
        tour: shown,
        // Beside the headline there is room for the whole name. A phone's
        // header has the choice already.
        picker:
            data.tours.length > 1 && !phone ? sectionOption(width: 280) : null,
        onStandings:
            started && data.hasStandings
                ? () => navigate(
                  eventCoverageLocation(target, 'standings', started: true),
                )
                : null,
        onGames:
            data.sections.contains(EventSection.games)
                ? (round) => navigate((
                  slug: data.card.slug,
                  section: EventSection.games,
                  edition: data.edition,
                  tour: shown,
                  round: round,
                  coverage: null,
                  combined: false,
                ))
                : null,
        onBracket:
            data.navigationCoverage.contains('bracket')
                ? () => navigate(eventCoverageLocation(target, 'bracket'))
                : null,
        otherwise: otherwise,
      );
    }

    Widget directoryContent(EventDetails data, EventLocation target) =>
        target.coverage == 'board-prizes'
            ? _EventBoardPrizes(snapshot: data.boardPrizes)
            : (target.section ?? data.initialSection) == EventSection.news
            ? EventNewsView(
              entries: data.entries,
              partnerUnavailable: data.partnerNewsUnavailable,
              onRetry:
                  () => ref.invalidate(
                    eventDetailsProvider(detailsForEvent(location)),
                  ),
            )
            : target.section == EventSection.players && data.players != null
            ? EventPlayerNavigation(
              key: PageStorageKey((
                tabId,
                data.card.slug,
                data.edition,
                data.tour,
                'roster',
              )),
              tabId: tabId,
              event: data,
            )
            : _EventEntries(
              // The page of an event under way never asks for its plan. The
              // website can call one upcoming between two rounds, so its
              // start and its played games are asked too.
              plannedTour:
                  data.card.state == 'upcoming' &&
                          !started &&
                          !data.coverage.contains('standings') &&
                          mayStillStart(
                            data.card.startsAt ?? data.card.start,
                          ) &&
                          const {
                            EventSection.about,
                            EventSection.schedule,
                          }.contains(target.section ?? data.initialSection)
                      ? data.tour
                      : null,
              picture: picture(data, target),
              pictured:
                  data.tour == null
                      ? null
                      : (
                        group: opening?.groupId ?? directoryGroupId,
                        tour: data.tour!,
                      ),
              pastWinners: pastWinners(data, target),
              related: [
                if ((target.section ?? data.initialSection) ==
                        EventSection.about &&
                    data.sections.contains(EventSection.players) &&
                    !data.showTab('players') &&
                    data.hasPlayerRoster &&
                    offersRoster)
                  DesktopEventTab(
                    label: 'View roster',
                    onPress:
                        () => navigate(eventCoverageLocation(target, 'roster')),
                  ),
              ],
              entries: data.entriesFor(target.section ?? data.initialSection),
              section: target.section ?? data.initialSection,
              nextEditionLabel: data.nextEditionLabel,
              nextEditionHref: data.nextEditionHref,
              latestSeriesWinner: data.latestSeriesWinner,
              selectedEditionLabel: data.selectedEditionLabel,
              onRound:
                  (round) => navigate((
                    slug: data.card.slug,
                    section: EventSection.games,
                    edition: data.edition,
                    tour: data.tour,
                    round: round,
                    coverage: null,
                    combined: false,
                  )),
            );

    Widget preview(EventLocation target) => Consumer(
      builder: (context, ref, _) {
        // Share the request with the destination so a swipe hands off to
        // an already loading or ready page, without changing the URL.
        final data =
            target.slug.isEmpty
                ? null
                : ref
                    .watch(eventDetailsProvider(detailsForEvent(target)))
                    .valueOrNull;
        final standings =
            target.section == EventSection.players &&
            !target.isPlayerList &&
            details.hasStandings &&
            (started || !details.sections.contains(EventSection.players));
        if (standings ||
            target.section == EventSection.games &&
                target.coverage != 'board-prizes') {
          return PhoneBroadcastPreview(
            tabId: tabId,
            segment:
                standings
                    ? TournamentDetailSegment.standings
                    : _coverageSegment(target),
            tourId: data?.tour ?? target.tour ?? tour,
            roundId: target.round,
          );
        }
        if (data == null && broadcast != null) {
          final early = broadcast!.details(details.card, target);
          if (early.entries.isNotEmpty) return directoryContent(early, target);
        }
        return data == null
            ? const _EventsLoading()
            : directoryContent(data, target);
      },
    );
    final tabs =
        phone
            ? phoneCatalogTabs(
              details: details,
              location: normalized,
              navigate: navigate,
              preview: preview,
              started: started,
              checkingPlayed: checkingPlayed,
            )
            : const <PhoneEventTab>[];
    // While a section request is pending, use only data known to belong
    // to this section. Never paint the previous section's entries in it.
    final panelReady =
        !awaitingStandings &&
        normalized.coverage != 'board-prizes' &&
        (isGames || showStandings) &&
        tour != null;
    final reusePanel =
        provisional &&
        !normalized.combined &&
        (normalized.section == EventSection.games ||
            (normalized.section == EventSection.players && showStandings));
    final showsPanel = panelReady && (pendingContent == null || reusePanel);
    // The same Round picker in the full header and in the bar it folds into.
    final roundOption =
        (isGames || showStandings) &&
                (details.rounds.isNotEmpty || details.keepsStandings) &&
                !normalized.combined
            ? _EventOption(
              label: 'Round',
              items: [
                {'id': '', 'title': 'All rounds'},
                ...details.rounds,
              ],
              selection: normalized.round ?? '',
              onChange:
                  (round) => navigate((
                    slug: card.slug,
                    section: section,
                    edition: normalized.edition,
                    tour: normalized.tour,
                    round: round.isEmpty ? null : round,
                    coverage: normalized.coverage,
                    combined: false,
                  )),
            )
            : null;
    final sectionTabs = [
      for (final item in visibleSections) ...[
        (
          label: item.label,
          selected: selectedTab == item.name,
          open: () => navigate(selectEventSection(normalized, item)),
        ),
        if (item == EventSection.games)
          for (final tab in coverageTabs)
            if (details.showTab(tab) &&
                !details.sections.any((s) => s.name == tab))
              (
                label:
                    tab == 'standings' && !started
                        ? (checkingPlayed ? '' : 'Players')
                        : tab == 'board-prizes'
                        ? 'Board Prizes'
                        : _capitalized(tab),
                selected: selectedTab == tab,
                open:
                    () => navigate(
                      eventCoverageLocation(normalized, tab, started: started),
                    ),
              ),
      ],
    ];
    Widget sectionNavigation() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final tab in sectionTabs)
          _EventSectionTab(
            label: tab.label,
            selected: tab.selected,
            onPress: tab.open,
          ),
      ],
    );
    // Folds into a one-line bar (title, tabs, round, search) while the page
    // scrolls, as Home's Discovery grid folds into its toolbar.
    Widget desktopHeader(
      Widget? gamesControls,
      Widget? search,
      Widget? roundActions,
      Widget Function(double leadingInset)? streams,
      CollapsingHeaderAside? aside,
    ) {
      final selectors = [
        if (details.editions.isNotEmpty &&
            const {
              EventSection.games,
              EventSection.players,
              EventSection.results,
              EventSection.schedule,
            }.contains(section))
          _EventOption(
            label: 'Edition',
            items: details.editions,
            selection: edition,
            onChange:
                (id) => navigate((
                  slug: card.slug,
                  section: section,
                  edition: id,
                  tour: null,
                  round: null,
                  coverage: null,
                  combined: false,
                )),
          ),
        if (canSelectCombined ||
            (details.tours.length > 1 &&
                const {
                  EventSection.games,
                  EventSection.players,
                  EventSection.results,
                  EventSection.schedule,
                }.contains(section)))
          sectionOption(combine: canSelectCombined),
        if (roundOption != null) roundOption,
      ];
      final hasControls =
          selectors.isNotEmpty ||
          search != null ||
          roundActions != null ||
          gamesControls != null;
      return CollapsibleHeader(
        collapsed: _EventCollapsedBar(
          card: card,
          tourImage: broadcast?.image,
          navigation: sectionNavigation(),
          round: roundOption,
          search: search is DesktopSearchField ? search : null,
        ),
        aside: aside,
        expanded: _EventHeaderFrame(
          image: card.image ?? broadcast?.image,
          navigation: sectionNavigation(),
          navigationWidth: DesktopUnderlineTab.widthOf(context, [
            for (final tab in sectionTabs)
              tab.label.isEmpty ? 'Standings' : tab.label,
          ]),
          streams: streams,
          aside: aside,
          holdsControls: isGames && !normalized.combined,
          controls:
              hasControls
                  ? _EventControls(
                    selectors: selectors,
                    search: search,
                    roundActions: roundActions,
                    gamesControls: gamesControls,
                  )
                  : null,
          banner: _EventBannerFor(
            card: card,
            tourImage: broadcast?.image,
            isSeries: details.isSeries,
            ticketUrl: details.ticketUrl,
            link:
                opening == null
                    ? Uri.https(
                      'chessever.com',
                    ).resolveUri(eventLocationUri(normalized))
                    : null,
          ),
        ),
      );
    }

    Widget eventHeader(
      Widget? controls,
      Widget? search,
      Widget? roundActions,
      Widget Function(double leadingInset)? streams,
      CollapsingHeaderAside? aside,
    ) {
      if (!phone) {
        return desktopHeader(controls, search, roundActions, streams, aside);
      }
      if (opening != null) {
        return PhoneEventHeader(
          title: card.title,
          isLive: card.isLiveAmong(ref.watch(liveEventIdsProvider)),
          tabs: tabs,
          controls: controls,
          actions: [if (roundActions != null) roundActions],
        );
      }
      return PhoneCatalogHeader(
        tabId: tabId,
        location: normalized,
        details: details,
        navigate: navigate,
        tabs: tabs,
        loading: false,
        loadsEvent: showsPanel,
        hero: _EventHero(
          card: card,
          tourImage: broadcast?.image,
          isSeries: details.isSeries,
          ticketUrl: details.ticketUrl,
        ),
        controls: controls,
        roundActions: roundActions,
      );
    }

    Widget buildHeader(
      Widget? controls,
      Widget? search,
      Widget? roundActions, {
      Widget Function(double leadingInset)? streams,
      CollapsingHeaderAside? aside,
      bool showNotice = true,
    }) => CollapsibleHeader.map(
      eventHeader(controls, search, roundActions, streams, aside),
      (header) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (retryRefresh case final retry? when showNotice)
            _EventRefreshNotice(onRetry: retry),
        ],
      ),
    );

    final Widget body;
    if (showsPanel) {
      body = _EventGames(
        tabId: tabId,
        openingGroupId: opening?.groupId,
        directoryGroupId: directoryGroupId,
        tour: tour,
        offersStandings: started && details.hasStandings,
        location: showStandings ? standingsPanel(normalized) : normalized,
        buildHeader: buildHeader,
        onRound:
            (id) => navigate((
              slug: card.slug,
              section: section,
              edition: edition,
              tour: normalized.tour,
              round: id,
              coverage: normalized.coverage,
              combined: normalized.combined,
            )),
      );
    } else {
      Widget content() {
        if (pendingContent == null) {
          if (awaitingStandings) {
            return const _EventsMessage(
              'Standings will be available after the event starts.',
              icon: Icons.schedule_rounded,
            );
          }
          return directoryContent(details, normalized);
        }
        if (provisional &&
            broadcast != null &&
            (section == EventSection.schedule ||
                section == EventSection.about)) {
          final early = broadcast!.details(card, normalized);
          if (early.entries.isNotEmpty) {
            return directoryContent(early, normalized);
          }
        }
        // Another section of the event on screen: its picture needs only the
        // broadcast, and the words follow.
        if (section == EventSection.about &&
            tour != null &&
            details.tours.any((item) => item['id'] == tour)) {
          return directoryContent(
            EventDetails.onSection(
              details,
              tour: tour,
              rounds: details.rounds,
              entries: details.tour == tour ? details.entries : const [],
            ),
            normalized,
          );
        }
        if (section == EventSection.schedule &&
            pendingSchedule.isNotEmpty &&
            tour != null) {
          return directoryContent(
            EventDetails.onSection(
              details,
              tour: tour,
              rounds: details.rounds,
              entries: pendingSchedule,
            ),
            normalized,
          );
        }
        return pendingContent!;
      }

      final child = content();
      body = CollapsingHeaderLayout.wrap(
        phone: phone,
        // A new section starts with its header open.
        resetKey: (normalized.section, normalized.coverage),
        header: buildHeader(
          null,
          null,
          null,
          showNotice: child != pendingContent,
        ),
        body: phone ? PhoneEventBody(child: child) : child,
      );
    }
    return ColoredBox(
      color: context.chessColors.background,
      child: FTheme(
        data: context.chessColors.forui,
        child: phone ? PhoneEventSwipe(tabs: tabs, child: body) : body,
      ),
    );
  }
}

/// The event under a phone's toolbar.
class _EventHero extends ConsumerWidget {
  const _EventHero({
    required this.card,
    this.tourImage,
    this.isSeries = false,
    this.ticketUrl,
  });

  final EventCardData card;
  final String? tourImage;
  final bool isSeries;
  final String? ticketUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = card.isLiveAmong(ref.watch(liveEventIdsProvider));
    final heroDates = [
      _eventDate(card.start ?? card.end),
      if (card.start != null &&
          card.end != null &&
          card.start!.split('T').first != card.end!.split('T').first)
        _eventDate(card.end),
    ].join(' – ');
    return DesktopEventHero(
      title: card.title,
      artwork:
          (width) => EventHeroArtwork(
            location: card.location,
            image: card.image,
            tourImage: tourImage,
            width: width,
          ),
      details: [
        if (!isSeries && heroDates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              heroDates,
              style: TextStyle(
                fontSize: 14,
                color: context.chessColors.secondary,
              ),
            ),
          ),
        if (card.location case final venue? when venue.isNotEmpty)
          Text(
            venue,
            style: TextStyle(
              fontSize: 14,
              color: context.chessColors.secondary,
            ),
          ),
        if (ticketUrl case final href?)
          DesktopEventTab(
            label: 'Official tickets',
            onPress: () => launchContentUrl(Uri.parse(href)),
          ),
        if (live)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LiveIndicator.chip(),
          ),
      ],
    );
  }
}

/// A page's identity and adaptive controls: Repertoire, and an event on a
/// phone.
class DesktopEventHero extends StatelessWidget {
  const DesktopEventHero({
    super.key,
    required this.title,
    required this.artwork,
    required this.details,
    this.search,
    this.gamesControls,
    this.titleMaxLines,
    this.artworkMaxWidth,
  });

  final String title;
  final Widget Function(double width) artwork;

  /// Allow a strip of saved boards to use some of the free title space.
  final double? artworkMaxWidth;
  final List<Widget> details;
  final Widget? search;
  final Widget? gamesControls;
  final int? titleMaxLines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 940;
        final padding = compact ? 12.0 : 20.0;
        final width = bounds.maxWidth - padding * 2;
        final imageWidth =
            artworkMaxWidth == null
                ? (compact ? 96.0 : 176.0)
                : math.min(artworkMaxWidth!, width * .43);
        final inline = width >= 900;
        // Reserve space for the artwork and a readable title. The controls
        // can wrap into two rows inside the existing artwork height.
        final controlsWidth = inline ? width - 495 : width;
        final hasControls = search != null || gamesControls != null;
        final controls = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: controlsWidth),
          child: Wrap(
            alignment: inline ? WrapAlignment.end : WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (search case final search?)
                SizedBox(width: 216, child: search),
              if (gamesControls != null) gamesControls!,
            ],
          ),
        );
        final identity = Row(
          children: [
            artwork(imageWidth),
            SizedBox(width: compact ? 12 : 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow:
                        titleMaxLines == null ? null : TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: compact ? 20 : 30,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  ...details,
                ],
              ),
            ),
            if (inline && hasControls) controls,
          ],
        );
        return Padding(
          padding: EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity,
              if (!inline && hasControls) ...[
                const SizedBox(height: 12),
                controls,
              ],
            ],
          ),
        );
      },
    );
  }
}

/// What the open section can be narrowed by at the left, how it is shown at
/// the right. The search folds to its icon before the line has to break.
class _EventControls extends StatelessWidget {
  const _EventControls({
    required this.selectors,
    this.search,
    this.roundActions,
    this.gamesControls,
  });

  final List<Widget> selectors;
  final Widget? search;
  final Widget? roundActions;
  final Widget? gamesControls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      const spacing = 10.0;
      final fullSearch =
          bounds.maxWidth >=
          selectors.length * (_EventOption.defaultWidth + spacing) + 216 + 330;
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: spacing,
            runSpacing: 8,
            children: [
              ...selectors,
              if (search case final DesktopSearchField field)
                _EventSearch(field: field, compact: !fullSearch)
              else if (search != null)
                SizedBox(width: 216, child: search),
            ],
          ),
          if (roundActions != null || gamesControls != null)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (roundActions != null) roundActions!,
                if (gamesControls != null) gamesControls!,
              ],
            ),
        ],
      );
    },
  );
}

class _EventSearch extends HookWidget {
  const _EventSearch({required this.field, required this.compact});
  final DesktopSearchField field;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final focus = field.focusNode;
    final expanded = useState(false);
    useListenable(field.controller);
    useListenable(focus);
    if (compact &&
        focus != null &&
        !expanded.value &&
        !focus.hasFocus &&
        field.controller.text.isEmpty) {
      return DesktopDialogIconButton(
        key: const ValueKey('event-games-search'),
        icon: Icons.search,
        tooltip: field.hintText,
        onPress: () {
          expanded.value = true;
          focus.requestFocus();
        },
      );
    }
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (!focused && context.mounted) expanded.value = false;
      },
      child: SizedBox(width: 216, child: field),
    );
  }
}

String _capitalized(String value) =>
    '${value[0].toUpperCase()}${value.substring(1)}';

class DesktopEventToolbar extends StatelessWidget {
  const DesktopEventToolbar({super.key, required this.navigation});

  final Widget navigation;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.chessColors.background,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ScrollEdgeArrows(
        axis: Axis.horizontal,
        shrinkWrap: true,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: navigation,
        ),
      ),
    ),
  );
}

class _EventOption extends StatelessWidget {
  static const defaultWidth = 195.0;

  const _EventOption({
    required this.label,
    required this.items,
    required this.selection,
    required this.onChange,
    this.onOpen,
    this.width = defaultWidth,
  });
  final double width;
  final VoidCallback? onOpen;
  final String label;
  final List<Map<String, dynamic>> items;
  final String? selection;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    final options = <String, String>{};
    for (final item in items) {
      final title = item['title'] as String;
      final count = counts.update(
        title,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
      options[count == 1 ? title : '$title ($count)'] = item['id'] as String;
    }
    final menuWidth =
        (MediaQuery.sizeOf(context).width - 16).clamp(0.0, 360.0).toDouble();
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Forui binds motion when creating the controllers. Recreate them only
    // if the system preference changes, keeping the field's stable key.
    final select = KeyedSubtree(
      key: ValueKey(reduce),
      child: _EventOptionField(
        key: ValueKey((label, selection)),
        reduceMotion: reduce,
        label: label,
        options: options,
        selection: selection,
        onChange: onChange,
        onOpen: onOpen,
        fieldWidth: width,
        menuWidth: menuWidth,
      ),
    );
    return select;
  }
}

class _EventOptionField extends StatefulWidget {
  const _EventOptionField({
    required super.key,
    required this.reduceMotion,
    required this.label,
    required this.options,
    required this.selection,
    required this.onChange,
    required this.onOpen,
    required this.fieldWidth,
    required this.menuWidth,
  });

  final String label;
  final Map<String, String> options;
  final String? selection;
  final ValueChanged<String> onChange;
  final VoidCallback? onOpen;
  final double fieldWidth;
  final double menuWidth;
  final bool reduceMotion;

  @override
  State<_EventOptionField> createState() => _EventOptionFieldState();
}

class _EventOptionFieldState extends State<_EventOptionField>
    with TickerProviderStateMixin {
  late final _select = FSelectController<String>(
    vsync: this,
    value: widget.selection,
    popoverMotion:
        widget.reduceMotion
            ? FPopoverMotion.none.copyWith(
              entranceDuration: Duration.zero,
              exitDuration: Duration.zero,
            )
            : const FPopoverMotion(
              entranceDuration: DesktopMotion.revealDuration,
              exitDuration: DesktopMotion.feedbackDuration,
              expandCurve: DesktopMotion.smoothOut,
              collapseCurve: DesktopMotion.smoothOut,
              scaleTween: FImmutableTween(begin: .97, end: 1),
            ),
  );
  late final _tooltip = FTooltipController(
    vsync: this,
    motion:
        widget.reduceMotion
            ? FTooltipMotion.none.copyWith(
              entranceDuration: Duration.zero,
              exitDuration: Duration.zero,
            )
            : const FTooltipMotion(
              entranceDuration: DesktopMotion.feedbackDuration,
              exitDuration: Duration(milliseconds: 50),
              scaleTween: FImmutableTween(begin: .98, end: 1),
            ),
  );
  Timer? _hoverDelay;

  @override
  void initState() {
    super.initState();
    _select.popover.addListener(_popoverChanged);
  }

  void _popoverChanged() {
    final open = !_select.popover.status.isDismissed;
    if (open) _hideTooltip();
    _reportOpen(open);
  }

  EventMenusOpen? _menus;
  bool _reportedOpen = false;

  /// The list can hang over a playing stream, which would take its clicks.
  void _reportOpen(bool open) {
    if (open == _reportedOpen) return;
    _reportedOpen = open;
    if (open) {
      _menus = EventVideoAside.menusOf(context);
      widget.onOpen?.call();
    }
    _menus?.changed(open);
  }

  void _hideTooltip() {
    _hoverDelay?.cancel();
    if (_tooltip.status.isForwardOrCompleted) unawaited(_tooltip.hide());
  }

  @override
  void dispose() {
    _hoverDelay?.cancel();
    _select.popover.removeListener(_popoverChanged);
    if (_reportedOpen) {
      final menus = _menus;
      // The tree is locked while this field leaves it.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => menus?.changed(false),
      );
    }
    _select.dispose();
    _tooltip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titles = {
      for (final entry in widget.options.entries) entry.value: entry.key,
    };
    final selected = titles[widget.selection];
    return MouseRegion(
      onEnter: (_) {
        if (selected == null || !_select.popover.status.isDismissed) return;
        _hoverDelay = Timer(const Duration(milliseconds: 350), () {
          if (_select.popover.status.isDismissed) unawaited(_tooltip.show());
        });
      },
      onExit: (_) => _hideTooltip(),
      child: Listener(
        onPointerDown: (_) => _hideTooltip(),
        child: DesktopTooltip(
          message: selected ?? '',
          controller: _tooltip,
          hover: false,
          maxWidth: math.max(0.0, widget.menuWidth - 16),
          child: SizedBox(
            width: widget.fieldWidth,
            child: FSelect<String>.rich(
              controller: _select,
              // As the search field beside it: one height, one fill, one edge.
              style:
                  (style) => style.copyWith(
                    selectFieldStyle:
                        (field) => field.copyWith(
                          filled: true,
                          fillColor: context.chessColors.panel,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          contentTextStyle: field.contentTextStyle.map(
                            (text) => text.copyWith(
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: context.chessColors.foreground,
                            ),
                          ),
                        ),
                    iconStyle: IconThemeData(
                      color: context.chessColors.secondary,
                      size: 16,
                    ),
                  ),
              prefixBuilder:
                  (context, _, _) => Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: ExcludeSemantics(
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          color: context.chessColors.metadata,
                          fontSize: 13,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              // Keep the label inside Forui’s field semantics.
              builder:
                  (context, _, _, field) => Semantics(
                    label: widget.label,
                    onTap: _select.popover.toggle,
                    child: field,
                  ),
              format: (value) => titles[value] ?? '',
              popoverConstraints: FPortalConstraints(
                minWidth: math.min(widget.fieldWidth, widget.menuWidth),
                maxWidth: widget.menuWidth,
                maxHeight: 300,
              ),
              children: [
                for (final MapEntry(:key, :value) in widget.options.entries)
                  FSelectItem<String>(
                    value: value,
                    title: Text(
                      key,
                      softWrap: true,
                      overflow: TextOverflow.visible,
                    ),
                  ),
              ],
              onChange: (value) {
                if (value != null && value != widget.selection) {
                  widget.onChange(value);
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The event (group) a broadcast tour or group id belongs to.
final eventBroadcastProvider = FutureProvider.autoDispose
    .family<GroupBroadcast, String>(
      (ref, id) => ref
          .watch(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(id)
          .timeout(const Duration(seconds: 10)),
    );

class _EventGames extends HookConsumerWidget {
  const _EventGames({
    required this.tabId,
    required this.openingGroupId,
    required this.directoryGroupId,
    required this.tour,
    required this.offersStandings,
    required this.location,
    required this.onRound,
    required this.buildHeader,
  });

  /// The catalog lists standings for this section, and it has begun.
  final bool offersStandings;
  final String tabId;
  final String? openingGroupId;
  final String? directoryGroupId;
  final String tour;
  final EventLocation location;
  final ValueChanged<String> onRound;
  final Widget Function(
    Widget? gamesControls,
    Widget? search,
    Widget? roundActions, {
    Widget Function(double leadingInset)? streams,
    CollapsingHeaderAside? aside,
  })
  buildHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(
      homeEventSourceByTabProvider.select((sources) => sources[tabId]),
    );
    final directory = ref.watch(
      eventPreviewByTabProvider.select((values) {
        final preview = values[tabId];
        return preview != null &&
            preview.opening == null &&
            preview.primaryTour == null;
      }),
    );
    // Keep a group lookup stable through the first URL update and tab
    // switches. A late directory hint must never restart a tour lookup.
    final confirmedGroup = useMemoized(() => directoryGroupId, [
      tabId,
      location.slug,
      location.edition,
      tour,
      directory,
    ]);
    // A different edition or a catalog redirect can select another tour.
    final groupId =
        openingGroupId ??
        confirmedGroup ??
        (home != null &&
                home.slug == location.slug &&
                home.edition == location.edition &&
                home.tourId == tour
            ? home.groupId
            : null);
    final lookup = eventBroadcastProvider(groupId ?? tour);
    final direct = ref.watch(lookup);
    // Missing groups still go through the normal tour lookup.
    final fallback =
        groupId != null &&
        (direct.hasError ||
            direct.hasValue && direct.valueOrNull?.id != groupId);
    final broadcast =
        fallback ? ref.watch(eventBroadcastProvider(tour)) : direct;
    final group = broadcast.valueOrNull;
    final ownEvent = ref.watch(tournamentForTabProvider(tabId));
    final active = ref.watch(
      desktopTabsProvider.select((state) => state.activeId == tabId),
    );
    final selectedGroup = ref.watch(
      selectedBroadcastModelProvider.select((value) => value?.id),
    );
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final matchingTour =
        selectedGroup == group?.id && detail?.aboutTourModel.id == tour;
    final segment = _coverageSegment(location);
    final platform =
        kIsWeb
            ? BroadcastVideoClientPlatform.web
            : BroadcastVideoClientPlatform.desktop;
    // Asked beside the event itself: a stream that opens with the page is
    // best known before the games are drawn.
    final streamsExpected =
        active &&
        segment == TournamentDetailSegment.games &&
        !isCompactWebLayout(context) &&
        (ref.watch(eventAsideChoiceProvider).valueOrNull?.video ?? false) &&
        (ref
                .watch(
                  eventHasStreamsProvider((
                    scope: BroadcastVideoScope(
                      tourId: tour,
                      roundId: location.round,
                    ),
                    platform: platform,
                  )),
                )
                .valueOrNull ??
            false);
    final ready = useState<EventLocation?>(null);
    // Keep the same requests alive through the handoff, including when a
    // multi-section catalog confirms this tour before its group arrives.
    if (active &&
        (directory || groupId != null && !fallback) &&
        segment == TournamentDetailSegment.games &&
        !location.combined &&
        ready.value != location) {
      if (groupId != null && !fallback && selectedGroup != groupId) {
        ref.watch(initialGroupToursProvider(groupId).future);
      }
      if (directory) ref.watch(liveRoundsIdProvider.future);
      final games = ref.watch(gamesTourProvider(tour).notifier);
      if (location.round case final round?) games.prioritizeInitialRound(round);
    }
    useEffect(
      () {
        if (!active || group == null) return null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              ref.read(desktopTabsProvider).activeId != tabId) {
            return;
          }
          ref
              .read(tournamentDetailSegmentByTabIdProvider(tabId).notifier)
              .state = segment;
          if (ownEvent?.id != group.id) {
            ref
                .read(tournamentByTabIdProvider.notifier)
                .update(
                  (values) => {
                    ...values,
                    tabId: GroupEventCardModel.fromGroupBroadcast(
                      group,
                      const [],
                    ),
                  },
                );
          }
          final held = (event: group.id, tour: tour);
          if (ref.read(tournamentTourByTabIdProvider)[tabId] != held) {
            ref
                .read(tournamentTourByTabIdProvider.notifier)
                .update((tours) => {...tours, tabId: held});
          }
          if (selectedGroup != group.id) {
            ref.read(selectedBroadcastModelProvider.notifier).state = group;
            ref.read(tourDetailScreenProvider.notifier).selectLinkedTour(tour);
            return;
          }
          if (groupId != null &&
              !directory &&
              !fallback &&
              !matchingTour &&
              detail != null &&
              detail.tours.every((item) => item.tour.id != tour) &&
              ref.read(selectedBroadcastModelProvider)?.id == groupId &&
              ref.read(tourDetailScreenProvider).asData?.value == detail &&
              ref.read(homeEventSourceByTabProvider)[tabId] == home) {
            // The tour moved after the Home lookup. Resolve it once without the hint.
            ref
                .read(homeEventSourceByTabProvider.notifier)
                .update((sources) => {...sources}..remove(tabId));
            return;
          }
          if (!matchingTour &&
              (detail == null ||
                  detail.tours.any((item) => item.tour.id == tour))) {
            ref.read(tourDetailScreenProvider.notifier).selectLinkedTour(tour);
            return;
          }
          if (matchingTour) {
            final selected = ref
                .read(combinedTournamentSelectionProvider)
                .contains(group.id);
            if (selected != location.combined) {
              unawaited(
                ref
                    .read(combinedTournamentSelectionProvider.notifier)
                    .select(group.id, location.combined),
              );
            }
            if (segment == TournamentDetailSegment.standings) {
              ref.read(teamStandingsModeByTabIdProvider(tabId).notifier).state =
                  location.coverage == 'players'
                      ? DesktopTeamStandingsMode.players
                      : DesktopTeamStandingsMode.teams;
            }
            final round = location.round;
            final pending = ref.read(userSelectedRoundProvider);
            if (round != pending?.id) {
              ref.read(userSelectedRoundProvider.notifier).state =
                  round == null ? null : (id: round, userSelected: true);
            }
            if (ready.value != location) {
              ready.value = location;
            }
          }
        });
        return null;
      },
      [
        active,
        group?.id,
        ownEvent?.id,
        home,
        fallback,
        selectedGroup,
        detail,
        matchingTour,
        location,
        segment,
      ],
    );

    ref.listen(userSelectedRoundProvider, (_, next) {
      if (active &&
          matchingTour &&
          ready.value == location &&
          next != null &&
          next.userSelected &&
          next.id != location.round) {
        onRound(next.id);
      }
    });
    final previous = ready.value;
    // Publishing the real address of the same board must not tear down
    // its scroll position, focus, or pointer gestures for a frame.
    final publishingAddress =
        previous != null &&
        previous.slug.isEmpty &&
        previous.tour == tour &&
        (previous.round == location.round ||
            ref.read(userSelectedRoundProvider)?.id == location.round) &&
        previous.coverage == location.coverage &&
        !location.combined &&
        groupId == group?.id &&
        ownEvent?.id == groupId;
    // The round picker updates the provider before publishing the URL.
    // Keep that board mounted just as we do when switching to Standings.
    final sameEvent =
        active &&
        previous != null &&
        previous.slug == location.slug &&
        previous.edition == location.edition &&
        previous.tour == location.tour &&
        previous.combined == location.combined &&
        ownEvent?.id == group?.id;
    final switchingPanel =
        sameEvent &&
        previous.round == location.round &&
        previous.coverage != location.coverage;
    final selectedRound =
        sameEvent &&
        previous.section == location.section &&
        previous.coverage == location.coverage &&
        previous.round != location.round &&
        location.round != null &&
        ref.read(userSelectedRoundProvider) ==
            (id: location.round, userSelected: true);
    if (group != null &&
        matchingTour &&
        (ready.value == location ||
            publishingAddress ||
            switchingPanel ||
            selectedRound)) {
      final roundBar = ref.watch(gamesAppBarProvider).valueOrNull;
      final defaultRound =
          roundBar?.gamesAppBarModels
              .where((item) => item.id == roundBar.selectedId)
              .firstOrNull;
      final videoRound =
          location.round ?? defaultRound?.sourceRoundIds.singleOrNull;
      final canUseRecentVideo =
          location.round == null &&
          defaultRound?.roundStatus != RoundStatus.live &&
          defaultRound?.roundStatus != RoundStatus.ongoing;
      final completedRounds =
          canUseRecentVideo
              ? (roundBar?.gamesAppBarModels ?? const <GamesAppBarModel>[])
                  .where((round) => round.roundStatus == RoundStatus.completed)
                  .toList()
              : <GamesAppBarModel>[];
      completedRounds.sort(
        (a, b) => (b.startsAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.startsAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
      final coverageScope = ref.watch(
        eventVideoScopeProvider(
          EventVideoScopeRequest(
            preferred: BroadcastVideoScope(tourId: tour, roundId: videoRound),
            platform: platform,
            recentCompletedRounds: completedRounds
                .expand((round) => round.sourceRoundIds.reversed)
                .where((roundId) => roundId != videoRound)
                .toSet()
                .take(3),
          ),
        ),
      );
      Widget page(double? besideHeight, EventVideoAside? beside) =>
          TournamentDetailPane(
            key: ValueKey((tour, segment)),
            tabId: tabId,
            embedded: true,
            embeddedSegment: switchingPanel ? segment : null,
            embeddedHeaderBuilder: (controls, search, roundActions) {
              final phone = isCompactWebLayout(context);
              if (beside != null && besideHeight != null && controls != null) {
                final standings = beside.standingsButton;
                return buildHeader(
                  standings == null
                      ? controls
                      : Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [controls, standings],
                      ),
                  search,
                  roundActions,
                  streams: beside.toolbar,
                  aside: beside.around(
                    BroadcastVideoPanel(
                      key: ValueKey(tour),
                      tourId: tour,
                      tournamentStorageId: group.id,
                      roundId: coverageScope.roundId,
                      active: active,
                      eventOverview: true,
                      clientPlatform: platform,
                      maxPlayerHeight: besideHeight,
                      toolbarHost: beside.toolbarHost,
                      onPlayerShown: beside.onPlayerShown,
                      opensItself: beside.opensStream,
                      streamsExpected: beside.streamsExpected,
                      waits: beside.playerWaits,
                      onOpenChosen: beside.streamChosen,
                    ),
                    table: EventAsideTable(
                      key: ValueKey(('standings', tour)),
                      tabId: tabId,
                      tourId: tour,
                      eventTitle: group.name,
                    ),
                  ),
                );
              }
              Widget videos(double? leadingInset) => BroadcastVideoPanel(
                tourId: tour,
                tournamentStorageId: group.id,
                roundId: coverageScope.roundId,
                active: active,
                eventOverview: true,
                clientPlatform: platform,
                maxPlayerWidth: 850,
                maxPlayerHeight: eventPlayerMaxHeight(
                  MediaQuery.sizeOf(context).height,
                ),
                toolbarLeadingInset: leadingInset,
              );
              if (!phone) {
                return buildHeader(
                  controls,
                  search,
                  roundActions,
                  // The tabs' line is always there, so a list of streams that
                  // arrives after the games moves nothing.
                  streams:
                      controls == null
                          ? null
                          : (inset) => KeyedSubtree(
                            key: ValueKey(tour),
                            child: videos(inset),
                          ),
                );
              }
              return CollapsibleHeader.map(
                buildHeader(controls, search, roundActions),
                (header) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    if (controls != null)
                      Padding(
                        padding: PageGrid.sides(context),
                        child: EventVideoRow(
                          key: ValueKey(tour),
                          scope: coverageScope,
                          platform: platform,
                          child: videos(null),
                        ),
                      ),
                  ],
                ),
              );
            },
            initialRoundId: location.round,
          );
      if (isCompactWebLayout(context)) return page(null, null);
      return EventVideoAsideHost(
        eventId: group.id,
        tour: tour,
        // One section's table says little about several of them.
        tableTour: location.combined ? '' : tour,
        offersStandings: offersStandings,
        streamsExpected: streamsExpected,
        builder: page,
      );
    }
    final content = broadcast.when(
      loading:
          () => _EventsLoading(games: segment == TournamentDetailSegment.games),
      error:
          (_, _) => _EventsMessage(
            'Game coverage could not be loaded.',
            onRetry:
                () => ref.invalidate(
                  fallback ? eventBroadcastProvider(tour) : lookup,
                ),
          ),
      data:
          (_) => _EventCoveragePending(
            tour: tour,
            games: segment == TournamentDetailSegment.games,
          ),
    );
    return CollapsingHeaderLayout.wrap(
      phone: isCompactWebLayout(context),
      header: buildHeader(null, null, null),
      body:
          isCompactWebLayout(context)
              ? PhoneEventBody(child: content)
              : content,
    );
  }
}

/// The player's share of the window. A laptop window still gets Twitch's
/// smallest player; only a really short one falls back to the stream's link.
double eventPlayerMaxHeight(double windowHeight) =>
    (windowHeight * .44)
        .clamp(
          windowHeight >= 600 ? BroadcastVideoProvider.twitch.minHeight : 160.0,
          480.0,
        )
        .toDouble();

/// The event's stream row, which takes room only while the event has streams.
///
/// Whether a round has any takes about a second to learn, and the games are on
/// screen by then; streams also come and go during a round. So the row never
/// holds an empty place, and while the reader's pointer is on the games a
/// change waits: it is made once the pointer leaves them, or behind the header
/// while the list is scrolled, where nothing the reader sees moves.
class EventVideoRow extends ConsumerStatefulWidget {
  const EventVideoRow({
    super.key,
    required this.scope,
    required this.platform,
    required this.child,
  });

  /// The row's own height, with its stream list and without a player.
  static const double height = BroadcastVideoToolbar.slot + 12;

  final BroadcastVideoScope scope;
  final BroadcastVideoClientPlatform platform;
  final Widget child;

  @override
  ConsumerState<EventVideoRow> createState() => _EventVideoRowState();
}

class _EventVideoRowState extends ConsumerState<EventVideoRow> {
  /// Whether the row is on the page, and whether it should be.
  bool _shown = false;
  bool _wanted = false;

  /// Whether the pointer was last seen on the games. False until it moves, so
  /// the row of a page that just opened is not held back.
  bool _onGames = false;
  CollapsingHeaderController? _header;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerMoved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final header = CollapsingHeaderController.maybeOf(context);
    if (identical(header, _header)) return;
    _header?.removeListener(_settle);
    _header = header?..addListener(_settle);
  }

  void _pointerMoved(PointerEvent event) {
    if (event is PointerRemovedEvent ||
        event is PointerCancelEvent ||
        event is PointerUpEvent && event.kind == PointerDeviceKind.touch) {
      _onGames = false;
    } else if (event is PointerHoverEvent ||
        event is PointerDownEvent ||
        event is PointerMoveEvent) {
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final at = box.globalToLocal(event.position);
      _onGames =
          at.dy > box.size.height && at.dx >= 0 && at.dx <= box.size.width;
    }
    _settle();
  }

  bool get _mayMove => !_onGames || (_header?.collapsed ?? false);

  void _settle() {
    if (!mounted || _shown == _wanted || !_mayMove) return;
    setState(() => _shown = _wanted);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerMoved);
    _header?.removeListener(_settle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final streams = ref.watch(broadcastVideoStreamsProvider(widget.scope));
    final known = streams.valueOrNull;
    // Until the answer is in (another round was picked), what is on the page
    // stays as it is.
    if (known != null) {
      _wanted = known.streams.any(
        (stream) => broadcastStreamSupportsPlatform(stream, widget.platform),
      );
    } else if (streams.hasError && !streams.isLoading) {
      _wanted = false;
    }
    if (_mayMove) _shown = _wanted;
    // Streams that ended under the pointer leave their room until it moves on.
    return Offstage(
      offstage: !_shown,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: _shown ? EventVideoRow.height : 0,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: widget.child,
        ),
      ),
    );
  }
}

class _EventCoveragePending extends ConsumerWidget {
  const _EventCoveragePending({required this.tour, required this.games});
  final String tour;
  final bool games;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(tourDetailScreenProvider);
    if (detail.hasError ||
        (detail.hasValue &&
            !detail.requireValue.tours.any((item) => item.tour.id == tour))) {
      return _EventsMessage(
        'Game coverage is unavailable for this section.',
        onRetry:
            () =>
                ref
                    .read(tourDetailScreenProvider.notifier)
                    .refreshTourDetails(),
      );
    }
    return _EventsLoading(games: games);
  }
}

class _EventBoardPrizes extends HookWidget {
  const _EventBoardPrizes({required this.snapshot});
  final Map<String, dynamic>? snapshot;

  @override
  Widget build(BuildContext context) {
    final selectedBoard = useState(0);
    final data = snapshot;
    if (data == null) {
      return const _EventsMessage('Board-prize standings are unavailable.');
    }
    final boards = data['boards'] as List;
    final finalResult = data['final'] == true;
    return CollapsingHeaderToolbar(
      controls: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                finalResult
                    ? 'Board-prize final rankings'
                    : 'Board-prize standings',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text("${data['section']} · Round ${data['round']}"),
              const SizedBox(height: 8),
              DesktopSegmentedTabs<int>(
                tabs: [
                  for (var i = 0; i < boards.length; i++)
                    DesktopSegmentedTab(value: i, label: 'Board ${i + 1}'),
                ],
                selected: selectedBoard.value,
                onChanged: (index) => selectedBoard.value = index,
                wrap: true,
              ),
            ],
          ),
        ),
      ],
      body: _EventEntries(
        section: EventSection.results,
        onRound: (_) {},
        entries: [
          for (final row in boards[selectedBoard.value] as List)
            {
              'title': "${row['rank']}. ${row['name']}",
              'description':
                  "${row['team']} · Rating ${row['rating']} · Performance ${row['performance']} · ${row['games']} games",
            },
          {'title': 'Chess-Results', 'href': data['sourceUrl']},
        ],
      ),
    );
  }
}

/// The broadcast the picture of a page is drawn from, by its group or else by
/// its tour.
typedef _Pictured = ({String? group, String tour});

AsyncValue<GroupBroadcast?> _watchPictured(WidgetRef ref, _Pictured key) {
  final direct = ref.watch(eventBroadcastProvider(key.group ?? key.tour));
  // A group that is gone still leaves the tour to ask by.
  return key.group != null &&
          (direct.hasError ||
              direct.hasValue && direct.valueOrNull?.id != key.group)
      ? ref.watch(eventBroadcastProvider(key.tour))
      : direct;
}

/// The facts "How it works" tells already, by their titles in the directory.
Set<String> _toldByPicture(WidgetRef ref, _Pictured key) {
  final broadcast = _watchPictured(ref, key).valueOrNull;
  if (broadcast == null) return const {};
  final (drawn, clock) = ref.watch(
    eventAboutProvider((event: broadcast.id, tour: key.tour)).select((read) {
      final about = read.valueOrNull;
      return (about != null, about?.plan.clock.isNotEmpty ?? false);
    }),
  );
  return {if (drawn) 'Format', if (clock) 'Time control'};
}

/// [EventAboutPicture] of the broadcast [tour] belongs to.
class _EventPicture extends ConsumerWidget {
  const _EventPicture({
    required this.tabId,
    required this.groupId,
    required this.tour,
    required this.picker,
    required this.onStandings,
    required this.onGames,
    required this.onBracket,
    required this.otherwise,
  });

  final String tabId;
  final String? groupId;
  final String tour;
  final Widget? picker;
  final VoidCallback? onStandings;
  final ValueChanged<String?>? onGames;
  final VoidCallback? onBracket;
  final Widget? otherwise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = _watchPictured(ref, (group: groupId, tour: tour));
    final broadcast = read.valueOrNull;
    if (broadcast == null) {
      return read.isLoading
          ? const EventAboutPicturePending()
          : otherwise ?? const SizedBox.shrink();
    }
    return EventAboutPicture(
      tabId: tabId,
      about: (event: broadcast.id, tour: tour),
      broadcast: broadcast,
      picker: picker,
      onStandings: onStandings,
      onGames: onGames,
      onBracket: onBracket,
      otherwise: otherwise,
    );
  }
}

class _EventEntries extends ConsumerWidget {
  const _EventEntries({
    required this.entries,
    required this.section,
    required this.onRound,
    this.picture,
    this.pictured,
    this.plannedTour,
    this.pastWinners,
    this.related = const [],
    this.nextEditionLabel,
    this.nextEditionHref,
    this.latestSeriesWinner,
    this.selectedEditionLabel,
  });

  /// The broadcast tour of an event still ahead, for its countdown (About)
  /// and its days of play (Schedule).
  final String? plannedTour;

  /// The event as a picture over its words (About), or [otherwise] where
  /// nothing can be drawn from its broadcast.
  final Widget Function(Widget? otherwise)? picture;

  /// What [picture] is drawn from.
  final _Pictured? pictured;

  /// Who won this event before (About).
  final Widget? pastWinners;
  final List<Widget> related;
  final String? nextEditionLabel;
  final String? nextEditionHref;
  final Map<String, dynamic>? latestSeriesWinner;
  final String? selectedEditionLabel;
  final List<Map<String, dynamic>> entries;
  final EventSection section;
  final ValueChanged<String> onRound;

  Future<void> _open(BuildContext context, String href) async {
    final link = Uri.tryParse(href);
    if (link == null) return;
    final uri = Uri.https('chessever.com').resolveUri(link);
    if (uri.scheme != 'https' && uri.scheme != 'http') return;
    final container = ProviderScope.containerOf(context, listen: false);
    if (const {'chessever.com', 'www.chessever.com'}.contains(uri.host) &&
        await openDesktopAttachment(uri, container)) {
      return;
    }
    if (!kIsWeb && isMacAppStore && isBlockedInStoreEdition(uri)) {
      if (context.mounted) showStoreEditionNoPage(context);
      return;
    }
    await launchUrl(uri);
  }

  /// What to show above the entries, and whether it already lists the rounds.
  (Widget?, bool) _plan(WidgetRef ref) {
    final selected = plannedTour;
    if (selected == null) return (null, false);
    // Rows the website already sent stay until the days of play are read.
    final waiting =
        section == EventSection.schedule &&
                entries.any((entry) => entry['round'] != null)
            ? (null, false)
            : (const EventStartPlaceholder(), false);
    final group = ref.watch(eventBroadcastProvider(selected));
    final broadcast = group.valueOrNull;
    if (broadcast == null) return group.isLoading ? waiting : (null, false);
    final members = ref.watch(initialGroupToursProvider(broadcast.id));
    final tours = members.valueOrNull;
    if (tours == null) return members.isLoading ? waiting : (null, false);
    final event = watchEventBeforeStart(
      ref,
      tours: [
        for (final tour in tours)
          TourModel(tour: tour, roundStatus: RoundStatus.upcoming),
      ],
      selectedTourId: selected,
      liveTourIds: ref.watch(liveTourIdProvider).valueOrNull ?? const [],
    );
    if (event == null) return (null, false);
    if (section == EventSection.about) {
      return (EventStartStrip(event: event, broadcast: broadcast), false);
    }
    final lanes = watchEventSchedule(ref, event, broadcast);
    if (lanes.isLoading) return waiting;
    if (lanes.valueOrNull?.firstOrNull?.days.isEmpty ?? true) {
      return (null, false);
    }
    // A round without a time has no day to stand in: the rows keep it.
    if (entries.any((entry) => entry['round'] != null) &&
        !scheduleListsEveryRound(ref, event)) {
      return (null, false);
    }
    return (EventScheduleList(event: event, broadcast: broadcast), true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (planned, listsRounds) = _plan(ref);
    // The list of winners already says who won last.
    final latestSeriesWinner =
        pastWinners == null ? this.latestSeriesWinner : null;
    // The website's own round rows are one section in one order; the days of
    // play say the same and more. An organizer's program stays: it also has
    // the ceremonies and rest days.
    final told = switch (pictured) {
      final pictured? when picture != null => _toldByPicture(ref, pictured),
      _ => const <String>{},
    };
    final entries = [
      for (final entry in this.entries)
        if ((!listsRounds || entry['round'] == null) &&
            !told.contains(entry['title']))
          entry,
    ];
    final hasHighlights =
        section == EventSection.about &&
        (nextEditionLabel != null || latestSeriesWinner != null);
    final wordless =
        entries.isEmpty &&
        related.isEmpty &&
        pastWinners == null &&
        !hasHighlights &&
        selectedEditionLabel == null;
    final nothing = _EventsMessage(switch (section) {
      EventSection.about => 'No additional event details are available.',
      EventSection.games => 'Game coverage is unavailable for this edition.',
      EventSection.players => 'Player information has not been published.',
      EventSection.results => 'Results will appear when available.',
      EventSection.schedule => 'Round times have not been published.',
      EventSection.news => 'No news has been published for this event.',
    });
    if (wordless && planned == null && picture == null) return nothing;
    // Without a picture the countdown stands there, else the words alone.
    final leading = switch (picture) {
      final picture? => picture(planned ?? (wordless ? nothing : null)),
      null => planned,
    };
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final entry in entries) {
      final group =
          entry['group'] as String? ??
          (section == EventSection.about
              ? entry['title'] == 'Event overview'
                  ? 'overview'
                  : entry['href'] != null
                  ? 'links'
                  : 'facts'
              : 'other');
      groups.putIfAbsent(group, () => []).add(entry);
    }
    final headings = {
      'overview': 'Event overview',
      'facts': 'Tournament details',
      'stages': 'Event stages',
      'roster': 'Players',
      'standings': 'Standings',
      'awards': 'Documented results and prizes',
      'schedule': listsRounds ? 'Organizer’s program' : 'Schedule',
      'links': 'Event links',
    };
    const tableHeaders = {
      'facts': ['Detail', 'Value'],
      'stages': ['Stage', 'Details'],
      'roster': ['Player', 'Rating'],
      'standings': ['Rank', 'Name', 'Points'],
      'awards': ['Player', 'Award', 'Amount'],
      'schedule': ['Date', 'Time', 'Round / activity'],
    };

    if (!isCompactWebLayout(context)) {
      return _desktopPage(
        context,
        leading: leading,
        groups: groups,
        headings: headings,
        tableHeaders: tableHeaders,
      );
    }
    // The overview comes first, then the winners.
    final ordered = groups.entries.toList();
    final afterOverview =
        pastWinners == null
            ? null
            : ordered
                .map((group) => group.key)
                .where((key) => key != 'overview')
                .firstOrNull;
    return CollapsingHeaderScrollView(
      padding: PageGrid.sides(context, top: 18, bottom: 40),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (leading != null) ...[
              leading,
              if (picture == null) const SizedBox(height: 22),
            ],
            if (related.isNotEmpty) Wrap(spacing: 8, children: related),
            if (hasHighlights) ...[
              Wrap(
                spacing: 32,
                runSpacing: 12,
                children: [
                  if (nextEditionLabel case final label?)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Next confirmed edition',
                          style: _eventMetaStyle(context),
                        ),
                        _highlightLink(context, label, nextEditionHref),
                      ],
                    ),
                  if (latestSeriesWinner case final winner?)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Latest documented winner',
                          style: _eventMetaStyle(context),
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('${winner['name']} · '),
                            _highlightLink(
                              context,
                              'Results for ${winner['date']}',
                              winner['href'] as String?,
                            ),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 20),
            ],
            for (final group in ordered) ...[
              if (group.key == afterOverview) ...[
                pastWinners!,
                const SizedBox(height: 24),
              ],
              if (headings[group.key] case final heading?) ...[
                Text(
                  heading,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (tableHeaders[group.key] case final headers?)
                _eventTable(context, group.key, headers, group.value)
              else
                for (final item in group.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child:
                        group.key == 'overview'
                            ? Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 680,
                                ),
                                child: _eventText(
                                  context,
                                  item['description'] as String? ?? '',
                                  muted: true,
                                ),
                              ),
                            )
                            : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _eventCell(
                                  context,
                                  item,
                                  item['title'] as String? ?? '',
                                ),
                                if (item['description'] case final String value
                                    when value.isNotEmpty)
                                  _eventText(context, value, muted: true),
                              ],
                            ),
                  ),
              const SizedBox(height: 18),
            ],
            if (pastWinners case final winners? when afterOverview == null)
              winners,
            if (selectedEditionLabel case final label?
                when section == EventSection.about)
              _eventText(context, label),
          ],
        ),
      ),
    );
  }

  /// The desktop page: text at a readable width, short facts beside it, and
  /// the schedule by day.
  Widget _desktopPage(
    BuildContext context, {
    required Widget? leading,
    required Map<String, List<Map<String, dynamic>>> groups,
    required Map<String, String> headings,
    required Map<String, List<String>> tableHeaders,
  }) {
    String description(Map<String, dynamic> entry) =>
        entry['description'] as String? ?? '';
    final facts = <Map<String, dynamic>>[];
    final passages = <Map<String, dynamic>>[];
    for (final fact in groups['facts'] ?? const <Map<String, dynamic>>[]) {
      final short =
          description(fact).length <= EventReadingFact.maxLength ||
          fact['href'] != null;
      (short ? facts : passages).add(fact);
    }
    final overview = groups['overview'] ?? const <Map<String, dynamic>>[];
    final links = groups['links'] ?? const <Map<String, dynamic>>[];
    final edition = section == EventSection.about ? selectedEditionLabel : null;
    const paragraphGap = SizedBox(height: 12);
    const sectionGap = SizedBox(height: 32);
    final lead = [
      if (overview.isNotEmpty) ...[
        EventReadingHeading(headings['overview']!),
        const SizedBox(height: 10),
        for (final item in overview) ...[
          _passage(context, description(item)),
          paragraphGap,
        ],
        const SizedBox(height: 20),
      ],
    ];
    final beside = [
      if (facts.isNotEmpty) ...[
        EventReadingHeading(headings['facts']!),
        const SizedBox(height: 14),
        for (final fact in facts)
          fact['href'] == null
              ? EventReadingFact(
                label: fact['title'] as String? ?? '',
                value: description(fact),
              )
              : _readingLink(context, fact),
        const SizedBox(height: 16),
      ],
      if (section == EventSection.about)
        if (nextEditionLabel case final label?) ...[
          const EventReadingHeading('Next confirmed edition'),
          const SizedBox(height: 6),
          _editionLink(context, label, nextEditionHref),
          const SizedBox(height: 20),
        ],
      if (section == EventSection.about)
        if (latestSeriesWinner case final winner? when pastWinners == null) ...[
          const EventReadingHeading('Latest documented winner'),
          const SizedBox(height: 10),
          Text(
            '${winner['name']}',
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          _editionLink(
            context,
            'Results for ${winner['date']}',
            winner['href'] as String?,
          ),
          const SizedBox(height: 20),
        ],
      if (pastWinners case final winners?) ...[
        winners,
        const SizedBox(height: 24),
      ],
      if (links.isNotEmpty) ...[
        EventReadingHeading(headings['links']!),
        const SizedBox(height: 6),
        for (final link in links) _readingLink(context, link),
        const SizedBox(height: 20),
      ],
      ...related,
    ];
    final more = [
      for (final passage in passages) ...[
        EventReadingHeading(passage['title'] as String? ?? ''),
        const SizedBox(height: 10),
        _passage(context, description(passage)),
        sectionGap,
      ],
      for (final MapEntry(:key, :value) in groups.entries)
        if (!const {'overview', 'facts', 'links'}.contains(key)) ...[
          // The tab above already says Schedule.
          if (headings[key] case final heading?
              when key != 'schedule' || heading != 'Schedule') ...[
            EventReadingHeading(heading),
            const SizedBox(height: 10),
          ],
          if (key == 'schedule')
            _program(context, value)
          else if (tableHeaders[key] case final headers?)
            _eventTable(context, key, headers, value)
          else
            for (final item in value) ...[
              item['href'] == null
                  ? _eventText(context, item['title'] as String? ?? '')
                  : _readingLink(context, item),
              if (description(item).isNotEmpty)
                _eventText(context, description(item), muted: true),
              paragraphGap,
            ],
          sectionGap,
        ],
      if (edition case final label?) _eventText(context, label),
    ];
    return CollapsingHeaderScrollView(
      padding: PageGrid.sides(context, top: 24, bottom: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (leading != null) ...[
            leading,
            // The picture keeps its own room, or none where it is missing.
            if (picture == null) const SizedBox(height: 28),
          ],
          EventReadingColumns(lead: lead, facts: beside, more: more),
        ],
      ),
    );
  }

  Widget _passage(BuildContext context, String text) => SelectableText(
    text,
    style: TextStyle(
      color: context.chessColors.foreground,
      fontSize: 16,
      height: 1.6,
    ),
  );

  Widget _readingLink(BuildContext context, Map<String, dynamic> entry) {
    final href = entry['href'] as String? ?? '';
    return EventReadingLink(
      label: entry['title'] as String? ?? '',
      external: !_opensHere(href),
      onPress: () => unawaited(_open(context, href)),
    );
  }

  Widget _editionLink(BuildContext context, String label, String? href) =>
      href == null
          ? Text(
            label,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          )
          : EventReadingLink(
            label: label,
            external: !_opensHere(href),
            onPress: () => unawaited(_open(context, href)),
          );

  static bool _opensHere(String href) {
    final host = Uri.tryParse(href)?.host;
    return host != null &&
        const {'', 'chessever.com', 'www.chessever.com'}.contains(host);
  }

  Widget _program(BuildContext context, List<Map<String, dynamic>> entries) =>
      EventProgram(
        rows: [
          for (final entry in entries)
            () {
              final cells = localScheduleCells(
                (entry['cells'] as List?)?.cast<String>() ??
                    ['', '', entry['title'] as String? ?? ''],
              );
              String cell(int index) =>
                  index < cells.length ? cells[index] : '';
              final round = entry['round'] as String?;
              final href = entry['href'] as String? ?? '';
              return EventProgramRow(
                day: cell(0),
                time: cell(1),
                title: cell(2),
                open:
                    round != null
                        ? () => onRound(round)
                        : href.isNotEmpty
                        ? () => unawaited(_open(context, href))
                        : null,
              );
            }(),
        ],
      );

  Widget _eventText(BuildContext context, String text, {bool muted = false}) =>
      SelectableText(
        text,
        style: TextStyle(
          fontSize: 14,
          height: 1.45,
          color:
              muted
                  ? context.chessColors.secondary
                  : context.chessColors.foreground,
        ),
      );

  Widget _highlightLink(BuildContext context, String label, String? href) {
    final style = TextStyle(color: context.chessColors.active, fontSize: 15);
    return href == null
        ? Text(label, style: style)
        : FButton.raw(
          style: _eventButtonStyle(context),
          onPress: () => unawaited(_open(context, href)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(label, style: style),
          ),
        );
  }

  Widget _eventCell(
    BuildContext context,
    Map<String, dynamic> entry,
    String label,
  ) {
    final href = entry['href'] as String?;
    final round = entry['round'] as String?;
    if (round == null && (href == null || href.isEmpty)) {
      return _eventText(context, label);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: DesktopEventTab(
        label: label,
        onPress: () {
          if (round != null) {
            onRound(round);
          } else {
            unawaited(_open(context, href!));
          }
        },
      ),
    );
  }

  Widget _eventTable(
    BuildContext context,
    String group,
    List<String> headers,
    List<Map<String, dynamic>> entries,
  ) {
    final edge = BorderSide(color: context.chessColors.divider);
    final linkColumn = group == 'schedule' ? 2 : 0;
    final boxed = isCompactWebLayout(context);
    final side = boxed ? edge : BorderSide.none;
    // Without a box, the first column stands on the page's own edge.
    double inset(int column) => boxed || column > 0 ? 12 : 0;
    return Table(
      border: TableBorder(
        top: side,
        bottom: edge,
        left: side,
        right: side,
        horizontalInside: edge,
      ),
      columnWidths: switch (group) {
        'facts' => {
          0: const MinColumnWidth(
            FixedColumnWidth(224),
            FractionColumnWidth(.34),
          ),
        },
        'stages' => {0: const FractionColumnWidth(.26)},
        'standings' => {
          0: const FixedColumnWidth(56),
          2: const FixedColumnWidth(76),
        },
        'schedule' => {
          0: const FractionColumnWidth(.25),
          1: const FractionColumnWidth(.22),
        },
        'roster' => {1: const FixedColumnWidth(80)},
        _ => null,
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration:
              boxed ? BoxDecoration(color: context.chessColors.panel) : null,
          children: [
            for (final (index, header) in headers.indexed)
              Padding(
                padding: EdgeInsets.fromLTRB(inset(index), 8, 12, 8),
                child: Text(header, style: _eventMetaStyle(context)),
              ),
          ],
        ),
        for (final entry in entries)
          TableRow(
            children: [
              for (var index = 0; index < headers.length; index++)
                Builder(
                  builder: (context) {
                    final cells =
                        (entry['cells'] as List?)?.cast<String>() ??
                        [
                          entry['title'] as String? ?? '',
                          entry['description'] as String? ?? '',
                        ];
                    final display = switch (group) {
                      'schedule' => localScheduleCells(cells),
                      // Awards are recorded in US dollars.
                      'awards' => [
                        for (final (i, cell) in cells.indexed)
                          switch (i == 2 ? num.tryParse(cell) : null) {
                            final amount? => prizeMoney((amount * 100).round()),
                            null => cell,
                          },
                      ],
                      _ => cells,
                    };
                    final label = index < display.length ? display[index] : '';
                    return Padding(
                      padding: EdgeInsets.fromLTRB(inset(index), 7, 12, 7),
                      child:
                          index == linkColumn
                              ? _eventCell(context, entry, label)
                              : _eventText(context, label),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

class _EventDetailLoading extends HookWidget {
  const _EventDetailLoading({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = useState<String?>(null);
    final canRestart = useState(false);
    final attempt = useState(0);
    useEffect(() {
      final slow = Timer(const Duration(seconds: 3), () {
        message.value = 'Still loading event details…';
      });
      final retry = Timer(eventDetailRetryDelay, () {
        message.value = 'Trying again automatically…';
      });
      final restart = Timer(const Duration(seconds: 20), () {
        message.value = 'Still waiting for event details…';
        canRestart.value = true;
      });
      return () {
        slow.cancel();
        retry.cancel();
        restart.cancel();
      };
    }, [attempt.value]);
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: PageGrid.sides(context, top: 12, bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The outline of the page that is coming, so a slow read never
            // reads as an empty black screen.
            const _EventDetailSkeleton(),
            const SizedBox(height: 20),
            SizedBox.square(
              dimension: 22,
              child: DesktopSpinner(
                fixedArc: true,
                semanticsLabel: 'Loading event details',
                color: context.chessColors.accent,
                strokeWidth: 2.5,
              ),
            ),
            if (message.value case final text?) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
            if (canRestart.value) ...[
              const SizedBox(height: 12),
              _EventRetryButton(
                onRetry: () {
                  canRestart.value = false;
                  message.value = null;
                  attempt.value++;
                  onRetry();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EventDetailSkeleton extends StatelessWidget {
  const _EventDetailSkeleton();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ExcludeSemantics(
      child: Skeletonizer(
        key: ValueKey('event-detail-skeleton'),
        effect: ShimmerEffect(
          baseColor: context.chessColors.hover,
          highlightColor: context.chessColors.raised,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Bone(width: double.infinity, height: 48, uniRadius: 8),
            Bone(width: double.infinity, height: 48, uniRadius: 8),
            Bone(width: double.infinity, height: 48, uniRadius: 8),
          ],
        ),
      ),
    ),
  );
}

/// What a reader sees when the event could not be read even after the
/// automatic retries: a calm note, a retry and ways to keep going. It never
/// shows the raw error or blames the reader's connection.
class EventLoadFailure extends StatelessWidget {
  const EventLoadFailure({super.key, required this.onRetry, this.onOpenGames});

  final VoidCallback onRetry;

  /// Opens this event's games, when its tour is known.
  final VoidCallback? onOpenGames;

  @override
  Widget build(BuildContext context) {
    final container = ProviderScope.containerOf(context, listen: false);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: context.chessColors.accent.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: context.chessColors.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: DesktopFeedbackTransition(
                    onMount: true,
                    child: Icon(
                      FIcons.hourglass,
                      size: 22,
                      color: context.chessColors.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'This event is taking a moment',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'We couldn’t load the event details. Try again or open '
                  'the games to keep watching.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                _EventRetryButton(onRetry: onRetry),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (onOpenGames case final open?)
                      DesktopEventTab(label: 'Open the games', onPress: open)
                    else
                      DesktopEventTab(
                        label: 'Live games',
                        onPress:
                            () => openDesktopPaneFromContainer(
                              container,
                              DesktopPane.tournaments,
                            ),
                      ),
                    DesktopEventTab(
                      label: 'Back to Events',
                      onPress:
                          () => openDesktopPaneFromContainer(
                            container,
                            DesktopPane.events,
                          ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EventRetryButton extends StatelessWidget {
  const _EventRetryButton({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => DesktopDialogButton(
    icon: FIcons.refreshCw,
    label: 'Try again',
    tone: DesktopDialogButtonTone.primary,
    onPress: onRetry,
  );
}

class _EventRefreshNotice extends StatelessWidget {
  const _EventRefreshNotice({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ColoredBox(
      color: context.chessColors.panel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                'Event details may be out of date.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 8),
            DesktopEventTab(
              label: 'Try again',
              onPress: onRetry,
              selected: true,
            ),
          ],
        ),
      ),
    ),
  );
}

class _EventsLoading extends ConsumerWidget {
  const _EventsLoading({this.games = false});

  /// Boards are what is loading, so the page shows where they will stand.
  final bool games;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      games && !isCompactWebLayout(context)
          ? GameCardsPending(
            layout: ref.watch(gamesListViewModeProvider).desktopLayout,
          )
          : Center(
            child: SizedBox.square(
              dimension: 22,
              child: DesktopSpinner(
                fixedArc: true,
                semanticsLabel: 'Loading events',
                color: context.chessColors.accent,
                strokeWidth: 2.5,
              ),
            ),
          );
}

class _EventsMessage extends StatelessWidget {
  const _EventsMessage(this.text, {this.onRetry, this.action, this.icon});
  final IconData? icon;
  final String text;
  final VoidCallback? onRetry;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 36, color: context.chessColors.accent),
            const SizedBox(height: 12),
          ],
          Semantics(
            liveRegion: true,
            child: DesktopFeedbackTransition(
              onMount: true,
              change: text,
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (onRetry != null || action != null) ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onRetry != null) _EventRetryButton(onRetry: onRetry!),
                if (action != null) action!,
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

/// The event header folded to one line while the page scrolls: the event,
/// its tabs, the round and search. The rest is one click away.
class _EventCollapsedBar extends StatelessWidget {
  const _EventCollapsedBar({
    required this.card,
    required this.navigation,
    this.tourImage,
    this.round,
    this.search,
  });

  final EventCardData card;
  final String? tourImage;
  final Widget navigation;
  final Widget? round;
  final DesktopSearchField? search;

  @override
  Widget build(BuildContext context) => EventTintBuilder(
    url: card.image ?? tourImage,
    width: _EventBanner.artworkWidth,
    builder:
        (context, tint) => CollapsedHeaderBar(
          title: card.title,
          height: 60,
          // The title's own hover edge takes the other 4.
          horizontalPadding: 20,
          // The event keeps its colour while its page is read.
          color: tint?.surface(context.chessColors),
          revealLabel: 'Show event details',
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: EventHeroArtwork(
              location: card.location,
              image: card.image,
              tourImage: tourImage,
              width: 64,
              aspect: 2,
            ),
          ),
          navigation: navigation,
          trailingMinWidth: 900,
          trailing: [if (round case final round?) round],
          searchFocus: search?.focusNode,
          searchTooltip: search?.hintText ?? 'Search',
        ),
  );
}
