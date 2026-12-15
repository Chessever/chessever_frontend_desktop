import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever/desktop/news/news_models.dart';
import 'package:chessever/desktop/news/news_reader.dart';
import 'package:chessever/desktop/panes/play_active_game.dart'
    show debugPlayNotationGame;
import 'package:chessever/desktop/services/engine/direct_line_process.dart';
import 'package:chessever/desktop/services/engine/uci_engine.dart';
import 'package:chessever/desktop/services/play/bot_identity.dart';
import 'package:chessever/desktop/services/play/play_models.dart';
import 'package:chessever/desktop/shell/board_split_workspace.dart';
import 'package:chessever/desktop/state/play_session.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/date_time_provider.dart';
import 'package:chessever/web/shared_auth_session.dart';
import 'package:chessever/widgets/atomic_countdown_text.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe({required this.label, required this.onInit});

  final String label;
  final VoidCallback onInit;

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => Text(widget.label);
}

class _CountingCookieJar implements SharedAuthCookieJar {
  final Map<String, String> cookies = <String, String>{};
  int readCount = 0;

  @override
  String? read(String name) {
    readCount++;
    return cookies[name];
  }

  @override
  void write(String name, String value) => cookies[name] = value;

  @override
  void delete(String name) => cookies.remove(name);
}

class _MemoryLocalStorage extends LocalStorage {
  String? value;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => value != null;

  @override
  Future<String?> accessToken() async => value;

  @override
  Future<void> persistSession(String s) async => value = s;

  @override
  Future<void> removePersistedSession() async => value = null;
}

class _FakeDirectLineProcess implements DirectLineProcess {
  final StreamController<String> linesController = StreamController<String>();
  final StreamController<List<int>> stdoutBytesController =
      StreamController<List<int>>();
  final StreamController<List<int>> stderrBytesController =
      StreamController<List<int>>();
  final Completer<int> exitCompleter = Completer<int>();
  bool stdoutBytesListened = false;
  final List<String> writtenLines = <String>[];

  late final IOSink _stdin = _RecordingSink(writtenLines, exitCompleter);

  @override
  Stream<String> get stdoutLines => linesController.stream;

  @override
  Stream<List<int>> get stdout {
    stdoutBytesListened = true;
    return stdoutBytesController.stream;
  }

  @override
  Stream<List<int>> get stderr => stderrBytesController.stream;

  @override
  IOSink get stdin => _stdin;

  @override
  Future<int> get exitCode => exitCompleter.future;

  @override
  int get pid => 0;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (!exitCompleter.isCompleted) exitCompleter.complete(0);
    unawaited(linesController.close());
    unawaited(stdoutBytesController.close());
    unawaited(stderrBytesController.close());
    return true;
  }
}

class _RecordingSink implements IOSink {
  _RecordingSink(this.lines, this.exitCompleter);

  final List<String> lines;
  final Completer<int> exitCompleter;

  @override
  Encoding encoding = utf8;

  @override
  void write(Object? object) => lines.add('$object');

  @override
  void writeln([Object? object = '']) => lines.add('$object');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      lines.add(objects.join(separator));

  @override
  void writeCharCode(int charCode) =>
      lines.add(String.fromCharCode(charCode));

  @override
  void add(List<int> data) => lines.add(encoding.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.forEach(add);

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done => exitCompleter.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BoardHighlightNotifier value-equality guard', () {
    test('skips notifyListeners when highlight state is unchanged', () {
      final notifier = cg.BoardHighlightNotifier();
      addTearDown(notifier.dispose);
      var notifications = 0;
      notifier.addListener(() => notifications++);

      const sq = Square.e4;
      final dests = <Square>{Square.e5, Square.d5};
      notifier.update(
        selected: sq,
        moveDests: dests,
        premoveDests: const {},
        occupiedSquares: const {},
        lastMove: NormalMove.fromUci('e2e4'),
        premove: null,
        checkSquare: null,
      );
      expect(notifications, 1);

      // Identical inputs with fresh set instances must not notify.
      notifier.update(
        selected: sq,
        moveDests: <Square>{Square.e5, Square.d5},
        premoveDests: const {},
        occupiedSquares: const {},
        lastMove: NormalMove.fromUci('e2e4'),
        premove: null,
        checkSquare: null,
      );
      expect(notifications, 1);

      // Actual change notifies once.
      notifier.update(
        selected: Square.d4,
        moveDests: dests,
        premoveDests: const {},
        occupiedSquares: const {},
        lastMove: NormalMove.fromUci('e2e4'),
        premove: null,
        checkSquare: null,
      );
      expect(notifications, 2);
    });
  });

  group('ScrollIdleTimer coalescing', () {
    testWidgets('coalesces rapid scroll pings without cancelling timers', (
      tester,
    ) async {
      var idleCalls = 0;
      final timer = ScrollIdleTimer(
        const Duration(milliseconds: 180),
        () => idleCalls++,
      );
      addTearDown(timer.cancel);

      // Simulate 30 scroll ticks across 150ms.
      for (var i = 0; i < 30; i++) {
        timer.ping();
        await tester.pump(const Duration(milliseconds: 5));
      }
      expect(idleCalls, 0);

      // After the trailing window settles with no more pings, idle fires once.
      await tester.pump(const Duration(milliseconds: 400));
      expect(idleCalls, 1);
      expect(timer.isActive, isFalse);
    });
  });

  group('AtomicCountdownText hidden-tab isolation', () {
    testWidgets(
      'does not subscribe to 1 Hz dateTimeProvider under TickerMode(false)',
      (tester) async {
        final clockController = StreamController<DateTime>.broadcast();
        addTearDown(clockController.close);
        final start = DateTime.utc(2026, 6, 1, 12, 0, 0);
        final visible = ValueNotifier<bool>(false);
        addTearDown(visible.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dateTimeProvider.overrideWith((ref) => clockController.stream),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: visible,
                  builder:
                      (_, enabled, _) => TickerMode(
                        enabled: enabled,
                        child: AtomicCountdownText(
                          clockSeconds: 120,
                          clockCentiseconds: 12000,
                          lastMoveTime: start,
                          isActive: true,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('02:00'), findsOneWidget);
        expect(clockController.hasListener, isFalse);

        // Emit clock ticks while hidden: must not count down or subscribe.
        clockController.add(start.add(const Duration(seconds: 5)));
        await tester.pump();
        await tester.pump();
        expect(find.text('02:00'), findsOneWidget);
        expect(clockController.hasListener, isFalse);

        // Make visible: subscribes and reflects live ticks.
        visible.value = true;
        await tester.pump();
        expect(clockController.hasListener, isTrue);
        clockController.add(start.add(const Duration(seconds: 7)));
        await tester.pump();
        await tester.pump();
        expect(find.text('01:53'), findsOneWidget);
      },
    );
  });

  group('DesktopWorkspaceSlots keyed tab identity', () {
    testWidgets('closing an earlier tab preserves trailing tab State', (
      tester,
    ) async {
      var tabBInits = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DesktopWorkspaceSlots(
            activeIndex: 1,
            pages: [
              DesktopWorkspacePage(
                slotId: 'tab-a',
                tabId: 'tab-a',
                child: _StatefulProbe(label: 'A', onInit: () {}),
              ),
              DesktopWorkspacePage(
                slotId: 'tab-b',
                tabId: 'tab-b',
                child: _StatefulProbe(label: 'B', onInit: () => tabBInits++),
              ),
            ],
          ),
        ),
      );
      expect(tabBInits, 1);

      // Remove tab-a so tab-b shifts from index 1 -> 0.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DesktopWorkspaceSlots(
            activeIndex: 0,
            pages: [
              DesktopWorkspacePage(
                slotId: 'tab-b',
                tabId: 'tab-b',
                child: _StatefulProbe(label: 'B', onInit: () => tabBInits++),
              ),
            ],
          ),
        ),
      );
      expect(
        tabBInits,
        1,
        reason: 'tab-b must keep its Element/State when tab-a closes',
      );
    });
  });

  group('DesktopTooltip FTheme reuse', () {
    testWidgets('reuses ancestor FTheme without nesting a second FTheme', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FTheme(
            data: FThemes.zinc.dark,
            child: const Scaffold(
              body: DesktopTooltip(message: 'Inspect', child: Text('Trigger')),
            ),
          ),
        ),
      );
      expect(find.byType(FTheme), findsOneWidget);
    });

    testWidgets('supplies FTheme when none exists in ancestor tree', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DesktopTooltip(message: 'Inspect', child: Text('Trigger')),
          ),
        ),
      );
      expect(find.byType(FTheme), findsOneWidget);
    });
  });

  group('DesktopNewsReader scroll does not rebuild mounted blocks', () {
    testWidgets('scrolling article does not re-run mounted Text builds', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final news = FeedNews(
        id: 101,
        title: 'Performance Article',
        summary: 'Short lead.',
        content: List.generate(
          40,
          (i) => 'Paragraph $i with enough prose to scroll well past one fold.',
        ).join('\n\n'),
        publishedAt: DateTime.utc(2026, 6, 1),
        publisher: NewsPublisher.chessever,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 600,
                child: DesktopNewsReader(
                  news: news,
                  controller: controller,
                  onOpenArticle: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      var textRebuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (builtOnce && element.widget is Text) textRebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);

      controller.jumpTo(120);
      await tester.pump();
      controller.jumpTo(240);
      await tester.pump();
      debugOnRebuildDirtyWidget = previous;

      // With LayoutBuilder outside CustomScrollView (instead of
      // SliverLayoutBuilder), already-mounted Text blocks do not rebuild
      // during scroll offset changes.
      expect(textRebuilds, 0);
    });
  });

  group('Play mode clock-tick replay cache', () {
    test(
      'debugPlayNotationGame reuses identical ChessGame across clock ticks',
      () {
        const history = <String>['e2e4', 'e7e5', 'g1f3', 'b8c6'];
        const clockAfter = <int?>[180000, 179000, 178000, 177000];
        Position pos = Chess.initial;
        NormalMove? lastMove;
        for (final uci in history) {
          final m = Move.parse(uci)! as NormalMove;
          pos = pos.play(m);
          lastMove = m;
        }
        final base = PlaySessionState(
          config: PlayConfig.defaults,
          humanSide: Side.white,
          botIdentity: const BotIdentity(
            firstName: 'Alex',
            lastName: 'Bot',
            countryCode: 'US',
            elo: 1500,
          ),
          position: pos,
          startingFen: Chess.initial.fen,
          history: history,
          clockAfterMoveMillis: clockAfter,
          whiteMillis: 175000,
          blackMillis: 177000,
          lastClockTick: DateTime.utc(2026, 6, 1, 12, 0, 0),
          activeClock: Side.white,
          engineThinking: false,
          premoves: const <String>[],
          engineReady: true,
          engineStatus: 'Ready',
          endReason: PlayEndReason.none,
          outcome: null,
          lastMove: lastMove,
        );

        final first = debugPlayNotationGame(base);
        // Simulate 10 Hz clock tick copyWith mutation (unchanged history list).
        final afterTick = base.copyWith(
          whiteMillis: 174900,
          lastClockTick: DateTime.utc(2026, 6, 1, 12, 0, 0, 100),
        );
        final second = debugPlayNotationGame(afterTick);

        expect(identical(first, second), isTrue);
        expect(second.mainline, hasLength(4));
      },
    );
  });

  group('UciEngine DirectLineProcess fast path', () {
    test('reads lines directly without attaching UTF-8 stdout byte stream', () async {
      final fake = _FakeDirectLineProcess();
      final engine = await UciEngine.spawnForTesting(() async => fake);
      addTearDown(engine.dispose);

      expect(fake.stdoutBytesListened, isFalse);

      final received = <String>[];
      final sub = engine.lines.listen(received.add);
      addTearDown(sub.cancel);

      fake.linesController.add('info depth 18 score cp 35 pv e2e4 e7e5');
      fake.linesController.add('bestmove e2e4');
      await Future<void>.delayed(Duration.zero);

      expect(received, [
        'info depth 18 score cp 35 pv e2e4 e7e5',
        'bestmove e2e4',
      ]);
      expect(fake.stdoutBytesListened, isFalse);
    });
  });

  group('SharedAuthSessionStorage raw-payload cache', () {
    test('returns cached session JSON cleanly across repeated polls', () async {
      final jar = _CountingCookieJar();
      final mirror = _MemoryLocalStorage();
      final storage = SharedAuthSessionStorage(jar: jar, mirror: mirror);
      final session = jsonEncode({
        'access_token': 'tok-1',
        'refresh_token': 'ref-1',
        'token_type': 'bearer',
        'expires_in': 3600,
      });

      await storage.persistSession(session);
      final first = storage.readShared();
      final second = storage.readShared();

      expect(first.sessionJson, session);
      expect(second.sessionJson, session);
      expect(identical(first, second), isTrue);
    });
  });

  group('LocalEvalCache memory LRU + AppDatabase prefix range scan', () {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    late Directory tempDir;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('chessever-perf-cache-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => tempDir.path);
      sqfliteFfiInit();
      sqflite.databaseFactory = databaseFactoryFfiNoIsolate;
      await AppDatabase.instance.database;
    });

    tearDownAll(() async {
      LocalEvalCache.clearMemoryCache();
      await AppDatabase.instance.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('getCacheByPrefixes range scan returns only exact prefix matches', () async {
      await AppDatabase.instance.setCache(key: 'eval_v1:abc_1', value: 'v1');
      await AppDatabase.instance.setCache(key: 'eval_v1:abc_2', value: 'v2');
      await AppDatabase.instance.setCache(key: 'eval_v1:abd_1', value: 'v3');
      await AppDatabase.instance.setCache(key: 'eval_v1:ABC_1', value: 'v4');

      final matched = await AppDatabase.instance.getCacheByPrefixes(
        prefixes: const ['eval_v1:abc_'],
      );
      expect(matched.keys.toSet(), {'eval_v1:abc_1', 'eval_v1:abc_2'});
      expect(matched['eval_v1:abc_1']?.value, 'v1');
      expect(matched['eval_v1:abc_2']?.value, 'v2');
    });

    test('peekMemory returns synchronous hit after save', () async {
      LocalEvalCache.clearMemoryCache();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final cache = container.read(localEvalCacheProvider);

      const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      final eval = CloudEval(
        fen: fen,
        knodes: 120,
        depth: 18,
        pvs: [Pv(moves: 'e7e5 g1f3', cp: 24)],
      );

      expect(cache.peekMemory(fen, minDepth: 12), isNull);
      await cache.save(fen, eval);

      final hit = cache.peekMemory(fen, minDepth: 12);
      expect(hit, isNotNull);
      expect(hit!.depth, 18);
      expect(hit.pvs.first.cp, 24);
      // Higher minDepth misses cleanly.
      expect(cache.peekMemory(fen, minDepth: 25), isNull);
    });
  });
}
