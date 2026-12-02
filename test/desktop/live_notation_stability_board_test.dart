import 'dart:async';
import 'dart:io';

import 'package:chessever/desktop/auth/desktop_access_providers.dart';
import 'package:chessever/desktop/auth/desktop_entitlement_snapshot.dart';
import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/desktop_board_access_gate.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/toby/what_toby_thinks.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// A live World Championship row, the way it alternates during a game: the
// broadcast ingester's bare write of a new move (clocks only), then 1-3 s later
// the analysis service's rewrite of the same moves with each move's ChessEver
// class, its paired verdict, `[%eval]` and the report stamp.
const _head =
    '[Event "FIDE World Championship 2026"]\n'
    '[Site "https://lichess.org/broadcast/wcc/game-7/abcdEFGH/ijklMNOP"]\n'
    '[Round "7"]\n'
    '[White "Gukesh, D"]\n[Black "Ding, Liren"]\n[Result "*"]\n';

const _sans = <String>['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5'];

const _book = <int, List<int>>{
  0: [247],
  1: [247],
  2: [247],
  3: [247],
  4: [247],
};

const _evals = <String>[
  '0.2',
  '0.3',
  '0.25',
  '0.3',
  '0.3',
  '0.35',
  '0.3',
  '0.3',
];

/// One write of the row: [plies] moves, each with the NAGs [nags] gives it.
/// An annotated write is the report's (evals and the stamp); a raw one is the
/// feed's, clocks only.
({String pgn, String fen, String uci}) _row(
  int plies, {
  required bool annotated,
  Map<int, List<int>> nags = const {},
}) {
  Position position = Chess.initial;
  final buffer = StringBuffer(_head);
  if (annotated) buffer.write('[ChessEverReport "v1 r$plies"]\n');
  buffer.write('\n');
  var uci = '';
  for (var i = 0; i < plies; i++) {
    final move = position.parseSan(_sans[i])!;
    uci = move.uci;
    position = position.play(move);
    if (i.isEven) buffer.write('${i ~/ 2 + 1}. ');
    buffer.write(_sans[i]);
    for (final nag in nags[i] ?? const <int>[]) {
      buffer.write(' \$$nag');
    }
    final clock = '1:${(59 - i).toString().padLeft(2, '0')}:00';
    buffer.write(
      annotated
          ? ' { [%eval ${_evals[i]}] [%clk $clock] } '
          : ' { [%clk $clock] } ',
    );
  }
  buffer.write('*');
  return (pgn: buffer.toString(), fen: position.fen, uci: uci);
}

final _moveTime = DateTime.now().toUtc().subtract(const Duration(minutes: 5));

LiveGameUpdate _update(
  int plies, {
  required bool annotated,
  Map<int, List<int>> nags = const {},
}) {
  final row = _row(plies, annotated: annotated, nags: nags);
  return LiveGameUpdate(
    gameId: 'wcc-g7',
    pgn: row.pgn,
    fen: row.fen,
    lastMove: row.uci,
    lastMoveTime:
        _moveTime.add(Duration(seconds: plies * 10)).toIso8601String(),
    lastClockWhite: 7190,
    lastClockBlack: 7180,
    status: 'live',
    players: [
      {'name': 'Gukesh, D', 'fed': 'IND', 'rating': 2780, 'clock': 719000},
      {'name': 'Ding, Liren', 'fed': 'CHN', 'rating': 2730, 'clock': 718000},
    ],
    isFullRow: true,
  );
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: 'IND',
  title: 'GM',
  rating: 2750,
  countryCode: 'IND',
  team: null,
);

GamesTourModel _seedGame() {
  final row = _row(5, annotated: false);
  return GamesTourModel(
    gameId: 'wcc-g7',
    source: GameSource.supabase,
    whitePlayer: _player('Gukesh, D'),
    blackPlayer: _player('Ding, Liren'),
    whiteTimeDisplay: '01:55',
    blackTimeDisplay: '01:55',
    whiteClockCentiseconds: 690000,
    blackClockCentiseconds: 690000,
    whiteClockSeconds: 6900,
    blackClockSeconds: 6900,
    gameStatus: GameStatus.ongoing,
    roundId: 'round-7',
    tourId: 'wcc',
    fen: row.fen,
    pgn: row.pgn,
    lastMove: row.uci,
    lastMoveTime: _moveTime,
  );
}

class _PollRepository extends GameStreamRepository {
  _PollRepository();

  LiveGameUpdate? update;

  @override
  Future<LiveGameUpdate?> fetchCurrentLiveGameUpdate(String gameId) async =>
      update;
}

class _BoardSettings extends BoardSettingsNotifierNew {
  _BoardSettings(this.inline);

  final bool inline;

  @override
  Future<BoardSettingsNew> build() async =>
      BoardSettingsNew(showEvaluationBar: false, notationInline: inline);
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
}

class _Subscription extends SubscriptionNotifier {
  _Subscription(super.state) : super.stub();
}

/// One move token of the notation: the SAN's paragraph inside its chip.
Finder _san(String san) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == san,
);

Finder _chipOf(String san) => find.ancestor(
  of: _san(san),
  matching: find.byWidgetPredicate(
    (widget) => widget.runtimeType.toString() == '_LadderChip',
  ),
);

/// Every move-quality mark the notation and the board paint right now.
List<String> _qualityMarks(WidgetTester tester) {
  final marks = <String>[];
  for (final element in find.byType(SvgPicture).evaluate()) {
    final picture = element.widget as SvgPicture;
    final loader = picture.bytesLoader;
    if (loader is SvgAssetLoader) marks.add(loader.assetName);
  }
  for (final element in find.byType(Text).evaluate()) {
    final text = (element.widget as Text).data;
    if (text != null &&
        const {'?!', '?', '??', '!', '!!', '!?'}.contains(text)) {
      marks.add(text);
    }
  }
  return marks;
}

const _tab = 'tournaments-default';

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
    ).createTemp('live-notation-stability-');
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

  for (final inline in <bool>[true, false]) {
    testWidgets(
      'live writes update the ${inline ? 'inline' : 'column'} notation in '
      'place, without layout shift or marks the report did not make',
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
        final repository = _PollRepository();
        var sequence = 0;
        late ProviderContainer container;
        BoardPaneSession session() =>
            container.read(boardPaneSessionByTabIdProvider)[_tab]!;

        // Recorded the first time each move is on screen, then held fixed.
        final chips = <String, State>{};
        final sizes = <String, Size>{};
        final places = <String, Offset>{};
        late State ladder;
        late State engine;
        late State board;
        late double scroll;
        double notationScroll() =>
            tester
                .state<ScrollableState>(
                  find
                      .descendant(
                        of: find.byType(NotationLadderView),
                        matching: find.byType(Scrollable),
                      )
                      .first,
                )
                .position
                .pixels;

        void checkFrame(String label) {
          expect(
            tester.state(find.byType(NotationLadderView)),
            same(ladder),
            reason: 'notation remounted on $label',
          );
          expect(
            tester.state(find.byType(EnginePanel)),
            same(engine),
            reason: 'engine panel remounted on $label',
          );
          expect(
            tester.state(find.byType(DesktopChessBoard)),
            same(board),
            reason: 'board remounted on $label',
          );
          expect(notationScroll(), scroll, reason: 'scrolled on $label');
          for (final san in chips.keys) {
            expect(_chipOf(san), findsOneWidget, reason: '$san on $label');
            expect(
              tester.state(_chipOf(san)),
              same(chips[san]),
              reason: '$san remounted on $label',
            );
            expect(
              tester.getSize(_chipOf(san)),
              sizes[san],
              reason: '$san resized on $label',
            );
            expect(
              tester.getTopLeft(_chipOf(san)),
              places[san],
              reason: '$san moved on $label',
            );
          }
          final marks = _qualityMarks(tester);
          expect(
            marks.where(
              (mark) => mark == '?!' || mark.endsWith('/inaccuracy.svg'),
            ),
            isEmpty,
            reason: 'a ?! no report made on $label: $marks',
          );
        }

        void record() {
          for (final san in _sans) {
            if (chips.containsKey(san) || _chipOf(san).evaluate().isEmpty) {
              continue;
            }
            chips[san] = tester.state(_chipOf(san));
            sizes[san] = tester.getSize(_chipOf(san));
            places[san] = tester.getTopLeft(_chipOf(san));
          }
        }

        Future<void> deliver(LiveGameUpdate update, String label) async {
          repository.update = update;
          arrivals.add(
            LiveStreamArrival<LiveGameUpdate?>(
              value: update,
              sessionEpoch: 0,
              sequence: ++sequence,
              isFallback: false,
            ),
          );
          // Every frame of the write, not only where it settles.
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            checkFrame('$label frame $i');
          }
          record();
        }

        final game = _seedGame();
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
                (ref) => <String, BoardTabGameArgs>{_tab: args},
              ),
              boardSettingsProviderNew.overrideWith(
                () => _BoardSettings(inline),
              ),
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
                  home: Scaffold(body: BoardPane(tabId: _tab)),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        repository.update = _update(5, annotated: false);
        arrivals.add(
          LiveStreamArrival<LiveGameUpdate?>(
            value: repository.update,
            sessionEpoch: 0,
            sequence: ++sequence,
            isFallback: false,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(session().game.mainline.map((m) => m.san), _sans.take(5));

        // The reader steps back to 2...e6 and stays there while the game
        // goes on.
        await tester.tap(_san('e6'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(session().pointer, const <int>[3]);

        ladder = tester.state(find.byType(NotationLadderView));
        engine = tester.state(find.byType(EnginePanel));
        board = tester.state(find.byType(DesktopChessBoard));
        scroll = notationScroll();
        record();

        // Book through 3.Nc3; 3...Nf6 gets a class, loses it, and the feed's
        // bare writes carry a `?!` on it that no report made.
        await deliver(_update(5, annotated: true, nags: _book), 'report 5');
        await deliver(_update(6, annotated: false), 'feed 6');
        await deliver(
          _update(
            6,
            annotated: true,
            nags: {
              ..._book,
              5: [1, 242],
            },
          ),
          'report 6',
        );
        await deliver(
          _update(
            7,
            annotated: false,
            nags: {
              5: [6],
            },
          ),
          'feed 7',
        );
        await deliver(
          _update(
            7,
            annotated: true,
            nags: {
              ..._book,
              6: [1, 241],
            },
          ),
          'report 7',
        );
        // The newest move arrives with no eval, the move before it with a bare
        // `?!` and no class to carry.
        await deliver(
          _update(
            8,
            annotated: false,
            nags: {
              5: [6],
            },
          ),
          'feed 8',
        );
        await deliver(
          _update(
            8,
            annotated: true,
            nags: {
              ..._book,
              6: [1, 241],
              7: [4, 246],
            },
          ),
          'report 8',
        );

        expect(chips.keys, _sans);
        expect(session().pointer, const <int>[3]);

        // Only the server judges this game: the notation hides bare
        // verdicts, Toby's guesses take no class, and the report pane neither
        // runs a report (local Stockfish or on demand) nor paints one.
        expect(
          tester
              .widget<NotationLadderView>(find.byType(NotationLadderView))
              .serverMoveQualityOnly,
          isTrue,
        );
        final enginePanel = tester.widget<EnginePanel>(
          find.byType(EnginePanel),
        );
        expect(enginePanel.reportLiveGame, isTrue);
        expect(enginePanel.reportServerOnly, isTrue);
        final toby = enginePanel.toby ?? enginePanel.tobyArrowsOnly;
        expect(toby, isA<WhatTobyThinks>());
        expect((toby! as WhatTobyThinks).showMoveClasses, isFalse);
        expect(session().game.mainline[7].nags, <int>[4, 246]);
        expect(
          _qualityMarks(tester),
          containsAll(<String>[
            'assets/svgs/book.svg',
            'assets/svgs/good.svg',
            'assets/svgs/blunder.svg',
          ]),
        );

        await tester.pumpWidget(const SizedBox());
        // Let the engine's readiness timeouts from the unmounted board expire.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 31));
        }
      },
    );
  }
}
