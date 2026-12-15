import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/services/broadcast_video_streams.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/broadcast_video_streams_provider.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:chessever/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';

import 'support/phone_screenshots.dart';

const _title = 'FIDE Freestyle Chess World Championship 2027 - Qualifiers';

class _Group implements GroupBroadcastRepository {
  const _Group(this.group);
  final GroupBroadcast group;

  @override
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String id,
  ) async => (id: 'league-open', slug: 'league-open');

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async => group;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rounds implements RoundRepository {
  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async =>
      (await getRoundsByTourId(tourId)).first;

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [
    Round(
      id: 'first',
      slug: 'first',
      tourId: tourId,
      tourSlug: tourId,
      name: 'Open',
      createdAt: DateTime.utc(2026, 12, 11),
      startsAt: DateTime.utc(2026, 12, 11, 19, 31),
      url: '',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Boards extends GamesLocalStorage {
  _Boards(super.ref, this.boards);
  final List<Games> boards;

  @override
  Future<List<Games>> getCachedGames(String tourId) async => const [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
  }) async => boards;
}

/// Captures the current frame as is (the shared helper pumps 175 ms first).
Future<void> _captureNow(WidgetTester tester, String dir, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(phoneShotKey),
  );
  final image = await tester.runAsync(() => boundary.toImage());
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  image!.dispose();
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// The event Games page (`chessever.com/events/<slug>/games`): the big event
/// header folds into a one-line bar as the boards scroll, and comes back at
/// the top. `EVENT_FOLD_SHOTS_DIR=<dir>` also writes top / mid / scrolled
/// screenshots at 1280, 768 and 375 px.
void main() {
  final shots = Platform.environment['EVENT_FOLD_SHOTS_DIR'];
  // Set when rendering the same screens from a build without the fold.
  final before = Platform.environment['EVENT_FOLD_BEFORE'] == '1';

  for (final width in [1280.0, 768.0, 375.0]) {
    testWidgets('event Games header folds while boards scroll at ${width}px', (
      tester,
    ) async {
      final phone = width < 600;
      await tester.binding.setSurfaceSize(Size(width, phone ? 760 : 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Real fonts: the Ahem test font makes the hero taller than the window.
      await tester.runAsync(loadPhoneFonts);
      final group = GroupBroadcast(
        id: 'league-group',
        createdAt: DateTime.utc(2026, 11, 30),
        name: _title,
        search: const [],
      );
      final tour = Tour(
        id: 'league-open',
        name: 'Open',
        slug: 'league-open',
        info: const TourInfo(format: 'Knockout', tc: '15+10'),
        createdAt: DateTime.utc(2026, 11, 30),
        url: '',
        tier: 1,
        dates: [DateTime.utc(2026, 11, 30)],
        players: const [],
        groupBroadcastId: group.id,
      );
      const names = [
        ('Duda, Jan-Krzysztof', 'Terry, Renato'),
        ('Niemann, Hans Moke', 'Yakubboev, Nodirbek'),
        ('Carlsen, Magnus', 'Keymer, Vincent'),
        ('Caruana, Fabiano', 'So, Wesley'),
        ('Nakamura, Hikaru', 'Aronian, Levon'),
        ('Firouzja, Alireza', 'Gukesh, D'),
      ];
      final boards = [
        for (var i = 0; i < 24; i++)
          Games(
            id: 'board-$i',
            roundId: 'first',
            roundSlug: 'first',
            tourId: tour.id,
            tourSlug: tour.slug,
            status: i.isEven ? '1-0' : '*',
            boardNr: i + 1,
            lastMove: 'e2e4',
            fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
            players: [
              Player.fromJson({'name': names[i % names.length].$1}),
              Player.fromJson({'name': names[i % names.length].$2}),
            ],
          ),
      ];
      final container = ProviderContainer(
        overrides: [
          desktopEventsReaderProvider.overrideWithValue(
            DesktopEventsReader(
              MockClient(
                (request) async => http.Response(
                  jsonEncode({
                    'card': {
                      'slug': 'league',
                      'title': _title,
                      'state': 'live',
                      'start': '2026-11-30',
                      'end': '2026-12-18',
                      'location': 'Online',
                    },
                    'sections': ['about', 'games', 'schedule'],
                    'initialSection': 'games',
                    'coverage': ['standings'],
                    'tour': tour.id,
                    'tours': [
                      {'id': tour.id, 'title': 'Open'},
                    ],
                    'rounds': [
                      {'id': 'first', 'slug': 'first', 'title': 'Open'},
                    ],
                  }),
                  200,
                ),
              ),
            ),
          ),
          groupBroadcastRepositoryProvider.overrideWithValue(_Group(group)),
          broadcastVideoStreamsClientProvider.overrideWithValue(
            BroadcastVideoStreamsClient(
              httpClient: MockClient(
                (_) async => http.Response(
                  jsonEncode({
                    'streams': [],
                    'source': {'scope': 'tour', 'id': tour.id},
                  }),
                  200,
                ),
              ),
            ),
          ),
          initialGroupToursProvider.overrideWith((_, _) async => [tour]),
          roundRepositoryProvider.overrideWithValue(_Rounds()),
          gamesLocalStorage.overrideWith((ref) => _Boards(ref, boards)),
          liveRoundsIdProvider.overrideWith((_) => Stream.value(const [])),
          liveTourIdProvider.overrideWith((_) => Stream.value([tour.id])),
          shouldStreamProvider.overrideWith((_) => false),
        ],
      );
      addTearDown(container.dispose);
      final tabId = openEventLocation(
        container,
        parseEventLocation(Uri.parse('/events/league/games?tour=league-open'))!,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Geist'),
            ),
            home: Scaffold(
              body: CompactWebLayout(
                enabled: phone,
                child: RepaintBoundary(
                  key: phoneShotKey,
                  child: ColoredBox(
                    color: const Color(0xff141416),
                    child: Builder(
                      builder: (context) {
                        ResponsiveHelper.init(context);
                        return DesktopEventDetailPane(tabId: tabId);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        if (find.byType(LiveDesktopGameCard).evaluate().length > 2) break;
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LiveDesktopGameCard), findsWidgets);
      final name = '${width.toInt()}';
      if (shots != null) await capturePhoneShot(tester, shots, '$name-top');

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final at = Offset(width / 2, phone ? 640 : 760);
      await tester.sendEventToBinding(pointer.hover(at));
      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
        // One frame applies the scroll, the next starts any fold.
        await tester.pump();
        await tester.pump();
      }

      await wheel(160);
      // The wheel scroll itself animates; once it passes 24 px the fold
      // starts. Capture about a third of the way into the 220 ms fold.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 40));
      if (shots != null) await _captureNow(tester, shots, '$name-mid');
      await tester.pump(const Duration(milliseconds: 300));
      await wheel(600);
      await tester.pump(const Duration(milliseconds: 300));
      if (shots != null) {
        await capturePhoneShot(tester, shots, '$name-scrolled');
      }

      if (!before && !phone) {
        // Folded: the bar keeps the event, its tabs and search; the full
        // header is out of the way and the boards have the pane.
        final layout = find.byType(CollapsingHeaderLayout);
        expect(layout, findsOneWidget);
        expect(
          find.byKey(const ValueKey('collapsed-header-reveal')).hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Games').hitTestable(), findsOneWidget);
        final bar = tester.getRect(
          find.byKey(const ValueKey('collapsed-header-reveal')),
        );
        expect(bar.bottom, lessThan(80));

        // The bar's expand control drops the full header over the boards.
        await tester.tap(find.byKey(const ValueKey('collapsed-header-reveal')));
        // The first frame starts the animation; the next ones run it.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        if (shots != null) await capturePhoneShot(tester, shots, '$name-peek');
        expect(find.text('← Events').hitTestable(), findsOneWidget);

        // Back at the top, the header opens in place.
        await wheel(-5000);
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          find.byKey(const ValueKey('collapsed-header-reveal')).hitTestable(),
          findsNothing,
        );
        expect(find.text('← Events').hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }
}
