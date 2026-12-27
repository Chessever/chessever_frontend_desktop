import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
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
