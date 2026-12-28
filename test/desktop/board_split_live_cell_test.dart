import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/shell/side_boards.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_split_view.dart';
import 'package:chessever/desktop/state/board_tab_fen.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/drag_escape.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/game_drag_source.dart';
import 'package:chessever/desktop/widgets/game_tab_drag_payload.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show liveGameMenuOffersSave;
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/utils/audio_player_service.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _livePgn =
    '[Event "Total Chess"]\n'
    '[White "Niemann, Hans Moke"]\n'
    '[Black "Nepomniachtchi, Ian"]\n'
    '[Result "*"]\n\n'
    '1. Nf3 d5 2. e3 *';
const _liveFen =
    'rnbqkbnr/ppp1pppp/8/3p4/8/4PN2/PPPP1PPP/RNBQKB1R w KQkq - 0 3';

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'USA',
  title: 'GM',
  rating: 2700,
  countryCode: 'USA',
  team: null,
);

GamesTourModel _preStartGame() => GamesTourModel(
  gameId: 'live-seed',
  source: GameSource.supabase,
  whitePlayer: _player('Niemann, Hans Moke'),
  blackPlayer: _player('Nepomniachtchi, Ian'),
  whiteTimeDisplay: '03:02',
  blackTimeDisplay: '03:02',
  whiteClockCentiseconds: 18200,
  blackClockCentiseconds: 18200,
  whiteClockSeconds: 182,
  blackClockSeconds: 182,
  gameStatus: GameStatus.ongoing,
  roundId: 'round-8',
  tourId: 'total-chess',
  fen: _startFen,
);

LiveGameUpdate _liveUpdate() => LiveGameUpdate(
  gameId: 'live-seed',
  pgn: _livePgn,
  fen: _liveFen,
  lastMove: 'e2e3',
  lastMoveTime: DateTime.now().toUtc().toIso8601String(),
  lastClockWhite: 176,
  lastClockBlack: 179,
  status: 'live',
  players: [
    {
      'name': 'Niemann, Hans Moke',
      'fed': 'USA',
      'rating': 2700,
      'clock': 17600,
    },
    {
      'name': 'Nepomniachtchi, Ian',
      'fed': 'RUS',
      'rating': 2765,
      'clock': 17900,
    },
  ],
  isFullRow: true,
);

class _PollRepository extends GameStreamRepository {
  _PollRepository(this.update);

  final LiveGameUpdate? update;
  int reads = 0;

  @override
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async => {
    for (final id in gameIds) id: const LiveGameState(lastMove: 'news'),
  };

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    reads++;
    return update;
  }
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(showEvaluationBar: false);
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false);
}

class _Shortcuts extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async =>
      BoardShortcutMap(defaultBoardShortcuts());
}

class _IdleGames extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _IdleGames() : super(const AsyncValue.loading());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  void setDesktopPollingConsumer({
    required String consumerId,
    required bool active,
  }) {}

  @override
  void removeDesktopPollingConsumer(String consumerId) {}
}

class _Subscription extends SubscriptionNotifier {
  _Subscription(super.state) : super.stub();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'LOCAL-FIXTURE-KEY',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    directory = await Directory(
      Platform.environment['CHESSEVER_TEST_TMP'] ?? Directory.systemTemp.path,
    ).createTemp('board-split-live-cell-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    await AppDatabase.instance.database;
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await Supabase.instance.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  // A split cell that is on screen but not focused must keep its live game
  // moving; a background tab must not spend reads on a board nobody sees.
  Future<
    ({_PollRepository repository, ProviderContainer container, String tabId})
  >
  pumpLiveCell(
    WidgetTester tester, {
    required bool inSplit,
    bool main = false,
    bool offstage = false,
    Stream<LiveStreamArrival<LiveGameUpdate?>> arrivals = const Stream.empty(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final repository = _PollRepository(inSplit ? _liveUpdate() : null);
    final game = _preStartGame();
    final tabs = DesktopTabsNotifier();
    final focused = tabs.open(TabKind.board, reuseExisting: false);
    final live = tabs.open(TabKind.board, reuseExisting: false, focus: false);
    final container = ProviderContainer(
      overrides: [
        desktopTabsProvider.overrideWith((ref) => tabs),
        desktopPastEventAccessEnabledProvider.overrideWithValue(false),
        desktopBoardMembershipRecheckEnabledProvider.overrideWithValue(false),
        desktopEntitlementProvider.overrideWithValue(
          DesktopEntitlementSnapshot.guest,
        ),
        // Splitting the workspace is Premium.
        subscriptionProvider.overrideWith(
          (_) => _Subscription(SubscriptionState(isSubscribed: true)),
        ),
        boardTabGameArgsByTabIdProvider.overrideWith(
          (ref) => <String, BoardTabGameArgs>{
            live: BoardTabGameArgs(
              gameId: game.gameId,
              pgn: '',
              label: 'Niemann vs Nepomniachtchi',
              whiteName: game.whitePlayer.name,
              blackName: game.blackPlayer.name,
              fenSeed: _startFen,
              sourceGame: game,
              eventGames: [TournamentGameSummary.fromGamesTourModel(game)],
              gameListSelectedId: game.gameId,
            ),
          },
        ),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        keyboardShortcutsProvider.overrideWith(_Shortcuts.new),
        gameStreamRepositoryProvider.overrideWithValue(repository),
        dateTimeProvider.overrideWith(
          (ref) => Stream<DateTime>.value(DateTime.now()),
        ),
        gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
        liveGameUpdateArrivalStreamProvider.overrideWith((ref, id) => arrivals),
        gameUpdatesBatchStreamProvider.overrideWith(
          (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
        ),
      ],
    );
    addTearDown(container.dispose);
    if (main) {
      tabs.activate(live);
      container.read(boardAnalysisPreferencesProvider.notifier).setPaused(true);
      container
          .read(boardSplitProvider.notifier)
          .watch(targetTabId: live, incomingTabId: focused);
    } else if (inSplit) {
      container
          .read(boardSplitProvider.notifier)
          .watch(targetTabId: focused, incomingTabId: live);
    } else {
      tabs.activate(live);
      container.read(boardAnalysisPreferencesProvider.notifier).setPaused(true);
    }
    expect(
      container.read(desktopTabsProvider).activeId,
      inSplit && !main ? focused : live,
    );

    Widget pane = BoardPane(tabId: live);
    if (offstage) {
      pane = TickerMode(enabled: false, child: Offstage(child: pane));
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: pane)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    if (!main && !offstage) {
      expect(find.text('No move played yet.'), findsOneWidget);
    }
    return (repository: repository, container: container, tabId: live);
  }

  Future<void> closeBoard(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // A closed board's channels would retry for ever without a server.
    unawaited(Supabase.instance.client.removeAllChannels());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('an unfocused split cell keeps its live game moving', (
    tester,
  ) async {
    final pumped = await pumpLiveCell(tester, inSplit: true);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(pumped.repository.reads, greaterThan(0));
    expect(find.text('No move played yet.'), findsNothing);
    expect(find.text('02:56'), findsWidgets);
    await closeBoard(tester);
  });

  // The card knows only the plain game, not the analysis on its board.
  test('a card beside the active board does not offer Save', () {
    final game = _preStartGame().copyWith(
      pgn: _livePgn,
      gameStatus: GameStatus.draw,
    );
    expect(liveGameMenuOffersSave(game, besideActiveBoard: false), isTrue);
    expect(liveGameMenuOffersSave(game, besideActiveBoard: true), isFalse);
  });

  // Folded, the list still carries the board on to the next round and game.
  test('the boards share what a pulled stream leaves, all the same size', () {
    const players = [Size(200, 200), Size(400, 300)];
    for (final area in const [
      Size(390, 700),
      Size(650, 802),
      Size(686, 896),
      Size(950, 982),
      Size(1300, 480),
    ]) {
      for (final least in players) {
        for (final boards in const [1, 2, 4, 9]) {
          final own = packSideBoards(area, boards, video: least);
          final stream = SideStream.of(area, boards, own, least);
          if (stream == null) continue;
          for (var step = 0; step <= 10; step++) {
            final width =
                stream.narrowest +
                (stream.widest - stream.narrowest) * step / 10;
            final tiles = packSideBoards(
              area,
              boards,
              video: least,
              share: stream.shareOf(width),
            );
            final reason = '$area, $boards boards, stream $width: $tiles';
            final video = tiles.video!;
            expect(video.width, closeTo(width, .01), reason: reason);
            expect(
              video.height - sideVideoBarHeight,
              greaterThanOrEqualTo(least.height - .01),
              reason: reason,
            );
            final around = (Offset.zero & area).inflate(.01);
            expect(around.contains(video.topLeft), isTrue, reason: reason);
            expect(around.contains(video.bottomRight), isTrue, reason: reason);
            expect(tiles.boards, hasLength(boards));
            var whole = 0;
            final first = tiles.boards
                .map((board) => board.left)
                .reduce((a, b) => a < b ? a : b);
            for (final board in tiles.boards) {
              // Clean columns, also where a row stands beside the stream.
              final column = (board.left - first) / (board.width + 8);
              expect(
                column,
                closeTo(column.roundToDouble(), .001),
                reason: reason,
              );
              expect(board.width, closeTo(tiles.boards.first.width, .01));
              // Smaller than 200 only to keep all of them in sight.
              final scrolls = tiles.cards.size != area;
              expect(
                board.width,
                greaterThan(scrolls ? 199.9 : 159.9),
                reason: reason,
              );
              final seen = board
                  .shift(tiles.cards.topLeft)
                  .intersect(tiles.cards);
              if (seen.height > board.height - .01) whole++;
              if (seen.width <= 0 || seen.height <= 0) continue;
              expect(seen.deflate(.1).overlaps(video), isFalse, reason: reason);
            }
            expect(whole, greaterThan(0), reason: reason);
          }
        }
      }
    }
  });

  test('a size kept from a large window never breaks a low or narrow one', () {
    for (final least in const [Size(200, 200), Size(400, 300)]) {
      for (final share in const [.2, .5, 1.0]) {
        for (final boards in const [1, 4, 9]) {
          for (var height = 200.0; height <= 480; height += 7) {
            for (var width = 210.0; width <= 1300; width += 23) {
              final area = Size(width, height);
              final tiles = packSideBoards(
                area,
                boards,
                video: least,
                share: share,
              );
              expect(tiles.boards, hasLength(boards), reason: '$area');
              final video = tiles.video;
              if (video == null) continue;
              expect(video.right, lessThan(width + .01), reason: '$area');
              expect(video.bottom, lessThan(height + .01), reason: '$area');
              expect(
                tiles.boards.first.shift(tiles.cards.topLeft).overlaps(video),
                isFalse,
                reason: '$area, $boards boards, $share: $tiles',
              );
            }
          }
        }
      }
    }
  });

  test('the stream moves to any corner and the boards flow around it', () {
    for (final area in const [Size(650, 802), Size(686, 896), Size(950, 982)]) {
      for (final boards in const [1, 2, 4, 9]) {
        for (final share in const [null, .4, .7, 1.0]) {
          for (final place in const [
            Alignment.topLeft,
            Alignment.topRight,
            Alignment.bottomLeft,
            Alignment.bottomRight,
          ]) {
            final tiles = packSideBoards(
              area,
              boards,
              video: const Size(200, 200),
              share: share,
              place: place,
            );
            final reason = '$area, $boards boards, $share at $place: $tiles';
            final video = tiles.video!;
            final free = Offset(area.width, area.height) - video.bottomRight;
            expect(
              place.y < 0 ? video.top - free.dy : free.dy - video.top,
              lessThan(.01),
              reason: reason,
            );
            expect(tiles.boards, hasLength(boards));
            final first = tiles.boards
                .map((board) => board.left)
                .reduce((a, b) => a < b ? a : b);
            for (final board in tiles.boards) {
              final column = (board.left - first) / (board.width + 8);
              expect(
                column,
                closeTo(column.roundToDouble(), .001),
                reason: reason,
              );
              final seen = board
                  .shift(tiles.cards.topLeft)
                  .intersect(tiles.cards);
              if (seen.width <= 0 || seen.height <= 0) continue;
              expect(seen.deflate(.1).overlaps(video), isFalse, reason: reason);
            }
          }
        }
      }
    }
  });

  test('a dropped stream lands where it was let go, on the side it names', () {
    const least = Size(200, 200);
    for (final area in const [
      // 1920x950 with the games list closed; at 70% left and right were swapped.
      Size(1058, 852),
      Size(650, 802),
      Size(686, 896),
      Size(950, 982),
      Size(1300, 480),
    ]) {
      for (final boards in const [1, 2, 4, 9]) {
        for (final share in const [null, .2, .4, .55, .7, .85, 1.0]) {
          final own = packSideBoards(area, boards, video: least);
          Rect at(Alignment? place) =>
              packSideBoards(
                area,
                boards,
                video: least,
                share: share,
                place: place,
              ).video!;
          final reason = '$area, $boards boards, $share';
          for (final y in const [-1.0, 1.0]) {
            expect(
              at(Alignment(1, y)).left,
              greaterThan(at(Alignment(-1, y)).left - .01),
              reason: reason,
            );
            expect(
              at(Alignment(y, 1)).top,
              greaterThan(at(Alignment(y, -1)).top - .01),
              reason: reason,
            );
          }
          for (final kept in const [
            null,
            Alignment.topLeft,
            Alignment.topRight,
            Alignment.bottomLeft,
            Alignment.bottomRight,
          ]) {
            final stream = SideStream.of(area, boards, own, least, place: kept);
            if (stream == null) continue;
            final rect = at(kept);
            // A tiny drag changes nothing, not even what is remembered.
            for (final tiny in const [Offset(1, 0), Offset(-1, 1)]) {
              expect(
                stream.placeNear(rect.topLeft + tiny, rect.width),
                kept,
                reason: '$reason, $kept',
              );
            }
            // Let go on another place, it takes that one.
            for (final corner in const [
              Alignment.topLeft,
              Alignment.topRight,
              Alignment.bottomLeft,
              Alignment.bottomRight,
            ]) {
              final there = at(corner);
              final place = stream.placeNear(there.topLeft, there.width);
              expect(
                (at(place).topLeft - there.topLeft).distance,
                lessThan(.6),
                reason: '$reason, $kept to $corner',
              );
            }
            // A pull keeps its edge, and what it keeps gives the same place.
            final taken = stream.heldAt(rect.width);
            final corner = taken.cornerAt(rect.width);
            for (
              var width = stream.narrowest;
              width <= stream.widest;
              width += 23
            ) {
              expect(taken.cornerAt(width), corner);
              final again =
                  SideStream.of(
                    area,
                    boards,
                    own,
                    least,
                    place: taken.placeAt(width),
                  )!;
              expect(
                (again.rectAt(width).topLeft - taken.rectAt(width).topLeft)
                    .distance,
                lessThan(.02),
                reason: '$reason, $kept pulled to $width',
              );
            }
          }
        }
      }
    }
  });

  test('a card takes another place; the main board and its tab stay', () {
    final notifier = BoardSplitNotifier();
    addTearDown(notifier.dispose);
    for (final id in ['a', 'b', 'c', 'd']) {
      notifier.watch(targetTabId: 'main', incomingTabId: id);
    }
    List<String> order() => notifier.current.groupOf('main')!.tabIds;
    notifier.move('a', 2);
    expect(order(), ['main', 'b', 'c', 'a', 'd']);
    notifier.move('d', 0);
    expect(order(), ['main', 'd', 'b', 'c', 'a']);
    notifier.move('main', 2);
    expect(order().first, 'main');
    expect(notifier.current.groupOf('main')!.anchorTabId, 'main');
  });

  test('a stream nobody pulled, or pulled to its own size, stays put', () {
    const area = Size(950, 982), least = Size(200, 200);
    final own = packSideBoards(area, 4, video: least);
    expect(packSideBoards(area, 4, video: least, share: null).video, own.video);
    final stream = SideStream.of(area, 4, own, least)!;
    final kept = stream.rectAt(own.video!.width);
    expect((kept.topLeft - own.video!.topLeft).distance, lessThan(.01));
    // The size goes along to another window as a share of it.
    final share = stream.shareOf(stream.widest);
    const small = Size(650, 802);
    final there = packSideBoards(small, 2, video: least, share: share);
    expect(there.video!.width, closeTo(650, .01));
  });

  testWidgets('Escape gives up a drag and leaves the tab open', (tester) async {
    var closed = 0, givenUp = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => closed++,
          },
          child: const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    late final DragEscape escape;
    escape = DragEscape(() {
      givenUp++;
      escape.stop();
    });
    escape.start();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect((givenUp, closed), (1, 0));

    // With no drag the key does what it always did.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect((givenUp, closed), (1, 1));
  });

  testWidgets('Escape puts a dragged game back and leaves the tab open', (
    tester,
  ) async {
    var closed = 0;
    final dropped = <Object>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => closed++,
          },
          child: Focus(
            autofocus: true,
            child: Column(
              children: [
                GameDragSource(
                  payload: GameTabDragPayload(
                    id: 'game',
                    label: 'Carlsen vs Pranav',
                    spawn: (_, {required focus}) async {},
                  ),
                  child: const SizedBox(width: 100, height: 40),
                ),
                const EscapableDraggable<String>(
                  data: 'folder',
                  feedback: Text('Folder'),
                  child: ColoredBox(
                    color: Colors.white,
                    child: SizedBox(width: 100, height: 40),
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ReorderableListView(
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    onReorder: (from, to) => dropped.add('$from to $to'),
                    children: [
                      for (final (index, name) in ['A', 'B'].indexed)
                        _EscapableStart(
                          key: ValueKey(name),
                          index: index,
                          child: SizedBox(width: 100, child: Text(name)),
                        ),
                    ],
                  ),
                ),
                DragTarget<Object>(
                  onAcceptWithDetails: (details) => dropped.add(details.data),
                  builder: (_, _, _) => const SizedBox(width: 100, height: 40),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final target = tester.getCenter(find.byType(DragTarget<Object>));
    Future<void> drag(Finder source, String label, {required bool give}) async {
      final mouse = await tester.startGesture(
        tester.getCenter(source),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(0, 25));
      await mouse.moveTo(target);
      await tester.pump();
      expect(find.text(label), findsOneWidget);
      if (give) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text(label), findsNothing);
      }
      await mouse.moveBy(const Offset(2, 2));
      await mouse.up();
      await tester.pump();
    }

    final game = find.byType(GameDragSource);
    final folder = find.byType(EscapableDraggable<String>);
    await drag(game, 'Carlsen vs Pranav', give: true);
    await drag(folder, 'Folder', give: true);
    final tab = await tester.startGesture(
      tester.getCenter(find.text('A')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 9; i++) {
      await tab.moveBy(const Offset(15, 0));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tab.up();
    await tester.pumpAndSettle();
    expect(closed, 0);
    expect(dropped, isEmpty);

    // The next drag works as ever, and Escape means the tab again.
    await drag(game, 'Carlsen vs Pranav', give: false);
    await drag(folder, 'Folder', give: false);
    expect(dropped, hasLength(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
  });

  testWidgets('Escape puts a dragged game card back, too', (tester) async {
    var closed = 0;
    final dropped = <Object>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => closed++,
            },
            child: Focus(
              autofocus: true,
              child: Material(
                child: Column(
                  children: [
                    SizedBox(
                      width: 250,
                      height: 280,
                      child: DesktopGameCard(
                        data: const GameCardData(
                          id: 'game',
                          title: 'Game',
                          whiteName: 'Carlsen, Magnus',
                          blackName: 'Pranav, V',
                          whiteFederation: '',
                          blackFederation: '',
                          whiteTitle: '',
                          blackTitle: '',
                          whiteRating: 0,
                          blackRating: 0,
                          fen: null,
                          status: GameStatus.draw,
                          hasStarted: true,
                        ),
                        layout: DesktopCardLayout.grid,
                        allowStockfishFallback: false,
                        onTap: () {},
                        dragPayload: GameTabDragPayload(
                          id: 'game',
                          label: 'Carlsen vs Pranav',
                          spawn: (_, {required focus}) async {},
                        ),
                      ),
                    ),
                    DragTarget<GameTabDragPayload>(
                      onAcceptWithDetails: (details) => dropped.add(details),
                      builder:
                          (_, _, _) => const SizedBox(width: 100, height: 40),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final chip = find.textContaining('Carlsen vs Pranav');
    for (final give in [true, false]) {
      final mouse = await tester.startGesture(
        tester.getCenter(find.byType(DesktopGameCard)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await mouse.moveTo(
        tester.getCenter(find.byType(DragTarget<GameTabDragPayload>)),
      );
      await tester.pump();
      expect(chip, findsOneWidget);
      if (give) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(chip, findsNothing);
      }
      await mouse.up();
      await tester.pump();
      expect(closed, 0);
      expect(dropped, hasLength(give ? 0 : 1));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the main board keeps its folded games list alive', (
    tester,
  ) async {
    await pumpLiveCell(tester, inSplit: true, main: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BoardPane)),
    );
    final list = find.byType(EventGamesTable, skipOffstage: false);
    final search = find.descendant(
      of: list,
      matching: find.byType(EditableText),
    );
    expect(find.byType(EventGamesTable), findsNothing);
    expect(list, findsOneWidget);

    final open = container.read(multiBoardRailOpenProvider.notifier);
    open.state = true;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(search, 'Niemann');
    await tester.pump(const Duration(seconds: 1));
    for (final state in [false, true]) {
      open.state = state;
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Niemann'), findsWidgets);
    await closeBoard(tester);
  });

  // An error here stops the rest of the screen from closing, and the live
  // boards on it keep their connection.
  testWidgets('the area for the other boards closes without an error', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: SideBoards(
            group: null,
            drop: (targetTabId: 'a', label: 'Drop here', lit: true),
          ),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an offstage watched split board skips its chrome while publishing live updates',
    (tester) async {
      final pumped = await pumpLiveCell(tester, inSplit: true, offstage: true);
      expect(find.byType(DesktopChessBoard, skipOffstage: false), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(pumped.repository.reads, greaterThan(0));
      final expectedFen = ChessGame.fromPgn('', _livePgn).mainline.last.fen;
      expect(
        pumped.container.read(boardTabFenProvider)[pumped.tabId],
        expectedFen,
      );
      expect(
        pumped.container.read(baseGameProvider('live-seed'))?.fen,
        _liveFen,
      );
      await closeBoard(tester);
    },
  );

  testWidgets('live sound follows the displayed position once per frame', (
    tester,
  ) async {
    final sounds = <String>[];
    AudioPlayerService.debugOnPlaySfxForSan = sounds.add;
    addTearDown(() => AudioPlayerService.debugOnPlaySfxForSan = null);
    final input =
        StreamController<LiveStreamArrival<LiveGameUpdate?>>.broadcast(
          sync: true,
        );
    await pumpLiveCell(tester, inSplit: false, arrivals: input.stream);
    String displayed() =>
        tester
            .widget<DesktopChessBoard>(find.byType(DesktopChessBoard).first)
            .fen;

    var sequence = 0;
    Future<String> send(String moves) async {
      final pgn = '[Result "*"]\n\n$moves *';
      final game = ChessGame.fromPgn('', pgn);
      final move = game.mainline.last;
      input.add(
        LiveStreamArrival(
          sessionEpoch: 1,
          sequence: ++sequence,
          isFallback: false,
          value: LiveGameUpdate(
            gameId: 'live-seed',
            pgn: pgn,
            fen: move.fen,
            lastMove: move.uci,
            lastMoveTime:
                DateTime.utc(
                  2026,
                  1,
                  1,
                  0,
                  game.mainline.length,
                ).toIso8601String(),
            status: 'live',
            isFullRow: true,
          ),
        ),
      );
      await tester.idle(); // Deliver the row without drawing a frame.
      return move.fen;
    }

    Future<void> show(String moves) async {
      final position = await send(moves);
      await tester.pump();
      expect(displayed(), position);
    }

    const seed = '1. Nf3 d5';
    const line = '$seed 2. e3 Nf6';
    await show(seed);
    expect(sounds, isEmpty);
    await show('$seed 2. e3');
    await show(line);
    expect(sounds, ['e3', 'Nf6']);
    sounds.clear();

    // Clock and move counters may change without moving any pieces on screen.
    final pieces = displayed().split(' ').first;
    const catchUp = '$line 3. Ng1 Ng8 4. Nf3 Nf6';
    await show(line);
    await show(catchUp);
    final before = displayed();
    expect(before.split(' ').first, pieces);
    expect(sounds, isEmpty);

    await send('$catchUp 5. d4');
    final latest = await send('$catchUp 5. d4 e6');
    expect(displayed(), before);
    expect(sounds, isEmpty);
    await tester.pump();
    expect(displayed(), latest);
    expect(sounds, ['e6']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 300));
    final earlier = displayed();
    expect(earlier, isNot(latest));
    sounds.clear();
    await send('$catchUp 5. d4 e6 6. Bd3');
    await tester.pump();
    expect(displayed(), earlier);
    expect(sounds, isEmpty);
    await input.close();
    await closeBoard(tester);
  });
}

class _EscapableStart extends ReorderableDragStartListener {
  const _EscapableStart({
    super.key,
    required super.child,
    required super.index,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() => _EscapableRecognizer();
}

class _EscapableRecognizer extends ImmediateMultiDragGestureRecognizer {
  @override
  set onStart(GestureMultiDragStartCallback? start) =>
      super.onStart = start == null ? null : escapable(start);
}
