import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/events/event_detail_request.dart';
import 'package:chessever/desktop/events/event_players.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart'
    show desktopWebPushNextLocationProvider;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:chessever/widgets/event_card/event_next_round_provider.dart'
    show isLateStart;

enum EventDirectoryFilter {
  // Keep shared URLs compatible with existing /events links.
  all('Major Events'),
  fide('All Events'),
  chesscom('Chess.com');

  const EventDirectoryFilter(this.label);
  final String label;
}

enum EventPeriod {
  past('Past'),
  current('Current'),
  upcoming('Upcoming');

  const EventPeriod(this.label);
  final String label;
}

typedef EventDirectorySelection =
    ({
      EventDirectoryFilter filter,
      EventPeriod period,
      String query,
      String? date,
      String? month,
      int page,
      // The Chess.com choice alone: one series, the prize money leaderboard
      // instead of a list of events, and the year of an older shared link.
      String? series,
      bool leaderboard,
      String? year,
    });

const EventDirectorySelection defaultEventDirectory = (
  filter: EventDirectoryFilter.all,
  period: EventPeriod.current,
  query: '',
  date: null,
  month: null,
  page: 0,
  series: null,
  leaderboard: false,
  year: null,
);

EventDirectorySelection parseEventDirectory(Uri uri) {
  final query = uri.queryParameters;
  // The Chess.com choice lives at /events/chesscom, the address its results
  // and earnings have always had.
  final chesscom = chesscomArchiveLocation(
    query['filter'] == 'chesscom'
        ? uri.replace(path: chesscomArchiveRoot)
        : uri,
  );
  final leaderboard = chesscom?.view == ChesscomArchiveView.earnings;
  final rawDate = query['date'];
  final parsed = rawDate == null ? null : DateTime.tryParse(rawDate);
  final date =
      parsed != null &&
              RegExp(r'^[1-9]\d{3}-\d{2}-\d{2}$').hasMatch(rawDate!) &&
              parsed.toIso8601String().startsWith(rawDate)
          ? rawDate
          : null;
  // Exact dates remain valid for previously shared calendar links.
  final rawMonth = query['month'];
  final month =
      date == null &&
              rawMonth != null &&
              RegExp(r'^[1-9]\d{3}-(0[1-9]|1[0-2])$').hasMatch(rawMonth)
          ? rawMonth
          : null;
  final now = DateTime.now().toUtc();
  final period = switch (query['status'] ?? query['tab']) {
    _ when leaderboard => EventPeriod.current,
    _ when chesscom?.view == ChesscomArchiveView.results => EventPeriod.past,
    'past' => EventPeriod.past,
    'upcoming' => EventPeriod.upcoming,
    null when date != null => eventPeriodForDay(date, now),
    null when month != null =>
      month.compareTo(now.toIso8601String().substring(0, 7)) < 0
          ? EventPeriod.past
          : EventPeriod.upcoming,
    _ => EventPeriod.current,
  };
  final rawPage = query['page'] ?? '';
  final rawYear = query['year'] ?? '';
  final selectedMonth = period == EventPeriod.current ? null : month;
  final year =
      (leaderboard ||
                  chesscom != null &&
                      period == EventPeriod.past &&
                      date == null &&
                      selectedMonth == null) &&
              RegExp(r'^[1-9]\d{3}$').hasMatch(rawYear)
          ? rawYear
          : null;
  return (
    filter: switch (query['filter']) {
      _ when chesscom != null => EventDirectoryFilter.chesscom,
      'fide' => EventDirectoryFilter.fide,
      _ => EventDirectoryFilter.all,
    },
    period: period,
    query: String.fromCharCodes((query['q'] ?? '').trim().runes.take(100)),
    date: leaderboard ? null : date,
    month: selectedMonth,
    page:
        !leaderboard && RegExp(r'^\d{1,4}$').hasMatch(rawPage)
            ? int.parse(rawPage)
            : 0,
    series: chesscom?.series,
    leaderboard: leaderboard,
    year: year,
  );
}

EventPeriod eventPeriodForDay(String day, DateTime now) {
  final today = now.toUtc().toIso8601String().substring(0, 10);
  if (day == today) return EventPeriod.current;
  return day.compareTo(today) < 0 ? EventPeriod.past : EventPeriod.upcoming;
}

Map<String, String> eventDirectoryQuery(EventDirectorySelection selection) => {
  // Keep the category explicit. The public directory's default is Event Hub.
  'filter': selection.filter.name,
  if (selection.period != EventPeriod.current || selection.date != null)
    'status': selection.period.name,
  if (selection.query.isNotEmpty) 'q': selection.query,
  if (selection.date case final date?) 'date': date,
  if (selection.month case final month?) 'month': month,
  if (selection.page > 0) 'page': '${selection.page}',
  if (selection.series case final series?) 'series': series,
  if (selection.year case final year?) 'year': year,
};

Uri _path(List<String> segments, Map<String, String> query) => Uri(
  pathSegments: ['', ...segments],
  queryParameters: query.isEmpty ? null : query,
);

Uri eventDirectoryUri(EventDirectorySelection selection) {
  final query = eventDirectoryQuery(selection);
  if (selection.filter != EventDirectoryFilter.chesscom) {
    return _path(['events'], query);
  }
  final view =
      selection.leaderboard
          ? ChesscomArchiveView.earnings
          : selection.period == EventPeriod.past
          ? ChesscomArchiveView.results
          : ChesscomArchiveView.overview;
  query.remove('filter');
  // The website serves an address of its own only for the archive's series;
  // on any other, a reload would find no page.
  final own = chesscomArchiveSeries.contains(selection.series);
  if (own) query.remove('series');
  if (view != ChesscomArchiveView.overview) query.remove('status');
  return Uri(
    path: chesscomArchivePath(view, own ? selection.series : null),
    queryParameters: query.isEmpty ? null : query,
  );
}

/// The old broadcast and calendar indexes are views of the same catalog.
EventDirectorySelection? legacyEventDirectory(Uri uri) {
  final path =
      uri.path.endsWith('/')
          ? uri.path.substring(0, uri.path.length - 1)
          : uri.path;
  if (chesscomArchiveLocation(uri) case final chesscom?) {
    return chesscom.detail == null ? parseEventDirectory(uri) : null;
  }
  final query = uri.queryParameters;
  final filter = switch (path) {
    '/events' => query['filter'],
    '/event' ||
    '/broadcast/hubs' ||
    '/broadcast' ||
    '/broadcasts' => query['filter'] ?? 'all',
    '/calendar' => 'fide',
    _ => null,
  };
  if (!const {
    '/events',
    '/event',
    '/broadcast',
    '/broadcasts',
    '/broadcast/hubs',
    '/calendar',
  }.contains(path)) {
    return null;
  }
  return parseEventDirectory(
    Uri(
      path: '/events',
      queryParameters: {...query, if (filter != null) 'filter': filter},
    ),
  );
}

/// Calendar identities without a published hub still have a canonical Events URL.
EventLocation? calendarEventFallback(Uri uri) {
  final parts = uri.pathSegments;
  if (parts.length != 3 || parts.first != 'calendar') return null;
  final identity = parts[2];
  final slug = switch (identity) {
    _ when RegExp(r'^fide-[0-9]+$').hasMatch(identity) => 'calendar~$identity',
    _ when RegExp(r'^date-\d{4}-\d{2}-\d{2}$').hasMatch(identity) =>
      'calendar~${parts[1]}~${identity.substring(5)}',
    _ => null,
  };
  return slug == null
      ? null
      : parseEventLocation(_path(['events', slug, 'about'], const {}));
}

enum EventSection {
  about('About'),
  games('Games'),
  players('Players'),
  results('Results'),
  schedule('Schedule'),
  news('News');

  const EventSection(this.label);

  final String label;
}

typedef EventLocation =
    ({
      String slug,
      EventSection? section,
      String? edition,
      String? tour,
      String? round,
      String? coverage,
      bool combined,
    });

// A direct player-list link stays on the list. The in-app participant tab
// starts with no coverage and follows play into Standings.
extension EventPlayerList on EventLocation {
  bool get isPlayerList =>
      section == EventSection.players && coverage == 'players';
}

// Public tab paths backed by a different section in the Events API.
const _eventPanels = {
  'bracket': EventSection.games,
  'board-prizes': EventSection.games,
  'standings': EventSection.games,
  'player-standings': EventSection.games,
};

EventLocation? parseEventLocation(Uri uri) {
  final parts = uri.pathSegments;
  if (parts.length < 2 || parts.length > 3 || parts.first != 'events') {
    return null;
  }
  final slug = parts[1];
  if (slug.isEmpty || slug == 'chesscom' || slug.contains('/')) return null;
  final query = uri.queryParameters;
  final path = parts.elementAtOrNull(2);
  final view = path == 'roster' ? 'players' : path;
  final panel = _eventPanels[view];
  final requestedSection =
      panel ??
      switch (view) {
        null => switch (query['tab']) {
          'home' || 'about' => EventSection.about,
          _ => null,
        },
        'home' => EventSection.about,
        _ => EventSection.values.asNameMap()[view],
      };
  if (view != null && requestedSection == null) return null;
  final tab = query['tab'];
  final coverage = switch (view) {
    'players' || 'player-standings' => 'players',
    _ when panel != null => view,
    _
        when requestedSection == EventSection.games &&
            (tab == 'players' || tab == 'about') =>
      tab,
    _ when requestedSection != null && _eventPanels[tab] == requestedSection =>
      tab,
    _ => null,
  };
  // The participant tab keeps its catalog request when play starts.
  // Combined standings belong to Games and span multiple tours.
  final section =
      coverage == 'standings' && query['combined'] != '1'
          ? EventSection.players
          : requestedSection;
  return (
    slug: slug,
    section: section,
    edition: query['edition'],
    tour: query['tour'],
    round:
        section == EventSection.games || section == EventSection.players
            ? query['round']
            : null,
    coverage: coverage,
    combined: section == EventSection.games && query['combined'] == '1',
  );
}

Uri eventLocationUri(EventLocation location) {
  final coverage = location.coverage;
  // /players is the main participant page. Team events also have
  // individual standings, called "players" in Games coverage.
  final view =
      location.section == EventSection.games && coverage == 'players'
          ? 'player-standings'
          : coverage;
  final panel =
      location.section != null && _eventPanels[view] == location.section ||
      location.isPlayerList ||
      location.section == EventSection.players && coverage == 'standings';
  return _path(
    [
      'events',
      location.slug,
      if (location.section case final section?) panel ? view! : section.name,
    ],
    {
      if (location.edition case final edition?) 'edition': edition,
      if (location.tour case final tour?) 'tour': tour,
      if (location.round case final round?) 'round': round,
      if (!panel && coverage != null) 'tab': coverage,
      if (location.combined) 'combined': '1',
    },
  );
}

EventLocation selectEventSection(
  EventLocation location,
  EventSection section,
) => (
  slug: location.slug,
  section: section,
  edition: location.edition,
  tour: location.tour,
  round:
      section == EventSection.games || section == EventSection.players
          ? location.round
          : null,
  coverage: null,
  combined: section == EventSection.games && location.combined,
);

EventLocation eventCoverageLocation(
  EventLocation location,
  String tab, {
  bool started = false,
}) => (
  slug: location.slug,
  section:
      tab == 'standings' || tab == 'roster'
          ? EventSection.players
          : EventSection.games,
  edition: location.edition,
  tour: location.tour,
  round: tab == 'roster' ? null : location.round,
  coverage: switch (tab) {
    'roster' => 'players',
    'standings' when !started => null,
    _ => tab,
  },
  combined: false,
);

EventLocation standingsPanel(EventLocation location) => (
  slug: location.slug,
  section: EventSection.games,
  edition: location.edition,
  tour: location.tour,
  round: location.round,
  coverage: 'standings',
  combined: false,
);

final eventDirectoryByTabProvider =
    StateProvider<Map<String, EventDirectorySelection>>((_) => const {});

/// The Events tabs that show their list on the globe (`view=globe`).
final eventGlobeByTabProvider = StateProvider<Map<String, bool>>(
  (_) => const {},
);
final eventLocationByTabProvider = StateProvider<Map<String, EventLocation>>(
  (_) => const {},
);

/// Home owns the group before the website has supplied its address. A featured
/// game's tour is only a hint for the round list, never the selected section.
typedef HomeEventOpening =
    ({
      String from,
      String groupId,
      String? tourHint,
      EventSection section,
      String? round,
    });
typedef EventPagePreview =
    ({EventCardData card, HomeEventOpening? opening, String? primaryTour});

final eventPreviewByTabProvider = StateProvider<Map<String, EventPagePreview>>(
  (_) => const {},
);

/// A server-resolved alias or live-event redirect should replace the current
/// browser entry. A reader switching from About to Games gets a new entry.
final eventCanonicalizationProvider =
    StateProvider<({String tabId, String from, String to})?>((_) => null);

/// Whether [next] is another edition than the one on screen, when the address
/// of the page being left does not name its own ([shown]). Two addresses that
/// both name one are told apart by the browser history itself.
bool opensAnotherEdition(
  EventLocation previous,
  EventLocation next, {
  required String? shown,
}) =>
    previous.slug == next.slug &&
    previous.edition == null &&
    next.edition != null &&
    shown != null &&
    next.edition != shown;

String openEventLocation(
  ProviderContainer container,
  EventLocation location, {
  bool reuseEvent = true,
  bool focus = true,
  EventCardData? card,
}) {
  final tabs = container.read(desktopTabsProvider.notifier);
  final locations = container.read(eventLocationByTabProvider);
  final existing =
      reuseEvent
          ? container
              .read(desktopTabsProvider)
              .tabs
              .where(
                (tab) =>
                    tab.kind == TabKind.eventDetail &&
                    locations[tab.id]?.slug == location.slug,
              )
              .firstOrNull
          : null;
  final id =
      existing?.id ??
      tabs.open(
        TabKind.eventDetail,
        title: card?.title,
        reuseExisting: false,
        focus: focus,
      );
  container
      .read(eventLocationByTabProvider.notifier)
      .update((values) => {...values, id: location});
  container
      .read(eventPreviewByTabProvider.notifier)
      .update(
        (values) =>
            card == null
                ? ({...values}..remove(id))
                : {
                  ...values,
                  id: (card: card, opening: null, primaryTour: null),
                },
      );
  if (focus && existing != null) {
    final previous = locations[id]!;
    final shown = eventDetailsProvider(detailsForEvent(previous));
    if (container.read(desktopTabsProvider).activeId == id &&
        container.exists(shown) &&
        opensAnotherEdition(
          previous,
          location,
          shown: container.read(shown).valueOrNull?.edition,
        )) {
      container.read(desktopWebPushNextLocationProvider.notifier).state = true;
    }
    tabs.activate(id);
  }
  return id;
}

class EventCardData {
  EventCardData(Map<String, dynamic> json, {int? timelineRenderedAt})
    : slug = json['slug'] as String,
      title = json['title'] as String,
      state = json['state'] as String,
      start = json['start'] as String?,
      startsAt = json['startsAt'] as String?,
      end = json['end'] as String?,
      location = json['location'] as String?,
      venue = json['venue'] as String?,
      edition = json['editionId'] as String?,
      image = json['image'] as String?,
      groupIds =
          (json['groupIds'] as List?)?.whereType<String>().toList() ?? const [],
      _opening = switch ((
        timelineRenderedAt,
        json['openingTourId'],
        json['groupIds'],
        json.containsKey('openingGroupSize') ? json['openingGroupSize'] : 1,
      )) {
        (int time, String tour, [String group], int size)
            when size > 0 && _id.hasMatch(tour) && _id.hasMatch(group) =>
          (time: time, tour: tour, size: size),
        _ => null,
      },
      maxAvgElo = (json['maxAvgElo'] as num?)?.round() ?? 0,
      pinnedAt = DateTime.tryParse(json['pinnedAt'] as String? ?? ''),
      winner = switch (json['winner']) {
        {'name': final String name} && final Map winner => (
          name: name,
          title: winner['title'] as String?,
          federation: winner['federation'] as String?,
        ),
        _ => null,
      },
      section = EventSection.values.asNameMap()[json['section']],
      round = json['round'] as String?,
      nextRoundAt = json['nextRoundAt'] as String?,
      nextRoundDateOnly = json['nextRoundDateOnly'] == true;

  const EventCardData.preview({
    required this.slug,
    required this.title,
    required this.state,
    this.start,
    this.end,
    this.location,
    this.image,
  }) : startsAt = null,
       venue = null,
       groupIds = const [],
       _opening = null,
       maxAvgElo = 0,
       pinnedAt = null,
       winner = null,
       section = null,
       round = null,
       nextRoundAt = null,
       nextRoundDateOnly = false,
       edition = null;

  final String slug;
  final String title;
  final String state;
  final String? start;
  final String? startsAt;
  final String? round;
  final String? nextRoundAt;

  /// The next round's day is known, its time is not.
  final bool nextRoundDateOnly;
  final String? end;
  final String? location;

  /// Where an event without a picture is played, for its flag.
  final String? venue;
  final String? edition;
  final String? image;
  final List<String> groupIds;
  final ({int time, String tour, int size})? _opening;
  // An older server nominates only single-section events. Never infer the
  // size from the client's group list, which can be stale or incomplete.
  int? get openingGroupSize => _opening?.size;
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,200}$');

  // Check at selection time. A directory tab can outlive its server snapshot.
  String? openingTourAt(DateTime now) {
    final hint = _opening;
    if (hint == null ||
        state != 'live' ||
        edition != null ||
        !_id.hasMatch(slug)) {
      return null;
    }
    final age = now.millisecondsSinceEpoch - hint.time;
    return age >= 0 && age <= Duration.millisecondsPerMinute ? hint.tour : null;
  }

  final int maxAvgElo;
  final DateTime? pinnedAt;

  /// Where the card opens its event, when not on the event's own first page.
  final EventSection? section;

  /// Who won a finished edition, when its result is recorded.
  final ({String name, String? title, String? federation})? winner;

  /// Whether the next round's planned start, [next], has passed and the round
  /// is still to come. A day without a time is never late.
  bool isLateAt(DateTime next, DateTime now) =>
      state == 'current' && !nextRoundDateOnly && isLateStart(next, now);

  /// The shared Live rule ([isEventLive]) for this card: the server's
  /// `live`, or one of its groups among [liveEventIds]. The server reads
  /// only the settings ledger, which misses events our own broadcasting
  /// service streams between their games.
  bool isLiveAmong(Set<String> liveEventIds) => isEventLive(
    serverState: state,
    eventIds: groupIds,
    liveEventIds: liveEventIds,
  );
}

/// The server clock is UTC. Regroup after combining pages, using the device's
/// calendar boundaries (including 23- and 25-hour days).
///
/// [liveEventIds] applies the shared Live rule ([EventCardData.isLiveAmong]),
/// so an event the server's ledger misses still leads under "Live now".
Map<String, List<EventCardData>> currentEventGroups(
  Iterable<EventCardData> cards,
  DateTime now, {
  Set<String> liveEventIds = const {},
}) {
  final local = now.toLocal();
  final tomorrow = DateTime(local.year, local.month, local.day + 1);
  final afterTomorrow = DateTime(local.year, local.month, local.day + 2);
  final pinned = <EventCardData>[];
  final live = <EventCardData>[];
  final today = <EventCardData>[];
  final nextDay = <EventCardData>[];
  final rest = <EventCardData>[];
  for (final card in cards) {
    if (card.pinnedAt != null) {
      pinned.add(card);
      continue;
    }
    if (card.isLiveAmong(liveEventIds)) {
      live.add(card);
      continue;
    }
    final next = DateTime.tryParse(card.nextRoundAt ?? '');
    if (next != null && card.isLateAt(next, now)) {
      today.add(card);
    } else if (next == null ||
        !next.isAfter(now) ||
        !next.isBefore(afterTomorrow)) {
      rest.add(card);
    } else if (next.isBefore(tomorrow)) {
      today.add(card);
    } else {
      nextDay.add(card);
    }
  }
  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : a.slug.compareTo(b.slug);
  });
  // The timeline already orders the next starts, including across UTC midnight.
  return {
    if (pinned.isNotEmpty) 'Pinned': pinned,
    if (live.isNotEmpty) 'Live now': live,
    if (today.isNotEmpty) 'Playing later today': today,
    if (nextDay.isNotEmpty) 'Playing tomorrow': nextDay,
    if (rest.isNotEmpty) 'Between rounds': rest,
  };
}

// Convert only an unambiguous timestamp. Editorial date-only entries and
// venue-local schedule text must retain their original calendar dates.
List<String> localScheduleCells(List<String> cells) {
  if (cells.length < 2 ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(cells[0]) ||
      !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d UTC$').hasMatch(cells[1])) {
    return cells;
  }
  final instant = DateTime.tryParse(
    '${cells[0]}T${cells[1].substring(0, 5)}:00Z',
  );
  if (instant == null || !instant.toIso8601String().startsWith(cells[0])) {
    return cells;
  }
  final local = instant.toLocal().toIso8601String();
  return [local.substring(0, 10), local.substring(11, 16), ...cells.skip(2)];
}

class EventDirectoryPage {
  EventDirectoryPage(Map<String, dynamic> json, {this.timelineRenderedAt})
    : groups = {
        for (final group in _objects(json['groups']))
          group['title'] as String: [
            for (final card in _objects(group['cards']))
              EventCardData(card, timelineRenderedAt: timelineRenderedAt),
          ],
      },
      nextPage = json['nextPage'] as int?,
      globe = json['globe'] != false;

  final Map<String, List<EventCardData>> groups;

  /// The globe's off switch: the site's Worker says so in the list itself, so
  /// it needs no build and no request of its own (docs/agents/web.md).
  final bool globe;
  final int? nextPage;
  final int? timelineRenderedAt;

  // Older deployments return a single combined page. Never leak Upcoming
  // into Current (or present an ongoing event as a future start) on rollout.
  factory EventDirectoryPage.forPeriod(
    Map<String, dynamic> json,
    EventPeriod period, {
    DateTime? now,
  }) {
    if (json['view'] == 'timeline' || period == EventPeriod.past) {
      return EventDirectoryPage(
        json,
        timelineRenderedAt:
            period == EventPeriod.current && json['renderedAt'] is int
                ? json['renderedAt'] as int
                : null,
      );
    }
    final instant = (now ?? DateTime.now()).toUtc();
    final today = instant.toIso8601String().substring(0, 10);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final group in _objects(json['groups'])) {
      for (final card in _objects(group['cards'])) {
        final start = (card['start'] as String?)?.split('T').first;
        final end = (card['end'] as String?)?.split('T').first;
        final opening = DateTime.tryParse(card['startsAt'] as String? ?? '');
        final live = card['state'] == 'live';
        final ongoing =
            live ||
            card['state'] == 'current' ||
            ((end == null || end.compareTo(today) >= 0) &&
                (opening != null
                    ? !opening.isAfter(instant)
                    : start != null && start.compareTo(today) <= 0));
        if (ongoing != (period == EventPeriod.current)) continue;
        final label =
            live
                ? 'Live now'
                : ongoing
                ? 'Between rounds'
                : 'Upcoming';
        (groups[label] ??= []).add({
          ...card,
          if (ongoing && !live) 'state': 'current',
        });
      }
    }
    return EventDirectoryPage({
      ...json,
      'groups': [
        for (final entry in groups.entries)
          {'title': entry.key, 'cards': entry.value},
      ],
    });
  }
}

class EventDetails {
  EventDetails(Map<String, dynamic> json)
    : card = EventCardData(json['card'] as Map<String, dynamic>),
      sections =
          (json['sections'] as List)
              .map((name) => EventSection.values.asNameMap()[name])
              .whereType<EventSection>()
              .toList(),
      initialSection =
          json['initialSection'] == 'games'
              ? EventSection.games
              : EventSection.about,
      editions = _objects(json['editions']),
      tours = _objects(json['tours']),
      sectionCount = (json['tours'] as List?)?.length,
      rounds = _objects(json['rounds']),
      entries = _objects(json['entries']),
      players = EventPlayers.parse(json['players']),
      hasPlayerRoster = json['hasPlayerRoster'] == true,
      hasPublishedResults = json['hasPublishedResults'] == true,
      partnerNewsUnavailable = json['partnerNewsUnavailable'] == true,
      edition = json['edition'] as String?,
      tour = json['tour'] as String?,
      canCombine = json['canCombine'] == true,
      isSeries =
          json['isSeries'] as bool? ?? _objects(json['editions']).isNotEmpty,
      nextEditionLabel = json['nextEditionLabel'] as String?,
      nextEditionHref = json['nextEditionHref'] as String?,
      latestSeriesWinner = json['latestSeriesWinner'] as Map<String, dynamic>?,
      selectedEditionLabel = json['selectedEditionLabel'] as String?,
      ticketUrl = json['ticketUrl'] as String?,
      boardPrizes = json['boardPrizes'] as Map<String, dynamic>?,
      keepsStandings = false,
      coverage =
          (json['coverage'] as List? ?? const []).whereType<String>().toList() {
    // Games supplies the ordered tab list. Other sections return an empty
    // list, even for a tour that supports Bracket or Board Prizes.
    final tour = this.tour;
    if (tour != null &&
        coverage.isNotEmpty &&
        sections.contains(EventSection.games)) {
      final key = _coverageKey(card.slug, edition, tour);
      if (coverage.contains('bracket') || coverage.contains('board-prizes')) {
        _panelTabsByTour[key] = List.unmodifiable(coverage);
      } else {
        _panelTabsByTour.remove(key);
      }
    }
  }

  /// The page drawn from the broadcast records the app already holds, while
  /// the website's catalog is still loading. [tours] are the group's
  /// sections, so the Section picker is in place from the first frame.
  const EventDetails.broadcastPreview({
    required this.card,
    required this.edition,
    required String this.tour,
    required this.rounds,
    required this.entries,
    this.tours = const [],
    this.canCombine = false,
    this.sectionCount,
    this.keepsStandings = false,
  }) : sections = const [
         EventSection.about,
         EventSection.games,
         EventSection.schedule,
       ],
       initialSection = EventSection.games,
       editions = const [],
       players = null,
       hasPlayerRoster = false,
       hasPublishedResults = false,
       partnerNewsUnavailable = false,
       coverage = const [],
       isSeries = false,
       nextEditionLabel = null,
       nextEditionHref = null,
       latestSeriesWinner = null,
       selectedEditionLabel = null,
       ticketUrl = null,
       boardPrizes = null;

  /// This event as it was just shown, on another of its sections. Everything
  /// the sections share stays; what belongs to one of them is left out.
  /// [keepsStandings] while the section's rounds are still being read.
  EventDetails.onSection(
    EventDetails event, {
    required String this.tour,
    required this.rounds,
    this.entries = const [],
    this.keepsStandings = false,
  }) : card = event.card,
       sections = event.sections,
       initialSection = event.initialSection,
       editions = event.editions,
       tours = event.tours,
       sectionCount = event.sectionCount,
       players = null,
       hasPlayerRoster = event.hasPlayerRoster,
       hasPublishedResults = event.hasPublishedResults,
       partnerNewsUnavailable = false,
       edition = event.edition,
       coverage = tour == event.tour ? event.coverage : const [],
       canCombine = event.canCombine,
       isSeries = event.isSeries,
       nextEditionLabel = event.nextEditionLabel,
       nextEditionHref = event.nextEditionHref,
       latestSeriesWinner = event.latestSeriesWinner,
       selectedEditionLabel = event.selectedEditionLabel,
       ticketUrl = event.ticketUrl,
       boardPrizes = null;

  /// This event with sections that were [added] after the website answered,
  /// ahead of the ones it lists. A series keeps the website's own choice.
  EventDetails withAddedSections(List<Tour> added) {
    if (isSeries || !tours.any((item) => item['id'] == tour)) return this;
    final missing = [
      for (final section in added)
        if (section.id.isNotEmpty &&
            section.slug.isNotEmpty &&
            !tours.any((item) => item['id'] == section.id))
          section,
    ];
    return missing.isEmpty
        ? this
        : EventDetails._withTours(this, [
          for (final section in missing)
            {'id': section.id, 'slug': section.slug, 'title': section.name},
          ...tours,
        ]);
  }

  EventDetails._withTours(EventDetails event, this.tours)
    : card = event.card,
      sections = event.sections,
      initialSection = event.initialSection,
      editions = event.editions,
      sectionCount = tours.length,
      rounds = event.rounds,
      entries = event.entries,
      players = event.players,
      hasPlayerRoster = event.hasPlayerRoster,
      hasPublishedResults = event.hasPublishedResults,
      partnerNewsUnavailable = event.partnerNewsUnavailable,
      edition = event.edition,
      tour = event.tour,
      coverage = event.coverage,
      // The website offers Combined for every group of several sections.
      canCombine = event.canCombine || tours.length > 1,
      isSeries = event.isSeries,
      nextEditionLabel = event.nextEditionLabel,
      nextEditionHref = event.nextEditionHref,
      latestSeriesWinner = event.latestSeriesWinner,
      selectedEditionLabel = event.selectedEditionLabel,
      ticketUrl = event.ticketUrl,
      boardPrizes = event.boardPrizes,
      keepsStandings = event.keepsStandings;

  // Resolve at display time so even an About or Schedule page cached
  // before the Games response picks up the same tabs. Keep panel data local.
  List<String> get navigationCoverage {
    final tour = this.tour;
    final tabs =
        coverage.isEmpty &&
                tour != null &&
                sections.contains(EventSection.games)
            ? _panelTabsByTour[_coverageKey(card.slug, edition, tour)] ??
                coverage
            : coverage;
    return hasStandings && !tabs.contains('standings')
        ? ['standings', ...tabs]
        : tabs;
  }

  /// Each section's response carries a different slice of the event: only
  /// Games sends coverage and some sections omit the rounds. Once one
  /// response showed standings for a tour, keep them for the session, so
  /// /players, /schedule and /games name the same tab. A live event is
  /// playing rounds, so it has standings before any section listed them,
  /// unless this tour is known to have none ([noteRounds]). That is a guess
  /// about the event, so it is never kept.
  bool get hasStandings {
    if (!sections.contains(EventSection.games)) return false;
    final tour = this.tour;
    if (tour == null) return coverage.contains('standings');
    if (keepsStandings) return true;
    final key = _coverageKey(card.slug, edition, tour);
    if (coverage.contains('standings') || rounds.isNotEmpty) {
      _toursWithStandings.add(key);
      _toursWithoutRounds.remove(key);
      return true;
    }
    return _toursWithStandings.contains(key) ||
        card.state == 'live' && !_toursWithoutRounds.contains(key);
  }

  /// Whether standings were already seen for this tour, here or before.
  bool get standingsKnown =>
      coverage.contains('standings') ||
      tour != null &&
          _toursWithStandings.contains(_coverageKey(card.slug, edition, tour!));

  /// Records whether the broadcast lists any round for this tour. Sections
  /// that omit the rounds cannot tell the two apart by themselves.
  void noteRounds({required bool any}) {
    final tour = this.tour;
    if (tour == null) return;
    final key = _coverageKey(card.slug, edition, tour);
    if (any) {
      _toursWithoutRounds.remove(key);
    } else {
      _toursWithoutRounds.add(key);
    }
  }

  bool get started => const {'live', 'past'}.contains(card.state);

  /// Keep old Results links working for standings-only broadcasts.
  EventSection sectionFor(EventLocation location) {
    final section = location.section;
    if (section == EventSection.players &&
        (location.isPlayerList ||
            location.coverage == 'standings' ||
            hasStandings)) {
      return EventSection.players;
    }
    if (section == EventSection.results &&
        hasStandings &&
        !hasPublishedResults) {
      return EventSection.players;
    }
    return sections.contains(section) ? section! : initialSection;
  }

  String? activeTab(
    EventLocation location,
    EventSection section, {
    bool? started,
  }) {
    // A direct link can show the pre-event notice before the Standings
    // tab exists. Leave Players available to open the announced field.
    if (location.coverage == 'standings' && !(started ?? this.started)) {
      return null;
    }
    if (section == EventSection.players && hasStandings) {
      if (location.isPlayerList && (started ?? this.started)) {
        return 'about';
      }
      return 'standings';
    }
    final requested =
        section == EventSection.games
            ? location.coverage ?? 'games'
            : section.name;
    if (showTab(requested)) return requested;
    return location.coverage == 'players' ? 'standings' : 'about';
  }

  bool showTab(String name) {
    if (name == 'results') return hasPublishedResults;
    return name != 'players' || !hasStandings;
  }

  List<Map<String, dynamic>> entriesFor(EventSection section) {
    if (section == EventSection.results &&
        hasPublishedResults &&
        hasStandings) {
      return entries.where((row) => row['group'] != 'standings').toList();
    }
    return entries;
  }

  final EventCardData card;
  final List<EventSection> sections;
  final EventSection initialSection;
  final List<Map<String, dynamic>> editions;
  final List<Map<String, dynamic>> tours;

  /// How many sections the event has, or null while that is not known. An
  /// early page can know the count before it may offer [tours] to choose.
  final int? sectionCount;
  final List<Map<String, dynamic>> rounds;
  final List<Map<String, dynamic>> entries;
  final EventPlayers? players;
  final bool hasPlayerRoster;
  final bool hasPublishedResults;
  final bool partnerNewsUnavailable;
  final String? edition;
  final String? tour;
  final List<String> coverage;
  final bool canCombine;
  final bool isSeries;
  final String? nextEditionLabel;
  final String? nextEditionHref;
  final Map<String, dynamic>? latestSeriesWinner;
  final String? selectedEditionLabel;
  final String? ticketUrl;
  final Map<String, dynamic>? boardPrizes;

  /// The section before this one had standings and this one's rounds are not
  /// known yet, so its Standings tab stays instead of falling back to About.
  final bool keepsStandings;
}

/// Tours seen with standings in this session, by [_coverageKey].
final _toursWithStandings = <String>{};
final _panelTabsByTour = <String, List<String>>{};

/// Tours whose broadcast lists no round, by [_coverageKey].
final _toursWithoutRounds = <String>{};

String _coverageKey(String slug, String? edition, String tour) =>
    '$slug\u0000${edition ?? ''}\u0000$tour';

/// Clears session navigation state between tests.
@visibleForTesting
void resetEventStandingsMemory() {
  _toursWithStandings.clear();
  _panelTabsByTour.clear();
  _toursWithoutRounds.clear();
}

List<Map<String, dynamic>> _objects(Object? json) =>
    (json as List? ?? const []).cast<Map<String, dynamic>>();

typedef EventDetailsRequest =
    ({
      String slug,
      EventSection? section,
      String? edition,
      String? tour,
      String? round,
      String? coverage,
    });

typedef EventDetailsFetch =
    ({
      EventDetails? details,
      String? rawBody,
      bool staleRefreshing,
      int? storedAt,
    });

class DesktopEventsReader {
  DesktopEventsReader(this._client);
  final http.Client _client;

  bool get _canSendApexHeaders =>
      !kIsWeb || Uri.base.origin == 'https://chessever.com';

  Uri _endpoint(List<String> path, Map<String, String> query) => Uri(
    scheme: 'https',
    host: 'chessever.com',
    pathSegments: ['api', 'events', ...path],
    queryParameters: query,
  );

  Future<Map<String, dynamic>?> _get(
    List<String> path,
    Map<String, String> query,
  ) async {
    final response = await _client
        .get(_endpoint(path, query))
        .timeout(const Duration(seconds: 18));
    return _decode(response);
  }

  Map<String, dynamic>? _decode(http.Response response) {
    if (response.statusCode == 404 || response.statusCode == 410) return null;
    if (response.statusCode != 200) throw StateError('Events request failed');
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  String? _headerValue(Map<String, String> headers, String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) return entry.value;
    }
    return null;
  }

  Future<EventDirectoryPage> directory(
    EventDirectorySelection selection,
  ) async {
    final data = await _get(
      ['directory'],
      {
        ...eventDirectoryQuery(selection),
        'view': 'timeline',
        if (selection.filter == EventDirectoryFilter.fide)
          'include': 'broadcasts',
        'status': selection.period.name,
        'page': '${selection.page}',
      },
    );
    if (data == null) throw StateError('Events directory is unavailable');
    return EventDirectoryPage.forPeriod(data, selection.period);
  }

  Future<EventDetailsFetch> detailsWithFreshness(
    EventDetailsRequest request, {
    Future<void>? cancelled,
    bool refresh = false,
    int? ifStoredAfter,
  }) async {
    final uri = _endpoint(
      ['detail'],
      {
        'slug': request.slug,
        if (request.section case final section?) 'section': section.name,
        if (request.edition case final edition?) 'edition': edition,
        if (request.tour case final tour?) 'tour': tour,
        if (request.round case final round?) 'round': round,
        if (request.coverage case final coverage?) 'tab': coverage,
      },
    );
    final headers =
        _canSendApexHeaders
            ? refresh
                ? {
                  'X-ChessEver-Refresh': '1',
                  if (ifStoredAfter != null)
                    'X-ChessEver-If-Stored-After': '$ifStoredAfter',
                }
                : const {'X-ChessEver-Accept-Stale': '1'}
            : null;
    final response = await fetchEventDetail(
      _client,
      uri,
      cancelled: cancelled,
      headers: headers,
    );
    if (response.statusCode == 404 || response.statusCode == 410) {
      return (
        details: null,
        rawBody: null,
        staleRefreshing: false,
        storedAt: null,
      );
    }
    if (response.statusCode != 200) throw StateError('Events request failed');
    final rawBody = utf8.decode(response.bodyBytes);
    final data = jsonDecode(rawBody) as Map<String, dynamic>;
    final state = _headerValue(response.headers, 'X-ChessEver-Apex-Cache');
    final storedAt = int.tryParse(
      _headerValue(response.headers, 'X-ChessEver-Apex-Stored-At') ?? '',
    );
    return (
      details: EventDetails(data),
      rawBody: rawBody,
      staleRefreshing: state == 'stale-refreshing',
      storedAt: storedAt,
    );
  }

  Future<EventDetails?> details(
    EventDetailsRequest request, {
    Future<void>? cancelled,
  }) async {
    final fetched = await detailsWithFreshness(request, cancelled: cancelled);
    return fetched.details;
  }

  Future<EventLocation?> resolveLegacyPath(Uri location) async {
    final data = await _get(['resolve'], {'path': location.path});
    return _resolvedLocation(data);
  }

  Future<EventLocation?> resolveBroadcast(String slug, String id) async {
    final data = await _get(['resolve'], {'slug': slug, 'id': id});
    return _resolvedLocation(data);
  }

  EventLocation? _resolvedLocation(Map<String, dynamic>? data) {
    final location = data?['path'];
    if (location is! String) return null;
    final uri = Uri.tryParse(location);
    return uri == null || uri.hasAuthority || uri.hasScheme
        ? null
        : parseEventLocation(uri);
  }
}

final desktopEventsReaderProvider = Provider<DesktopEventsReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return DesktopEventsReader(client);
});

final eventDirectoryPageProvider = FutureProvider.autoDispose
    .family<EventDirectoryPage, EventDirectorySelection>((ref, selection) {
      // The incoming page of a swipe should still be available when its
      // preview becomes the active list. Keep recently visited lists briefly.
      final link = ref.keepAlive();
      Timer? expiry;
      ref.onCancel(
        () => expiry = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => expiry?.cancel());
      ref.onDispose(() => expiry?.cancel());
      return ref.watch(desktopEventsReaderProvider).directory(selection);
    });

Future<EventDetails> _openingSectionDetails(
  Ref ref,
  EventDetailsRequest request,
  EventDetails data,
  Completer<void> cancelled,
) async {
  // Bare links can resolve to the first section even after play has moved
  // on. Keep the rounds and coverage with their tour. Every tab opens the
  // same section: Standings stayed on the first one, and Games showed that
  // one's boards for some seconds before its own.
  try {
    final ids = data.tours.map((tour) => tour['id'] as String).toList();
    final sections = await ref
        .read(groupBroadcastRepositoryProvider)
        .getEventSections(ids)
        .timeout(const Duration(milliseconds: 2500));
    await ref.read(sectionPicksProvider).ready;
    if (cancelled.isCompleted || sections.length != ids.length) return data;
    final selected = sectionToOpen(
      sections,
      now: DateTime.now(),
      liveTourIds:
          (ref.exists(liveTourIdProvider)
              ? ref.read(liveTourIdProvider).valueOrNull
              : null) ??
          ref.read(knownLiveTourIdsProvider),
      pick: ref.read(sectionPicksProvider).among(ids),
    );
    if (selected != null && selected.id != data.tour) {
      final updated = await ref.read(desktopEventsReaderProvider).details((
        slug: request.slug,
        edition: data.edition ?? request.edition,
        section: request.section ?? data.initialSection,
        tour: selected.id,
        round: null,
        coverage: null,
      ), cancelled: cancelled.future);
      if (updated != null && updated.tour == selected.id) return updated;
    }
  } catch (_) {
    // The original catalog is usable if the schedule is unavailable.
  }
  return data;
}

final eventDetailsProvider = StreamProvider.autoDispose
    .family<EventDetails?, EventDetailsRequest>((ref, request) async* {
      // Keep an in-progress swipe's read through the handoff to the
      // destination. Close abandoned requests instead of retrying offscreen.
      final cancelled = Completer<void>();
      final link = ref.keepAlive();
      Timer? expiry;
      var loading = true;
      ref.onCancel(() {
        if (loading) {
          expiry = Timer(const Duration(milliseconds: 750), link.close);
        }
      });
      ref.onResume(() {
        if (loading) expiry?.cancel();
      });
      ref.onDispose(() {
        expiry?.cancel();
        cancelled.complete();
      });
      try {
        // The stored picks load while the website answers.
        ref.read(sectionPicksProvider);
        final reader = ref.watch(desktopEventsReaderProvider);
        final first = await reader.detailsWithFreshness(
          request,
          cancelled: cancelled.future,
        );
        var data = first.details;
        final needsOpeningSelection =
            !cancelled.isCompleted &&
            data != null &&
            data.tour != null &&
            data.tours.length > 1 &&
            request.tour == null &&
            request.round == null &&
            request.coverage == null &&
            request.section != EventSection.news;
        if (needsOpeningSelection) {
          data = await _openingSectionDetails(ref, request, data, cancelled);
        }
        void keepIfStaticInfo(EventDetails? shown) {
          // Reuse only the exact public information page. A manual refresh
          // still invalidates it. Never hold a live board, roster or standings.
          if (!cancelled.isCompleted &&
              shown != null &&
              request.round == null &&
              request.coverage == null &&
              (request.section == EventSection.about ||
                  request.section == EventSection.schedule) &&
              shown.sections.contains(request.section)) {
            loading = false;
            expiry?.cancel();
            expiry = Timer(
              Duration(seconds: shown.card.state == 'live' ? 10 : 30),
              link.close,
            );
          }
        }

        if (cancelled.isCompleted) return;
        keepIfStaticInfo(data);
        yield data;
        // If the edge answered immediately with an unverified copy while
        // fetching a fresh replacement, swap it in silently once ready.
        if (first.staleRefreshing && !cancelled.isCompleted) {
          try {
            final fresh = await reader.detailsWithFreshness(
              request,
              cancelled: cancelled.future,
              refresh: true,
              ifStoredAfter: first.storedAt,
            );
            if (!cancelled.isCompleted && fresh.rawBody != first.rawBody) {
              var updated = fresh.details;
              if (updated != null &&
                  updated.tour != null &&
                  updated.tours.length > 1 &&
                  request.tour == null &&
                  request.round == null &&
                  request.coverage == null &&
                  request.section != EventSection.news) {
                updated = await _openingSectionDetails(
                  ref,
                  request,
                  updated,
                  cancelled,
                );
              }
              if (!cancelled.isCompleted) {
                keepIfStaticInfo(updated);
                yield updated;
              }
            }
          } catch (_) {
            // Keep the already-rendered snapshot when the background check fails.
          }
        }
      } finally {
        if (loading && !cancelled.isCompleted) link.close();
      }
    });

/// This event's card in the default Events list, when that list (held at
/// the edge, and shared with the Events tab) has it. Only an exact slug and
/// edition match counts: a sibling section has its own event address.
EventCardData? eventCardFromDirectory(WidgetRef ref, EventLocation location) {
  final page =
      ref.watch(eventDirectoryPageProvider(defaultEventDirectory)).valueOrNull;
  if (page == null) return null;
  for (final cards in page.groups.values) {
    for (final card in cards) {
      if (card.slug == location.slug && card.edition == location.edition) {
        return card;
      }
    }
  }
  return null;
}

EventDetailsRequest detailsForEvent(EventLocation location) => (
  slug: location.slug,
  section: location.section,
  edition: location.edition,
  tour: location.tour,
  round: location.round,
  coverage: location.coverage == 'board-prizes' ? 'board-prizes' : null,
);

/// Whether any move has been recorded in a tour. False when that cannot be
/// read, which leaves the live feed in charge.
final eventTourPlayedProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, tour) async {
    try {
      final rounds = ref.read(roundRepositoryProvider);
      return await rounds.getLatestRoundByLastMove(tour) != null;
    } catch (_) {
      return false;
    }
  },
);

// The live feed drops a tour between rounds. Remember positive evidence
// for as long as this event is open, including through section changes.
final eventTourStartedProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, tour) {
      final result = Completer<bool>();
      void started() {
        if (!result.isCompleted) result.complete(true);
      }

      ref.listen(liveTourIdProvider, (_, next) {
        if (next.valueOrNull?.contains(tour) == true) started();
      }, fireImmediately: true);
      ref.onDispose(() {
        if (!result.isCompleted) result.complete(false);
      });
      // A direct visit in a break may never have seen a live update.
      if (!result.isCompleted) {
        ref.listen(eventTourPlayedProvider(tour), (_, next) {
          if (next.valueOrNull == true) started();
        }, fireImmediately: true);
      }
      return result.future;
    });

/// An event that began two or more UTC days ago (a margin for every time
/// zone) has played rounds. Its tab is Standings from the first frame instead
/// of after a round lookup, so the label never changes from Players under the
/// reader. A newer event still waits for that lookup
/// ([eventTourStartedProvider]).
bool eventBegunBefore(EventCardData card, DateTime now) {
  final day = card.start?.split('T').first;
  final start = day == null ? null : DateTime.tryParse('${day}T00:00:00Z');
  if (start == null) return false;
  final today = now.toUtc();
  return start.isBefore(DateTime.utc(today.year, today.month, today.day - 1));
}

final eventStandingsReadyProvider = Provider.autoDispose
    .family<bool, EventDetails>((ref, event) {
      if (!event.hasStandings) return false;
      final tour = event.tour;
      // The event's dates speak for its only section. With several, a later
      // section may not have started, so it waits for its own evidence.
      return event.started ||
          (event.sectionCount == 1 &&
              eventBegunBefore(event.card, DateTime.now())) ||
          (tour != null &&
              ref.watch(eventTourStartedProvider(tour)).valueOrNull == true);
    });
