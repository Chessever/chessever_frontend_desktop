import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';

import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';

/// Per-tab tournament focus. Each Tournament-Detail tab has its own entry so
/// the user can keep multiple tournaments open side-by-side and not lose
/// state when switching between them. Keyed by [DesktopTab.id].
final tournamentByTabIdProvider =
    StateProvider<Map<String, GroupEventCardModel>>(
      (_) => const <String, GroupEventCardModel>{},
    );

/// Currently focused tournament for the desktop Tournament Detail pane.
///
/// Derived from [tournamentByTabIdProvider] using whichever tab is active.
/// The detail pane (about / games / standings) reads this to know which
/// tournament to render — same surface as before, the storage just moved
/// from a single global slot to a per-tab map.
final activeTournamentProvider = Provider<GroupEventCardModel?>((ref) {
  final activeId = ref.watch(desktopTabsProvider).activeId;
  if (activeId == null) return null;
  final byTab = ref.watch(tournamentByTabIdProvider);
  return byTab[activeId];
});

final tournamentForTabProvider = Provider.family<GroupEventCardModel?, String>((
  ref,
  tabId,
) {
  final byTab = ref.watch(tournamentByTabIdProvider);
  return byTab[tabId];
});

/// Sub-view shown inside the Tournament Detail pane.
enum TournamentDetailSegment { about, games, bracket, standings }

enum TournamentDetailLayout { regular, individualKnockout, team }

bool canCommitTournamentBracketOpen({
  required DesktopTabsState tabs,
  required String originTabId,
  required String? originEventId,
  required String expectedEventId,
  required String expectedTourId,
  required String? selectedBroadcastId,
  required String? resolvedTourId,
  required TournamentDetailSegment currentSegment,
  required int expectedEpoch,
  required int currentEpoch,
}) =>
    tabs.activeId == originTabId &&
    (tabs.active?.kind == TabKind.tournamentDetail ||
        tabs.active?.kind == TabKind.eventDetail) &&
    originEventId == expectedEventId &&
    selectedBroadcastId == expectedEventId &&
    resolvedTourId == expectedTourId &&
    currentSegment == TournamentDetailSegment.bracket &&
    currentEpoch == expectedEpoch;

extension TournamentDetailSegmentLabel on TournamentDetailSegment {
  String get label {
    switch (this) {
      case TournamentDetailSegment.about:
        return 'About';
      case TournamentDetailSegment.games:
        return 'Games';
      case TournamentDetailSegment.bracket:
        return 'Bracket';
      case TournamentDetailSegment.standings:
        return 'Standings';
    }
  }
}

const _regularTournamentDetailSegments = <TournamentDetailSegment>[
  TournamentDetailSegment.about,
  TournamentDetailSegment.games,
  TournamentDetailSegment.standings,
];

const _knockoutTournamentDetailSegments = <TournamentDetailSegment>[
  TournamentDetailSegment.about,
  TournamentDetailSegment.games,
  TournamentDetailSegment.bracket,
  TournamentDetailSegment.standings,
];

List<TournamentDetailSegment> tournamentDetailSegmentsForLayout(
  TournamentDetailLayout layout,
) => switch (layout) {
  TournamentDetailLayout.individualKnockout =>
    _knockoutTournamentDetailSegments,
  TournamentDetailLayout.regular ||
  TournamentDetailLayout.team => _regularTournamentDetailSegments,
};

/// Visible Desktop tournament-detail segments for the resolved competition
/// type. Individual knockout is the only layout that exposes Bracket; team and
/// ordinary events retain the established three-segment Desktop surface.
List<TournamentDetailSegment> tournamentDetailSegmentsFor({
  required bool isKnockout,
  required bool isTeamEvent,
}) => tournamentDetailSegmentsForLayout(
  tournamentDetailLayoutForDetection(
    isTeam: isTeamEvent,
    isKnockout: isKnockout,
  ),
);

TournamentDetailLayout tournamentDetailLayoutForDetection({
  required bool isTeam,
  required bool isKnockout,
}) {
  if (isTeam) return TournamentDetailLayout.team;
  if (isKnockout) return TournamentDetailLayout.individualKnockout;
  return TournamentDetailLayout.regular;
}

TournamentDetailLayout provisionalTournamentDetailLayoutForSegment(
  TournamentDetailSegment segment,
) => switch (segment) {
  TournamentDetailSegment.bracket => TournamentDetailLayout.individualKnockout,
  TournamentDetailSegment.about ||
  TournamentDetailSegment.games ||
  TournamentDetailSegment.standings => TournamentDetailLayout.regular,
};

/// Remembers the structural layout independently for each selected tour.
///
/// Detection can briefly return its default while providers reload. Once a
/// tour resolves as team or individual knockout, a pending emission therefore
/// cannot make Bracket flicker away. A new category ID resolves independently.
class TournamentDetailLayoutTracker {
  final Map<String, TournamentDetailLayout> _layoutsByTour = {};

  String? _activeTourId;

  TournamentDetailLayout resolve({
    required String? tourId,
    bool isTeam = false,
    bool isKnockout = false,
    bool isDetectionPending = false,
    TournamentDetailLayout unresolvedLayout = TournamentDetailLayout.regular,
  }) {
    final normalizedTourId = tourId?.trim();
    if (normalizedTourId != null && normalizedTourId.isNotEmpty) {
      _activeTourId = normalizedTourId;
      final detected = tournamentDetailLayoutForDetection(
        isTeam: isTeam,
        isKnockout: isKnockout,
      );
      final remembered = _layoutsByTour[normalizedTourId];

      if (!isDetectionPending) {
        final shouldRemember =
            remembered == null ||
            (detected == TournamentDetailLayout.team &&
                remembered != TournamentDetailLayout.team) ||
            (remembered == TournamentDetailLayout.regular &&
                detected == TournamentDetailLayout.individualKnockout);
        if (shouldRemember) {
          _layoutsByTour[normalizedTourId] = detected;
        }
      }

      if (remembered == null && isDetectionPending) {
        return unresolvedLayout;
      }
    }

    final activeTourId = _activeTourId;
    if (activeTourId == null) return TournamentDetailLayout.regular;
    return _layoutsByTour[activeTourId] ?? TournamentDetailLayout.regular;
  }
}

final tournamentDetailSegmentProvider = StateProvider<TournamentDetailSegment>(
  (_) => TournamentDetailSegment.games,
);

final tournamentDetailSegmentByTabIdProvider =
    StateProvider.family<TournamentDetailSegment, String>(
      (_, __) => TournamentDetailSegment.games,
    );

/// The round a Tournament Detail tab's address names (its `/round/<id>`
/// segment), per tab. Written by whoever opens the tab from a link (the
/// deep-link router and browser navigation) and read by the web-location
/// builder, so the address a tab carries always reopens the round it
/// names. It lives with the other per-tab tournament state, not with the
/// URL builder.
final desktopWebRoundByTabIdProvider =
    StateProvider<Map<String, ({String eventId, String roundId})>>((_) => {});

// Reuse recent mappings confirmed by the website. Home rows carry the group ID.
final _homeEventLocationsProvider = Provider(
  (_) =>
      <
        String,
        ({EventLocation location, DateTime expires, String primaryTour})
      >{},
);

/// The group confirmed by Home's primary-tour lookup, valid only for this
/// tab, event and tour. It is not part of the URL or browser history.
typedef HomeEventSource =
    ({String slug, String? edition, String tourId, String groupId});
final homeEventSourceByTabProvider =
    StateProvider<Map<String, HomeEventSource>>((ref) => const {});

/// A player can enter a board before the website answers. Give Back a valid
/// Events destination in that case. The Events API accepts a tour qualified
/// by ID and resolves its current series and edition when the page is read.
bool preserveOpeningEventForBack(ProviderContainer container, String tourId) {
  final tab = container.read(desktopTabsProvider).active;
  if (tab == null || tab.kind != TabKind.eventDetail) return false;
  final preview = container.read(eventPreviewByTabProvider)[tab.id];
  final opening = preview?.opening;
  if (opening == null ||
      preview?.primaryTour != tourId ||
      container.read(tournamentByTabIdProvider)[tab.id]?.id !=
          opening.groupId) {
    return false;
  }
  final tour =
      container.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel;
  if (tour == null || tour.id != tourId || tour.slug.isEmpty) return false;
  final EventLocation target = (
    slug: '${tour.slug}~$tourId',
    section: EventSection.games,
    edition: null,
    tour: tourId,
    round: opening.round,
    coverage: null,
    combined: false,
  );
  // The address bar shows the provisional broadcast link; this address
  // takes that entry's place rather than adding a Back step.
  final provisional = container.read(desktopWebLocationProvider);
  container
      .read(eventLocationByTabProvider.notifier)
      .update((values) => {...values, tab.id: target});
  container
      .read(eventPreviewByTabProvider.notifier)
      .update((values) => {...values}..remove(tab.id));
  container.read(eventCanonicalizationProvider.notifier).state = (
    tabId: tab.id,
    from: provisional,
    to: eventLocationUri(target).toString(),
  );
  return true;
}

Future<({EventLocation location, String tourId})?> _resolveTournamentEvent(
  ProviderContainer container,
  GroupEventCardModel tournament, {
  Duration catalogTimeout = const Duration(milliseconds: 2500),
  void Function(String)? onPrimaryTour,
  ({String id, String slug})? preview,
}) async {
  Future<EventLocation?> resolve(({String id, String slug}) tour) async {
    try {
      return await container
          .read(desktopEventsReaderProvider)
          .resolveBroadcast(tour.slug, tour.id)
          .timeout(catalogTimeout);
    } catch (_) {
      // An unused preview request may fail before the primary is known.
      return null;
    }
  }

  try {
    final checkingPrimary = container
        .read(groupBroadcastRepositoryProvider)
        .getPrimaryTourSlugAndId(tournament.id)
        .timeout(const Duration(milliseconds: 2500));
    // Home may feature a different section from the catalog's primary.
    // Only reuse an in-flight resolution when both the ID and slug match.
    final resolving = preview == null ? null : resolve(preview);
    final primary = await checkingPrimary;
    if (primary == null) return null;
    onPrimaryTour?.call(primary.id);
    final location =
        await (primary == preview && resolving != null
            ? resolving
            : resolve(primary));
    return location == null ? null : (location: location, tourId: primary.id);
  } catch (_) {
    return null;
  }
}

/// Activates a tournament for the desktop Tournament Detail pane:
/// 1. Plain event activation navigates the current tab to the event's Games
///    list, matching browser "same tab" route semantics from the tournament
///    overview;
/// 2. Explicit new-tab activation (Cmd/Ctrl-click, context menu, etc.) opens a
///    separate Tournament-Detail tab for the event;
/// 3. Stores [tournament] in the per-tab map keyed by the destination tab id;
/// 4. Feeds [tournament.id] into mobile's [selectedBroadcastModelProvider],
///    which is what kicks the `tourDetailScreenProvider` chain (rounds,
///    games, standings) into life.
///
/// Do not resolve by [tournamentByTabIdProvider] alone: a Tournament-Detail tab
/// can be converted into a Board tab when the user opens one of its games, and
/// that board tab intentionally keeps stale tournament metadata keyed by the
/// same id. Event-card clicks must still land on the event game-list route, not
/// focus an already-open in-game board tab.
Future<void> setActiveTournament(
  WidgetRef ref,
  GroupEventCardModel tournament, {
  bool openInNewTab = false,
  bool fromPastList = false,
  bool preferEventRoute = false,
}) async {
  WebEvent.eventSelect.track(WebPlacement.event);
  final context = ref.context;
  final container = ProviderScope.containerOf(context, listen: false);
  final tabsNotifier = ref.read(desktopTabsProvider.notifier);
  final hasBroadcast = tournament.eventSource == EventSource.lichessBroadcast;
  final opensWithPreview = preferEventRoute && hasBroadcast;
  final originPath =
      opensWithPreview ? ref.read(desktopWebLocationProvider) : null;
  final kind =
      opensWithPreview ? TabKind.eventDetail : TabKind.tournamentDetail;
  final tabId =
      (openInNewTab
          ? null
          : tabsNotifier.navigateActive(kind, title: tournament.title)) ??
      tabsNotifier.open(kind, title: tournament.title, reuseExisting: false);
  if (opensWithPreview) {
    // The card usually already has its cover decoded. Reuse the exact URL,
    // without starting another artwork query on a cold or text-only row.
    final cover = eventArtworkProvider(tournament.id);
    final artwork =
        container.exists(cover) ? container.read(cover).valueOrNull : null;
    EventCardData card(String slug) => EventCardData.preview(
      slug: slug,
      title: tournament.title,
      state: switch (tournament.tourEventCategory) {
        TourEventCategory.live => 'live',
        TourEventCategory.completed => 'past',
        _ => 'upcoming',
      },
      start: tournament.startDate?.toIso8601String(),
      end: tournament.endDate?.toIso8601String(),
      location: tournament.location ?? artwork?.location,
      image: artwork?.imageUrl,
    );
    final cache = container.read(_homeEventLocationsProvider);
    final cached = cache[tournament.id];
    final locations = container.read(eventLocationByTabProvider.notifier);
    final previews = container.read(eventPreviewByTabProvider.notifier);
    void publish(EventLocation location, {required String primaryTour}) {
      // The address bar already shows this event's provisional broadcast
      // link (see provisionalEventPath). The canonical address replaces
      // that entry; it is the same page, not another Back step.
      final provisional =
          container.read(eventPreviewByTabProvider)[tabId]?.opening != null &&
                  container.read(desktopTabsProvider).activeId == tabId
              ? container.read(desktopWebLocationProvider)
              : null;
      container
          .read(homeEventSourceByTabProvider.notifier)
          .update(
            (sources) => {
              ...sources,
              tabId: (
                slug: location.slug,
                edition: location.edition,
                tourId: primaryTour,
                groupId: tournament.id,
              ),
            },
          );
      locations.update((values) => {...values, tabId: location});
      previews.update(
        (values) => {
          ...values,
          tabId: (
            card: card(location.slug),
            opening: null,
            primaryTour: primaryTour,
          ),
        },
      );
      if (provisional != null) {
        container.read(eventCanonicalizationProvider.notifier).state = (
          tabId: tabId,
          from: provisional,
          to: eventLocationUri(location).toString(),
        );
      }
    }

    if (cached != null && cached.expires.isAfter(DateTime.now())) {
      publish(cached.location, primaryTour: cached.primaryTour);
      return;
    }
    final game =
        container
            .read(forYouTopGamesSnapshotCacheProvider)[tournament.id]
            ?.visibleGames
            .firstOrNull;
    final slug = game?.tourSlug;
    final hint = game != null && game.tourId.isNotEmpty ? game.tourId : null;
    final EventPagePreview preview = (
      card: card(''),
      opening: (
        from: originPath!,
        groupId: tournament.id,
        tourHint: hint,
        section: EventSection.games,
        round: null,
      ),
      primaryTour: null,
    );
    previews.update((values) => {...values, tabId: preview});
    bool stillOpening() =>
        previews.mounted &&
        identical(
          container.read(eventPreviewByTabProvider)[tabId]?.card,
          preview.card,
        ) &&
        container
            .read(desktopTabsProvider)
            .tabs
            .any((tab) => tab.id == tabId && tab.kind == TabKind.eventDetail);

    final canonical = await _resolveTournamentEvent(
      container,
      tournament,
      catalogTimeout: const Duration(seconds: 5),
      preview:
          hint != null && slug != null && slug.isNotEmpty
              ? (id: hint, slug: slug)
              : null,
      onPrimaryTour: (tour) {
        if (!stillOpening()) return;
        previews.update(
          (values) => {
            ...values,
            tabId: (
              card: preview.card,
              opening: preview.opening,
              primaryTour: tour,
            ),
          },
        );
      },
    );
    if (!stillOpening()) return;
    if (canonical != null) {
      cache.remove(tournament.id);
      cache[tournament.id] = (
        location: canonical.location,
        expires: DateTime.now().add(const Duration(minutes: 5)),
        primaryTour: canonical.tourId,
      );
      if (cache.length > 128) cache.remove(cache.keys.first);
      // Early selections belong to this visit only. The cached Home link
      // remains Games. Never transfer selections across a redirected tour.
      final target = canonical.location;
      final intent = container.read(eventPreviewByTabProvider)[tabId]?.opening;
      final keepIntent =
          intent != null &&
          (intent.section != EventSection.games || intent.round != null) &&
          target.section == EventSection.games &&
          target.coverage == null &&
          !target.combined &&
          (target.tour == null || target.tour == canonical.tourId);
      publish(
        keepIntent
            ? (
              slug: target.slug,
              section: intent.section,
              edition: target.edition,
              tour: target.tour,
              round: intent.round,
              coverage: null,
              combined: false,
            )
            : target,
        primaryTour: canonical.tourId,
      );
      return;
    }
  }

  container.read(tournamentByTabIdProvider.notifier).update((existing) {
    return <String, GroupEventCardModel>{...existing, tabId: tournament};
  });
  container.read(tournamentDetailSegmentByTabIdProvider(tabId).notifier).state =
      TournamentDetailSegment.games;
  // The mobile chain expects a `GroupBroadcast`. Synthesize a minimal one;
  // the downstream notifiers only depend on `id` to fetch tours.
  if (container.read(desktopTabsProvider).activeId == tabId) {
    container
        .read(selectedBroadcastModelProvider.notifier)
        .state = GroupBroadcast(
      id: tournament.id,
      createdAt: DateTime.now(),
      name: tournament.title,
      search: const <String>[],
    );
  }
  if (opensWithPreview) {
    final provisional =
        container.read(desktopTabsProvider).activeId == tabId
            ? container.read(desktopWebLocationProvider)
            : null;
    tabsNotifier.restoreBrowserRoute(
      tabId,
      DesktopTabRoute(kind: TabKind.tournamentDetail, title: tournament.title),
      activate: false,
    );
    container
        .read(eventPreviewByTabProvider.notifier)
        .update((values) => {...values}..remove(tabId));
    // The catalog did not answer: the broadcast workspace takes the
    // provisional entry's place instead of adding a Back step.
    final fallback = container.read(desktopWebLocationProvider);
    if (provisional != null && provisional != fallback) {
      container.read(eventCanonicalizationProvider.notifier).state = (
        tabId: tabId,
        from: provisional,
        to: fallback,
      );
    }
    return;
  }

  if (!hasBroadcast) return;
  try {
    final originalPath = container.read(desktopWebLocationProvider);
    final canonical =
        (await _resolveTournamentEvent(container, tournament))?.location;
    final active = container.read(desktopTabsProvider).active;
    if (canonical == null ||
        active?.id != tabId ||
        active?.kind != TabKind.tournamentDetail ||
        !identical(
          container.read(tournamentByTabIdProvider)[tabId],
          tournament,
        ) ||
        container.read(desktopWebLocationProvider) != originalPath) {
      return;
    }
    container
        .read(eventLocationByTabProvider.notifier)
        .update((values) => {...values, tabId: canonical});
    container.read(eventCanonicalizationProvider.notifier).state = (
      tabId: tabId,
      from: originalPath,
      to: eventLocationUri(canonical).toString(),
    );
    tabsNotifier.restoreBrowserRoute(
      tabId,
      DesktopTabRoute(kind: TabKind.eventDetail, title: tournament.title),
    );
  } catch (_) {
    // Keep the broadcast workspace usable when the catalog is unavailable.
  }
}
