import 'dart:io';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/notation/notation_tree.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/panes/board_pane.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/services/desktop_game_library_saver.dart';
import 'package:chessever/desktop/services/board_unsaved_analysis_guard.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/pgn_time_control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const rawControl = '1 min + 2 sec / move';
const rawPgn =
    '[White "White"]\n[Black "Black"]\n[Result "1/2-1/2"]\n\n'
    '1. e4 {[%clk 0:00:59]} e5 {[%clk 0:00:58]} 1/2-1/2';

PlayerCard player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

GamesTourModel source(String pgn, {String? control = rawControl}) =>
    GamesTourModel(
      gameId: 'timing-game',
      source: GameSource.supabase,
      whitePlayer: player('White'),
      blackPlayer: player('Black'),
      whiteTimeDisplay: '00:59',
      blackTimeDisplay: '00:58',
      whiteClockSeconds: 59,
      blackClockSeconds: 58,
      whiteClockCentiseconds: 5900,
      blackClockCentiseconds: 5800,
      gameStatus: GameStatus.draw,
      roundId: 'round',
      tourId: 'timing-tour',
      pgn: pgn,
      timeControlText: control,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Only optional profile/tour enrichment is stubbed; the Board, source DTO,
    // metadata parsing, timing cache, notation and window payload are real.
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
    ).createTemp('event-timing-');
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

  test(
    'rail summaries retain detailed timing through thin realtime projections',
    () {
      final original = source(rawPgn);
      final summary = TournamentGameSummary.fromGamesTourModel(original);
      final updated = tournamentSummaryWithArbitratedLiveGame(
        structuralSummary: summary,
        liveGame: source(rawPgn, control: null),
      ).copyWith(pgn: rawPgn);
      expect(
        gamesTourModelFromTournamentSummary(updated).timeControlText,
        rawControl,
      );
    },
  );

  test(
    'canonical navigation keeps timing metadata even when its position is stale',
    () {
      final current = source(rawPgn, control: null).copyWith(
        lastMoveTime: DateTime.utc(2026, 10, 21, 18, 2),
        whiteClockSeconds: 20,
      );
      final incoming = source(
        rawPgn,
      ).copyWith(lastMoveTime: DateTime.utc(2026, 10, 21, 18, 1));
      final selected = selectFreshestNavigationGame(
        current: current,
        incoming: incoming,
      );
      expect(selected.timeControlText, rawControl);
      expect(selected.lastMoveTime, current.lastMoveTime);
      expect(selected.whiteClockSeconds, 20);
      expect(current.timeControlText, isNull);
    },
  );

  test('missing context is never borrowed from another game or tour', () {
    final current = source(rawPgn, control: null);
    for (final other in [
      source(rawPgn).copyWith(gameId: 'other'),
      source(rawPgn).copyWith(tourId: 'other-tour'),
    ]) {
      expect(
        retainMissingGameTimeControl(
          selected: current,
          alternate: other,
        ).timeControlText,
        isNull,
      );
    }
    expect(source(rawPgn), isNot(current));
    expect({source(rawPgn), current}, hasLength(2));
  });

  test(
    'Games row summary factory and metadata-only copies retain the control',
    () {
      final row = Games(
        id: 'game',
        roundId: 'round',
        roundSlug: 'round',
        tourId: 'tour',
        tourSlug: 'tour',
        timeControlText: rawControl,
      );
      final summary = TournamentGameSummary.fromGame(
        row,
      ).copyWith(whitePlayer: 'Changed');
      expect(
        gamesTourModelFromTournamentSummary(summary).timeControlText,
        rawControl,
      );
    },
  );

  test(
    'saved private analysis remains clean after an unchanged canonical refresh',
    () {
      final editedPgn = rawPgn
          .replaceFirst('[%clk 0:00:59]', 'Private comment [%clk 0:00:59]')
          .replaceFirst('e5 {', 'e5 (1... c5 \$247 {Saved variation}) {');
      ChessGame prepare(String pgn) {
        final game = ChessGame.fromPgn('timing-game', pgn);
        return game.copyWith(
          metadata: mergeDesktopGameMetadataForLibrary(
            Map.of(game.metadata),
            source(pgn),
          ),
        );
      }

      final saved = prepare(editedPgn);
      final savedPgn = exportGameToPgn(saved);
      final refreshed = reconcileCanonicalBroadcastLocalAnnotationsForTesting(
        previousBroadcastPgn: rawPgn,
        currentGame: saved,
        freshGame: prepare(rawPgn),
        userNags: const {},
      );
      expect(exportGameToPgn(refreshed.game), contains('Saved variation'));
      expect(exportGameToPgn(refreshed.game), contains('Private comment'));
      expect(refreshed.game.metadata['TimeControl'], '60+2');
      expect(
        shouldConfirmBoardAnalysisDiscard(
          dirtySinceLoad: refreshed.hasLocalEdits,
          currentPgn: exportGameToPgn(refreshed.game),
          lastAppliedPgn: rawPgn,
          lastSavedAnalysisPgn: savedPgn,
        ),
        isFalse,
      );
      final changed = refreshed.game.copyWith(
        metadata: {...refreshed.game.metadata, 'TimeControl': '120+2'},
      );
      expect(
        shouldConfirmBoardAnalysisDiscard(
          dirtySinceLoad: false,
          currentPgn: exportGameToPgn(changed),
          lastAppliedPgn: rawPgn,
          lastSavedAnalysisPgn: savedPgn,
        ),
        isTrue,
        reason: 'User edits to the control are not globally ignored',
      );
    },
  );

  test('unsupported delay descriptions never become Fischer increments', () {
    for (final control in [
      '1 min + 2 sec delay',
      '1 min + 2 sec Bronstein',
      '30 sec byoyomi',
      '5 min White vs 4 min Black',
    ]) {
      final metadata = mergeDesktopGameMetadataForLibrary(
        {},
        source(rawPgn, control: control),
      );
      expect(metadata['TimeControl'], isNull, reason: control);
    }
  });

  test('an unsupported detailed control still keeps the speed category', () {
    for (final control in [
      'Armageddon: White 5 min, Black 4 min',
      '1 min + 2 sec delay',
      '5 min White vs 4 min Black',
    ]) {
      final metadata = <String, dynamic>{};
      enrichPgnTimeControlMetadata(
        metadata,
        timeControlText: control,
        category: 'blitz',
      );
      // The field parse is skipped, but the category fallback still applies.
      expect(metadata['TimeControl'], 'blitz', reason: control);
    }
  });
}
