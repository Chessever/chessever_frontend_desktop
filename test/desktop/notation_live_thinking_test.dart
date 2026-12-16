import 'dart:async';

import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _id = 'live-thinking';
const _firstPair = '1. e4 {[%emt 0:00:06]} e5 {[%emt 0:00:07]}';
final _start = DateTime.utc(2026, 12, 15, 15);

ChessGame _live(String moves) {
  final game = ChessGame.fromPgn(_id, '$moves *');
  return game.copyWith(
    metadata: {...game.metadata, ChessGame.metadataIsLiveKey: true},
  );
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'ARG',
  title: 'GM',
  rating: 2500,
  countryCode: 'ARG',
  team: null,
);

GamesTourModel _snapshot(ChessGame game) => GamesTourModel(
  gameId: _id,
  roundId: '3',
  tourId: 'broadcast',
  whitePlayer: _player('Oro'),
  blackPlayer: _player('Schnaider'),
  whiteTimeDisplay: '10:00',
  blackTimeDisplay: '09:57',
  whiteClockCentiseconds: 60000,
  blackClockCentiseconds: 59700,
  whiteClockSeconds: 600,
  blackClockSeconds: 597,
  gameStatus: GameStatus.ongoing,
  lastMove: game.mainline.last.uci,
  fen: game.mainline.last.fen,
  lastMoveTime: _start,
);

void main() {
  testWidgets(
    'a pending row stays visible when the live board opens mid-turn',
    (tester) async {
      final game = _live(
        '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7 '
        '6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8',
      );
      final scroll = ScrollController();
      final ticks = StreamController<DateTime>.broadcast();
      addTearDown(scroll.dispose);
      addTearDown(ticks.close);
      final source = _snapshot(game);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dateTimeProvider.overrideWith((_) => ticks.stream)],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 350,
                height: 196,
                child: NotationLadderView(
                  game: game,
                  activePointer: [game.mainline.length - 1],
                  liveGameId: _id,
                  liveSourceGame: source,
                  scrollController: scroll,
                  showHeader: false,
                  onJump: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The board starts centering the last real move before the clock loads.
      unawaited(
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        ),
      );
      await tester.pump();
      ticks.add(_start.add(const Duration(seconds: 42)));
      await tester.pump();
      await tester.pumpAndSettle();
      final timer = find.byKey(const Key('notation-live-thinking'));
      expect(
        tester.getBottomLeft(timer).dy,
        lessThanOrEqualTo(
          tester.getBottomLeft(find.byType(NotationLadderView)).dy,
        ),
      );
      scroll.jumpTo(0);
      ticks.add(_start.add(const Duration(seconds: 43)));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final mode in NotationLayoutMode.values) {
    testWidgets(
      '${mode.name} shows thinking only in the pending live half-move',
      (tester) async {
        var game = _live(_firstPair);
        final layout = ValueNotifier(mode);
        final order = ValueNotifier(<List<int>>[]);
        final time = StreamController<DateTime>.broadcast();
        final pointer = ValueNotifier(1);
        addTearDown(layout.dispose);
        addTearDown(order.dispose);
        addTearDown(time.close);
        addTearDown(pointer.dispose);

        final provider = baseGameProvider(_id);
        final initial = _snapshot(game);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              provider.overrideWith((_) => initial),
              dateTimeProvider.overrideWith((_) => time.stream),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 470,
                  child: ValueListenableBuilder(
                    valueListenable: pointer,
                    builder:
                        (_, index, _) => NotationLadderView(
                          game: game,
                          activePointer: [index],
                          liveGameId: _id,
                          onJump: (p) => pointer.value = p.single,
                          layoutModeController: layout,
                          visibleMoveOrderController: order,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
        final view = find.byType(NotationLadderView);
        final container = ProviderScope.containerOf(
          tester.element(view),
          listen: false,
        );
        final indicator = find.byKey(const Key('notation-live-thinking'));
        final thinking = find.descendant(
          of: indicator,
          matching: find.text('Thinking…'),
        );

        Future<void> tick(int seconds) async {
          time.add(_start.add(Duration(seconds: seconds)));
          await tester.pump();
          await tester.pump();
        }

        // Vertical navigation uses visual lines, not every move. Capture
        // those anchors on the same position before the timer is revealed.
        late List<List<int>> orderBeforeTimer;
        void expectTimer(String text) {
          expect(thinking, findsOneWidget);
          expect(
            find.descendant(of: indicator, matching: find.text(text)),
            findsOneWidget,
          );
          expect(find.text('6s'), findsOneWidget);
          expect(find.text('7s'), findsOneWidget);
          expect(order.value, orderBeforeTimer);
          final white = game.mainline.length.isEven;
          final last = tester.getRect(find.text(white ? '7s' : '8s'));
          final pending = tester.getCenter(thinking);
          if (mode == NotationLayoutMode.inline) {
            // In a narrow paragraph the pending move can wrap to the next line.
            expect(pending.dy > last.bottom || pending.dx > last.right, isTrue);
          } else {
            expect(pending.dx < tester.getCenter(view).dx, white);
            expect(
              pending.dy,
              white ? greaterThan(last.bottom) : closeTo(last.center.dy, 4),
            );
          }
        }

        await tick(9);
        expect(indicator, findsNothing);
        orderBeforeTimer = [...order.value];
        expect(orderBeforeTimer, contains(equals([1])));
        await tick(10);
        expectTimer('10s');
        final whiteSlot = tester.getCenter(indicator);
        pointer.value = 0;
        await tester.pump();
        expect(thinking, findsOneWidget);
        await tick(204);
        expect(
          find.descendant(of: indicator, matching: find.text('3m 24s')),
          findsOneWidget,
        );
        expect(tester.getCenter(indicator).dy, whiteSlot.dy);
        expect(pointer.value, 0);
        pointer.value = 1;
        await tester.pump();
        expectTimer('3m 24s');

        // White moves. The old elapsed time must not become Black's time.
        const next = '$_firstPair 2. Nf3 {[%emt 0:00:08]}';
        game = _live(next);
        final blackTurn = initial.copyWith(
          pgn: '$next *',
          lastMove: game.mainline.last.uci,
          fen: game.mainline.last.fen,
          whiteClockSeconds: 396,
          whiteClockCentiseconds: 39600,
          whiteTimeDisplay: '06:36',
          lastMoveTime: _start.add(const Duration(seconds: 204)),
        );
        container.read(provider.notifier).state = blackTurn;
        pointer.value = 2;
        await tick(205);
        expect(indicator, findsNothing);
        orderBeforeTimer = [...order.value];
        expect(orderBeforeTimer, contains(equals([2])));
        await tick(214);
        expectTimer('10s');

        // A corrected timestamp must restart the timer on the same position.
        container.read(provider.notifier).state = blackTurn.copyWith(
          lastMoveTime: _start.add(const Duration(seconds: 214)),
        );
        await tick(215);
        expect(indicator, findsNothing);
        pointer.value = 0;
        await tester.pump();
        orderBeforeTimer = [...order.value];
        await tick(224);
        expectTimer('10s');
        expect(pointer.value, 0);

        for (final invalid in [
          blackTurn.copyWith(clearLastMoveTime: true),
          blackTurn.copyWith(gameDay: blackTurn.lastMoveTime),
          blackTurn.copyWith(
            lastMoveTime: _start.add(const Duration(hours: 1)),
          ),
          blackTurn.copyWith(blackClockSeconds: 20),
          blackTurn.copyWith(clearBlackClockSeconds: true),
          initial, // An out-of-order snapshot from the preceding turn.
        ]) {
          container.read(provider.notifier).state = invalid;
          await tester.pump();
          expect(indicator, findsNothing);
        }
        container.read(provider.notifier).state = blackTurn.copyWith(
          lastMoveTime: _start.subtract(const Duration(hours: 3)),
        );
        await tester.pump();
        expect(indicator, findsNothing);
        container.read(provider.notifier).state = blackTurn.copyWith(
          gameStatus: GameStatus.whiteWins,
        );
        await tester.pump();
        expect(indicator, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }
}
