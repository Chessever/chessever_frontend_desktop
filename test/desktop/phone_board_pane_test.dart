import 'dart:async';
import 'dart:io';

import 'package:chessground/chessground.dart' as cg;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/auth/desktop_past_event_access.dart';
import 'package:chessever/desktop/state/board_eval.dart';
import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/desktop/state/phone_recent_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/event_rail_games.dart';
import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/widgets/engine_settings_popover.dart';
import 'package:chessever/desktop/widgets/engine_panel.dart';
import 'package:chessever/desktop/widgets/move_navigation_bar.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/notation_ladder_view.dart';
import 'package:chessever/desktop/widgets/phone_game_peek.dart';
import 'package:chessever/desktop/widgets/phone_notation_footer.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';

import 'support/phone_screenshots.dart';

const _tabId = 'fixture-phone-board';

class _BoardTabs extends DesktopTabsNotifier {
  _BoardTabs() {
    state = const DesktopTabsState(
      tabs: [DesktopTab(id: _tabId, kind: TabKind.board, title: 'Phone Open')],
      activeId: _tabId,
    );
  }
}

const _pgn =
    '[White "Carlsen, Magnus"]\n[Black "Nakamura, Hikaru"]\n'
    '[Result "1/2-1/2"]\n\n'
    '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} '
    '2. Nf3 {[%clk 0:00:57]} Nc6 {[%clk 0:00:56]} 1/2-1/2';

/// 120 plies, enough to scroll the notation on every phone.
const _longPgn =
    '[White "Carlsen, Magnus"]\n[Black "Nakamura, Hikaru"]\n'
    '[Result "*"]\n\n'
    '1. b3 h6 2. c3 Nf6 3. Qc2 g5 4. Qe4 d6 5. Qf5 e6 6. Nh3 Rh7 7. Qd5 Nfd7 8. Rg1 Ke7 9. Qd4 Nc6 10. a3 Qe8 11. d3 a6 12. Qh4 Kf6 13. a4 Na7 14. Ra2 Be7 15. b4 Qg8 16. Rd2 Qf8 17. d4 Qg7 18. Rd1 Nc6 19. Nf4 Na7 20. Qg3 h5 21. Rh1 Kf5 22. h3 Bd8 23. Qh4 Nc6 24. c4 Qe5 25. Bd2 Rh6 26. f3 Nf8 27. g3 Be7 28. Bc1 b5 29. e3 Kf6 30. Rd3 Rg6 31. Kd2 Qc5 32. Be2 Kf5 33. Ke1 Bf6 34. Rd2 Qe5 35. Rb2 Bd7 36. Na3 Rg7 37. Kf2 Nb8 38. Bf1 Qe4 39. Kg1 Qb1 40. Nd3 Ra7 41. Kg2 Be5 42. Kh2 Rb7 43. Nc2 Qa2 44. Be2 Ng6 45. f4 Rh7 46. Bd2 Qa3 47. c5 Nf8 48. Bc1 d5 49. Rb1 Qb2 50. Ra1 Qb3 51. Ba3 Rh8 52. a5 Rh6 53. Bf3 Bg7 54. Rae1 Qa2 55. Bd1 Ng6 56. Rhf1 Qb2 57. Rg1 Qc1 58. Be2 Ne7 59. Na1 Qc2 60. Ref1 Bh8 *';

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 2800,
  countryCode: '',
  team: null,
);

GamesTourModel _game() => GamesTourModel(
  gameId: 'phone-game',
  source: GameSource.supabase,
  whitePlayer: _player('Carlsen, Magnus'),
  blackPlayer: _player('Nakamura, Hikaru'),
  whiteTimeDisplay: '00:57',
  blackTimeDisplay: '00:56',
  whiteClockSeconds: 57,
  blackClockSeconds: 56,
  whiteClockCentiseconds: 5700,
  blackClockCentiseconds: 5600,
  gameStatus: GameStatus.draw,
  roundId: 'round',
  tourId: 'phone-tour',
  pgn: _pgn,
);

const _ruyFen =
    'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';

const _eventGames = [
  TournamentGameSummary(
    id: 'before',
    roundId: 'round',
    roundLabel: 'Round 7',
    boardNumber: 1,
    name: 'Before',
    tourId: 'phone-tour',
    whitePlayer: 'Firouzja, Alireza',
    blackPlayer: 'Gukesh, D',
    whiteTitle: 'GM',
    blackTitle: 'GM',
    whiteRating: 2760,
    blackRating: 2790,
    hasPgn: true,
    fen: _ruyFen,
  ),
  TournamentGameSummary(
    id: 'phone-game',
    roundId: 'round',
    roundLabel: 'Round 7',
    boardNumber: 2,
    name: 'Carlsen – Nakamura',
    tourId: 'phone-tour',
    fen: 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
    whitePlayer: 'Carlsen, Magnus',
    blackPlayer: 'Nakamura, Hikaru',
    hasPgn: true,
  ),
  TournamentGameSummary(
    id: 'after',
    roundId: 'round',
    roundLabel: 'Round 7',
    boardNumber: 3,
    name: 'After',
    pgn: '[White "Caruana, Fabiano"]\n[Black "So, Wesley"]\n\n1. d4 d5 *',
    tourId: 'phone-tour',
    whitePlayer: 'Caruana, Fabiano',
    blackPlayer: 'So, Wesley',
    whiteTitle: 'GM',
    whiteRating: 2795,
    blackRating: 2750,
    hasPgn: true,
    fen: 'rnbqkbnr/ppp1pppp/8/3p4/3P4/8/PPP1PPPP/RNBQKBNR w KQkq - 0 2',
  ),
];

class _PhoneRail extends EventRailGamesNotifier {
  _PhoneRail({this.initial = _eventGames, this.afterHydration});
  final List<TournamentGameSummary> initial;
  final List<TournamentGameSummary>? afterHydration;
  bool foreground = true;
  final hydrated = <int>[];

  @override
  Future<EventRailGamesState> build(EventRailGamesProviderKey arg) async =>
      EventRailGamesState(games: initial, hasMore: true);

  @override
  void setForeground(bool value) => foreground = value;
  @override
  void updateSelection(BoardTabEventGamesKey selection) {}
  @override
  Future<bool> ensureNavigationAdjacency(int delta) async {
    if (!foreground) return false;
    hydrated.add(delta);
    if (afterHydration != null) {
      state = AsyncData(EventRailGamesState(games: afterHydration!));
    }
    return true;
  }
}

Future<void> _pumpBoard(
  WidgetTester tester,
  Size size, {
  String pgn = _pgn,
  bool withEvent = false,
  ChessboardView source = ChessboardView.tour,
  bool phone = true,
  bool live = false,
  Future<bool>? classification,
  _PhoneRail? rail,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final args = BoardTabGameArgs(
    viewSource: source,
    gameId: 'phone-game',
    pgn: pgn,
    label: 'Carlsen – Nakamura',
    whiteName: 'Carlsen, Magnus',
    blackName: 'Nakamura, Hikaru',
    sourceGame:
        live
            ? _game().copyWith(gameStatus: GameStatus.ongoing, pgn: pgn)
            : classification == null
            ? _game()
            : _game().copyWith(gameDay: DateTime.utc(2026, 12, 10)),
    eventGames: withEvent ? rail?.initial ?? _eventGames : const [],
    eventGamesKey:
        rail == null
            ? null
            : const BoardTabEventGamesKey(
              tourId: 'phone-tour',
              selectedGameId: 'phone-game',
              selectedBoardNumber: 2,
              selectedRoundId: 'round',
            ),
    gameListSelectedId: withEvent ? 'phone-game' : null,
    tournamentTitle: withEvent ? 'Phone Open' : '',
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        desktopTabsProvider.overrideWith((_) => _BoardTabs()),
        if (rail != null) eventRailGamesProvider.overrideWith(() => rail),
        boardTabGameArgsByTabIdProvider.overrideWith((ref) => {_tabId: args}),
        desktopGameIsPastProvider.overrideWith(
          // The active board has a known date. The next pairing has only
          // a tour ID so its classification is still pending.
          (ref, key) => key.day == null ? classification ?? false : false,
        ),
        boardEvalProvider.overrideWith(_FixtureBoardEval.new),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        keyboardShortcutsProvider.overrideWith(_Shortcuts.new),
        liveGameUpdateArrivalStreamProvider.overrideWith(
          (ref, id) => const Stream.empty(),
        ),
        gameUpdatesBatchStreamProvider.overrideWith(
          (ref, key) => const Stream<Map<String, LiveGameUpdate>>.empty(),
        ),
      ],
      child: RepaintBoundary(
        key: phoneShotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          // The web build's theme: dark, with forui's Inter for text.
          theme: AppTheme.darkTheme.copyWith(
            textTheme: AppTheme.darkTheme.textTheme.apply(
              fontFamily: 'packages/forui/Inter',
            ),
          ),
          home: Scaffold(
            body: CompactWebLayout(
              enabled: phone,
              child: const BoardPane(tabId: _tabId),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

/// Realistic principal variations without starting a native engine in a
/// widget test. Keep the moves legal for the opening position shown here.
class _FixtureBoardEval extends BoardEvalNotifier {
  _FixtureBoardEval(Ref ref, String fen)
    : super(
        ref,
        fen,
        const BoardEvalConfig(
          enabled: false,
          searchTimeIndex: 0,
          principalVariationIndex: 0,
        ),
      ) {
    final emit = Timer(Duration.zero, () {
      if (!mounted || !fen.startsWith('rnbqkbnr/pppppppp/')) return;
      state = const BoardEvalState(
        pvs: [
          BoardPv(
            evaluation: .25,
            mate: null,
            moves: 'e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1',
          ),
          BoardPv(
            evaluation: .2,
            mate: null,
            moves: 'd2d4 g8f6 c2c4 e7e6 b1c3 f8b4',
          ),
        ],
        isEvaluating: false,
        depth: 22,
      );
    });
    ref.onDispose(emit.cancel);
  }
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
    ).createTemp('phone-board-');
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

  for (final size in const [Size(320, 568), Size(390, 664), Size(430, 740)]) {
    testWidgets('a phone browser shows the game on one screen at $size', (
      tester,
    ) async {
      await _pumpBoard(tester, size);

      expect(find.byType(PhoneGameLayout), findsOneWidget);
      expect(find.byType(PhoneGameAppBar), findsOneWidget);
      expect(find.byType(PhoneGameBottomBar), findsOneWidget);
      expect(find.text('Carlsen vs Nakamura'), findsOneWidget);
      // The bottom bar replaces the board's own move strip.
      expect(find.byType(MoveNavigationBar), findsNothing);

      // Pieces move by taps only.
      final board = find.byType(cg.Chessboard);
      expect(board.hitTestable(), findsOneWidget);
      expect(
        tester.widget<cg.Chessboard>(board).settings.pieceShiftMethod,
        cg.PieceShiftMethod.tapTwoSquares,
      );
      // The board fills most of the width: it gives a little room to the
      // moves under it on shorter phones, as the phone app does.
      expect(
        tester.getSize(board).width,
        greaterThanOrEqualTo(size.width * kPhoneGameMinBoardShare - 30),
      );

      // Notation sits on the same screen as the board (after a scroll on
      // the shortest phones).
      final analysis = find.byKey(const ValueKey('phone-game-analysis'));
      final barTop = tester.getTopLeft(find.byType(PhoneGameBottomBar)).dy;
      if (tester.getBottomLeft(analysis).dy > barTop + 1) {
        await tester.drag(board, const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(
        find.textContaining('Nf3', findRichText: true).hitTestable(),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);

      // The phone app's result marks, not a chip by the clock.
      expect(
        find.byKey(const ValueKey('phone-board-result-mark')),
        findsNWidgets(2),
      );
      expect(find.text('DRAW'), findsNothing);
      // The engine header leaves the switch and settings to the phone's bars
      // and menu.
      expect(find.byType(EngineSettingsPopover), findsNothing);
      expect(find.byTooltip('Pause all analysis'), findsNothing);
      expect(find.byTooltip('Resume analysis'), findsNothing);

      // A sideways swipe on the notation brings the Explorer, as on the
      // phone; the bottom bar's button brings the moves back.
      final pages = find.byKey(const ValueKey('phone-notation-pages'));
      await tester.fling(pages, const Offset(-300, 0), 1500);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<PageView>(pages).controller!.page, closeTo(1, .01));
      final explorerButton = find.byKey(const ValueKey('phone-game-explorer'));
      expect(tester.getSemantics(explorerButton).label, 'Hide Explorer');
      await tester.tap(explorerButton);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<PageView>(pages).controller!.page, closeTo(0, .01));

      // The arrows step through the game.
      final previous = find.byKey(const ValueKey('phone-game-previous'));
      await tester.tap(previous);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.longPress(previous);
      await tester.pump(const Duration(milliseconds: 300));
      final next = find.byKey(const ValueKey('phone-game-next'));
      await tester.tap(next);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  // PHONE_SHOTS_DIR=/tmp/shots flutter test test/desktop/phone_board_pane_test.dart
  final shots = Platform.environment['PHONE_SHOTS_DIR'];
  for (final size in const [
    Size(390, 664),
    Size(320, 568),
    Size(430, 850),
    Size(740, 360),
  ]) {
    for (final long in const [false, true]) {
      for (final engine in const [true, false]) {
        final name =
            'phone-${size.width.toInt()}x${size.height.toInt()}'
            '-${long ? 'long' : 'short'}-engine-${engine ? 'on' : 'off'}';
        testWidgets('screenshot $name', skip: shots == null, (tester) async {
          await tester.runAsync(loadPhoneFonts);
          await _pumpBoard(tester, size, pgn: long ? _longPgn : _pgn);
          if (!engine) {
            ProviderScope.containerOf(
              tester.element(find.byType(BoardPane)),
            ).read(boardAnalysisPreferencesProvider.notifier).setPaused(true);
          }
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await capturePhoneShot(tester, shots!, name);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  test('footer buttons keep the phone app\'s width and shrink to fit', () {
    expect(
      phoneNotationFooterButtonWidth(maxWidth: 366, count: 2),
      kPhoneNotationFooterButtonWidth,
    );
    expect(phoneNotationFooterButtonWidth(maxWidth: 250, count: 2), 120);
    expect(phoneNotationFooterButtonWidth(maxWidth: 100, count: 1), 100);
  });

  Finder notationScrollable() => find.descendant(
    of: find.byType(NotationLadderView),
    matching: find.byType(Scrollable),
  );

  testWidgets(
    'desktop playback returns to the live tip without taking up opening space',
    (tester) async {
      await _pumpBoard(
        tester,
        const Size(1536, 864),
        phone: false,
        withEvent: true,
        live: true,
        pgn:
            '[Event "Winter Masters"]\n[Round "7.2"]\n'
            '[ECO "A81"]\n[Opening "Dutch Defense: Fianchetto Attack"]\n'
            '[Result "*"]\n\n1. d4 f5 2. g3 Nf6 *',
      );
      final notation = find.byType(NotationLadderView);
      final last = find.byKey(const ValueKey('board-last-or-live'));
      final opening = find.text('Dutch Defense: Fianchetto Attack');
      final headerRect = tester.getRect(opening);
      tester.widget<NotationLadderView>(notation).onJump([0]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.getRect(opening), headerRect);
      expect(
        find.descendant(
          of: notation,
          matching: find.byIcon(Icons.sensors_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: last, matching: find.byIcon(Icons.sensors_rounded)),
        findsOneWidget,
      );
      await tester.tap(last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.widget<NotationLadderView>(notation).activePointer, [3]);
      expect(
        find.descendant(
          of: last,
          matching: find.byIcon(Icons.last_page_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(opening), headerRect);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'desktop replay keeps the report in notation and full board menu',
    (tester) async {
      if (shots != null) await tester.runAsync(loadPhoneFonts);
      await _pumpBoard(
        tester,
        const Size(1536, 864),
        withEvent: true,
        phone: false,
      );
      Finder control(String name) => find.byKey(ValueKey(name));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'desktop-replay');
      }
      final report = control('board-report');
      expect(find.text('Rd 7'), findsOneWidget);
      expect(find.text('Phone Open'), findsOneWidget);
      expect(
        find.descendant(of: notationScrollable(), matching: report),
        findsOneWidget,
      );
      for (final name in [
        'board-view-selector',
        'board-previous-game',
        'board-next-game',
        'board-explorer',
        'desktop-board-more-actions',
      ]) {
        expect(control(name).hitTestable(), findsOneWidget, reason: name);
      }
      expect(find.byType(EnginePanel), findsOneWidget);
      expect(
        find.byIcon(Icons.favorite_border_rounded).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(control('desktop-board-more-actions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      for (final label in [
        'Share Game',
        'Flip board',
        'Board focus',
        'Attach analysis video',
        'Copy PGN',
        'Copy FEN',
        'Save to library…',
        'Position setup',
        'Board settings',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tapAt(const Offset(2, 2));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );

  for (final size in const [Size(320, 568), Size(390, 664), Size(430, 850)]) {
    testWidgets('Report and Like come right after a short game at $size', (
      tester,
    ) async {
      await _pumpBoard(tester, size);
      final actions = find.byKey(const ValueKey('phone-notation-actions'));
      final report = find.byKey(const ValueKey('board-report'));
      // Inside the notation's own scroll, not a bar of their own.
      expect(
        find.descendant(of: notationScrollable(), matching: actions),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('phone-notation-footer')), findsNothing);
      expect(find.descendant(of: actions, matching: report), findsOneWidget);
      final buttons = find.descendant(
        of: actions,
        matching: find.byType(PhoneNotationFooterButton),
      );
      final count = buttons.evaluate().length;
      expect(count, inInclusiveRange(1, 2));
      for (var i = 0; i < count; i++) {
        final box = tester.getSize(buttons.at(i));
        expect(box.height, kPhoneNotationFooterButtonHeight);
        expect(box.width, lessThanOrEqualTo(kPhoneNotationFooterButtonWidth));
      }
      // Report first, Like second; the row is centred as one unit.
      final row = tester.getRect(actions);
      final first = tester.getRect(buttons.first);
      final last = tester.getRect(buttons.last);
      expect(first.left - row.left, closeTo(row.right - last.right, 1));
      expect(tester.getRect(report), first);
      if (count == 2) {
        expect(
          tester.getRect(find.byKey(const ValueKey('board-like-button'))),
          last,
        );
        expect(last.left - first.right, kPhoneNotationFooterGap);
      }
      // Directly under the moves of a short game, on screen.
      final lastMove = find.textContaining('Nc6', findRichText: true).last;
      expect(
        row.top - tester.getRect(lastMove).bottom,
        inInclusiveRange(0, 48),
      );
      if (size.height >= 850) {
        // A tall phone shows them under the moves without a scroll.
        expect(report.hitTestable(), findsOneWidget);
      }
      // Elsewhere the notation's own scroll brings them up (and, on the
      // shortest phones, the page's).
      final notation =
          tester.state<ScrollableState>(notationScrollable().first).position;
      notation.jumpTo(notation.maxScrollExtent);
      await tester.pump();
      final page = find.descendant(
        of: find.byKey(const ValueKey('phone-game-scroll')),
        matching: find.byType(Scrollable),
      );
      if (page.evaluate().isNotEmpty) {
        final position = tester.state<ScrollableState>(page.first).position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      expect(report.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // The open Explorer keeps its source and filters in the row under it.
      final pages = find.byKey(const ValueKey('phone-notation-pages'));
      await tester.fling(pages, const Offset(-300, 0), 1500);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const ValueKey('board-explorer-filters')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the phone keeps one report controller across analysis modes', (
    tester,
  ) async {
    await _pumpBoard(tester, const Size(390, 664));
    final engine = find.byType(EnginePanel, skipOffstage: false);
    final original = tester.state(engine);
    final report = find.byKey(const ValueKey('board-report'));
    final analysis = find.byKey(const ValueKey('phone-game-analysis'));
    final initialBoard = tester.getRect(find.byType(cg.Chessboard));
    expect(tester.widget<EnginePanel>(engine).reportVisible, isFalse);
    await tester.ensureVisible(report);
    await tester.pumpAndSettle();
    await tester.tap(report);
    // The local fixture has no account. The panel can show its normal
    // access notice, but choosing a layout must not start a second report.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(tester.widget<EnginePanel>(engine).reportVisible, isTrue);
    expect(tester.state(engine), same(original));
    expect(tester.getBottomLeft(analysis).dy, lessThanOrEqualTo(613));
    expect(find.byKey(const ValueKey('phone-report-close')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phone-report-close')));
    await tester.pumpAndSettle();
    expect(tester.widget<EnginePanel>(engine).reportVisible, isFalse);
    expect(tester.getRect(find.byType(cg.Chessboard)), initialBoard);
    final explorer = find.byKey(const ValueKey('phone-game-explorer'));
    for (var i = 0; i < 2; i++) {
      await tester.tap(explorer);
      await tester.pumpAndSettle();
      expect(tester.state(engine), same(original));
    }
    expect(report, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Report and Like scroll away with a long game\'s moves', (
    tester,
  ) async {
    await _pumpBoard(tester, const Size(390, 664), pgn: _longPgn);
    final scrollable = notationScrollable().first;
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(200));
    final actions = find.byKey(const ValueKey('phone-notation-actions'));
    final viewport = tester.getRect(scrollable);

    // At the start of the game the notation shows its first moves.
    await tester.longPress(find.byKey(const ValueKey('phone-game-previous')));
    await tester.pump(const Duration(milliseconds: 500));
    position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 500));
    // Below the visible moves at the top of the game.
    expect(tester.getRect(actions).top, greaterThan(viewport.bottom));
    expect(
      find.byKey(const ValueKey('board-report')).hitTestable(),
      findsNothing,
    );

    await tester.longPress(find.byKey(const ValueKey('phone-game-next')));
    await tester.pump(const Duration(milliseconds: 500));
    position.jumpTo(position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 500));
    // The last thing in the scroll, right under the final move, and whole
    // on screen once the moves are scrolled to their end.
    final button = tester.getRect(find.byKey(const ValueKey('board-report')));
    expect(button.bottom, lessThanOrEqualTo(viewport.bottom + .5));
    expect(button.top, greaterThanOrEqualTo(viewport.top - .5));
    expect(
      find.byKey(const ValueKey('board-report')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final phone in [true, false]) {
    testWidgets(
      'Home board opens the section card for both players (phone=$phone)',
      (tester) async {
        await _pumpBoard(
          tester,
          phone ? const Size(390, 664) : const Size(1536, 864),
          phone: phone,
          source: ChessboardView.forYou,
          withEvent: true,
        );
        final headers = find.byType(DesktopBoardPlayerHeader);
        final container = ProviderScope.containerOf(
          tester.element(headers.first),
          listen: false,
        );
        for (final header in [headers.first, headers.last]) {
          await tester.tap(header);
          await tester.pump();
          final active = container.read(desktopTabsProvider).active!;
          expect(active.kind, TabKind.playerScoreCard);
          expect(
            container
                .read(playerScoreCardContextByTabIdProvider)[active.id]
                ?.tourId,
            'phone-tour',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final inEvent in [true, false]) {
    testWidgets('board player tap follows event context ($inEvent)', (
      tester,
    ) async {
      await _pumpBoard(tester, const Size(390, 664), withEvent: inEvent);
      final header = find.byType(DesktopBoardPlayerHeader).first;
      final container = ProviderScope.containerOf(
        tester.element(header),
        listen: false,
      );
      await tester.tap(header);
      await tester.pump(const Duration(milliseconds: 500));
      final active = container.read(desktopTabsProvider).active!;
      expect(
        active.kind,
        inEvent ? TabKind.playerScoreCard : TabKind.playerProfile,
      );
      if (inEvent) {
        expect(
          container
              .read(playerScoreCardContextByTabIdProvider)[active.id]
              ?.tourId,
          'phone-tour',
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final size in const [Size(390, 664), Size(320, 568), Size(740, 360)]) {
    testWidgets('title opens centred round boards at $size', (tester) async {
      if (shots != null) await tester.runAsync(loadPhoneFonts);
      await _pumpBoard(tester, size, withEvent: true);
      await tester.tap(find.byKey(const ValueKey('phone-game-title')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (shots != null) {
        await capturePhoneShot(tester, shots, 'picker-${size.width.toInt()}');
      }
      final selected = find.byKey(const ValueKey('phone-pick-phone-game'));
      final list = find.byKey(const ValueKey('phone-round-boards'));
      expect(
        tester.getCenter(selected).dx,
        closeTo(tester.getCenter(list).dx, 1),
      );
      expect(find.byType(cg.StaticChessboard), findsAtLeast(2));
      expect(tester.takeException(), isNull);
      await tester.tap(selected);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(list, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  test(
    'last game is limited to the most recent matching tour in this event',
    () {
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      final recent = scope.read(phoneRecentGamesProvider.notifier);
      List<PhoneGameVisit> visits() => scope.read(phoneRecentGamesProvider);
      final open = _game();
      recent.opened('phone-tour', 'previous-game');
      recent.opened('phone-tour', 'phone-game');
      recent.opened('elsewhere', 'phone-game');
      expect(visits(), hasLength(2));
      expect(lastPhoneEventGame(visits(), [open]), same(open));
      recent.opened('phone-tour', 'different');
      expect(lastPhoneEventGame(visits(), [open]), isNull);
      recent.opened('', 'no event');
      expect(visits(), hasLength(2));
      for (var i = 0; i < 20; i++) {
        recent.opened('event-$i', 'id-$i');
      }
      expect(visits(), hasLength(16));
      expect(visits().first.gameId, 'id-19');
    },
  );

  testWidgets(
    'a neighbour in the same round stays hidden until its own access check',
    (tester) async {
      final decision = Completer<bool>();
      await _pumpBoard(
        tester,
        const Size(390, 664),
        withEvent: true,
        classification: decision.future,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(cg.Chessboard)),
      );
      await gesture.moveBy(const Offset(-38, 0));
      await gesture.moveBy(const Offset(-95, 0));
      await tester.pump();
      final preview = find.byKey(const ValueKey('phone-game-peek-preview'));
      final position = find.descendant(
        of: preview,
        matching: find.byType(cg.StaticChessboard),
      );
      expect(preview, findsOneWidget);
      expect(position, findsNothing);
      decision.complete(false);
      await tester.pump();
      await tester.pump();
      expect(position, findsOneWidget);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.text('Carlsen vs Nakamura'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'after dismissing the picker a swipe hydrates and replaces the active game',
    (tester) async {
      final rail = _PhoneRail();
      await _pumpBoard(
        tester,
        const Size(390, 664),
        withEvent: true,
        rail: rail,
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(BoardPane)),
        listen: false,
      );
      await tester.tap(find.byKey(const ValueKey('phone-game-title')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('phone-pick-after')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('phone-pick-phone-game')));
      await tester.pumpAndSettle();
      expect(rail.foreground, isTrue);
      expect(find.byType(cg.StaticChessboard), findsNothing);
      await tester.fling(
        find.byType(cg.Chessboard),
        const Offset(-240, 0),
        1100,
      );
      await tester.pumpAndSettle();
      expect(rail.hydrated, [1]);
      expect(
        scope.read(boardTabGameArgsByTabIdProvider)[_tabId]?.gameId,
        'after',
      );
      expect(scope.read(desktopTabsProvider).tabs, hasLength(1));
      expect(find.text('Caruana vs So'), findsOneWidget);
      expect(scope.read(phoneRecentGamesProvider).first.gameId, 'after');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a finger scrolls the round boards without leaving the game', (
    tester,
  ) async {
    await _pumpBoard(
      tester,
      const Size(390, 664),
      withEvent: true,
      rail: _PhoneRail(),
    );
    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('phone-round-boards'));
    double offset() =>
        tester
            .state<ScrollableState>(
              find.descendant(of: strip, matching: find.byType(Scrollable)),
            )
            .position
            .pixels;
    final start = offset();
    final finger = await tester.startGesture(
      tester.getCenter(strip),
      kind: PointerDeviceKind.touch,
    );
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(-15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(offset(), greaterThan(start + 60));
    expect(strip, findsOneWidget);
    expect(find.text('Carlsen vs Nakamura'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('choosing another thumbnail closes the picker on that board', (
    tester,
  ) async {
    await _pumpBoard(
      tester,
      const Size(390, 664),
      withEvent: true,
      rail: _PhoneRail(),
    );
    await tester.tap(find.byKey(const ValueKey('phone-game-title')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('phone-round-boards')),
      const Offset(-170, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phone-pick-after')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('phone-round-boards')), findsNothing);
    expect(find.text('Caruana vs So'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a gap in the round stays neutral until the adjacent game loads',
    (tester) async {
      const distant = TournamentGameSummary(
        id: 'distant',
        name: 'Distant board',
        whitePlayer: 'Distant, Player',
        blackPlayer: 'Other, Player',
        tourId: 'phone-tour',
        roundId: 'round',
        boardNumber: 8,
        hasPgn: true,
        fen: _ruyFen,
      );
      final rail = _PhoneRail(
        initial: [_eventGames[1], distant],
        afterHydration: [..._eventGames, distant],
      );
      await _pumpBoard(
        tester,
        const Size(390, 664),
        withEvent: true,
        rail: rail,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(cg.Chessboard)),
      );
      await gesture.moveBy(const Offset(-38, 0));
      await gesture.moveBy(const Offset(-135, 0));
      await tester.pump();
      expect(find.text('Next game'), findsWidgets);
      expect(find.byType(cg.StaticChessboard), findsNothing);
      expect(rail.hydrated, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(rail.hydrated, [1]);
      expect(find.text('Caruana vs So'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a swipe shows the next game still, under the finger', (
    tester,
  ) async {
    if (shots != null) await tester.runAsync(loadPhoneFonts);
    await _pumpBoard(tester, const Size(390, 664), withEvent: true);
    final swipe = find.byKey(const ValueKey('phone-game-swipe'));
    expect(swipe, findsOneWidget);
    final liveBoard = find.byType(cg.Chessboard);
    final start = tester.getCenter(liveBoard);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-110, 0));
    await tester.pump();
    await tester.pump();
    if (shots != null) await capturePhoneShot(tester, shots, 'swipe');
    final preview = find.byKey(const ValueKey('phone-game-peek-preview'));
    expect(preview, findsOneWidget);
    expect(
      find.descendant(of: preview, matching: find.text('Caruana, Fabiano')),
      findsOneWidget,
    );
    // A still picture: no live board, no engine, under the finger's side.
    expect(
      find.descendant(of: preview, matching: find.byType(cg.StaticChessboard)),
      findsOneWidget,
    );
    expect(find.byType(cg.Chessboard), findsOneWidget);
    expect(tester.getCenter(liveBoard).dx, closeTo(start.dx - 140, 2));
    final adjacent = find.descendant(
      of: preview,
      matching: find.byType(cg.StaticChessboard),
    );
    expect(
      tester.getSize(adjacent).width,
      closeTo(tester.getSize(liveBoard).width, 1),
    );
    expect(tester.getCenter(adjacent).dy, closeTo(start.dy, 1));
    expect(
      tester.getCenter(adjacent).dx - tester.getCenter(liveBoard).dx,
      closeTo(390, 1),
    );
    // Carried back: nothing opens.
    await gesture.moveBy(const Offset(130, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.getCenter(liveBoard).dx, closeTo(start.dx, .5));
    expect(find.text('Carlsen vs Nakamura'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final access in PeekedEventGameAccess.values) {
    testWidgets('a swipe preview shows a position only when free ($access)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            boardSettingsProviderNew.overrideWith(_BoardSettings.new),
          ],
          child: MaterialApp(
            home: SizedBox(
              width: 390,
              height: 480,
              child: PhoneGamePeekPreview(
                game: _eventGames.last,
                access: access,
                flipped: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final open = access == PeekedEventGameAccess.open;
      expect(
        find.byType(cg.StaticChessboard),
        open ? findsOneWidget : findsNothing,
      );
      expect(
        find.byIcon(FIcons.lock),
        access == PeekedEventGameAccess.locked ? findsOneWidget : findsNothing,
      );
      // The players are what the games list already shows.
      expect(find.text('So, Wesley'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('desktop widths keep the desktop board', (tester) async {
    await _pumpBoard(tester, const Size(1400, 900));
    expect(find.byType(PhoneGameLayout), findsNothing);
    // A finished desktop game reuses the report button under the moves.
    // Like remains in the desktop replay row.
    final footer = find.byType(PhoneNotationFooterActions);
    expect(
      find.descendant(
        of: footer,
        matching: find.byKey(const ValueKey('board-report')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: footer,
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
      findsNothing,
    );
    final board = find.byType(cg.Chessboard);
    expect(
      tester.widget<cg.Chessboard>(board).settings.pieceShiftMethod,
      cg.PieceShiftMethod.either,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(soundEnabled: false);
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineGauge: true, showEngineAnalysis: true);
}

class _Shortcuts extends KeyboardShortcutsNotifier {
  @override
  Future<BoardShortcutMap> build() async =>
      BoardShortcutMap(defaultBoardShortcuts());
}
