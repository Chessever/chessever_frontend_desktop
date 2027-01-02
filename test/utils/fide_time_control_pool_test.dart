import 'package:chessever/utils/fide_time_control_pool.dart';
import 'package:flutter_test/flutter_test.dart';

/// The clock strings are real `tours.info.tc` values from production, except
/// in the tests that say they are shapes no section has written yet.
void main() {
  group('fidePoolFromTimeControlText', () {
    void expectPool(String? pool, List<String> texts) {
      for (final text in texts) {
        expect(fidePoolFromTimeControlText(text), pool, reason: text);
      }
    }

    test('a move count is not a base time', () {
      // The Croatian Team Championship 2026 string, stored as rapid because
      // "40 +" was read as forty minutes.
      expectPool('standard', [
        '90/40 + 30 min + 30 sec/move',
        '90/40+30+30',
        "90/40 + 30' + 30\"",
        '90/40 30/rest + 30 sec',
        "90'/40 + 30' + 30''",
        '90 min / 40 moves + 30 min + 30 sec / move',
        '90min/40moves+30min/end+30sec increment per move starting from move 1',
        '100 min / 40 moves + 50 min / 20 moves + 15 min + 30 sec / move',
        '40/90; 30 min + increment 30 sec from start',
        '40/90, SD/30; +30',
        '40/80/d30, SD30/d30',
        '40 moves in 90 min f.b. 30 minutes with 30 seconds added per move',
        '40 moves in 2 hours f.b. 1 hour to complete the game',
        '[90 min (40) + 30 min] + 30 s by move',
        '(100min + 30sec)/40 moves + (30min+30sec)',
      ]);
    });

    test('an hour or more on the first clock is classical', () {
      expectPool('standard', [
        '90 min + 30 sec / move',
        '90+30',
        '90 + 30',
        "90' + 30\"/move",
        '90’+30’’',
        '90m+30s',
        '90min + 30sec/move',
        '60 min',
        "60'",
        '60 D10',
        '90/30',
        '90/90 + 30sipm',
        '90+30 + 30sec. inc',
        '90 + 30 + 30 sec pro Zug',
        '90+30 (15 minutes added after move 40)',
        '90 min + 30 sec/move, plus 15 min + 30 sec/move',
        '90 Minutes Flat',
        '"90 min + 30 sec"',
        'G/90;+30',
        'g60d5',
        'G/60;10d',
        'G:110 + 10 sec',
        'G 90 mins + 30 secs per move',
        'Game 90/+30',
        '1h30/40 - 30\' + [30\'\']',
        '1h50+10',
        '1 h 30 min + 30 s/move',
        '1:30 + 30s/move',
        '1:30.00 + 30 seconds increment from move 1',
        'All moves in 1hr 50 mins + 10 sec inc',
        'Classical',
        'Classic time format',
        'Standard',
        'Classical 90+30',
        'Classical: 90min/40moves + 30min + 30sec/move',
        'Clásico : 60\' + 30\'\'',
        'STD 60\' + 30" de bonus',
        'Standard: 90 minutes with 30 second increment from move 1',
      ]);
    });

    test('base minutes plus increment seconds reaches an hour', () {
      expectPool('standard', [
        '30 min + 30 sec / move',
        "30'+30\"",
        '30+30',
        '45 min + 30 sec / move',
        '45 dakika + 30 saniye / hamle',
        '45+15',
        '45 minutes + 15',
        '50 min + 10 sec',
        "50' + [10\"]",
        '55 min + 5 sec / move',
        '40 min + 20 seg',
        '35 min + 30 sec',
      ]);
    });

    test('more than ten minutes and less than an hour is rapid', () {
      expectPool('rapid', [
        '15 min + 10 sec / move',
        '15+10',
        "15' + 10\"/move",
        '15m+10s',
        '15 Minutes + 05 Seconds',
        '10 min + 5 sec / move',
        '10+5',
        '"10 min + 5 sec"',
        '10 min + 5 sec / move"',
        '10 minutes for game with 5 seconds increment from move 1',
        '10 minutos + 5 segundos por jugada',
        '10 min con 5 segundos por movida',
        '15 minutos para la partida con incrementos de 10 segundos desde el '
            'primer movimi',
        '8 min + 3 sec / move',
        '8 min + 4 sec',
        '12 min.+5 sek.',
        '13+2 seconds',
        '25mins, 5secs increment all moves.',
        '25mins, 5secs delay.',
        '25 min + 5 sec delay / move',
        '25 minutos sin incremento',
        '20 minutes to finish',
        '20 minutes + 2 seconds per move starting from move 41',
        '20 min',
        '45 min + 10 sec / move',
        '40 min + 15 sec / move',
        '25 min + 30 sec / move',
        'g25d5',
        '25 d5',
        'G/25; d5',
        'G/45; d5',
        'G/15;+3',
        'G20+10',
        'G:25 min + 5',
        '1500 + 10',
        '480+4',
        'Rapid',
        "Rapid 10' + 5\"",
        'Rapid: 8 minutes per game with 4 seconds increment from move 1',
        "Rapid: 10 min + 3'' for all game",
      ]);
    });

    test('ten minutes or less is blitz', () {
      expectPool('blitz', [
        '3 min + 2 sec / move',
        '3+2',
        '3+0',
        "3' + 2\"",
        '3m+2s',
        '3min/all + 2s/move',
        '3 minutos + 2 segundos por jugada',
        '3 minutes with 2 second increment from move 1',
        '5 min + 3 sec / move',
        '5+0',
        '5 min',
        '5 min + 5 sec / move',
        '7 min + 3 sec',
        '4 min + 2 sek',
        '2 min + 1 sec / move',
        '1+0',
        'G/3;+2',
        'G3 + 2"',
        'Blitz',
        'Blitz 3+2',
        'Blitz time-control',
      ]);
    });

    test('text that is not a clock is declined', () {
      expectPool(null, [
        '',
        '   ',
        'Multiple',
        'Classsical',
        'Carlsen, Nepomniachtchi, Vachier-Lagrave',
        r'$36,000 in prizes',
        '500.000 pesos in prizes.',
        'January 25-29',
        '14 Teams',
        '8-team Knockout',
        '12-game match',
        'adjudication after 15 min',
        '3 sec 2 move',
        '45" + 30\'',
        '90 in + 30 sec/move',
      ]);
      expect(fidePoolFromTimeControlText(null), isNull);
    });

  });

  group('fidePoolFromPgnTimeControlTag', () {
    String? pool(String tag) =>
        fidePoolFromPgnTimeControlTag('[TimeControl "$tag"]');

    test('a base of 300 or more is seconds', () {
      expect(pool('300+3'), 'blitz');
      expect(pool('300'), 'blitz');
      expect(pool('600+1'), 'rapid');
      expect(pool('900+10'), 'rapid');
      expect(pool('2700+10'), 'rapid');
      expect(pool('5400+30'), 'standard');
    });

    test('organizer tags written in minutes are read as minutes', () {
      // 32,077 games carried "90+30" in the 120 days before this was fixed,
      // all but one of them in sections labelled standard. Read as seconds
      // it is rapid.
      expect(pool('90+30'), 'standard');
      expect(pool('45+30'), 'standard');
      expect(pool('50+10'), 'standard');
      expect(pool('110+10'), 'standard');
      expect(pool('90'), 'standard');
      expect(pool('10+5'), 'rapid');
      expect(pool('15+5'), 'rapid');
      expect(pool('10+3'), 'rapid');
      expect(pool('45+10'), 'rapid');
    });

    test('three and four minutes in seconds stay blitz', () {
      expect(pool('180'), 'blitz');
      expect(pool('180+2'), 'blitz');
      expect(pool('240+2'), 'blitz');
    });

  });

  group('resolveTourFidePool', () {
    test('a classical section under an event labelled rapid', () {
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: '90/40 + 30 min + 30 sec/move',
          eventLabel: 'rapid',
        ),
        'standard',
      );
      // A row cached before the section's label was read.
      expect(
        resolveTourFidePool(
          clockText: '90/40 + 30 min + 30 sec/move',
          eventLabel: 'rapid',
        ),
        'standard',
      );
    });

    test('Lichess fills in "standard": it never overrides a fast clock', () {
      // Cup of Russia 2026 Rapid Grand Prix: the form's default over 15+10.
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: '15 min + 10 sec',
          eventLabel: 'rapid',
        ),
        'rapid',
      );
      // And not by itself: the event's label stands when the clock is
      // not readable.
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: 'R1-4: 15+5, R5-8: 90+30',
          eventLabel: 'blitz',
        ),
        'blitz',
      );
      expect(resolveTourFidePool(declared: 'standard'), 'standard');
    });

    test('the clock outranks a label that contradicts it', () {
      expect(
        resolveTourFidePool(
          declared: 'rapid',
          clockText: '3 min + 2 sec / move',
          eventLabel: 'blitz',
        ),
        'blitz',
      );
      expect(
        resolveTourFidePool(
          declared: 'blitz',
          clockText: '75 min + 30 sec',
          eventLabel: 'standard',
        ),
        'standard',
      );
    });

    group('a section cloned from another keeps the other clock', () {
      test('the classical section of a triathlon reading the rapid clock', () {
        // Biel 2026, tour t5Qe6UGB: games of an hour, text copied from the
        // rapid section. Lichess rated it standard.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '10 minutes + 5 seconds increment per move',
            eventLabel: 'standard',
            sectionName:
                '59th Biel International Chess Festival 2026 | '
                'Biel Hospital Center(TRI)|Standard',
          ),
          'standard',
        );
      });

      test('a blitz side event that kept the open\'s clock', () {
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '90 min + 30 sec / move',
            eventLabel: 'standard',
            sectionName: '5. Open Hvar 2026 | Blitz',
          ),
          'blitz',
        );
      });

    });

    group('a section with no clock to read', () {
      test('its own part of the name comes before every label', () {
        // Ukrainian U20 2025 | Boys Classical: games of ninety minutes under
        // an event labelled blitz.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'blitz',
            sectionName: 'Ukrainian U20 Championships 2025 | Boys Classical',
          ),
          'standard',
        );
        // Five-minute games in a festival labelled standard.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'standard',
            sectionName:
                'Pesta Sukan Kementerian Kewangan 2026 Kali Ke-47 | Blitz',
          ),
          'blitz',
        );
        // A blitz section cloned from the rapid one, label and all.
        expect(
          resolveTourFidePool(
            declared: 'rapid',
            eventLabel: 'rapid',
            sectionName: 'XLI Intersuj 2026 | Blitz',
          ),
          'blitz',
        );
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            eventLabel: 'blitz',
            sectionName: "WR Women's Chess Tour 2026 - Grand Final | Rapid",
          ),
          'rapid',
        );
      });

    });

    test(
      'with nothing from the section, the event label is used as before',
      () {
        expect(resolveTourFidePool(eventLabel: 'rapid'), 'rapid');
        expect(resolveTourFidePool(eventLabel: 'Blitz'), 'blitz');
        expect(resolveTourFidePool(eventLabel: 'classical'), 'standard');
        expect(resolveTourFidePool(eventLabel: 'bullet'), 'bullet');
        expect(resolveTourFidePool(eventLabel: '  '), 'standard');
        expect(resolveTourFidePool(), 'standard');
      },
    );
  });
}
