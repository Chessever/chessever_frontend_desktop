import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:fake_async/fake_async.dart';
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

class _BatchPollRepository extends GameStreamRepository {
  _BatchPollRepository({required this.onBatch});

  final FutureOr<Map<String, LiveGameUpdate>> Function(List<String> ids)
  onBatch;

  @override
  Future<Map<String, LiveGameUpdate>> fetchCurrentLiveGameUpdates(
    List<String> gameIds,
  ) async => onBatch(gameIds);

  @override
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async {
    lightReads++;
    return {for (final id in gameIds) id: const LiveGameState()};
  }

  int lightReads = 0;
}

class _PollRepository extends GameStreamRepository {
  _PollRepository(this.update);

  LiveGameUpdate? update;
  int reads = 0;
  int failures = 0;

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async {
    return update;
  }

  @override
  Future<Map<String, LiveGameState>> fetchLiveGameStates(
    Set<String> gameIds,
  ) async {
    reads++;
    if (failures > 0) {
      failures--;
      throw Exception('statement timeout');
    }
    final update = this.update;
    return {
      if (update != null)
        update.gameId: LiveGameState(
          status: update.status,
          lastMove: update.lastMove,
          lastMoveTime: update.lastMoveTime,
        ),
    };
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
    ).createTemp('live-board-poll-');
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

  test('safety poll is limited to foreground broadcast boards', () {
    BoardTabGameArgs args({GameSource? source, String databaseTitle = ''}) =>
        BoardTabGameArgs(
          gameId: 'live-seed',
          pgn: '',
          label: 'Game',
          whiteName: '',
          blackName: '',
          databaseTitle: databaseTitle,
          sourceGame:
              source == null
                  ? _preStartGame()
                  : _preStartGame().copyWith(source: source),
        );

    expect(
      shouldRunLiveBoardSafetyPoll(
        isForegroundTab: true,
        gameId: 'live-seed',
        args: args(),
      ),
      isTrue,
    );
    expect(
      shouldRunLiveBoardSafetyPoll(
        isForegroundTab: false,
        gameId: 'live-seed',
        args: args(),
      ),
      isFalse,
    );
    expect(
      shouldRunLiveBoardSafetyPoll(
        isForegroundTab: true,
        gameId: null,
        args: args(),
      ),
      isFalse,
    );
    expect(
      shouldRunLiveBoardSafetyPoll(
        isForegroundTab: true,
        gameId: 'live-seed',
        args: args(databaseTitle: 'My database'),
      ),
      isFalse,
    );
    expect(
      shouldRunLiveBoardSafetyPoll(
        isForegroundTab: true,
        gameId: 'live-seed',
        args: args(source: GameSource.gamebase),
      ),
      isFalse,
    );
  });

  test('a server report names the games row only for a broadcast tab', () {
    BoardTabGameArgs args({
      String? gameId = 'GLT6Si5W',
      String databaseTitle = '',
      GameSource? source,
      bool withSourceGame = true,
    }) => BoardTabGameArgs(
      gameId: gameId,
      pgn: '',
      label: 'Game',
      whiteName: '',
      blackName: '',
      databaseTitle: databaseTitle,
      sourceGame:
          !withSourceGame
              ? null
              : source == null
              ? _preStartGame()
              : _preStartGame().copyWith(source: source),
    );

    expect(boardReportDatabaseGameId(args()), 'GLT6Si5W');
    // A tab opened by id alone, with no source model yet, is a broadcast tab.
    expect(boardReportDatabaseGameId(args(withSourceGame: false)), 'GLT6Si5W');
    expect(boardReportDatabaseGameId(args(gameId: ' GLT6Si5W ')), 'GLT6Si5W');

    // No tab, a scratch board, or a detached PGN: there is no id to send.
    expect(boardReportDatabaseGameId(null), isNull);
    expect(boardReportDatabaseGameId(args(gameId: null)), isNull);
    expect(boardReportDatabaseGameId(args(gameId: '  ')), isNull);
    // A local database owns its snapshot even when its id looks like a row's.
    expect(
      boardReportDatabaseGameId(args(databaseTitle: 'My database')),
      isNull,
    );
    // Every other source carries an id from another store.
    for (final source in GameSource.values) {
      if (source == GameSource.supabase) continue;
      expect(
        boardReportDatabaseGameId(args(source: source)),
        isNull,
        reason: source.name,
      );
    }
  });

  test('safety poll only feeds rows that changed the board', () {
    final update = _liveUpdate();
    final current = mergeLiveGameUpdateWithBase(
      baseGame: _preStartGame(),
      update: update,
    );

    expect(liveUpdateCarriesNewGameData(_preStartGame(), update), isTrue);
    expect(liveUpdateCarriesNewGameData(current, update), isFalse);
    expect(
      liveUpdateCarriesNewGameData(
        current,
        LiveGameUpdate(
          gameId: update.gameId,
          pgn: update.pgn,
          fen: update.fen,
          lastMove: update.lastMove,
          lastMoveTime: update.lastMoveTime,
          lastClockWhite: 170,
          lastClockBlack: update.lastClockBlack,
          status: update.status,
          players: update.players,
          isFullRow: true,
        ),
      ),
      isTrue,
    );
  });

  test('LiveBoardSafetyPoller batches all due boards into one read', () {
    fakeAsync((async) {
      final batches = <List<String>>[];
      final repo = _BatchPollRepository(
        onBatch: (ids) {
          batches.add(ids);
          return {
            for (final id in ids)
              id: LiveGameUpdate(gameId: id, pgn: '1. e4 *', isFullRow: true),
          };
        },
      );
      final poller = LiveBoardSafetyPoller(() => repo);
      final received = <String>[];
      final removeA = poller.register(
        gameId: 'g1',
        isDue: () => true,
        isNews: (_) => true,
        onUpdate: (u) => received.add('a:${u.gameId}'),
      );
      final removeB = poller.register(
        gameId: 'g2',
        isDue: () => true,
        isNews: (_) => true,
        onUpdate: (u) => received.add('b:${u.gameId}'),
      );
      final removeQuiet = poller.register(
        gameId: 'g3',
        isDue: () => false,
        isNews: (_) => true,
        onUpdate: (u) => received.add('q:${u.gameId}'),
      );

      async.elapse(const Duration(seconds: 5));
      expect(batches, hasLength(1));
      expect(batches.single, unorderedEquals(['g1', 'g2']));
      expect(received, unorderedEquals(['a:g1', 'b:g2']));

      removeA();
      removeB();
      removeQuiet();
      batches.clear();
      async.elapse(const Duration(seconds: 15));
      expect(batches, isEmpty);
      poller.dispose();
    });
  });

  test('a quiet board costs a light read every 10 s, the whole game only '
      'after news', () {
    fakeAsync((async) {
      var fullReads = 0;
      var news = false;
      final repo = _BatchPollRepository(
        onBatch: (ids) {
          fullReads++;
          news = false;
          return {for (final id in ids) id: LiveGameUpdate(gameId: id)};
        },
      );
      final poller = LiveBoardSafetyPoller(() => repo)..register(
        gameId: 'g1',
        isDue: () => true,
        isNews: (_) => news,
        onUpdate: (_) {},
      );
      async.elapse(const Duration(seconds: 5));
      expect(repo.lightReads, 1);
      async.elapse(const Duration(minutes: 10));
      expect((repo.lightReads, fullReads), (61, 0));
      news = true;
      async.elapse(const Duration(seconds: 10));
      expect(fullReads, 1);
      poller.dispose();
    });
  });

  // One app-wide read used to hold up every live board until a restart.
  test('a read that never answers holds up no other board', () {
    fakeAsync((async) {
      final batches = <List<String>>[];
      final never = Completer<Map<String, LiveGameUpdate>>();
      final poller = LiveBoardSafetyPoller(
        () => _BatchPollRepository(
          onBatch: (ids) {
            batches.add(ids);
            return ids.contains('g1') && batches.length == 1
                ? never.future
                : const {};
          },
        ),
      );
      VoidCallback board(String id) => poller.register(
        gameId: id,
        isDue: () => true,
        isNews: (_) => true,
        onUpdate: (_) {},
      );

      final removeG1 = board('g1');
      async.elapse(const Duration(seconds: 5));
      removeG1();
      board('g2');
      async.elapse(const Duration(seconds: 5));
      expect(batches.last, ['g2']);

      // Opened again, the stalled game does not wait for its old read either.
      board('g1');
      async.elapse(const Duration(seconds: 5));
      expect(batches.last, ['g1']);
      poller.dispose();
    });
  });

  test('a stalled read is given up after ten seconds', () {
    fakeAsync((async) {
      var reads = 0;
      final poller = LiveBoardSafetyPoller(
        () => _BatchPollRepository(
          onBatch: (_) {
            reads++;
            return Completer<Map<String, LiveGameUpdate>>().future;
          },
        ),
      )..register(
        gameId: 'g1',
        isDue: () => true,
        isNews: (_) => true,
        onUpdate: (_) {},
      );

      async.elapse(const Duration(seconds: 14));
      expect(reads, 1);
      async.elapse(const Duration(seconds: 6));
      expect(reads, 2);
      poller.dispose();
    });
  });

  testWidgets(
    'a focused live board falls back to an exact row read when Realtime is '
    'silent',
    (tester) async {
      final repository = _PollRepository(_liveUpdate());
      await _pumpLiveBoard(tester, repository);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('No move played yet.'), findsOneWidget);

      // No Realtime arrival in this fixture: only the timer can recover.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(repository.reads, greaterThan(0));
      expect(find.text('No move played yet.'), findsNothing);
      expect(find.text('02:56'), findsWidgets);
      expect(find.text('02:59'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      await _letTimersRunOut(tester);
    },
  );

  testWidgets(
    'a live board in a minimised window or hidden tab does not poll, and '
    'resumes polling when it is visible again',
    (tester) async {
      // No row comes back, so nothing marks the board fresh: every tick on
      // a visible board reads, which makes the hidden count exact.
      final repository = _PollRepository(null);
      // Minimise: resumed -> inactive -> hidden, the order the engine
      // reports (AppLifecycleListener asserts it).
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await _pumpLiveBoard(tester, repository);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // A minute hidden: before the gate this was 12 full-row reads.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      expect(repository.reads, 0);

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(repository.reads, 1);

      await tester.pumpWidget(const SizedBox());
      await _letTimersRunOut(tester);
    },
  );

  // Last: its moves wake the sound engine, which a later resume would miss.
  testWidgets(
    'the board gets a lost move that a card fetched first, and the last move '
    'after a result, also when the first read fails',
    (tester) async {
      final repository = _PollRepository(_liveUpdate());
      await _pumpLiveBoard(tester, repository);
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BoardPane)),
      );
      final shared = container.read(baseGameProvider('live-seed').notifier);
      shared.state = mergeLiveGameUpdateWithBase(
        baseGame: _preStartGame(),
        update: repository.update!,
      );
      Future<void> wait(int seconds) async {
        for (var i = 0; i < seconds; i += 5) {
          await tester.pump(const Duration(seconds: 5));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      expect(find.text('No move played yet.'), findsOneWidget);
      await wait(15);
      expect(find.text('No move played yet.'), findsNothing);

      // The result comes, the move before it does not.
      final before = repository.update!;
      shared.state = shared.state!.copyWith(gameStatus: GameStatus.blackWins);
      repository
        ..failures = 1
        ..update = LiveGameUpdate(
          gameId: before.gameId,
          pgn: _livePgn
              .replaceFirst('[Result "*"]', '[Result "0-1"]')
              .replaceFirst('2. e3 *', '2. e3 Bg4 0-1'),
          fen:
              'rn1qkbnr/ppp1pppp/8/3p4/6b1/4PN2/PPPP1PPP/RNBQKB1R w KQkq - 1 3',
          lastMove: 'c8g4',
          lastMoveTime:
              DateTime.parse(
                before.lastMoveTime!,
              ).add(const Duration(seconds: 9)).toIso8601String(),
          lastClockWhite: before.lastClockWhite,
          lastClockBlack: before.lastClockBlack,
          status: '0-1',
          players: before.players,
          isFullRow: true,
        );
      await wait(45);
      expect(find.textContaining('Bg4', findRichText: true), findsWidgets);
      final reads = repository.reads;
      await wait(60);
      expect(repository.reads, lessThanOrEqualTo(reads + 1));

      await tester.pumpWidget(const SizedBox());
      await _letTimersRunOut(tester);
    },
  );
}

Future<void> _pumpLiveBoard(
  WidgetTester tester,
  _PollRepository repository,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1600, 1400);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final game = _preStartGame();
  final args = BoardTabGameArgs(
    gameId: game.gameId,
    pgn: '',
    label: 'Niemann vs Nepomniachtchi',
    whiteName: game.whitePlayer.name,
    blackName: game.blackPlayer.name,
    fenSeed: _startFen,
    sourceGame: game,
    eventGames: [TournamentGameSummary.fromGamesTourModel(game)],
    gameListSelectedId: game.gameId,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        desktopPastEventAccessEnabledProvider.overrideWithValue(false),
        desktopBoardMembershipRecheckEnabledProvider.overrideWithValue(false),
        desktopEntitlementProvider.overrideWithValue(
          DesktopEntitlementSnapshot.guest,
        ),
        subscriptionProvider.overrideWith(
          (_) => _Subscription(SubscriptionState()),
        ),
        boardTabGameArgsByTabIdProvider.overrideWith(
          (ref) => <String, BoardTabGameArgs>{'tournaments-default': args},
        ),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        keyboardShortcutsProvider.overrideWith(_Shortcuts.new),
        gameStreamRepositoryProvider.overrideWithValue(repository),
        dateTimeProvider.overrideWith(
          (ref) => Stream<DateTime>.value(DateTime.now()),
        ),
        gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
        liveGameUpdateArrivalStreamProvider.overrideWith(
          (ref, id) => const Stream<LiveStreamArrival<LiveGameUpdate?>>.empty(),
        ),
        gameUpdatesBatchStreamProvider.overrideWith(
          (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(body: BoardPane(tabId: 'tournaments-default')),
      ),
    ),
  );
}

/// Without a server or an engine, a closed board's realtime channels and
/// engine queue would keep retrying.
Future<void> _letTimersRunOut(WidgetTester tester) async {
  unawaited(Supabase.instance.client.removeAllChannels());
  for (var minute = 0; minute < 5; minute++) {
    await tester.pump(const Duration(minutes: 1));
  }
}
