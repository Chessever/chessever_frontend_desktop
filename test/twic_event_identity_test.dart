import 'package:chessever/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/library/providers/twic_event_aggregates_provider.dart';
import 'package:chessever/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever/screens/player_profile/utils/twic_event_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TWIC event identity', () {
    test('detects round pairing event titles', () {
      expect(
        isTwicRoundPairingEventTitle(
          'Round 9: Khanin, Semen - Cordova, Emilio',
        ),
        isTrue,
      );
      expect(isTwicRoundPairingEventTitle('35th Chicago Open 2026'), isFalse);
    });

    test('player names catch pairing labels in any language', () {
      expect(
        isTwicRoundPairingEventTitle(
          'Ronda 5: Cosme Velazquez, Sebastian - Lerma Castillo, Juan',
          whiteName: 'Cosme Velazquez, Sebastian',
          blackName: 'Lerma Castillo, Juan',
        ),
        isTrue,
      );
      expect(
        isTwicRoundPairingEventTitle(
          'Speed Chess Championship: Final',
          whiteName: 'Carlsen, Magnus',
          blackName: 'Nakamura, Hikaru',
        ),
        isFalse,
      );
    });

    test('recovers parent event title from Lichess broadcast site', () {
      expect(
        twicEventTitleFromBroadcastSite(
          'https://lichess.org/broadcast/35th-annual-chicago-open/round-9/abc',
        ),
        '35th Annual Chicago Open',
      );
    });

    test(
      'canonical key reconciles broadcast slug titles and database titles',
      () {
        expect(
          twicCanonicalEventKey('35th Annual Chicago Open'),
          twicCanonicalEventKey('35th Chicago Open 2026'),
        );
      },
    );

    test('uses broadcast parent title for round-labeled Gamebase events', () {
      final event = playerEventDataFromGamebaseEvent(
        const GamebaseEventSearchItem(
          id: 'round-9',
          event: 'Round 9: Khanin, Semen - Cordova, Emilio',
          gameCount: 1,
          site:
              'https://lichess.org/broadcast/35th-annual-chicago-open/round-9/abc',
        ),
      );

      expect(event.tourName, '35th Annual Chicago Open');
      expect(event.tourId, '35th Annual Chicago Open');
    });

    test('normalizes TWIC database game-list event titles from site', () {
      final title = twicDisplayEventTitleForDatabaseGameRow({
        'event': 'Round 8: Robson, Ray - Sargsyan, Shant',
        'tour_id': 'Round 8: Robson, Ray - Sargsyan, Shant',
        'site':
            'https://lichess.org/broadcast/7th-stepan-avagyan-memorial-2026/round-8/abc',
      });

      expect(title, '7th Stepan Avagyan Memorial 2026');
    });

    test('keeps normal TWIC database game-list event titles unchanged', () {
      final title = twicDisplayEventTitleForDatabaseGameRow({
        'event': '2026 Dreamhack Atlanta Group B',
        'tour_id': '2026 Dreamhack Atlanta Group B',
        'site': 'Atlanta USA',
      });

      expect(title, '2026 Dreamhack Atlanta Group B');
    });

    test('falls back to raw round title when site cannot recover parent', () {
      final title = twicDisplayEventTitleForDatabaseGameRow({
        'event': 'Round 3: Yi, Ruiyu - Lei, Muqiangcheng',
        'site': 'Unknown',
      });

      expect(title, 'Round 3: Yi, Ruiyu - Lei, Muqiangcheng');
    });

    test('normalizes TWIC event aggregates for display only', () {
      final aggregate = TwicEventAggregate.fromApi(
        const GamebaseEventSearchItem(
          id: 'round-8',
          event: 'Round 8: Robson, Ray - Sargsyan, Shant',
          gameCount: 1,
          site:
              'https://lichess.org/broadcast/7th-stepan-avagyan-memorial-2026/round-8/abc',
        ),
      );

      expect(aggregate.event, 'Round 8: Robson, Ray - Sargsyan, Shant');
      expect(aggregate.displayEvent, '7th Stepan Avagyan Memorial 2026');
    });

    test('merges Chicago Open round cards into the canonical event card', () {
      final events = [
        playerEventDataFromGamebaseEvent(
          const GamebaseEventSearchItem(
            id: 'round-9',
            event: 'Round 9: Khanin, Semen - Cordova, Emilio',
            gameCount: 1,
            score: 0,
            site:
                'https://lichess.org/broadcast/35th-annual-chicago-open/round-9/abc',
          ),
        ),
        playerEventDataFromGamebaseEvent(
          const GamebaseEventSearchItem(
            id: 'round-8',
            event: 'Round 8: Cordova, Emilio - Joseph Levine',
            gameCount: 1,
            score: 1,
            site:
                'https://lichess.org/broadcast/35th-annual-chicago-open/round-8/abc',
          ),
        ),
        playerEventDataFromGamebaseEvent(
          GamebaseEventSearchItem(
            id: 'canonical',
            event: '35th Chicago Open 2026',
            gameCount: 6,
            score: 4,
            site: 'Chicago USA',
            startDate: DateTime(2026, 5, 22),
            endDate: DateTime(2026, 5, 24),
          ),
        ),
      ];

      final merged = mergeTwicPlayerEvents(events);

      expect(merged, hasLength(1));
      expect(merged.single.tourName, '35th Chicago Open 2026');
      expect(merged.single.gamesPlayed, 8);
      expect(merged.single.score, 5);
      expect(merged.single.site, 'Chicago USA');
    });

    // Carlsen's page showed 34/46 for the 2026 championships after 5 rounds.
    test('keeps two years of one tournament apart', () {
      PlayerEventData event(
        String title,
        int games,
        double score,
        DateTime start,
        DateTime end,
      ) => PlayerEventData(
        tourId: title,
        tourName: title,
        gamesPlayed: games,
        score: score,
        startDate: start,
        endDate: end,
      );
      final day = DateTime(2026, 12, 26);
      final merged = mergeTwicPlayerEvents([
        event('FIDE World Rapid & Blitz Championships 2026', 4, 3.5, day, day),
        event(
          'FIDE World Rapid & Blitz Championships 2025',
          41,
          30,
          DateTime(2025, 12, 26),
          DateTime(2025, 12, 30),
        ),
        // The same broadcast under a title without the year.
        event('FIDE World Rapid Blitz Championships', 1, 0.5, day, day),
      ]);

      expect(
        {for (final e in merged) e.tourName: (e.gamesPlayed, e.score)},
        {
          'FIDE World Rapid & Blitz Championships 2026': (5, 4.0),
          'FIDE World Rapid & Blitz Championships 2025': (41, 30.0),
        },
      );
    });
  });
}
