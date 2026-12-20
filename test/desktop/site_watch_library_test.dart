import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_directory.dart';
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

http.Response _ok(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status);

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

  group('the Streams page', () {
    setUp(() => watchLibraryRetryDelays = const []);
    tearDown(
      () =>
          watchLibraryRetryDelays = const [
            Duration(milliseconds: 1500),
            Duration(seconds: 3),
          ],
    );

    Future<void> pump(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SiteWatchDirectory(onLink: (_) {}, onOpenWebsite: () {}),
            ),
          ),
        ),
      );
    }

    testWidgets('shows placeholder cards, then the library', (tester) async {
      final answer = Completer<http.Response>();
      await http.runWithClient(() async {
        await pump(tester);
        await tester.pump();
        expect(find.bySemanticsLabel('Loading event videos'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(find.textContaining('Loading event videos…'), findsNothing);
        answer.complete(_ok(watchLibraryJson([_cup()]), 200));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Loading event videos'), findsNothing);
        expect(find.text('Winter Cup'), findsOneWidget);
        expect(find.text('1 event'), findsOneWidget);
        expect(find.text('2 videos  ·  English, Spanish'), findsOneWidget);
      }, () => MockClient((_) => answer.future));
    });

    testWidgets('an error offers Retry, which reads again', (tester) async {
      var calls = 0;
      await http.runWithClient(
        () async {
          await pump(tester);
          await tester.pumpAndSettle();
          expect(
            find.text('Event videos are temporarily unavailable.'),
            findsOneWidget,
          );
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
          expect(find.text('Winter Cup'), findsOneWidget);
          expect(calls, 2);
        },
        () => MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response('', 503)
              : _ok(watchLibraryJson([_cup()]), 200);
        }),
      );
    });

    testWidgets('a stale library is read again soon; a failed re-read keeps '
        'the videos on screen', (tester) async {
      var calls = 0;
      await http.runWithClient(
        () async {
          await pump(tester);
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Showing the last complete library while videos refresh.',
            ),
            findsOneWidget,
          );
          await tester.pump(kWatchLibraryStaleRetry);
          await tester.pumpAndSettle();
          expect(calls, 2);
          expect(find.text('Winter Cup'), findsOneWidget);
          expect(
            find.text(
              'Couldn’t refresh the library. Showing the videos already loaded.',
            ),
            findsOneWidget,
          );
          expect(find.text('Retry'), findsNothing);
        },
        () => MockClient((_) async {
          calls++;
          return calls == 1
              ? _ok(watchLibraryJson([_cup()], stale: true), 200)
              : http.Response('', 502);
        }),
      );
    });

    testWidgets('a 503 while the catalog is not ready is read again before '
        'any error shows', (tester) async {
      watchLibraryRetryDelays = const [
        Duration(milliseconds: 1500),
        Duration(seconds: 3),
      ];
      var calls = 0;
      await http.runWithClient(
        () async {
          await pump(tester);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1500));
          expect(find.text('Retry'), findsNothing);
          expect(find.bySemanticsLabel('Loading event videos'), findsOneWidget);
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(calls, 3);
          expect(find.text('Winter Cup'), findsOneWidget);
        },
        () => MockClient((_) async {
          calls++;
          return calls < 3
              ? http.Response('', 503)
              : _ok(watchLibraryJson([_cup()]));
        }),
      );
    });

    testWidgets('a client error is not read again', (tester) async {
      watchLibraryRetryDelays = const [Duration(seconds: 1)];
      var calls = 0;
      await http.runWithClient(
        () async {
          await pump(tester);
          await tester.pumpAndSettle();
          expect(calls, 1);
          expect(find.text('Retry'), findsOneWidget);
        },
        () => MockClient((_) async {
          calls++;
          return http.Response('', 404);
        }),
      );
    });

    testWidgets('a library marked stale a minute after its refresh is not '
        'called out of date, and is read again at the normal pace', (
      tester,
    ) async {
      final fetched = DateTime.utc(2026, 12, 20, 2);
      watchLibraryClock = () => fetched.add(const Duration(minutes: 1));
      addTearDown(() => watchLibraryClock = DateTime.now);
      var calls = 0;
      await http.runWithClient(
        () async {
          await pump(tester);
          await tester.pumpAndSettle();
          expect(find.text('Winter Cup'), findsOneWidget);
          expect(
            find.text(
              'Showing the last complete library while videos refresh.',
            ),
            findsNothing,
          );
          await tester.pump(kWatchLibraryStaleRetry);
          await tester.pumpAndSettle();
          expect(calls, 1, reason: 'no fast re-read for a fresh library');
          await tester.pump(kWatchLibraryRefresh);
          await tester.pumpAndSettle();
          expect(calls, 2);
        },
        () => MockClient((_) async {
          calls++;
          return _ok(
            watchLibraryJson(
              [_cup()],
              stale: true,
              fetchedAt: fetched.toIso8601String(),
            ),
          );
        }),
      );
    });

    testWidgets('an empty library says so', (tester) async {
      await http.runWithClient(() async {
        await pump(tester);
        await tester.pumpAndSettle();
        expect(
          find.text('No published event videos right now'),
          findsOneWidget,
        );
      }, () => MockClient((_) async => _ok(watchLibraryJson([]), 200)));
    });
  });
}
