import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/shell/desktop_tab_bar.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_keyboard_shortcuts.dart';
import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/consultation_pair_name.dart';
import 'package:chessever/desktop/widgets/event_games_table.dart';
import 'package:chessever/desktop/widgets/player_hover_preview.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/loaded_tour_consultation_pairs.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/date_time_provider.dart';

import 'support/current_broadcast_games.dart';

/// London Chess Classic 2026: Pro Biz Cup (tour `y4zMp0Kj`), verbatim.
Object? _fixture() => jsonDecode(
  File('test/fixtures/consultation_pairs_y4zMp0Kj.json').readAsStringSync(),
);

const _tourId = 'y4zMp0Kj';
const _sarinSide = 'GM Nihal Sarin & Etan IIfeld';
const _abdusattorovSide = 'GM Nodirbek Abdusattorov & Demis Hassabis';

/// A source that answers with the fixture and records every tour asked for.
class _Source {
  _Source([Object? Function()? answer]) : answer = answer ?? _fixture;
  final Object? Function() answer;
  final List<String> calls = <String>[];

  Future<Object?> call(String tourId) async {
    calls.add(tourId);
    return answer();
  }
}

/// A ChessEver broadcast row of the Pro Biz Cup, as the rail reads it.
Games _row({String id = 'probiz-1', String tourId = _tourId}) {
  return Games.fromJson({
    'id': id,
    'round_id': 'round-1',
    'round_slug': 'round-1',
    'tour_id': tourId,
    'tour_slug': 'pro-biz-cup',
    'players': [
      {'name': _sarinSide, 'fed': '', 'rating': 0},
      {'name': _abdusattorovSide, 'fed': '', 'rating': 0},
    ],
    'status': 'ONGOING',
    'pgn': _livePgn,
    'fen': _liveFen,
    'last_move': 'e7e5',
    'board_nr': 1,
  });
}

/// The same two sides as a TWIC or Gamebase row: `tourId` is an event name.
GamesTourModel _archiveGame(GameSource source) {
  return GamesTourModel.fromGame(
    _row(id: 'archive-1', tourId: 'London Chess Classic 2026'),
  ).copyWith(source: source);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory databaseDirectory;
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'chessever-consultation-pairs-',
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

  group('which rows read a tour', () {
    test('only rail rows known to be ChessEver broadcast rows', () {
      final broadcast = TournamentGameSummary.fromGame(_row());
      expect(consultationPairsTourIdForSummary(broadcast), _tourId);
      expect(
        consultationPairsTourIdForSummary(
          TournamentGameSummary.fromGamesTourModel(
            GamesTourModel.fromGame(_row()),
          ),
        ),
        _tourId,
      );
      for (final source in [GameSource.twic, GameSource.gamebase]) {
        expect(
          consultationPairsTourIdForSummary(
            TournamentGameSummary.fromGamesTourModel(_archiveGame(source)),
          ),
          isNull,
          reason: '$source',
        );
      }
      // A row of unknown origin (a local file, a library row, a restored
      // window) carries no source and reads nothing.
      const unknown = TournamentGameSummary(
        id: 'x',
        name: 'x',
        whitePlayer: _sarinSide,
        blackPlayer: _abdusattorovSide,
        hasPgn: false,
        tourId: _tourId,
      );
      expect(consultationPairsTourIdForSummary(unknown), isNull);
      // A merged or copied row keeps its source.
      expect(
        consultationPairsTourIdForSummary(broadcast.copyWith(fen: _liveFen)),
        _tourId,
      );
    });
  });

  group('consultationPairsForTourProvider', () {
    testWidgets('a tour without pairs never rebuilds its watchers', (
      tester,
    ) async {
      final answer = Completer<Object?>();
      var builds = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            consultationPairsSourceProvider.overrideWithValue(
              (_) => answer.future,
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                builds++;
                final pairs = watchConsultationPairs(ref, 'no-pairs-tour');
                return Text('pairs ${pairs.pairs.length}');
              },
            ),
          ),
        ),
      );
      expect(builds, 1);
      answer.complete(null);
      await tester.pump();
      await tester.pump();
      expect(builds, 1, reason: 'loading -> none must not rebuild');
      expect(find.text('pairs 0'), findsOneWidget);
    });

    testWidgets('a failed read is read again while the tour is shown', (
      tester,
    ) async {
      var calls = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            consultationPairsSourceProvider.overrideWithValue((_) async {
              calls++;
              if (calls == 1) throw StateError('offline');
              return _fixture();
            }),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                final pair = watchConsultationPairs(
                  ref,
                  _tourId,
                ).lookup(_sarinSide);
                return Text(pair?.shortLabel ?? 'single');
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(calls, 1);
      expect(find.text('single'), findsOneWidget);
      await tester.pump(consultationPairsRetryDelay);
      await tester.pump();
      expect(calls, 2);
      expect(find.text('Sarin & Ilfeld'), findsOneWidget);
    });

    test('a tour row already read answers without a request', () async {
      addTearDown(LoadedTourConsultationPairs.clear);
      LoadedTourConsultationPairs.recordRows([
        {
          'id': _tourId,
          'info': {'consultationPairs': _fixture()},
        },
        {'id': 'plain-tour', 'info': <String, Object?>{}},
      ]);
      expect(LoadedTourConsultationPairs.has('plain-tour'), isTrue);
      expect(LoadedTourConsultationPairs.has('never-read'), isFalse);
      // The app's own source, no override: Supabase is not initialised in
      // tests, so pairs can only come from the recorded row.
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sub = container.listen(
        consultationPairsForTourProvider(_tourId),
        (_, __) {},
      );
      addTearDown(sub.close);
      final pairs = await container.read(
        consultationPairsForTourProvider(_tourId).future,
      );
      expect(pairs.lookup(_sarinSide)?.shortLabel, 'Sarin & Ilfeld');
    });
  });

  group('game tab chip', () {
    Future<void> pumpTab(
      WidgetTester tester, {
      required double width,
      required GamesTourModel sourceGame,
      required _Source source,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            consultationPairsSourceProvider.overrideWithValue(source.call),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Consumer(
                    builder: (context, ref, _) {
                      return TextButton(
                        onPressed: () {
                          openBoardGameTab(
                            ref,
                            BoardTabGameArgs(
                              gameId: sourceGame.gameId,
                              pgn: _livePgn,
                              label: '$_sarinSide vs $_abdusattorovSide',
                              whiteName: _sarinSide,
                              blackName: _abdusattorovSide,
                              sourceGame: sourceGame,
                            ),
                            reuseExisting: false,
                          );
                          ref
                              .read(desktopTabsProvider.notifier)
                              .close('tournaments-default');
                        },
                        child: const Text('seed-game'),
                      );
                    },
                  ),
                  SizedBox(
                    width: width,
                    height: 46,
                    child: const DesktopTabBar(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('seed-game'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
    }

    testWidgets('the Pro Biz Cup tab keeps both members\' short names', (
      tester,
    ) async {
      // The widest game tab gives each side about 113 px. The Pro Biz Cup's
      // short names fill it, so its tab keeps the bare short labels; a pair
      // with shorter names keeps its titles and sheds only the flags.
      final source = _Source();
      await pumpTab(
        tester,
        width: 900,
        sourceGame: GamesTourModel.fromGame(_row()),
        source: source,
      );
      expect(tester.takeException(), isNull);
      expect(source.calls, [_tourId]);
      expect(find.text('Sarin & Ilfeld'), findsOneWidget);
      expect(find.text('Abdusattorov & Hassabis'), findsOneWidget);
      expect(find.text(_sarinSide), findsNothing);
    });

    testWidgets('a pair with room keeps its titles and sheds its flags', (
      tester,
    ) async {
      final short = _Source(
        () => [
          {
            'side': _sarinSide,
            'members': [
              {'name': 'Wei Yi', 'title': 'GM', 'fed': 'CHN'},
              {'name': 'Ian Bo', 'fed': 'ENG'},
            ],
          },
        ],
      );
      await pumpTab(
        tester,
        width: 900,
        sourceGame: GamesTourModel.fromGame(_row()),
        source: short,
      );
      expect(tester.takeException(), isNull);
      final name = tester.widget<DesktopConsultationPairName>(
        find.byType(DesktopConsultationPairName),
      );
      expect(name.titleStyle, isNotNull);
      expect(name.flag, isNull);
      expect(find.text('GM'), findsOneWidget);
      expect(find.text('Yi'), findsOneWidget);
      expect(find.text('Bo'), findsOneWidget);
    });

    testWidgets('a narrow tab keeps the short label, as 1v1 drops extras', (
      tester,
    ) async {
      final source = _Source();
      await pumpTab(
        tester,
        width: 120,
        sourceGame: GamesTourModel.fromGame(_row()),
        source: source,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(DesktopConsultationPairName), findsNothing);
      expect(find.text('GM'), findsNothing);
    });

    testWidgets('an archive game tab reads no tour and draws as before', (
      tester,
    ) async {
      final source = _Source();
      await pumpTab(
        tester,
        width: 900,
        sourceGame: _archiveGame(GameSource.gamebase),
        source: source,
      );
      expect(tester.takeException(), isNull);
      expect(source.calls, isEmpty);
      expect(find.byType(DesktopConsultationPairName), findsNothing);
    });
  });

  group('event rail', () {
    Future<void> pumpRail(
      WidgetTester tester, {
      required BoardTabGameArgs args,
      required _Source source,
    }) async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            consultationPairsSourceProvider.overrideWithValue(source.call),
            boardTabGameArgsByTabIdProvider.overrideWith(
              (ref) => <String, BoardTabGameArgs>{'pairs-rail': args},
            ),
            gameStreamRepositoryProvider.overrideWithValue(
              _SilentGameStreamRepository(),
            ),
            gameUpdatesBatchArrivalStreamProvider.overrideWith(
              (ref, key) =>
                  const Stream<
                    LiveStreamArrival<Map<String, LiveGameUpdate>>
                  >.empty(),
            ),
            dateTimeProvider.overrideWith(
              (ref) => Stream<DateTime>.value(DateTime.utc(2026, 11, 30, 14)),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: EventGamesTable.width,
                height: 700,
                child: const EventGamesTable(tabId: 'pairs-rail'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('a broadcast row names each member of both pairs', (
      tester,
    ) async {
      final source = _Source();
      final row = TournamentGameSummary.fromGame(_row());
      await pumpRail(
        tester,
        source: source,
        args: BoardTabGameArgs(
          gameId: row.id,
          pgn: _livePgn,
          label: row.name,
          whiteName: row.whitePlayer,
          blackName: row.blackPlayer,
          tournamentTitle: 'Pro Biz Cup',
          eventGames: [row],
          gameListSelectedId: row.id,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(source.calls.toSet(), {_tourId});
      expect(find.byType(DesktopConsultationPairName), findsNWidgets(2));
      expect(find.text(_sarinSide), findsNothing);
    });

    for (final archive in [GameSource.twic, GameSource.gamebase]) {
      testWidgets('a ${archive.name} source rail reads no tour', (
        tester,
      ) async {
        final source = _Source();
        final row = TournamentGameSummary.fromGamesTourModel(
          _archiveGame(archive),
        );
        await pumpRail(
          tester,
          source: source,
          args: BoardTabGameArgs(
            gameId: row.id,
            pgn: _livePgn,
            label: row.name,
            whiteName: row.whitePlayer,
            blackName: row.blackPlayer,
            routeTitle: 'London Chess Classic 2026',
            routeGames: [row],
            eventGames: [row],
            gameListSelectedId: row.id,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(source.calls, isEmpty);
        expect(find.byType(DesktopConsultationPairName), findsNothing);
      });
    }
  });

  group('hover card opponent rows', () {
    Future<void> pumpHover(
      WidgetTester tester, {
      required TournamentGameSummary game,
      required _Source source,
      ValueChanged<PlayerHoverPreviewIdentity>? onOpenOpponent,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            consultationPairsSourceProvider.overrideWithValue(source.call),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 260,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PlayerHoverPreview(
                      player: const PlayerHoverPreviewIdentity(
                        name: _sarinSide,
                      ),
                      games: [game],
                      onOpenPlayerInNewTab: (_) {},
                      onOpenOpponentInNewTab: onOpenOpponent ?? (_) {},
                      onOpenGameInNewTab: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final pointer = TestPointer(23, PointerDeviceKind.mouse);
      final trigger = find.byKey(
        const ValueKey<String>('player-hover-preview-trigger'),
      );
      await tester.sendEventToBinding(pointer.hover(tester.getCenter(trigger)));
      await tester.pump(playerHoverIntentDelay);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('player-hover-preview-card')),
        findsOneWidget,
      );
    }

    testWidgets('a pair opponent names its members; a tap opens the side', (
      tester,
    ) async {
      final source = _Source();
      final opened = <PlayerHoverPreviewIdentity>[];
      final game = TournamentGameSummary.fromGame(_row());
      await pumpHover(
        tester,
        game: game,
        source: source,
        onOpenOpponent: opened.add,
      );
      expect(tester.takeException(), isNull);
      expect(source.calls, [_tourId]);
      final row = find.byKey(ValueKey<String>('opponent-pair-${game.id}'));
      expect(row, findsOneWidget);
      expect(find.text(_abdusattorovSide), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey<String>('consultation-pair-member-401307')),
      );
      await tester.pump();
      expect(opened.single.name, _abdusattorovSide);
      // The side's own identity, never the tapped member's FIDE id.
      expect(opened.single.fideId, isNot(401307));
    });

    testWidgets('an archive opponent row reads no tour', (tester) async {
      final source = _Source();
      final game = TournamentGameSummary.fromGamesTourModel(
        _archiveGame(GameSource.twic),
      );
      await pumpHover(tester, game: game, source: source);
      expect(source.calls, isEmpty);
      expect(
        find.byKey(ValueKey<String>('opponent-name-${game.id}')),
        findsOneWidget,
      );
    });
  });

  group('board bars', () {
    Future<void> pumpBoard(
      WidgetTester tester, {
      required GamesTourModel sourceGame,
      required _Source source,
    }) async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1800, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final args = BoardTabGameArgs(
        gameId: sourceGame.gameId,
        pgn: _livePgn,
        label: '$_sarinSide vs $_abdusattorovSide',
        whiteName: _sarinSide,
        blackName: _abdusattorovSide,
        fenSeed: _liveFen,
        sourceGame: sourceGame,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentBroadcastGames,
            consultationPairsSourceProvider.overrideWithValue(source.call),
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
            gameStreamRepositoryProvider.overrideWithValue(
              _SilentGameStreamRepository(),
            ),
            dateTimeProvider.overrideWith(
              (ref) => Stream<DateTime>.value(DateTime.utc(2026, 11, 30, 14)),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: BoardPane(tabId: 'tournaments-default')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    testWidgets('a broadcast board names both pairs from the tour map', (
      tester,
    ) async {
      final source = _Source();
      await pumpBoard(
        tester,
        sourceGame: GamesTourModel.fromGame(_row()),
        source: source,
      );
      expect(source.calls, contains(_tourId));
      expect(
        find.byKey(
          const ValueKey<String>('desktop-board-player-consultation-pair'),
        ),
        findsNWidgets(2),
      );
      expect(find.text('Nihal Sarin'), findsWidgets);
      expect(find.text('Demis Hassabis'), findsWidgets);
      await drainEngine(tester);
    });

    testWidgets('an archive board reads no tour and keeps its names', (
      tester,
    ) async {
      final source = _Source();
      await pumpBoard(
        tester,
        sourceGame: _archiveGame(GameSource.twic),
        source: source,
      );
      expect(source.calls, isEmpty);
      expect(
        find.byKey(
          const ValueKey<String>('desktop-board-player-consultation-pair'),
        ),
        findsNothing,
      );
      await drainEngine(tester);
    });
  });
}

/// The board's engine waits for a Stockfish that tests do not have; its
/// readiness timers (three tries of 30 s) must run out before a test ends.
Future<void> drainEngine(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(seconds: 31));
  }
}

const String _livePgn = '''
[Event "London Chess Classic 2026: Pro Biz Cup"]
[White "GM Nihal Sarin & Etan IIfeld"]
[Black "GM Nodirbek Abdusattorov & Demis Hassabis"]
[Result "*"]

1. e4 e5 *
''';

const String _liveFen =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';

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

/// Keeps the rail and board off the network.
class _SilentGameStreamRepository extends GameStreamRepository {
  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => const Stream<Map<String, LiveGameUpdate>>.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) => const Stream<Map<String, LiveGameUpdate>>.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) => const Stream<Map<String, LiveGameUpdate>>.empty();
}
