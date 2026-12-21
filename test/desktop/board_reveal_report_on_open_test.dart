import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/reports/report_game_type.dart';
import 'package:chessever/desktop/reports/reports_open.dart';
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/reports/reports_repository.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/game_like_count.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:file_picker/file_picker.dart';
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

class _PausedAnalysis extends BoardAnalysisSettings {
  @override
  BoardAnalysisPreferences build() => const BoardAnalysisPreferences(
    paused: true,
    stockfishAnalysis: false,
    tobyAnalysis: false,
    tobyEnabled: false,
    stockfishBarChoice: false,
    arrowChoice: BoardAnalysisArrows.off,
  );
}

class _PgnFilePicker extends FilePickerPlatform {
  _PgnFilePicker(this.path);

  final String path;
  bool called = false;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    @Deprecated(
      'Use saveExtensions in DarwinOptions, WindowsOptions and LinuxOptions instead.',
    )
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    called = true;
    await File(path).writeAsBytes(bytes, flush: true);
    return Uri.file(path);
  }
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'USA',
  title: 'GM',
  rating: 2700,
  countryCode: 'USA',
  team: null,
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

const _finished =
    '[Event "WCC"]\n[White "Gukesh, D"]\n[Black "Ding, Liren"]\n'
    '[Result "1-0"]\n[ChessEverReport "v1 cccc"]\n\n'
    '1. e4 \$1 { [%eval 0.3] } e5 \$6 { [%eval 0.9] } '
    '2. Qh5 \$2 { [%eval 0.1] } Nc6 \$1 { [%eval 0.2] } 1-0';

const _finishedSecond =
    '[Event "WCC"]\n[White "Carlsen, M"]\n[Black "Nepomniachtchi, I"]\n'
    '[Result "1-0"]\n[ChessEverReport "v1 cccc"]\n\n'
    '1. d4 \$241 { [%eval 0.2] } d5 { [%eval 0.2] } '
    '2. c4 { [%eval 0.3] } e6 { [%eval 0.25] } '
    '3. Nc3 { [%eval 0.35] } Nf6 { [%eval 0.30] } 1-0';

class _StubReportsRepository extends ReportsRepository {
  _StubReportsRepository(this.page)
    : super(client: () => throw UnimplementedError('no network in tests'));

  final ReportsPage page;

  @override
  ReportsPageRequest requestPage({
    required ReportsQuery query,
    int pageSize = kReportsPageSize,
    ReportsCursor? after,
  }) => ReportsPageRequest(
    future: Future<ReportsPage>.value(
      after == null ? page : const ReportsPage(items: []),
    ),
    cancel: () {},
  );
}

GamesTourModel _finishedGame() => GamesTourModel(
  gameId: 'wcc-final',
  source: GameSource.supabase,
  whitePlayer: _player('Gukesh, D'),
  blackPlayer: _player('Ding, Liren'),
  whiteTimeDisplay: '00:00',
  blackTimeDisplay: '00:00',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  whiteClockSeconds: 0,
  blackClockSeconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'round-8',
  tourId: 'total-chess',
  fen: 'r1bqkbnr/pppp1ppp/2n5/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR w KQkq - 2 3',
  pgn: _finished,
  lastMove: 'b8c6',
);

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
    ).createTemp('reveal-report-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
    await AppDatabase.instance.database;
  });

  tearDownAll(() async {
    await StockfishSingleton().disposeAsync();
    await AppDatabase.instance.close();
    await Supabase.instance.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  Future<bool> reportShownAfterOpen(
    WidgetTester tester, {
    required bool revealReportOnOpen,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
        return;
      }
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    final game = _finishedGame();
    final args = BoardTabGameArgs(
      gameId: game.gameId,
      pgn: _finished,
      label: 'Gukesh vs Ding',
      whiteName: game.whitePlayer.name,
      blackName: game.blackPlayer.name,
      sourceGame: game,
      eventGames: [TournamentGameSummary.fromGamesTourModel(game)],
      gameListSelectedId: game.gameId,
      revealReportOnOpen: revealReportOnOpen,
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
          gameStreamRepositoryProvider.overrideWithValue(_PollRepository(null)),
          desktopGameLikeCountProvider.overrideWith((ref, id) async => null),
          dateTimeProvider.overrideWith(
            (ref) => Stream<DateTime>.value(DateTime.now()),
          ),
          gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
          liveGameUpdateArrivalStreamProvider.overrideWith(
            (ref, id) =>
                const Stream<LiveStreamArrival<LiveGameUpdate?>>.empty(),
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
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final shown =
        tester
            .widget<NotationOpeningPanel>(find.byType(NotationOpeningPanel))
            .reportSelected;
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 31));
    }
    return shown;
  }

  testWidgets('pasted PGN supports editing, copying and saving', (
    tester,
  ) async {
    const comment =
        'White prepares d4 without committing to the usual Open Sicilian. '
        'That gives him more control over the opening, but the advanced '
        'e-pawn can become a target.';
    const pgn =
        '[Event "Clipboard study"]\n[Result "*"]\n\n'
        '1. e4 c5 2. c3 \$5 { [%clk 1:59:53] $comment } '
        '(2. Nf3 Nc6) 2... Nf6 *';
    final exactPgn = Platform.environment['CHESSEVER_TEST_COMMENT_PGN'];
    final pastedPgn =
        exactPgn == null ? pgn : File(exactPgn).readAsStringSync();
    String? copiedPgn;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': pastedPgn};
      if (call.method == 'Clipboard.setData') {
        copiedPgn = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1700, 1350);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopEntitlementProvider.overrideWithValue(
            DesktopEntitlementSnapshot.guest,
          ),
          subscriptionProvider.overrideWith(
            (_) => _Subscription(SubscriptionState()),
          ),
          boardSettingsProviderNew.overrideWith(_BoardSettings.new),
          engineSettingsProviderNew.overrideWith(_EngineSettings.new),
          keyboardShortcutsProvider.overrideWith(_Shortcuts.new),
          desktopGameLikeCountProvider.overrideWith((ref, id) async => null),
          desktopTabsProvider.overrideWith(
            (_) => DesktopTabsNotifier()..open(TabKind.board),
          ),
          boardAnalysisPreferencesProvider.overrideWith(_PausedAnalysis.new),
        ],
        child: const MaterialApp(home: Scaffold(body: BoardPane())),
      ),
    );
    Future<void> settleBoard() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    NotationLadderView notation() =>
        tester.widget<NotationLadderView>(find.byType(NotationLadderView));

    await settleBoard();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleBoard();
    expect(notation().game.mainline[2].comments!.join(), contains(comment));
    notation().onJump(const [2]);
    await settleBoard();
    Finder editorField() => find.descendant(
      of:
          find
              .ancestor(
                of: find.text('Comment after move'),
                matching: find.byType(Material),
              )
              .first,
      matching: find.byType(EditableText),
    );
    Future<EditableText> openEditor({bool viaMenu = false}) async {
      if (viaMenu) {
        final move = find.text('c3', findRichText: true).first;
        await tester.tapAt(
          tester.getCenter(move),
          buttons: kSecondaryMouseButton,
        );
        await settleBoard();
        await tester.tap(find.text('Comment after move'));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.semicolon);
      }
      await settleBoard();
      expect(find.text('Comment after move'), findsOneWidget);
      return tester.widget<EditableText>(editorField());
    }

    final editor = await openEditor(viaMenu: true);
    expect(editor.controller.text, comment);
    final original = notation().game;
    Iterable<Object?> variations(ChessGame game) => game.mainline.expand(
      (move) => (move.variations ?? []).map(
        (line) => line.map((move) => move.uci).toList(),
      ),
    );
    for (final text in ['My updated comment.', '']) {
      await tester.enterText(editorField(), text);
      await tester.tap(find.text('Save').last);
      await settleBoard();
      copiedPgn = null;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settleBoard();
      expect(copiedPgn, isNotNull, reason: 'User-pasted PGN must be copyable');
      final reopened = ChessGame.fromPgn('', copiedPgn!);
      final move = reopened.mainline[2];
      expect(move.clockTime, original.mainline[2].clockTime);
      expect(move.nags, original.mainline[2].nags);
      expect(
        reopened.mainline.map((move) => move.uci),
        original.mainline.map((move) => move.uci),
      );
      expect(variations(reopened), variations(original));
      expect(
        move.comments?.join() ?? '',
        text.isEmpty ? isNot(contains('My updated comment.')) : contains(text),
      );
      expect(exportGameToPgn(reopened), isNot(contains(comment)));
      expect((await openEditor()).controller.text, text);
    }
    await tester.tap(find.text('Cancel').last);
    await settleBoard();
    final savePath = '${directory.path}${Platform.pathSeparator}owned.pgn';
    final previousPicker = FilePickerPlatform.instance;
    final picker = _PgnFilePicker(savePath);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleBoard();
    expect(find.text('Save PGN to file'), findsOneWidget);
    await tester.tap(find.text('Choose file…'));
    await settleBoard();
    expect(picker.called, isTrue);
    final file = File(savePath);
    String diskPgn() => file.existsSync() ? file.readAsStringSync() : '';
    final end = original.metadata['Result']?.toString() ?? '*';
    for (var i = 0; i < 30 && !diskPgn().trimRight().endsWith(end); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(diskPgn().trimRight(), endsWith(end));
    final saved = ChessGame.fromPgn('', diskPgn());
    // Give the native write/flush completion a real event-loop turn before
    // tearing down the tab and deleting its temporary directory on Windows.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    expect(variations(saved), variations(original));
    expect(saved.mainline[2].clockTime, original.mainline[2].clockTime);
    expect(saved.mainline[2].nags, original.mainline[2].nags);
    expect(saved.mainline[2].comments?.join() ?? '', isNot(contains(comment)));
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 31));
    }
  });

  testWidgets('a game opened from Reports shows its report on its own', (
    tester,
  ) async {
    expect(
      await reportShownAfterOpen(tester, revealReportOnOpen: true),
      isTrue,
    );
  });

  testWidgets(
    'any other open keeps the report hidden until Report is pressed',
    (tester) async {
      expect(
        await reportShownAfterOpen(tester, revealReportOnOpen: false),
        isFalse,
      );
    },
  );

  testWidgets(
    'stepping to Next game from Reports keeps the report revealed and seeks to the next game story moment',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1600, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('A RenderFlex overflowed')) {
          return;
        }
        previousOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      final day = DateTime.utc(2026, 12, 15, 20, 0);
      final game1 = _finishedGame().copyWith(
        gameId: 'report-1',
        pgn: _finished,
        lastMoveTime: day,
        whitePlayer: _player('Gukesh, D').copyWith(rating: 2800),
        blackPlayer: _player('Ding, Liren').copyWith(rating: 2790),
      );
      final game2 = _finishedGame().copyWith(
        gameId: 'report-2',
        pgn: _finishedSecond,
        lastMoveTime: day,
        whitePlayer: _player('Carlsen, M').copyWith(rating: 2700),
        blackPlayer: _player('Nepomniachtchi, I').copyWith(rating: 2700),
      );
      final feedKey = ReportsQuery(types: const ['brilliant']);
      const storyPlies = <String, int>{'report-1': 3, 'report-2': 5};
      final summaries = [
        TournamentGameSummary.fromGamesTourModel(game1),
        TournamentGameSummary.fromGamesTourModel(game2),
      ];
      final tabs = DesktopTabsNotifier();
      final boardTabId = tabs.open(
        TabKind.board,
        title: 'Gukesh vs Ding',
        reuseExisting: false,
      );
      final initialArgs = BoardTabGameArgs(
        gameId: game1.gameId,
        pgn: _finished,
        label: 'Gukesh vs Ding',
        whiteName: game1.whitePlayer.name,
        blackName: game1.blackPlayer.name,
        sourceGame: game1,
        initialFen: reportInitialFenForGame(
          type: ReportGameType.brilliant,
          gameId: game1.gameId,
          pgn: _finished,
          storyPlies: storyPlies,
        ),
        revealReportOnOpen: true,
        reportStoryPlies: storyPlies,
        routeTitle: 'Reports · Brilliant',
        routeGames: summaries,
        routeGamesContinuation: BoardTabGamesContinuation.reports(feedKey),
        eventGames: [summaries.first],
        gameListSelectedId: game1.gameId,
      );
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
            desktopTabsProvider.overrideWith((_) => tabs),
            reportsRepositoryProvider.overrideWithValue(
              _StubReportsRepository(
                ReportsPage(items: [game1, game2], storyPlies: storyPlies),
              ),
            ),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{boardTabId: initialArgs},
            ),
            boardSettingsProviderNew.overrideWith(_BoardSettings.new),
            engineSettingsProviderNew.overrideWith(_EngineSettings.new),
            keyboardShortcutsProvider.overrideWith(_Shortcuts.new),
            boardAnalysisPreferencesProvider.overrideWith(_PausedAnalysis.new),
            gameStreamRepositoryProvider.overrideWithValue(
              _PollRepository(null),
            ),
            desktopGameLikeCountProvider.overrideWith((ref, id) async => null),
            dateTimeProvider.overrideWith(
              (ref) => Stream<DateTime>.value(DateTime.now()),
            ),
            gamesTourProvider.overrideWith((ref, tourId) => _IdleGames()),
            liveGameUpdateArrivalStreamProvider.overrideWith(
              (ref, id) =>
                  const Stream<LiveStreamArrival<LiveGameUpdate?>>.empty(),
            ),
            gameUpdatesBatchStreamProvider.overrideWith(
              (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(body: BoardPane(tabId: boardTabId)),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Game 1 opens revealed at one half-move before ply 3 -> move index 1.
      expect(
        tester
            .widget<NotationOpeningPanel>(find.byType(NotationOpeningPanel))
            .reportSelected,
        isTrue,
      );
      expect(
        tester
            .widget<NotationLadderView>(find.byType(NotationLadderView))
            .activePointer,
        const [1],
      );

      // Press Next game (>>).
      await tester.tap(find.byKey(const ValueKey('board-next-game')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(BoardPane)),
      );
      expect(
        container.read(boardTabGameArgsByTabIdProvider)[boardTabId]?.gameId,
        'report-2',
      );
      // Game 2 keeps the report revealed and lands one half-move before ply 5
      // -> move index 3 (after 2...e6), NOT at the starting position.
      expect(
        tester
            .widget<NotationOpeningPanel>(find.byType(NotationOpeningPanel))
            .reportSelected,
        isTrue,
      );
      expect(
        tester
            .widget<NotationLadderView>(find.byType(NotationLadderView))
            .activePointer,
        const [3],
      );

      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 31));
      }
    },
  );
}
