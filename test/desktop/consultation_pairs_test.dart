import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/phone_card_player_row.dart';
import 'package:chessever/desktop/widgets/tournament_standings_view.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/score_card_screen.dart'
    show selectedPlayerProvider;
import 'package:chessever/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/consultation_pairs.dart';

/// London Chess Classic 2026: Pro Biz Cup (tour `y4zMp0Kj`), verbatim.
Object? _fixture() => jsonDecode(
  File('test/fixtures/consultation_pairs_y4zMp0Kj.json').readAsStringSync(),
);

const _sarinSide = 'GM Nihal Sarin & Etan IIfeld';
const _abdusattorovSide = 'GM Nodirbek Abdusattorov & Demis Hassabis';

void main() {
  group('ConsultationPairs.parse (shared rule)', () {
    test('reads every Pro Biz Cup pair from the fixture', () {
      final pairs = ConsultationPairs.parse(_fixture());
      expect(pairs.pairs, hasLength(10));

      final sarin = pairs.lookup(_sarinSide)!;
      expect(sarin.side, _sarinSide);
      expect(sarin.members, hasLength(2));
      expect(sarin.members.first.name, 'Nihal Sarin');
      expect(sarin.members.first.title, 'GM');
      expect(sarin.members.first.fideId, 25092340);
      expect(sarin.members.first.fed, 'IND');
      expect(sarin.members.last.name, 'Etan Ilfeld');
      expect(sarin.members.last.title, isNull);
      expect(sarin.members.last.fideId, 2803470);
      expect(sarin.members.last.fed, 'ISR');
      expect(sarin.shortLabel, 'Sarin & Ilfeld');
      expect(sarin.fullLabel, 'GM Nihal Sarin & Etan Ilfeld');

      final abdusattorov = pairs.lookup(_abdusattorovSide)!;
      expect(abdusattorov.shortLabel, 'Abdusattorov & Hassabis');
      expect(
        abdusattorov.fullLabel,
        'GM Nodirbek Abdusattorov & CM Demis Hassabis',
      );
      expect(
        pairs.lookup("GM Gawain Jones & Colm O'Shea")!.shortLabel,
        "Jones & O'Shea",
      );
    });

    test('looks a side up trimmed and case-insensitively', () {
      final pairs = ConsultationPairs.parse(_fixture());
      expect(pairs.lookup('  gm nihal sarin & etan iifeld '), isNotNull);
      expect(consultationSideKey('  GM A & B '), 'gm a & b');
      expect(pairs.lookup('GM Nihal Sarin'), isNull);
      expect(pairs.lookup('Nihal Sarin & Etan Ilfeld'), isNull);
      expect(pairs.lookup(null), isNull);
    });

    test('never splits a name on "&" without a map entry', () {
      final pairs = ConsultationPairs.parse(_fixture());
      expect(pairs.lookup('BOSNIA & HERZEGOVINA1'), isNull);
      expect(ConsultationPairs.none.lookup(_sarinSide), isNull);
    });

    test('a missing or malformed key gives no pairs', () {
      for (final raw in <Object?>[
        null,
        'GM Nihal Sarin & Etan IIfeld',
        42,
        <String, Object?>{'side': _sarinSide},
        <Object?>[],
        <Object?>[null, 1, 'x', <Object?>[]],
      ]) {
        final pairs = ConsultationPairs.parse(raw);
        expect(pairs.isEmpty, isTrue, reason: '$raw');
        expect(identical(pairs, ConsultationPairs.none), isTrue);
      }
    });

    test('skips invalid entries and keeps the valid ones', () {
      final pairs = ConsultationPairs.parse(<Object?>[
        // Blank side.
        {
          'side': '  ',
          'members': [
            {'name': 'A B'},
            {'name': 'C D'},
          ],
        },
        // One valid member only.
        {
          'side': 'Solo & Nobody',
          'members': [
            {'name': 'Solo One'},
            {'name': '   '},
            {'title': 'GM'},
          ],
        },
        // Members not a list.
        {'side': 'X & Y', 'members': 'X, Y'},
        // Valid, after the invalid ones.
        {
          'side': 'Pro & Partner',
          'members': [
            {'name': ' Pro Player '},
            'not a map',
            {'name': 'Partner Person'},
          ],
        },
        // A second entry for the same side does not replace the first.
        {
          'side': 'pro & partner',
          'members': [
            {'name': 'Other One'},
            {'name': 'Other Two'},
          ],
        },
      ]);
      expect(pairs.pairs, hasLength(1));
      final pair = pairs.lookup('Pro & Partner')!;
      expect(pair.members.map((m) => m.name), ['Pro Player', 'Partner Person']);
      expect(pairs.lookup('Solo & Nobody'), isNull);
      expect(pairs.lookup('X & Y'), isNull);
    });

    test('normalizes member fields', () {
      final pair =
          ConsultationPairs.parse(<Object?>[
            {
              'side': 'S',
              'members': [
                {
                  'name': 'Nodirbek Abdusattorov',
                  'title': ' gm ',
                  'fideId': '14204118',
                  'fed': ' uzb ',
                  'short': ' Nodir ',
                },
                {
                  'name': 'Partner Person',
                  'title': '  ',
                  'fideId': 'abc',
                  'fed': 'England',
                  'short': '',
                },
                {'name': 'Third', 'fideId': -5, 'fed': 7},
                {'name': 'Fourth', 'fideId': 2.0},
                {'name': 'Fifth', 'fideId': 1.5, 'title': 3},
                {'name': 'Sixth', 'fideId': 0},
              ],
            },
          ]).lookup('s')!;
      final [a, b, c, d, e, f] = pair.members;
      expect(a.title, 'GM');
      expect(a.fideId, 14204118);
      expect(a.fed, 'UZB');
      expect(a.short, 'Nodir');
      expect(a.shortName, 'Nodir');
      expect(b.title, isNull);
      expect(b.fideId, isNull);
      expect(b.fed, isNull);
      expect(b.short, isNull);
      expect(b.shortName, 'Person');
      expect(c.fideId, isNull);
      expect(c.fed, isNull);
      expect(c.shortName, 'Third');
      expect(d.fideId, 2);
      expect(e.fideId, isNull);
      expect(e.title, isNull);
      expect(f.fideId, isNull);
      expect(
        pair.shortLabel,
        'Nodir & Person & Third & Fourth & Fifth & Sixth',
      );
    });
  });

  test('a string FIDE id is digits only, as on the web', () {
    for (final raw in <Object?>['12.0', '4e5', '+5', '-5', '1 2', ' 401307 ']) {
      final member = ConsultationPairMember.tryParse({
        'name': 'X Y',
        'fideId': raw,
      });
      expect(
        member!.fideId,
        raw == ' 401307 ' ? 401307 : isNull,
        reason: '$raw',
      );
    }
  });

  group('the side keeps its identity', () {
    GamesTourModel game({String white = _sarinSide, String? black}) {
      return GamesTourModel(
        gameId: 'g1',
        whitePlayer: _player(white),
        blackPlayer: _player(black ?? _abdusattorovSide),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.ongoing,
        roundId: 'r1',
        tourId: 'y4zMp0Kj',
      );
    }

    test('a tour without pairs leaves the game untouched', () {
      final plain = game(white: 'Carlsen, Magnus', black: 'Nakamura, Hikaru');
      expect(
        identical(withConsultationPairs(plain, ConsultationPairs.none), plain),
        isTrue,
      );
      final pairs = ConsultationPairs.parse(_fixture());
      expect(identical(withConsultationPairs(plain, pairs), plain), isTrue);
      final malformed = ConsultationPairs.parse({'side': _sarinSide});
      final sarinGame = game();
      expect(
        identical(withConsultationPairs(sarinGame, malformed), sarinGame),
        isTrue,
      );
    });

    test('pairs attach for display; names and FIDE ids stay the side', () {
      final pairs = ConsultationPairs.parse(_fixture());
      final source = game();
      final attached = withConsultationPairs(source, pairs);
      expect(attached.whitePlayer.name, _sarinSide);
      expect(attached.whitePlayer.fideId, isNull);
      expect(attached.whitePlayer.consultationPair, pairs.lookup(_sarinSide));
      expect(
        attached.blackPlayer.consultationPair,
        pairs.lookup(_abdusattorovSide),
      );
      expect(
        identical(withConsultationPairs(attached, pairs), attached),
        isTrue,
      );

      final data = GameCardData.fromGamesTourModel(attached);
      expect(data.whiteName, _sarinSide);
      expect(data.whiteFideId, isNull);
      expect(data.whitePair?.shortLabel, 'Sarin & Ilfeld');
      expect(data.blackPair?.shortLabel, 'Abdusattorov & Hassabis');
      expect(GameCardData.fromGamesTourModel(source).whitePair, isNull);
    });

    test('only ChessEver broadcast rows ask for pairs', () {
      expect(consultationPairsTourIdFor(game()), 'y4zMp0Kj');
      expect(
        consultationPairsTourIdFor(
          game().copyWith(source: GameSource.gamebase),
        ),
        isNull,
      );
      expect(consultationPairsTourIdFor(null), isNull);
    });

    test('drag chips name each member, plain sides as before', () {
      final pairs = ConsultationPairs.parse(_fixture());
      expect(
        gameDragLabel(
          _sarinSide,
          _abdusattorovSide,
          whitePair: pairs.lookup(_sarinSide),
          blackPair: pairs.lookup(_abdusattorovSide),
        ),
        'Sarin & Ilfeld vs Abdusattorov & Hassabis',
      );
      expect(
        gameDragLabel('Carlsen, Magnus', 'Nakamura, Hikaru'),
        'Carlsen vs Nakamura',
      );
    });
  });

  group('consultationPairsForTourProvider', () {
    Future<ConsultationPairs> read(Future<Object?> Function(String) source) {
      final container = ProviderContainer(
        overrides: [consultationPairsSourceProvider.overrideWithValue(source)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(
        consultationPairsForTourProvider('y4zMp0Kj'),
        (_, __) {},
      );
      addTearDown(sub.close);
      return container.read(
        consultationPairsForTourProvider('y4zMp0Kj').future,
      );
    }

    test('parses the tour key', () async {
      final pairs = await read((_) async => _fixture());
      expect(pairs.lookup(_sarinSide)?.shortLabel, 'Sarin & Ilfeld');
    });

    test('absent, malformed and failed reads give no pairs', () async {
      expect((await read((_) async => null)).isEmpty, isTrue);
      expect((await read((_) async => {'side': 'x'})).isEmpty, isTrue);
      expect(
        (await read((_) async => throw StateError('offline'))).isEmpty,
        isTrue,
      );
    });
  });

  group('rendering', () {
    final pairs = ConsultationPairs.parse(_fixture());
    final sarin = pairs.lookup(_sarinSide)!;
    final abdusattorov = pairs.lookup(_abdusattorovSide)!;

    Widget host(Widget child, {double width = 400}) {
      return ProviderScope(
        overrides: [
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
          engineSettingsProviderNew.overrideWith(
            _TestEngineSettingsNotifier.new,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(child: SizedBox(width: width, child: child)),
          ),
        ),
      );
    }

    testWidgets('short labels keep every member whole when they fit', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesktopConsultationPairName(
            pair: sarin,
            style: const TextStyle(fontSize: 13),
            titleStyle: desktopPlainPlayerTitleStyle(compact: true),
          ),
        ),
      );
      expect(find.text('Sarin'), findsOneWidget);
      expect(find.text('Ilfeld'), findsOneWidget);
      expect(find.text('&'), findsOneWidget);
      expect(find.text('GM'), findsOneWidget);
      expect(find.textContaining('IIfeld'), findsNothing);
      expect(tester.takeException(), isNull);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        find.bySemanticsLabel('GM Nihal Sarin & Etan Ilfeld'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('full names when roomy, short names when not', (tester) async {
      Widget name(double width) => host(
        DesktopConsultationPairName(
          pair: abdusattorov,
          full: true,
          style: const TextStyle(fontSize: 14),
          titleStyle: const TextStyle(fontSize: 14),
        ),
        width: width,
      );
      await tester.pumpWidget(name(600));
      expect(find.text('Nodirbek Abdusattorov'), findsOneWidget);
      expect(find.text('Demis Hassabis'), findsOneWidget);
      expect(find.text('CM'), findsOneWidget);

      // The test font draws every glyph one font size wide.
      await tester.pumpWidget(name(400));
      expect(find.text('Abdusattorov'), findsOneWidget);
      expect(find.text('Hassabis'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow slot clips the last member, never the first', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DesktopConsultationPairName(
            pair: abdusattorov,
            style: const TextStyle(fontSize: 8),
            titleStyle: const TextStyle(fontSize: 10),
          ),
          width: 200,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Abdusattorov'), findsOneWidget);
      final texts =
          tester
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data ?? '')
              .toList();
      final last = texts.lastWhere((t) => t.endsWith('.'));
      expect('Hassabis'.startsWith(last.substring(0, last.length - 1)), isTrue);
      expect(texts.any((t) => t.contains('…') || t.contains('...')), isFalse);
    });

    testWidgets('no width overflows the row', (tester) async {
      for (final width in <double>[24, 60, 90, 120, 150, 220, 320]) {
        await tester.pumpWidget(
          host(
            DesktopConsultationPairName(
              pair: abdusattorov,
              full: true,
              style: const TextStyle(fontSize: 14),
              titleStyle: const TextStyle(fontSize: 10),
              flag: const ConsultationPairFlagSize(width: 16, height: 11),
            ),
            width: width,
          ),
        );
        expect(tester.takeException(), isNull, reason: 'width $width');
      }
    });

    testWidgets('member taps each open the same action', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        host(
          DesktopConsultationPairName(
            pair: sarin,
            full: true,
            style: const TextStyle(fontSize: 14),
            onTapMember: (member) => tapped.add(member.name),
          ),
          width: 600,
        ),
      );
      await tester.tap(find.text('Nihal Sarin'));
      await tester.tap(find.text('Etan Ilfeld'));
      expect(tapped, ['Nihal Sarin', 'Etan Ilfeld']);
    });

    testWidgets('game cards show the members, plain cards as before', (
      tester,
    ) async {
      final data = GameCardData.fromGamesTourModel(
        withConsultationPairs(
          GamesTourModel(
            gameId: 'g1',
            whitePlayer: _player(_sarinSide),
            blackPlayer: _player(_abdusattorovSide),
            whiteTimeDisplay: '',
            blackTimeDisplay: '',
            whiteClockCentiseconds: 0,
            blackClockCentiseconds: 0,
            gameStatus: GameStatus.ongoing,
            roundId: 'r1',
            tourId: 'y4zMp0Kj',
          ),
          pairs,
        ),
      );
      for (final layout in DesktopCardLayout.values) {
        await tester.pumpWidget(
          host(
            SizedBox(
              height: layout == DesktopCardLayout.grid ? 520 : 360,
              child: DesktopGameCard(
                data: data,
                layout: layout,
                onTap: () {},
                allowStockfishFallback: false,
              ),
            ),
            // The test font draws every glyph one font size wide.
            width: 900,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$layout');
        expect(
          find.byType(DesktopConsultationPairName),
          findsNWidgets(2),
          reason: '$layout',
        );
        expect(find.textContaining('IIfeld'), findsNothing, reason: '$layout');
        expect(find.text('Sarin'), findsOneWidget, reason: '$layout');
        expect(find.text('Ilfeld'), findsOneWidget, reason: '$layout');
      }

      // Narrow cards clip, never overflow.
      for (final layout in DesktopCardLayout.values) {
        await tester.pumpWidget(
          host(
            SizedBox(
              height: layout == DesktopCardLayout.grid ? 420 : 300,
              child: DesktopGameCard(
                data: data,
                layout: layout,
                onTap: () {},
                allowStockfishFallback: false,
              ),
            ),
            width: 260,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'narrow $layout');
        expect(find.byType(DesktopConsultationPairName), findsNWidgets(2));
      }

      await tester.pumpWidget(
        host(
          SizedBox(
            height: 360,
            child: DesktopGameCard(
              data: GameCardData.fromGamesTourModel(
                GamesTourModel(
                  gameId: 'g2',
                  whitePlayer: _player('BOSNIA & HERZEGOVINA1'),
                  blackPlayer: _player('Carlsen, Magnus'),
                  whiteTimeDisplay: '',
                  blackTimeDisplay: '',
                  whiteClockCentiseconds: 0,
                  blackClockCentiseconds: 0,
                  gameStatus: GameStatus.ongoing,
                  roundId: 'r1',
                  tourId: 'y4zMp0Kj',
                ),
              ),
              layout: DesktopCardLayout.compact,
              onTap: () {},
              allowStockfishFallback: false,
            ),
          ),
          width: 360,
        ),
      );
      await tester.pump();
      expect(find.byType(DesktopConsultationPairName), findsNothing);
      expect(find.byType(DesktopCompactPlayerNameText), findsNWidgets(2));
    });

    testWidgets('phone-width web cards name both members of each pair', (
      tester,
    ) async {
      final data = GameCardData.fromGamesTourModel(
        withConsultationPairs(
          GamesTourModel(
            gameId: 'g1',
            whitePlayer: _player(_sarinSide),
            blackPlayer: _player(_abdusattorovSide),
            whiteTimeDisplay: '',
            blackTimeDisplay: '',
            whiteClockCentiseconds: 0,
            blackClockCentiseconds: 0,
            gameStatus: GameStatus.ongoing,
            roundId: 'r1',
            tourId: 'y4zMp0Kj',
          ),
          pairs,
        ),
      );
      // A 375 px phone: a full-width card and a two-column grid tile.
      for (final (grid, width) in [(false, 343.0), (true, 176.0)]) {
        await tester.pumpWidget(
          host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final isWhite in [true, false])
                  PhoneCardPlayerRow(
                    data: data,
                    isWhite: isWhite,
                    grid: grid,
                    showEvaluationBar: false,
                  ),
              ],
            ),
            width: width,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'grid $grid');
        expect(
          find.byType(DesktopConsultationPairName),
          findsNWidgets(2),
          reason: 'grid $grid',
        );
        expect(find.textContaining('IIfeld'), findsNothing);
        expect(find.textContaining(_sarinSide), findsNothing);
        expect(find.text('Sarin'), findsOneWidget, reason: 'grid $grid');
      }
    });
  });

  testWidgets('the board bar names both members in full', (tester) async {
    final sarin = ConsultationPairs.parse(_fixture()).lookup(_sarinSide)!;
    Widget bar({ConsultationPair? pair}) => ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 48,
            child: DesktopBoardPlayerHeader(
              name: _sarinSide,
              federation: '',
              title: '',
              rating: 0,
              fideId: null,
              result: null,
              isWhite: true,
              isToMove: false,
              consultationPair: pair,
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(bar(pair: sarin));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Nihal Sarin'), findsOneWidget);
    expect(find.text('Etan Ilfeld'), findsOneWidget);
    expect(find.text('GM'), findsOneWidget);
    expect(find.text('NS'), findsOneWidget);
    expect(find.text(_sarinSide), findsNothing);
    expect(
      find.byKey(ValueKey<String>('consultation-pair-member-25092340')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey<String>('consultation-pair-member-2803470')),
      findsOneWidget,
    );

    // Without a pair the bar is the plain one it has always been.
    await tester.pumpWidget(bar());
    await tester.pump();
    expect(find.text(_sarinSide), findsOneWidget);
    expect(find.byType(DesktopConsultationPairName), findsNothing);
  });

  testWidgets('standings name each member; either opens the pair card', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        playerTourStandingsSnapshotProvider.overrideWith(
          _PairStandingsNotifier.new,
        ),
        consultationPairsSourceProvider.overrideWithValue(
          (tourId) async => tourId == 'y4zMp0Kj' ? _fixture() : null,
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 480,
              child: TournamentStandingsView(
                tabId: 'test-tab',
                tournamentId: 'y4zMp0Kj',
                photoResolver: (_) async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Nihal Sarin'), findsOneWidget);
    expect(find.text('Etan Ilfeld'), findsOneWidget);
    expect(find.text(_sarinSide), findsNothing);
    // A plain row in the same table renders as it always has.
    expect(find.text('Carlsen, Magnus'), findsOneWidget);
    // The pair's photo slot reads its first member's initials.
    expect(find.text('NS'), findsOneWidget);

    await tester.tap(find.text('Etan Ilfeld'));
    await tester.pump();
    final tabs = container.read(desktopTabsProvider);
    expect(tabs.active?.kind, TabKind.playerScoreCard);
    expect(container.read(selectedPlayerProvider)?.name, _sarinSide);
  });

  test('member initials come from the member, never the side string', () {
    final sarin = ConsultationPairs.parse(_fixture()).lookup(_sarinSide)!;
    expect(sarin.members.first.initials, 'NS');
    expect(sarin.members.last.initials, 'EI');
  });
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

class _PairStandingsNotifier extends PlayerTourScreenNotifier {
  @override
  Future<PlayerTourStandingsSnapshot> build() async {
    return const PlayerTourStandingsSnapshot(
      tourIds: {'y4zMp0Kj'},
      standings: [
        PlayerStandingModel(
          countryCode: '',
          name: _sarinSide,
          score: 0,
          scoreChange: 0,
          matchScore: '1 / 1',
          overallRank: 1,
        ),
        PlayerStandingModel(
          countryCode: 'NOR',
          title: 'GM',
          name: 'Carlsen, Magnus',
          score: 2830,
          scoreChange: 0,
          matchScore: '0 / 1',
          fideId: 1503014,
          overallRank: 2,
        ),
      ],
    );
  }
}

class _TestBoardSettingsNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async {
    const settings = BoardSettingsNew();
    state = const AsyncValue.data(settings);
    return settings;
  }
}

class _TestEngineSettingsNotifier extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async {
    const settings = EngineSettings();
    state = const AsyncValue.data(settings);
    return settings;
  }
}
