// A game you play looks like a game you watch: the play board draws the
// watching board's player rows and clock capsule, and nothing sits on its
// squares. With PLAY_PREVIEW_DIR set, it also writes PNGs of the play board
// at 1280, 768 and 375 px, and the watching board's player rows next to the
// play board's, for design review:
//
//   PLAY_PREVIEW_DIR=/tmp/play flutter test \
//     test/desktop/play_watch_parity_test.dart
import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/panes/play_active_game.dart';
import 'package:chessever/desktop/services/play/bot_identity.dart';
import 'package:chessever/desktop/services/play/play_live_move_classifier.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/play_live_move_judgements.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/widgets/board_3d/desktop_board_3d.dart';
import 'package:chessever/desktop/widgets/board_clock_capsule.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/revenue_cat_service/subscribe_state.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _tabId = 'play-watch-parity';
const _shot = ValueKey('play-shot');
final _outDir = io.Platform.environment['PLAY_PREVIEW_DIR'];

const _bot = BotIdentity(
  firstName: 'Test',
  lastName: 'Bot',
  countryCode: 'US',
  elo: 1500,
);

PlaySessionArgs _args() => const PlaySessionArgs(
  config: PlayConfig(
    engine: BotEngineKind.stockfish,
    elo: 1500,
    category: TimeControlCategory.blitz,
    baseSeconds: 180,
    incrementSeconds: 2,
    color: PlayColorChoice.white,
    startClockImmediately: false,
    startingFen: null,
    startingMovesUci: <String>[],
  ),
  engineBinaryPath: '/no-engine-needed',
  botIdentity: _bot,
);

Future<void> _loadFonts() async {
  if (_outDir == null) return;
  final inter = FontLoader(FThemes.zinc.dark.typography.defaultFontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(
      rootBundle.load('packages/forui/assets/fonts/inter/Inter-$weight.ttf'),
    );
  }
  await inter.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

ThemeData get _theme => AppTheme.darkTheme.copyWith(
  textTheme: AppTheme.darkTheme.textTheme.apply(
    fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
  ),
);

Widget _frame(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: _theme,
  home: Scaffold(
    backgroundColor: kBackgroundColor,
    body: DefaultTextStyle.merge(
      style: TextStyle(
        fontFamily: FThemes.zinc.dark.typography.defaultFontFamily,
      ),
      child: FTheme(
        data: FThemes.zinc.dark,
        child: RepaintBoundary(
          key: _shot,
          child: ColoredBox(color: kBackgroundColor, child: child),
        ),
      ),
    ),
  ),
);

/// Pumps the live game in a [width] × [height] window and returns its
/// container. The container belongs to the tree, so the clock's timer dies
/// with it.
Future<ProviderContainer> _pumpGame(
  WidgetTester tester, {
  double width = 1440,
  double height = 900,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playSessionBootEngineProvider.overrideWithValue(false),
        // A finished game would otherwise start a real analysis engine.
        playLiveMoveJudgementsProvider.overrideWith(
          (_, _) => PlayLiveMoveClassifier(openEvaluator: () async => null),
        ),
        // A member: the game is admitted with its own clock and colour, not
        // the inert fallback's.
        subscriptionProvider.overrideWith(
          (_) =>
              SubscriptionNotifier.stub(SubscriptionState(isSubscribed: true)),
        ),
        playSessionArgsByTabIdProvider.overrideWith(
          (ref) => <String, PlaySessionArgs>{_tabId: _args()},
        ),
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return _frame(
            CompactWebLayout(
              enabled: width < 700,
              child: const PlayActiveGameView(tabId: _tabId),
            ),
          );
        },
      ),
    ),
  );
  // Drain the board-size preference read's timeout timer (no pumpAndSettle:
  // the session clock ticker would never settle).
  await tester.pump(const Duration(seconds: 5));
  return container;
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = _outDir;
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    io.Directory(dir).createSync(recursive: true);
    io.File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

PlaySessionNotifier _session(ProviderContainer container) =>
    container.read(playSessionProviderFor(_tabId).notifier);

PlaySessionState _state(ProviderContainer container) =>
    container.read(playSessionProviderFor(_tabId));

BoardClockCapsule _clock(WidgetTester tester, Side side) => tester
    .widget<BoardClockCapsule>(find.byKey(ValueKey('play-clock-${side.name}')));

Offset _square(WidgetTester tester, Square square) {
  final rect = tester.getRect(find.byType(DesktopChessBoard));
  final size = rect.width / 8;
  return rect.topLeft +
      Offset((square.file + 0.5) * size, (7 - square.rank + 0.5) * size);
}

void main() {
  setUpAll(_loadFonts);

  test('a play clock reads like the watching board clock', () {
    expect(formatPlayBoardClock(180000), '03:00');
    expect(formatPlayBoardClock(179400), '02:59');
    expect(formatPlayBoardClock(5400000), '1:30:00');
    expect(formatPlayBoardClock(59999), '00:59');
    expect(formatPlayBoardClock(10000), '00:10');
    // Its last ten seconds count tenths.
    expect(formatPlayBoardClock(9400), '00:09.4');
    expect(formatPlayBoardClock(-5), '00:00.0');
  });

  for (final (label, width, height) in [
    ('1280', 1280.0, 800.0),
    ('768', 768.0, 1024.0),
    ('375', 375.0, 812.0),
  ]) {
    testWidgets('at $label px nothing sits on the board squares', (
      tester,
    ) async {
      await _pumpGame(tester, width: width, height: height);
      final board = tester.getRect(find.byType(DesktopChessBoard));
      expect(board.width, greaterThan(200));
      // The board view choice (2D / 3D) is in the rail, never on the board.
      for (final element in find.byType(DesktopBoardViewSelector).evaluate()) {
        final selector = element.widget as DesktopBoardViewSelector;
        expect(selector.toolbar, isTrue);
        final box = element.renderObject! as RenderBox;
        if (!box.hasSize || box.size.isEmpty) continue;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(rect.overlaps(board), isFalse, reason: '$rect over $board');
      }
      expect(find.text('View'), findsNothing);
      expect(find.text('2D'), findsNothing);
      // Both clocks are the watching board's capsule, outside the squares.
      for (final side in Side.values) {
        final clock = find.byKey(ValueKey('play-clock-${side.name}'));
        expect(clock, findsOneWidget);
        expect(tester.getRect(clock).overlaps(board), isFalse);
      }
      expect(find.text('03:00'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await _capture(tester, 'play-$label');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }

  testWidgets('the board view choice sits with Flip and Share', (tester) async {
    await _pumpGame(tester);
    final selector = find.byKey(const ValueKey('play-board-view-selector'));
    expect(selector, findsOneWidget);
    expect(
      tester.widget<DesktopBoardViewSelector>(selector).workspace,
      playBoardPresentationWorkspace(_tabId),
    );
    final board = tester.widget<DesktopChessBoard>(
      find.byType(DesktopChessBoard),
    );
    expect(board.showInlineViewSelector, isFalse);
  });

  testWidgets('a move, the clocks ticking and the game ending', (tester) async {
    final container = await _pumpGame(tester);
    // Before the first move no clock runs.
    expect(_clock(tester, Side.white).isToMove, isFalse);
    expect(_clock(tester, Side.black).isToMove, isFalse);

    // e2-e4 on the board, click and click.
    await tester.tapAt(_square(tester, Square.e2));
    await tester.pump();
    await tester.tapAt(_square(tester, Square.e4));
    await tester.pump();
    expect(_state(container).history, ['e2e4']);
    // White's increment lands; Black's clock runs and is the accent one.
    expect(find.text('03:02'), findsOneWidget);
    expect(_clock(tester, Side.black).isToMove, isTrue);
    expect(_clock(tester, Side.white).isToMove, isFalse);

    // The clock reads the wall clock: let half a second pass, and the
    // running clock drops below three minutes.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // A slow runner can cross another whole second before the frame lands.
    final remaining = _state(container).blackMillis;
    expect(remaining, inExclusiveRange(0, 180000));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('play-clock-black')),
        matching: find.text(formatPlayBoardClock(remaining)),
      ),
      findsOneWidget,
    );
    expect(find.text('03:02'), findsOneWidget);

    // Resigning ends the game: the watching board's result segments, and
    // no clock is the one to move.
    _session(container).resign();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_state(container).isGameOver, isTrue);
    expect(find.text('LOST'), findsOneWidget);
    expect(find.text('WON'), findsOneWidget);
    expect(_clock(tester, Side.white).isToMove, isFalse);
    expect(_clock(tester, Side.black).isToMove, isFalse);
    expect(_clock(tester, Side.white).result?.label, 'LOST');
    await _capture(tester, 'play-1440-finished');
    // Let the game's end settle (the record, the post-game timers).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('light board clocks and final results remain readable', (
    tester,
  ) async {
    for (final result in <DesktopBoardPlayerResult?>[
      null,
      ...DesktopBoardPlayerResult.values,
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => Center(
                    child: BoardClockCapsule(
                      isToMove: result == null,
                      urgent: result == null,
                      result:
                          result == null
                              ? null
                              : boardClockResultFor(context, result),
                      clockBuilder: _digits,
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final segment = find.byKey(
        Key(
          result == null
              ? 'desktop-board-clock-segment'
              : 'desktop-board-result-status',
        ),
      );
      final label = tester.widget<Text>(
        find.descendant(of: segment, matching: find.byType(Text)),
      );
      final background = Color.alphaBlend(
        tester.widget<Container>(segment).color!,
        ChessColors.light.background,
      );
      final ink = Color.alphaBlend(label.style!.color!, background);
      final a = ink.computeLuminance() + .05;
      final b = background.computeLuminance() + .05;
      expect(
        a > b ? a / b : b / a,
        greaterThanOrEqualTo(4.5),
        reason: label.data,
      );
    }
  });

  testWidgets('the last ten seconds turn the running clock red', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const Center(
          child: BoardClockCapsule(
            isToMove: true,
            urgent: true,
            clockBuilder: _digits,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final text = tester.widget<Text>(find.text('00:09.4'));
    expect(text.style?.color, kRedColor);
  });

  testWidgets('watch and play player rows side by side', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1040, 240);
    addTearDown(tester.view.reset);
    Widget column(String title, List<Widget> rows) => SizedBox(
      width: 480,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: kWhiteColor70)),
          const SizedBox(height: 8),
          for (final row in rows) SizedBox(height: 48, child: row),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: _frame(
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                column('Watch', const [
                  DesktopBoardPlayerHeader(
                    name: 'Test Bot',
                    federation: 'USA',
                    title: '',
                    rating: 1500,
                    fideId: null,
                    result: null,
                    isWhite: false,
                    isToMove: true,
                    clockText: '02:59',
                  ),
                  DesktopBoardPlayerHeader(
                    name: 'You',
                    federation: '',
                    title: '',
                    rating: 1200,
                    fideId: null,
                    result: null,
                    isWhite: true,
                    isToMove: false,
                    clockText: '03:02',
                  ),
                ]),
                const SizedBox(width: 40),
                column('Play', [
                  Align(
                    alignment: Alignment.centerRight,
                    child: BoardClockCapsule(
                      isToMove: true,
                      clockBuilder:
                          (style) =>
                              Text(formatPlayBoardClock(179000), style: style),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final watchClock = find.descendant(
      of: find.byType(DesktopBoardPlayerHeader).first,
      matching: find.byKey(const Key('desktop-board-clock-segment')),
    );
    final playClock = find.descendant(
      of: find.byType(BoardClockCapsule).last,
      matching: find.byKey(const Key('desktop-board-clock-segment')),
    );
    expect(tester.getSize(playClock), tester.getSize(watchClock));
    expect(
      tester.widget<Text>(find.text('02:59').last).style,
      tester.widget<Text>(find.text('02:59').first).style,
    );
    await _capture(tester, 'watch-vs-play-rows');
  });
}

Widget _digits(TextStyle style) => Text('00:09.4', style: style);
