import 'dart:convert';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';

import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/web_auth_return_destination.dart';
import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/desktop_auth_gate.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/auth/web_game_view.dart';
import 'package:chessever/web/game_view_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

void main() {
  testWidgets(
    'sign-in unlocks the same tab and sign-out keeps local PGNs accessible',
    (tester) async {
      final visitor = StateProvider<bool>((_) => true);
      final scope = ProviderContainer(
        overrides: [
          webVisitorProvider.overrideWith((ref) => ref.watch(visitor)),
        ],
      );
      addTearDown(scope.dispose);
      final tab = scope.read(desktopTabsProvider.notifier).open(TabKind.board);
      final views = scope.read(gameViewAllowanceProvider);
      for (var i = 0; i < 100; i++) {
        views.record('game-$i');
      }
      void open(String? id) {
        scope.read(boardTabGameArgsByTabIdProvider.notifier).state = {
          tab: BoardTabGameArgs(
            gameId: id,
            pgn: '1. e4 *',
            label: 'Game',
            whiteName: 'White',
            blackName: 'Black',
          ),
        };
      }

      open('next');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: WebGameView(tabId: tab, child: const Text('Board')),
            ),
          ),
        ),
      );
      expect(find.byType(WatchMoreGamesWall), findsOneWidget);
      scope.read(visitor.notifier).state = false;
      await tester.pump();
      expect(find.text('Board'), findsOneWidget);
      scope.read(visitor.notifier).state = true;
      await tester.pump();
      expect(find.byType(WatchMoreGamesWall), findsOneWidget);
      open(null);
      await tester.pump();
      expect(find.text('Board'), findsOneWidget);
    },
  );

  test('study login starts at ply 20, separate from public game playback', () {
    expect(webStudyNeedsAccount(ply: 19, publicOrSavedGame: false), isFalse);
    expect(webStudyNeedsAccount(ply: 20, publicOrSavedGame: false), isTrue);
    expect(webStudyNeedsAccount(ply: 75, publicOrSavedGame: true), isFalse);
  });

  test('event filters survive OAuth without making public routes private', () {
    for (final path in [
      '/events?status=past',
      '/calendar?date=2026-01-01',
      '/events?filter=fide&q=Paris',
      '/games/abc?video=1',
    ]) {
      expect(webEventFilters(Uri.parse(path)), isNull);
    }
    final uri = Uri.parse(
      '/events?format=classical,rapid&video=1&elo=2600-2400&code=unused',
    );
    final saved = Uri.parse(safeWebAuthReturnDestination(uri)!);
    expect(saved.queryParameters.containsKey('code'), isFalse);
    final request = webEventFilters(saved)!;
    expect(request.video, isTrue);
    expect(request.filters.formatsAndStates, {'standard', 'rapid'});
    expect(request.filters.minElo, 2400);
    expect(request.filters.maxElo, 2600);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('dismiss account prompt and remain on board at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: const Center(child: Text('Open board')),
            ),
          ),
        ),
      );
      final pending = showDesktopAccountSignIn(
        tester.element(find.text('Open board')),
        surface: 'web_account',
        title: 'Sign in to filter events',
        message: 'Use Google or Apple.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Continue as guest'), findsNothing);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(await pending, isFalse);
      expect(find.text('Open board'), findsOneWidget);
    });
  }

  test(
    'browser startup and sign-out never require a session or create one',
    () {
      for (final hasSession in [false, true]) {
        for (final bootstrap in DesktopGuestBootstrap.values) {
          expect(
            resolveDesktopAuthGateView(
              restoring: true,
              hasSession: hasSession,
              bootstrap: bootstrap,
              isWeb: true,
            ),
            DesktopAuthGateView.loading,
          );
          expect(
            resolveDesktopAuthGateView(
              restoring: false,
              hasSession: hasSession,
              bootstrap: bootstrap,
              isWeb: true,
            ),
            DesktopAuthGateView.shell,
          );
          expect(
            shouldBootstrapDesktopGuest(
              hasSession: hasSession,
              hasCurrentUser: hasSession,
              signedOutThisRun: false,
              bootstrap: bootstrap,
              isWeb: true,
            ),
            isFalse,
          );
        }
      }
    },
  );

  test(
    'shares the website key and counts only distinct valid ids across reloads',
    () {
      final store = <String, String>{};
      GameViewAllowance load() => GameViewAllowance(
        read: (k) => store[k],
        write: (k, v) => store[k] = v,
      );
      final views = load();
      for (var i = 0; i < 99; i++) {
        views.record('game:$i');
      }
      views
        ..record('game:98')
        ..record('bad/id')
        ..record('');
      expect(load().canOpen(), isTrue);
      load().record('last');
      expect(views.canOpen(), isFalse);
      views.record('extra');
      expect(
        jsonDecode(store['chessever:guest-game-views:v1']!),
        hasLength(100),
      );
    },
  );

  test('blocked or corrupt storage falls back to page memory', () {
    for (final denied in [true, false]) {
      final views = GameViewAllowance(
        read: (_) => denied ? throw StateError('denied') : '{',
        write: (_, _) => throw StateError('denied'),
      );
      for (var i = 0; i < 100; i++) {
        views.record('$i');
      }
      expect(views.canOpen(), isFalse);
    }
  });

  testWidgets(
    'only uninterrupted foreground dwell counts, and view 100 stays open',
    (tester) async {
      final views = GameViewAllowance();
      for (var i = 0; i < 99; i++) {
        views.record('$i');
      }
      Future<void> show(String? id, {bool focus = true}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: FTheme(
              data: FThemes.zinc.dark,
              child: FocusedGameView(
                gameId: id,
                focused: focus,
                allowance: views,
                child: const Text('Board'),
              ),
            ),
          ),
        );
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await show('hidden', focus: false);
      await tester.pump(const Duration(seconds: 11));
      await show('short');
      await tester.pump(const Duration(seconds: 9));
      await show('final');
      await tester.pump(const Duration(seconds: 9));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await tester.pump(const Duration(seconds: 12));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(views.canOpen(), isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(views.canOpen(), isFalse);
      await show('final');
      expect(find.text('Board'), findsOneWidget);
      await show('next');
      expect(find.byType(WatchMoreGamesWall), findsOneWidget);
      await show(null);
      expect(find.text('Board'), findsOneWidget);
    },
  );
}
