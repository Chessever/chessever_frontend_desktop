// Tests for GameRepository.getGameByAnyId
//
// Strategy: extend GameRepository (so the real routing logic runs untouched)
// and override only getGameById / getGameByLichessId to record calls and
// return stub data.  No actual Supabase queries are made.
//
// BaseRepository's field initialiser (Supabase.instance.client) requires the
// Supabase singleton to exist, so we call Supabase.initialize() once in
// setUpAll with placeholder credentials.  The overridden methods never touch
// the client, so the fake URL/key have no effect on test behaviour.

import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Tracking fake
// ---------------------------------------------------------------------------

/// Subclass of the real [GameRepository] that intercepts the two leaf methods
/// so we can assert which one [getGameByAnyId] chose to delegate to.
class _TrackingGameRepository extends GameRepository {
  String? calledGetByIdWith;
  String? calledFindByIdWith;
  String? calledGetByLichessIdWith;

  /// Short ids that exist as games.id; any other id has no games.id row.
  final Set<String> rowsById = <String>{};

  @override
  Future<Games?> findGameById(String id) async {
    calledFindByIdWith = id;
    return rowsById.contains(id) ? _stubGame(id) : null;
  }

  @override
  Future<Games> getGameById(String id) async {
    calledGetByIdWith = id;
    return _stubGame(id);
  }

  @override
  Future<Games> getGameByLichessId(String lichessId) async {
    calledGetByLichessIdWith = lichessId;
    return _stubGame(lichessId);
  }
}

// ---------------------------------------------------------------------------
// Helper
// ---------------------------------------------------------------------------

Games _stubGame(String id) => Games(
  id: id,
  roundId: 'round-1',
  roundSlug: 'round-1',
  tourId: 'tour-1',
  tourSlug: 'tour-slug',
  players: [
    Player(
      name: 'White Player',
      title: 'GM',
      rating: 2700,
      fideId: 1,
      fed: 'USA',
      clock: 0,
      team: '',
    ),
    Player(
      name: 'Black Player',
      title: 'IM',
      rating: 2650,
      fideId: 2,
      fed: 'RUS',
      clock: 0,
      team: '',
    ),
  ],
);

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  setUpAll(() async {
    // Required for platform-channel calls made during Supabase.initialize().
    TestWidgetsFlutterBinding.ensureInitialized();

    // supabase_flutter calls SharedPreferences.getInstance() during init to
    // restore a previous auth session.  Provide an empty in-memory store so
    // the platform channel is satisfied without touching the device.
    SharedPreferences.setMockInitialValues({});

    // One-time setup: satisfy BaseRepository's `Supabase.instance.client`
    // field initialiser.  Calling initialize() a second time is a no-op in
    // supabase_flutter, so this is safe when the suite runs alongside others.
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      anonKey: 'placeholder-anon-key',
    );
  });

  late _TrackingGameRepository repo;
  setUp(() => repo = _TrackingGameRepository());

  // -------------------------------------------------------------------------
  group('getGameByAnyId — UUID routing', () {
    test('lowercase UUID routes to getGameById', () async {
      const id = 'fe6351a5-6354-4c16-b7f6-9124e5d9a9ef';
      await repo.getGameByAnyId(id);

      expect(repo.calledGetByIdWith, equals(id));
      expect(repo.calledGetByLichessIdWith, isNull);
    });

    test(
      'uppercase UUID routes to getGameById (case-insensitive regex)',
      () async {
        const id = 'FE6351A5-6354-4C16-B7F6-9124E5D9A9EF';
        await repo.getGameByAnyId(id);

        expect(repo.calledGetByIdWith, equals(id));
        expect(repo.calledGetByLichessIdWith, isNull);
      },
    );

    test(
      'UUID with leading/trailing whitespace is trimmed then routes to getGameById',
      () async {
        const bare = 'fe6351a5-6354-4c16-b7f6-9124e5d9a9ef';
        await repo.getGameByAnyId('  $bare  ');

        expect(
          repo.calledGetByIdWith,
          equals(bare),
          reason: 'trimmed value passed',
        );
        expect(repo.calledGetByLichessIdWith, isNull);
      },
    );

  });

  group('getGameByAnyId — namespaced canonical ID routing', () {
    test('direct-broadcast ID queries games.id', () async {
      const id = 'chess.com:14987654321';
      await repo.getGameByAnyId(id);

      expect(repo.calledGetByIdWith, equals(id));
      expect(repo.calledGetByLichessIdWith, isNull);
    });

  });

  // -------------------------------------------------------------------------
  group('getGameByAnyId — short-ID (Lichess) routing', () {
    test(
      '8-char alphanumeric Lichess ID routes to getGameByLichessId',
      () async {
        const id = '4uVwSr9q';
        await repo.getGameByAnyId(id);

        expect(repo.calledGetByLichessIdWith, equals(id));
        expect(repo.calledGetByIdWith, isNull);
      },
    );

  });

  // -------------------------------------------------------------------------
  group('getGameByAnyId — a short id is games.id first', () {
    test('a short id that is a games.id opens that row', () async {
      // tour iC7LjG4b: games.id kSsnwYvi carries lichess_id oiDCHYGU, so a
      // /games/kSsnwYvi link must not be looked up by Lichess id alone.
      const id = 'kSsnwYvi';
      repo.rowsById.add(id);
      final game = await repo.getGameByAnyId(id);

      expect(game.id, id);
      expect(repo.calledFindByIdWith, id);
      expect(repo.calledGetByLichessIdWith, isNull);
    });

    test('a short id with no games.id row falls back to lichess_id', () async {
      const id = 'oiDCHYGU';
      await repo.getGameByAnyId(id);

      expect(repo.calledFindByIdWith, id);
      expect(repo.calledGetByLichessIdWith, id);
    });

    test('a canonical id never tries the short-id lookup', () async {
      await repo.getGameByAnyId('fe6351a5-6354-4c16-b7f6-9124e5d9a9ef');

      expect(repo.calledFindByIdWith, isNull);
      expect(repo.calledGetByLichessIdWith, isNull);
    });
  });

  // -------------------------------------------------------------------------
  group(
    'getGameByAnyId — non-UUID formats always route to getGameByLichessId',
    () {
      test('UUID without dashes is not a valid UUID', () async {
        // 32 hex chars, no dashes — looks UUID-ish but fails the pattern
        await repo.getGameByAnyId('fe6351a563544c16b7f69124e5d9a9ef');

        expect(repo.calledGetByLichessIdWith, isNotNull);
        expect(repo.calledGetByIdWith, isNull);
      });

      test('UUID with an extra trailing segment is not a valid UUID', () async {
        await repo.getGameByAnyId('fe6351a5-6354-4c16-b7f6-9124e5d9a9ef-extra');

        expect(repo.calledGetByLichessIdWith, isNotNull);
        expect(repo.calledGetByIdWith, isNull);
      });

    },
  );

  // -------------------------------------------------------------------------
}
