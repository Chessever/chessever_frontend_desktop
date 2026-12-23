import 'support/real_tab_fixture.dart';
import 'dart:async';
import 'dart:io';

import 'support/current_broadcast_games.dart';

import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/date_time_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory databaseDirectory;
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'chessever-board-event-surface-',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          pathProviderChannel,
          (_) async => databaseDirectory.path,
        );
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    await AppDatabase.instance.database;
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await databaseDirectory.exists()) {
      await databaseDirectory.delete(recursive: true);
    }
  });

  testWidgets(
    'event Board keeps private moves, comments, and evaluations across canonical updates',
    (tester) async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1800, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final activeUpdates = StreamController<Map<String, dynamic>?>.broadcast(
        sync: true,
      );
      addTearDown(activeUpdates.close);
      final moveTime = DateTime.utc(2026, 7, 14, 18);
      final sourceGame = _forYouSourceGame(moveTime);
      final args = BoardTabGameArgs(
        gameId: sourceGame.gameId,
        pgn: _livePgn,
        label: 'White 1 - Black 1',
        whiteName: 'White 1',
        blackName: 'Black 1',
        tournamentTitle: 'Titled Tuesday',
        fenSeed: _liveFen,
        sourceGame: sourceGame,
        viewSource: ChessboardView.forYou,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'tournaments-default': args},
            ),
            boardSettingsProviderNew.overrideWith(
              _TestBoardSettingsNotifier.new,
            ),
            engineSettingsProviderNew.overrideWith(
              _TestEngineSettingsNotifier.new,
            ),
            keyboardShortcutsProvider.overrideWith(
              _TestKeyboardShortcutsNotifier.new,
            ),
            liveGameUpdateArrivalStreamProvider.overrideWith(
              (ref, gameId) => _typedArrivals(activeUpdates.stream, gameId),
            ),
            dateTimeProvider.overrideWith(
              (ref) => Stream<DateTime>.value(moveTime),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: BoardPane(tabId: 'tournaments-default')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final d2 = _boardSquareOffset(tester, Square.d2);
      final d4 = _boardSquareOffset(tester, Square.d4);
      final drag = await tester.startGesture(
        d2,
        pointer: 1,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveTo(d4);
      await drag.up();
      await tester.pump();
      await tester.pump();

      var notation = tester.widget<NotationLadderView>(
        find.byType(NotationLadderView),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BoardPane)),
      );
      var session =
          container.read(
            boardPaneSessionByTabIdProvider,
          )['tournaments-default'];
      expect(session, isNotNull);
      expect(session!.pointer, <int>[1, 0, 0]);
      expect(notation.game.mainline[1].variations!.single.single.uci, 'd2d4');
      notation.onSetMoveComment!(const <int>[0], 'Private event note');
      notation.onToggleUserNag!(0, 16);
      await tester.pump();

      notation = tester.widget<NotationLadderView>(
        find.byType(NotationLadderView),
      );
      expect(
        notation.game.mainline.first.comments,
        contains('Private event note'),
      );
      expect(notation.userNags[0], contains(16));

      activeUpdates.add(_nextMoveUpdate(sourceGame.gameId, moveTime));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      notation = tester.widget<NotationLadderView>(
        find.byType(NotationLadderView),
      );
      expect(notation.game.mainline, hasLength(3));
      expect(notation.game.mainline.map((move) => move.uci), <String>[
        'e2e4',
        'e7e5',
        'g1f3',
      ]);
      expect(notation.game.mainline[1].variations!.single.single.uci, 'd2d4');
      session =
          container.read(
            boardPaneSessionByTabIdProvider,
          )['tournaments-default'];
      expect(session, isNotNull);
      expect(session!.pointer, <int>[1, 0, 0]);
      expect(
        notation.game.mainline.first.comments,
        contains('Private event note'),
      );
      expect(notation.userNags[0], contains(16));

      await _closeBoard(tester);
    },
  );

  // A live move or a replay moves hidden boards too. Each of up to nine open
  // boards asking for statistics and games on every move loads the backend.
  testWidgets('a hidden board asks the Explorer nothing and catches up once', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final asked = <String>[];
    final dio =
        Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                asked.add('${options.uri} ${options.data}');
                handler.reject(
                  DioException.badResponse(
                    statusCode: 400,
                    requestOptions: options,
                    response: Response(
                      requestOptions: options,
                      statusCode: 400,
                    ),
                  ),
                );
              },
            ),
          );
    Position position = Chess.initial;
    final moves = <String>[];
    void play(String uci) {
      position = position.play(Move.parse(uci)!);
      moves.add(uci);
    }

    Future<int> show({required bool inFront}) async {
      final before = asked.length;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gamebaseRepositoryProvider.overrideWithValue(
              GamebaseRepository(dio, baseUrl: 'https://example.test'),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TickerMode(
                enabled: inFront,
                child: NotationOpeningPanel(
                  tabId: 'watched',
                  inFront: inFront,
                  explorerOpenByDefault: true,
                  notationChild: const SizedBox(),
                  currentFen: position.fen,
                  startingFen: Chess.initial.fen,
                  lineUcis: List<String>.of(moves),
                  onPlayUciMove: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return asked.length - before;
    }

    expect(await show(inFront: true), greaterThan(0));
    play('e2e4');
    expect(await show(inFront: false), 0);
    play('e7e5');
    expect(await show(inFront: false), 0);
    play('g1f3');
    expect(await show(inFront: false), 0);

    expect(await show(inFront: true), greaterThan(0));
    expect(asked.last, contains('g1f3'));
    // Long away, its tables are dropped. The way back reads them again.
    expect(await show(inFront: false), 0);
    await tester.pump(hiddenExplorerKeepFor);
    play('b8c6');
    expect(await show(inFront: false), 0);
    expect(await show(inFront: true), greaterThan(0));
    await _closeBoard(tester);
  });

  testWidgets('hidden Board tabs cancel rail realtime and catch up on return', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1800, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues(const <String, Object>{});

    var railListenCount = 0;
    var railCancelCount = 0;
    final activeUpdates = StreamController<Map<String, dynamic>?>.broadcast();
    final railUpdates = StreamController<Map<String, LiveGameUpdate>>.broadcast(
      onListen: () => railListenCount++,
      onCancel: () => railCancelCount++,
    );
    final streamRepository = _TestGameStreamRepository(railUpdates.stream);
    addTearDown(activeUpdates.close);
    addTearDown(railUpdates.close);
    final tabs = realTabFixture();
    final moveTime = DateTime.utc(2026, 7, 14, 18);
    final sourceGame = _forYouSourceGame(moveTime);
    final games = <TournamentGameSummary>[
      TournamentGameSummary.fromGamesTourModel(sourceGame),
      for (var index = 1; index < 64; index++)
        _eventGame(
          index,
          lastMoveTime: moveTime.subtract(Duration(seconds: index)),
        ),
    ];
    final args = BoardTabGameArgs(
      gameId: games.first.id,
      pgn: _livePgn,
      label: 'White 1 - Black 1',
      whiteName: games.first.whitePlayer,
      blackName: games.first.blackPlayer,
      tournamentTitle: 'Titled Tuesday',
      fenSeed: _liveFen,
      sourceGame: sourceGame,
      viewSource: ChessboardView.forYou,
      eventGames: games,
      gameListSelectedId: games.first.id,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentBroadcastGames,
          desktopTabsProvider.overrideWith((ref) => tabs),
          boardTabGameArgsByTabIdProvider.overrideWith(
            (ref) => <String, BoardTabGameArgs>{'fixture-board': args},
          ),
          boardSettingsProviderNew.overrideWith(_TestBoardSettingsNotifier.new),
          engineSettingsProviderNew.overrideWith(
            _TestEngineSettingsNotifier.new,
          ),
          keyboardShortcutsProvider.overrideWith(
            _TestKeyboardShortcutsNotifier.new,
          ),
          liveGameUpdateArrivalStreamProvider.overrideWith(
            (ref, gameId) => _typedArrivals(activeUpdates.stream, gameId),
          ),
          gameStreamRepositoryProvider.overrideWithValue(streamRepository),
          dateTimeProvider.overrideWith(
            (ref) => Stream<DateTime>.value(moveTime),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: BoardPane(tabId: 'fixture-board')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(railListenCount, 1);

    tabs.open(TabKind.library, title: 'Library', reuseExisting: false);
    expect(tabs.state.activeId, isNot('fixture-board'));
    for (var attempt = 0; attempt < 10 && railCancelCount == 0; attempt++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(railCancelCount, 1);

    tabs.activate('fixture-board');
    for (var attempt = 0; attempt < 10 && railListenCount < 2; attempt++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(railListenCount, 2);
    await _closeBoard(tester);
  });
}

const String _livePgn = '''
[Event "Titled Tuesday"]
[White "White 1"]
[Black "Black 1"]
[Result "*"]

1. e4 e5 *
''';

const String _nextMovePgn = '''
[Event "Titled Tuesday"]
[White "White 1"]
[Black "Black 1"]
[Result "*"]

1. e4 e5 2. Nf3 *
''';

const String _liveFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';

const String _nextMoveFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';

GamesTourModel _forYouSourceGame(DateTime lastMoveTime) {
  return GamesTourModel.fromGame(
    Games.fromJson({
      'id': 'titled-tuesday-1',
      'round_id': 'round-11',
      'round_slug': 'round-11',
      'tour_id': 'titled-tuesday',
      'tour_slug': 'titled-tuesday',
      'players': [
        {'name': 'White 1', 'fed': 'USA', 'rating': 2600},
        {'name': 'Black 1', 'fed': 'GER', 'rating': 2590},
      ],
      'status': 'ONGOING',
      'pgn': _livePgn,
      'fen': _liveFen,
      'last_move': 'e7e5',
      'last_move_time': lastMoveTime.toIso8601String(),
      'last_clock_white': 178,
      'last_clock_black': 179,
      'board_nr': 1,
    }),
  );
}

TournamentGameSummary _eventGame(int index, {required DateTime lastMoveTime}) {
  final board = index + 1;
  return TournamentGameSummary(
    id: 'titled-tuesday-$board',
    name: 'White $board - Black $board',
    whitePlayer: 'White $board',
    blackPlayer: 'Black $board',
    hasPgn: true,
    pgn: index == 0 ? _livePgn : '1. d4 d5 *',
    fen: index == 0 ? _liveFen : null,
    tourId: 'titled-tuesday',
    roundId: 'round-11',
    roundLabel: 'Round 11',
    boardNumber: board,
    status: GameStatus.ongoing,
    hasStarted: true,
    lastMoveTime: lastMoveTime,
    roundStartsAt: DateTime.utc(2026, 7, 14, 17),
  );
}

Stream<LiveStreamArrival<LiveGameUpdate?>> _typedArrivals(
  Stream<Map<String, dynamic>?> updates,
  String gameId,
) async* {
  var sequence = 0;
  await for (final update in updates) {
    yield LiveStreamArrival<LiveGameUpdate?>(
      value:
          update == null ? null : LiveGameUpdate.fromLegacyMap(gameId, update),
      sessionEpoch: 1,
      sequence: ++sequence,
      isFallback: false,
    );
  }
}

Offset _boardSquareOffset(WidgetTester tester, Square square) {
  final rect = tester.getRect(find.byKey(const ValueKey('board-container')));
  final squareSize = rect.width / 8;
  return Offset(
    rect.left + (square.file * squareSize) + squareSize / 2,
    rect.top + ((7 - square.rank) * squareSize) + squareSize / 2,
  );
}

Map<String, dynamic> _nextMoveUpdate(String gameId, DateTime moveTime) {
  return <String, dynamic>{
    'id': gameId,
    'pgn': _nextMovePgn,
    'fen': _nextMoveFen,
    'status': 'ONGOING',
    'last_move': 'g1f3',
    'last_move_time': moveTime.toIso8601String(),
    'last_clock_white': 176,
    'last_clock_black': 179,
  };
}

class _TestBoardSettingsNotifier extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(soundEnabled: false, showEvaluationBar: false);
}

class _TestEngineSettingsNotifier extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: false, showEngineAnalysis: false);
}

class _TestKeyboardShortcutsNotifier extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async {
    return BoardShortcutMap(defaultBoardShortcuts());
  }
}

class _TestGameStreamRepository extends GameStreamRepository {
  _TestGameStreamRepository(this.updates);

  final Stream<Map<String, LiveGameUpdate>> updates;

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    return updates;
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    return updates;
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    return updates;
  }
}

/// A board keeps trying to start an engine, which is not here; let it give up.
Future<void> _closeBoard(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var minute = 0; minute < 5; minute++) {
    await tester.pump(const Duration(minutes: 1));
  }
}
