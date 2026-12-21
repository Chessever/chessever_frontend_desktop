import 'package:chessever/desktop/widgets/smart_event/smart_event_board_window.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_card_face.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_plate.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/utils/png_asset.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart' show RangeValues;
import 'package:flutter_test/flutter_test.dart';

GroupEventCardModel _event(
  String id, {
  int avg = 2600,
  TourEventCategory category = TourEventCategory.ongoing,
}) {
  return GroupEventCardModel(
    id: id,
    title: 'Event $id',
    dates: 'Jun 1 - 2, 2026',
    maxAvgElo: avg,
    timeUntilStart: '',
    tourEventCategory: category,
    timeControl: 'Standard',
    startDate: DateTime.utc(2026, 6, 1),
    endDate: DateTime.utc(2026, 6, 2),
  );
}

FilterPopupState _filter({
  Set<String> formats = const {},
  double min = kFilterMinElo,
  double max = kFilterMaxElo,
  GameEcoFilter eco = GameEcoFilter.all,
}) => FilterPopupState(
  formatsAndStates: formats,
  eloRange: RangeValues(min, max),
  eco: eco,
);

SmartEventRequest _from(FilterPopupState filter) =>
    smartEventRequestFromFilterState(filter)!;

void main() {
  group('names follow the phone tier table', () {
    test('the floor names the tier it reaches, Super GM included', () {
      expect(_from(_filter(min: 2700)).displayName, 'Super GM Games');
      expect(_from(_filter(min: 2650)).displayName, 'GM Games');
      expect(_from(_filter(min: 2600)).displayName, 'GM Games');
      expect(_from(_filter(min: 2400, max: 2599)).displayName, 'IM Games');
      expect(_from(_filter(min: 2200)).displayName, 'CM Games');
    });

    test('a ceiling with no floor is named by the ceiling, never "All"', () {
      final request = _from(_filter(max: 2399));
      expect(request.displayName, 'Under 2400 Games');
      expect(request.caption, 'From your under 2400 filter');
      expect(request.criteriaKey, '0-2399:');
    });

    test('a time control alone keeps its name and the phone key', () {
      final request = _from(_filter(formats: {'standard'}));
      expect(request.displayName, 'Classical Games');
      expect(request.caption, 'From your Classical filter');
      expect(request.criteriaKey, '0-3200:standard');
    });

    test('nothing picked makes no smart event', () {
      expect(smartEventRequestFromFilterState(_filter()), isNull);
    });

    test('re-keying a tier uses the same table', () {
      final request = _from(
        _filter(formats: {'rapid'}),
      ).withTierSelection('Super GM');
      expect(request.minElo, 2700);
      expect(request.displayName, 'Super GM Rapid Games');
      expect(smartTierAtOrBelow(2699)?.name, 'GM');
      expect(smartTierForFloor(2400)?.title, 'International Master');
    });
  });

  group('summary sentence', () {
    test('reads as one sentence, the phone builder\'s', () {
      expect(
        smartEventBuilderSummary(
          _filter(min: 2500, formats: {'rapid', 'blitz', 'live'}),
        ),
        'Game average 2500+, rapid or blitz, live events',
      );
      expect(
        smartEventBuilderSummary(_filter(formats: {'standard'})),
        'Classical',
      );
      expect(
        smartEventBuilderSummary(_filter(formats: {'live', 'completed'})),
        'Live or completed events',
      );
      expect(smartEventBuilderSummary(_filter()), isNull);
      expect(
        smartEventBuilderSummary(_filter(max: 2399)),
        'Game average under 2400',
      );
    });
  });

  group('card face', () {
    test('a time control counts its events and their average', () {
      final face = smartEventCardFace(_from(_filter(formats: {'standard'})), [
        _event('a', avg: 2700),
        _event('b', avg: 2500),
        _event('c', avg: 0),
      ]);
      expect(face.count, 3);
      expect(face.avg, 2600);
      expect(face.metaLine, '3 events · Ø 2600');
      expect(face.summary, 'Classical');
      expect(face.live, isFalse);
    });

    test('one event reads in the singular, with no average to show', () {
      final face = smartEventCardFace(_from(_filter(formats: {'blitz'})), [
        _event('a', avg: 0),
      ]);
      expect(face.metaLine, '1 event');
    });

    test('a level names its floor and never claims a number of events', () {
      final face = smartEventCardFace(_from(_filter(min: 2700)), [
        _event('a'),
        _event('b'),
      ]);
      expect(face.metaLine, 'Game average 2700+');
      expect(face.summary, 'Super Grandmaster level');

      final narrowed = smartEventCardFace(
        _from(_filter(min: 2500, formats: {'rapid', 'live'})),
        null,
      );
      expect(narrowed.metaLine, 'Game average 2500+');
      expect(narrowed.summary, 'Rapid, live events');
    });

    test('a band and a ceiling say so', () {
      expect(
        smartEventCardFace(_from(_filter(min: 2400, max: 2599)), null).metaLine,
        'Game average 2400–2599',
      );
      expect(
        smartEventCardFace(_from(_filter(max: 2399)), null).metaLine,
        'Game average under 2400',
      );
    });

    test('an opening names its codes and draws its position', () {
      final request = SmartEventRequest.forOpening(
        GameEcoFilter.forCode('B90'),
        openingContext: SmartEventOpeningContext(
          hierarchyLabel: 'Sicilian Defense: Najdorf Variation',
          movePath: const ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4'],
          isAggregate: false,
        ),
      );
      final face = smartEventCardFace(request, null);
      expect(face.metaLine, 'ECO B90');
      expect(face.summary, '1. e4 c5 2. Nf3 d6 3. d4 cxd4');
      expect(face.opening, isNotNull);
      expect(face.deckEvents, 1);
    });

    test('a live member makes the card live', () {
      final face = smartEventCardFace(_from(_filter(formats: {'rapid'})), [
        _event('a'),
        _event('b', category: TourEventCategory.live),
      ]);
      expect(face.live, isTrue);
    });
  });

  group('plate window', () {
    test('an opening is framed where its line played', () {
      final sicilian =
          resolveSmartPlateLine(const SmartPlateLine(moves: ['e4', 'c5']))!;
      expect(sicilian.from, Square.c7);
      expect(sicilian.to, Square.c5);
      expect(sicilian.window().label, 'b4-f7');

      final najdorf =
          resolveSmartPlateLine(
            const SmartPlateLine(
              moves: [
                'e4',
                'c5',
                'Nf3',
                'd6',
                'd4',
                'cxd4',
                'Nxd4',
                'Nf6',
                'Nc3',
                'a6',
              ],
            ),
          )!;
      expect(najdorf.to, Square.a6);
      expect(najdorf.window().label, 'a4-e7');
    });

    test('a castle marks the king\'s own squares', () {
      final castled =
          resolveSmartPlateLine(
            const SmartPlateLine(
              moves: [
                'e4',
                'e5',
                'Nf3',
                'Nc6',
                'Bb5',
                'a6',
                'Ba4',
                'Nf6',
                'O-O',
              ],
            ),
          )!;
      expect(castled.from, Square.e1);
      expect(castled.to, Square.g1);
    });

    test(
      'a line that does not play falls back to the catalog, then to none',
      () {
        expect(
          resolveSmartPlateLine(const SmartPlateLine(ecoCode: 'B90')),
          isNotNull,
        );
        expect(
          resolveSmartPlateLine(const SmartPlateLine(moves: ['Ke8'])),
          isNull,
        );
      },
    );

    test('a level stands its piece on its home square', () {
      final gm = smartTierNamed('GM')!;
      expect(smartTierPlateFen(gm), '8/8/8/8/8/8/8/3Q4 w - - 0 1');
      expect(smartBoardWindowAround(gm.home, ranks: 3).label, 'b1-f3');
      final im = smartTierNamed('IM')!;
      expect(smartTierPlateFen(im), '8/8/8/8/8/8/8/R7 w - - 0 1');
      expect(smartBoardWindowAround(im.home, ranks: 3).label, 'a1-e3');
    });

    test('the deck carries the fastest time control', () {
      expect(smartDeckGlyph({'standard', 'blitz'}), PngAsset.blitzIcon);
      expect(smartDeckGlyph({'standard'}), PngAsset.classicalIcon);
      expect(smartDeckGlyph({'live'}), isNull);
      expect(smartDeckPace({'rapid', 'standard'}), SmartDeckPace.rapid);
      // Stable across launches: never String.hashCode.
      expect(smartDeckSeed(['Classical', 'Games', 0, 'standard']), 3525106350);
    });
  });
}
