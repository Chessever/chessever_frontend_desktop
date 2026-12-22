import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_library.dart';

import 'support/watch_library_fixture.dart';

Map<String, Object?> _cup({bool live = false}) => watchEventJson(
  id: 'group:cup',
  name: 'Winter Cup',
  languageContext: 'English, Spanish',
  videos: [
    watchVideoJson(
      path: '/watch/group/cup/en',
      title: 'Cup English',
      live: live,
      sessionKey: 'round:r2',
      sessionLabel: 'Round 2',
      sessionTime: '2026-12-17T14:00:00.000Z',
    ),
    watchVideoJson(
      path: '/watch/group/cup/es',
      title: 'Canal Español',
      language: 'es',
      languageLabel: 'Spanish',
      countryCode: 'ES',
    ),
  ],
);

void main() {
  group('parseWatchLibrary', () {
    test('reads events, videos, sessions and languages', () {
      final library = parseWatchLibrary(
        jsonDecode(watchLibraryJson([_cup(live: true)], stale: true)),
      );
      expect(library.stale, isTrue);
      expect(library.partial, isFalse);
      expect(library.fetchedAt, DateTime.utc(2026, 12, 18, 12));
      final event = library.events.single;
      expect(event.groupId, 'cup');
      expect(event.live, isTrue);
      expect(event.videoCount, 2);
      expect(event.languageContext, 'English, Spanish');
      final english = event.videos.first;
      expect(english.provider, BroadcastVideoProvider.youtube);
      expect(
        english.url,
        Uri.parse('https://www.youtube.com/watch?v=abcdefghijk'),
      );
      expect(english.sessionKey, 'round:r2');
      expect(english.sessionTime, DateTime.utc(2026, 12, 17, 14).toLocal());
      expect(library.languages.map((language) => language.label), [
        'English',
        'Spanish',
      ]);
      expect(library.languages.last.countryCode, 'ES');
    });

    test('drops a malformed video or event on its own', () {
      final json = jsonDecode(
        watchLibraryJson([
          _cup(),
          watchEventJson(
            id: 'tour:bad',
            name: 'Only bad videos',
            videos: [
              watchVideoJson(path: '/not/a/watch/path', title: 'Bad path'),
              watchVideoJson(
                path: '/watch/tour/bad/x',
                title: 'Bad provider',
                provider: 'vimeo',
              ),
            ],
          ),
        ]),
      );
      final cup = (json['events'] as List).first as Map;
      ((cup['videos'] as List).first as Map)['url'] = 'http://insecure.example';
      final library = parseWatchLibrary(json);
      expect(library.events.map((event) => event.name), ['Winter Cup']);
      expect(library.events.single.videos.first.url, isNull);
      expect(library.events.single.groupId, 'cup');
    });

    test('an answer that is not schema 1 is an error', () {
      expect(() => parseWatchLibrary({'events': []}), throwsFormatException);
      expect(
        () => parseWatchLibrary({'schema': 2, 'events': []}),
        throwsFormatException,
      );
      expect(() => parseWatchLibrary('<html>'), throwsFormatException);
    });
  });

  test('filters narrow videos by language, event or channel', () {
    final events =
        parseWatchLibrary(jsonDecode(watchLibraryJson([_cup()]))).events;
    final spanish = filterWatchLibrary(events, '', 'es').single;
    expect(spanish.videos.map((video) => video.title), ['Canal Español']);
    expect(spanish.videoCount, 1);
    expect(
      filterWatchLibrary(events, 'winter', 'all').single.videos,
      hasLength(2),
      reason: 'the event name keeps all of its videos',
    );
    expect(
      filterWatchLibrary(events, 'canal', 'all').single.videos.single.title,
      'Canal Español',
    );
    expect(filterWatchLibrary(events, 'canal', 'en'), isEmpty);
  });
}
