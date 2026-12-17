import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/widgets/desktop_user_profile_button.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart';

const _fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

class _GaugeSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: true);
}

void main() {
  testWidgets(
    'tab bar stays solely for tabs with no profile or sign-in button',
    (tester) async {
      for (final visitor in [true, false]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [webVisitorProvider.overrideWithValue(visitor)],
            child: const MaterialApp(
              home: Scaffold(
                body: SizedBox(height: 46, child: DesktopTabBar()),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Sign in'), findsNothing);
        expect(find.text('Continue as guest'), findsNothing);
        expect(find.byType(DesktopUserProfileButton), findsNothing);
      }
    },
  );

  testWidgets('game tab eval strip never starts Stockfish fallback', (
    tester,
  ) async {
    var fallbackCalls = 0;
    var cacheOnlyCalls = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineSettingsProviderNew.overrideWith(_GaugeSettings.new),
          gameCardEvalWithStockfishFallbackProvider.overrideWith((ref, fen) {
            fallbackCalls++;
            return _cloudEval(120);
          }),
          gameCardEvalCacheOnlyProvider.overrideWith((ref, fen) {
            cacheOnlyCalls++;
            return _cloudEval(80);
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Consumer(
                  builder: (context, ref, _) {
                    return TextButton(
                      onPressed: () {
                        openBoardGameTab(
                          ref,
                          _args(
                            'game-eval',
                            whiteName: 'Magnus Carlsen',
                            blackName: 'Nakamura, Hikaru',
                            fenSeed: _fen,
                          ),
                          reuseExisting: false,
                        );
                      },
                      child: const Text('seed-eval'),
                    );
                  },
                ),
                const SizedBox(width: 480, height: 46, child: DesktopTabBar()),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('seed-eval'));
    await tester.pumpAndSettle();

    expect(cacheOnlyCalls, greaterThan(0));
    expect(fallbackCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pressing a background tab close button never selects it', (
    tester,
  ) async {
    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(width: 600, height: 46, child: DesktopTabBar()),
              ],
            ),
          ),
        ),
      ),
    );

    final tabs = capturedRef.read(desktopTabsProvider.notifier);
    tabs.open(TabKind.library, reuseExisting: false);
    final otherTabId = capturedRef.read(desktopTabsProvider).activeId!;
    openBoardGameTab(
      capturedRef,
      _args('game-close', whiteName: 'Magnus Carlsen', blackName: 'Nakamura'),
      reuseExisting: false,
    );
    final gameTabId = capturedRef.read(desktopTabsProvider).activeId!;
    expect(gameTabId, isNot(otherTabId));
    tabs.activate(otherTabId);
    await tester.pump(const Duration(milliseconds: 200));
    expect(capturedRef.read(desktopTabsProvider).activeId, isNot(gameTabId));
    final activeBefore = capturedRef.read(desktopTabsProvider).activeId;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Carlsen')));
    await tester.pump(const Duration(milliseconds: 300));

    final nakamuraRight = tester.getTopRight(find.text('Nakamura')).dx;
    final closeIcon = find
        .byIcon(Icons.close_rounded)
        .evaluate()
        .firstWhere(
          (e) =>
              (tester.getCenter(find.byWidget(e.widget)).dx - nakamuraRight)
                  .abs() <
              60,
        );
    final closeCenter = tester.getCenter(find.byWidget(closeIcon.widget));
    await mouse.moveTo(closeCenter);
    await tester.pump(const Duration(milliseconds: 100));

    await mouse.down(closeCenter);
    await tester.pump();
    expect(capturedRef.read(desktopTabsProvider).activeId, activeBefore);

    await mouse.up();
    await tester.pump(const Duration(milliseconds: 200));
    final after = capturedRef.read(desktopTabsProvider);
    expect(after.tabs.any((t) => t.id == gameTabId), isFalse);
    expect(after.activeId, activeBefore);

    // Let the settings store's open timeout run out before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  for (final mixed in [false, true]) {
    testWidgets('repeated clicks on one spot keep closing tabs '
        '(${mixed ? 'game and regular tabs' : 'regular tabs'})', (
      tester,
    ) async {
      final ref = await _pumpTabBar(tester, width: 900);
      final tabs = ref.read(desktopTabsProvider.notifier);
      for (var i = 0; i < 6; i++) {
        if (mixed && i.isOdd) {
          openBoardGameTab(ref, _args('game-$i'), reuseExisting: false);
        } else {
          tabs.open(TabKind.library, reuseExisting: false);
        }
      }
      await tester.pump(const Duration(milliseconds: 200));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      // The close button of the first closable tab.
      final spot = _closeButtonCenters(tester).first;
      await mouse.addPointer(location: spot);
      await tester.pump(const Duration(milliseconds: 300));

      for (var left = 5; left >= 1; left--) {
        await mouse.down(spot);
        await mouse.up();
        await _settleHover(tester);
        expect(_closableCount(ref), left);
        expect(
          _closeButtonCenters(tester).any((c) => (c - spot).distance < 0.5),
          isTrue,
          reason: 'a close button sits under the cursor ($left tabs left)',
        );
      }

      // Leaving the strip lets the tabs take their usual widths again.
      await mouse.moveTo(const Offset(450, 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        _closeButtonCenters(tester).any((c) => (c - spot).distance < 0.5),
        isFalse,
      );
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets(
    'closing the rightmost tab brings the next one under the cursor',
    (tester) async {
      final ref = await _pumpTabBar(tester, width: 900);
      final tabs = ref.read(desktopTabsProvider.notifier);
      for (var i = 0; i < 6; i++) {
        tabs.open(TabKind.library, reuseExisting: false);
      }
      await tester.pump(const Duration(milliseconds: 200));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final spot = _closeButtonCenters(tester).last;
      await mouse.addPointer(location: spot);
      await tester.pump(const Duration(milliseconds: 300));

      for (var left = 5; left >= 1; left--) {
        await mouse.down(spot);
        await mouse.up();
        await _settleHover(tester);
        expect(_closableCount(ref), left);
        expect(
          _closeButtonCenters(tester).any((c) => (c - spot).distance < 0.5),
          isTrue,
          reason: 'a close button sits under the cursor ($left tabs left)',
        );
      }
      await tester.pump(const Duration(seconds: 5));
    },
  );

  for (final rightmost in [false, true]) {
    testWidgets('a scrolled strip keeps a close button under the cursor '
        '(${rightmost ? 'rightmost tab' : 'middle tab'})', (tester) async {
      final ref = await _pumpTabBar(tester, width: 520);
      final tabs = ref.read(desktopTabsProvider.notifier);
      for (var i = 0; i < 10; i++) {
        tabs.open(TabKind.library, reuseExisting: false);
      }
      // The last tab opened is active, so the strip scrolls to its end.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final visible =
          _closeButtonCenters(
            tester,
          ).where((c) => c.dx > 20 && c.dx < 500).toList();
      final spot = rightmost ? visible.last : visible[visible.length - 3];
      await mouse.addPointer(location: spot);
      await _settleHover(tester);

      for (var left = 9; left >= 5; left--) {
        await mouse.down(spot);
        await mouse.up();
        await _settleHover(tester);
        expect(_closableCount(ref), left);
        expect(
          _closeButtonCenters(tester).any((c) => (c - spot).distance < 0.5),
          isTrue,
          reason: 'a close button sits under the cursor ($left tabs left)',
        );
      }
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('tab strip back and forward buttons navigate route history', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Consumer(
                  builder: (context, ref, _) {
                    return TextButton(
                      onPressed: () {
                        final tabs = ref.read(desktopTabsProvider.notifier);
                        tabs.navigateActive(TabKind.library);
                        tabs.navigateActive(TabKind.players);
                      },
                      child: const Text('seed-routes'),
                    );
                  },
                ),
                const SizedBox(width: 420, height: 46, child: DesktopTabBar()),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('seed-routes'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    expect(find.text('Prepare'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('desktop-tab-back-button')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Library'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('desktop-tab-forward-button')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Prepare'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('tab strip hides back and forward buttons when disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              height: 46,
              child: DesktopTabBar(showHistoryControls: false),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('desktop-tab-back-button')), findsNothing);
    expect(
      find.byKey(const ValueKey('desktop-tab-forward-button')),
      findsNothing,
    );
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}

BoardTabGameArgs _args(
  String gameId, {
  String whiteName = 'White',
  String blackName = 'Black',
  String whiteFederation = '',
  String blackFederation = '',
  String whiteTitle = '',
  String blackTitle = '',
  int? whiteFideId,
  int? blackFideId,
  String? fenSeed,
}) {
  return BoardTabGameArgs(
    gameId: gameId,
    pgn: '1. e4 e5 *',
    label: '$whiteName vs $blackName',
    whiteName: whiteName,
    blackName: blackName,
    whiteFederation: whiteFederation,
    blackFederation: blackFederation,
    whiteTitle: whiteTitle,
    blackTitle: blackTitle,
    whiteFideId: whiteFideId,
    blackFideId: blackFideId,
    fenSeed: fenSeed,
  );
}

Future<CloudEval> _cloudEval(int cp) async {
  return CloudEval(
    fen: _fen,
    knodes: 0,
    depth: 12,
    pvs: [Pv(moves: 'e7e5', cp: cp)],
    requestedMultiPv: 1,
  );
}

Future<WidgetRef> _pumpTabBar(
  WidgetTester tester, {
  required double width,
}) async {
  late WidgetRef capturedRef;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return const SizedBox.shrink();
                },
              ),
              SizedBox(width: width, height: 46, child: const DesktopTabBar()),
            ],
          ),
        ),
      ),
    ),
  );
  return capturedRef;
}

/// Centers of every chip's close button, left to right.
List<Offset> _closeButtonCenters(WidgetTester tester) =>
    find.byIcon(Icons.close_rounded).evaluate().map((e) {
        final box = e.renderObject! as RenderBox;
        return box.localToGlobal(box.size.center(Offset.zero));
      }).toList()
      ..sort((a, b) => a.dx.compareTo(b.dx));

int _closableCount(WidgetRef ref) =>
    ref.read(desktopTabsProvider).tabs.where((t) => t.closable).length;

/// The chip under a still mouse learns it is hovered one frame after the
/// layout that moved it there, and shows its close button the frame after.
Future<void> _settleHover(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}
