import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:chessever/providers/game_video_sources_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/state/collection_game_videos.dart';
import 'package:chessever/desktop/state/local_game_videos.dart';
import 'package:chessever/desktop/widgets/broadcast_video_panel.dart';
import 'package:chessever/desktop/widgets/broadcast_video_toolbar.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

/// Regression test for the multi-tab broadcast restart: switching Board tabs
/// used to dispose the video player on every tab but the first, so coming
/// back reloaded the broadcast instead of continuing it.
///
/// The panel contract this locks in:
/// * a tab switch creates no new webview controller and issues no new page
///   load (foreground or background),
/// * the [WebViewWidget] element itself survives the background excursion
///   (no remount, no GlobalKey relocation of the platform view),
/// * only the 20s stop-grace blanks a background player; returning after
///   the grace reloads on the same controller.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMessageHandler(
          'com.abandoft.pigeon.webview_all_windows.WindowsWebViewHostApi.ensureEnvironment',
          (_) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    WebViewPlatform.instance = _FakeWebViewPlatform();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'https://catalog.example.test',
      anonKey: 'test-key',
      httpClient: MockClient((request) async {
        final rows =
            request.url.queryParameters['id'] == 'eq.mirror-game'
                ? <Object?>[
                  <String, Object?>{
                    'id': 'mirror-game',
                    'tour_id': 'combined',
                    'round_id': 'combined-r2',
                    'player_white': 'White Player',
                    'player_black': 'Black Player',
                    'round': <String, Object?>{
                      'starts_at': '2026-11-11T12:30:00Z',
                    },
                    'tour': <String, Object?>{
                      'group_broadcast_id': 'event',
                      'is_mirror': true,
                    },
                  },
                ]
                : <Object?>[
                  <String, Object?>{
                    'id':
                        request.url.path.endsWith('/rounds')
                            ? 'group-c-r2'
                            : 'original-game',
                    'tour_id': 'group-c',
                    'round_id': 'group-c-r2',
                    'player_white': 'White Player',
                    'player_black': 'Black Player',
                    'round': <String, Object?>{
                      'starts_at': '2026-11-11T12:30:00Z',
                    },
                    'tour': <String, Object?>{
                      'group_broadcast_id': 'event',
                      'is_mirror': false,
                    },
                  },
                ];
        return http.Response(
          jsonEncode(rows),
          200,
          headers: const {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
  });

  setUp(_FakeWebViewPlatform.reset);

  Future<void> disposeTree(WidgetTester tester) async {
    // Unmount the ProviderScope so the streams poll timer is cancelled
    // before the fake-async pending-timer check.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets('event coverage lists round streams before opening a player', (
    tester,
  ) async {
    addTearDown(() => disposeTree(tester));
    final paths = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          broadcastVideoStreamsClientProvider.overrideWithValue(
            BroadcastVideoStreamsClient(
              httpClient: MockClient((request) async {
                paths.add(request.url.path);
                return http.Response(
                  jsonEncode({
                    'source': {'scope': 'round', 'id': 'event-round'},
                    'streams': [
                      for (final (id, language, platform) in [
                        ('en', 'en', 'web'),
                        ('es', 'es', 'web'),
                        ('fr', 'fr', 'mobile'),
                      ])
                        {
                          'id': id,
                          'label': '$language commentary',
                          'provider': 'kick',
                          'sourceId': '$language-chess',
                          'url': 'https://kick.com/$language-chess',
                          'language': language,
                          'platforms': [platform],
                        },
                    ],
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: BroadcastVideoPanel(
              tourId: 'coverage-tour',
              roundId: 'event-round',
              tournamentStorageId: 'coverage-event',
              eventOverview: true,
              clientPlatform: BroadcastVideoClientPlatform.web,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(paths, ['/api/broadcast/round/event-round/video-streams']);
    expect(find.byType(RasterCountryFlag), findsNWidgets(2));
    final showVideo = find.byKey(
      const ValueKey('desktop-broadcast-video-toggle'),
    );
    expect(showVideo, findsOneWidget);
    expect(_FakeWebViewPlatform.controllers, isEmpty);

    await tester.tap(showVideo);
    await _pumpUntilLoads(tester, 1);
    final load = _FakeWebViewPlatform.controllers.single.loads.single;
    expect(load.path, startsWith('/embed/video/round/event-round/'));
    expect(load.queryParameters['autoplay'], '1');
  });

  testWidgets('Watch loads the URL-selected stream and keeps click-to-play', (
    tester,
  ) async {
    addTearDown(() => disposeTree(tester));
    const playlist = ResolvedBroadcastVideoStreams(
      source: BroadcastVideoSourceRef(scope: 'round', id: 'watch-round'),
      streams: [
        BroadcastVideoStream(
          id: 'first',
          label: 'First channel',
          provider: BroadcastVideoProvider.kick,
          sourceId: 'first-channel',
          url: 'https://kick.com/first-channel',
        ),
        BroadcastVideoStream(
          id: 'second',
          label: 'Second channel',
          provider: BroadcastVideoProvider.kick,
          sourceId: 'second-channel',
          url: 'https://kick.com/second-channel',
        ),
      ],
    );
    var selected = 'second';
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return BroadcastVideoPanel(
                  tourId: '',
                  tournamentStorageId: 'round/watch-round',
                  watch: (
                    playlist: playlist,
                    streamId: selected,
                    onSelect: (stream) => setState(() => selected = stream.id),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await _pumpUntilLoads(tester, 1);
    expect(
      _FakeWebViewPlatform.controllers.single.loads.single.path,
      '/embed/video/round/watch-round/second',
    );
    expect(
      _FakeWebViewPlatform
          .controllers
          .single
          .loads
          .single
          .queryParameters['autoplay'],
      '0',
    );
    tester
        .widget<BroadcastVideoToolbar>(find.byType(BroadcastVideoToolbar))
        .onSelect(playlist.streams.first);
    await tester.pumpAndSettle();
    expect(_FakeWebViewPlatform.controllers, hasLength(1));
    expect(_FakeWebViewPlatform.controllers.single.loads, hasLength(2));
    expect(
      _FakeWebViewPlatform.controllers.single.loads.last.path,
      '/embed/video/round/watch-round/first',
    );
  });

  testWidgets('analysis-only panels show flags and play without a link row', (
    tester,
  ) async {
    addTearDown(() => disposeTree(tester));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameVideoSourcesProvider.overrideWith(
            (ref, key) async => [
              for (final (name, id) in [
                ('A Chess', 'abcdefghijk'),
                ('B Chess', 'bcdefghijkl'),
              ])
                {
                  'id': 'analysis-$id',
                  'label': name,
                  'provider': 'youtube',
                  'sourceId': id,
                  'url': 'https://www.youtube.com/watch?v=$id',
                  'kind': 'analysis',
                  'authorName': name,
                  'language': 'tr',
                },
            ],
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(
            body: SizedBox(
              width: 500,
              child: BroadcastVideoPanel(
                tourId: '',
                roundId: '',
                gameId: 'recap-game',
                tournamentStorageId: 'recap-event',
                completed: true,
              ),
            ),
          ),
        ),
      ),
    );
    await _pumpUntilLoads(tester, 1);

    final flags = find.byType(RasterCountryFlag);
    expect(flags, findsNWidgets(2));
    final loads = _FakeWebViewPlatform.controllers.single.loads;
    expect(loads.single.path, '/embed/analysis-video');
    expect(loads.single.queryParameters['url'], contains('abcdefghijk'));
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(find.text('Open YouTube'), findsNothing);
    expect(find.textContaining('can only be watched'), findsNothing);

    await tester.tap(
      find.byKey(
        const ValueKey(
          'desktop-broadcast-video-language-stream:analysis-bcdefghijkl',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(loads.last.queryParameters['url'], contains('bcdefghijkl'));
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(find.text('Open YouTube'), findsNothing);
  });

  testWidgets('Combined plays the selected game original-group video', (
    tester,
  ) async {
    addTearDown(() => disposeTree(tester));
    final paths = <String>[];
    // Theme matches the existing fake-player harness.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameVideoSourcesProvider.overrideWith((ref, key) async => []),
          broadcastVideoStreamsClientProvider.overrideWithValue(
            BroadcastVideoStreamsClient(
              httpClient: MockClient((request) async {
                paths.add(request.url.path);
                final original = request.url.path.contains('/group-c-r2/');
                return http.Response(
                  jsonEncode({
                    'streams':
                        original
                            ? [
                              {
                                'id': 'kick-commentary',
                                'label': 'Commentary',
                                'provider': 'kick',
                                'sourceId': 'commentary',
                                'url': 'https://kick.com/commentary',
                                'language': 'en',
                              },
                            ]
                            : [],
                    'source':
                        original ? {'scope': 'tour', 'id': 'group-c'} : null,
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(
            body: SizedBox(
              width: 500,
              child: BroadcastVideoPanel(
                tourId: 'combined',
                roundId: 'combined-r2',
                gameId: 'mirror-game',
                tournamentStorageId: 'event',
              ),
            ),
          ),
        ),
      ),
    );
    await _pumpUntilLoads(tester, 1);
    expect(paths, contains('/api/broadcast/round/group-c-r2/video-streams'));
    expect(
      _FakeWebViewPlatform.controllers.single.loads.single,
      broadcastVideoEmbedPageUri(
        scope: 'tour',
        scopeId: 'group-c',
        streamId: 'kick-commentary',
        play: true,
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
      findsOneWidget,
    );
  });

  testWidgets('compact Watch discovers sources and loads only on selection', (
    tester,
  ) async {
    addTearDown(() => disposeTree(tester));
    var selected = false;
    late StateSetter setSurfaceState;
    final availability = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameVideoSourcesProvider.overrideWith(
            (ref, key) async => [
              {
                'id': 'phone-analysis',
                'label': 'Game recap',
                'provider': 'youtube',
                'sourceId': 'abcdefghijk',
                'url': 'https://www.youtube.com/watch?v=abcdefghijk',
                'kind': 'analysis',
                'authorName': 'ChessEver',
              },
            ],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setSurfaceState = setState;
                return BroadcastVideoPanel(
                  tourId: '',
                  gameId: 'phone-game',
                  tournamentStorageId: 'phone-event',
                  surfaceSelected: selected,
                  onAvailabilityChanged: availability.add,
                  onClose: () => setState(() => selected = false),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(availability, [true]);
    expect(_FakeWebViewPlatform.controllers, isEmpty);

    setSurfaceState(() => selected = true);
    await _pumpUntilLoads(tester, 1);
    final controller = _FakeWebViewPlatform.controllers.single;
    expect(controller.loads.single.path, '/embed/analysis-video');

    await tester.tap(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(selected, isFalse);
    expect(controller.loads.last, Uri.parse('about:blank'));
  });

  testWidgets('tab switches keep every broadcast player loaded', (
    tester,
  ) async {
    _Harness.index.value = 0;
    await tester.pumpWidget(const _Harness());
    // Only the foreground tab mounts a player; a background tab never
    // starts a hidden load.
    await _pumpUntilLoads(tester, 1);
    expect(_FakeWebViewPlatform.controllers.length, 1);
    final embedUrl = broadcastVideoEmbedPageUri(
      scope: 'round',
      scopeId: 'r1',
      streamId: 's1',
      play: true,
    );
    expect(_FakeWebViewPlatform.controllers.single.loads, <Uri>[embedUrl]);
    final tabAElement = _webViewElement(tester, _Harness.panelAKey);

    // Activating the second tab mounts its own player; the first tab keeps
    // rendering its slot (hidden by the tab stack) instead of unmounting.
    _Harness.index.value = 1;
    await _pumpUntilLoads(tester, 2);
    expect(_FakeWebViewPlatform.controllers.length, 2);
    for (final controller in _FakeWebViewPlatform.controllers) {
      expect(controller.loads, <Uri>[embedUrl]);
    }
    expect(
      find.descendant(
        of: find.byKey(_Harness.panelAKey, skipOffstage: false),
        matching: find.byType(WebViewWidget, skipOffstage: false),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    // No GlobalKey relocation machinery: the platform view must never move
    // between tree positions, which detaches it natively.
    final webViews =
        tester
            .widgetList<WebViewWidget>(
              find.byType(WebViewWidget, skipOffstage: false),
            )
            .toList();
    expect(webViews.length, 2);
    for (final webView in webViews) {
      expect(webView.key, isNot(isA<GlobalKey>()));
    }

    // Switching back issues no new load and keeps the same element.
    _Harness.index.value = 0;
    await tester.pump();
    await tester.pump();
    expect(_FakeWebViewPlatform.controllers.length, 2);
    for (final controller in _FakeWebViewPlatform.controllers) {
      expect(controller.loads, <Uri>[embedUrl]);
    }
    expect(_webViewElement(tester, _Harness.panelAKey), same(tabAElement));
    addTearDown(() => disposeTree(tester));
  });

  testWidgets('the stop-grace blanks a background player, then it reloads', (
    tester,
  ) async {
    _Harness.index.value = 0;
    await tester.pumpWidget(const _Harness());
    await _pumpUntilLoads(tester, 1);
    _Harness.index.value = 1;
    await _pumpUntilLoads(tester, 2);
    expect(_FakeWebViewPlatform.controllers.length, 2);

    // Park tab A in the background past the 20s grace: it blanks its player
    // (compliance: no background playback) and unmounts the blanked view.
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();

    final tabA = _FakeWebViewPlatform.controllers.firstWhere(
      (controller) => controller.loads.length > 1,
    );
    expect(tabA.loads, <Uri>[tabA.loads.first, Uri.parse('about:blank')]);
    expect(
      find.descendant(
        of: find.byKey(_Harness.panelAKey, skipOffstage: false),
        matching: find.byType(WebViewWidget, skipOffstage: false),
        skipOffstage: false,
      ),
      findsNothing,
    );
    // The foreground tab is untouched.
    final tabB = _FakeWebViewPlatform.controllers.firstWhere(
      (controller) => identical(controller, tabA) == false,
    );
    expect(tabB.loads.length, 1);

    // Returning reloads the same controller instead of creating a third one.
    _Harness.index.value = 0;
    await tester.pump();
    await tester.pump();
    expect(_FakeWebViewPlatform.controllers.length, 2);
    expect(tabA.loads.length, 3);
    expect(tabA.loads.first, tabA.loads.last);
    addTearDown(() => disposeTree(tester));
  });

  testWidgets('a background tab never starts a newly selected stream', (
    tester,
  ) async {
    _Harness.index.value = 0;
    await tester.pumpWidget(const _Harness());
    await _pumpUntilLoads(tester, 1);
    _Harness.index.value = 1;
    await _pumpUntilLoads(tester, 2);
    final firstUrl = broadcastVideoEmbedPageUri(
      scope: 'round',
      scopeId: 'r1',
      streamId: 's1',
      play: true,
    );
    final secondUrl = broadcastVideoEmbedPageUri(
      scope: 'round',
      scopeId: 'r1',
      streamId: 's2',
      play: true,
    );
    for (final controller in _FakeWebViewPlatform.controllers) {
      expect(controller.loads, <Uri>[firstUrl]);
    }

    // Both tabs share the tournament's stream choice. Retargeting it from
    // the foreground tab loads there at once but must not start a hidden
    // load on the background tab.
    ProviderScope.containerOf(
          tester.element(find.byType(PersistentIndexedStack)),
        )
        .read(broadcastVideoSessionPreferencesProvider.notifier)
        .write(
          'ce-video.v1:tour-x',
          const BroadcastVideoPreference(selectedId: 's2', visible: true),
        );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final tabB = _FakeWebViewPlatform.controllers.firstWhere(
      (controller) => controller.loads.length > 1,
    );
    expect(tabB.loads, <Uri>[firstUrl, secondUrl]);
    final tabA = _FakeWebViewPlatform.controllers.firstWhere(
      (controller) => identical(controller, tabB) == false,
    );
    expect(tabA.loads, <Uri>[firstUrl]);

    // Returning picks the new selection up on the same controller.
    _Harness.index.value = 0;
    await tester.pump();
    await tester.pump();
    expect(_FakeWebViewPlatform.controllers.length, 2);
    expect(tabA.loads, <Uri>[firstUrl, secondUrl]);
    addTearDown(() => disposeTree(tester));
  });

  testWidgets('language rail and overflow sit above the player', (
    tester,
  ) async {
    _Harness.index.value = 0;
    await tester.pumpWidget(const _Harness());
    await _pumpUntilLoads(tester, 1);

    final rail = tester.getRect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-languages')),
    );
    final toggle = tester.getRect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
    );
    final player = tester.getRect(find.byType(WebViewWidget));

    expect(rail.bottom, lessThanOrEqualTo(player.top));
    expect(toggle.bottom, lessThanOrEqualTo(player.top));
    // Web #890: the camera leads the rail, and the pin menu it replaced is gone.
    expect(toggle.right, lessThanOrEqualTo(rail.left));
    expect(find.text('⋯'), findsNothing);
    addTearDown(() => disposeTree(tester));
  });

  testWidgets('hiding the player keeps the camera toggle so it can return', (
    tester,
  ) async {
    _Harness.index.value = 0;
    await tester.pumpWidget(const _Harness());
    await _pumpUntilLoads(tester, 1);
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('desktop-broadcast-video-toggle'),
        ),
        matching: find.byIcon(Icons.videocam_rounded),
      ),
      findsOneWidget,
      reason: 'a visible video shows the un-slashed camera',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(WebViewWidget), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('desktop-broadcast-video-toggle'),
        ),
        matching: find.byIcon(Icons.videocam_off_rounded),
      ),
      findsOneWidget,
      reason: 'a hidden video shows the slashed camera',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('desktop-broadcast-video-toggle')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('desktop-broadcast-video-toggle'),
        ),
        matching: find.byIcon(Icons.videocam_rounded),
      ),
      findsOneWidget,
      reason: 'showing the player restores the camera icon',
    );
    addTearDown(() => disposeTree(tester));
  });

  testWidgets(
    'switching games and rounds in the same event keeps the live player and toolbar mounted without reloading',
    (tester) async {
      addTearDown(() => disposeTree(tester));
      final selection = ValueNotifier<({String roundId, String gameId})>((
        roundId: 'round-1',
        gameId: 'game-r1-b1',
      ));
      addTearDown(selection.dispose);
      const panelKey = Key('broadcast-panel-persistent-switch');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            broadcastVideoStreamsClientProvider.overrideWithValue(
              BroadcastVideoStreamsClient(
                httpClient: MockClient((request) async {
                  final roundId =
                      request.url.path.contains('round-2')
                          ? 'round-2'
                          : 'round-1';
                  return http.Response(
                    jsonEncode(<String, Object?>{
                      'source': <String, Object?>{
                        'scope': 'round',
                        'id': roundId,
                      },
                      'streams': <Object?>[
                        <String, Object?>{
                          'id': 'hikaru',
                          'label': 'GMHikaru',
                          'provider': 'kick',
                          'sourceId': 'gmhikaru',
                          'url': 'https://kick.com/gmhikaru',
                          'language': 'en',
                          'platforms': const ['web', 'desktop'],
                        },
                      ],
                    }),
                    200,
                  );
                }),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<({String roundId, String gameId})>(
                valueListenable: selection,
                builder: (context, current, _) {
                  return Center(
                    child: SizedBox(
                      width: 500,
                      child: BroadcastVideoPanel(
                        key: panelKey,
                        tourId: 'titled-tuesday',
                        tournamentStorageId: 'titled-tuesday',
                        roundId: current.roundId,
                        gameId: current.gameId,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await _pumpUntilLoads(tester, 1);
      final elementBefore = _webViewElement(tester, panelKey);
      final controllerBefore = _FakeWebViewPlatform.controllers.single;
      expect(controllerBefore.loads, hasLength(1));
      expect(find.byType(BroadcastVideoToolbar), findsOneWidget);

      // Switch to another game in the same round: toolbar stays visible on the
      // very first frame and no reload happens.
      selection.value = (roundId: 'round-1', gameId: 'game-r1-b2');
      await tester.pump();
      expect(find.byType(BroadcastVideoToolbar), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(_FakeWebViewPlatform.controllers, hasLength(1));
      expect(controllerBefore.loads, hasLength(1));
      expect(_webViewElement(tester, panelKey), same(elementBefore));

      // Switch to Round 2 with the exact same Kick stream URL under round-2's
      // embed scope: controller, WebViewElement, and iframe stay untouched!
      selection.value = (roundId: 'round-2', gameId: 'game-r2-b1');
      await tester.pump();
      expect(find.byType(BroadcastVideoToolbar), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      expect(_FakeWebViewPlatform.controllers, hasLength(1));
      expect(controllerBefore.loads, hasLength(1));
      expect(_webViewElement(tester, panelKey), same(elementBefore));
    },
  );

  testWidgets(
    'panel renders the plus circle before any stream exists and plays a local YouTube addition immediately',
    (tester) async {
      addTearDown(() => disposeTree(tester));
      var addTapped = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gameVideoSourcesProvider.overrideWith((ref, key) async => const []),
          ],
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
            home: Scaffold(
              body: SizedBox(
                width: 480,
                child: BroadcastVideoPanel(
                  tourId: '',
                  gameId: '',
                  tournamentStorageId: 'private-study-tab',
                  localVideoKey: 'pgn:private-prep-game',
                  localVideosSendForReview: false,
                  onAddVideo: () => addTapped++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final add = find.byKey(const ValueKey('desktop-broadcast-video-add'));
      expect(add, findsOneWidget);
      expect(find.byType(WebViewWidget), findsNothing);
      await tester.tap(add);
      await tester.pump();
      expect(addTapped, 1);

      // Adding a local YouTube stream renders it beside "+" and plays inline.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BroadcastVideoPanel)),
      );
      await container
          .read(localGameVideosProvider.notifier)
          .add(
            'pgn:private-prep-game',
            LocalGameVideo(
              videoId: 'dQw4w9WgXcQ',
              url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
              authorName: 'Prep Coach',
              addedAt: DateTime.utc(2026, 12, 16),
              unsent: false,
            ),
          );
      await _pumpUntilLoads(tester, 1);

      expect(
        _FakeWebViewPlatform.controllers.single.loads.single.path,
        '/embed/analysis-video',
      );
      expect(
        _FakeWebViewPlatform
            .controllers
            .single
            .loads
            .single
            .queryParameters['url'],
        contains('dQw4w9WgXcQ'),
      );

      // Adding a local Twitch stream stops the YouTube player and offers the
      // provider link instead of leaving YouTube playing underneath.
      await container
          .read(localGameVideosProvider.notifier)
          .add(
            'pgn:private-prep-game',
            LocalGameVideo(
              videoId: 'twitch-chessstreamer',
              url: 'https://www.twitch.tv/chessstreamer',
              authorName: 'chessstreamer',
              addedAt: DateTime.utc(2026, 12, 16, 1),
              unsent: false,
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Open Twitch'), findsOneWidget);
      expect(
        _FakeWebViewPlatform.controllers.single.loads.last,
        Uri.parse('about:blank'),
      );
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('a collection video plays for its own game only', (tester) async {
    addTearDown(() => disposeTree(tester));
    const videoA = CollectionGameVideo(
      gameId: 'g0',
      url: 'https://www.youtube.com/watch?v=aaaaaaaaaaa',
      author: 'Sample Author',
    );
    const videoC = CollectionGameVideo(
      gameId: 'g2',
      url: 'https://www.youtube.com/watch?v=ccccccccccc',
      author: 'Sample Author',
    );
    final lookups = <({String gameId, String? pgn})>[];
    final available = <bool>[];
    Future<void> show(
      String game,
      CollectionGameVideo? video, {
      bool compact = false,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameVideoSourcesProvider.overrideWith((ref, key) async {
            lookups.add(key);
            return const [];
          }),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.android),
          home: Scaffold(
            body: SizedBox(
              width: compact ? 390 : 480,
              child: BroadcastVideoPanel(
                key: ValueKey(compact),
                tourId: '',
                gameId: game,
                completed: true,
                tournamentStorageId: 'collection-tab',
                analysisLookup: (gameId: '', pgn: null),
                collectionVideo: video,
                localVideoKey: 'pgn:$game',
                onClose: compact ? () {} : null,
                onAvailabilityChanged: available.add,
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await show('g0', videoA);
    await _pumpUntilLoads(tester, 1);
    final loads = _FakeWebViewPlatform.controllers.single.loads;
    expect(loads.single.path, '/embed/analysis-video');
    expect(loads.single.queryParameters['url'], contains('aaaaaaaaaaa'));

    // The next game has no video: nothing keeps playing.
    await show('g1', null);
    await settle();
    expect(loads.last, Uri.parse('about:blank'));
    expect(find.byType(WebViewWidget), findsNothing);
    expect(available.last, isFalse);

    await show('g2', videoC);
    await settle();
    expect(loads.last.queryParameters['url'], contains('ccccccccccc'));
    await show('g0', videoA);
    await settle();
    expect(loads.last.queryParameters['url'], contains('aaaaaaaaaaa'));

    // Signed out or Premium ended on the same game: it stops too.
    await show('g0', null);
    await settle();
    expect(loads.last, Uri.parse('about:blank'));
    expect(find.byType(WebViewWidget), findsNothing);

    // The reader's own video sits beside the collection's and leads.
    await show('g0', videoA);
    await settle();
    await ProviderScope.containerOf(
          tester.element(find.byType(BroadcastVideoPanel)),
        )
        .read(localGameVideosProvider.notifier)
        .add(
          'pgn:g0',
          LocalGameVideo(
            videoId: 'mmmmmmmmmmm',
            url: 'https://www.youtube.com/watch?v=mmmmmmmmmmm',
            authorName: 'Mine',
            addedAt: DateTime.utc(2026),
          ),
        );
    await settle();
    expect(loads.last.queryParameters['url'], contains('mmmmmmmmmmm'));
    expect(
      tester
          .widget<BroadcastVideoToolbar>(find.byType(BroadcastVideoToolbar))
          .streams
          .map((stream) => stream.id),
      ['local-mmmmmmmmmmm', 'collection-video:g0'],
    );

    // Phone width: the Watch surface plays it as well.
    _FakeWebViewPlatform.reset();
    await show('g2', videoC, compact: true);
    await _pumpUntilLoads(tester, 1);
    expect(
      _FakeWebViewPlatform
          .controllers
          .single
          .loads
          .single
          .queryParameters['url'],
      contains('ccccccccccc'),
    );
    expect(lookups, everyElement((gameId: '', pgn: null)));
    await tester.pump(const Duration(seconds: 5));
  });
}

Element _webViewElement(WidgetTester tester, Key panelKey) {
  return tester.element(
    find.descendant(
      of: find.byKey(panelKey),
      matching: find.byType(WebViewWidget),
    ),
  );
}

/// Pumps until [count] controllers exist and each has issued its first load.
Future<void> _pumpUntilLoads(WidgetTester tester, int count) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    final controllers = _FakeWebViewPlatform.controllers;
    if (controllers.length == count &&
        controllers.every((controller) => controller.loads.isNotEmpty)) {
      // One more frame so post-load rebuilds land.
      await tester.pump(const Duration(milliseconds: 100));
      return;
    }
  }
  fail(
    'expected $count loaded players, '
    'have ${_FakeWebViewPlatform.controllers.length}',
  );
}

class _Harness extends StatelessWidget {
  const _Harness();

  static final ValueNotifier<int> index = ValueNotifier<int>(0);
  static const Key panelAKey = Key('broadcast-panel-a');
  static const Key panelBKey = Key('broadcast-panel-b');

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        broadcastVideoStreamsClientProvider.overrideWithValue(
          BroadcastVideoStreamsClient(
            httpClient: MockClient((_) async {
              return http.Response(
                jsonEncode(<String, Object?>{
                  'streams': <Object?>[
                    <String, Object?>{
                      'id': 's1',
                      'label': 'Main',
                      'provider': 'twitch',
                      'sourceId': 'chess',
                      'url': 'https://twitch.tv/chess',
                    },
                    <String, Object?>{
                      'id': 's2',
                      'label': 'Second',
                      'provider': 'twitch',
                      'sourceId': 'chess2',
                      'url': 'https://twitch.tv/chess2',
                    },
                  ],
                  'source': <String, Object?>{'scope': 'round', 'id': 'r1'},
                }),
                200,
              );
            }),
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (context, active, _) {
              return PersistentIndexedStack(
                index: active,
                children: [
                  KeyedSubtree(
                    key: const ValueKey<String>('desktop-tab:a:board'),
                    child: Center(
                      child: SizedBox(
                        width: 500,
                        child: BroadcastVideoPanel(
                          key: panelAKey,
                          tourId: 'tour-x',
                          tournamentStorageId: 'tour-x',
                          roundId: 'round-1',
                          active: active == 0,
                        ),
                      ),
                    ),
                  ),
                  KeyedSubtree(
                    key: const ValueKey<String>('desktop-tab:b:board'),
                    child: Center(
                      child: SizedBox(
                        width: 500,
                        child: BroadcastVideoPanel(
                          key: panelBKey,
                          tourId: 'tour-x',
                          tournamentStorageId: 'tour-x',
                          roundId: 'round-1',
                          active: active == 1,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FakeWebViewPlatform extends WebViewPlatform {
  static final List<_FakePlatformController> controllers =
      <_FakePlatformController>[];

  static void reset() => controllers.clear();

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = _FakePlatformController(params);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _FakePlatformWidget(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _FakeNavigationDelegate(params);
}

class _FakePlatformController extends PlatformWebViewController {
  _FakePlatformController(super.params) : super.implementation();

  final List<Uri> loads = <Uri>[];

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loads.add(params.uri);
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async => true;

  @override
  Future<void> setFullscreenDelegate(
    WebViewFullscreenDelegate? delegate,
  ) async {}
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {}

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {}
}

class _FakePlatformWidget extends PlatformWebViewWidget {
  _FakePlatformWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
