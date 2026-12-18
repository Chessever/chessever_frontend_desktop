import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/visitor_nudge.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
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

  GameViewAllowance allowance(int viewed) {
    final views = <String, String>{
      GameViewAllowance.key: jsonEncode([
        for (var i = 0; i < viewed; i++) 'game$i',
      ]),
    };
    return GameViewAllowance(read: (k) => views[k], write: (k, v) {});
  }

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

  group('VisitorNudgeHost', () {
    Future<void> pump(
      WidgetTester tester, {
      required bool visitor,
      required int viewed,
      VisitorNudgeMemory? nudgeMemory,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            webVisitorProvider.overrideWithValue(visitor),
            gameViewAllowanceProvider.overrideWithValue(allowance(viewed)),
            visitorNudgeMemoryProvider.overrideWithValue(
              nudgeMemory ?? memory(),
            ),
          ],
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: const VisitorNudgeHost(
                tabId: null,
                child: SizedBox.expand(child: Text('board')),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(VisitorNudgeHost.pollInterval);
    }

    testWidgets('shows after the threshold for visitors', (tester) async {
      await pump(tester, visitor: true, viewed: 3);
      expect(find.text(kVisitorNudgeMessage), findsOneWidget);
      expect(find.text('board'), findsOneWidget);
      expect(hits, [(WebEvent.visitorNudgeView, WebPlacement.board)]);
    });

    testWidgets('stays hidden on the first two games', (tester) async {
      await pump(tester, visitor: true, viewed: 2);
      expect(find.text(kVisitorNudgeMessage), findsNothing);
      expect(hits, isEmpty);
    });

    testWidgets('never for signed-in readers', (tester) async {
      await pump(tester, visitor: false, viewed: 50);
      expect(find.text(kVisitorNudgeMessage), findsNothing);
      expect(hits, isEmpty);
    });

    testWidgets('close persists a dismissal and the daily cap', (tester) async {
      final m = memory();
      await pump(tester, visitor: true, viewed: 4, nudgeMemory: m);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.text(kVisitorNudgeMessage), findsNothing);
      final saved = jsonDecode(store[VisitorNudgeMemory.key]!) as Map;
      expect(saved['d'], 1);
      // A remount the same day stays quiet.
      await tester.pumpWidget(const SizedBox());
      await pump(tester, visitor: true, viewed: 4, nudgeMemory: m);
      expect(find.text(kVisitorNudgeMessage), findsNothing);
      expect(hits, hasLength(1));
    });

    testWidgets('create opens the visitor sheet', (tester) async {
      await pump(tester, visitor: true, viewed: 3);
      await tester.tap(find.text(kVisitorNudgeAction));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(kVisitorNudgeMessage), findsNothing);
      expect(hits, contains((WebEvent.visitorNudgeClick, WebPlacement.board)));
      expect(find.text(VisitorGateAction.generic.title), findsOneWidget);
      // Close the sheet so the next test can open one.
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    });

    testWidgets('declining the sheet counts as a close', (tester) async {
      await pump(tester, visitor: true, viewed: 3);
      await tester.tap(find.text(kVisitorNudgeAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      final saved = jsonDecode(store[VisitorNudgeMemory.key]!) as Map;
      expect(saved['d'], 1);
    });

    testWidgets('waits while a dialog covers the board', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.reset);
      final key = GlobalKey<NavigatorState>();
      // Two games at first, so the first frame's check stays quiet.
      final views = {
        GameViewAllowance.key: jsonEncode(['a', 'b']),
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            webVisitorProvider.overrideWithValue(true),
            gameViewAllowanceProvider.overrideWithValue(
              GameViewAllowance(read: (k) => views[k], write: (k, v) {}),
            ),
            visitorNudgeMemoryProvider.overrideWithValue(memory()),
          ],
          child: MaterialApp(
            navigatorKey: key,
            home: FTheme(
              data: FThemes.zinc.dark,
              child: const VisitorNudgeHost(
                tabId: null,
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      key.currentState!.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, __, ___) => const SizedBox.expand(),
        ),
      );
      await tester.pump();
      views[GameViewAllowance.key] = jsonEncode(['a', 'b', 'c']);
      await tester.pump(VisitorNudgeHost.pollInterval);
      expect(hits, isEmpty);
      key.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump(VisitorNudgeHost.pollInterval);
      expect(hits, [(WebEvent.visitorNudgeView, WebPlacement.board)]);
    });
  });
}
