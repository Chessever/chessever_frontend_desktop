import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_nudge.dart';
import 'package:chessever/web/game_view_storage.dart';
import 'package:chessever/web/web_analytics.dart';

void main() {
  late Map<String, String> store;
  late DateTime now;
  late List<(WebEvent, WebPlacement)> hits;

  VisitorNudgeMemory memory() => VisitorNudgeMemory(
    read: (k) => store[k],
    write: (k, v) => store[k] = v,
    now: () => now,
  );

  setUp(() {
    store = {};
    now = DateTime(2026, 12, 18, 12);
    hits = [];
    WebEvent.debugSink = (event, placement) => hits.add((event, placement));
    debugVisitorGateNeedsAccount = true;
    VisitorNudgeMemory.debugReset();
  });

  tearDown(() {
    WebEvent.debugSink = null;
    debugVisitorGateNeedsAccount = null;
    VisitorNudgeMemory.debugReset();
  });

  group('VisitorNudgeMemory', () {
    test('never on the first two games', () {
      final m = memory();
      expect(m.eligible(0), isFalse);
      expect(m.eligible(1), isFalse);
      expect(m.eligible(2), isFalse);
      expect(m.eligible(3), isTrue);
      expect(m.eligible(GameViewAllowance.limit), isFalse);
    });

    test('at most once per 24 hours', () {
      final m = memory()..markShown();
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(hours: 23, minutes: 59));
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(m.eligible(5), isTrue);
    });

    test('never again after three dismissals', () {
      final m = memory();
      for (var i = 0; i < 3; i++) {
        expect(m.eligible(5), isTrue, reason: 'round $i');
        m
          ..markShown()
          ..markDismissed();
        now = now.add(const Duration(days: 2));
      }
      expect(m.eligible(5), isFalse);
      now = now.add(const Duration(days: 365));
      expect(memory().eligible(5), isFalse);
    });

    test('denied storage falls back to page memory', () {
      final m = VisitorNudgeMemory(
        read: (_) => throw StateError('denied'),
        write: (_, __) => throw StateError('denied'),
        now: () => now,
      );
      expect(m.eligible(3), isTrue);
      m.markShown();
      expect(m.eligible(3), isFalse);
    });

    test('a corrupt value reads as never shown', () {
      store[VisitorNudgeMemory.key] = '{not json';
      expect(memory().eligible(3), isTrue);
    });
  });
}
