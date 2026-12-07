import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/utils/chessever_annotation.dart'
    show chesseverAnnotationsFromMainline;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';



const _head =
    '[Event "WCC"]\n[White "Gukesh, D"]\n[Black "Ding, Liren"]\n[Result "*"]\n';
const _raw2 =
    '$_head\n1. e4 { [%clk 1:59:50] } e5 { [%clk 1:59:40] } *';
const _annotated2 =
    '$_head[ChessEverReport "v1 aaaa"]\n\n'
    '1. e4 \$1 \$242 { [%eval 0.3] [%clk 1:59:50] } '
    'e5 \$6 \$244 { [%eval 0.9] [%clk 1:59:40] } *';
const _raw3 =
    '$_head\n1. e4 { [%clk 1:59:50] } e5 { [%clk 1:59:40] } '
    '2. Nf3 { [%clk 1:59:30] } *';
const _annotated3 =
    '$_head[ChessEverReport "v1 bbbb"]\n\n'
    '1. e4 \$241 { [%eval 0.2] [%clk 1:59:50] } '
    'e5 \$244 { [%eval 0.4] [%clk 1:59:40] } '
    '2. Nf3 \$1 \$242 { [%eval 0.4] [%clk 1:59:30] } *';
const _fen2 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const _fen3 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
final _moveTime = DateTime.now().toUtc().subtract(const Duration(seconds: 30));

LiveGameUpdate _row(String pgn, {required String fen, required String uci, required DateTime time}) =>
    LiveGameUpdate(
      gameId: 'wcc-live',
      pgn: pgn,
      fen: fen,
      lastMove: uci,
      lastMoveTime: time.toIso8601String(),
      lastClockWhite: 7190,
      lastClockBlack: 7180,
      status: 'live',
      players: [
        {'name': 'Gukesh, D', 'fed': 'IND', 'rating': 2780, 'clock': 719000},
        {'name': 'Ding, Liren', 'fed': 'CHN', 'rating': 2730, 'clock': 718000},
      ],
      isFullRow: true,
    );

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'USA',
  title: 'GM',
  rating: 2700,
  countryCode: 'USA',
  team: null,
);

GamesTourModel _preStartGame() => GamesTourModel(
  gameId: 'wcc-live',
  source: GameSource.supabase,
  whitePlayer: _player('Gukesh, D'),
  blackPlayer: _player('Ding, Liren'),
  whiteTimeDisplay: '03:02',
  blackTimeDisplay: '03:02',
  whiteClockCentiseconds: 18200,
  blackClockCentiseconds: 18200,
  whiteClockSeconds: 182,
  blackClockSeconds: 182,
  gameStatus: GameStatus.ongoing,
  roundId: 'round-8',
  tourId: 'total-chess',
  fen: _fen2,
  pgn: _raw2,
  lastMove: 'e7e5',
  lastMoveTime: _moveTime,
);

class _PollRepository extends GameStreamRepository {
  _PollRepository(this.update);

  LiveGameUpdate? update;
  int reads = 0;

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
  Future<EngineSettings> build() async => const EngineSettings();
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


  testWidgets(
    'live report badges survive the bare write of the next move',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1600, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      // The Explorer's empty state overflows without a Gamebase backend in
      // tests (see notation_explorer_highlight_test.dart); unrelated here.
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        previousOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      final arrivals =
          StreamController<LiveStreamArrival<LiveGameUpdate?>>.broadcast();
      addTearDown(arrivals.close);
      var sequence = 0;
      late _PollRepository repository;
      Future<void> deliver(LiveGameUpdate update) async {
        // The row as the database now holds it, for exact-read confirmation.
        repository.update = update;
        arrivals.add(
          LiveStreamArrival<LiveGameUpdate?>(
            value: update,
            sessionEpoch: 0,
            sequence: ++sequence,
            isFallback: false,
          ),
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      repository = _PollRepository(null);
      final game = _preStartGame();
      final args = BoardTabGameArgs(
        gameId: game.gameId,
        pgn: '',
        label: 'Gukesh vs Ding',
        whiteName: game.whitePlayer.name,
        blackName: game.blackPlayer.name,
        sourceGame: game,
        eventGames: [TournamentGameSummary.fromGamesTourModel(game)],
        gameListSelectedId: game.gameId,
      );
      late ProviderContainer container;
      ChessGame shown() =>
          container
              .read(boardPaneSessionByTabIdProvider)['tournaments-default']!
              .game;
      Map<int, String> badges() => {
        for (final entry in chesseverAnnotationsFromMainline(shown()).entries)
          entry.key: entry.value.type.name,
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            desktopPastEventAccessEnabledProvider.overrideWithValue(false),
            desktopBoardMembershipRecheckEnabledProvider.overrideWithValue(
              false,
            ),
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
              (ref, id) => arrivals.stream,
            ),
            gameUpdatesBatchStreamProvider.overrideWith(
              (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(
                home: Scaffold(body: BoardPane(tabId: 'tournaments-default')),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await deliver(_row(_raw2, fen: _fen2, uci: 'e7e5', time: _moveTime));
      expect(shown().mainline.map((m) => m.san), ['e4', 'e5']);
      expect(badges(), isEmpty);

      await deliver(
        _row(_annotated2, fen: _fen2, uci: 'e7e5', time: _moveTime),
      );
      final annotatedBadges = badges();
      expect(annotatedBadges.keys, [0, 1]);

      // The ingester's bare write of the next move must not wipe them.
      final nextTime = _moveTime.add(const Duration(seconds: 10));
      await deliver(_row(_raw3, fen: _fen3, uci: 'g1f3', time: nextTime));
      expect(shown().mainline.map((m) => m.san), ['e4', 'e5', 'Nf3']);
      expect(badges(), annotatedBadges);
      expect(shown().mainline[1].eval, isNotNull);

      // The next report replaces the old one.
      await deliver(_row(_annotated3, fen: _fen3, uci: 'g1f3', time: nextTime));
      expect(badges().keys, [0, 1, 2]);
      expect(badges()[0], isNot(annotatedBadges[0]));

      await tester.pumpWidget(const SizedBox());
      // Let the engine's readiness timeouts from the unmounted board expire.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 31));
      }
    },
  );
}
