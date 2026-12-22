import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/desktop_events_panes.dart';
import 'package:chessever/desktop/events/event_players.dart';
import 'package:chessever/desktop/events/event_players_view.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/desktop_page_title.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';

import 'support/phone_screenshots.dart';
import 'event_player_board_scope_test.dart' as fixtures;

// Set PHONE_SHOTS_DIR to an output folder, then run
// flutter test --no-pub test/desktop/event_players_test.dart
// for event-{320,390,full,desktop}-players.png.

// A sample field with different levels of completeness, not a live event.
Map<String, dynamic> _player(
  String name,
  String federation,
  int rating,
  String path,
) => {
  'name': name,
  'federation': federation,
  'rating': rating,
  'title': 'GM',
  'href': '/player/$path',
};

final _roster = {
  'heading': 'Invited players',
  'note':
      'Ratings are from the invitation list. The draw will be published separately.',
  'sections': [
    {
      'name': 'Masters',
      'totalPlayers': 5,
      'averageRating': 2788,
      'players': [
        _player('Magnus Carlsen', 'NOR', 2860, 'magnus-carlsen/1503014'),
        _player('Hikaru Nakamura', 'USA', 2800, 'hikaru-nakamura/2016192'),
        _player('Alireza Firouzja', 'FRA', 2797, 'alireza-firouzja/12573981'),
        _player('Wesley So', 'USA', 2745, 'wesley-so/5202213'),
        _player('Fabiano Caruana', 'USA', 2738, 'fabiano-caruana/2020009'),
      ],
    },
    {
      'name': 'Challengers',
      'totalPlayers': 6,
      'averageRating': 2697,
      'players': [
        _player('Javokhir Sindarov', 'UZB', 2725, 'javokhir-sindarov/14205483'),
        _player('Nihal Sarin', 'IND', 2721, 'nihal-sarin/25092340'),
        _player(
          'Praggnanandhaa Rameshbabu',
          'IND',
          2712,
          'praggnanandhaa-r/25059530',
        ),
        _player('Vincent Keymer', 'GER', 2628, 'vincent-keymer/12940690'),
      ],
    },
  ],
};

class _Profiles implements ChessPlayerRepository {
  @override
  Future<ChessPlayer?> getPlayerByFideId(int fideId) async =>
      fideId == 1503014
          ? const ChessPlayer(fideid: 1503014, name: 'Carlsen, Magnus')
          : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Groups implements GroupBroadcastRepository {
  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) async =>
      GroupBroadcast(
        id: 'winter',
        name: 'Winter Invitational',
        createdAt: DateTime(2026),
        search: [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EventGames extends EventPlayerGamesNotifier {
  _EventGames(this.load);
  final Future<List<GamesTourModel>> Function(EventPlayerGamesKey) load;

  @override
  Future<List<GamesTourModel>> build(EventPlayerGamesKey arg) => load(arg);
}

GamesTourModel _game(EventPlayerGamesKey key) {
  final game = fixtures.model(1);
  return game.copyWith(
    tourId: key.tourId,
    whitePlayer: game.whitePlayer.copyWith(
      name: key.playerName,
      fideId: key.fideId,
    ),
  );
}

Future<ProviderContainer> _event(
  WidgetTester tester,
  Size size, {
  bool fromGames = false,
  bool live = false,
  bool legacy = false,
  Future<List<GamesTourModel>> Function(EventPlayerGamesKey)? load,
}) async {
  final started = fromGames || live;
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      chessPlayerRepositoryProvider.overrideWithValue(_Profiles()),
      if (load != null) ...[
        groupBroadcastRepositoryProvider.overrideWithValue(_Groups()),
        eventPlayerGamesProvider.overrideWith(() => _EventGames(load)),
        officialRoundResultsProvider.overrideWith((_, _) async => []),
      ],
      eventDetailsProvider.overrideWith(
        (_, request) async => EventDetails({
          'card': {
            'slug': 'invitational',
            'title': 'Winter Invitational',
            'location': 'London, England',
            'state':
                started
                    ? 'live'
                    : load == null
                    ? 'upcoming'
                    : 'current',
          },
          if (load != null) 'tour': 'Other001',
          if (load != null)
            'tours': [
              {'id': 'Other001', 'title': 'Challengers'},
              {'id': 'Main0001', 'title': 'Winter Invitational | Masters'},
            ],
          'sections': [
            'about',
            'games',
            'players',
            'results',
            'schedule',
            'news',
          ],
          'initialSection': 'about',
          'edition': '2026',
          if (started && request.section != EventSection.games)
            'tour': 'Main0001',
          if (started)
            'rounds': [
              {'id': 'first', 'title': 'Round 1'},
            ],
          if (request.section == EventSection.games)
            'coverage': ['standings', 'players'],
          if (!legacy) 'hasPlayerRoster': true,
          if (!legacy && request.section == EventSection.players)
            'players': _roster,
          'entries': [
            if (request.section == EventSection.players)
              {'group': 'roster', 'title': 'Legacy row', 'description': '2600'},
          ],
        }),
      ),
    ],
  );
  addTearDown(container.dispose);
  final id = openEventLocation(
    container,
    parseEventLocation(
      Uri.parse(
        '/events/invitational/${fromGames ? 'games' : 'players'}?edition=2026',
      ),
    )!,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: phoneShotKey,
        child: WidgetsApp(
          debugShowCheckedModeBanner: false,
          color: kBackgroundColor,
          textStyle: const TextStyle(fontFamily: 'Geist', color: kWhiteColor),
          builder:
              (context, _) => CompactWebLayout(
                enabled: true,
                child: ColoredBox(
                  color: kBackgroundColor,
                  child: Column(
                    children: [
                      Expanded(child: DesktopEventDetailPane(tabId: id)),
                      if (isCompactWebViewport(size))
                        PhoneDock(
                          section: PhoneDockSection.events,
                          onHome: () {},
                          onEvents: () {},
                          onProfile: () {},
                          onBotvinnik: () {},
                        ),
                    ],
                  ),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  if (shots != null) setUpAll(loadPhoneFonts);

  for (final size in [const Size(390, 664), const Size(1280, 920)]) {
    testWidgets(
      'cold roster opens the verified section for a player at $size',
      (tester) async {
        final calls = <EventPlayerGamesKey>[];
        final container = await _event(
          tester,
          size,
          load: (key) async {
            calls.add(key);
            return [_game(key)];
          },
        );
        final before = container.read(desktopTabsProvider).activeId!;
        expect(calls, isEmpty);
        await tester.tap(find.text('Magnus Carlsen'));
        await tester.pumpAndSettle();
        expect(calls.single.tourId, 'Main0001');
        expect(calls.single.fideId, 1503014);
        final tab = container.read(desktopTabsProvider).active!;
        expect(tab.kind, TabKind.playerScoreCard);
        final source =
            container.read(playerScoreCardContextByTabIdProvider)[tab.id]!;
        expect(source.tourId, 'Main0001');
        expect(source.selectedBroadcast?.id, 'winter');
        expect(source.gamesContext?.single.tourId, 'Main0001');
        expect(
          container.read(desktopWebLocationProvider),
          endsWith('/Main0001/player/1503014'),
        );
        container.read(desktopTabsProvider.notifier).activate(before);
        await tester.pumpAndSettle();
        expect(
          container.read(desktopWebLocationProvider),
          '/events/invitational/players?edition=2026',
        );
      },
    );
  }

  testWidgets('a published player without results still opens a profile', (
    tester,
  ) async {
    final container = await _event(
      tester,
      const Size(390, 664),
      load: (_) async => [],
    );
    await tester.tap(find.text('Magnus Carlsen'));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(
      container.read(desktopTabsProvider).active!.kind,
      TabKind.playerProfile,
    );
  });

  testWidgets('leaving and returning cancels a pending roster tap', (
    tester,
  ) async {
    final pending = Completer<List<GamesTourModel>>();
    final container = await _event(
      tester,
      const Size(390, 664),
      load: (_) => pending.future,
    );
    final before = container.read(desktopTabsProvider).activeId!;
    await tester.tap(find.text('Magnus Carlsen'));
    await tester.pump();
    final tabs = container.read(desktopTabsProvider.notifier);
    tabs.open(TabKind.players);
    await tester.pump();
    tabs.activate(before);
    pending.complete([]);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(container.read(desktopTabsProvider).activeId, before);
    expect(container.read(playerScoreCardByTabIdProvider), isEmpty);
  });

  for (final (size, name) in [
    (const Size(320, 568), '320'),
    (const Size(390, 664), '390'),
    (const Size(390, 1350), 'full'),
    (const Size(1280, 920), 'desktop'),
  ]) {
    testWidgets('published sections and field note at $size', (tester) async {
      final container = await _event(tester, size);
      final id = container.read(desktopTabsProvider).activeId!;
      expect(
        container.read(eventLocationByTabProvider)[id]?.section,
        EventSection.players,
      );
      expect(find.text('Legacy row'), findsNothing);
      expect(find.text('Invited players'), findsOneWidget);
      expect(find.text('Masters'), findsOneWidget);
      expect(find.byType(FederationFlag), findsWidgets);
      expect(find.text('GM'), findsWidgets);
      expect(find.text('Magnus Carlsen'), findsOneWidget);
      expect(find.text('2860'), findsOneWidget);
      expect(find.text('Average rating 2788'), findsOneWidget);
      expect(find.text('5/5 announced'), findsNothing);
      expect(tester.takeException(), isNull);
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'event-$name-players');
      }
      final scroll = find.descendant(
        of: find.byType(EventPlayersView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Challengers'),
        160,
        scrollable: scroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Challengers'), findsOneWidget);
      expect(find.text('4/6 announced'), findsOneWidget);
      final note = find.text(_roster['note']! as String);
      await tester.scrollUntilVisible(note, 160, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(find.text('Announced players average 2697'), findsOneWidget);
      expect(note, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(1200, 840), const Size(390, 664)]) {
    testWidgets('a direct Players link keeps the live roster at $size', (
      tester,
    ) async {
      final container = await _event(tester, size, live: true);
      expect(find.text('Masters'), findsOneWidget);
      expect(find.text('Standings'), findsOneWidget);
      expect(
        container.read(desktopWebLocationProvider),
        '/events/invitational/players?edition=2026',
      );
      expect(
        container.read(desktopPageTitleProvider),
        'Winter Invitational Players',
      );
      await tester.tap(find.text('Standings'));
      await tester.pumpAndSettle();
      expect(
        container.read(desktopWebLocationProvider),
        '/events/invitational/standings?edition=2026',
      );
    });
  }

  testWidgets(
    'desktop keeps the published roster in About alongside a single Standings tab',
    (tester) async {
      final container = await _event(
        tester,
        const Size(1200, 840),
        fromGames: true,
      );
      final id = container.read(desktopTabsProvider).activeId!;
      expect(find.text('Standings'), findsOneWidget);
      expect(find.text('Players'), findsNothing);
      expect(find.text('Results'), findsNothing);
      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();
      expect(find.text('Standings'), findsOneWidget);
      await tester.tap(find.text('View roster'));
      await tester.pumpAndSettle();
      expect(find.text('Masters'), findsOneWidget);
      expect(
        eventLocationUri(
          container.read(eventLocationByTabProvider)[id]!,
        ).toString(),
        '/events/invitational/players?edition=2026',
      );
    },
  );

  testWidgets(
    'phone tap opens the verified profile and preserves the event tab',
    (tester) async {
      await tester.runAsync(warmBundledMemorialPlayerCatalog);
      final container = await _event(tester, const Size(390, 664));
      final before = container.read(desktopTabsProvider).activeId!;
      await tester.tap(find.text('Magnus Carlsen'));
      // The warmed catalog future was created in a real asynchronous zone.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.playerProfile);
      expect(
        container.read(playerProfileByTabIdProvider)[tab.id]?.fideId,
        1503014,
      );
      container.read(desktopTabsProvider.notifier).activate(before);
      await tester.pumpAndSettle();
      expect(
        container.read(eventLocationByTabProvider)[before]?.section,
        EventSection.players,
      );
      expect(find.text('Magnus Carlsen'), findsOneWidget);
    },
  );

  testWidgets(
    'older responses and count-only broadcasts retain existing navigation',
    (tester) async {
      await _event(
        tester,
        const Size(1280, 920),
        legacy: true,
        fromGames: true,
      );
      expect(find.text('Standings'), findsOneWidget);
      expect(find.text('Players'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await _event(tester, const Size(390, 664), legacy: true);
      expect(find.text('Legacy row'), findsOneWidget);
      expect(find.text('2600'), findsOneWidget);
    },
  );

  testWidgets('named and count-only fields need no profile data', (
    tester,
  ) async {
    for (final named in [null, 'The finalists will be announced in June.']) {
      final players =
          EventPlayers.parse({
            'heading': 'Players',
            'count': 1,
            'sections': [],
            'named': named,
          })!;
      await tester.pumpWidget(
        WidgetsApp(
          color: kBackgroundColor,
          builder:
              (_, _) => EventPlayersView(
                players: players,
                onOpen: (_, _) => fail('No links'),
              ),
        ),
      );
      expect(find.text('1 player'), findsOneWidget);
      if (named != null) expect(find.text(named), findsOneWidget);
    }
    expect(EventPlayers.parse({'sections': []}), isNull);
  });

  testWidgets(
    'a large roster builds just the visible rows and scrolls to the last player',
    (tester) async {
      final players =
          EventPlayers.parse({
            'heading': 'Players',
            'sections': [
              {
                'players': List.generate(
                  2000,
                  (index) => {'name': 'Player $index'},
                ),
              },
            ],
          })!;
      await tester.pumpWidget(
        WidgetsApp(
          color: kBackgroundColor,
          builder:
              (_, _) => EventPlayersView(
                players: players,
                onOpen: (_, _) => fail('No links'),
              ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Player 0'), findsOneWidget);
      expect(find.text('Player 1999'), findsNothing);
      final scroll =
          Scrollable.of(tester.element(find.text('Player 0'))).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Player 1999').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only published profile links respond to tap and keyboard', (
    tester,
  ) async {
    final records =
        EventPlayers.parse({
          'heading': 'Featured players',
          'count': 1234,
          'hasCountBySection': true,
          'sections': [
            {
              'players': [
                {'name': 'TBD'},
                {'name': 'Invalid', 'href': '/player/no-id/0'},
                {
                  'name': 'External',
                  'href': 'https://example.org/player/test/1',
                },
                _player(
                  'Praggnanandhaa Rameshbabu',
                  'IND',
                  2712,
                  'praggnanandhaa-r/25059530',
                ),
              ],
            },
          ],
        })!;
    final opened = <String>[];
    await tester.pumpWidget(
      WidgetsApp(
        color: kBackgroundColor,
        builder:
            (_, _) => FocusScope(
              autofocus: true,
              child: EventPlayersView(
                players: records,
                onOpen: (_, player) => opened.add(player.href!),
              ),
            ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1,234 players in this section'), findsOneWidget);
    for (final name in ['TBD', 'Invalid', 'External']) {
      await tester.tap(find.text(name));
    }
    expect(opened, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      Focus.of(
        tester.element(find.text('Praggnanandhaa Rameshbabu')),
      ).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, ['/player/praggnanandhaa-r/25059530']);
  });
}
