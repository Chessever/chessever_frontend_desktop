import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/state/desktop_tabs.dart';

enum EventDirectoryFilter {
  hubs('Event Hub'),
  all('Major Events'),
  fide('Full FIDE Calendar');

  const EventDirectoryFilter(this.label);
  final String label;
}

typedef EventDirectorySelection =
    ({
      EventDirectoryFilter filter,
      bool past,
      String query,
      String? date,
      int page,
    });

const EventDirectorySelection defaultEventDirectory = (
  filter: EventDirectoryFilter.hubs,
  past: false,
  query: '',
  date: null,
  page: 0,
);

EventDirectorySelection parseEventDirectory(Uri uri) {
  final query = uri.queryParameters;
  final rawDate = query['date'];
  final parsed = rawDate == null ? null : DateTime.tryParse(rawDate);
  final rawPage = query['page'] ?? '';
  return (
    filter: switch (query['filter']) {
      'all' || 'major' => EventDirectoryFilter.all,
      'fide' => EventDirectoryFilter.fide,
      _ => EventDirectoryFilter.hubs,
    },
    past: query['status'] == 'past',
    query: String.fromCharCodes((query['q'] ?? '').trim().runes.take(100)),
    date:
        parsed != null &&
                RegExp(r'^[1-9]\d{3}-\d{2}-\d{2}$').hasMatch(rawDate!) &&
                parsed.toIso8601String().startsWith(rawDate)
            ? rawDate
            : null,
    page: RegExp(r'^\d{1,4}$').hasMatch(rawPage) ? int.parse(rawPage) : 0,
  );
}

Map<String, String> eventDirectoryQuery(EventDirectorySelection selection) => {
  if (selection.filter != EventDirectoryFilter.hubs)
    'filter': selection.filter.name,
  if (selection.past) 'status': 'past',
  if (selection.query.isNotEmpty) 'q': selection.query,
  if (selection.date case final date?) 'date': date,
  if (selection.page > 0) 'page': '${selection.page}',
};

Uri _path(List<String> segments, Map<String, String> query) => Uri(
  pathSegments: ['', ...segments],
  queryParameters: query.isEmpty ? null : query,
);

Uri eventDirectoryUri(EventDirectorySelection selection) =>
    _path(['events'], eventDirectoryQuery(selection));

/// The old broadcast and calendar indexes are views of the same catalog.
EventDirectorySelection? legacyEventDirectory(Uri uri) {
  final path =
      uri.path.endsWith('/')
          ? uri.path.substring(0, uri.path.length - 1)
          : uri.path;
  final query = uri.queryParameters;
  final filter = switch (path) {
    '/events' || '/event' || '/broadcast/hubs' => query['filter'],
    '/broadcast' || '/broadcasts' => query['filter'] ?? 'all',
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
  }.contains(path))
    return null;
  return parseEventDirectory(
    Uri(
      path: '/events',
      queryParameters: {
        ...query,
        if (filter != null) 'filter': filter,
        if (query['tab'] == 'past') 'status': 'past',
      },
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

EventLocation? parseEventLocation(Uri uri) {
  final parts = uri.pathSegments;
  if (parts.length < 2 || parts.length > 3 || parts.first != 'events') {
    return null;
  }
  final slug = parts[1];
  if (slug.isEmpty || slug == 'chesscom' || slug.contains('/')) return null;
  final EventSection? section;
  if (parts.length == 2) {
    section = switch (uri.queryParameters['tab']) {
      'home' || 'about' => EventSection.about,
      _ => null,
    };
  } else {
    section =
        parts[2] == 'home'
            ? EventSection.about
            : EventSection.values.asNameMap()[parts[2]];
    if (section == null) return null;
  }
  final query = uri.queryParameters;
  final coverage = query['tab'];
  return (
    slug: slug,
    section: section,
    edition: query['edition'],
    tour: query['tour'],
    round: section == EventSection.games ? query['round'] : null,
    coverage:
        section == EventSection.games &&
                const {
                  'standings',
                  'bracket',
                  'players',
                  'board-prizes',
                  'about',
                }.contains(coverage)
            ? coverage
            : null,
    combined: section == EventSection.games && query['combined'] == '1',
  );
}

Uri eventLocationUri(EventLocation location) => _path(
  [
    'events',
    location.slug,
    if (location.section case final section?) section.name,
  ],
  {
    if (location.edition case final edition?) 'edition': edition,
    if (location.tour case final tour?) 'tour': tour,
    if (location.round case final round?) 'round': round,
    if (location.coverage case final coverage?) 'tab': coverage,
    if (location.combined) 'combined': '1',
  },
);

EventLocation selectEventSection(
  EventLocation location,
  EventSection section,
) => (
  slug: location.slug,
  section: section,
  edition: location.edition,
  tour: location.tour,
  round: section == EventSection.games ? location.round : null,
  coverage: null,
  combined: section == EventSection.games && location.combined,
);

final eventDirectoryByTabProvider =
    StateProvider<Map<String, EventDirectorySelection>>((_) => const {});
final eventLocationByTabProvider = StateProvider<Map<String, EventLocation>>(
  (_) => const {},
);

typedef EventPagePreview =
    ({EventCardData card, String? waitingFrom, String? primaryTour});

final eventPreviewByTabProvider = StateProvider<Map<String, EventPagePreview>>(
  (_) => const {},
);

/// A server-resolved alias or live-event redirect should replace the current
/// browser entry. A reader switching from About to Games gets a new entry.
final eventCanonicalizationProvider =
    StateProvider<({String tabId, String from, String to})?>((_) => null);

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
                  id: (card: card, waitingFrom: null, primaryTour: null),
                },
      );
  if (focus && existing != null) tabs.activate(id);
  return id;
}

class EventCardData {
  EventCardData(Map<String, dynamic> json)
    : slug = json['slug'] as String,
      title = json['title'] as String,
      state = json['state'] as String,
      start = json['start'] as String?,
      startsAt = json['startsAt'] as String?,
      end = json['end'] as String?,
      location = json['location'] as String?,
      edition = json['editionId'] as String?,
      image = json['image'] as String?;

  const EventCardData.preview({
    required this.slug,
    required this.title,
    required this.state,
    this.start,
    this.end,
    this.location,
  }) : startsAt = null,
       edition = null,
       image = null;

  final String slug;
  final String title;
  final String state;
  final String? start;
  final String? startsAt;
  final String? end;
  final String? location;
  final String? edition;
  final String? image;
}

class EventDirectoryPage {
  EventDirectoryPage(Map<String, dynamic> json)
    : groups = {
        for (final group in _objects(json['groups']))
          group['title'] as String:
              _objects(group['cards']).map(EventCardData.new).toList(),
      },
      nextPage = json['nextPage'] as int?;

  final Map<String, List<EventCardData>> groups;
  final int? nextPage;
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
      rounds = _objects(json['rounds']),
      entries = _objects(json['entries']),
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
      coverage =
          (json['coverage'] as List? ?? const []).whereType<String>().toList();

  const EventDetails.gamesPreview({
    required this.card,
    required this.edition,
    required String this.tour,
  }) : sections = const [EventSection.games],
       initialSection = EventSection.games,
       editions = const [],
       tours = const [],
       rounds = const [],
       entries = const [],
       coverage = const [],
       canCombine = false,
       isSeries = false,
       nextEditionLabel = null,
       nextEditionHref = null,
       latestSeriesWinner = null,
       selectedEditionLabel = null,
       ticketUrl = null,
       boardPrizes = null;

  final EventCardData card;
  final List<EventSection> sections;
  final EventSection initialSection;
  final List<Map<String, dynamic>> editions;
  final List<Map<String, dynamic>> tours;
  final List<Map<String, dynamic>> rounds;
  final List<Map<String, dynamic>> entries;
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

class DesktopEventsReader {
  DesktopEventsReader(this._client);
  final http.Client _client;

  Future<Map<String, dynamic>?> _get(
    List<String> path,
    Map<String, String> query,
  ) async {
    final response = await _client
        .get(
          Uri(
            scheme: 'https',
            host: 'chessever.com',
            pathSegments: ['api', 'events', ...path],
            queryParameters: query,
          ),
        )
        .timeout(const Duration(seconds: 18));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw StateError('Events request failed');
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<EventDirectoryPage> directory(
    EventDirectorySelection selection,
  ) async {
    final data = await _get(
      ['directory'],
      {...eventDirectoryQuery(selection), 'page': '${selection.page}'},
    );
    if (data == null) throw StateError('Events directory is unavailable');
    return EventDirectoryPage(data);
  }

  Future<EventDetails?> details(EventDetailsRequest request) async {
    final data = await _get(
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
    return data == null ? null : EventDetails(data);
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
    .family<EventDirectoryPage, EventDirectorySelection>(
      (ref, selection) =>
          ref.watch(desktopEventsReaderProvider).directory(selection),
    );

final eventDetailsProvider = FutureProvider.autoDispose
    .family<EventDetails?, EventDetailsRequest>(
      (ref, request) => ref.watch(desktopEventsReaderProvider).details(request),
    );
