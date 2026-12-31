import 'dart:async';
import 'dart:collection';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';

import 'package:chessever/desktop/state/desktop_tab_event_page.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:chessever/utils/event_time_control.dart';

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
        ({
          EventLocation location,
          DateTime expires,
          String primaryTour,
          List<OpenableSection> sections,
        })
      >{},
);

/// The sections of the events looked up so far, by event id: a card shows the
/// speed of the one being played without asking for it.
final eventSectionsProvider = StateProvider<Map<String, List<OpenableSection>>>(
  (_) => const {},
);

/// The time control an event's card names. An event that plays several, such
/// as Rapid & Blitz, stores only one of them; its card names the one of the
/// section being played, and none until the sections are known.
final eventCardSpeedProvider = Provider.autoDispose.family<
  String,
  ({String id, String title, String timeControl})
>((ref, event) {
  final sections = ref.watch(
    eventSectionsProvider.select((known) => known[event.id]),
  );
  if (sections == null) {
    return timeControlsNamedIn(event.title).length > 1 ? '' : event.timeControl;
  }
  if ({for (final section in sections) section.speed}.length < 2) {
    return event.timeControl;
  }
  final section = sectionToOpen(
    sections,
    now: DateTime.now(),
    liveTourIds: ref.watch(knownLiveTourIdsProvider),
  );
  return switch (section?.speed) {
    TimeControlBucket.classical => 'Standard',
    TimeControlBucket.rapid => 'Rapid',
    TimeControlBucket.blitz => 'Blitz',
    null => '',
  };
});

/// [event] with the time control its card names ([eventCardSpeedProvider]).
GroupEventCardModel watchEventCardSpeed(
  WidgetRef ref,
  GroupEventCardModel event,
) => event.copyWith(
  timeControl: ref.watch(
    eventCardSpeedProvider((
      id: event.id,
      title: event.title,
      timeControl: event.timeControl,
    )),
  ),
);

OpenableSection? _sectionToOpen(
  ProviderContainer container,
  List<OpenableSection> sections, {
  bool followsPick = true,
}) => sectionToOpen(
  sections,
  now: DateTime.now(),
  liveTourIds: container.read(knownLiveTourIdsProvider),
  pick:
      followsPick
          ? container
              .read(sectionPicksProvider)
              .among(sections.map((section) => section.id))
          : null,
);

/// A remembered address, unless it is old or names a section that is no
/// longer the one to open: the Rapid, once the Blitz has begun.
({EventLocation location, String primaryTour})? _rememberedAddress(
  ProviderContainer container,
  String groupId,
) {
  final known = container.read(_homeEventLocationsProvider)[groupId];
  if (known == null || !known.expires.isAfter(DateTime.now())) return null;
  final section = _sectionToOpen(container, known.sections);
  return section != null && section.id != known.primaryTour
      ? null
      : (location: known.location, primaryTour: known.primaryTour);
}

/// The group confirmed by Home's primary-tour lookup, valid only for this
/// tab, event and tour. It is not part of the URL or browser history.
typedef HomeEventSource =
    ({String slug, String? edition, String tourId, String groupId});
final homeEventSourceByTabProvider =
    StateProvider<Map<String, HomeEventSource>>((ref) => const {});

/// The event the Games pane last put in [tournamentByTabIdProvider] for a tab,
/// and the tour it was for. Another tour on screen, or another event held,
/// means that event is the one shown before.
final tournamentTourByTabIdProvider =
    StateProvider<Map<String, ({String event, String tour})>>((_) => const {});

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

typedef _ResolvedEvent =
    ({EventLocation location, String tourId, List<OpenableSection> sections});

Future<_ResolvedEvent?> _resolveTournamentEvent(
  ProviderContainer container,
  GroupEventCardModel tournament, {
  // The Events page is already on screen while this runs. Giving up early
  // tore that page down for the broadcast workspace whenever the website
  // took 5 s (it often does on a cold read), so the reader watched the
  // header, tabs and Section picker vanish and redraw in a different
  // layout. Wait as long as the reader's own request does (18 s).
  Duration catalogTimeout = const Duration(seconds: 20),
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
    final groups = container.read(groupBroadcastRepositoryProvider);
    var sections = const <OpenableSection>[];
    Future<({String id, String slug})?> findPrimary() async {
      // The stored picks load while the sections do.
      final picks = container.read(sectionPicksProvider).ready;
      try {
        sections = await groups.getOpenableSections(tournament.id);
        container
            .read(eventSectionsProvider.notifier)
            .update((known) => {...known, tournament.id: sections});
      } catch (_) {
        return groups.getPrimaryTourSlugAndId(tournament.id);
      }
      await picks;
      final section = _sectionToOpen(container, sections);
      return section == null ? null : (id: section.id, slug: section.slug);
    }

    final checkingPrimary = findPrimary().timeout(
      const Duration(milliseconds: 2500),
    );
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
    return location == null
        ? null
        : (location: location, tourId: primary.id, sections: sections);
  } catch (_) {
    return null;
  }
}

typedef _EventResolution =
    ({Future<String?> primaryTour, Future<_ResolvedEvent?> canonical});

final _eventResolutionsProvider = Provider((_) => <String, _EventResolution>{});

/// Finds an event's address, or joins the lookup already running for it, and
/// remembers a found address for the next opening.
_EventResolution _eventResolution(
  ProviderContainer container,
  GroupEventCardModel tournament, {
  ({String id, String slug})? preview,
}) {
  final running = container.read(_eventResolutionsProvider);
  final cache = container.read(_homeEventLocationsProvider);
  if (running[tournament.id] case final current?) return current;
  final primary = Completer<String?>();
  final canonical = _resolveTournamentEvent(
    container,
    tournament,
    preview: preview,
    onPrimaryTour: primary.complete,
  ).then((found) {
    if (!primary.isCompleted) primary.complete(null);
    running.remove(tournament.id);
    if (found != null) {
      cache.remove(tournament.id);
      cache[tournament.id] = (
        location: found.location,
        expires: DateTime.now().add(const Duration(minutes: 30)),
        primaryTour: found.tourId,
        sections: found.sections,
      );
      if (cache.length > 128) cache.remove(cache.keys.first);
    }
    return found;
  });
  return running[tournament.id] = (
    primaryTour: primary.future,
    canonical: canonical,
  );
}

/// The section a link to [event] names: the one being played, whatever this
/// reader picked for themselves.
Future<OpenableSection?> sectionForLink(
  ProviderContainer container,
  GroupEventCardModel event,
) async {
  final sections =
      container.read(eventSectionsProvider)[event.id] ??
      await container
          .read(groupBroadcastRepositoryProvider)
          .getOpenableSections(event.id);
  return _sectionToOpen(container, sections, followsPick: false);
}

/// Finds the addresses of event cards the reader is looking at, so opening
/// one changes the address bar with the click. The website can take seconds
/// to find an address nobody asked for recently.
final eventAddressWarmupProvider = Provider(
  (ref) => EventAddressWarmup(ref.container),
);

class EventAddressWarmup {
  EventAddressWarmup(this._container);

  /// Long enough that cards passed while scrolling are not looked up.
  static const delay = Duration(milliseconds: 500);

  // The website answers a burst of lookups with errors.
  static const _maxRunning = 2;

  final ProviderContainer _container;
  final _queue = Queue<(GroupEventCardModel, bool Function())>();
  int _running = 0;

  /// [wanted] is asked again when the lookup's turn comes.
  void request(GroupEventCardModel tournament, bool Function() wanted) {
    if (tournament.eventSource != EventSource.lichessBroadcast) return;
    _queue.add((tournament, wanted));
    _next();
  }

  bool _known(String id) =>
      _container.read(_eventResolutionsProvider).containsKey(id) ||
      _rememberedAddress(_container, id) != null;

  void _next() {
    while (_running < _maxRunning && _queue.isNotEmpty) {
      final (tournament, wanted) = _queue.removeFirst();
      if (!wanted() || _known(tournament.id)) continue;
      _running++;
      unawaited(
        _eventResolution(_container, tournament).canonical.whenComplete(() {
          _running--;
          _next();
        }),
      );
    }
  }
}

/// The one way to open an event. Every caller (Home's For You and Current /
/// Past lists, global search, Countrymen, the calendar, player profiles, the
/// smart-event pane) goes through here, so the same event always lands on the
/// same view with the same address:
/// 1. A broadcast opens the Events page (`TabKind.eventDetail`) at once,
///    showing the card and a provisional address while its canonical
///    `/events/<slug>` location resolves; the canonical address then replaces
///    that entry. Only when the catalog cannot answer does the tab fall back
///    to the broadcast workspace;
/// 2. A community (calendar) event, which has no Events page, opens the
///    Tournament-Detail pane;
/// 3. Plain activation navigates the current tab, matching browser "same tab"
///    route semantics; explicit new-tab activation (Cmd/Ctrl-click, context
///    menu, etc.) opens a separate tab;
/// 4. The Tournament-Detail path stores [tournament] in the per-tab map and
///    feeds [tournament.id] into mobile's [selectedBroadcastModelProvider],
///    which is what kicks the `tourDetailScreenProvider` chain (rounds,
///    games, standings) into life.
///
/// A search row may carry only part of an event (no dates, no category, no
/// artwork). That is enough: the event is resolved by its id to the same
/// canonical location a Home card resolves to, and the Events page reads
/// everything else from there.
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
}) async {
  WebEvent.eventSelect.track(WebPlacement.event);
  final context = ref.context;
  final container = ProviderScope.containerOf(context, listen: false);
  final tabsNotifier = ref.read(desktopTabsProvider.notifier);
  final hasBroadcast = tournament.eventSource == EventSource.lichessBroadcast;
  final opensWithPreview = hasBroadcast;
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
    final cached = _rememberedAddress(container, tournament.id);
    final locations = container.read(eventLocationByTabProvider.notifier);
    final previews = container.read(eventPreviewByTabProvider.notifier);
    HomeEventSource homeSource(EventLocation location, String primaryTour) => (
      slug: location.slug,
      edition: location.edition,
      tourId: primaryTour,
      groupId: tournament.id,
    );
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
            (sources) => {...sources, tabId: homeSource(location, primaryTour)},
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

    if (cached != null) {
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
    // The tab may still hold the event it showed before. That one is kept in
    // the tab's history; until this address is known the tab has none, or the
    // next lookup, title or Back step would take this page for the old event.
    if (container.read(eventLocationByTabProvider).containsKey(tabId)) {
      locations.update((values) => {...values}..remove(tabId));
    }
    if (container.read(homeEventSourceByTabProvider).containsKey(tabId)) {
      container
          .read(homeEventSourceByTabProvider.notifier)
          .update((sources) => {...sources}..remove(tabId));
    }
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

    // The reader may press Back before the address is known. The opening
    // then waits in the tab's history, and Forward must find it resolved.
    bool isThisOpening(DesktopTabRoute route) =>
        identical(route.page?.preview?.card, preview.card);
    EventPagePreview? waitingInHistory() {
      if (!previews.mounted) return null;
      final tab =
          container
              .read(desktopTabsProvider)
              .tabs
              .where((tab) => tab.id == tabId)
              .firstOrNull;
      return [
        ...?tab?.backHistory,
        ...?tab?.forwardHistory,
      ].where(isThisOpening).firstOrNull?.page?.preview;
    }

    void updateWaiting(DesktopTabRoute Function(DesktopTabRoute) change) =>
        tabsNotifier.updateHistory(
          tabId,
          (route) => isThisOpening(route) ? change(route) : route,
        );

    void showPrimaryTour(String tour) {
      if (!stillOpening()) {
        final waiting = waitingInHistory();
        if (waiting == null) return;
        updateWaiting(
          (route) => DesktopTabRoute(
            kind: route.kind,
            title: route.title,
            subtitle: route.subtitle,
            page: DesktopTabEventPage(
              preview: (
                card: waiting.card,
                opening: waiting.opening,
                primaryTour: tour,
              ),
            ),
          ),
        );
        return;
      }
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
    }

    final resolution = _eventResolution(
      container,
      tournament,
      preview:
          hint != null && slug != null && slug.isNotEmpty
              ? (id: hint, slug: slug)
              : null,
    );
    unawaited(
      resolution.primaryTour.then((tour) {
        if (tour != null) showPrimaryTour(tour);
      }),
    );
    final canonical = await resolution.canonical;
    final showing = stillOpening();
    final waiting = showing ? null : waitingInHistory();
    if (!showing && waiting == null) return;
    if (canonical != null) {
      // Early selections belong to this visit only. The cached Home link
      // remains Games. Never transfer selections across a redirected tour.
      final target = canonical.location;
      final intent =
          showing
              ? container.read(eventPreviewByTabProvider)[tabId]?.opening
              : waiting?.opening;
      final keepIntent =
          intent != null &&
          (intent.section != EventSection.games || intent.round != null) &&
          target.section == EventSection.games &&
          target.coverage == null &&
          !target.combined &&
          (target.tour == null || target.tour == canonical.tourId);
      final EventLocation resolved =
          keepIntent
              ? (
                slug: target.slug,
                section: intent.section,
                edition: target.edition,
                tour: target.tour,
                round: intent.round,
                coverage:
                    intent.section == EventSection.players &&
                            (tournament.tourEventCategory ==
                                    TourEventCategory.live ||
                                tournament.tourEventCategory ==
                                    TourEventCategory.completed)
                        ? 'standings'
                        : null,
                combined: false,
              )
              : target;
      if (showing) {
        publish(resolved, primaryTour: canonical.tourId);
      } else {
        updateWaiting(
          (route) => DesktopTabRoute(
            kind: route.kind,
            title: route.title,
            subtitle: route.subtitle,
            page: DesktopTabEventPage(
              location: resolved,
              preview: (
                card: card(resolved.slug),
                opening: null,
                primaryTour: canonical.tourId,
              ),
              home: homeSource(resolved, canonical.tourId),
            ),
          ),
        );
      }
      return;
    }
    if (!showing) {
      // No address: Forward opens the broadcast workspace instead.
      updateWaiting(
        (_) => DesktopTabRoute(
          kind: TabKind.tournamentDetail,
          title: tournament.title,
          page: DesktopTabEventPage(tournament: tournament),
        ),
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
  }
}
