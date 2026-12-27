import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/services/broadcast_video_streams.dart'
    show BroadcastVideoProvider;
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/web/web_mount.dart';

/// The website's Watch library JSON (`/api/watch/streams`, schema 1) through
/// the app's relay, which keeps it at the edge. One answer holds every event
/// and its videos, in the website's order. web/index.html starts this exact
/// read while Flutter loads (`preloadStreams`); keep the two the same.
const watchLibraryPath = '/_rankings/api/watch/streams';

/// How long a library read stays in memory after the Streams page closes.
const kWatchLibraryMemory = Duration(minutes: 5);

/// A library older than this is read again when the page is shown, and
/// while a video is live the open page re-reads it this often.
const kWatchLibraryRefresh = Duration(seconds: 60);

/// A library older than this is out of date: the page says so and reads it
/// again after [kWatchLibraryStaleRetry]. The website marks its snapshot
/// stale a minute after each refresh, while the next one runs, so a stale
/// mark alone means a library about a minute old, not an old one.
const kWatchLibraryOutdated = Duration(minutes: 5);

/// How soon an out-of-date library is read again.
const kWatchLibraryStaleRetry = Duration(seconds: 15);

class WatchLanguage {
  const WatchLanguage(this.code, this.label, this.countryCode);

  final String code;
  final String label;

  /// The spoken language's flag, never the broadcaster's country.
  final String? countryCode;
}

class WatchVideo {
  const WatchVideo({
    required this.path,
    required this.title,
    required this.provider,
    required this.url,
    required this.language,
    required this.thumbnail,
    required this.description,
    required this.live,
    required this.sessionKey,
    required this.sessionLabel,
    required this.sessionTime,
  });

  /// The video's Watch page with the boards (`/watch/<scope>/<id>/<video>`).
  final String path;
  final String title;
  final BroadcastVideoProvider provider;

  /// The video on its provider, https only.
  final Uri? url;
  final WatchLanguage language;
  final Uri? thumbnail;
  final String? description;
  final bool live;

  /// The website's session grouping: an exact round, an exact start time, or
  /// `undated`. Titles never group videos.
  final String sessionKey;
  final String sessionLabel;
  final DateTime? sessionTime;
}

class WatchEvent {
  const WatchEvent({
    required this.id,
    required this.name,
    required this.image,
    required this.live,
    required this.videoCount,
    required this.languageContext,
    required this.sessionContext,
    required this.videos,
  });

  /// `group:<id>` or `tour:<id>`.
  final String id;
  final String name;
  final String? image;
  final bool live;
  final int videoCount;
  final String languageContext;
  final String sessionContext;
  final List<WatchVideo> videos;

  /// The group id behind a `group:` event, for the Events "With video" filter.
  String? get groupId =>
      id.startsWith('group:') ? id.substring('group:'.length) : null;
}

class WatchLibrary {
  const WatchLibrary({
    required this.events,
    required this.languages,
    required this.fetchedAt,
    required this.partial,
    required this.stale,
  });

  final List<WatchEvent> events;
  final List<WatchLanguage> languages;
  final DateTime? fetchedAt;
  final bool partial;
  final bool stale;

  bool get hasLive => events.any((event) => event.live);

  /// Served while the website refreshes it and older than
  /// [kWatchLibraryOutdated] at [now]. A stale answer without a time counts.
  bool outdatedAt(DateTime now) {
    if (!stale) return false;
    final fetched = fetchedAt;
    return fetched == null || now.difference(fetched) > kWatchLibraryOutdated;
  }

  /// [outdatedAt] now, on the library's clock.
  bool get outdated => outdatedAt(watchLibraryClock());
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

Uri? _https(Object? value) {
  final uri =
      value is String && value.length <= 2048 ? Uri.tryParse(value) : null;
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !uri.hasPort
      ? uri
      : null;
}

WatchLanguage _language(Object? value) {
  final map = value is Map ? value : const {};
  return WatchLanguage(
    _text(map['code']) ?? 'und',
    _text(map['label']) ?? 'Language unknown',
    switch (map['countryCode']) {
      final String code when RegExp(r'^[A-Z]{2}$').hasMatch(code) => code,
      _ => null,
    },
  );
}

final _watchPath = RegExp(
  r'^/watch/(?:group|tour|round)/[A-Za-z0-9_-]{1,200}/[A-Za-z0-9_-]{1,80}$',
);

WatchVideo? _video(Object? value) {
  if (value is! Map) return null;
  final path = value['path'];
  final title = _text(value['title']);
  final provider =
      BroadcastVideoProvider.values
          .where((provider) => provider.name == value['provider'])
          .firstOrNull;
  if (path is! String || !_watchPath.hasMatch(path)) return null;
  if (title == null || provider == null) return null;
  final session = value['session'] is Map ? value['session'] as Map : const {};
  return WatchVideo(
    path: path,
    title: title,
    provider: provider,
    url: _https(value['url']),
    language: _language(value['language']),
    thumbnail: _https(value['thumbnail']),
    description: _text(value['description']),
    live: value['live'] == true,
    sessionKey: _text(session['key']) ?? 'undated',
    sessionLabel: _text(session['label']) ?? '',
    sessionTime: switch (session['time']) {
      final String time => DateTime.tryParse(time)?.toLocal(),
      _ => null,
    },
  );
}

WatchEvent? _event(Object? value) {
  if (value is! Map) return null;
  final id = _text(value['id']);
  final name = _text(value['name']);
  final videos = [
    if (value['videos'] case final List list)
      for (final item in list)
        if (_video(item) case final video?) video,
  ];
  if (id == null || name == null || videos.isEmpty) return null;
  final summary = value['summary'] is Map ? value['summary'] as Map : const {};
  return WatchEvent(
    id: id,
    name: name,
    image: _text(value['image']),
    live: videos.any((video) => video.live),
    videoCount: videos.length,
    languageContext: _text(summary['languageContext']) ?? '',
    sessionContext: _text(summary['sessionContext']) ?? '',
    videos: videos,
  );
}

/// Reads schema 1. A malformed event or video is dropped on its own; an
/// answer that is not the library at all is an error.
WatchLibrary parseWatchLibrary(Object? json) {
  if (json is! Map || json['schema'] != 1 || json['events'] is! List) {
    throw const FormatException('Not a Watch library');
  }
  final events = [
    for (final item in json['events'] as List)
      if (_event(item) case final event?) event,
  ];
  final languages = <String, WatchLanguage>{
    if (json['languages'] case final List list)
      for (final language in list.map(_language)) language.code: language,
  };
  // A language only reachable through a video still belongs in the picker.
  for (final event in events) {
    for (final video in event.videos) {
      languages.putIfAbsent(video.language.code, () => video.language);
    }
  }
  return WatchLibrary(
    events: events,
    languages:
        languages.values.toList()..sort((a, b) => a.label.compareTo(b.label)),
    fetchedAt: switch (json['fetchedAt']) {
      final String time => DateTime.tryParse(time),
      _ => null,
    },
    partial: json['partial'] == true,
    stale: json['stale'] == true,
  );
}

/// Events whose videos match [query] (event or channel name) and [language];
/// an event's own name matching keeps all of its videos in that language.
List<WatchEvent> filterWatchLibrary(
  List<WatchEvent> events,
  String query,
  String language,
) {
  final needle = query.trim().toLowerCase();
  return [
    for (final event in events)
      if (_filtered(event, needle, language) case final event?) event,
  ];
}

WatchEvent? _filtered(WatchEvent event, String needle, String language) {
  final eventMatches = event.name.toLowerCase().contains(needle);
  final videos = [
    for (final video in event.videos)
      if ((language == 'all' || video.language.code == language) &&
          (eventMatches || video.title.toLowerCase().contains(needle)))
        video,
  ];
  if (videos.isEmpty) return null;
  if (videos.length == event.videos.length) return event;
  return WatchEvent(
    id: event.id,
    name: event.name,
    image: event.image,
    live: videos.any((video) => video.live),
    videoCount: videos.length,
    languageContext: event.languageContext,
    sessionContext: event.sessionContext,
    videos: videos,
  );
}

/// Overridable in tests.
@visibleForTesting
DateTime Function() watchLibraryClock = DateTime.now;

Uri watchLibraryUri() =>
    kIsWeb
        ? webOwnUrl(Uri.base, watchLibraryPath, webMountPath)
        : SitePage.watch.webAppUri.resolve(watchLibraryPath);

/// Waits before the second and third attempt. The website answers 503 while
/// its catalog is not ready, and the edge has nothing to fall back to on a
/// data center's first read; a moment later it usually has the library.
@visibleForTesting
List<Duration> watchLibraryRetryDelays = const [
  Duration(milliseconds: 1500),
  Duration(seconds: 3),
];

Future<WatchLibrary> _readWatchLibrary(
  http.Client client,
  bool Function() disposed,
) async {
  for (var attempt = 0; ; attempt++) {
    int? status;
    try {
      final response = await client
          .get(watchLibraryUri(), headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 30));
      status = response.statusCode;
      if (status == 200) {
        return parseWatchLibrary(jsonDecode(utf8.decode(response.bodyBytes)));
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      if (attempt >= watchLibraryRetryDelays.length || disposed()) rethrow;
    }
    // Only a server or network failure is worth another try.
    if (status != null &&
        (status < 500 || attempt >= watchLibraryRetryDelays.length)) {
      throw StateError('Watch library request failed ($status)');
    }
    await Future<void>.delayed(watchLibraryRetryDelays[attempt]);
    if (disposed()) throw StateError('Watch library read cancelled');
  }
}

/// The whole Watch library, one read. It stays in memory for
/// [kWatchLibraryMemory] after the page closes, is read again when shown
/// after [kWatchLibraryRefresh], and while it is on screen it re-reads a
/// stale answer soon and a live one every [kWatchLibraryRefresh]. A re-read
/// keeps the loaded library on screen (`valueOrNull`), even when it fails.
final watchLibraryProvider = FutureProvider.autoDispose<WatchLibrary>((
  ref,
) async {
  final client = http.Client();
  final link = ref.keepAlive();
  Timer? release, again;
  DateTime? loadedAt;
  var disposed = false;
  void refresh() {
    if (!disposed) ref.invalidateSelf();
  }

  ref.onCancel(() {
    again?.cancel();
    release?.cancel();
    release = Timer(kWatchLibraryMemory, link.close);
  });
  ref.onResume(() {
    release?.cancel();
    final loaded = loadedAt;
    if (loaded != null &&
        watchLibraryClock().difference(loaded) >= kWatchLibraryRefresh) {
      // Not during the listener's build.
      Timer.run(refresh);
    }
  });
  ref.onDispose(() {
    disposed = true;
    again?.cancel();
    release?.cancel();
    client.close();
  });
  try {
    final library = await _readWatchLibrary(client, () => disposed);
    loadedAt = watchLibraryClock();
    if (library.outdated) {
      again = Timer(kWatchLibraryStaleRetry, refresh);
    } else if (library.stale || library.hasLive) {
      again = Timer(kWatchLibraryRefresh, refresh);
    }
    return library;
  } catch (_) {
    link.close();
    rethrow;
  }
});

/// The groups with Watch videos, for the Events "With video" filter. Event
/// identity comes from the website's catalog, never a name match.
final watchGroupIdsProvider = Provider.autoDispose<AsyncValue<Set<String>>>(
  (ref) => ref
      .watch(watchLibraryProvider)
      .whenData(
        (library) => {
          for (final event in library.events)
            if (event.groupId case final id?) id,
        },
      ),
);
