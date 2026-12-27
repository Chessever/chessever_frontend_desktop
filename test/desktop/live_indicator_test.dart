import 'dart:io';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/utils/event_liveness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiveIndicator', () {
    // One widget everywhere: no surface of the shell draws its own Live
    // status any more (a green "Live", a red "LIVE", a broadcast mark).
    test('no desktop or web surface draws its own Live status', () {
      final offenders = <String>[];
      final ownLiveText = RegExp(
        r"""Text\(\s*'(LIVE|Live|LIVE NOW)'""",
        multiLine: true,
      );
      final ownLiveWidget = RegExp(r'class _Live(Badge|Line|EventStatus)\b');
      for (final root in ['lib/desktop', 'lib/web']) {
        final dir = Directory(root);
        if (!dir.existsSync()) continue;
        for (final file in dir.listSync(recursive: true).whereType<File>()) {
          if (!file.path.endsWith('.dart')) continue;
          final source = file.readAsStringSync();
          if (ownLiveText.hasMatch(source) || ownLiveWidget.hasMatch(source)) {
            offenders.add(file.path);
          }
        }
      }
      expect(offenders, isEmpty);
    });
  });

  group('isEventLive', () {
    const scc = 'gb_fqCjSUpE';

    test('the server, a live card, or a live group id makes it Live', () {
      expect(isEventLive(serverState: 'live'), isTrue);
      expect(isEventLive(isLiveCategory: true), isTrue);
      expect(
        isEventLive(
          serverState: 'current',
          eventIds: const [scc],
          liveEventIds: const {scc},
        ),
        isTrue,
      );
      expect(
        isEventLive(serverState: 'current', eventIds: const [scc]),
        isFalse,
      );
      // The archive is never live, whatever a ledger says.
      expect(
        isEventLive(
          serverState: 'past',
          eventIds: const [scc],
          liveEventIds: const {scc},
        ),
        isFalse,
      );
    });

    // The rows read on 2026-12-21 (Supabase prod): SCC XI Quarterfinals,
    // round qhktidXj, game chess.com:190365127982 status `*`, last move
    // e2e4 at 17:51:55 UTC, while settings.live_round_ids did not list the
    // round. The group's time control is blitz.
    test('SCC-shaped board activity counts as live', () {
      final lastMove = DateTime.utc(2026, 12, 21, 17, 51, 55);
      final activity = LiveGameActivity(
        latestMoveByEvent: {
          scc: lastMove,
          'stale_rapid': lastMove.subtract(const Duration(minutes: 40)),
          'long_think_classical': lastMove.subtract(
            const Duration(minutes: 90),
          ),
        },
        timeControlByEvent: const {
          scc: 'blitz',
          'stale_rapid': 'rapid',
          'long_think_classical': 'standard',
        },
      );
      final now = DateTime.utc(2026, 12, 21, 17, 53);
      expect(liveEventIdsFromGameActivity(activity, now: now), [
        scc,
        'long_think_classical',
      ]);
      // Sorted, so a reordering of moves never re-emits the live list.
      // Ten quiet minutes end a blitz event's Live.
      expect(
        liveEventIdsFromGameActivity(
          activity,
          now: lastMove.add(const Duration(minutes: 11)),
        ),
        isNot(contains(scc)),
      );
    });

    test('windows follow the time control', () {
      expect(liveGameActivityWindow('blitz'), const Duration(minutes: 10));
      expect(liveGameActivityWindow('Bullet'), const Duration(minutes: 10));
      expect(liveGameActivityWindow('rapid'), const Duration(minutes: 20));
      expect(liveGameActivityWindow('standard'), const Duration(hours: 2));
      expect(liveGameActivityWindow(null), const Duration(hours: 2));
    });

    test('the Events directory leads with a live-by-rule card', () {
      final now = DateTime.utc(2026, 12, 21, 18);
      final scCard = EventCardData({
        'slug': 'speed-chess-championship',
        'title': 'Speed Chess Championship XI (2026–27)',
        'state': 'current',
        'groupIds': [scc],
      });
      final lichess = EventCardData({
        'slug': 'sunway-sitges',
        'title': 'Sunway Sitges 2026',
        'state': 'live',
        'groupIds': ['sunway_sitges_2026'],
      });
      expect(currentEventGroups([scCard, lichess], now)['Live now'], [lichess]);
      expect(
        currentEventGroups(
          [scCard, lichess],
          now,
          liveEventIds: const {scc},
        )['Live now'],
        [scCard, lichess],
      );
      expect(scCard.isLiveAmong(const {scc}), isTrue);
      expect(scCard.isLiveAmong(const {}), isFalse);
    });
  });
}
