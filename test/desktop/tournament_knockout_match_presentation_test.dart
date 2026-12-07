import 'dart:convert';
import 'dart:io';

import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/desktop/panes/tournament_detail_pane.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/backfilled_federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('optional real Total Chess snapshot preserves every source game', () {
    final path = Platform.environment['CHESSEVER_TOTAL_CHESS_SNAPSHOT']!;
    final rows = jsonDecode(File(path).readAsStringSync()) as List;
    final games =
        rows
            .map(
              (row) => GamesTourModel.fromGame(
                Games.fromJson(Map<String, dynamic>.from(row as Map)),
              ),
            )
            .toList();
    final sections = desktopKnockoutMatchSections(games);
    expect(sections, hasLength(12));
    final renderedIds = [
      for (final section in sections)
        for (final group in section.totalChessGroups)
          for (final game in group.games) game.gameId,
    ];
    expect(renderedIds, hasLength(173));
    expect(renderedIds.toSet(), games.map((game) => game.gameId).toSet());
    expect(
      sections
          .expand((section) => section.totalChessGroups)
          .where((group) => group.label == 'Armageddon'),
      hasLength(5),
    );
    expect(
      sections
          .expand((section) => section.totalChessGroups)
          .where((group) => group.label == 'Day 1'),
      hasLength(12),
    );
    expect(
      sections
          .expand((section) => section.totalChessGroups)
          .where((group) => group.label == 'Day 2'),
      hasLength(12),
    );
    final receipt = Platform.environment['CHESSEVER_TOTAL_CHESS_RECEIPT'];
    if (receipt != null) {
      File(receipt).writeAsStringSync(
        jsonEncode([
          for (final section in sections)
            {
              'player1': section.header.player1,
              'player2': section.header.player2,
              'groups': [
                for (final group in section.totalChessGroups)
                  {
                    'label': group.label,
                    'score': group.score,
                    'ids': group.games.map((game) => game.gameId).toList(),
                  },
              ],
            },
        ]),
      );
    }
  }, skip: Platform.environment['CHESSEVER_TOTAL_CHESS_SNAPSHOT'] == null);

  // Total Chess World Championship Tour Pilot 2026, Semifinals (qEXour3L) on
  // 2026-11-17: every game of the stage published on day one as a 0-move `*`
  // board. Games 1-4 played, Game 5 in play.
  group('stages published up front', () {
    GamesTourModel leg(
      int n,
      String white,
      String black, {
      required bool played,
      required bool finished,
      required DateTime roundStart,
    }) => _game(
      '$white-$n',
      n.isOdd ? white : black,
      n.isOdd ? black : white,
      roundSlug: 'game-$n',
      gameStatus: finished ? GameStatus.draw : GameStatus.ongoing,
      roundStartsAt: roundStart,
    ).copyWith(
      lastMove: played ? 'e2e4' : null,
      lastMoveTime: played ? roundStart.add(const Duration(minutes: 5)) : null,
      whiteClockSeconds: played ? 300 : null,
      blackClockSeconds: played ? 300 : null,
    );

    final day = DateTime.utc(2026, 11, 17, 14);
    final games = [
      for (var n = 1; n <= 8; n++)
        leg(
          n,
          'Giri, Anish',
          'Vachier-Lagrave, Maxime',
          played: n <= 5,
          finished: n <= 4,
          roundStart: day.add(Duration(hours: n)),
        ),
      // A match that started later but has nothing in play right now.
      for (var n = 1; n <= 8; n++)
        leg(
          n,
          'Caruana, Fabiano',
          'Firouzja, Alireza',
          played: n <= 4,
          finished: n <= 4,
          roundStart: day.add(Duration(hours: n + 1)),
        ),
    ];

    test('between games, matches keep board order', () {
      final finishedOnly = [
        for (final game in games)
          if (game.roundSlug != 'game-5') game,
      ];
      final withBoards = [
        for (final game in finishedOnly)
          game.copyWith(
            roundId: 'round-${game.roundSlug}',
            // Caruana-Firouzja started and finished later, on board 2.
            boardNr:
                game.whitePlayer.name.startsWith('Caruana') ||
                        game.blackPlayer.name.startsWith('Caruana')
                    ? 2
                    : 1,
          ),
      ];
      expect(
        [
          for (final section in desktopKnockoutMatchSections(withBoards))
            section.header.player1,
        ],
        ['Giri, Anish', 'Caruana, Fabiano'],
      );
    });

    test('side by side, board order holds while another match plays', () {
      // Giri-MVL (board 1) finished Game 5 first; Caruana-Firouzja (board 2)
      // is still playing a game.
      final sideBySide = [
        for (final game in games)
          if (!(game.roundSlug == 'game-5' &&
                  game.whitePlayer.name.startsWith('Caruana') ||
              game.blackPlayer.name.startsWith('Caruana')))
            game.copyWith(
              roundId: 'round-${game.roundSlug}',
              boardNr:
                  game.whitePlayer.name.startsWith('Giri') ||
                          game.blackPlayer.name.startsWith('Giri')
                      ? 1
                      : 2,
              gameStatus:
                  game.roundSlug == 'game-5'
                      ? GameStatus.draw
                      : game.gameStatus,
            ),
        _game(
          'caruana-live',
          'Caruana, Fabiano',
          'Firouzja, Alireza',
          roundSlug: 'game-5',
          boardNr: 2,
          gameStatus: GameStatus.ongoing,
        ).copyWith(
          roundId: 'round-game-5',
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 11, 17, 15, 40),
          whiteClockSeconds: 300,
          blackClockSeconds: 300,
        ),
      ];
      expect(
        [
          for (final section in desktopKnockoutMatchSections(sideBySide))
            section.header.player1,
        ],
        ['Giri, Anish', 'Caruana, Fabiano'],
      );
    });

    test('a match with a game in play comes first', () {
      final sections = desktopKnockoutMatchSections(games);
      expect(sections.first.header.player1, 'Giri, Anish');
    });

    test('live game, then finished newest first, then future games', () {
      final giri = desktopKnockoutMatchSections(
        games,
      ).firstWhere((section) => section.header.player1 == 'Giri, Anish');
      expect(
        [for (final game in giri.header.games) game.roundSlug],
        [
          'game-5',
          'game-4',
          'game-3',
          'game-2',
          'game-1',
          'game-6',
          'game-7',
          'game-8',
        ],
      );
    });
  });

  test(
    'Total Chess resets weighted scores on Day 2 and separates Armageddon',
    () {
      final section =
          desktopKnockoutMatchSections(
            [
                  _game(
                    '7',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-7-fast-classic',
                    gameStatus: GameStatus.whiteWins,
                  ),
                  _game(
                    '8',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-8-blitz',
                    gameStatus: GameStatus.blackWins,
                  ),
                  _game('1', 'Alpha', 'Beta', roundSlug: 'game-1-blitz'),
                  _game(
                    '5',
                    'Beta',
                    'Alpha',
                    roundSlug: 'game-5-rapid',
                    gameStatus: GameStatus.blackWins,
                  ),
                  _game(
                    'arm',
                    'Beta',
                    'Alpha',
                    roundSlug: 'armageddon',
                    gameStatus: GameStatus.ongoing,
                  ).copyWith(lastMove: 'e2e4'),
                ]
                .map(
                  (game) => game.copyWith(
                    tourId: '6PTzCQFL',
                    roundId: game.roundSlug,
                  ),
                )
                .toList(),
          ).single;

      expect(section.header.player1, 'Alpha');
      expect(section.totalChessGroups.map((group) => group.label), [
        'Armageddon',
        'Day 2',
        'Day 1',
      ]);
      expect(section.totalChessGroups.map((group) => group.score), [
        null,
        '1–0',
        '4½–8½',
      ]);
      expect(section.header.games.map((game) => game.gameId), [
        'arm',
        '8',
        '7',
        '5',
        '1',
      ]);
    },
  );

  group('confirmed knockout presentation', () {
    test('groups complete player pairings without game-N round slugs', () {
      final games = [
        _game('g1', 'Alpha', 'Beta'),
        _game('g2', 'Beta', 'Alpha'),
        _game('g3', 'Gamma', 'Delta'),
        _game('g4', 'Delta', 'Gamma'),
      ];

      expect(KnockoutMatchDetector.isKnockoutMatchFormat(games), isFalse);
      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isTrue);
      expect(KnockoutMatchDetector.groupByMatches(games), hasLength(2));
    });

    test('supports a one-game match once knockout state is confirmed', () {
      final games = [_game('g1', 'Alpha', 'Beta')];

      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isTrue);
    });

    test('falls back when any game has unresolved placeholder entrants', () {
      final games = [
        _game('g1', 'Alpha', 'Beta'),
        _game('g2', 'Winner of Match 1', 'TBD'),
      ];

      expect(KnockoutMatchDetector.canGroupConfirmedKnockout(games), isFalse);
    });
  });

  group('Desktop knockout games presentation mode', () {
    test('shows match sections only in Match series mode', () {
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isTrue,
      );
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.allBoards,
        ),
        isFalse,
      );
    });

    test('does not manufacture match sections for unsupported rounds', () {
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: false,
          canGroup: true,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isFalse,
      );
      expect(
        shouldShowKnockoutMatchSections(
          isKnockout: true,
          canGroup: false,
          presentation: DesktopKnockoutGamesPresentation.matchSeries,
        ),
        isFalse,
      );
    });

    test('orders later knockout stages before earlier-stage matches', () {
      final games = [
        _game(
          'qf-board-1',
          'Quarterfinal A',
          'Quarterfinal B',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 1,
        ),
        _game(
          'sf-board-1',
          'Semifinal A',
          'Semifinal B',
          roundSlug: 'semifinals-match-2',
          boardNr: 1,
        ),
        _game(
          'qf-board-2',
          'Quarterfinal C',
          'Quarterfinal D',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 2,
        ),
      ];

      final matches = orderedKnockoutMatchEntriesForDisplay(games);

      expect(matches, hasLength(3));
      expect(matches.first.value.single.gameId, 'sf-board-1');
      expect(
        matches.skip(1).map((entry) => entry.value.single.gameId),
        <String>['qf-board-1', 'qf-board-2'],
      );
    });

    test('orders latest pairing first within the same knockout stage', () {
      final games = [
        _game(
          'earlier-pairing',
          'Nakamura, Hikaru',
          'Lazavik, Denis',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 1,
          roundStartsAt: DateTime.utc(2026, 8, 14, 9, 40),
        ),
        _game(
          'later-pairing',
          'Carlsen, Magnus',
          'Firouzja, Alireza',
          roundSlug: 'quarterfinals-match-3-4',
          boardNr: 2,
          roundStartsAt: DateTime.utc(2026, 8, 14, 11, 40),
        ),
      ];

      expect(
        orderedKnockoutMatchEntriesForDisplay(
          games,
        ).map((entry) => entry.value.single.gameId),
        <String>['later-pairing', 'earlier-pairing'],
      );
    });

    test('derives compact identity, result, and start-time presentation', () {
      final later = DateTime(2026, 8, 15, 8, 30);
      final earlier = DateTime(2026, 8, 15, 6);
      final nakamura = _player(
        'Nakamura, Hikaru',
        federation: 'USA',
        title: 'GM',
        rating: 2792,
      );
      final lazavik = _player(
        'Lazavik, Denis',
        federation: 'BLR',
        title: 'GM',
        rating: 2621,
      );
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [
        _game(
          'g1',
          nakamura.name,
          lazavik.name,
          whitePlayer: nakamura,
          blackPlayer: lazavik,
          gameStatus: GameStatus.whiteWins,
          roundStartsAt: later,
        ),
        _game(
          'g2',
          lazavik.name,
          nakamura.name,
          whitePlayer: lazavik,
          blackPlayer: nakamura,
          gameStatus: GameStatus.ongoing,
          roundStartsAt: earlier,
        ),
      ]);

      expect(header.player1Card, nakamura);
      expect(header.player2Card, lazavik);
      expect(header.startsAt, earlier);
      expect(header.hasReportedScore, isTrue);
      expect(header.player1ScoreLabel, '1');
      expect(header.player2ScoreLabel, '0');
      expect(header.player1ResultTone, MatchPlayerResultTone.leading);
      expect(header.player2ResultTone, MatchPlayerResultTone.trailing);
    });

    test('keeps vs state neutral before any game result is reported', () {
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [
        _game(
          'g1',
          'Nakamura, Hikaru',
          'Lazavik, Denis',
          gameStatus: GameStatus.ongoing,
        ),
      ]);

      expect(header.hasReportedScore, isFalse);
      expect(header.player1ResultTone, MatchPlayerResultTone.neutral);
      expect(header.player2ResultTone, MatchPlayerResultTone.neutral);
    });

    test('prefers per-game time_start over a shared round start', () {
      final source = Games.fromJson({
        'id': 'scheduled-pairing',
        'round_id': 'shared-quarterfinal-round',
        'round_slug': 'quarterfinals-match-3-4',
        'tour_id': 'playoffs',
        'tour_slug': 'playoffs',
        'players': [
          {'name': 'Nakamura, Hikaru', 'rating': 2792},
          {'name': 'Lazavik, Denis', 'rating': 2621},
        ],
        'status': 'ONGOING',
        'date_start': '2026-08-15',
        'time_start': '11:40:00',
        'round_schedule': {
          'name': 'Quarterfinals | Match 3 & 4',
          'starts_at': '2026-08-15T10:00:00Z',
        },
      });
      final game = GamesTourModel.fromGame(source);
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [game]);

      expect(source.timeStart, '11:40:00');
      expect(source.toJson()['time_start'], '11:40:00');
      expect(game.timeStart, '11:40:00');
      expect(header.startsAt, DateTime.utc(2026, 8, 15, 11, 40));
    });

    testWidgets(
      'phone event controls remain reachable beside the board filters',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.reset);
        const tabId = 'knockout';
        final container = ProviderContainer(
          overrides: [
            combinedTournamentSelectedProvider.overrideWith((ref) => false),
            gamesTourScreenProvider.overrideWith(
              (ref) => GamesTourScreenProvider.loading(ref: ref),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: SignedOutEventsPresentationScope(
                  data: null,
                  child: TournamentSegmentBarLayout(
                    compact: true,
                    navigation: Row(
                      children: [Text('About'), Text('Games'), Text('Bracket')],
                    ),
                    trailing: TournamentGamesHeaderControls(
                      compact: true,
                      tabId: tabId,
                      showKnockoutPresentation: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final allBoards = find.text('All boards');
        expect(tester.getTopRight(allBoards).dx, lessThanOrEqualTo(308));
        expect(
          tester.getTopLeft(allBoards).dy,
          greaterThan(tester.getBottomLeft(find.text('Games')).dy),
        );
        await tester.tap(allBoards);
        expect(
          container.read(
            tournamentKnockoutGamesPresentationByTabIdProvider(tabId),
          ),
          DesktopKnockoutGamesPresentation.allBoards,
        );
        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('keeps all game controls in the event segment bar', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1600, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1400,
              child: TournamentSegmentBarLayout(
                navigation: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('About'), Text('Games'), Text('Bracket')],
                ),
                info: Text('27 games'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('All'),
                    Text('Live'),
                    Text('Match series'),
                    Text('All boards'),
                    Icon(Icons.grid_view_rounded),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('VIEW'), findsNothing);
      final games = tester.getRect(find.text('Games'));
      final all = tester.getRect(find.text('All'));
      final matchSeries = tester.getRect(find.text('Match series'));
      final viewMode = tester.getRect(find.byIcon(Icons.grid_view_rounded));
      expect(games.right, lessThan(all.left));
      expect(all.left, lessThan(matchSeries.left));
      expect(matchSeries.right, lessThan(viewMode.left));
      expect(games.center.dy, closeTo(all.center.dy, 0.5));
      expect(all.center.dy, closeTo(matchSeries.center.dy, 0.5));
      expect(matchSeries.center.dy, closeTo(viewMode.center.dy, 0.5));
    });

    testWidgets(
      'keeps identity colors and places decisive scores toward the center',
      (tester) async {
        final startsAt = DateTime(2026, 8, 15, 6);
        final nakamura = _player(
          'Nakamura, Hikaru',
          federation: 'USA',
          title: 'GM',
          rating: 2792,
        );
        final lazavik = _player(
          'Lazavik, Denis',
          federation: 'BLR',
          title: 'GM',
          rating: 2621,
        );

        MatchHeaderModel headerFor(GameStatus status) =>
            KnockoutMatchDetector.createMatchHeader('pairing', [
              _game(
                'g1',
                nakamura.name,
                lazavik.name,
                whitePlayer: nakamura,
                blackPlayer: lazavik,
                gameStatus: status,
                roundStartsAt: startsAt,
              ),
            ]);

        Future<void> pumpHeader(MatchHeaderModel header) => tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SizedBox(
                width: 1400,
                child: buildKnockoutMatchSectionHeaderForTesting(header),
              ),
            ),
          ),
        );

        await pumpHeader(headerFor(GameStatus.ongoing));

        expect(find.text('MATCH'), findsNothing);
        expect(find.text('Nakamura, Hikaru'), findsOneWidget);
        expect(find.text('(2792)'), findsOneWidget);
        expect(find.text('Lazavik, Denis'), findsOneWidget);
        expect(find.text('(2621)'), findsOneWidget);
        expect(find.text('vs'), findsOneWidget);
        expect(find.text('Aug 15 · 06:00'), findsOneWidget);

        await pumpHeader(headerFor(GameStatus.whiteWins));
        await tester.pumpAndSettle();

        expect(find.text('vs'), findsNothing);
        expect(find.text('1'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Nakamura, Hikaru')).style?.color,
          kWhiteColor,
        );
        expect(
          tester.widget<Text>(find.text('Lazavik, Denis')).style?.color,
          kWhiteColor,
        );
        expect(tester.widget<Text>(find.text('1')).style?.color, kPrimaryColor);
        expect(tester.widget<Text>(find.text('0')).style?.color, kRedColor);
        final player1Name = tester.getRect(find.text('Nakamura, Hikaru'));
        final player1Score = tester.getRect(find.text('1'));
        final separator = tester.getRect(find.text('–'));
        final player2Score = tester.getRect(find.text('0'));
        final player2Name = tester.getRect(find.text('Lazavik, Denis'));
        expect(player1Name.right, lessThan(player1Score.left));
        expect(player1Score.right, lessThan(separator.left));
        expect(separator.right, lessThan(player2Score.left));
        expect(player2Score.right, lessThan(player2Name.left));
      },
    );

    testWidgets(
      'centers the pairing on the header the way chessever.com does',
      (tester) async {
        final startsAt = DateTime(2026, 11, 15, 19, 40);
        final vachier = _player(
          'Vachier-Lagrave, Maxime',
          federation: 'FRA',
          title: 'GM',
          rating: 2712,
        );
        final giri = _player(
          'Giri, Anish',
          federation: 'NED',
          title: 'GM',
          rating: 2656,
        );
        final header = KnockoutMatchDetector.createMatchHeader('pairing', [
          _game(
            'g1',
            vachier.name,
            giri.name,
            whitePlayer: vachier,
            blackPlayer: giri,
            gameStatus: GameStatus.blackWins,
            roundStartsAt: startsAt,
          ),
        ]);
        const headerKey = ValueKey<String>('match-header');
        tester.view.physicalSize = const Size(1600, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        Future<void> pumpAt(double width) => tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  key: headerKey,
                  width: width,
                  child: buildKnockoutMatchSectionHeaderForTesting(header),
                ),
              ),
            ),
          ),
        );

        await pumpAt(1400);
        await tester.pumpAndSettle();

        final box = tester.getRect(find.byKey(headerKey));
        final separator = tester.getRect(find.text('–'));
        final player1Score = tester.getRect(find.text('0'));
        final player2Score = tester.getRect(find.text('1'));
        final player1Rating = tester.getRect(find.text('(2712)'));
        final player2Flag = tester.getRect(
          find.byType(BackfilledFederationFlag).last,
        );
        final date = tester.getRect(find.text('Nov 15 · 19:40'));
        final clock = tester.getRect(find.byIcon(Icons.schedule_rounded));
        final count = tester.getRect(find.text('1 game'));

        // The score sits on the header's center axis, and each player hugs it
        // from their own side: left name ends where the right name starts,
        // mirrored around the score, never pinned to the left edge.
        expect(separator.center.dx, closeTo(box.center.dx, 0.5));
        expect(
          player1Score.left - player1Rating.right,
          closeTo(player2Flag.left - player2Score.right, 0.5),
        );
        expect(
          player1Rating.right,
          greaterThan(box.left + box.width / 4),
          reason: 'the left player must not be left-aligned',
        );
        // The schedule and game count read as one centered caption under
        // the pairing, so they never push the pairing off center.
        expect(date.top, greaterThan(separator.bottom));
        expect((clock.left + count.right) / 2, closeTo(box.center.dx, 0.5));

        // A narrow browser window truncates names instead of overflowing the
        // header.
        await pumpAt(320);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.text('–')).center.dx,
          closeTo(tester.getRect(find.byKey(headerKey)).center.dx, 0.5),
        );
      },
    );

    testWidgets(
      'names stay put from vs through half points to a decisive score',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final carlsen = _player(
          'Carlsen, Magnus',
          federation: 'NOR',
          title: 'GM',
          rating: 2839,
        );
        final nepo = _player(
          'Nepomniachtchi, Ian',
          federation: 'RUS',
          title: 'GM',
          rating: 2758,
        );
        MatchHeaderModel headerFor(List<GameStatus> results) =>
            KnockoutMatchDetector.createMatchHeader('pairing', [
              for (final (index, result) in results.indexed)
                _game(
                  'g$index',
                  index.isEven ? carlsen.name : nepo.name,
                  index.isEven ? nepo.name : carlsen.name,
                  roundSlug: 'game-${index + 1}',
                  whitePlayer: index.isEven ? carlsen : nepo,
                  blackPlayer: index.isEven ? nepo : carlsen,
                  gameStatus: result,
                ),
            ]);

        Future<({Rect left, Rect right})> namesFor(
          MatchHeaderModel header,
        ) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 1400,
                    child: buildKnockoutMatchSectionHeaderForTesting(header),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          return (
            left: tester.getRect(find.text('Carlsen, Magnus')),
            right: tester.getRect(find.text('Nepomniachtchi, Ian')),
          );
        }

        final unplayed = await namesFor(
          headerFor(const [GameStatus.ongoing, GameStatus.unknown]),
        );
        for (final results in const [
          [GameStatus.draw, GameStatus.unknown],
          [GameStatus.draw, GameStatus.whiteWins],
          [GameStatus.whiteWins, GameStatus.blackWins],
        ]) {
          final scored = await namesFor(headerFor(results));
          expect(scored.left, rectMoreOrLessEquals(unplayed.left));
          expect(scored.right, rectMoreOrLessEquals(unplayed.right));
        }
        expect(find.text('0.5'), findsNothing);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
      },
    );

    testWidgets('at phone widths the extras give way so the names keep room', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final hou = _player(
        'Hou, Yifan',
        federation: 'CHN',
        title: 'WGM',
        rating: 2633,
      );
      final ju = _player(
        'Ju, Wenjun',
        federation: 'CHN',
        title: 'WGM',
        rating: 2560,
      );
      final header = KnockoutMatchDetector.createMatchHeader('pairing', [
        _game(
          'g1',
          hou.name,
          ju.name,
          whitePlayer: hou,
          blackPlayer: ju,
          gameStatus: GameStatus.draw,
          roundStartsAt: DateTime(2026, 11, 15, 19, 40),
        ),
      ]);
      for (final width in const [240.0, 260.0, 300.0, 360.0, 480.0]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: buildKnockoutMatchSectionHeaderForTesting(header),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'width $width');
        for (final name in const ['Hou, Yifan', 'Ju, Wenjun']) {
          expect(
            tester.getSize(find.text(name)).width,
            greaterThan(0),
            reason: '$name at width $width',
          );
        }
      }
    });
  });
}

GamesTourModel _game(
  String id,
  String white,
  String black, {
  String roundSlug = 'playoffs',
  int? boardNr,
  PlayerCard? whitePlayer,
  PlayerCard? blackPlayer,
  GameStatus gameStatus = GameStatus.draw,
  DateTime? roundStartsAt,
}) => GamesTourModel(
  gameId: id,
  whitePlayer: whitePlayer ?? _player(white),
  blackPlayer: blackPlayer ?? _player(black),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: gameStatus,
  roundId: 'playoffs',
  roundSlug: roundSlug,
  boardNr: boardNr,
  tourId: 'tour',
  roundStartsAt: roundStartsAt,
);

PlayerCard _player(
  String name, {
  String federation = 'FIDE',
  String title = '',
  int rating = 2500,
}) => PlayerCard(
  name: name,
  federation: federation,
  title: title,
  rating: rating,
  countryCode: federation,
  team: null,
);
