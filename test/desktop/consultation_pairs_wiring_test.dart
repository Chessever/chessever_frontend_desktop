import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:chessever/desktop/state/consultation_pairs_provider.dart';
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/tour/loaded_tour_consultation_pairs.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// London Chess Classic 2026: Pro Biz Cup (tour `y4zMp0Kj`), verbatim.
Object? _fixture() => jsonDecode(
  File('test/fixtures/consultation_pairs_y4zMp0Kj.json').readAsStringSync(),
);

const _tourId = 'y4zMp0Kj';
const _sarinSide = 'GM Nihal Sarin & Etan IIfeld';
const _abdusattorovSide = 'GM Nodirbek Abdusattorov & Demis Hassabis';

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
