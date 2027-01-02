import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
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

  });

  group('consultationPairsForTourProvider', () {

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
