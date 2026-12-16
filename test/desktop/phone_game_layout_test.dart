import 'dart:async';

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/phone_game_picker.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show phoneEngineStripHeight;
import 'package:chessever/desktop/widgets/phone_game_layout.dart';

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _Calls {
  final List<String> log = [];
  void call(String name) => log.add(name);
}

PhoneGameChrome _chrome(
  _Calls calls, {
  PhoneExplorerLink? explorer,
  bool canGoBack = true,
  bool canGoForward = true,
  bool unseen = false,
  bool games = true,
  VoidCallback? closeReport,
  VoidCallback? onAddVideo,
}) => PhoneGameChrome(
  title: 'Carlsen vs Nakamura',
  onBack: () => calls('back'),
  onCloseReport: closeReport,
  onMore: (_) => calls('more'),
  canGoBack: canGoBack,
  canGoForward: canGoForward,
  onPrevious: () => calls('previous'),
  onNext: () => calls('next'),
  onFirst: () => calls('first'),
  onLast: () => calls('last'),
  onFlip: () => calls('flip'),
  engineOn: true,
  onToggleEngine: () => calls('engine'),
  hasUnseenLiveMove: unseen,
  explorer: explorer,
  onAddVideo: onAddVideo,
  onPreviousGame: games ? () => calls('previous game') : null,
  onNextGame: games ? () => calls('next game') : null,
);

Future<void> _viewport(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Stands in for the board area: square board plus two 44 px player rows.
class _FakeBoard extends StatelessWidget {
  const _FakeBoard(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, constraints) => SizedBox(
          key: const ValueKey('fake-board'),
          width: constraints.maxWidth,
          height: constraints.maxWidth + 88,
          child: ColoredBox(
            color: Colors.brown,
            child: Center(child: Text(label)),
          ),
        ),
  );
}

void main() {
  for (final gesture in ['tap', 'swipe', 'scroll', 'cancel', 'pinch']) {
    testWidgets('e2 selected, $gesture starting on e4', (tester) async {
      await _viewport(tester, const Size(390, 664));
      final calls = _Calls();
      final moves = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
          child: MaterialApp(
            home: Scaffold(
              body: PhoneGameLayout(
                gameId: 'first',
                chrome: _chrome(calls),
                board: Center(
                  child: SizedBox.square(
                    dimension: 240,
                    child: DesktopChessBoard(
                      size: 240,
                      fen: Chess.initial.fen,
                      orientation: Side.white,
                      playerSide: cg.PlayerSide.both,
                      sideToMove: Side.white,
                      validMoves: makeLegalMoves(Chess.initial),
                      pieceShiftMethod: cg.PieceShiftMethod.tapTwoSquares,
                      onMove: (move, {viaDragAndDrop}) => moves.add(move.uci),
                    ),
                  ),
                ),
                analysis: const SizedBox(),
                games: const Text('Round'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final board = find.byType(cg.Chessboard);
      expect(
        tester.widget<cg.Chessboard>(board).settings.colorScheme.lightSquare,
        const BoardSettingsNew(boardThemeIndex: 9).colorScheme.lightSquare,
      );
      final corner = tester.getTopLeft(board);
      await tester.tapAt(corner.translate(135, 195));
      await tester.pump();
      final finger = await tester.startGesture(corner.translate(135, 135));
      await tester.pump(const Duration(milliseconds: 40));
      expect(moves, isEmpty);
      if (gesture == 'swipe' || gesture == 'scroll') {
        for (var i = 0; i < 10; i++) {
          await finger.moveBy(
            gesture == 'swipe' ? const Offset(-16, 0) : const Offset(0, -12),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      if (gesture == 'pinch') {
        final second = await tester.startGesture(corner.translate(-12, 30));
        await second.up();
      }
      if (gesture == 'cancel') {
        await finger.cancel();
      } else {
        await finger.up();
      }
      await tester.pumpAndSettle();
      expect(moves, gesture == 'tap' ? ['e2e4'] : isEmpty);
      expect(calls.log, gesture == 'swipe' ? ['next game'] : isEmpty);
      if (gesture == 'swipe') await tester.pump(const Duration(seconds: 3));
    });
  }

  test('titles read like the phone app', () {
    expect(
      phoneGameTitle(
        white: 'Carlsen, Magnus',
        black: 'Hikaru Nakamura',
        fallback: 'Board',
      ),
      'Carlsen vs Nakamura',
    );
    expect(phoneGameLastName('Ian Nepomniachtchi Jr.'), 'Nepomniachtchi');
    expect(
      phoneGameTitle(white: '?', black: '', fallback: 'Analysis board'),
      'Analysis board',
    );
    expect(
      phoneGameTitle(white: 'Ding Liren', black: '', fallback: 'x'),
      'Liren vs Black',
    );
  });

  test('the board gives a little room to the moves, never much', () {
    // A tall phone keeps the moves under a slightly smaller board.
    expect(
      phoneGameBoardMaxHeight(width: 430, viewport: 680),
      680 - kPhoneGameMinAnalysisHeight,
    );
    // The browser address bar moving one pixel cannot flip a layout.
    expect(
      phoneGameBoardMaxHeight(width: 320, viewport: 468),
      320 * kPhoneGameMinBoardShare + kPhoneBoardChrome,
    );
    for (final width in [320.0, 360.0, 390.0, 430.0]) {
      var previous = 0.0;
      for (double height = 0; height < 850; height++) {
        final size = phoneGameBoardMaxHeight(width: width, viewport: height);
        expect(size - previous, inInclusiveRange(0.0, 1.0));
        previous = size;
      }
    }
    // With the engine off the board gets the engine's room back.
    expect(
      phoneGameBoardMaxHeight(width: 390, viewport: 564, engineOn: false),
      564 - kPhoneGameMinAnalysisHeightEngineOff,
    );
    expect(
      kPhoneGameMinAnalysisHeightEngineOff,
      lessThan(kPhoneGameMinAnalysisHeight),
    );
  });

  test('the engine strip leaves the notation its share', () {
    // Roomy: the rail's usual three-row start.
    expect(
      phoneEngineStripHeight(
        track: 400,
        leastHeight: 96,
        preferredHeight: 150,
        reportSelected: false,
      ),
      150,
    );
    // Short: never more than half, so the moves stay in view.
    expect(
      phoneEngineStripHeight(
        track: 140,
        leastHeight: 96,
        preferredHeight: 150,
        reportSelected: false,
      ),
      60,
    );
    // The report takes most of the panel.
    expect(
      phoneEngineStripHeight(
        track: 400,
        leastHeight: 96,
        preferredHeight: 150,
        reportSelected: true,
      ),
      closeTo(288, .01),
    );
  });

  testWidgets('opening a report reveals it and Back restores the board', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    final calls = _Calls();
    final report = ValueNotifier(false);
    addTearDown(report.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: report,
          builder:
              (_, open, _) => PhoneGameLayout(
                chrome: _chrome(
                  calls,
                  closeReport: open ? () => report.value = false : null,
                ),
                board: const _FakeBoard('Position'),
                analysis: const SizedBox.expand(),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final board = find.byKey(const ValueKey('fake-board'));
    final analysis = find.byKey(const ValueKey('phone-game-analysis'));
    final original = tester.getRect(board);
    report.value = true;
    await tester.pumpAndSettle();
    final visible = tester.getRect(analysis);
    expect(visible.height, greaterThan(300));
    expect(visible.top, greaterThan(48));
    expect(
      visible.bottom,
      lessThanOrEqualTo(
        tester.getTopLeft(find.byType(PhoneGameBottomBar)).dy + 1,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('phone-game-back')));
    await tester.pumpAndSettle();
    expect(report.value, isFalse);
    expect(calls.log, isEmpty);
    expect(tester.getRect(board), original);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(390, 664), Size(430, 740)]) {
    testWidgets('portrait game keeps board, moves and bars at $size', (
      tester,
    ) async {
      await _viewport(tester, size);
      final calls = _Calls();
      final explorer = PhoneExplorerLink();
      addTearDown(explorer.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhoneGameLayout(
              gameId: 'g1',
              chrome: _chrome(calls, explorer: explorer),
              board: const _FakeBoard('Position'),
              analysis: const ColoredBox(
                color: Colors.black,
                child: Center(child: Text('Move notation')),
              ),
              games: const Text('Event games'),
            ),
          ),
        ),
      );

      // App bar and bottom bar fit with 44 px targets.
      for (final key in const [
        'phone-game-back',
        'phone-game-more',
        'phone-game-explorer',
        'phone-game-engine',
        'phone-game-flip',
        'phone-game-previous',
        'phone-game-next',
      ]) {
        final finder = find.byKey(ValueKey(key));
        expect(finder.hitTestable(), findsOneWidget, reason: key);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(finder).width, greaterThanOrEqualTo(44));
      }
      expect(find.text('Carlsen vs Nakamura'), findsOneWidget);
      expect(find.text('Position').hitTestable(), findsOneWidget);

      // The moves always get a usable height: under the board when it
      // fits, else by scrolling the whole game.
      final analysis = find.byKey(const ValueKey('phone-game-analysis'));
      expect(tester.getSize(analysis).height, greaterThanOrEqualTo(108));
      final bottomBarTop =
          tester.getTopLeft(find.byKey(const ValueKey('phone-game-next'))).dy;
      if (tester.getBottomLeft(analysis).dy > bottomBarTop + 1) {
        await tester.drag(
          find.byKey(const ValueKey('fake-board')),
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text('Move notation').hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(analysis).dy,
        lessThanOrEqualTo(bottomBarTop + 1),
      );

      await tester.tap(find.byKey(const ValueKey('phone-game-back')));
      await tester.tap(find.byKey(const ValueKey('phone-game-more')));
      await tester.tap(find.byKey(const ValueKey('phone-game-previous')));
      await tester.tap(find.byKey(const ValueKey('phone-game-next')));
      await tester.tap(find.byKey(const ValueKey('phone-game-flip')));
      await tester.tap(find.byKey(const ValueKey('phone-game-engine')));
      await tester.longPress(find.byKey(const ValueKey('phone-game-previous')));
      await tester.longPress(find.byKey(const ValueKey('phone-game-next')));
      expect(calls.log, [
        'back',
        'more',
        'previous',
        'next',
        'flip',
        'engine',
        'first',
        'last',
      ]);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('arrows disable at the ends and show the live dot', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    final calls = _Calls();
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(calls, canGoBack: false, unseen: true),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('phone-game-previous')));
    await tester.longPress(find.byKey(const ValueKey('phone-game-previous')));
    await tester.pumpAndSettle();
    expect(calls.log, isEmpty);
    expect(find.byKey(const ValueKey('phone-game-live-dot')), findsOneWidget);
    // No Explorer on this board, so no Explorer button.
    expect(find.byKey(const ValueKey('phone-game-explorer')), findsNothing);
  });

  testWidgets('the Explorer button asks the panel and follows its answer', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    final explorer = PhoneExplorerLink();
    addTearDown(explorer.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(_Calls(), explorer: explorer),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('phone-game-explorer')));
    await tester.pumpAndSettle();
    expect(explorer.requests, 1);
    explorer.report(true);
    await tester.pump();
    expect(
      tester.getSemantics(find.byKey(const ValueKey('phone-game-explorer'))),
      matchesSemantics(
        label: 'Hide Explorer',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('the title drops the round games and closes on a new game', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    var gameId = 'g1';
    late StateSetter setGame;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setGame = setState;
            return PhoneGameLayout(
              gameId: gameId,
              chrome: _chrome(_Calls()),
              board: _FakeBoard('Position of $gameId'),
              analysis: const SizedBox.expand(),
              games: const Center(child: Text('Event games')),
            );
          },
        ),
      ),
    );
    expect(find.text('Event games'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    expect(find.text('Event games').hitTestable(), findsOneWidget);

    // Tapping outside closes it.
    await tester.tapAt(
      tester.getBottomLeft(find.byKey(const ValueKey('phone-game-games'))) +
          const Offset(20, 20),
    );
    await tester.pumpAndSettle();
    expect(find.text('Event games').hitTestable(), findsNothing);

    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    setGame(() => gameId = 'g2');
    await tester.pumpAndSettle();
    expect(find.text('Event games').hitTestable(), findsNothing);
    expect(find.text('Position of g2').hitTestable(), findsOneWidget);
  });

  test('a released drag moves on when far or fast, not when carried back', () {
    // Past a third of the board, or flung onward.
    expect(
      phoneGameSwipeCommits(offset: -140, velocity: 0, width: 390),
      isTrue,
    );
    expect(
      phoneGameSwipeCommits(offset: -30, velocity: -900, width: 390),
      isTrue,
    );
    // A nudge, or a drag flung back the way it came, stays.
    expect(
      phoneGameSwipeCommits(offset: -60, velocity: 0, width: 390),
      isFalse,
    );
    expect(
      phoneGameSwipeCommits(offset: -200, velocity: 900, width: 390),
      isFalse,
    );
    expect(
      phoneGameSwipeCommits(offset: 0, velocity: -900, width: 390),
      isFalse,
    );
  });

  testWidgets('the notation keeping its move in view never scrolls the '
      'board away', (tester) async {
    // Too short for one screen: the game scrolls as a page.
    await _viewport(tester, const Size(320, 480));
    final calls = _Calls();
    final move = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(calls),
          board: const _FakeBoard('Position'),
          analysis: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(
                    key: i == 39 ? move : null,
                    height: 30,
                    child: Text('Row $i'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final page =
        tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(const ValueKey('phone-game-scroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
    expect(page.maxScrollExtent, greaterThan(0));
    await Scrollable.ensureVisible(move.currentContext!);
    await tester.pumpAndSettle();
    // The moves scrolled; the page (and the board) did not.
    expect(page.pixels, 0);
    expect(find.text('Row 0').hitTestable(), findsNothing);
    // The reader can still scroll the page.
    await tester.drag(
      find.byKey(const ValueKey('phone-game-scroll')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(page.pixels, greaterThan(0));
  });

  group('board swipe', () {
    late _Calls calls;
    late String gameId;
    late List<int> peeks;

    Future<void> pumpSwipe(
      WidgetTester tester, {
      bool previous = true,
      bool next = true,
      Future<void> Function()? load,
      Size size = const Size(390, 664),
    }) async {
      await _viewport(tester, size);
      calls = _Calls();
      gameId = 'g1';
      peeks = [];
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              void open(String name, String id) {
                calls(name);
                setState(() => gameId = id);
              }

              return PhoneGameLayout(
                gameId: gameId,
                chrome: PhoneGameChrome(
                  title: 'Carlsen vs Nakamura',
                  onBack: () => calls('back'),
                  onMore: (_) {},
                  canGoBack: true,
                  canGoForward: true,
                  onPrevious: () {},
                  onNext: () => calls('next move'),
                  onFirst: () {},
                  onLast: () {},
                  onFlip: () {},
                  engineOn: true,
                  onToggleEngine: () {},
                  onPreviousGame: () => open('previous game', '$gameId-p'),
                  onNextGame:
                      load ??
                      () async {
                        await Future<void>.delayed(
                          const Duration(milliseconds: 50),
                        );
                        open('next game', '$gameId-n');
                      },
                  peekGame: (direction) {
                    peeks.add(direction);
                    if (direction < 0 && !previous) return null;
                    if (direction > 0 && !next) return null;
                    return PhoneGamePeek(
                      preview: Center(
                        child: Text(direction > 0 ? 'Next preview' : 'Prev'),
                      ),
                    );
                  },
                ),
                board: _FakeBoard('Position of $gameId'),
                analysis: const SizedBox.expand(),
              );
            },
          ),
        ),
      );
    }

    Finder board() => find.byKey(const ValueKey('fake-board'));
    double boardShift(WidgetTester tester) => tester.getTopLeft(board()).dx;

    testWidgets('the board follows the finger with the next game beside it', (
      tester,
    ) async {
      await pumpSwipe(tester);
      final gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-90, 0));
      await tester.pump();
      // Under the finger, with the next game sliding in from the right.
      expect(boardShift(tester), closeTo(-120, 1));
      expect(find.text('Next preview'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('phone-game-peek-1'))).dx,
        closeTo(390 - 120, 1),
      );
      expect(calls.log, isEmpty);
      // Let go far enough: it carries on, then the next game opens in place.
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      // The preview holds the screen while the step loads the game.
      expect(boardShift(tester), closeTo(-390, 1));
      expect(find.text('Next preview'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(calls.log, ['next game']);
      expect(find.text('Position of g1-n'), findsOneWidget);
      expect(boardShift(tester), 0);
      expect(find.text('Next preview'), findsNothing);
      // Only the directions the finger went were looked up.
      expect(peeks, [1]);
    });

    for (final size in [const Size(390, 664), const Size(740, 360)]) {
      testWidgets('Back stays usable while the next game loads at $size', (
        tester,
      ) async {
        final delayed = Completer<void>();
        await pumpSwipe(tester, size: size, load: () => delayed.future);
        await tester.fling(board(), const Offset(-270, 0), 1300);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        expect(find.text('Opening game…'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('phone-game-next')).hitTestable(),
          findsNothing,
        );
        final back =
            find.byKey(const ValueKey('phone-game-back')).hitTestable();
        expect(back, findsOneWidget);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(calls.log, ['back']);
        // Rejection should return to the original game. A tap on Back
        // must never be interpreted as a swipe or a move.
        delayed.completeError(StateError('game unavailable'));
        await tester.pumpAndSettle();
        expect(boardShift(tester), 0);
        expect(find.text('Position of g1'), findsOneWidget);
        expect(find.text('Opening game…'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'finishing a swipe after leaving the board does not reopen it',
      (tester) async {
        final delayed = Completer<void>();
        await pumpSwipe(tester, load: () => delayed.future);
        await tester.fling(board(), const Offset(-220, 0), 1350);
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        delayed.complete();
        await tester.pumpAndSettle();
        expect(find.byType(PhoneGameLayout), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a short drag, or one carried back, settles in place', (
      tester,
    ) async {
      await pumpSwipe(tester);
      var gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(boardShift(tester), 0);

      // Reversal: out to the left, then back past the start to the right.
      gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-170, 0));
      await tester.pump();
      expect(find.text('Next preview'), findsOneWidget);
      await gesture.moveBy(const Offset(230, 0));
      await tester.pump();
      // The previous game is the one beside it now.
      expect(find.text('Prev'), findsOneWidget);
      expect(find.text('Next preview'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls.log, isEmpty);
      expect(boardShift(tester), 0);
    });

    testWidgets('a fling moves on even from a short drag', (tester) async {
      await pumpSwipe(tester);
      await tester.fling(board(), const Offset(80, 0), 1200);
      await tester.pumpAndSettle();
      expect(calls.log, ['previous game']);
      expect(find.text('Position of g1-p'), findsOneWidget);
    });

    testWidgets('with no game that way the board only gives a little', (
      tester,
    ) async {
      await pumpSwipe(tester, next: false);
      final gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(boardShift(tester), greaterThanOrEqualTo(-40));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls.log, isEmpty);
      expect(boardShift(tester), 0);
    });

    testWidgets('a cancelled long drag restores the same board', (
      tester,
    ) async {
      await pumpSwipe(tester);
      final gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-120, 0));
      await tester.pump();
      expect(boardShift(tester), lessThan(-117));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(boardShift(tester), 0);
      expect(calls.log, isEmpty);
    });

    testWidgets('the browser keeps its edge swipes and pinches', (
      tester,
    ) async {
      await pumpSwipe(tester);
      // From the screen's edge: the browser's back gesture, not a game swipe.
      final y = tester.getCenter(board()).dy;
      var gesture = await tester.startGesture(Offset(380, y));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(boardShift(tester), 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(calls.log, isEmpty);

      // A second finger turns a swipe into a pinch: the board goes back.
      gesture = await tester.startGesture(tester.getCenter(board()));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-120, 0));
      await tester.pump();
      expect(boardShift(tester), lessThan(-100));
      final second = await tester.startGesture(
        tester.getCenter(board()) + const Offset(0, 60),
        pointer: 7,
      );
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pumpAndSettle();
      await gesture.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(calls.log, isEmpty);
      expect(boardShift(tester), 0);

      // Vertical drags stay with the page.
      await tester.drag(board(), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(calls.log, isEmpty);
    });
  });

  testWidgets('no swipe without a games list', (tester) async {
    await _viewport(tester, const Size(390, 664));
    final calls = _Calls();
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(calls, games: false),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('phone-game-swipe')), findsNothing);
    expect(find.byKey(const ValueKey('phone-game-title')), findsNothing);
  });

  testWidgets('a stream plays above the board from the bottom bar', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    late ValueChanged<bool> reportAvailability;
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(_Calls()),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
          buildVideo: (isSelected, onClose, onAvailabilityChanged) {
            selected = isSelected;
            reportAvailability = onAvailabilityChanged;
            return SizedBox(
              height: 120,
              child: GestureDetector(
                onTap: onClose,
                child: const Text('Close video'),
              ),
            );
          },
        ),
      ),
    );
    expect(find.byKey(const ValueKey('phone-game-flip')), findsOneWidget);
    expect(find.text('Close video').hitTestable(), findsNothing);
    reportAvailability(true);
    await tester.pump();
    // The camera takes the flip button's place; flip stays in the menu.
    expect(find.byKey(const ValueKey('phone-game-flip')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('phone-game-video-toggle')));
    await tester.pump();
    expect(selected, isTrue);
    expect(find.text('Close video').hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Close video')).dy,
      lessThan(tester.getTopLeft(find.text('Position')).dy),
    );
    await tester.tap(find.text('Close video'));
    await tester.pumpAndSettle();
    expect(selected, isFalse);
    expect(find.text('Close video').hitTestable(), findsNothing);
  });

  testWidgets('phone bottom bar shows add-video when no stream exists and opens video on watchTrigger', (
    tester,
  ) async {
    await _viewport(tester, const Size(390, 664));
    final calls = _Calls();
    final watchTrigger = ValueNotifier<int>(0);
    addTearDown(watchTrigger.dispose);
    late ValueChanged<bool> reportAvailability;
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(calls, onAddVideo: () => calls('add video')),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
          watchTrigger: watchTrigger,
          buildVideo: (isSelected, onClose, onAvailabilityChanged) {
            selected = isSelected;
            reportAvailability = onAvailabilityChanged;
            return const SizedBox(height: 120, child: Text('Added video'));
          },
        ),
      ),
    );
    expect(find.byKey(const ValueKey('phone-game-add-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-game-flip')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('phone-game-add-video')));
    await tester.pump();
    expect(calls.log, ['add video']);

    reportAvailability(true);
    watchTrigger.value++;
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(find.byKey(const ValueKey('phone-game-video-toggle')), findsOneWidget);
    expect(find.text('Added video').hitTestable(), findsOneWidget);
  });

  testWidgets('the games panel over a playing stream takes touch swipes and '
      'taps', (tester) async {
    await _viewport(tester, const Size(390, 664));
    final calls = _Calls();
    final covered = <bool>[];
    final picked = <String>[];
    late ValueChanged<bool> reportAvailability;
    final games = [
      for (var i = 1; i <= 8; i++)
        TournamentGameSummary(
          id: 'g$i',
          name: 'Game $i',
          whitePlayer: 'White $i',
          blackPlayer: 'Black $i',
          roundLabel: 'Round 9',
          boardNumber: i,
          hasPgn: true,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          gameId: 'g1',
          chrome: _chrome(calls),
          board: const _FakeBoard('Position'),
          analysis: const SizedBox.expand(),
          games: PhoneGamePicker(
            games: games,
            selectedId: 'g1',
            rounds: const [(start: 0, title: 'Round 9')],
            title: 'Round 9',
            onSelect: (game) => picked.add(game.id),
            board:
                (game, side, selected) => SizedBox.square(
                  dimension: side,
                  child: ColoredBox(
                    color: Colors.grey,
                    child: Center(child: Text(game.name)),
                  ),
                ),
          ),
          buildVideo: (selected, onClose, onAvailabilityChanged) {
            reportAvailability = onAvailabilityChanged;
            return Builder(
              builder: (context) {
                covered.add(BroadcastVideoFrameCover.coveredOf(context));
                return const SizedBox(height: 220, child: Text('Stream'));
              },
            );
          },
        ),
      ),
    );
    reportAvailability(true);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('phone-game-video-toggle')));
    await tester.pump();
    expect(find.text('Stream').hitTestable(), findsOneWidget);
    expect(covered.last, isFalse);

    // The panel drops over the stream: the browser's player frame must let
    // the panel's pointers through.
    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    expect(covered.last, isTrue);

    final strip = find.byKey(const ValueKey('phone-round-boards'));
    ScrollPosition position() =>
        tester
            .state<ScrollableState>(
              find.descendant(of: strip, matching: find.byType(Scrollable)),
            )
            .position;
    expect(position().pixels, 0);

    // A finger swipe scrolls the strip, with momentum, and never swipes the
    // game underneath.
    final finger = await tester.startGesture(
      tester.getCenter(strip),
      kind: PointerDeviceKind.touch,
    );
    for (var i = 1; i <= 10; i++) {
      await finger.moveBy(
        const Offset(-20, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up(timeStamp: const Duration(milliseconds: 176));
    await tester.pump();
    final released = position().pixels;
    expect(released, greaterThan(150));
    await tester.pumpAndSettle();
    expect(position().pixels, greaterThan(released));
    expect(calls.log, isNot(contains('next game')));
    expect(calls.log, isNot(contains('previous game')));

    // A vertical drag started on the strip leaves it where it is.
    final settled = position().pixels;
    await tester.drag(
      strip,
      const Offset(0, -80),
      kind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    expect(position().pixels, settled);

    // A tap on a board that scrolled into view opens it.
    final shown = games.lastWhere(
      (game) =>
          find
              .byKey(ValueKey('phone-pick-${game.id}'))
              .hitTestable()
              .evaluate()
              .isNotEmpty,
    );
    expect(shown.id, isNot('g1'));
    await tester.tap(find.byKey(ValueKey('phone-pick-${shown.id}')));
    await tester.pump();
    expect(picked, [shown.id]);

    // The arrows still step through the round.
    final heading = find.byKey(const ValueKey('phone-picker-heading'));
    final before = tester.widget<Text>(heading).data;
    await tester.tap(find.bySemanticsLabel('Previous board'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(heading).data, isNot(before));

    // Closed, the stream takes its own pointers again.
    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    expect(covered.last, isFalse);
  });

  testWidgets('a short landscape phone puts the moves beside the board', (
    tester,
  ) async {
    await _viewport(tester, const Size(740, 360));
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneGameLayout(
          chrome: _chrome(_Calls()),
          board: const Center(child: Text('Position')),
          analysis: const Center(child: Text('Move notation')),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('Move notation')).dx,
      greaterThan(tester.getTopRight(find.text('Position')).dx),
    );
    expect(find.byKey(const ValueKey('phone-game-next')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
