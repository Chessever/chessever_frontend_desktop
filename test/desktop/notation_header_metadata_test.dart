import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/widgets/notation_ladder_view.dart';

void main() {
  group('notationHeaderMetadataFromPgn', () {
    test('handles event rail labels before PGN tags arrive', () {
      for (final round in ['7', 'R7', 'Rd 7', 'Round 7', '7.2']) {
        final metadata = notationHeaderMetadataFromPgn(
          {'Round': '?'},
          fallbackRound: round,
          fallbackEvent: 'Open',
        );
        expect(metadata.roundLabel, 'Rd 7');
        expect(metadata.event, 'Open');
      }
      expect(
        notationHeaderMetadataFromPgn({'Round': 'Semifinal'}).roundLabel,
        'Semifinal',
      );
    });

    test('prefers PGN opening names and resolves missing ones by ECO', () {
      expect(
        notationHeaderMetadataFromPgn({'ECO': 'C50', 'Opening': '?'}).opening,
        'Italian Game',
      );
      expect(
        notationHeaderMetadataFromPgn({
          'ECO': 'C50',
          'Opening': ' Giuoco Piano ',
        }).opening,
        'Giuoco Piano',
      );
      expect(notationHeaderMetadataFromPgn({'ECO': 'XYZ'}).opening, isNull);
    });

    test('keeps compact event, date and opening metadata', () {
      final metadata = notationHeaderMetadataFromPgn({
        'Event': ' Tata Steel Masters ',
        'Site': 'Wijk aan Zee',
        'Round': '7.1',
        'Date': '2026.01.24',
        'ECO': 'C42',
        'White': 'White Player',
        'Black': 'Black Player',
        'WhiteElo': '2800',
        'BlackElo': '2700',
        'Result': '1-0',
      });

      expect(metadata.event, 'Tata Steel Masters');
      expect(metadata.round, '7.1');
      expect(metadata.roundLabel, 'Rd 7');
      expect(metadata.date, '2026.01.24');
      expect(metadata.eco, 'C42');
    });

    test('prefers broadcast name over round-level event title', () {
      final metadata = notationHeaderMetadataFromPgn({
        'BroadcastName': 'Chicago Open 2026',
        'Event': 'Round 9: Board 1',
        'Date': '2026.06.09',
      });

      expect(metadata.event, 'Chicago Open 2026');
      expect(metadata.date, '2026.06.09');
    });

    test('shows only the year when the PGN date is partial', () {
      for (final date in ['1977.??.??', '1977.05.??', '1977.??.12']) {
        final pgn = <String, Object?>{'Date': date};
        expect(notationHeaderMetadataFromPgn(pgn).date, '1977', reason: date);
        expect(pgn['Date'], date, reason: 'Display must not rewrite the PGN');
      }
      expect(notationHeaderMetadataFromPgn({'Date': '1977'}).date, '1977');
    });

    test('omits the date when the year is unknown', () {
      for (final date in ['????.??.??', '????.05.12', '19??.05.12']) {
        final metadata = notationHeaderMetadataFromPgn({'Date': date});
        expect(metadata.date, isNull, reason: date);
        expect(metadata.hasAny, isFalse, reason: date);
      }
    });

    test('treats empty and unknown PGN values as absent', () {
      final metadata = notationHeaderMetadataFromPgn({
        'Event': '?',
        'Round': ' ',
        'Date': '',
        'ECO': '?',
      });

      expect(metadata.hasAny, isFalse);
      expect(metadata.event, isNull);
      expect(metadata.round, isNull);
      expect(metadata.date, isNull);
      expect(metadata.eco, isNull);
    });
  });
}
