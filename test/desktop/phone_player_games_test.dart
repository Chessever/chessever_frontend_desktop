import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/widgets/default_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('both players, result and event fit in a narrow phone row', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final opened = <String>[];
    final actions = <String>[];
    await tester.pumpWidget(
      _list(
        controller,
        games: [_game(0)],
        onOpen: opened.add,
        onContext: actions.add,
      ),
    );
    await tester.pump();

    final names = find.byType(DesktopCompactPlayerNameText);
    expect(names, findsNWidgets(2));
    expect(find.byType(FederationFlag), findsNWidgets(2));
    expect(find.text('GM'), findsNWidgets(2));
    expect(find.text('2810'), findsOneWidget);
    expect(find.text('2772'), findsOneWidget);
    expect(find.text('Invitational'), findsOneWidget);
    expect(find.textContaining('2026-12-10'), findsOneWidget);
    expect(find.textContaining('B90'), findsOneWidget);
    expect(find.text('1–0'), findsOneWidget);
    final score = tester.getCenter(find.text('1–0'));
    expect(score.dx, closeTo(160, 1));
    expect(tester.getRect(names.first).right, lessThan(score.dx));
    expect(tester.getRect(names.last).left, greaterThan(score.dx));
    expect(tester.takeException(), isNull);

    await tester.longPress(find.text('Invitational'));
    await tester.pump();
    expect(actions, ['game-0']);
    expect(opened, isEmpty);
    await tester.tap(find.text('1–0'));
    await tester.pump();
    expect(opened, ['game-0']);
  });

  testWidgets(
    'selection stays distinct from opening even at large text sizes',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final selected = <String>[];
      await tester.pumpWidget(
        _list(
          controller,
          textScale: 1.7,
          games: [
            _game(0).copyWith(gameStatus: GameStatus.draw),
            _game(1).copyWith(gameStatus: GameStatus.blackWins),
          ],
          onSelect: selected.add,
        ),
      );
      await tester.pump();
      expect(find.text('½–½'), findsOneWidget);
      expect(find.text('0–1'), findsOneWidget);
      await tester.tap(find.text('0–1'));
      await tester.pump();
      expect(selected, ['game-1']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(selected, ['game-1', 'game-0']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('uses awarded points and distinguishes live and upcoming games', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final played = _game(0);
    await tester.pumpWidget(
      _list(
        controller,
        games: [
          played.copyWith(
            whitePlayer: played.whitePlayer.copyWith(customPoints: 3),
          ),
          _game(1).copyWith(gameStatus: GameStatus.ongoing, lastMove: 'e2e4'),
          _game(2).copyWith(gameStatus: GameStatus.ongoing),
          _game(3).copyWith(isDoubleForfeit: true),
        ],
      ),
    );
    await tester.pump();
    for (final score in ['3–0', 'Live', 'VS', '0–0']) {
      expect(find.text(score), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('restores list position on return and keeps the paging footer', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final bucket = PageStorageBucket();
    Widget page(List<GamesTourModel> games) =>
        PageStorage(bucket: bucket, child: _list(controller, games: games));
    final games = List.generate(32, _game);
    await tester.pumpWidget(page(games));
    await tester.pump();
    controller.jumpTo(650);
    await tester.pump();
    await tester.pumpWidget(page(const []));
    expect(controller.hasClients, isFalse);
    await tester.pumpWidget(page(games));
    await tester.pump();
    expect(controller.offset, 650);
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('Load more'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _list(
  ScrollController controller, {
  required List<GamesTourModel> games,
  double textScale = 1,
  ValueChanged<String>? onOpen,
  ValueChanged<String>? onSelect,
  ValueChanged<String>? onContext,
}) => ProviderScope(
  child: WidgetsApp(
    color: const Color(0xff000000),
    builder:
        (context, _) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              height: 440,
              child:
                  games.isEmpty
                      ? const SizedBox.shrink()
                      : DefaultGamesTable(
                        phoneMatchups: true,
                        games: games,
                        controller: controller,
                        routeGamesContinuation:
                            const BoardTabGamesContinuation.playerProfile(
                              'player',
                            ),
                        onOpenGame: (game, {required bool inNewTab}) {
                          expect(inNewTab, isFalse);
                          if (onOpen == null) fail('Unexpected game open');
                          onOpen(game.gameId);
                        },
                        onContext:
                            ({required globalPos, required game}) async =>
                                onContext?.call(game.gameId),
                        selectionMode: onSelect != null,
                        selectedIds: const {'game-0'},
                        onToggleSelection: onSelect,
                        footer: const Text('Load more'),
                      ),
            ),
          ),
        ),
  ),
);

GamesTourModel _game(int index) => GamesTourModel(
  gameId: 'game-$index',
  source: GameSource.twic,
  whitePlayer: PlayerCard(
    name: 'Carlsen, Magnus',
    federation: 'NOR',
    title: 'GM',
    rating: 2810,
    countryCode: 'NO',
    team: null,
  ),
  blackPlayer: PlayerCard(
    name: 'Sindarov, Javokhir',
    federation: 'UZB',
    title: 'GM',
    rating: 2772,
    countryCode: 'UZ',
    team: null,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'round-$index',
  tourId: 'tournament',
  eventName: 'Invitational',
  gameDay: DateTime(2026, 12, 10),
  eco: 'B90',
);
